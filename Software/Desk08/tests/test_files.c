/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |           ____   ___   ___           |                   |
|                   |          |  _ \ / _ \ ( _ )          |                   |
|                   |          | |_) | | | |/ _ \          |                   |
|                   |          |  __/| |_| | (_) |         |                   |
|                   |          |_|    \___/ \___/          |                   |
|                   |                                      |                   |
|                   |               EMULATOR               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | test_files.c                                                   |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Files - test program                                           |
+-------------+---------------------------------------------------------------*/

#include "addresses.h"
#include "p08.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Addresses in the programs */
static struct {
  uint16_t wait_event, wait_end, pointer_busy, window_count, window_list;
  uint16_t event, pane;
} at;

static P08 p08;
static uint8_t image[P08_DISK_SIZE];
static uint8_t hard[P08_HARD_SIZE];
static const char *folder;
static int checks = 0;
static int failures = 0;

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    if (failures <= 20) {
      printf("FAIL line %d (model %d): %s\n", line, p08.model, what);
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

static size_t load(const char *name, uint8_t *data, size_t max) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s", folder, name);
  FILE *file = fopen(path, "rb");
  if (!file) {
    printf("Cannot open %s\n", path);
    exit(1);
  }
  size_t size = fread(data, 1, max, file);
  fclose(file);
  return size;
}

static uint8_t *ram(uint16_t addr) {
  return addr < 0xE000 ? &p08.main_ram[addr - 0x2000]
                       : &p08.auto_ram[addr - 0xE000];
}

/* The top window is a dialog: FLAG_MODAL, see desk08.A08 */
static bool modal(void) {
  int count = *ram(at.window_count);
  if (count == 0) {
    return false;
  }
  const uint8_t *top = ram(at.window_list + (count - 1) * 2);
  return ram(top[0] << 8 | top[1])[4] & 2;
}

/* Runs until the system has been waiting for 8 frames */
static bool settle(void) {
  int waiting = 0;
  for (int i = 0; i < 6000; i++) {
    P08_run_frame(&p08);
    bool waits = p08.cpu.reg_prg >= at.wait_event &&
                 p08.cpu.reg_prg < at.wait_end &&
                 *ram(at.pointer_busy) == 0;
    waiting = waits ? waiting + 1 : 0;
    if (waiting == 8) {
      return true;
    }
  }
  printf("The system does not wait for events, PRG = %04X\n",
         p08.cpu.reg_prg);
  failures++;
  return false;
}

static void press(uint8_t key) {
  P08_press_key(&p08, key);
  settle();
}

static void menu(int number, int item) { /* Lines do not count */
  P08_press_key(&p08, P08_KEY_F1 + 9);
  for (int i = 0; i < 10; i++) {
    P08_run_frame(&p08);
  }
  int downs = number ? item : item + 1;
  for (int i = 0; i < number + downs; i++) {
    P08_press_key(&p08, i < number ? P08_KEY_RIGHT : P08_KEY_DOWN);
    for (int j = 0; j < 10; j++) {
      P08_run_frame(&p08);
    }
  }
  press(P08_KEY_ENTER);
}

#define OPEN() menu(1, 0)
#define NEW_FOLDER() menu(1, 1)
#define RENAME() menu(1, 2)
#define DELETE() menu(1, 3)
#define PUT_BACK() menu(1, 4)
#define EMPTY_TRASH() menu(1, 5)
#define FREE_SPACE() menu(1, 6)
#define CUT() menu(2, 0)
#define COPY() menu(2, 1)
#define PASTE() menu(2, 2)
#define SELECT_ALL() menu(2, 3)
#define VIEW(icons) menu(3, icons)
#define DRIVE(number) menu(3, 2 + (number))

static void write_text(const char *text) {
  for (int i = 0; i < 20; i++) {
    press(P08_KEY_BACKSPACE);
  }
  while (*text) {
    press(*text++);
  }
}

static void click(int x, int y) {
  for (int i = 0; i < 9; i++) {
    P08_set_mouse(&p08, x, y, i / 3 == 1);
    P08_run_frame(&p08);
  }
}

static uint8_t *pane(void) { /* The selected one */
  return ram(*ram(at.pane) << 8);
}

static uint8_t *entry(int number) {
  int drive = *ram(at.pane) - 0x78;
  return ram(0x7C00 + drive * 0xC00 + number * 32);
}

static int count(void) { return pane()[13]; }
static bool asking(void) { return modal(); }
static int windows(void) { return *ram(at.window_count); }

static bool select_name(const char *name) {
  for (int i = 0; i < count(); i++) {
    if (strcmp((char *)entry(i), name) == 0) {
      while (pane()[15] < i) {
        press(P08_KEY_DOWN);
      }
      while (pane()[15] > i) {
        press(P08_KEY_UP);
      }
      return true;
    }
  }
  return false;
}

static FS08 disk(int drive) {
  FS08 fs;
  uint8_t *data = drive == 2 ? p08.hard_data : p08.floppy_data[drive];
  FS08_open(&fs, data, drive == 2 ? P08_HARD_SIZE : P08_DISK_SIZE);
  return fs;
}

