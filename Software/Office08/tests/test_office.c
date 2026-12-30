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
| FILE        | test_office.c                                                  |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Office08: setup, Write, Sheet, Slides, Cards - test            |
+-------------+---------------------------------------------------------------*/

#include "../../API/tests/system_files.h"
#include "addresses.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static P08 p08;
static uint8_t buffer[P08_HARD_SIZE];
static const char *folder;
static int checks = 0;
static int failures = 0;

/*---------------------------------- Screen ----------------------------------*/

static void frames(int count) {
  while (count--) {
    P08_run_frame(&p08);
  }
}

/* Reads a row of the screen without the spaces at its end */
static const char *row(int number) {
  static char text[81];
  bool model_2 = p08.model == P08_MODEL_2;
  const uint8_t *vram = model_2 ? p08.g160.vram : p08.g020.vram;
  int scroll = model_2 ? p08.g160.scroll : p08.g020.scroll;
  int length = 0;
  for (int i = 0; i < 80; i++) {
    uint8_t c = vram[(number + scroll) % 25 * 80 + i] & 0x7F; /* Inverted */
    text[i] = c < 0x20 || c > 0x7E ? ' ' : c;
    if (text[i] != ' ') {
      length = i + 1;
    }
  }
  text[length] = '\0';
  return text;
}

static bool on_screen(const char *text) {
  for (int i = 0; i < 25; i++) {
    if (strstr(row(i), text)) {
      return true;
    }
  }
  return false;
}

static bool text_mode(void) {
  uint8_t mode = p08.model == P08_MODEL_2 ? p08.g160.mode : p08.g020.mode;
  return mode == 80;
}

/* The text of the last row that is not empty */
static const char *last_row(void) {
  for (int i = 24; i > 0; i--) {
    if (*row(i)) {
      return row(i);
    }
  }
  return row(0);
}

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    if (failures <= 5) {
      printf("FAIL line %d (model %d): %s\n", line, p08.model, what);
      for (int i = 0; i < 25 && text_mode(); i++) {
        if (*row(i)) {
          printf("  |%s\n", row(i));
        }
      }
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

/* Waits until the text is on the screen */
static bool wait_for(const char *text) {
  for (int i = 0; i < 3000; i++) {
    if (text_mode() && on_screen(text)) {
      return true;
    }
    frames(1);
  }
  return false;
}

/* The prompt is there, and nothing is running */
static bool wait_prompt(void) {
  for (int i = 0; i < 3000; i++) {
    const char *text = last_row();
    size_t length = strlen(text);
    if (text_mode() && length > 3 && text[1] == ':' && text[2] == '\\' &&
        text[length - 1] == '>') {
      return true;
    }
    frames(1);
  }
  return false;
}

static void type_text(const char *text) {
  for (; *text; text++) {
    P08_press_key(&p08, *text);
    frames(2);
  }
}

/*----------------------------------- Disks ----------------------------------*/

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

static FS08 disk(int drive) {
  FS08 fs;
  P08_Drive *d = &p08.drives[drive];
  memset(&fs, 0, sizeof(fs));
  if (FS08_open(&fs, d->data, drive == 2 ? P08_HARD_SIZE : P08_DISK_SIZE) !=
      FS08_OK) {
    printf("Drive %d has no file system\n", drive);
    exit(1);
  }
  return fs;
}

static bool exists(int drive, const char *path) {
  FS08 fs = disk(drive);
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK;
}

static bool same(int drive, const char *path, int other, const char *path_2) {
  static uint8_t data[2][100000];
  FS08 fs[2] = {disk(drive), disk(other)};
  FS08_Entry file[2];
  if (FS08_find(&fs[0], path, &file[0]) != FS08_OK ||
      FS08_find(&fs[1], path_2, &file[1]) != FS08_OK ||
      file[0].size != file[1].size || file[0].type != file[1].type) {
    return false;
  }
  FS08_read(&fs[0], &file[0], data[0]);
  FS08_read(&fs[1], &file[1], data[1]);
  return memcmp(data[0], data[1], file[0].size) == 0;
}

static void report(const char *problem) { printf("  %s\n", problem); }

static bool no_damage(void) {
  int problems = 0;
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    if (p08.drives[i].inserted) {
      FS08 fs = disk(i);
      problems += FS08_check(&fs, report);
    }
  }
  return problems == 0;
}

static void insert(int drive, const char *name) {
  load(name, buffer, P08_DISK_SIZE);
  P08_insert_disk(&p08, drive, buffer, P08_DISK_SIZE, false);
}

/*---------------------------------- Desk08 ----------------------------------*/

static struct {
  uint16_t wait_event, wait_end, pointer_busy, window_count, window_list;
  uint16_t app_count, pick_data;
  uint16_t sheet_row, sheet_col, cur_slide, cur, cards, shown_count;
} at;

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

static bool settle(void) {
  int waiting = 0;
  for (int i = 0; i < 6000; i++) {
    frames(1);
    bool waits = !text_mode() && p08.cpu.reg_prg >= at.wait_event &&
                 p08.cpu.reg_prg < at.wait_end && *ram(at.pointer_busy) == 0;
    waiting = waits ? waiting + 1 : 0;
    if (waiting == 8) {
      return true;
    }
  }
  printf("Desk08 does not wait, PRG = %04X\n", p08.cpu.reg_prg);
  return false;
}

/* 1 - 26 is a letter with Control, except Backspace, Tab and Enter */
static void press(uint8_t key) {
  bool control = key < 0x1B && key != '\b' && key != '\t' && key != '\n';
  uint8_t mods = p08.key_mods;
  if (control) {
    P08_set_mods(&p08, P08_MOD_CONTROL);
  }
  P08_press_key(&p08, key);
  settle();
  P08_set_mods(&p08, mods);
}

/* Selects an item, the lines between them are not counted */
static void menu_start(int number, int item) {
  P08_press_key(&p08, P08_KEY_F1 + 9);
  frames(10);
  int downs = number ? item : item + 1;
  for (int i = 0; i < number + downs; i++) {
    P08_press_key(&p08, i < number ? P08_KEY_RIGHT : P08_KEY_DOWN);
    frames(10);
  }
  P08_press_key(&p08, '\n');
}