/* The bytes of the test files depend on their size */
static uint8_t byte_of(uint32_t size, uint32_t place) {
  return place * 7 + place / 251 + size;
}

static uint8_t buffer[P08_DISK_SIZE];

static void add_file(FS08 *fs, const char *path, uint32_t size) {
  for (uint32_t i = 0; i < size; i++) {
    buffer[i] = byte_of(size, i);
  }
  if (FS08_write(fs, path, buffer, size) != FS08_OK) {
    printf("Cannot add %s\n", path);
    exit(1);
  }
}

static bool good_file(int drive, const char *path, uint32_t size) {
  FS08 fs = disk(drive);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.size != size ||
      file.type != 'T') {
    return false;
  }
  FS08_read(&fs, &file, buffer);
  for (uint32_t i = 0; i < size; i++) {
    if (buffer[i] != byte_of(size, i)) {
      return false;
    }
  }
  return true;
}

static bool exists(int drive, const char *path) {
  FS08 fs = disk(drive);
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK;
}

static void report(const char *problem) { printf("  %s\n", problem); }

static bool no_damage(void) {
  int problems = 0;
  for (int drive = 0; drive < 3; drive++) {
    FS08 fs = disk(drive);
    problems += FS08_check(&fs, report);
  }
  return problems == 0;
}

/* The list of the window is the same as the folder on the disk */
static bool same_list(const char *path) {
  FS08 fs = disk(*ram(at.pane) - 0x78);
  FS08_Entry where;
  FS08_Entry file;
  uint32_t position = 0;
  int number = 0;
  if (FS08_find(&fs, path, &where) != FS08_OK) {
    return false;
  }
  while (FS08_next(&fs, &where, &position, &file)) {
    const uint8_t *shown = entry(number++);
    if (number > count() || strcmp((const char *)shown, file.name) != 0 ||
        shown[21] != file.type ||
        (uint32_t)(shown[24] << 16 | shown[25] << 8 | shown[26]) !=
            file.size) {
      return false;
    }
  }
  return number == count();
}

static const uint32_t sizes[] = {0,    1,    511,  512,  513,   1023, 1024,
                                 1025, 1536, 2048, 5000, 65536, 70001};
#define SIZES (sizeof(sizes) / sizeof(sizes[0]))

static void turn_on(P08_Model model) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  /* Desk08 is always on the hard drive, so this has its speed */
  p08.drives[0].sector_cycles = P08_HARD_SECTOR_CYCLES;

  FS08 fs;
  FS08_format(hard, sizeof(hard), "Hard");
  P08_insert_disk(&p08, 2, hard, sizeof(hard), false);
  FS08_format(p08.floppy_data[1], P08_DISK_SIZE, "Files");
  memcpy(buffer, p08.floppy_data[1], P08_DISK_SIZE);
  static uint8_t files[P08_DISK_SIZE];
  memcpy(files, buffer, sizeof(files));
  FS08_open(&fs, files, sizeof(files));
  for (size_t i = 0; i < SIZES; i++) {
    char name[24];
    snprintf(name, sizeof(name), "File %u.T08", (unsigned)sizes[i]);
    add_file(&fs, name, sizes[i]);
  }
  FS08_create_folder(&fs, "Folder");
  add_file(&fs, "Folder/Inside.T08", 100);
  P08_insert_disk(&p08, 1, files, sizeof(files), false);
  P08_set_mouse(&p08, 160, 190, 0);
  for (int i = 0; i < 400; i++) { /* AUTO and DOS */
    P08_run_frame(&p08);
  }
  settle();
  settle();
}

/* The screen after an operation must be the same as after everything is drawn
   again: every window is closed and opened by F6 */
static void test_screen(P08_Model model) {
  static uint8_t before[16000];
  turn_on(model);
  uint8_t *vram = model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  size_t size = model == P08_MODEL_2 ? 16000 : 8000;
  P08_set_mouse(&p08, 319, 199, 0);
  DRIVE(0);
  DRIVE(1);
  static const int items[] = {0, 1, 2, 3, 4, 5, 6, 10, 11, 12, 13, 21,
                              20, 22, 23, 24};
  for (size_t i = 0; i < sizeof(items) / sizeof(items[0]); i++) {
    menu(1 + items[i] / 10, items[i] % 10);
    if (asking()) {
      press(P08_KEY_ESCAPE);
    }
    if (i == 0) {
      DRIVE(2);
      DRIVE(1);
    }
    memcpy(before, vram, size);
    for (int j = 0; j < windows(); j++) {
      press(P08_KEY_F1 + 5);
    }
    CHECK(memcmp(before, vram, size) == 0);
  }

  /* An own menu is opened and cancelled over the windows */
  memcpy(before, vram, size);
  for (int i = 0; i < 4; i++) {
    P08_press_key(&p08, P08_KEY_F1 + 9);
    for (int j = 0; j < i; j++) {
      P08_press_key(&p08, P08_KEY_RIGHT);
    }
    P08_press_key(&p08, P08_KEY_DOWN);
    P08_press_key(&p08, P08_KEY_ESCAPE);
    settle();
    CHECK(memcmp(before, vram, size) == 0);
  }
}

static void test_open(P08_Model model) {
  turn_on(model);

  /* Mouse: one click selects, two open */
  CHECK(windows() == 1 && same_list(""));
  click(60, 48);
  settle();
  CHECK(pane()[15] == 1);
  for (int i = 0; i < 40; i++) {
    P08_run_frame(&p08);
  }
  click(60, 48);
  settle();
  CHECK(same_list("")); /* That was slow, so it is not a double click */
  for (int i = 0; i < 260; i++) { /* ticks is the same again soon */
    P08_run_frame(&p08);
  }
  click(60, 48);
  settle();
  CHECK(same_list(""));
  for (int i = 0; i < 40; i++) {
    P08_run_frame(&p08);
  }
  click(60, 48);
  click(60, 48);
  settle();
  CHECK(same_list("Apps"));
  CHECK(strcmp((char *)pane() + 16, "A: Apps") == 0);

  /* A program, and back to the same folder */
  CHECK(select_name("Demo.G08"));
  press(P08_KEY_ENTER);
  CHECK(windows() == 2);
  menu(0, 2);
  settle();
  CHECK(windows() == 1 && *ram(at.pane) == 0x78 && same_list("Apps"));
  press(P08_KEY_BACKSPACE);
  CHECK(same_list(""));
  press(P08_KEY_BACKSPACE);
  CHECK(same_list(""));
  CHECK(strcmp((char *)pane() + 16, "A: Main folder") == 0);

  /* More windows, the close box */
  DRIVE(1);
  CHECK(windows() == 2 && same_list(""));
  DRIVE(2);
  CHECK(windows() == 3 && count() == 0);
  OPEN(); /* Nothing is selected */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  DRIVE(0);
  CHECK(windows() == 3 && *ram(at.pane) == 0x78);
  click(11, 26);
  settle();
  CHECK(windows() == 2);

  /* Every file can be reached, the list scrolls */
  DRIVE(1);
  int last = count() - 1;
  for (int i = 0; i < last; i++) {
    press(P08_KEY_DOWN);
    CHECK(pane()[15] >= pane()[14] && pane()[15] < pane()[14] + 10);
  }
  CHECK(pane()[15] == last && pane()[14] == last - 9);
  press(P08_KEY_DOWN);
  CHECK(pane()[15] == last);
  press(P08_KEY_LEFT);
  press(P08_KEY_LEFT);
  CHECK(pane()[15] == 0 && pane()[14] == 0);
  press(P08_KEY_RIGHT);
  CHECK(pane()[15] == 10 && pane()[14] == 1);

  /* A text is opened by the editor */
  CHECK(select_name("File 5000.T08"));
  press(P08_KEY_ENTER);
  settle();
  CHECK(windows() == 1 && !asking());
  menu(0, 5);
  settle();
  CHECK(windows() == 1 && *ram(at.pane) == 0x79 && same_list(""));
  CHECK(select_name("Folder"));
  press(P08_KEY_ENTER);
  CHECK(same_list("Folder"));

  /* The disk was changed: the folder is not on this one */
  P08_eject_disk(&p08, 1);
  DRIVE(1);
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  P08_insert_disk(&p08, 1, image, sizeof(image), false);
  DRIVE(1);
  CHECK(!asking() && same_list(""));

  /* Not a disk with files */
  memset(buffer, 0, sizeof(buffer));
  P08_insert_disk(&p08, 1, buffer, sizeof(buffer), false);
  DRIVE(1);
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(!asking());
}