static void menu(int number, int item) {
  menu_start(number, item);
  settle();
}

static bool asking(void) { return modal(); }
static int windows(void) { return *ram(at.window_count); }
static int apps(void) { return *ram(at.app_count); }
static const char *app_name(int i) { return (char *)ram(0x7000 + i * 32); }

/* The entry with this name in the window of drive C */
static bool select_name(const char *name) {
  const uint8_t *pane = ram(0x7A00);
  for (int i = 0; i < pane[13]; i++) {
    if (strcmp((char *)ram(0x7C00 + 2 * 0xC00 + i * 32), name) == 0) {
      for (int j = 0; j < 96 && pane[15] != i; j++) {
        press(pane[15] < i ? P08_KEY_DOWN : P08_KEY_UP);
      }
      return pane[15] == i;
    }
  }
  return false;
}

static bool desktop(void) { /* It is waiting, with its icons */
  return settle() && windows() == 0 && !asking() && apps() >= 3 &&
         strcmp(app_name(0), "Files.G08") == 0;
}

static bool open_app(const char *name) {
  for (int i = 0; i < apps(); i++) {
    if (strcmp(app_name(i), name) == 0) {
      for (int j = 0; j < 80 && *ram(0xF7F2) != i; j++) {
        press(*ram(0xF7F2) < i ? P08_KEY_RIGHT : P08_KEY_LEFT);
      }
      P08_press_key(&p08, '\n');
      frames(100);
      return settle() && windows() >= 1;
    }
  }
  return false;
}

/* DOS and Desk08, without and with Office08 */
static uint8_t desk_hard[P08_HARD_SIZE];
static uint8_t office_hard[P08_HARD_SIZE];

static void start(P08_Model model, const uint8_t *drive_c, const char *floppy) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 2, drive_c, P08_HARD_SIZE, false);
  P08_set_mouse(&p08, 319, 199, 0);
  CHECK(wait_for("DOS08 version 1.0"));
  CHECK(wait_prompt());
  if (floppy) {
    insert(0, floppy);
  }
}

static void write_file(FS08 *fs, const char *path, const void *data,
                       size_t size) {
  if (FS08_write(fs, path, data, size) != FS08_OK) {
    printf("Cannot write %s\n", path);
    exit(1);
  }
}

/* Copies a folder of a floppy, like its setup */
static void copy_folder(const char *image, const char *path, FS08 *to) {
  static uint8_t floppy[P08_DISK_SIZE];
  static uint8_t data[100000];
  char name[600];
  FS08 from;
  FS08_Entry entry;
  FS08_Entry entries[16];
  int count = 0;
  uint32_t position = 0;
  load(image, floppy, sizeof(floppy));
  FS08_open(&from, floppy, sizeof(floppy));
  FS08_find(&from, path, &entry);
  FS08_create_folder(to, path);
  while (count < 16 && FS08_next(&from, &entry, &position, &entries[count])) {
    count++;
  }
  for (int i = 0; i < count; i++) {
    snprintf(name, sizeof(name), "%s/%s", path, entries[i].name);
    if (entries[i].type == FS08_FOLDER) {
      if (entries[i].name[0] != '.') {
        copy_folder(image, name, to);
      }
      load(image, floppy, sizeof(floppy)); /* It is static */
    } else {
      FS08_read(&from, &entries[i], data);
      write_file(to, name, data, entries[i].size);
    }
  }
}

static void make_hard_drives(void) {
  FS08 fs;
  static uint8_t boot[8192];
  FS08_format(desk_hard, sizeof(desk_hard), "Hard drive");
  FS08_open(&fs, desk_hard, sizeof(desk_hard));
  FS08_install_boot(&fs, boot,
                    load("Programs/DOS08/Boot.O08", boot, sizeof(boot)));
  copy_folder("Release/Disks/DOS08.K08", "DOS", &fs);
  copy_folder("Release/Disks/Desk08.K08", "Desk08", &fs);
  memcpy(office_hard, desk_hard, sizeof(office_hard));
  FS08_open(&fs, office_hard, sizeof(office_hard));
  copy_folder("Release/Disks/Office08.K08", "Desk08", &fs);
}

static size_t read_file(const char *path, void *data, size_t max) {
  static uint8_t all[100000];
  FS08 fs = disk(2);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.size > sizeof(all)) {
    return 0;
  }
  FS08_read(&fs, &file, all);
  size_t size = file.size < max ? file.size : max;
  memcpy(data, all, size);
  return size;
}

#define DOCUMENTS "Desk08/Documents/"

static bool text_is(const char *path, const char *text) {
  static char data[100000];
  size_t size = read_file(path, data, sizeof(data) - 1);
  data[size] = '\0';
  if (strcmp(data, text) == 0) {
    return true;
  }
  printf("  %s:\n[%.1500s]\n  instead of:\n[%.1500s]\n", path, data, text);
  return false;
}

/*---------------------------------- Office ----------------------------------*/

/* Desk08 starts with this file in the folder of the documents */
static uint8_t with_file[P08_HARD_SIZE];

static void start_desk08(P08_Model model, const char *name, const void *data,
                         size_t size) {
  char path[64];
  memcpy(with_file, office_hard, sizeof(with_file));
  if (name) {
    FS08 fs;
    FS08_open(&fs, with_file, sizeof(with_file));
    snprintf(path, sizeof(path), DOCUMENTS "%s", name);
    write_file(&fs, path, data, size);
  }
  start(model, with_file, NULL);
  type_text("desk08\n");
  frames(100);
  CHECK(desktop());
}

/* From the desktop, with Files */
static void open_document(const char *name) {
  P08_press_key(&p08, 'c');
  frames(100);
  settle();
  if (strcmp((char *)ram(0x7A10), "C: Documents") != 0) {
    CHECK(select_name("Desk08"));
    press('\n');
    CHECK(select_name("Documents"));
    press('\n');
  }
  CHECK(select_name(name));
  P08_press_key(&p08, '\n');
  frames(150);
  CHECK(settle());
}

static void mods(uint8_t value) { P08_set_mods(&p08, value); }

static void write_text(const char *text) {
  for (; *text; text++) {
    press(*text);
  }
}