static void test_copy(P08_Model model) {
  turn_on(model);
  PASTE(); /* Nothing was copied */
  CHECK(asking());
  press(P08_KEY_ESCAPE);

  /* Every size from the floppy to the hard drive */
  DRIVE(2);
  for (size_t i = 0; i < SIZES; i++) {
    char name[24];
    snprintf(name, sizeof(name), "File %u.T08", (unsigned)sizes[i]);
    DRIVE(1);
    CHECK(select_name(name));
    COPY();
    DRIVE(2);
    PASTE();
    CHECK(!asking() && good_file(2, name, sizes[i]) && same_list(""));
  }
  CHECK(no_damage());

  /* The name is used: a new one, or cancel */
  PASTE();
  CHECK(asking());
  press(P08_KEY_ENTER); /* The same again */
  CHECK(asking());
  write_text("Second");
  press(P08_KEY_ENTER);
  CHECK(!asking() && good_file(2, "Second.T08", 70001) && same_list(""));
  CHECK(good_file(2, "File 70001.T08", 70001));
  PASTE();
  press(P08_KEY_ESCAPE);
  CHECK(!asking() && same_list(""));

  /* Into a folder, from the hard drive to a floppy */
  CHECK(select_name("File 65536.T08"));
  COPY();
  DRIVE(0);
  CHECK(select_name("Apps"));
  press(P08_KEY_ENTER);
  PASTE();
  CHECK(good_file(0, "Apps/File 65536.T08", 65536) && same_list("Apps"));

  /* Until the disk is full. The half of the last one must disappear. */
  int copies = 0;
  FS08 floppy = disk(0);
  int possible = FS08_free_space(&floppy) / 65536;
  for (; copies < 10; copies++) {
    char name[24];
    snprintf(name, sizeof(name), "Copy %d", copies);
    FS08 fs = disk(0);
    uint32_t space = FS08_free_space(&fs);
    PASTE();
    write_text(name);
    press(P08_KEY_ENTER);
    if (asking()) { /* The disk is full */
      press(P08_KEY_ESCAPE);
      fs = disk(0);
      CHECK(space < 65536 && FS08_free_space(&fs) >= space - 512);
      CHECK(!exists(0, "Apps/Copy 10.T08") && same_list("Apps"));
      snprintf(name, sizeof(name), "Apps/Copy %d.T08", copies);
      CHECK(!exists(0, name));
      break;
    }
  }
  CHECK(copies == possible);
  CHECK(no_damage());

  /* The source is not there any more */
  DRIVE(2);
  CHECK(select_name("File 1024.T08"));
  COPY();
  DELETE();
  CHECK(asking());
  press(P08_KEY_ENTER);
  CHECK(!exists(2, "File 1024.T08") && same_list(""));
  PASTE();
  CHECK(asking());
  press(P08_KEY_ESCAPE);

  /* A folder with everything in it */
  FS08 fs = disk(1);
  FS08_create_folder(&fs, "Folder/Deep");
  FS08_create_folder(&fs, "Folder/Deep/Deeper");
  FS08_create_folder(&fs, "Folder/Empty");
  add_file(&fs, "Folder/Deep/One.T08", 3000);
  add_file(&fs, "Folder/Deep/Deeper/Two.T08", 1025);
  DRIVE(1);
  CHECK(select_name("Folder"));
  COPY();
  PASTE(); /* The name is used here */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  press(P08_KEY_ENTER);
  CHECK(same_list("Folder") && select_name("Deep"));
  PASTE(); /* Into itself */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  press(P08_KEY_ENTER);
  CHECK(same_list("Folder/Deep"));
  PASTE();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  DRIVE(2);
  PASTE();
  settle();
  CHECK(!asking() && same_list("") && windows() == 3);
  CHECK(good_file(2, "Folder/Inside.T08", 100) &&
        good_file(2, "Folder/Deep/One.T08", 3000) &&
        good_file(2, "Folder/Deep/Deeper/Two.T08", 1025) &&
        exists(2, "Folder/Empty"));
  CHECK(good_file(1, "Folder/Deep/Deeper/Two.T08", 1025));
  DRIVE(1); /* The other lists were read again */
  CHECK(same_list("Folder/Deep"));
  CHECK(no_damage());

  /* The disk gets full: nothing else is lost */
  DRIVE(2);
  CHECK(select_name("Folder"));
  fs = disk(0);
  static uint8_t filler[P08_DISK_SIZE];
  FS08_write(&fs, "Filler.W08", filler, FS08_free_space(&fs) - 3000);
  COPY();
  DRIVE(0);
  PASTE();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  settle();
  CHECK(!asking() && same_list("Apps") && no_damage());
  CHECK(good_file(2, "Folder/Deep/One.T08", 3000));

  /* Deleting it */
  DRIVE(2);
  CHECK(select_name("Folder"));
  DELETE();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(exists(2, "Folder/Deep/Deeper/Two.T08"));
  DELETE();
  press(P08_KEY_ENTER);
  settle();
  CHECK(!asking() && !exists(2, "Folder") && same_list(""));
  CHECK(good_file(2, "Second.T08", 70001));
  CHECK(no_damage());
}

static void test_change(P08_Model model) {
  turn_on(model);
  DRIVE(1);
  CHECK(select_name("File 5000.T08"));
  RENAME();
  CHECK(asking());
  write_text("Letter to friend");
    press(P08_KEY_ENTER);
  CHECK(good_file(1, "Letter to friend.T08", 5000) && same_list(""));
  CHECK(!exists(1, "File 5000.T08"));
  CHECK(strcmp((char *)entry(pane()[15]), "Letter to friend.T08") == 0);
  RENAME();
  write_text("File 512");
  press(P08_KEY_ENTER);
  CHECK(asking()); /* Used */
  press(P08_KEY_ESCAPE);
  RENAME();
  write_text("a/b");
  press(P08_KEY_ENTER);
  CHECK(asking()); /* Not a name */
  press(P08_KEY_ESCAPE);
  RENAME();
  press(P08_KEY_ESCAPE);
  CHECK(good_file(1, "Letter to friend.T08", 5000));

  DELETE();
  press(P08_KEY_ESCAPE);
  CHECK(exists(1, "Letter to friend.T08"));
  press(P08_KEY_DELETE);
  CHECK(asking());
  press(P08_KEY_ENTER);
  CHECK(!exists(1, "Letter to friend.T08") && same_list(""));

  CHECK(select_name("Folder"));
  press(P08_KEY_ENTER);
  CHECK(same_list("Folder"));
  CHECK(select_name(".."));
  DELETE();
  CHECK(asking());
  press(P08_KEY_ENTER); /* Only a message, nothing is deleted */
  RENAME();
  press(P08_KEY_ESCAPE);
  CHECK(same_list("Folder") && count() == 2);
  CHECK(select_name("Inside.T08"));
  DELETE();
  press(P08_KEY_ENTER);
  CHECK(count() == 1);
  press(P08_KEY_BACKSPACE);
  CHECK(select_name("Folder"));
  DELETE();
  press(P08_KEY_ENTER);
  CHECK(!asking() && !exists(1, "Folder") && same_list(""));

  /* Folders inside each other until the path is too long */
  DRIVE(2);
  char path[512] = "";
  int depth = 0;
  for (; depth < 12; depth++) {
    char name[24];
    snprintf(name, sizeof(name), "A folder - number %02d", depth);
    NEW_FOLDER();
    CHECK(asking());
    write_text(name);
    press(P08_KEY_ENTER);
    CHECK(!asking() && same_list(path));
    CHECK(select_name(name));
    press(P08_KEY_ENTER);
    if (asking()) {
      press(P08_KEY_ESCAPE);
      break;
    }
    strcat(path, *path ? "/" : "");
    strcat(path, name);
    CHECK(same_list(path));
  }
  CHECK(depth == 7 && same_list(path));
  for (int i = 0; i < depth; i++) {
    press(P08_KEY_BACKSPACE);
  }
  CHECK(same_list(""));

  FREE_SPACE();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(!asking());
  CHECK(no_damage());

  /* More files than what fits: the first 96 */
  FS08 fs = disk(2);
  for (int i = 0; i < 140; i++) {
    char name[24];
    snprintf(name, sizeof(name), "%d.T08", i);
    add_file(&fs, name, 1);
  }
  DRIVE(2);
  CHECK(count() == 96 && !asking());
  press(P08_KEY_LEFT);
  for (int i = 0; i < 14; i++) {
    press(P08_KEY_RIGHT);
  }
  CHECK(pane()[15] == 95 && pane()[14] == 86);
}

/* Only the selected file can change, wherever it is in the list */
static void test_right_file(P08_Model model) {
  turn_on(model);
  DRIVE(1);
  for (int round = 0; round < 2; round++) {
    for (int i = 0; count() > i; i += round == 0) {
      char name[24];
      char names[32][24];
      int before = count();
      for (int j = 0; j < before; j++) {
        strcpy(names[j], (char *)entry(j));
      }
      int chosen = round == 0 ? i : (before * 5 / 7) % before;
      strcpy(name, names[chosen]);
      if (strcmp(name, "Folder") == 0) {
        break; /* It is the last one, and not empty */
      }
      CHECK(select_name(name));
      if (round == 0) {
        RENAME();
        press('+');
      } else {
        DELETE();
      }
      press(P08_KEY_ENTER);
      CHECK(!asking() && same_list(""));
      CHECK(count() == before - round);
      for (int j = 0; j < before; j++) {
        char renamed[32];
        snprintf(renamed, sizeof(renamed), "%.20s+.T08", names[j]);
        CHECK(exists(1, names[j]) == (j != chosen));
        CHECK(exists(1, renamed) == (round == 0 && j == chosen));
      }
      if (failures) {
        return;
      }
    }
  }
  CHECK(no_damage());
}

/* Random keys and clicks: whatever happens, the disks must not be damaged, and
   the files must have the right content */
static void test_random(P08_Model model, int steps) {
  static const uint8_t keys[] = {
      P08_KEY_UP,    P08_KEY_DOWN,  P08_KEY_DOWN,  P08_KEY_LEFT, P08_KEY_RIGHT,
      P08_KEY_ENTER, P08_KEY_ENTER, P08_KEY_ENTER, 'a',          'b',
      P08_KEY_ESCAPE, P08_KEY_BACKSPACE, P08_KEY_F1 + 5};
  FS08 system; /* Without the programs that change files or do not wait */
  FS08_open(&system, image, sizeof(image));
  FS08_delete(&system, "Apps/Notepad.G08");
  FS08_delete(&system, "Apps/Settings.G08");
  FS08_delete(&system, "Apps/Snake.G08");
  FS08_delete(&system, "Apps/Paint.G08");
  turn_on(model);
  for (int i = 0; i < steps && !failures; i++) {
    int action = rand() % 10;
    if (action < 5) {
      press(keys[rand() % sizeof(keys)]);
    } else if (action < 8 && !asking() && windows() < 4) {
      int number = rand() % 16;
      if (number < 7) {
        menu(1, number);
      } else if (number < 11) {
        menu(2, number - 7);
      } else {
        menu(3, number - 11);
      }
    } else {
      /* Not on the bar: a menu would stay open */
      click(rand() % 320, 13 + rand() % 187);
      settle();
    }
    if (i % 20 == 19) {
      for (int drive = 1; drive < 3; drive++) {
        FS08 fs = disk(drive);
        FS08_Entry where;
        FS08_Entry file;
        uint32_t position = 0;
        FS08_find(&fs, "", &where);
        while (FS08_next(&fs, &where, &position, &file)) {
          if (file.type == 'T') {
            CHECK(good_file(drive, file.name, file.size));
          }
        }
      }
      CHECK(no_damage());
      if (failures) {
        printf("After step %d\n", i);
      }
    }
  }
}