/* The answer to a question about a name */
static void write_name(const char *name) {
  write_text(name);
  press('\n');
}

static void save_with_name(int item, const char *name) {
  menu(0, item);
  write_name(name);
  if (asking()) { /* Replace it? */
    press('\n');
  }
  CHECK(!asking());
}

static void save(void) {
  menu(0, 2);
  CHECK(!asking() && windows() == 1);
}

/* Selects a file in the window of Open... */
static void open_file(const char *name) {
  menu(0, 1);
  for (int i = 0; i < 40; i++) {
    int place = ram(at.pick_data)[3] - *ram(ADDRESS(desk08_kernel, pick_first));
    if (place >= 0 && place < 8 &&
        strcmp((char *)ram(0x9C00 + place * 32), name) == 0) {
      break;
    }
    press(P08_KEY_DOWN);
  }
  press('\n');
  CHECK(!asking());
}

/* Prints, and returns the number of the pages. The hash of the dots shows if it
   is always the same. */
static uint32_t print_hash;

static int print_document(void) {
  int pages = 0;
  print_hash = 2166136261u;
  p08.page_printed = p08.document_printed = false;
  menu_start(0, 4);
  for (int i = 0; i < 60000; i++) {
    P08_run_frame(&p08);
    if (p08.page_printed) {
      pages++;
      p08.page_printed = false;
      for (size_t j = 0; j < sizeof(p08.printed_page); j++) {
        print_hash = (print_hash ^ p08.printed_page[j]) * 16777619u;
      }
      if (p08.document_printed) {
        settle();
        return pages;
      }
    }
  }
  return 0;
}

/*----------------------------------- Setup ----------------------------------*/

static void key(uint8_t code) {
  P08_press_key(&p08, code);
  frames(12);
}

static const char *const parts[] = {
    "Desk08/Apps/Write.G08",       "Desk08/Apps/Sheet.G08",
    "Desk08/Apps/Slides.G08",      "Desk08/Apps/Cards.G08",
    DOCUMENTS "Office letter.D08", DOCUMENTS "Office budget.S08",
    DOCUMENTS "Office talk.P08",   DOCUMENTS "Office people.C08",
    DOCUMENTS "Office chart.I08"};

/* Bits: which parts are there, and the same as on the floppy */
static int installed(void) {
  int result = 0;
  for (int i = 0; i < 9; i++) {
    result |= same(0, parts[i], 2, parts[i]) << i;
  }
  return result;
}

static void finish_setup(void) {
  CHECK(wait_for("Setup is ready to install"));
  key('\n');
  CHECK(wait_for("Office08 is installed."));
}

static uint8_t dummy[5000];

static void start_setup(const char *text) {
  type_text("a:install\n");
  CHECK(wait_for("Welcome to Office08!"));
  key('\n');
  CHECK(wait_for(text));
}