/*------------------------ Selecting, moving, the trash ----------------------*/

/* The numbers of the selected entries, with a space after each */
static bool selected(const char *numbers) {
  char now[500] = "";
  for (int i = 0; i < count(); i++) {
    if (entry(i)[31]) {
      sprintf(now + strlen(now), "%d ", i);
    }
  }
  if (strcmp(now, numbers) != 0) {
    printf("  selected: %s\n", now);
  }
  return strcmp(now, numbers) == 0;
}

static void press_with(uint8_t mods, uint8_t key) {
  P08_set_mods(&p08, mods);
  press(key);
  P08_set_mods(&p08, 0);
}

static void click_with(uint8_t mods, int x, int y) {
  P08_set_mods(&p08, mods);
  click(x, y);
  settle();
  P08_set_mods(&p08, 0);
  for (int i = 0; i < 40; i++) { /* It is not a double click */
    P08_run_frame(&p08);
  }
}

static void drag(int x0, int y0, int x1, int y1) {
  for (int i = 0; i <= 30; i++) {
    int step = i < 5 ? 0 : i > 20 ? 15 : i - 5;
    P08_set_mouse(&p08, x0 + (x1 - x0) * step / 15, y0 + (y1 - y0) * step / 15,
                  i > 1 && i < 30);
    P08_run_frame(&p08);
  }
  settle();
}

/* A new folder that is opened */
static void make_folder(const char *name) {
  NEW_FOLDER();
  write_text(name);
  press(P08_KEY_ENTER);
  CHECK(select_name(name));
  press(P08_KEY_ENTER);
  CHECK(!asking());
}

static void test_selecting(P08_Model model) {
  turn_on(model);
  DRIVE(1); /* 13 files, then Folder. The window is at 16, 36. */
  CHECK(selected("0 "));
  press(P08_KEY_DOWN);
  press_with(P08_MOD_SHIFT, P08_KEY_DOWN);
  press_with(P08_MOD_SHIFT, P08_KEY_DOWN);
  CHECK(selected("1 2 3 "));
  press_with(P08_MOD_SHIFT, P08_KEY_UP);
  CHECK(selected("1 2 "));
  press_with(P08_MOD_SHIFT, P08_KEY_PAGE_DOWN);
  CHECK(selected("1 2 3 4 5 6 7 8 9 10 11 12 ") && pane()[14] == 3);
  press(P08_KEY_PAGE_UP);
  CHECK(selected("2 ") && pane()[14] == 2);
  press(P08_KEY_UP);
  press(P08_KEY_UP);
#define ROW(number) (36 + 12 + 3 + 5 + (number) * 10)
  click_with(0, 60, ROW(4));
  CHECK(selected("4 "));
  click_with(P08_MOD_CONTROL, 60, ROW(1));
  click_with(P08_MOD_CONTROL, 60, ROW(7));
  CHECK(selected("1 4 7 "));
  click_with(P08_MOD_CONTROL, 60, ROW(4));
  CHECK(selected("1 7 "));
  click_with(P08_MOD_SHIFT, 60, ROW(6));
  CHECK(selected("4 5 6 "));
  click_with(0, 60, ROW(5)); /* Only that one after the button is released */
  CHECK(selected("5 "));
  press_with(P08_MOD_CONTROL, 'A' - 0x40);
  CHECK(selected("0 1 2 3 4 5 6 7 8 9 10 11 12 13 "));
  press('f'); /* Letters: the next name after number 5 */
  CHECK(selected("6 "));
  for (int i = 0; i < 8; i++) {
    press('F');
  }
  CHECK(selected("0 "));

  /* The scroll bar: an arrow and the end */
  click_with(0, 16 + 28 * 8 + 4, 36 + 12 + 3 + 95);
  CHECK(pane()[14] == 1 && selected("0 "));
  drag(16 + 28 * 8 + 4, 36 + 12 + 3 + 14 + 72 / 4, 16 + 28 * 8 + 4, 190);
  CHECK(pane()[14] == 4);
  press(P08_KEY_DOWN); /* The keys are for the list again */
  CHECK(selected("1 ") && pane()[14] == 1);

  /* Icons: 3 in a row, 3 rows */
  VIEW(1);
  CHECK(pane()[208] == 3 && pane()[209] == 3 && selected("1 "));
  press(P08_KEY_RIGHT);
  press(P08_KEY_DOWN);
  CHECK(selected("5 "));
  press(P08_KEY_LEFT);
  press(P08_KEY_UP);
  CHECK(selected("1 "));
  press(P08_KEY_PAGE_DOWN);
  CHECK(selected("10 ") && pane()[14] == 3);
  click_with(0, 16 + 8 + 2 * 72 + 30, 36 + 12 + 3 + 32 + 10);
  CHECK(selected("8 "));

  /* A bigger window, then a small one */
  drag(16 + 29 * 8 + 4, 36 + 118 - 4, 16 + 34 * 8 + 4, 36 + 118 + 36);
  CHECK(pane()[2] == 35 && pane()[208] == 3 && pane()[209] == 4);
  drag(16 + 34 * 8 + 4, 36 + pane()[3] - 4, 16 + 13 * 8, 36 + 58);
  CHECK(pane()[208] == 1 && pane()[209] >= 1 && selected("8 "));
  VIEW(0);
  CHECK(pane()[208] == 1 && pane()[209] == (pane()[3] - 18) / 10);
  CHECK(selected("8 ") && pane()[14] <= 8);
}

static void test_moving(P08_Model model) {
  turn_on(model);
  FS08 fs = disk(1);
  for (int i = 0; i < 40; i++) {
    char name[30];
    sprintf(name, "Folder/Number %d.T08", i);
    add_file(&fs, name, 100 + i);
  }

  /* All the 42 files, to the hard drive */
  DRIVE(1);
  CHECK(select_name("Folder"));
  press(P08_KEY_ENTER);
  SELECT_ALL();
  CHECK(!entry(0)[31] && entry(1)[31] && entry(41)[31]); /* Not ".." */
  COPY();
  DRIVE(2);
  PASTE();
  CHECK(!asking() && same_list("") && count() == 41);
  for (int i = 0; i < 40; i++) {
    char name[30];
    sprintf(name, "Number %d.T08", i);
    CHECK(good_file(2, name, 100 + i));
  }
  CHECK(good_file(2, "Inside.T08", 100) && good_file(1, "Folder/Inside.T08", 100));

  /* Cutting, on the same drive and to another one */
  CHECK(select_name("Number 3.T08"));
  press_with(P08_MOD_SHIFT, P08_KEY_DOWN);
  press_with(P08_MOD_SHIFT, P08_KEY_DOWN);
  CUT();
  make_folder("New");
  PASTE();
  CHECK(!asking() && same_list("New") && count() == 4);
  CHECK(good_file(2, "New/Number 4.T08", 104) && !exists(2, "Number 4.T08") &&
        exists(2, "Number 6.T08"));
  PASTE(); /* It was cut, so only once */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  press(P08_KEY_BACKSPACE);
  CHECK(select_name("New"));
  CUT();
  press(P08_KEY_ENTER);
  PASTE(); /* Into itself */
  CHECK(asking() && exists(2, "New/Number 5.T08"));
  press(P08_KEY_ESCAPE);
  press(P08_KEY_BACKSPACE);
  CHECK(select_name("New"));
  CUT();
  DRIVE(1);
  press(P08_KEY_BACKSPACE);
  PASTE();
  CHECK(!asking() && same_list("") && !exists(2, "New"));
  CHECK(good_file(1, "New/Number 5.T08", 105) && no_damage());

  /* The mouse: into a folder of the window, and up again. The names are at 24, 48 + 3. */
  CHECK(select_name("File 0.T08"));
  press_with(P08_MOD_SHIFT, P08_KEY_DOWN);
  press(P08_KEY_PAGE_DOWN);
  press(P08_KEY_PAGE_DOWN); /* New is the last one, File 0 is not visible now */
  CHECK(pane()[14] == 5);
  drag(60, ROW(2), 60, ROW(9)); /* File 5000 to New */
  settle();
  CHECK(!asking() && !exists(1, "File 1025.T08") &&
        good_file(1, "New/File 1025.T08", 1025) && same_list(""));
  CHECK(select_name("New"));
  press(P08_KEY_ENTER);
  drag(60, ROW(1), 60, ROW(0)); /* To ".." */
  CHECK(!asking() && good_file(1, "Number 3.T08", 103) &&
        !exists(1, "New/Number 3.T08") && same_list("New"));

  /* To the window of another drive: a copy, or with Shift not. A is above B. */
  drag(60, ROW(1), 60, 26);
  CHECK(!asking() && good_file(0, "Number 4.T08", 104) &&
        good_file(1, "New/Number 4.T08", 104));
  CHECK(*ram(at.pane) == 0x79 && same_list("New"));
  P08_set_mods(&p08, P08_MOD_SHIFT);
  click(60, ROW(1)); /* A selection with Shift */
  settle();
  P08_set_mods(&p08, 0);
  press(P08_KEY_UP);
  press(P08_KEY_DOWN);
  P08_set_mouse(&p08, 60, ROW(2), 0);
  for (int i = 0; i < 60; i++) {
    P08_run_frame(&p08);
    P08_set_mouse(&p08, 60, i < 30 ? ROW(2) : 26, i > 3 && i < 55);
    P08_set_mods(&p08, i > 20 ? P08_MOD_SHIFT : 0);
  }
  settle();
  P08_set_mods(&p08, 0);
  CHECK(!asking() && good_file(0, "Number 5.T08", 105) &&
        !exists(1, "New/Number 5.T08"));
  drag(60, ROW(1), 300, 100); /* Nowhere */
  CHECK(!asking() && good_file(1, "New/Number 4.T08", 104) && no_damage());
}