static void test_setup(P08_Model model) {
  static uint8_t drive[P08_HARD_SIZE];
  FS08 fs;

  /* Desk08 is missing */
  memcpy(drive, desk_hard, sizeof(drive));
  FS08_open(&fs, drive, sizeof(drive));
  FS08_delete(&fs, "Desk08/Desk08.E08");
  start(model, drive, "Release/Disks/Office08.K08");
  start_setup("Office08 needs Desk08 1.0 on the hard drive.");
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());

  /* The apps are not for an older Desk08 */
  memcpy(drive, desk_hard, sizeof(drive));
  FS08_open(&fs, drive, sizeof(drive));
  write_file(&fs, "Desk08/System/Desktop.G08", "G\x20", 2);
  start(model, drive, "Release/Disks/Office08.K08");
  start_setup("Office08 needs Desk08 1.0");
  key(0x1B);
  CHECK(wait_prompt());

  /* A newer minor version is good */
  memcpy(drive, desk_hard, sizeof(drive));
  FS08_open(&fs, drive, sizeof(drive));
  write_file(&fs, "Desk08/System/Desktop.G08", "G\x11", 2);
  start(model, drive, "Release/Disks/Office08.K08");
  start_setup("How would you like to install");

  /* Complete */
  memcpy(drive, desk_hard, sizeof(drive));
  FS08_open(&fs, drive, sizeof(drive));
  write_file(&fs, DOCUMENTS "Mine.T08", "Hello", 5);
  start(model, drive, "Release/Disks/Office08.K08");
  start_setup("How would you like to install");
  key('\n');
  CHECK(wait_for("Go back") && on_screen("Write, Sheet, "));
  CHECK(memcmp(p08.drives[2].data, drive, P08_HARD_SIZE) == 0);
  finish_setup();
  CHECK(installed() == 0x1FF && no_damage());
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  key('\n');
  frames(200);
  CHECK(desktop() && apps() == 12);
  for (int i = 0; i < 4; i++) {
    CHECK(open_app(strrchr(parts[i], '/') + 1));
    menu(0, i == 0 || i == 1 || i == 3 ? 6 : 5);
    frames(60);
    CHECK(desktop());
  }
  CHECK(no_damage());

  /* Upgrade: only what is there, and the changed example stays */
  memcpy(drive, p08.drives[2].data, sizeof(drive));
  FS08_open(&fs, drive, sizeof(drive));
  FS08_delete(&fs, "Desk08/Apps/Slides.G08");
  write_file(&fs, "Desk08/Apps/Write.G08", dummy, 3000);
  write_file(&fs, DOCUMENTS "Office letter.D08", "Changed", 7);
  start(model, drive, "Release/Disks/Office08.K08");
  start_setup("Office08 is already on the hard drive.");
  key('\n');
  finish_setup();
  CHECK(installed() == 0x1EB && no_damage());
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  CHECK(text_is(DOCUMENTS "Office letter.D08", "Changed"));
  CHECK(!exists(2, "Desk08/Apps/Slides.G08"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());

  /* Removing it: the documents and Desk08 stay */
  start_setup("Office08 is already on the hard drive.");
  key(P08_KEY_UP);
  key('\n');
  CHECK(wait_for("Setup will remove"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Office08 is removed."));
  CHECK(installed() == 0x1E0 && no_damage());
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  CHECK(text_is(DOCUMENTS "Mine.T08", "Hello") &&
        !exists(2, "Desk08/Swap 1.W08"));
  key('\n');
  CHECK(wait_prompt());

  /* Custom: only Sheet */
  start_setup("How would you like to install");
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Which parts") && on_screen("[X]  Examples"));
  for (int i = 0; i < 5; i++) {
    if (i != 1) {
      key(' ');
    }
    key(P08_KEY_DOWN);
  }
  CHECK(on_screen("[ ]  Examples") && on_screen("[X]  Sheet"));
  key('\n');
  CHECK(wait_for("Go back") && !on_screen("Write, "));
  finish_setup();
  CHECK((installed() & 0xF) == 2 && no_damage());
  CHECK(text_is(DOCUMENTS "Office letter.D08", "Changed"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());

  /* The hard drive is full */
  fs = disk(2);
  static uint8_t filler[P08_HARD_SIZE];
  write_file(&fs, "Filler.W08", filler, FS08_free_space(&fs) - 90000);
  start_setup("Office08 is already");
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Which parts"));
  key('\n');
  CHECK(wait_for("There is not enough space"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && no_damage());
}

/*----------------------------------- Write ----------------------------------*/

#define MAX_TEXT 6000

/* Random keys, compared with a simple model of the text */
static void test_write(P08_Model model, int count) {
  static char text[MAX_TEXT + 1];
  static char clip[MAX_TEXT + 1];
  int length = 0;
  int cursor = 0;
  int anchor = -1;
  clip[0] = '\0';
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Write.G08"));
  for (int i = 0; i < count; i++) {
    int action = rand() % 100;
    bool shift = rand() % 4 == 0;
    char added[MAX_TEXT + 1] = "";
    int from = cursor;
    int to = cursor;
    bool change = false;
    if (action < 55) {
      added[0] = action < 12   ? ' '
                 : action < 16 ? '\n'
                               : (char)('a' + rand() % 26);
      press(added[0]);
      change = true;
    } else if (action < 62) {
      press(P08_KEY_BACKSPACE);
      from = anchor < 0 && cursor > 0 ? cursor - 1 : cursor;
      change = true;
    } else if (action < 66) {
      press(0x7F);
      to = anchor < 0 && cursor < length ? cursor + 1 : cursor;
      change = true;
    } else if (action < 92) {
      uint8_t code = action < 80 ? P08_KEY_LEFT : P08_KEY_RIGHT;
      for (int j = rand() % 12; j >= 0; j--) {
        mods(shift);
        press(code);
        if (!shift) {
          anchor = -1;
        } else if (anchor < 0) {
          anchor = cursor;
        }
        cursor += code == P08_KEY_LEFT ? -(cursor > 0) : cursor < length;
      }
      mods(0);
    } else if (action < 95) {
      press('C' - 0x40);
      if (anchor >= 0) {
        int first = anchor < cursor ? anchor : cursor;
        int size = abs(anchor - cursor);
        memcpy(clip, text + first, size);
        clip[size] = '\0';
      }
    } else if (action < 97) {
      press('X' - 0x40);
      if (anchor >= 0) {
        int first = anchor < cursor ? anchor : cursor;
        int size = abs(anchor - cursor);
        memcpy(clip, text + first, size);
        clip[size] = '\0';
        change = true;
      }
    } else if (*clip) {
      press('V' - 0x40);
      strcpy(added, clip);
      change = true;
    }
    if (change) {
      if (anchor >= 0) {
        from = anchor < cursor ? anchor : cursor;
        to = anchor < cursor ? cursor : anchor;
        anchor = -1;
      }
      int size = (int)strlen(added);
      memmove(text + from + size, text + to, length - to + 1);
      memcpy(text + from, added, size);
      length += size - (to - from);
      cursor = from + size;
    }
    if (length > MAX_TEXT - 500) {
      break;
    }
  }
  save_with_name(3, "Test");
  CHECK(text_is(DOCUMENTS "Test.D08", text) && no_damage());

  /* Bold letters, a title and a list are codes in the file, not in the text */
  press('A' - 0x40);
  press(0x7F);
  write_text("Title\nOne ");
  press('B' - 0x40);
  write_text("two");
  press('B' - 0x40);
  write_text(" three");
  save();
  static char data[100];
  size_t size = read_file(DOCUMENTS "Test.D08", data, sizeof(data));
  CHECK(size == 21 && memcmp(data, "Title\nOne \1two\1 three", 21) == 0);
  save_with_name(5, "Plain");
  CHECK(text_is(DOCUMENTS "Plain.T08", "Title\nOne two three"));
  CHECK(print_document() == 1);
  menu(0, 6);
  frames(60);
  CHECK(desktop());

  open_document("Office letter.D08");
  CHECK(print_document() >= 1);
  printf("The letter: %08X\n", print_hash);
  menu(0, 6);
  frames(100);
  settle();
  CHECK(windows() == 1 && no_damage());
}

/*----------------------------------- Sheet ----------------------------------*/

#define ROWS 14
#define COLUMNS 6
#define TOO_BIG                                                                \
  1000000000000LL /* The numbers have 4 digits after the point                 \
                   */

typedef struct Value {
  bool error;
  bool number; /* Not a text or an empty cell */
  long long value;
} Value;

static Value results[ROWS][COLUMNS];
static char formula[4000];

static void put_text(const char *text) { strcat(formula, text); }

static Value result(long long value) {
  Value v = {llabs(value) >= TOO_BIG, true, value};
  return v;
}

/* Writes a random expression to formula, and calculates it. Only the cells in
   ready are used. */
static Value expression(int depth, bool ready[ROWS][COLUMNS]);

static Value number(void) {
  char text[32];
  long long value = rand() % 2 ? rand() % 100 * 10000LL : rand() % 1000000;
  int length =
      snprintf(text, sizeof(text), "%lld.%04lld", value / 10000, value % 10000);
  while (text[length - 1] == '0') {
    text[--length] = '\0';
  }
  if (text[length - 1] == '.') {
    text[--length] = '\0';
  }
  put_text(text);
  return result(value);
}

static void put_cell(int row_number, int column) {
  char text[16];
  snprintf(text, sizeof(text), "%s%c%s%d", rand() % 5 ? "" : "$",
           (rand() % 4 ? 'A' : 'a') + column, rand() % 5 ? "" : "$",
           row_number + 1);
  put_text(text);
}

/* The next value of SUM, AVERAGE, MIN, MAX or COUNT */
static void take_value(int kind, Value v, Value *total, int *count) {
  total->error |= v.error;
  if (v.number && !total->error) {
    ++*count;
    if (kind < 2) {
      total->value += v.value;
      total->error |= llabs(total->value) >= TOO_BIG;
    } else if (*count == 1 || (kind == 2 && v.value < total->value) ||
               (kind == 3 && v.value > total->value)) {
      total->value = v.value;
    }
  }
}

static Value function(int kind, bool ready[ROWS][COLUMNS]) {
  static const char *const names[] = {"SUM", "AVERAGE", "MIN", "MAX", "COUNT"};
  put_text(names[kind]);
  put_text("(");
  Value total = result(0);
  int count = 0;
  int size = 1 + rand() % 2;
  for (int i = 0; i < size; i++) {
    int row_1 = rand() % ROWS;
    int row_2 = row_1 + rand() % 5;
    int col_1 = rand() % COLUMNS;
    int col_2 = col_1 + rand() % 2;
    row_2 = row_2 < ROWS ? row_2 : ROWS - 1;
    col_2 = col_2 < COLUMNS ? col_2 : COLUMNS - 1;
    for (int r = row_1; r <= row_2; r++) {
      for (int c = col_1; c <= col_2; c++) {
        if (!ready[r][c]) { /* Only one that is ready */
          row_1 = row_2 = r;
          col_1 = col_2 = c;
        }
      }
    }
    if (i) {
      put_text(rand() % 2 ? "," : " ; ");
    }
    if (!ready[row_1][col_1]) {
      Value v = number();
      take_value(kind, v, &total, &count);
      continue;
    }
    put_cell(row_1, col_1);
    put_text(":");
    put_cell(row_2, col_2);
    for (int r = row_1; r <= row_2; r++) {
      for (int c = col_1; c <= col_2; c++) {
        take_value(kind, results[r][c], &total, &count);
      }
    }
  }
  put_text(")");
  if (kind == 4) {
    total.value = count * 10000LL;
  } else if (kind == 1 && !total.error) {
    if (!count) {
      total.error = true;
    } else {
      long long twice = llabs(total.value) * 2 / count;
      total.value = (twice + 1) / 2 * (total.value < 0 ? -1 : 1);
    }
  }
  return total;
}

/* 128 bits, the products do not fit in 64 */
__extension__ typedef __int128 Wide;

static Value factor(int depth, bool ready[ROWS][COLUMNS]) {
  int kind = rand() % 10;
  int r = rand() % ROWS;
  int c = rand() % COLUMNS;
  if (depth <= 0 || kind < 3) {
    return number();
  }
  if (kind < 6 && ready[r][c]) {
    put_cell(r, c);
    Value v = results[r][c];
    v.number = true;
    return v;
  }
  if (kind == 6) {
    return function(rand() % 5, ready);
  }
  if (kind == 7) {
    put_text("ABS(");
    Value v = expression(depth - 1, ready);
    put_text(")");
    v.value = llabs(v.value);
    return v;
  }
  if (kind == 8) {
    static const char *const operators[] = {"<", "=", ">", "<=", ">=", "<>"};
    int operator = rand() % 6;
    put_text("if(");
    Value a = expression(depth - 1, ready);
    put_text(operators[operator]);
    Value b = expression(depth - 1, ready);
    bool yes = operator == 0   ? a.value < b.value
               : operator == 1 ? a.value == b.value
               : operator == 2 ? a.value > b.value
               : operator == 3 ? a.value <= b.value
               : operator == 4 ? a.value >= b.value
                               : a.value != b.value;
    put_text(",");
    Value v = expression(depth - 1, ready);
    put_text(",");
    Value w = expression(depth - 1, ready);
    put_text(")");
    Value answer = yes ? v : w;
    answer.error |= a.error || b.error;
    return answer;
  }
  put_text("(");
  Value v = expression(depth - 1, ready);
  put_text(")");
  return v;
}

static Value expression(int depth, bool ready[ROWS][COLUMNS]) {
  Value v = factor(depth, ready);
  if (depth <= 0) {
    return v;
  }
  for (int i = rand() % 3; i > 0; i--) {
    if (rand() % 3 == 0) { /* * and / are first, so only with a new factor */
      bool minus = rand() % 2;
      put_text(minus ? "-" : "+");
      Value a = factor(depth - 1, ready);
      bool divide = rand() % 2;
      put_text(divide ? "/" : "*");
      Value b = factor(depth - 1, ready);
      a.error |= b.error;
      if (!a.error) {
        if (divide && !b.value) {
          a.error = true;
        } else {
          Wide top = (Wide)llabs(a.value) * (divide ? 10000 : 1);
          long long bottom = divide ? llabs(b.value) : 10000;
          top *= divide ? 1 : llabs(b.value);
          Wide size = (top * 2 / bottom + 1) / 2;
          a.error = size >= TOO_BIG;
          a.value = a.error ? 0
                            : (long long)size *
                                  ((a.value < 0) != (b.value < 0) ? -1 : 1);
        }
      }
      v.error |= a.error;
      v.value += minus ? -a.value : a.value;
    } else {
      bool minus = rand() % 2;
      put_text(minus ? " - " : "+");
      Value a = factor(depth - 1, ready);
      v.error |= a.error;
      v.value += minus ? -a.value : a.value;
    }
    v.error |= llabs(v.value) >= TOO_BIG;
  }
  return v;
}

static int value_to_text(Value v, char *text) {
  int length = sprintf(text, "%s%lld.%04lld", v.value < 0 ? "-" : "",
                       llabs(v.value) / 10000, llabs(v.value) % 10000);
  while (text[length - 1] == '0') {
    text[--length] = '\0';
  }
  if (text[length - 1] == '.') {
    text[--length] = '\0';
  }
  return length;
}

static uint8_t sheet[60000];
static size_t sheet_size;

static void sheet_start(void) {
  sheet[0] = 1;
  memset(sheet + 1, 7, 26);
  memset(sheet + 27, 0xFF, 26);
  sheet_size = 53;
}

static void sheet_cell(int row_number, int column, const char *text) {
  size_t length = strlen(text);
  sheet[sheet_size++] = row_number;
  sheet[sheet_size++] = column;
  sheet[sheet_size++] = length;
  memcpy(sheet + sheet_size, text, length);
  sheet_size += length;
}

/* Is the CSV file the same? An error can be any of them. */
static int wrong_values(const char *path) {
  static char text[20000];
  size_t size = read_file(path, text, sizeof(text) - 1);
  int wrong = 0;
  char *next = text;
  text[size] = '\0';
  for (int r = 0; r < ROWS; r++) {
    for (int c = 0; c < COLUMNS; c++) {
      char expected[40] = "";
      size_t length = strcspn(next, ",\n");
      Value v = results[r][c];
      if (v.number && !v.error) {
        value_to_text(v, expected);
      }
      bool ok = v.error ? length && strchr("EDT", *next)
                        : length == strlen(expected) &&
                              memcmp(next, expected, length) == 0;
      if (!v.number && !v.error) { /* A text, or nothing */
        ok = length == 0 || *next == '"';
      }
      if (!ok && wrong++ < 3) {
        printf("  %c%d: %.*s instead of %s\n", 'A' + c, r + 1, (int)length,
               next, v.error ? "an error" : expected);
      }
      next += length + (next[length] != '\0');
    }
  }
  return wrong + (*next != '\0');
}

static void test_formulas(P08_Model model, int count) {
  for (int i = 0; i < count; i++) {
    bool ready[ROWS][COLUMNS] = {{false}};
    static char texts[ROWS][COLUMNS][61];
    int order[ROWS * COLUMNS];
    for (int j = 0; j < ROWS * COLUMNS; j++) {
      int other = rand() % (j + 1);
      order[j] = order[other];
      order[other] = j;
    }
    for (int j = 0; j < ROWS * COLUMNS; j++) {
      int r = order[j] / COLUMNS;
      int c = order[j] % COLUMNS;
      int kind = rand() % 10;
      Value v = {false, false, 0};
      formula[0] = '\0';
      if (order[j] == ROWS * COLUMNS - 1 || kind < 3) {
        v = number();
      } else if (kind == 3) {
        put_text("Text");
      } else if (kind > 4) {
        do { /* It has to fit in a cell */
          strcpy(formula, "=");
          v = expression(3, ready);
          v.number = true;
        } while (strlen(formula) > 60);
      }
      results[r][c] = v;
      strcpy(texts[r][c], formula);
      ready[r][c] = true;
    }
    sheet_start(); /* In the file, they are in another order */
    for (int j = 0; j < ROWS * COLUMNS; j++) {
      if (*texts[j / COLUMNS][j % COLUMNS]) {
        sheet_cell(j / COLUMNS, j % COLUMNS, texts[j / COLUMNS][j % COLUMNS]);
      }
    }
    start_desk08(model, "Test.S08", sheet, sheet_size);
    open_document("Test.S08");
    CHECK(!asking());
    save_with_name(5, "Values");
    int wrong = wrong_values(DOCUMENTS "Values.V08");
    if (wrong) {
      for (int j = 0; j < ROWS * COLUMNS && failures < 1; j++) {
        printf("  %c%d %s\n", 'A' + j % COLUMNS, j / COLUMNS + 1,
               texts[j / COLUMNS][j % COLUMNS]);
      }
    }
    CHECK(wrong == 0);
  }
}

/* Goes to a cell from any other one */
static void go(const char *cell) {
  for (int i = 0; i < 26 && *ram(at.sheet_col) != cell[0] - 'A'; i++) {
    press(*ram(at.sheet_col) < cell[0] - 'A' ? P08_KEY_RIGHT : P08_KEY_LEFT);
  }
  int target = atoi(cell + 1) - 1;
  for (int i = 0; i < 250 && *ram(at.sheet_row) != target; i++) {
    press(*ram(at.sheet_row) < target ? P08_KEY_DOWN : P08_KEY_UP);
  }
}

static void put(const char *cell, const char *text) {
  go(cell);
  write_text(text);
  press('\n');
}

/* The text of a cell in the saved file */
static const char *cell_text(const char *cell) {
  static char text[64];
  static uint8_t data[60000];
  size_t size = read_file(DOCUMENTS "Test.S08", data, sizeof(data));
  strcpy(text, "");
  for (size_t i = 53; i + 3 < size; i += 3 + data[i + 2]) {
    if (data[i] == atoi(cell + 1) - 1 && data[i + 1] == cell[0] - 'A') {
      memcpy(text, data + i + 3, data[i + 2]);
      text[data[i + 2]] = '\0';
    }
  }
  return text;
}

#define CELL_IS(cell, text) CHECK(strcmp(cell_text(cell), text) == 0)

static void test_sheet(P08_Model model) {
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Sheet.G08"));
  put("A1", "1");
  put("A2", "2");
  put("A3", "3.5");
  put("A4", "4");
  put("B1", "=A1*2+$A$1");
  put("C1", "=SUM(A1:A4)");
  put("C2", "=c1/0");
  put("C3", "=C4");
  put("C4", "=C3");
  put("C5", "=59999999+59999999-59999999");
  put("D1", "Text");
  put("D2", "A \"b\", c");
  go("B1");
  press('C' - 0x40);
  go("B2");
  mods(1);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  mods(0);
  press('V' - 0x40);
  save_with_name(3, "Test");
  CELL_IS("B2", "=A2*2+$A$1");
  CELL_IS("B4", "=A4*2+$A$1");
  save_with_name(5, "Values");
  CHECK(text_is(DOCUMENTS "Values.V08", "1,3,10.5,\"Text\"\n"
                                        "2,5,Div/0,\"A \"\"b\"\", c\"\n"
                                        "3.5,8,Loop,\n"
                                        "4,9,Loop,\n"
                                        ",,Too big,\n"));

  /* A new row, and it is deleted again */
  go("A3");
  menu(1, 4);
  save();
  CELL_IS("A4", "3.5");
  CELL_IS("B4", "=A4*2+$A$1");
  CELL_IS("C1", "=SUM(A1:A5)");
  CELL_IS("C4", "=C5");
  menu(1, 5);
  save();
  CELL_IS("B4", "=A4*2+$A$1");
  CELL_IS("C1", "=SUM(A1:A4)");
  CELL_IS("A5", "");

  /* Cutting, clearing, editing a part of the text */
  go("D1");
  press('X' - 0x40);
  go("E5");
  press('V' - 0x40);
  go("A1");
  press(P08_KEY_F1 + 1);
  press(P08_KEY_HOME);
  press('7');
  press('\n');
  go("A4");
  press(0x7F);
  save();
  CELL_IS("D1", "");
  CELL_IS("E5", "Text");
  CELL_IS("A1", "71");
  CELL_IS("A4", "");
  CHECK(print_document() == 1);
  printf("The sheet: %08X\n", print_hash);

  /* The CSV file is opened again: the values are numbers now */
  save_with_name(5, "Values");
  menu(0, 6);
  frames(60);
  CHECK(desktop());
  CHECK(open_app("Sheet.G08"));
  at.pick_data = 0x9C00 + ADDRESS(desk08_kernel, pick_list);
  open_file("Values.V08");
  save_with_name(3, "Test");
  CELL_IS("A1", "71");
  CELL_IS("B1", "213");
  CELL_IS("C2", "Div/0");
  CELL_IS("D2", "A \"b\", c");
  CELL_IS("E5", "Text");
  CHECK(no_damage());

  /* A chart is saved as a picture */
  go("A1");
  mods(1);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  mods(0);
  for (int kind = 0; kind < 3; kind++) {
    static uint8_t picture[6000];
    menu(3, kind);
    CHECK(windows() == 2);
    press('\n');
    press('\n');
    write_name(kind == 0 ? "Chart 0" : kind == 1 ? "Chart 1" : "Chart 2");
    CHECK(windows() == 1 && !asking());
    char path[64];
    snprintf(path, sizeof(path), DOCUMENTS "Chart %d.I08", kind);
    CHECK(read_file(path, picture, sizeof(picture)) == 5122);
    CHECK(picture[0] == 32 && picture[1] == 160);
    int dots = 0;
    for (int i = 2; i < 5122; i++) {
      dots += picture[i] != 0;
    }
    CHECK(dots > 100);
  }
  CHECK(no_damage());
}

/* Files that are damaged must not stop the computer */
static void test_damaged(P08_Model model) {
  static uint8_t data[60000];
  static const char *const names[] = {"Office letter.D08", "Office budget.S08",
                                      "Office talk.P08", "Office people.C08"};
  start_desk08(model, NULL, NULL, 0);
  for (int i = 0; i < 12; i++) {
    int kind = i % 4;
    char path[64];
    snprintf(path, sizeof(path), DOCUMENTS "%s", names[kind]);
    memcpy(p08.drives[2].data, office_hard, P08_HARD_SIZE);
    size_t size = read_file(path, data, sizeof(data));
    for (int j = 0; j < 20; j++) {
      data[rand() % (j < 2 ? 4 : size)] = rand() & 0xFF;
    }
    size = i < 8 ? size : size / 2;
    snprintf(path, sizeof(path), "Test%s", strrchr(names[kind], '.'));
    start_desk08(model, path, data, size);
    open_document(path);
    if (asking()) {
      press('\n');
    }
    CHECK(windows() == 1);
    press(P08_KEY_PAGE_DOWN);
    press(P08_KEY_DOWN);
    menu(0, 0); /* New */
    if (asking()) {
      press('\n');
    }
    CHECK(windows() == 1 && !asking() && no_damage());
  }
}

/*----------------------------------- Slides ---------------------------------*/

static void test_slides(P08_Model model) {
  static uint8_t data[60000];
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Slides.G08"));
  write_text("First");
  press('\n');
  write_text("sub\btitle");
  menu(1, 0);
  write_text("Second");
  press(P08_KEY_DOWN);
  write_text("Point");
  menu(3, 3); /* Wipe */
  menu(1, 1); /* Copy */
  press(P08_KEY_END);
  write_text("!");
  menu(1, 3); /* Up */
  save_with_name(3, "Test");
  CHECK(read_file(DOCUMENTS "Test.P08", data, sizeof(data)) == 3 + 3 * 256);
  CHECK(data[0] == 1 && data[1] == 3 && data[2] == 0);
  CHECK(strcmp((char *)data + 5, "First") == 0);
  CHECK(strcmp((char *)data + 35, "sutitle") == 0);
  CHECK(data[3 + 256] == 1 && data[4 + 256] == 1);
  CHECK(strcmp((char *)data + 5 + 256, "Second!") == 0);
  CHECK(strcmp((char *)data + 5 + 512, "Second") == 0);
  CHECK(strcmp((char *)data + 35 + 512, "Point") == 0);
  menu(1, 2); /* Delete */
  save();
  read_file(DOCUMENTS "Test.P08", data, sizeof(data));
  CHECK(data[1] == 2 && strcmp((char *)data + 5 + 256, "Second") == 0);
  CHECK(print_document() == 1);

  /* The show goes to the end, then the window comes back */
  menu_start(3, 0);
  frames(200);
  CHECK(windows() == 0);
  P08_press_key(&p08, ' ');
  frames(200);
  CHECK(windows() == 0 && *ram(at.cur_slide) == 1);
  P08_press_key(&p08, P08_KEY_LEFT);
  frames(200);
  CHECK(windows() == 0 && *ram(at.cur_slide) == 0);
  P08_press_key(&p08, '\n');
  frames(200);
  P08_press_key(&p08, '\n');
  frames(200);
  CHECK(settle() && windows() == 1);
  menu(0, 5);
  frames(60);
  CHECK(desktop() && no_damage());
  open_document("Office talk.P08");
  CHECK(print_document() == 3);
  printf("The slides: %08X\n", print_hash);
}

/*----------------------------------- Cards ----------------------------------*/

#define MAX_CARDS 60

static char cards[MAX_CARDS][4][31];
static int card_count;

static int compare_cards(const char *a, const char *b) { /* < 0: a is first */
  if (!*a || !*b) {
    return !*a - !*b;
  }
  size_t digits_a = strspn(a, "0123456789");
  size_t digits_b = strspn(b, "0123456789");
  if (digits_a && digits_b && digits_a != digits_b) {
    return digits_a < digits_b ? -1 : 1;
  }
  for (;; a++, b++) {
    int x = *a >= 'a' && *a <= 'z' ? *a - 32 : *a;
    int y = *b >= 'a' && *b <= 'z' ? *b - 32 : *b;
    if (x != y || !x) {
      return x - y;
    }
  }
}

static void test_cards(P08_Model model, int count) {
  static char text[20000];
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Cards.G08"));
  int current = 0;
  for (int i = 0; i < count; i++) {
    int action = rand() % 10;
    if (card_count < 4 || (action < 6 && card_count < MAX_CARDS)) {
      press('M' - 0x40);
      current = card_count++;
      memset(cards[current], 0, sizeof(cards[current]));
      for (int f = 0; f < 4; f++) {
        char *value = cards[current][f];
        int length = rand() % 8;
        for (int j = 0; j < length; j++) {
          value[j] = f == 1 ? '0' + rand() % 10 : "aBcDe f"[rand() % 7];
        }
        write_text(value);
        press('\n');
      }
      press(P08_KEY_ESCAPE);
    } else if (action < 8) { /* Goes to another one and deletes it */
      int target = rand() % card_count;
      while (current != target) {
        press(current < target ? P08_KEY_DOWN : P08_KEY_UP);
        current += current < target ? 1 : -1;
      }
      press(0x7F);
      CHECK(asking());
      press('\n');
      card_count--;
      memmove(cards[current], cards[current + 1],
              (card_count - current) * sizeof(cards[0]));
      current = current < card_count ? current : card_count - 1;
    } else {
      int field = rand() % 4;
      for (int j = 0; j < 4; j++) {
        press(P08_KEY_LEFT);
      }
      for (int j = 0; j < field; j++) {
        press(P08_KEY_RIGHT);
      }
      menu(3, 0);
      char kept[4][31];
      for (int j = 1; j < card_count; j++) { /* It keeps the order */
        for (int k = j;
             k > 0 && compare_cards(cards[k][field], cards[k - 1][field]) < 0;
             k--) {
          memcpy(kept, cards[k], sizeof(kept));
          memcpy(cards[k], cards[k - 1], sizeof(kept));
          memcpy(cards[k - 1], kept, sizeof(kept));
        }
      }
      current = *ram(at.cur);
    }
  }
  strcpy(text, "\"Name\",\"Phone\",\"Address\",\"Notes\"\n");
  for (int i = 0; i < card_count; i++) {
    for (int f = 0; f < 4; f++) {
      sprintf(text + strlen(text), "\"%s\"%c", cards[i][f], f < 3 ? ',' : '\n');
    }
  }
  save_with_name(5, "Values");
  CHECK(text_is(DOCUMENTS "Values.V08", text));

  /* A new field, and one is deleted */
  menu(3, 1);
  write_name("Extra");
  press(P08_KEY_LEFT);
  press(P08_KEY_LEFT);
  press(P08_KEY_LEFT); /* Phone */
  menu(3, 3);
  CHECK(asking());
  press('\n');
  strcpy(text, "\"Name\",\"Address\",\"Notes\",\"Extra\"\n");
  for (int i = 0; i < card_count; i++) {
    sprintf(text + strlen(text), "\"%s\",\"%s\",\"%s\",\"\"\n", cards[i][0],
            cards[i][2], cards[i][3]);
  }
  save_with_name(3, "Test");
  save_with_name(5, "Second");
  CHECK(text_is(DOCUMENTS "Second.V08", text));

  /* The files are opened again */
  menu(0, 6);
  frames(60);
  CHECK(desktop());
  open_document("Test.C08");
  save_with_name(5, "Third");
  CHECK(text_is(DOCUMENTS "Third.V08", text));
  at.pick_data = 0x9C00 + ADDRESS(desk08_kernel, pick_list);
  open_file("Third.V08");
  CHECK(*ram(at.cards) == card_count);
  save_with_name(5, "Fourth");
  CHECK(text_is(DOCUMENTS "Fourth.V08", text));

  /* Find */
  int found = 0;
  for (int i = 0; i < card_count; i++) {
    found += strchr(cards[i][0], 'a') || strchr(cards[i][2], 'a') ||
             strchr(cards[i][3], 'a');
  }
  press('F' - 0x40);
  write_name("A");
  CHECK(*ram(at.shown_count) == found);
  menu(2, 1);
  CHECK(*ram(at.shown_count) == card_count);
  CHECK(print_document() >= 1 && no_damage());
}

int main(int argc, char *argv[]) {
  if (argc < 4) {
    printf("Usage: %s BUILD_FOLDER MODEL PART [SEED]\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  srand(argc > 4 ? atoi(argv[4]) : 8);
  at.wait_event = ADDRESS(desk08_kernel, wait_event);
  at.wait_end = ADDRESS(desk08_kernel, window_hit);
  at.pointer_busy = ADDRESS(desk08_kernel, pointer_busy);
  at.window_count = ADDRESS(desk08_kernel, window_count);
  at.window_list = ADDRESS(desk08_kernel, window_list);
  at.app_count = ADDRESS(desktop, app_count);
  at.sheet_row = ADDRESS(sheet, cur_row);
  at.sheet_col = ADDRESS(sheet, cur_col);
  at.cur_slide = ADDRESS(slides, cur_slide);
  at.cur = ADDRESS(cards, cur);
  at.cards = ADDRESS(cards, cards);
  at.shown_count = ADDRESS(cards, shown_count);
  make_hard_drives();
  switch (atoi(argv[3])) {
  case 1:
    test_setup(model);
    break;
  case 2:
    test_write(model, 500);
    break;
  case 3:
    test_formulas(model, 6);
    break;
  case 4:
    test_sheet(model);
    break;
  case 5:
    test_slides(model);
    test_cards(model, 40);
    break;
  default:
    test_damaged(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