static void test_trash(P08_Model model) {
  turn_on(model); /* Desk08 is on drive A here, so that has the trash */
  FS08 fs = disk(0);
  FS08_create_folder(&fs, "Mine");
  FS08_create_folder(&fs, "Mine/Deep");
  add_file(&fs, "Mine/One.T08", 1000);
  add_file(&fs, "Mine/Two.T08", 2000);
  add_file(&fs, "Mine/Deep/Three.T08", 3000);
  DRIVE(0);
  CHECK(select_name("Mine"));
  press(P08_KEY_ENTER);
  PUT_BACK(); /* Not in the trash */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  SELECT_ALL();
  press(P08_KEY_DELETE); /* There is no question, it is not lost */
  CHECK(!asking() && same_list("Mine") && count() == 1);
  CHECK(good_file(0, "Trash/One.T08", 1000) &&
        good_file(0, "Trash/Deep/Three.T08", 3000) && no_damage());

  /* Another one with the same name: the old one can be kept */
  fs = disk(0);
  add_file(&fs, "Mine/One.T08", 111);
  DRIVE(0);
  CHECK(select_name("One.T08"));
  DELETE();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  settle();
  CHECK(!asking() && good_file(0, "Trash/One.T08", 1000) &&
        good_file(0, "Mine/One.T08", 111));
  CHECK(select_name("One.T08"));
  DELETE();
  press(P08_KEY_ENTER);
  settle();
  CHECK(!asking() && good_file(0, "Trash/One.T08", 111) &&
        !exists(0, "Mine/One.T08") && same_list("Mine"));

  /* Back to the same folder */
  press(P08_KEY_BACKSPACE);
  CHECK(select_name("Trash"));
  DELETE(); /* The trash itself */
  CHECK(asking() && exists(0, "Trash/One.T08"));
  press(P08_KEY_ESCAPE);
  press(P08_KEY_ENTER);
  CHECK(same_list("Trash") && count() == 4);
  CHECK(select_name("Deep"));
  PUT_BACK();
  CHECK(!asking() && good_file(0, "Mine/Deep/Three.T08", 3000) &&
        !exists(0, "Trash/Deep"));

  /* That folder is not there any more: the main one is used */
  press(P08_KEY_BACKSPACE);
  CHECK(select_name("Mine"));
  DELETE();
  CHECK(!asking() && good_file(0, "Trash/Mine/Deep/Three.T08", 3000));
  CHECK(select_name("Trash"));
  press(P08_KEY_ENTER);
  CHECK(select_name("Mine"));
  DELETE();
  CHECK(asking());
  press(P08_KEY_ENTER);
  settle();
  CHECK(!exists(0, "Trash/Mine") && no_damage());
  CHECK(select_name("Two.T08"));
  PUT_BACK();
  CHECK(!asking() && good_file(0, "Two.T08", 2000) && no_damage());

  /* From here they are deleted, after a question. A full disk is not a problem. */
  fs = disk(0);
  add_file(&fs, "Trash/Four.T08", 4000);
  static uint8_t filler[P08_DISK_SIZE];
  FS08_write(&fs, "Filler.W08", filler, FS08_free_space(&fs));
  memcpy(filler, p08.floppy_data[0], sizeof(filler));
  P08_insert_disk(&p08, 0, filler, sizeof(filler), false);
  DRIVE(0);
  CHECK(select_name("Four.T08"));
  DELETE();
  CHECK(asking());
  press(P08_KEY_ENTER);
  CHECK(!asking() && !exists(0, "Trash/Four.T08") && same_list("Trash"));
  EMPTY_TRASH();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(exists(0, "Trash/One.T08"));
  EMPTY_TRASH();
  press(P08_KEY_ENTER);
  settle();
  CHECK(!asking() && !exists(0, "Trash/One.T08") && exists(0, "Trash") &&
        same_list("Trash") && no_damage());
}

int main(int argc, char *argv[]) {
  if (argc < 3) {
    printf("Usage: %s BUILD_FOLDER MODEL [PART] [SEED]\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  int part = argc > 3 ? atoi(argv[3]) : 0;
  srand(argc > 4 ? atoi(argv[4]) : 8);
  load("Tests/Files.K08", image, sizeof(image));
  at.wait_event = ADDRESS(desk08_kernel, wait_event);
  at.wait_end = ADDRESS(desk08_kernel, window_hit);
  at.pointer_busy = ADDRESS(desk08_kernel, pointer_busy);
  at.window_count = ADDRESS(desk08_kernel, window_count);
  at.window_list = ADDRESS(desk08_kernel, window_list);
  at.event = ADDRESS(files, event);
  at.pane = ADDRESS(files, pane);

  if (part == 0 || part == 1) {
    test_screen(model);
    test_open(model);
    test_change(model);
  }
  if (part == 0 || part == 2) {
    test_copy(model);
    test_right_file(model);
  }
  if (part == 0 || part == 4) {
    test_selecting(model);
    test_moving(model);
    test_trash(model);
  }
  if (part == 0 || part == 3) {
    test_random(model, 600);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
