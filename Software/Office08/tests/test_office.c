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
  uint16_t sheet_row, sheet_col, cur_slide, slides, cur, cards, shown_count;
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

/* How many items before this one can be chosen, the cursor of a menu skips the
   grey ones. It has to be possible to choose this one. */
static int items_before(int number, int item) {
  const uint8_t *menus = ram(ADDRESS(desk08_kernel, menu_texts));
  const char *text = (const char *)ram(menus[0] << 8 | menus[1]);
  for (int i = 0; i < number && *text; i++) {
    while (*text) {
      text += strlen(text) + 1;
    }
    text++;
  }
  if (*text == '\0') { /* The menu of the system */
    return item;
  }
  int before = 0;
  text += strlen(text) + 1;
  before = number > 0 && *text == 1; /* It starts there anyway */
  for (int i = 0; *text; text += strlen(text) + 1) {
    if (strcmp(text, "-") == 0) {
      continue;
    }
    if (i == item) {
      CHECK(*text != 1);
      return before;
    }
    before += *text != 1;
    i++;
  }
  return item;
}

/* Selects an item, the lines between them are not counted */
static void menu_start(int number, int item) {
  item = items_before(number, item);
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
  menu(0, 3);
  CHECK(!asking() && windows() == 1);
}

/* Selects a file in the window of Open... */
static void choose_file(const char *name) {
  for (int i = 0; i < 40; i++) {
    int place = ram(at.pick_data)[3] - *ram(ADDRESS(desk08_kernel, pick_first));
    if (place >= 0 && place < 8 &&
        strcmp((char *)ram(0x9C00 + place * 32), name) == 0) {
      break;
    }
    press(P08_KEY_DOWN);
  }
  press('\n');
}

static void open_file(const char *name) {
  menu(0, 1);
  choose_file(name);
  CHECK(!asking());
}

/* Prints, and returns the number of the pages. The hash of the dots shows if it
   is always the same. */
static uint32_t print_hash;

static int print_pages(const char *copies, const char *from, const char *to) {
  int pages = 0;
  print_hash = 2166136261u;
  p08.page_printed = p08.document_printed = false;
  menu(0, 5);
  CHECK(asking());
  write_text(copies);
  press('\t');
  write_text(from);
  press('\t');
  write_text(to);
  P08_press_key(&p08, '\n');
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

static int print_document(void) { return print_pages("", "", ""); }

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
  bool good = true;
  int seconds = 0;
  for (; seconds < 120 && !on_screen("Office08 is installed."); seconds++) {
    frames(60);
    for (int i = 102; i <= 255; i += 2) { /* Not more than 100% */
      char text[8];
      snprintf(text, sizeof(text), " %d%%", i);
      good = good && !on_screen(text);
    }
  }
  CHECK(good && on_screen("Office08 is installed."));
  printf("Installing: %d seconds\n", seconds);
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
  CHECK(installed() == 0x1FF && exists(2, "Desk08/English.Y08") && no_damage());
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  key('\n');
  frames(200);
  CHECK(desktop() && apps() == 12);
  for (int i = 0; i < 4; i++) {
    CHECK(open_app(strrchr(parts[i], '/') + 1));
    menu(0, i == 3 ? 9 : 7); /* Quit */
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
  CHECK(installed() == 0x1E0 && !exists(2, "Desk08/English.Y08") &&
        no_damage());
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
  CHECK((installed() & 0xF) == 2 && !exists(2, "Desk08/English.Y08") &&
        no_damage());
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

  /* The dictionary of Write is longer than 64K */
  fs = disk(2);
  FS08_delete(&fs, "Filler.W08");
  write_file(&fs, "Filler.W08", filler, FS08_free_space(&fs) - 180 * 1024);
  start_setup("Office08 is already");
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("[ ]  Write"));
  key(' ');
  CHECK(wait_for("[X]  Write"));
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
  save_with_name(4, "Test");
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
  save_with_name(6, "Plain");
  CHECK(text_is(DOCUMENTS "Plain.T08", "Title\nOne two three"));
  CHECK(print_document() == 1);
  menu(0, 7);
  frames(60);
  CHECK(desktop());

  open_document("Office letter.D08");
  CHECK(print_document() >= 1);
  printf("The letter: %08X\n", print_hash);
  menu(0, 7);
  frames(100);
  settle();
  CHECK(windows() == 1 && no_damage());
}

/* Saves the document, and returns the hash of the file */
static uint32_t saved_hash(const char *path) {
  static uint8_t data[60000];
  save();
  size_t size = read_file(path, data, sizeof(data));
  uint32_t hash = 2166136261u;
  for (size_t i = 0; i < size; i++) {
    hash = (hash ^ data[i]) * 16777619u;
  }
  return hash;
}

/* Undo until there is nothing left has to give the first text, Redo the last
   one. Some of them are taken back between the changes too. */
static void test_undo_write(P08_Model model) {
  static const char *const path = DOCUMENTS "Test.D08";
  static const char first[] = "First line\n\x81In the middle, with \x01"
                              "bold\x01 letters\n\x88One\n\x88Two\nThe end";
  start_desk08(model, "Test.D08", first, sizeof(first) - 1);
  open_document("Test.D08");
  uint32_t start = saved_hash(path);
  for (int round = 0; round < 3; round++) {
    for (int i = 0; i < 60; i++) {
      int action = rand() % 20;
      if (action < 8) {
        for (int j = rand() % 6; j >= 0; j--) {
          press(rand() % 5 ? 'a' + rand() % 26 : ' ');
        }
      } else if (action < 13) {
        static const uint8_t keys[] = {P08_KEY_LEFT, P08_KEY_RIGHT,
                                       P08_KEY_UP,   P08_KEY_DOWN,
                                       P08_KEY_HOME, P08_KEY_END};
        int moves = rand() % 8;
        mods(rand() % 3 == 0);
        for (int j = 0; j < moves; j++) {
          press(keys[rand() % 6]);
        }
        mods(0);
      } else if (action < 19) {
        static const uint8_t keys[] = {
            '\n',       P08_KEY_BACKSPACE, 0x7F,       'B' - 0x40, 'C' - 0x40,
            'V' - 0x40, 'U' - 0x40,        'X' - 0x40, 'T' - 0x40, '\t'};
        press(keys[rand() % 10]);
      } else if (rand() % 2) {
        menu(2 + rand() % 2, 3 + rand() % 4);
      } else {
        press('Z' - 0x40);
      }
    }
    CHECK(!asking());
    uint32_t last = saved_hash(path);
    int steps = 0;
    while (*ram(ADDRESS(write, menu_undo)) != 1 && steps < 500) {
      press('Z' - 0x40);
      steps++;
    }
    CHECK(steps > 10 && steps < 500);
    CHECK(saved_hash(path) == start);
    for (int i = 0; i < steps; i++) {
      CHECK(*ram(ADDRESS(write, menu_redo)) != 1);
      press('Y' - 0x40);
    }
    CHECK(*ram(ADDRESS(write, menu_redo)) == 1);
    CHECK(saved_hash(path) == last);
  }
  /* A new change makes Redo impossible */
  press('Z' - 0x40);
  press('x');
  CHECK(*ram(ADDRESS(write, menu_redo)) == 1);
  CHECK(no_damage());
}

/* Holds the button down at row y of the scroll bar, moves to another row, and
   releases it there */
static void use_scroll_bar(int y, int to) {
  P08_set_mouse(&p08, 316, y, 1);
  frames(8);
  if (to != y) {
    frames(20);
    P08_set_mouse(&p08, 316, to, 1);
    frames(80);
  }
  P08_set_mouse(&p08, 316, to, 0);
  frames(20);
  settle();
}

static int word_at(int address) {
  return ram(address)[0] << 8 | ram(address)[1];
}

static void test_scroll_bars(P08_Model model) {
  static char text[20000];
  size_t size = 0;
  for (int i = 0; i < 300; i++) {
    size +=
        sprintf(text + size, "%s%d %.*s\n", i % 9 == 0 ? "\x84" : "", i,
                rand() % 50, "one two three four five six seven eight nine");
  }
  start_desk08(model, "Test.D08", text, size);
  open_document("Test.D08");
  int top = 0x9F00 + 22;
  int tops[12] = {0};
  for (int i = 1; i < 12; i++) { /* Line by line, and back */
    use_scroll_bar(190, 190);
    tops[i] = word_at(top);
    CHECK(tops[i] > tops[i - 1] && tops[i] < tops[i - 1] + 60);
    CHECK(word_at(0x9F02) >= tops[i]);
  }
  for (int i = 10; i >= 0; i--) {
    use_scroll_bar(42, 42);
    CHECK(word_at(top) == tops[i]);
  }
  use_scroll_bar(160, 160);
  int page = word_at(top);
  CHECK(page > tops[7] && page < tops[7] + 700);
  use_scroll_bar(24 + *ram(ADDRESS(write, scroll_shown)) + 4, 24 + 88);
  CHECK(word_at(top) > (int)size * 2 / 5 && word_at(top) < (int)size * 3 / 5);
  use_scroll_bar(24 + *ram(ADDRESS(write, scroll_shown)) + 4, 199);
  CHECK(word_at(0x9F02) == (int)size);
  CHECK(*ram(ADDRESS(write, scroll_shown)) == 13 + 163 - 18);
  press('x'); /* The keys are still for the text */
  CHECK(word_at(0x9F00) == (int)size + 1);
  use_scroll_bar(24 + *ram(ADDRESS(write, scroll_shown)) + 4, 0);
  CHECK(word_at(top) == 0);
  press('Z' - 0x40);
  save();
  CHECK(text_is(DOCUMENTS "Test.D08", text));
  press('Q' - 0x40);
  frames(100);
  settle();

  CHECK(no_damage());
}

static uint32_t screen_hash(void) {
  static uint32_t pixels[P08_WIDTH * P08_HEIGHT];
  uint32_t hash = 2166136261u;
  P08_render(&p08, pixels);
  for (int i = 0; i < P08_WIDTH * P08_HEIGHT; i++) {
    hash = (hash ^ pixels[i]) * 16777619u;
  }
  return hash;
}

/* The bytes of the file have to be these */
static bool file_is(const char *path, const char *text, size_t size) {
  static char data[60000];
  save();
  size_t real = read_file(path, data, sizeof(data));
  if (real == size && memcmp(data, text, size) == 0) {
    return true;
  }
  printf("  %s:", path);
  for (size_t i = 0; i < real && i < 300; i++) {
    printf(data[i] > ' ' ? " %c" : " %02X", data[i] & 0xFF);
  }
  printf("\n");
  return false;
}
#define FILE_IS(text) file_is(DOCUMENTS "Test.D08", text, sizeof(text) - 1)

/* Letter sizes, lists with numbers, indents, spaces between the lines and tabs.
   After random changes the screen has to be the same as when everything is
   drawn again. */
static void test_formats(P08_Model model) {
  enum { SIZES = 2, FORMATS = 3 };
  start_desk08(model, "Test.D08", "One\nTwo\nThree", 13);
  open_document("Test.D08");
  menu(FORMATS, 4); /* Numbers */
  CHECK(FILE_IS("\xC0\x88One\nTwo\nThree"));
  menu(SIZES, 6); /* Huge */
  CHECK(FILE_IS("\xC4\x8COne\nTwo\nThree"));
  press(P08_KEY_END);
  press('\n'); /* The next one has a number too, but it is not huge */
  press('T' - 0x40);
  write_text("a\tb");
  CHECK(FILE_IS("\xC4\x8COne\n\xC0\x88\x08"
                "a\tb\nTwo\nThree"));
  menu(FORMATS, 5); /* To the right, 3 times at most */
  menu(FORMATS, 9); /* Double lines */
  for (int i = 0; i < 4; i++) {
    menu(FORMATS, 5);
  }
  CHECK(FILE_IS("\xC4\x8COne\n\xC0\xAB\x08"
                "a\tb\nTwo\nThree"));
  menu(FORMATS, 3); /* List instead of numbers */
  menu(FORMATS, 7); /* Single lines */
  for (int i = 0; i < 4; i++) {
    menu(FORMATS, 6);
  }
  CHECK(FILE_IS("\xC4\x8COne\n\x88\x08"
                "a\tb\nTwo\nThree"));
  CHECK(*ram(ADDRESS(write, menu_list)) == 2 &&
        *ram(ADDRESS(write, menu_numbers)) == 3 &&
        *ram(ADDRESS(write, menu_normal)) == 2 &&
        *ram(ADDRESS(write, menu_italic)) == 2);
  press(P08_KEY_HOME);
  press(P08_KEY_BACKSPACE); /* Removes the style, then the end of the line */
  CHECK(FILE_IS("\xC4\x8COne\n\x08"
                "a\tb\nTwo\nThree"));
  press('A' - 0x40); /* With all of them selected */
  menu(FORMATS, 1);  /* Centre */
  menu(FORMATS, 8);
  CHECK(FILE_IS("\xC5\x9COne\n\xC1\x90\x08"
                "a\tb\n\xC1\x90Two\n\xC1\x90Three"));
  press('C' - 0x40);
  press(P08_KEY_RIGHT);
  press('\n');
  press(P08_KEY_BACKSPACE); /* The style of the new paragraph */
  press('V' - 0x40);
  CHECK(FILE_IS("\xC5\x9COne\n\xC1\x90\x08"
                "a\tb\n\xC1\x90Two\n\xC1\x90Three\n"
                "\xC5\x9COne\n\xC1\x90\x08"
                "a\tb\n\xC1\x90Two\n\xC1\x90Three"));
  CHECK(print_document() == 1);
  press('Q' - 0x40);
  frames(100);
  settle();

  static const char lists[] =
      "\xC0\x88One\n\xC0\x89Inside\n\xC0\x89Second\n\xC0\x82Text\n"
      "\xC0\x88Two\n\xC0\x98Three\n\x88List\n\xC0\x88One again\n"
      "\xC4\x8CHuge\n\xC0\x84Tall letters\n\x84Large\nEnd\nEnd";
  start_desk08(model, "Test.D08", lists, sizeof(lists) - 1);
  open_document("Test.D08");
  int compared = 0;
  for (int i = 0; i < 160; i++) {
    static const uint8_t keys[] = {
        '\n', P08_KEY_BACKSPACE, 0x7F, 'x', '\t', ' ', 'T' - 0x40, 'B' - 0x40};
    static const uint8_t moves[] = {P08_KEY_LEFT, P08_KEY_RIGHT, P08_KEY_UP,
                                    P08_KEY_DOWN, P08_KEY_DOWN,  P08_KEY_END};
    for (int j = rand() % 5; j > 0; j--) {
      press(moves[rand() % 6]);
    }
    int action = rand() % 12;
    if (action < 8) {
      press(keys[action]);
    } else if (action < 11) {
      menu(FORMATS, rand() % 10);
    } else {
      menu(SIZES, 3 + rand() % 4);
    }
    if (i % 2) {
      continue;
    }
    P08_set_mouse(&p08, 316, 42, 0); /* The pointer is there at the end */
    frames(10);
    uint32_t before = screen_hash();
    int cursor = word_at(0x9F02);
    int top = word_at(0x9F00 + 22);
    use_scroll_bar(190, 190);
    use_scroll_bar(42, 42);
    if (word_at(0x9F02) == cursor && word_at(0x9F00 + 22) == top) {
      compared++;
      CHECK(screen_hash() == before);
    }
  }
  CHECK(compared > 15);
  CHECK(print_document() >= 1);
  CHECK(no_damage());
}

/* Tables, and the text above and under every page */
static void test_tables(P08_Model model) {
  enum { INSERT = 4 };
  start_desk08(model, "Test.D08", "One\nTwo", 7);
  open_document("Test.D08");
  menu(INSERT, 2);
  CHECK(asking());
  press(P08_KEY_END);
  press(P08_KEY_BACKSPACE);
  press('2');
  press('\t');
  press(P08_KEY_END);
  press(P08_KEY_BACKSPACE);
  press('2');
  press('\n');
  CHECK(!asking());
  CHECK(FILE_IS("One\n\xC0\xC0\t\n\xC0\xC0\t\n\nTwo"));
  write_text("a\tb\tc\td\t"); /* Tab makes a new row at the end */
  write_text("e\n");          /* and Enter too */
  CHECK(FILE_IS("One\n\xC0\xC0"
                "a\tb\n\xC0\xC0"
                "c\td\n\xC0\xC0"
                "e\t\n\xC0\xC0\t\n\nTwo"));
  press('\n'); /* An empty row ends the table */
  write_text("x");
  CHECK(FILE_IS("One\n\xC0\xC0"
                "a\tb\n\xC0\xC0"
                "c\td\n\xC0\xC0"
                "e\t\nx\n\nTwo"));
  uint32_t plain = (print_document(), print_hash);
  menu(INSERT, 3);
  write_text("Report");
  press('\t');
  write_text("- # -");
  press('\n');
  CHECK(!asking());
  write_text("y"); /* The cursor is at the same letter */
  CHECK(FILE_IS("\xB0Report\n\xB1- # -\nOne\n\xC0\xC0"
                "a\tb\n\xC0\xC0"
                "c\td\n\xC0\xC0"
                "e\t\nxy\n\nTwo"));
  press(P08_KEY_BACKSPACE);
  CHECK(print_document() == 1 && print_hash != plain);
  menu(INSERT, 3); /* The old ones are there, and can be removed */
  press(P08_KEY_END);
  for (int i = 0; i < 6; i++) {
    press(P08_KEY_BACKSPACE);
  }
  press('\t');
  press(P08_KEY_END);
  for (int i = 0; i < 5; i++) {
    press(P08_KEY_BACKSPACE);
  }
  press('\n');
  CHECK(FILE_IS("One\n\xC0\xC0"
                "a\tb\n\xC0\xC0"
                "c\td\n\xC0\xC0"
                "e\t\nx\n\nTwo"));
  CHECK(print_document() == 1 && print_hash == plain);
  while (*ram(ADDRESS(write, menu_undo)) != 1) {
    press('Z' - 0x40);
  }
  CHECK(FILE_IS("One\nTwo"));
  CHECK(no_damage());
}

/* Replace, the spelling checker, and the number of the words */
static void test_tools(P08_Model model) {
  enum { EDIT = 1, TOOLS = 5, REPLACE = 8 };
  static const char text[] = "One cat, two Cats\nA \x01"
                             "cat\x01 is here\n\x90"
                             "cat.I08\nconcat";
  static const char wrong[] =
      "\x84The kitchn\nIt's a beautifull day, isn't it? My sister's P08 has "
      "BIOS.\n\x90"
      "Chrt.I08\nThe qwzx and the 'qwzx' is \x01"
      "impossibel\x01.\n"
      "The gjkw is good, the gjkw is bad.";
  start_desk08(model, "Test.D08", text, sizeof(text) - 1);
  open_document("Test.D08");
  menu(EDIT, REPLACE);
  write_text("cat");
  press('\t');
  write_text("horse");
  press('\n');
  CHECK(asking());
  press('\n'); /* Change */
  press('\t');
  press('\t');
  press('\n'); /* Skip, the focus stays there */
  press('\t');
  press('\n'); /* All */
  CHECK(asking());
  CHECK(memcmp(ram(ADDRESS(write, replaced_number)), "003", 3) == 0);
  press('\n');
  CHECK(FILE_IS("One horse, two Cats\nA \x01horse\x01 is here\n\x90"
                "cat.I08\nconhorse"));
  press('Z' - 0x40);
  CHECK(FILE_IS("One cat, two Cats\nA \x01"
                "cat\x01 is here\n\x90"
                "cat.I08\nconcat"));
  menu(TOOLS, 1);
  CHECK(asking());
  CHECK(memcmp(ram(ADDRESS(write, count_number_1)), "    9", 5) == 0);
  CHECK(memcmp(ram(ADDRESS(write, count_number_2)), "   30", 5) == 0);
  CHECK(memcmp(ram(ADDRESS(write, count_number_3)), "    4", 5) == 0);
  press('\n');
  CHECK(!asking());

  start_desk08(model, "Test.D08", wrong, sizeof(wrong) - 1);
  open_document("Test.D08");
  static const char *const words[] = {"kitchn", "beautifull", "qwzx",
                                      "impossibel", "gjkw"};
  for (int round = 0; round < 2; round++) {
    menu(TOOLS, 0);
    for (int i = round ? 4 : 0; i < 5; i++) {
      frames(1500);
      CHECK(asking());
      const char *field = (char *)ram(ADDRESS(write, review_field));
      if (strcmp(field, words[i]) != 0) {
        printf("  %s instead of %s\n", field, words[i]);
        CHECK(false);
      }
      if (i == 0 || i == 3) { /* Change it */
        if (i == 3) {         /* From Add to the field */
          press('\t');
          press('\t');
        }
        press(P08_KEY_END);
        press(P08_KEY_BACKSPACE);
        if (i == 3) {
          press(P08_KEY_BACKSPACE);
          write_text("le");
        } else {
          write_text("en");
        }
        press('\n');
      } else if (i == 1) {
        press(P08_KEY_END);
        press(P08_KEY_BACKSPACE);
        press('\n');
      } else { /* Add or skip it */
        press('\t');
        press('\t');
        if (i == 2) {
          press('\t');
        }
        press('\n');
      }
    }
    frames(1500);
    CHECK(asking());
    press('\n');
    CHECK(!asking());
    CHECK(FILE_IS("\x84The kitchen\nIt's a beautiful day, isn't it? My "
                  "sister's P08 has BIOS.\n\x90"
                  "Chrt.I08\nThe qwzx and the 'qwzx' is \x01impossible\x01"
                  ".\nThe gjkw is good, the gjkw is bad."));
  }
  FS08 fs = disk(2);
  CHECK(FS08_delete(&fs, "Desk08/English.Y08") == FS08_OK);
  menu(TOOLS, 0);
  CHECK(asking());
  press('\n');
  CHECK(!asking() && no_damage());
}

/* The hash of each page, and how many there are */
static int hash_pages(const char *copies, const char *from, const char *to,
                      uint32_t *hashes, int most) {
  int pages = 0;
  p08.page_printed = p08.document_printed = false;
  menu(0, 5);
  write_text(copies);
  press('\t');
  write_text(from);
  press('\t');
  write_text(to);
  P08_press_key(&p08, '\n');
  for (int i = 0; i < 60000 && !p08.document_printed; i++) {
    P08_run_frame(&p08);
    if (p08.page_printed && pages < most) {
      p08.page_printed = false;
      uint32_t hash = 2166136261u;
      for (size_t j = 0; j < sizeof(p08.printed_page); j++) {
        hash = (hash ^ p08.printed_page[j]) * 16777619u;
      }
      hashes[pages++] = hash;
    }
  }
  settle();
  return pages;
}

static void test_print_and_recent(P08_Model model) {
  static char text[8000];
  size_t size = 0;
  for (int i = 0; i < 130; i++) {
    size += sprintf(text + size, "Line %d\n", i);
  }
  start_desk08(model, "Test.D08", text, size);
  open_document("Test.D08");
  uint32_t all[8], some[8];
  int pages = hash_pages("", "", "", all, 8);
  CHECK(pages == 3 && all[0] != all[1] && all[1] != all[2]);
  CHECK(hash_pages("", "2", "2", some, 8) == 1 && some[0] == all[1]);
  CHECK(hash_pages("", "2", "", some, 8) == 2 && some[0] == all[1] &&
        some[1] == all[2]);
  CHECK(hash_pages("2", "", "1", some, 8) == 2 && some[0] == all[0] &&
        some[1] == all[0]);
  CHECK(hash_pages("2", "2", "9", some, 8) == 4 && some[0] == all[1] &&
        some[1] == all[2] && some[2] == all[1] && some[3] == all[2]);
  CHECK(hash_pages("", "7", "", some, 8) == 0);
  menu(0, 5); /* Cancel */
  CHECK(asking());
  press(0x1B);
  CHECK(!asking());

  /* The page view shows three pages, and does not print anything */
  uint32_t document = screen_hash();
  p08.page_printed = p08.document_printed = false;
  menu(0, 5);
  for (int i = 0; i < 4; i++) {
    press('\t');
  }
  press('\n');
  frames(1200);
  settle();
  uint32_t pages_shown = screen_hash();
  CHECK(asking() && pages_shown != document);
  CHECK(!p08.page_printed && !p08.document_printed);
  press(' ');
  CHECK(!asking() && screen_hash() == document);
  CHECK(hash_pages("", "", "", some, 8) == 3 && some[2] == all[2]);

  /* The last one is the first in the list, each of them is there once */
  press('x');
  for (int i = 0; i < 2; i++) {
    menu(0, 4);
    for (int j = 0; j < 20; j++) {
      press(P08_KEY_BACKSPACE);
    }
    write_name(i ? "Third" : "Second");
    CHECK(!asking());
  }
  menu(0, 0);
  menu(0, 2);
  CHECK(asking());
  const uint8_t *list = ram(ADDRESS(write, recent_list));
  CHECK(list[1] == 3);
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(!asking() &&
        strcmp((char *)ram(ADDRESS(write, name)), "Second.D08") == 0);
  CHECK((ram(0x9F00)[0] << 8 | ram(0x9F00)[1]) == (int)size + 1);
  menu(0, 2);
  CHECK(list[1] == 3);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(!asking() &&
        strcmp((char *)ram(ADDRESS(write, name)), "Test.D08") == 0);
  CHECK((ram(0x9F00)[0] << 8 | ram(0x9F00)[1]) == (int)size);
  menu(0, 2);
  press(0x1B);
  CHECK(!asking());
  CHECK(no_damage());
}

/* Documents from before the file types have the name of a picture without
   ".I08", they have to look the same */
static void test_old_pictures(P08_Model model) {
  static const char *const names[] = {"Office chart.I08", "Office chart",
                                      "Nothing.I08"};
  uint32_t letters[3], slides[3];
  start_desk08(model, NULL, NULL, 0);
  FS08 fs;
  FS08_open(&fs, p08.drives[2].data, P08_HARD_SIZE);
  for (int i = 0; i < 3; i++) {
    char path[64], text[64];
    snprintf(path, sizeof(path), DOCUMENTS "Z%d.D08", i);
    write_file(&fs, path, text, sprintf(text, "\x90%s\n", names[i]));
    uint8_t talk[3 + 256] = {1, 1, 0, 3};
    strcpy((char *)talk + 3 + 212, names[i]);
    snprintf(path, sizeof(path), DOCUMENTS "Z%d.P08", i);
    write_file(&fs, path, talk, sizeof(talk));
  }
  for (int i = 0; i < 6; i++) {
    char name[16];
    snprintf(name, sizeof(name), "Z%d.%s", i % 3, i < 3 ? "D08" : "P08");
    open_document(name);
    CHECK(print_document() == 1);
    (i < 3 ? letters : slides)[i % 3] = print_hash;
    press('Q' - 0x40);
    frames(100);
    settle();
    CHECK(windows() == 1);
  }
  CHECK(letters[0] == letters[1] && letters[0] != letters[2]);
  CHECK(slides[0] == slides[1] && slides[0] != slides[2]);
  CHECK(no_damage());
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
  bool text;   /* They all have the same letters */
  long long value;
} Value;

static Value results[ROWS][COLUMNS];
static char formula[4000];

static void put_text(const char *text) { strcat(formula, text); }

static Value result(long long value) {
  Value v = {llabs(value) >= TOO_BIG, true, false, value};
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
    v.number = !v.text;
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
    v.text = false;
    return v;
  }
  if (kind == 8) {
    static const char *const operators[] = {"<", "=", ">", "<=", ">=", "<>"};
    int operator = rand() % 6;
    put_text("if(");
    Value a = expression(depth - 1, ready);
    put_text(operators[operator]);
    Value b = expression(depth - 1, ready);
    int order = a.text != b.text ? a.text - b.text /* Texts are bigger */
                                 : (a.value > b.value) - (a.value < b.value);
    bool yes = operator == 0   ? order < 0
               : operator == 1 ? order == 0
               : operator == 2 ? order > 0
               : operator == 3 ? order <= 0
               : operator == 4 ? order >= 0
                               : order != 0;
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
    v.text = false;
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
      Value v = {false, false, false, 0};
      formula[0] = '\0';
      if (order[j] == ROWS * COLUMNS - 1 || kind < 3) {
        v = number();
      } else if (kind == 3) {
        put_text("Text");
        v.text = true;
      } else if (kind > 4) {
        do { /* It has to fit in a cell */
          strcpy(formula, "=");
          v = expression(3, ready);
          v.number = !v.text;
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
    save_with_name(6, "Values");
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

typedef struct {
  uint8_t row, column, format, border;
  char text[64];
} Cell;

/* Reads the cell at at in the file, returns false at its end */
static bool next_cell(const uint8_t *data, size_t size, size_t *at,
                      Cell *cell) {
  if (*at < size && data[*at] == 0xFE) { /* Fixed rows and columns */
    *at += 3;
  }
  if (*at + 3 > size) {
    return false;
  }
  memset(cell, 0, sizeof(*cell));
  cell->row = data[(*at)++];
  cell->column = data[(*at)++];
  int length = data[(*at)++];
  if (length & 0x80) {
    cell->format = data[(*at)++];
    cell->border = data[(*at)++];
  }
  memcpy(cell->text, data + *at, length & 0x7F);
  *at += length & 0x7F;
  return true;
}

/* A cell in the saved file */
static const Cell *saved_cell(const char *name) {
  static Cell cell;
  static uint8_t data[60000];
  size_t size = read_file(DOCUMENTS "Test.S08", data, sizeof(data));
  size_t at = 53;
  while (next_cell(data, size, &at, &cell)) {
    if (cell.row == atoi(name + 1) - 1 && cell.column == name[0] - 'A') {
      return &cell;
    }
  }
  memset(&cell, 0, sizeof(cell));
  return &cell;
}

#define CELL_IS(cell, expected)                                                \
  CHECK(strcmp(saved_cell(cell)->text, expected) == 0)
#define FORMAT_IS(cell, expected) CHECK(saved_cell(cell)->format == (expected))
#define BORDER_IS(cell, expected) CHECK(saved_cell(cell)->border == (expected))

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
  save_with_name(4, "Test");
  CELL_IS("B2", "=A2*2+$A$1");
  CELL_IS("B4", "=A4*2+$A$1");
  save_with_name(6, "Values");
  CHECK(text_is(DOCUMENTS "Values.V08", "1,3,10.5,\"Text\"\n"
                                        "2,5,Div/0,\"A \"\"b\"\", c\"\n"
                                        "3.5,8,Loop,\n"
                                        "4,9,Loop,\n"
                                        ",,Too big,\n"));

  /* A new row, and it is deleted again */
  go("A3");
  menu(3, 0);
  save();
  CELL_IS("A4", "3.5");
  CELL_IS("B4", "=A4*2+$A$1");
  CELL_IS("C1", "=SUM(A1:A5)");
  CELL_IS("C4", "=C5");
  menu(3, 1);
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
  save_with_name(6, "Values");
  menu(0, 7);
  frames(60);
  CHECK(desktop());
  CHECK(open_app("Sheet.G08"));
  open_file("Values.V08");
  save_with_name(4, "Test");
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
    menu(4, kind);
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

/* After every change, only the formulas that need it are calculated. The values
   have to be the same as when the file is opened again and everything is
   calculated. The second sheet fills the memory, so the cells have to be moved
   together too. */
static void test_changes(P08_Model model, bool full) {
  static uint8_t sheet[60000], values[2][60000];
  size_t size = 0;
  sheet[size++] = 1;
  memset(sheet + size, 7, 26);
  memset(sheet + size + 26, 0xFF, 26);
  size += 52;
  for (int i = 0; i < (full ? 600 : 40); i++) {
    char text[64];
    int row_number = full ? 10 + i / 20 : i / 4;
    int column = full ? 5 + i % 20 : i % 4;
    if (full) {
      memset(text, 'a' + i % 26, 60);
      text[60] = '\0';
    } else {
      snprintf(text, sizeof(text), "%d", i);
    }
    sheet[size++] = row_number;
    sheet[size++] = column;
    sheet[size++] = strlen(text);
    memcpy(sheet + size, text, strlen(text));
    size += strlen(text);
  }
  start_desk08(model, "Test.S08", sheet, size);
  open_document("Test.S08");
  for (int i = 0; i < (full ? 40 : 60); i++) {
    char cell[8], text[64];
    int action = rand() % (full ? 7 : 12);
    snprintf(cell, sizeof(cell), "%c%d", 'A' + rand() % 4, 1 + rand() % 10);
    int a = rand() % 10 + 1, b = rand() % 10 + 1;
    char c = 'A' + rand() % 4, d = 'A' + rand() % 4;
    if (action < 3) {
      snprintf(text, sizeof(text), "%d", rand() % (full ? 1000000 : 100));
      put(cell, text);
    } else if (action < 5) {
      snprintf(text, sizeof(text), "=%c%d+%c%d", c, a, d, b);
      put(cell, text);
    } else if (action == 5) {
      snprintf(text, sizeof(text), "=SUM(%c%d:%c%d)", c, a, d, b);
      put(cell, text);
    } else if (action == 6) {
      go(cell);
      press(0x7F);
    } else if (action == 7) {
      go(cell);
      press((rand() % 2 ? 'C' : 'X') - 0x40);
      snprintf(cell, sizeof(cell), "%c%d", c, a);
      go(cell);
      press('V' - 0x40);
    } else if (action < 10) {
      go(cell);
      menu(3, rand() % 4); /* Rows and columns */
    } else {
      go(cell);
      mods(1);
      press(P08_KEY_DOWN);
      press(P08_KEY_DOWN);
      press(P08_KEY_RIGHT);
      mods(0);
      if (action == 10) {
        menu(1, 6 + rand() % 2); /* Fill */
      } else {
        menu(3, 7 + rand() % 2); /* Sort */
      }
    }
    CHECK(!asking());
  }
  int sizes[2];
  for (int i = 0; i < 2; i++) {
    if (i == 0) {
      save();
    }
    save_with_name(6, "Values");
    sizes[i] = read_file(DOCUMENTS "Values.V08", values[i], sizeof(values[i]));
    press('Q' - 0x40);
    frames(100);
    settle();
    if (i == 0) {
      open_document("Test.S08");
    }
  }
  CHECK(sizes[0] > 20 && sizes[0] == sizes[1]);
  CHECK(memcmp(values[0], values[1], sizes[0]) == 0);
  if (memcmp(values[0], values[1], sizes[0])) {
    printf("[%.400s]\n[%.400s]\n", values[0], values[1]);
  }
  CHECK(no_damage());
}

/* The hash of the sheet: all cells, the columns, and the values. The order of
   the cells in the file does not matter. */
static uint32_t sheet_hash(void) {
  static uint8_t data[60000];
  static Cell cells[250][26];
  Cell cell;
  save();
  size_t size = read_file(DOCUMENTS "Test.S08", data, sizeof(data));
  memset(cells, 0, sizeof(cells));
  for (size_t at = 53; next_cell(data, size, &at, &cell);) {
    cells[cell.row][cell.column] = cell;
  }
  uint32_t hash = 2166136261u;
  for (size_t i = 0; i < 53; i++) {
    hash = (hash ^ data[i]) * 16777619u;
  }
  for (size_t i = 0; i < sizeof(cells); i++) {
    hash = (hash ^ ((uint8_t *)cells)[i]) * 16777619u;
  }
  save_with_name(6, "Values");
  size = read_file(DOCUMENTS "Values.V08", data, sizeof(data));
  for (size_t i = 0; i < size; i++) {
    hash = (hash ^ data[i]) * 16777619u;
  }
  return hash;
}

/* The same as test_undo_write in Sheet. If the memory is nearly full, there is
   only space for the last changes in the log. */
static void test_undo_sheet(P08_Model model, bool full) {
  static uint8_t sheet[60000];
  size_t size = 53;
  sheet[0] = 1;
  memset(sheet + 1, 7, 26);
  memset(sheet + 27, 0xFF, 26);
  for (int i = 0; i < (full ? 520 : 40); i++) {
    char text[64];
    if (full && i >= 40) {
      memset(text, 'a' + i % 26, 60);
      text[60] = '\0';
    } else if (i % 4 == 3) {
      snprintf(text, sizeof(text), "=SUM(A1:B%d)+C%d", i / 4 + 1, i / 4 + 2);
    } else {
      snprintf(text, sizeof(text), "%d", i);
    }
    sheet[size++] = i < 40 ? i / 4 : 10 + i / 20;
    sheet[size++] = i < 40 ? i % 4 : 5 + i % 20;
    sheet[size++] = strlen(text);
    memcpy(sheet + size, text, strlen(text));
    size += strlen(text);
  }
  start_desk08(model, "Test.S08", sheet, size);
  open_document("Test.S08");
  uint32_t start = sheet_hash();
  int undone = 0;
  for (int i = 0; i < 30; i++) {
    char cell[8], text[64];
    int action = rand() % 16;
    bool compare = i % (full ? 3 : 6) == 0;
    uint32_t before = compare ? sheet_hash() : 0;
    snprintf(cell, sizeof(cell), "%c%d", 'A' + rand() % 4, 1 + rand() % 10);
    int a = rand() % 10 + 1, b = rand() % 10 + 1;
    char c = 'A' + rand() % 4, d = 'A' + rand() % 4;
    if (action < 3) {
      snprintf(text, sizeof(text), "%d", rand() % 100);
      put(cell, text);
    } else if (action < 5) {
      snprintf(text, sizeof(text), "=%c%d+SUM(%c1:%c%d)", c, a, d, d, b);
      put(cell, text);
    } else if (action == 5) {
      go(cell);
      mods(1);
      press(P08_KEY_DOWN);
      press(P08_KEY_RIGHT);
      mods(0);
      press(0x7F);
    } else if (action < 8) {
      go(cell);
      mods(1);
      press(P08_KEY_DOWN);
      press(P08_KEY_RIGHT);
      mods(0);
      press((action == 6 ? 'C' : 'X') - 0x40);
      snprintf(cell, sizeof(cell), "%c%d", c, a);
      go(cell);
      press('V' - 0x40);
    } else if (action < 11) {
      go(cell);
      menu(3, rand() % 4); /* Rows and columns */
    } else if (action == 11) {
      menu(3, 4 + rand() % 3); /* Width */
    } else {
      go(cell);
      mods(1);
      press(P08_KEY_DOWN);
      press(P08_KEY_DOWN);
      press(P08_KEY_RIGHT);
      mods(0);
      if (action == 12) {
        menu(1, 6 + rand() % 2); /* Fill */
      } else if (action == 13) {
        menu(3, 7 + rand() % 2); /* Sort */
      } else {
        menu(2, rand() % 14); /* Formats */
      }
    }
    CHECK(!asking());
    if (compare && *ram(ADDRESS(sheet, menu_undo)) != 1) {
      uint32_t after = sheet_hash();
      if (after != before) {
        press('Z' - 0x40);
        CHECK(sheet_hash() == before);
        press('Y' - 0x40);
        CHECK(sheet_hash() == after);
        undone++;
      }
    }
  }
  CHECK(undone > 1);
  if (!full) {
    uint32_t last = sheet_hash();
    int steps = 0;
    while (*ram(ADDRESS(sheet, menu_undo)) != 1 && steps < 100) {
      press('Z' - 0x40);
      steps++;
    }
    CHECK(steps > 10 && steps < 100);
    CHECK(sheet_hash() == start);
    while (*ram(ADDRESS(sheet, menu_redo)) != 1 && steps > 0) {
      press('Y' - 0x40);
      steps--;
    }
    CHECK(steps == 0);
    CHECK(sheet_hash() == last);
  }
  CHECK(no_damage());
}

/* A click at this pixel */
static void click_at(int x, int y) {
  P08_set_mouse(&p08, x, y, 0);
  frames(2);
  P08_set_mouse(&p08, x, y, 1);
  frames(4);
  P08_set_mouse(&p08, x, y, 0);
  settle();
}

/* Formats, dates, sorting, filling, finding and fixed headings */
static void test_sheet_formats(P08_Model model) {
  enum { EDIT = 1, FORMAT = 2, CELLS = 3 };
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Sheet.G08"));
  put("A1", "Name");
  put("B1", "Value");
  put("A2", "pear");
  put("A3", "Apple");
  put("A4", "fig");
  put("B2", "1234567.891");
  put("B3", "-0.5");
  put("B4", "20");
  put("C2", "=B2*2");
  put("C3", "=B3*2");
  put("C4", "=$B$4+A9");
  put("D1", "2024-02-28");
  put("D2", "=D1+2");
  put("D3", "2023-02-29"); /* There is no such day */
  put("D4", "1900.1.1");
  put("D5", "31/12/2026"); /* Neither */
  put("E1", "12.5%");
  put("E2", "=E1*2");
  go("B2");
  menu(FORMAT, 8); /* Money */
  go("D2");
  menu(FORMAT, 10); /* Date */
  go("E2");
  menu(FORMAT, 9); /* Percent */
  save_with_name(4, "Test");
  FORMAT_IS("B2", 4);
  FORMAT_IS("D1", 6);
  FORMAT_IS("E1", 5);
  CELL_IS("D1", "2024-02-28");
  save_with_name(6, "Values");
  CHECK(text_is(DOCUMENTS "Values.V08",
                "\"Name\",\"Value\",,2024-02-28,12.5%\n"
                "\"pear\",1234567.89,2469135.782,2024-03-01,25%\n"
                "\"Apple\",-0.5,-1,\"2023-02-29\",\n"
                "\"fig\",20,20,1900-01-01,\n"
                ",,,\"31/12/2026\",\n"));

  /* The second time it takes the format away */
  go("A1");
  mods(1);
  press(P08_KEY_RIGHT);
  mods(0);
  menu(FORMAT, 0);  /* Bold */
  menu(FORMAT, 3);  /* Centre */
  menu(FORMAT, 11); /* Line under */
  save();
  FORMAT_IS("A1", 0x48);
  FORMAT_IS("B1", 0x48);
  BORDER_IS("B1", 0x20);
  menu(FORMAT, 0);
  menu(FORMAT, 13);
  save();
  FORMAT_IS("A1", 0x40);
  BORDER_IS("A1", 0);
  go("B2");
  mods(1);
  press(P08_KEY_RIGHT);
  press(P08_KEY_DOWN);
  mods(0);
  menu(FORMAT, 12); /* Box */
  save();
  BORDER_IS("B2", 0x50);
  BORDER_IS("C2", 0x90);
  BORDER_IS("B3", 0x60);
  BORDER_IS("C3", 0xA0);

  /* All of the table by the names: the first row is a text above a text, so it
     has to be fixed first */
  go("A2");
  menu(CELLS, 9);
  menu(CELLS, 7);
  save();
  CELL_IS("A1", "Name");
  CELL_IS("A2", "Apple");
  CELL_IS("A3", "fig");
  CELL_IS("A4", "pear");
  CELL_IS("C2", "=B2*2");
  CELL_IS("C3", "=$B$4+A8");
  CELL_IS("C4", "=B4*2");
  BORDER_IS("B4", 0x50);
  go("B4");
  menu(CELLS, 8); /* Down by the values */
  save();
  CELL_IS("A2", "pear");
  CELL_IS("A3", "fig");
  CELL_IS("A4", "Apple");
  press('Z' - 0x40);
  press('Z' - 0x40);
  save();
  CELL_IS("A2", "pear");
  CELL_IS("A3", "Apple");
  CELL_IS("C4", "=$B$4+A9");
  uint8_t data[64];
  CHECK(read_file(DOCUMENTS "Test.S08", data, sizeof(data)) >= 64);
  CHECK(data[53] == 0xFE && data[54] == 1 && data[55] == 0);

  /* The fixed row stays, the others scroll */
  go("A40");
  CHECK(*ram(ADDRESS(sheet, view_row)) > 20);
  CHECK(*ram(ADDRESS(sheet, fix_rows)) == 1);
  go("A1");
  menu(CELLS, 9);
  CHECK(*ram(ADDRESS(sheet, fix_rows)) == 0);

  /* Filling, the formulas change */
  put("G1", "=A1");
  go("G1");
  mods(1);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  mods(0);
  press('D' - 0x40);
  go("H3");
  press('R' - 0x40);
  save();
  CELL_IS("G3", "=A3");
  CELL_IS("H3", "=B3");

  /* The columns move, and the formulas know it */
  go("B1");
  menu(CELLS, 2);
  save();
  CELL_IS("B1", "");
  CELL_IS("C1", "Value");
  CELL_IS("D2", "=C2*2");
  CELL_IS("H3", "=A3");
  menu(CELLS, 3);
  save();
  CELL_IS("B1", "Value");
  CELL_IS("C2", "=B2*2");

  /* Find looks at the texts and at the values */
  go("A1");
  menu(EDIT, 8);
  write_text("2469");
  press('\n');
  CHECK(!asking() && *ram(at.sheet_col) == 2 && *ram(at.sheet_row) == 1);
  menu(EDIT, 8);
  press(P08_KEY_END);
  for (int i = 0; i < 4; i++) {
    press('\b');
  }
  write_text("PPL");
  press('\n');
  CHECK(!asking() && *ram(at.sheet_col) == 0 && *ram(at.sheet_row) == 2);
  press(P08_KEY_F1 + 2);
  CHECK(!asking() && *ram(at.sheet_col) == 6 && *ram(at.sheet_row) == 2);

  /* The button Sum */
  go("B5");
  click_at(36 * 8, 24 + 6);
  press('\n');
  save();
  CELL_IS("B5", "=SUM(B2:B4)");
  CHECK(no_damage());
}

/* Texts in formulas, and the functions that are not in the random test */
static void test_functions(P08_Model model) {
  static const struct {
    const char *formula, *value;
  } tests[] = {
      {"=A1&\" and \"&A2", "\"pear and Apple\""},
      {"=A1", "\"pear\""},
      {"=1+2&\"x\"&B1*2", "\"3x20\""},
      {"=A1=\"PEAR\"", "1"},
      {"=A1<A2", "0"},
      {"=5<A1", "1"},
      {"=A1+5", "5"},
      {"=IF(B1>5,\"yes, (\",\"no\")", "\"yes, (\""},
      {"=IF(B1<5,\"yes, (\",\"no\")", "\"no\""},
      {"=AND(B1>5,A1=\"pear\",1)", "1"},
      {"=AND(B1>5,0,1)", "0"},
      {"=OR(0,0,B1=3)", "0"},
      {"=OR(0,1,B1=3)", "1"},
      {"=NOT(B1)", "0"},
      {"=SQRT(2)", "1.4142"},
      {"=SQRT(1000000)", "1000"},
      {"=SQRT(0)", "0"},
      {"=SQRT(-1)", "Error"},
      {"=MOD(17,5)", "2"},
      {"=MOD(99999,100000)", "99999"},
      {"=MOD(5,0)", "Div/0"},
      {"=LEN(A1&A2)", "9"},
      {"=UPPER(A1)", "\"PEAR\""},
      {"=LEFT(A2,3)", "\"App\""},
      {"=LEFT(A2,300)", "\"Apple\""},
      {"=RIGHT(A2,2)", "\"le\""},
      {"=RIGHT(12345,2)+1", "1"},
      {"=MID(A2,2,3)", "\"ppl\""},
      {"=MID(A2,9,3)", "\"\""},
      {"=MID(A2,0,3)", "Error"},
      {"=YEAR(D1)", "2024"},
      {"=MONTH(D1)", "2"},
      {"=DAY(D1+1)", "1"},
      {"=WEEKDAY(D1)", "4"},
      {"=LOOKUP(\"APPLE\",A1:C4,3)", "200"},
      {"=LOOKUP(40,B1:C4,2)", "400"},
      {"=LOOKUP(\"fig\",A1:C4,1)", "\"fig\""},
      {"=LOOKUP(\"kiwi\",A1:C4,3)", "None"},
      {"=LOOKUP(1,2,3)", "Error"},
      {"=COUNTIF(A1:A4,\"pear\")", "2"},
      {"=COUNTIF(B1:B4,20)", "1"},
      {"=SUMIF(A1:A4,\"pear\",B1:B4)", "50"},
      {"=SUMIF(A1:A4,LOWER,B1:B4)", "Error"},
      {"=SUM(A1:B4,\"a\",5)", "105"},
      {"=COUNT(A1:B4)", "4"},
      {"=AVERAGE(B1:B4)", "25"},
      {"=LEFT(UPPER(LOOKUP(\"fig\",A1:C4,1)),LEN(\"ab\"))", "\"FI\""},
      {"=\"open", "Error"},
      {"=1&", "Error"},
      {"=LEN(1,2)", "Error"},
      {"=LEN(A1:A2)", "Error"},
      {"=E1&E1", "\"pear and Applepear and Apple\""},
      {"=UNKNOWN(1)", "Error"},
      {"=BARS(A1:B4)", "\"Chart\""},
      {"=PIE(A1:B4,A2,1)", "\"Apple\""},
      {"=LINES(A1)", "Error"},
      {"=BARS(A1:B4,1,2,3,4)", "Error"},
  };
  const int count = sizeof(tests) / sizeof(tests[0]);
  static const char *const names[] = {"pear", "Apple", "fig", "pear"};
  static uint8_t sheet[8000];
  size_t size = 53;
  sheet[0] = 1;
  memset(sheet + 1, 7, 26);
  memset(sheet + 27, 0xFF, 26);
  for (int i = 0; i < 13 + count; i++) {
    char text[64];
    int row = i < 12 ? i / 3 : i == 12 ? 0 : i - 13;
    int column = i < 12 ? i % 3 : i == 12 ? 3 : 4;
    if (i == 12) {
      strcpy(text, "2024-02-29");
    } else if (column == 0) {
      strcpy(text, names[row]);
    } else if (column < 3) {
      snprintf(text, sizeof(text), "%d", (row + 1) * (column == 1 ? 10 : 100));
    } else {
      strcpy(text, tests[row].formula);
    }
    sheet[size++] = row;
    sheet[size++] = column;
    sheet[size++] = strlen(text);
    memcpy(sheet + size, text, strlen(text));
    size += strlen(text);
  }
  start_desk08(model, "Test.S08", sheet, size);
  open_document("Test.S08");
  for (int round = 0; round < 3; round++) {
    if (round == 1) { /* The texts get longer, then shorter again */
      put("A1", "a pear which is so long that it does not fit");
    } else if (round == 2) {
      put("A1", "pear");
    }
    save_with_name(6, "Values");
    static char values[8000];
    int length = read_file(DOCUMENTS "Values.V08", (uint8_t *)values,
                           sizeof(values) - 1);
    values[length > 0 ? length : 0] = '\0';
    char *line = strtok(values, "\n");
    if (round == 1) {
      CHECK(line && strlen(line) > 30 && strstr(line, "a pear which is so"));
      continue;
    }
    for (int i = 0; i < count; i++) {
      const char *value = line;
      for (int j = 0; value && j < 4; j++) {
        value = strchr(value, ',');
        value = value ? value + 1 : NULL;
      }
      if (!value || strcmp(value, tests[i].value) != 0) {
        printf("  %s is %s instead of %s\n", tests[i].formula, value,
               tests[i].value);
        CHECK(false);
      }
      line = strtok(NULL, "\n");
    }
  }
  CHECK(no_damage());
}

/* A chart that is kept in the table follows its values. Part of the picture is
   compared with the heights of the bars. */
static void test_charts(P08_Model model) {
  static const char *const texts[] = {"Item", "One", "Two", "a", "10", "20",
                                      "b",    "40",  "0",   "c", "20", "30"};
  static uint8_t sheet[2000], picture[3][5200];
  size_t size = 53;
  sheet[0] = 1;
  memset(sheet + 1, 7, 26);
  memset(sheet + 27, 0xFF, 26);
  for (int i = 0; i < 12; i++) {
    sheet[size++] = i / 3;
    sheet[size++] = i % 3;
    sheet[size++] = strlen(texts[i]);
    memcpy(sheet + size, texts[i], strlen(texts[i]));
    size += strlen(texts[i]);
  }
  start_desk08(model, "Test.S08", sheet, size);
  open_document("Test.S08");
  menu(4, 3); /* There is no chart yet */
  CHECK(asking());
  press('\n');
  mods(1);
  for (int i = 0; i < 5; i++) {
    press(i < 3 ? P08_KEY_DOWN : P08_KEY_RIGHT);
  }
  mods(0);
  menu(4, 0);
  CHECK(windows() == 2);
  press('\t');
  press('\n'); /* Keep */
  CHECK(windows() == 2);
  for (const char *c = "All \"of\" it\tUnder\tBeside"; *c; c++) {
    press(*c);
  }
  press('\n');
  settle();
  CHECK(windows() == 1 && !asking());
  menu(0, 3); /* Save */
  settle();
  CELL_IS("A5", "=BARS(A1:C4,\"All 'of' it\",\"Under\",\"Beside\")");
  go("A5");
  for (int i = 0; i < 3; i++) {
    static const char *const names[] = {"One", "Two", "Three"};
    char path[64];
    menu(4, 3);
    CHECK(windows() == 2);
    press('\n');
    write_name(names[i]);
    CHECK(windows() == 1 && !asking());
    snprintf(path, sizeof(path), DOCUMENTS "%s.I08", names[i]);
    CHECK(read_file(path, picture[i], sizeof(picture[i])) == 5122);
    /* Bars start at column 2, a value has 8 columns, a bar has 3. The highest
       one starts in row 25, the lowest line is row 109. */
    int top[6];
    for (int j = 0; j < 6; j++) {
      int byte = 2 + 2 + j / 2 * 8 + j % 2 * 3 + 1;
      top[j] = 109;
      while (top[j] > 25 && picture[i][byte + (top[j] - 1) * 32] != 0x00) {
        top[j]--;
      }
    }
    static const int expected[2][6] = {{88, 67, 25, 109, 67, 46},
                                       {25, 99, 88, 109, 99, 93}};
    for (int j = 0; j < 6; j++) {
      int right = expected[i > 0][j];
      if (abs(top[j] - right) > 1) {
        printf("  bar %d of picture %d starts at %d, not at %d\n", j, i, top[j],
               right);
        CHECK(false);
      }
    }
    if (i == 0) {
      put("B2", "160");
      go("A5");
    } else if (i == 1) { /* Its range moves with the cells */
      go("A1");
      menu(3, 0);
      menu(0, 3); /* Save */
      settle();
      CELL_IS("A6", "=BARS(A2:C5,\"All 'of' it\",\"Under\",\"Beside\")");
      go("A6");
    }
  }
  CHECK(memcmp(picture[1], picture[2], 5122) == 0);
  press('z' - 'a' + 1);
  put("E1", "=LINES(A2:C5)");
  go("E1");
  menu(4, 3);
  CHECK(windows() == 2);
  press(P08_KEY_ESCAPE);
  put("E2", "=PIE(A3:A9)"); /* Only texts */
  go("E2");
  menu(4, 3);
  CHECK(asking());
  press('\n');
  CHECK(windows() == 1);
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

/* A saved presentation: version, slides, theme, then for each of them: size (2
   bytes), effect, seconds, objects. An object: size, type, style, x, y, w, h,
   flags, text. */
enum { IN_TEXT, IN_BOX, IN_CIRCLE, IN_LINE, IN_LINE_UP, IN_PICTURE, IN_NOTES };
typedef struct {
  uint8_t size, type, style, x, y, w, h, flags;
  char text[];
} SlideObject;
static uint8_t deck[60000];
static int deck_size;

static const uint8_t *deck_slide(int number) {
  const uint8_t *at = deck + 3;
  while (number-- > 0) {
    at += 2 + (at[0] << 8 | at[1]);
  }
  return at + 2;
}

static const SlideObject *slide_object(int slide, int number) {
  const uint8_t *at = deck_slide(slide);
  if (number >= at[2]) {
    static const SlideObject none = {.type = 99};
    return &none;
  }
  at += 3;
  while (number-- > 0) {
    at += *at;
  }
  return (const SlideObject *)at;
}

static void save_deck(void) {
  save();
  deck_size = read_file(DOCUMENTS "Test.P08", deck, sizeof(deck));
  CHECK(deck_size > 5 && deck[0] == 2);
}

static bool slide_text(int slide, int number, const char *text) {
  return strcmp(slide_object(slide, number)->text, text) == 0;
}

/* The show has no window */
static bool show_starts(int item) {
  menu_start(5, item);
  for (int i = 0; i < 1500 && windows() > 0; i++) {
    frames(1);
  }
  frames(200);
  return windows() == 0;
}

static void test_slides(P08_Model model) {
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Slides.G08"));
  write_text("First");
  press('\n');
  write_text("sub\btitle");
  menu(2, 0);
  write_text("Second");
  press(P08_KEY_DOWN);
  write_text("Point");
  menu(5, 6); /* Effect: wipe, only here */
  press(P08_KEY_DOWN);
  press('\n');
  press(27);
  menu(2, 1); /* Copy */
  press(P08_KEY_END);
  write_text("!");
  menu(2, 3); /* Up */
  save_with_name(4, "Test");
  save_deck();
  CHECK(deck[1] == 3 && deck[2] == 0);
  CHECK(slide_text(0, 0, "First") && slide_text(0, 1, "sutitle"));
  CHECK(slide_text(1, 0, "Second!") && slide_text(1, 1, "Point"));
  CHECK(slide_text(2, 0, "Second") && slide_text(2, 1, "Point"));
  CHECK(deck_slide(0)[0] == 0 && deck_slide(1)[0] == 1);
  menu(2, 2); /* Delete */
  save_deck();
  CHECK(deck[1] == 2 && slide_text(1, 0, "Second"));
  CHECK(print_document() == 1);

  /* The show goes to the end, then the window comes back */
  CHECK(show_starts(0));
  P08_press_key(&p08, ' ');
  frames(200);
  CHECK(windows() == 0 && *ram(at.cur_slide) == 1);
  P08_press_key(&p08, P08_KEY_LEFT);
  frames(400);
  CHECK(windows() == 0 && *ram(at.cur_slide) == 0);
  P08_press_key(&p08, '\n');
  frames(200);
  P08_press_key(&p08, '\n');
  frames(200);
  CHECK(settle() && windows() == 1);
  press('Q' - 0x40);
  frames(60);
  CHECK(desktop() && no_damage());
  open_document("Office talk.P08");
  CHECK(print_document() == 3);
  printf("The slides: %08X\n", print_hash);
}

/* Moves the mouse with the button down */
static void drag(int x, int y, int to_x, int to_y) {
  P08_set_mouse(&p08, x, y, 0);
  frames(2);
  P08_set_mouse(&p08, x, y, 1);
  frames(30);
  for (int i = 1; i <= 4; i++) {
    P08_set_mouse(&p08, x + (to_x - x) * i / 4, y + (to_y - y) * i / 4, 1);
    frames(6);
  }
  P08_set_mouse(&p08, to_x, to_y, 0);
  settle();
}

/* The first version of the files, and one with the most slides */
static void test_old_slides(P08_Model model) {
  static uint8_t old[3 + 200 * 256];
  memset(old, 0, sizeof(old));
  old[0] = 1;
  old[1] = 4;
  old[2] = 1;
  for (int i = 0; i < 4; i++) { /* Title, list, text and picture */
    uint8_t *slide = old + 3 + i * 256;
    slide[0] = i;
    slide[1] = i;
    strcpy((char *)slide + 2, "Title");
    strcpy((char *)slide + 32, "One");
    strcpy((char *)slide + 92, "Three");
    strcpy((char *)slide + 212, "Office chart");
  }
  start_desk08(model, "Test.P08", old, 3 + 4 * 256);
  open_document("Test.P08");
  save_deck();
  CHECK(deck[1] == 4 && deck[2] == 1);
  for (int i = 0; i < 4; i++) {
    CHECK(deck_slide(i)[0] == i && deck_slide(i)[2] == 2);
    CHECK(slide_text(i, 0, "Title") && slide_object(i, 0)->flags == 1);
  }
  CHECK(slide_text(0, 1, "One") && slide_object(0, 1)->style == 0x44);
  CHECK(slide_text(1, 1, "One\n\nThree") && slide_object(1, 1)->style == 0x24);
  CHECK(slide_text(2, 1, "One\n\nThree") && slide_object(2, 1)->style == 4);
  CHECK(slide_text(3, 1, "Office chart"));
  CHECK(slide_object(3, 1)->type == IN_PICTURE && slide_object(3, 1)->w == 32);
  press('Q' - 0x40);
  frames(100);
  settle();

  old[1] = 200;
  for (int i = 0; i < 200; i++) {
    uint8_t *slide = old + 3 + i * 256;
    memset(slide, 'i', 212);
    slide[0] = 1;
    slide[1] = 0;
  }
  start_desk08(model, "Test.P08", old, sizeof(old));
  open_document("Test.P08");
  CHECK(!asking());
  menu(2, 0); /* There can be no more of them */
  CHECK(asking());
  press('\n');
  write_text("ab");
  save_deck();
  CHECK(deck[1] == 200 && strlen(slide_object(199, 1)->text) == 6 * 30 - 1);
  CHECK(strncmp(slide_object(0, 0)->text + 29, "ab", 3) == 0);
  CHECK(no_damage());
}

/* Texts, shapes and pictures in any place, notes, themes and times */
static void test_slide_objects(P08_Model model) {
  enum { EDIT = 1, SLIDE = 2, INSERT = 3, FORMAT = 4, SHOW = 5 };
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Slides.G08"));
  write_text("Title");
  save_with_name(4, "Test");

  /* A blue box, moved with the keys, then its size */
  menu(INSERT, 1);
  menu(FORMAT, 12);
  for (int i = 0; i < 5; i++) {
    press(P08_KEY_DOWN);
  }
  press('\n');
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  press(P08_KEY_UP);
  mods(1);
  press(P08_KEY_LEFT);
  press(P08_KEY_DOWN);
  mods(0);
  save_deck();
  const SlideObject *box = slide_object(0, 2);
  CHECK(box->type == IN_BOX && (box->style & 7) == 5);
  CHECK(box->x == 15 && box->y == 66 && box->w == 11 && box->h == 52);

  /* The mouse: row 24 of the screen is the first one in the window, the slide
     starts 14 rows and 1 column after that */
  drag(8 + 18 * 8, 38 + 80, 8 + 8 * 8, 38 + 60);
  drag(8 + 15 * 8 + 4, 38 + 95, 8 + 19 * 8 + 4, 38 + 105);
  save_deck();
  box = slide_object(0, 2);
  CHECK(box->x == 5 && box->y == 46);
  CHECK(box->w == 15 && box->h == 62);

  /* It cannot leave the slide */
  drag(8 + 8 * 8, 38 + 60, 319, 38 + 60);
  save_deck();
  CHECK(slide_object(0, 2)->x + slide_object(0, 2)->w == 38);
  for (int i = 0; i < 4; i++) { /* The sizes and the places again */
    press('Z' - 0x40);
  }
  press('Y' - 0x40);
  save_deck();
  CHECK(slide_object(0, 2)->type == IN_BOX && slide_object(0, 2)->w == 11);

  /* A text over it: long lines are broken */
  menu(INSERT, 0);
  write_text("A text that is longer than its line");
  press('A' - 0x40); /* Nothing */
  menu(FORMAT, 0);
  menu(FORMAT, 3);
  save_deck();
  const SlideObject *text = slide_object(0, 3);
  CHECK(text->style == 1 && text->flags == 0x80 && text->h == 24);
  CHECK(slide_text(0, 3, "A text that is longer than its line"));

  /* Copied and pasted, and the text into a text */
  press('C' - 0x40);
  press(27);
  press('V' - 0x40);
  save_deck();
  CHECK(slide_object(0, 4)->type == IN_TEXT);
  CHECK(slide_object(0, 4)->x == text->x + 1);
  CHECK(slide_text(0, 4, "A text that is longer than its line"));
  press('X' - 0x40);
  press('\t'); /* The title */
  press('\n');
  press('V' - 0x40);
  save_deck();
  CHECK(slide_text(0, 0, "TitleA text that is longer than its line"));
  CHECK(deck_slide(0)[2] == 4);
  press('Z' - 0x40);

  /* To the back, and removed */
  press('\t');
  press(27);
  press('\t');
  press('\t');
  press('\t');
  press('\t');
  menu(EDIT, 7);
  save_deck();
  CHECK(slide_object(0, 0)->type == IN_TEXT &&
        slide_object(0, 0)->flags == 128);
  press(P08_KEY_DELETE);
  save_deck();
  CHECK(slide_text(0, 0, "Title") && deck_slide(0)[2] == 3);

  /* Notes, a theme, 1 second for all of the slides */
  menu(SHOW, 3);
  write_text("Do not forget");
  menu(SHOW, 3);
  menu(SHOW, 5);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press('\n');
  menu(SLIDE, 0);
  write_text("Next");
  menu(SHOW, 7);
  press(P08_KEY_END);
  press('\b');
  write_text("1\n");
  press('\n');
  save_deck();
  CHECK(deck[2] == 2 && deck[1] == 2);
  CHECK(deck_slide(0)[1] == 1 && deck_slide(1)[1] == 1);
  CHECK(slide_object(0, 3)->type == IN_NOTES);
  CHECK(slide_text(0, 3, "Do not forget"));

  /* The show goes on alone, and ends */
  CHECK(show_starts(0));
  frames(700);
  CHECK(settle() && windows() == 1);

  /* The overview */
  menu(SHOW, 2);
  frames(300);
  settle();
  CHECK(windows() == 2);
  press(P08_KEY_LEFT);
  press('\n');
  CHECK(windows() == 1 && *ram(at.cur_slide) == 0);

  /* Two pages with notes, and another program copied a text */
  CHECK(print_document() == 1);
  press('Q' - 0x40);
  frames(60);
  CHECK(desktop());
  open_document("Test.P08");
  save_deck();
  CHECK(deck[2] == 2 && slide_text(0, 3, "Do not forget"));
  CHECK(no_damage());
}

/* Any commands: Undo takes all of them back, Redo does them again */
static void test_undo_slides(P08_Model model, int rounds) {
  static uint8_t before[sizeof(deck)], after[sizeof(deck)];
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Slides.G08"));
  write_text("Title");
  save_with_name(4, "Test");
  while (rounds--) {
    save_deck();
    int size = deck_size, steps;
    memcpy(before, deck, size);
    for (int i = 0; i < 4; i++) {
      int action = rand() % 12;
      if (action < 2) {
        write_text(rand() % 2 ? "abc de" : "xy\bz\n");
      } else if (action == 2) {
        menu(3, rand() % 5);
        press(27);
      } else if (action == 3) {
        menu(2, 5 + rand() % 3); /* Layouts */
      } else if (action == 4 && deck[1] < 8) {
        menu(2, rand() % 2);
      } else if (action == 5 && *ram(at.slides) > 1) {
        menu(2, 2);
      } else if (action == 6 && *ram(at.cur_slide) > 0) {
        menu(2, 3);
      } else if (action == 7) {
        press(P08_KEY_PAGE_UP);
        press('\t');
        press(P08_KEY_DELETE);
      } else if (action == 8) {
        press(27);
        mods(rand() % 2);
        press(P08_KEY_RIGHT);
        press(P08_KEY_DOWN);
        press(P08_KEY_UP + rand() % 4);
        mods(0);
      } else if (action == 9) {
        menu(5, 5);
        press(rand() % 2 ? P08_KEY_DOWN : P08_KEY_UP);
        press('\n');
      } else {
        press('\t');
      }
      if (asking()) { /* The slide is full */
        press('\n');
      }
    }
    save_deck();
    int new_size = deck_size;
    memcpy(after, deck, new_size);
    for (steps = 0; steps < 16; steps++) {
      if (deck_size == size && memcmp(deck, before, size) == 0) {
        break;
      }
      press('Z' - 0x40);
      save_deck();
    }
    CHECK(steps < 16);
    for (steps = 0; steps < 16; steps++) {
      if (deck_size == new_size && memcmp(deck, after, new_size) == 0) {
        break;
      }
      press('Y' - 0x40);
      save_deck();
    }
    CHECK(steps < 16);
  }
  CHECK(no_damage());
}

/*----------------------------------- Cards ----------------------------------*/

#define MOST_CARDS 60
#define CARD_FIELDS 5

enum { IS_TEXT, IS_NUMBER, IS_DATE, IS_YES, IS_CHOICE };
static const char *const field_names[] = {"Name", "Amount", "Day", "Paid",
                                          "Kind"};
static const char *const choices[] = {"Zinc", "Copper", "iron"};

typedef char CardValues[CARD_FIELDS][32];
typedef struct {
  int count;
  CardValues cards[MOST_CARDS];
} Box;
static Box box;

static int word(uint16_t address) {
  return *ram(address) << 8 | *ram(address + 1);
}

/* The order of the values: see sort.A08 */
static void make_key(uint8_t *key, int type, const char *text, bool down) {
  memset(key, 0, 48);
  if (!*text) {
    key[0] = 0xFF;
    return;
  }
  bool negative = type == IS_NUMBER && *text == '-';
  if (type == IS_YES || type == IS_CHOICE) {
    key[0] = type == IS_YES ? (*text == 'Y' ? 1 : 2) : 0xFE;
    for (int i = 0; type == IS_CHOICE && i < 3; i++) {
      if (strcmp(text, choices[i]) == 0) {
        key[0] = i + 1;
      }
    }
  } else {
    int length = 0;
    text += negative;
    if (*text >= '0' && *text <= '9') {
      text += strspn(text, "0");
      key[length++] =
          (type == IS_NUMBER ? 0x80 : 0x20) + (int)strspn(text, "0123456789");
    } else if (type == IS_NUMBER) {
      negative = false; /* It is not a number */
      key[length++] = 0xF0;
    }
    for (; *text; text++) {
      key[length++] = *text >= 'a' && *text <= 'z' ? *text - 32 : *text;
    }
  }
  for (int i = 0; negative != down && i < 48; i++) {
    key[i] ^= 0xFF;
  }
}

static int compare_values(int type, const char *a, const char *b, bool down) {
  uint8_t keys[2][48];
  make_key(keys[0], type, a, down);
  make_key(keys[1], type, b, down);
  return memcmp(keys[0], keys[1], 48);
}

static int field_types[CARD_FIELDS];

static void sort_box(int field, bool down, int then, bool then_down) {
  for (int i = 1; i < box.count; i++) {
    for (int j = i; j > 0; j--) {
      CardValues *a = &box.cards[j - 1], *b = &box.cards[j];
      int order =
          compare_values(field_types[field], (*a)[field], (*b)[field], down);
      if (order == 0 && then >= 0) {
        order = compare_values(field_types[then], (*a)[then], (*b)[then],
                               then_down);
      }
      if (order <= 0) {
        break;
      }
      CardValues kept;
      memcpy(kept, *a, sizeof(kept));
      memcpy(*a, *b, sizeof(kept));
      memcpy(*b, kept, sizeof(kept));
    }
  }
}

static bool has_text(const char *text, const char *needle, bool start) {
  for (; *text; text++) {
    int i = 0;
    while (needle[i] && text[i] && (text[i] | 32) == (needle[i] | 32)) {
      i++;
    }
    if (!needle[i]) {
      return true;
    }
    if (start) {
      return false;
    }
  }
  return false;
}

static bool card_passes(CardValues card, int field, int test,
                        const char *needle) {
  bool passes = false;
  for (int f = 0; f < CARD_FIELDS; f++) {
    const char *value = card[f];
    if (field >= 0 && f != field) {
      continue;
    }
    int order =
        *value ? compare_values(field_types[f], value, needle, false) : 2;
    passes |= test < 2                 ? has_text(value, needle, test == 1)
              : test == 2 || test == 3 ? order == 0
              : test == 4              ? order < 0
              : test == 5              ? *value && order > 0
                                       : *value != 0;
  }
  return test == 3 || test == 6 ? !passes : passes;
}

static void random_value(char *text, int type) {
  *text = '\0';
  if (rand() % 5 == 0) {
    return;
  }
  if (type == IS_NUMBER) {
    sprintf(text, rand() % 2 ? "%d" : "%d.%d", rand() % 400 - 150, rand() % 90);
  } else if (type == IS_DATE) {
    sprintf(text, "20%02d-%02d-%02d", 20 + rand() % 3, 1 + rand() % 12,
            1 + rand() % 28);
  } else if (type == IS_YES) {
    strcpy(text, rand() % 2 ? "Yes" : "No");
  } else if (type == IS_CHOICE) {
    strcpy(text, choices[rand() % 3]);
  } else {
    for (int i = rand() % 9; i > 0; i--) {
      sprintf(text + strlen(text), "%c", "aBc1e 2F"[rand() % 8]);
    }
  }
}

/* The card is open, the cursor is in this field */
static bool type_value(char *old, int type) {
  char text[32];
  bool changed = *old;
  if (type == IS_YES || type == IS_CHOICE) {
    if (*old) {
      press(P08_KEY_BACKSPACE);
    }
  } else {
    for (size_t i = strlen(old); i > 0; i--) {
      press(P08_KEY_BACKSPACE);
    }
  }
  random_value(text, type);
  if (type == IS_YES || type == IS_CHOICE) {
    if (*text) {
      press(*text | 32);
    }
  } else if (type == IS_DATE && *text) { /* It gets its usual form */
    char other[32];
    sprintf(other, "%.4s/%d.%d", text, atoi(text + 5), atoi(text + 8));
    write_text(other);
  } else {
    write_text(text);
  }
  strcpy(old, text);
  return changed || *text;
}

static char *box_text(char *text, const Box *from) {
  sprintf(text, "\"%s\",\"%s\",\"%s\",\"%s\",\"%s\"\n", field_names[0],
          field_names[1], field_names[2], field_names[3], field_names[4]);
  char *end = text + strlen(text);
  for (int i = 0; i < from->count; i++) {
    const CardValues *c = &from->cards[i];
    end += sprintf(end, "\"%s\",\"%s\",\"%s\",\"%s\",\"%s\"\n", (*c)[0],
                   (*c)[1], (*c)[2], (*c)[3], (*c)[4]);
  }
  return text;
}

static void tabs(int count) {
  while (count-- > 0) {
    press('\t');
  }
}

static void choose_in_list(int item) {
  for (int i = 0; i < 12; i++) {
    press(P08_KEY_UP);
  }
  while (item-- > 0) {
    press(P08_KEY_DOWN);
  }
}

/* The window about a field, it is open */
static void fill_field(const char *name, int type, bool total) {
  for (int i = 0; i < 16; i++) {
    press(0x7F);
  }
  write_text(name);
  tabs(1);
  choose_in_list(type);
  tabs(1);
  if (type == IS_CHOICE) {
    write_text("Zinc,Copper,iron");
  }
  tabs(1);
  if (total) {
    press(' ');
  }
  tabs(1);
  press('\n');
  CHECK(!asking());
}

/* The fields that the other tests need */
static void make_fields(void) {
  for (int i = 0; i < 4; i++) {
    menu(3, 1);
    fill_field(field_names[i], i, i == IS_NUMBER);
    press(P08_KEY_RIGHT);
  }
  menu(3, 0);
  fill_field(field_names[4], IS_CHOICE, false);
  for (int i = 0; i < CARD_FIELDS; i++) {
    field_types[i] = i;
  }
}

static void go_to_card(int number) {
  while (word(at.cur) != number) {
    int old = word(at.cur);
    press(old < number ? P08_KEY_DOWN : P08_KEY_UP);
    if (word(at.cur) == old) {
      CHECK(false);
      return;
    }
  }
}

static void go_to_field(int number) {
  for (int i = 0; i < CARD_FIELDS; i++) {
    press(P08_KEY_LEFT);
  }
  for (int i = 0; i < number; i++) {
    press(P08_KEY_RIGHT);
  }
}

/* The window for sorting */
static void sort_with(int field, bool down, int then, bool then_down) {
  menu(4, 3);
  choose_in_list(field);
  tabs(1);
  choose_in_list(then + 1);
  tabs(1);
  if (*ram(ADDRESS(cards, sort_down)) != down) {
    press(' ');
  }
  tabs(1);
  if (*ram(ADDRESS(cards, then_down)) != then_down) {
    press(' ');
  }
  tabs(1);
  press('\n');
  CHECK(!asking());
}

static void test_cards(P08_Model model, int count) {
  static char text[20000];
  static Box history[600];
  int now = 0, last = 0;
  memset(&box, 0, sizeof(box));
  start_desk08(model, NULL, NULL, 0);
  CHECK(open_app("Cards.G08"));
  make_fields();
#define KEEP() (history[++now] = box, last = now)
  for (int i = 0; i < count; i++) {
    int action = rand() % 20;
    if (box.count < 4 || (action < 7 && box.count < MOST_CARDS)) {
      press('M' - 0x40);
      CardValues *card = &box.cards[box.count++];
      memset(*card, 0, sizeof(*card));
      KEEP();
      for (int f = 0; f < CARD_FIELDS; f++) {
        bool changed = type_value((*card)[f], field_types[f]);
        press('\n');
        if (f == CARD_FIELDS - 1) {
          press(P08_KEY_ESCAPE);
        }
        if (changed) {
          KEEP();
        }
      }
    } else if (action < 10) { /* Another value */
      int number = rand() % box.count, f = rand() % CARD_FIELDS;
      go_to_card(number);
      go_to_field(f);
      press('\n');
      bool changed = type_value(box.cards[number][f], field_types[f]);
      press(P08_KEY_ESCAPE);
      if (changed) {
        KEEP();
      }
    } else if (action < 12) {
      int number = rand() % box.count;
      go_to_card(number);
      press(0x7F);
      CHECK(!asking());
      box.count--;
      memmove(box.cards[number], box.cards[number + 1],
              (box.count - number) * sizeof(box.cards[0]));
      KEEP();
    } else if (action < 13 && box.count < MOST_CARDS) { /* A copy */
      int number = rand() % box.count;
      go_to_card(number);
      press('D' - 0x40);
      press(P08_KEY_ESCAPE);
      memcpy(box.cards[box.count++], box.cards[number], sizeof(CardValues));
      KEEP();
    } else if (action < 15) {
      int f = rand() % CARD_FIELDS, then = rand() % (CARD_FIELDS + 1) - 1;
      bool down = rand() % 2, then_down = rand() % 2;
      sort_with(f, down, then, then_down);
      sort_box(f, down, then, then_down);
      KEEP();
    } else if (action < 16) { /* By this field, then the other way round */
      int f = rand() % CARD_FIELDS;
      go_to_field(f);
      sort_with((f + 1) % CARD_FIELDS, false, -1, false);
      sort_box((f + 1) % CARD_FIELDS, false, -1, false);
      KEEP();
      menu(4, 2);
      sort_box(f, false, -1, false);
      KEEP();
      menu(4, 2);
      sort_box(f, true, -1, false);
      KEEP();
    } else {
      for (int j = rand() % 5; j > 0 && now > 0; j--) {
        if (word(ADDRESS(cards, undo_ends)) == *ram(ADDRESS(cards, undo_place))
                                                   << 8) {
          break; /* The log was full, so the older steps are lost */
        }
        menu(1, 0);
        box = history[--now];
      }
      for (int j = rand() % 3; j > 0 && now < last; j--) {
        menu(1, 1);
        box = history[++now];
      }
    }
    CHECK(word(at.cards) == box.count && word(at.shown_count) == box.count);
    if (i % 20 == 19) {
      save_with_name(7, "Values");
      if (!text_is(DOCUMENTS "Values.V08", box_text(text, &box))) {
        CHECK(false);
        return;
      }
    }
  }

  /* The files are opened again */
  save_with_name(4, "Test");
  menu(0, 9); /* Quit */
  frames(60);
  CHECK(desktop());
  open_document("Test.C08");
  save_with_name(7, "Second");
  CHECK(text_is(DOCUMENTS "Second.V08", box_text(text, &box)));

  /* Find, every test with all kinds of fields */
  int needle_length = 0;
  for (int i = 0; i < 24; i++) {
    int test = i % 8, f = rand() % (CARD_FIELDS + 1) - 1;
    char needle[32];
    random_value(needle, f < 0 ? IS_TEXT : field_types[f]);
    if (test < 6 && !*needle) {
      strcpy(needle, "1");
    }
    if (test < 2) {
      needle[1 + rand() % 2] = '\0';
    }
    int found = 0;
    for (int j = 0; j < box.count; j++) {
      found += card_passes(box.cards[j], f, test, needle);
    }
    press('F' - 0x40);
    for (int j = 0; j < needle_length; j++) {
      press(0x7F);
    }
    write_text(needle);
    needle_length = strlen(needle);
    tabs(4);
    choose_in_list(f + 1);
    tabs(1);
    choose_in_list(test);
    tabs(1);
    press('\n');
    CHECK(!asking());
    CHECK(word(at.shown_count) == found && word(at.cards) == box.count);
    if (word(at.shown_count) != found) {
      printf("  %d instead of %d: field %d, test %d, [%s]\n",
             word(at.shown_count), found, f, test, needle);
    }
    if (i == 10) { /* What is changed in the list is right in the others too */
      if (found > 0) {
        press(0x7F);
        CHECK(word(at.shown_count) == found - 1);
        menu(1, 0);
        CHECK(word(at.shown_count) == box.count);
      }
    }
  }
  menu(4, 1);
  CHECK(word(at.shown_count) == box.count);
  save_with_name(7, "Third");
  CHECK(text_is(DOCUMENTS "Third.V08", box_text(text, &box)));

  /* Printing the cards, and a list with groups: a sum is right */
  CHECK(print_document() >= 1);
  menu(4, 2);
  long long sum = 0;
  for (int i = 0; i < box.count; i++) {
    const char *value = box.cards[i][1];
    const char *point = strchr(value, '.');
    int part = point ? atoi(point + 1) * (point[2] ? 100 : 1000) : 0;
    sum += atoi(value) * 10000LL + (*value == '-' ? -part : part);
  }
  for (int group = 0; group < 2; group++) {
    menu(0, 6);
    CHECK(asking());
    if (!group) {
      press(P08_KEY_ESCAPE);
    } else {
      press('\n');
    }
    p08.document_printed = false;
    P08_press_key(&p08, '\n');
    for (int i = 0; i < 60000 && !p08.document_printed; i++) {
      P08_run_frame(&p08);
    }
    settle();
    CHECK(p08.document_printed);
    double shown = atof((const char *)ram(ADDRESS(cards, edit)));
    CHECK(llabs((long long)(shown * 10000 + (shown < 0 ? -.5 : .5)) - sum) ==
          0);
  }

  /* A field is deleted */
  go_to_field(1);
  menu(3, 2);
  CHECK(asking());
  press('\n');
  save_with_name(7, "Fourth");
  strcpy(text, "\"Name\",\"Day\",\"Paid\",\"Kind\"\n");
  char *end = text + strlen(text);
  CHECK(word(ADDRESS(cards, undo_ends)) == *ram(ADDRESS(cards, undo_place))
                                               << 8); /* No Undo */
  read_file(DOCUMENTS "Fourth.V08", text + 10000, 9999);
  CHECK(memcmp(text, text + 10000, end - text) == 0);
  CHECK(strstr(text + 10000, "Amount") == NULL);
  CHECK(no_damage());
}

/* A file of the first version, as big as it could be */
static void test_old_cards(P08_Model model) {
  static uint8_t data[220 * 8 * 31 + 300];
  static char text[70000];
  int size = 0;
  data[size++] = 1;
  data[size++] = 8;
  data[size++] = 220;
  char *end = text;
  for (int f = 0; f < 8; f++) {
    size += sprintf((char *)data + size, "Field %d", f) + 1;
    end += sprintf(end, "\"Field %d\"%c", f, f < 7 ? ',' : '\n');
  }
  int left = 47000;
  for (int i = 0; i < 220; i++) {
    for (int f = 0; f < 8; f++) {
      char value[32] = "";
      int length = rand() % 31;
      for (int j = 0; j < length && left > 0; j++, left--) {
        value[j] = 'a' + rand() % 26;
        value[j + 1] = '\0';
      }
      size += sprintf((char *)data + size, "%s", value) + 1;
      end += sprintf(end, "\"%s\"%c", value, f < 7 ? ',' : '\n');
    }
  }
  start_desk08(model, "Test.C08", data, size);
  open_document("Test.C08");
  CHECK(windows() == 1 && !asking() && word(at.cards) == 220);
  save_with_name(7, "Values");
  CHECK(text_is(DOCUMENTS "Values.V08", text));
  save_with_name(4, "New");
  menu(0, 0);
  CHECK(word(at.cards) == 0);
  open_file("New.C08");
  CHECK(word(at.cards) == 220);
  save_with_name(7, "Values");
  CHECK(text_is(DOCUMENTS "Values.V08", text));
  press('M' - 0x40); /* It can still be changed */
  if (asking()) {
    press('\n');
  } else {
    write_text("Something");
    press(P08_KEY_ESCAPE);
    CHECK(word(at.cards) == 221);
  }
  CHECK(no_damage());
}

/* A CSV text with more cards than possible, then they are sorted */
static void test_many_cards(P08_Model model) {
  static char data[40000], text[40000];
  static bool there[1010];
  int size = sprintf(data, "Number,Text\n");
  for (int i = 0; i < 1010; i++) {
    size += sprintf(data + size, "%d,\"a \"\"b\"\"\"\n", (i * 37) % 1010);
    there[(i * 37) % 1010] = i < 1000;
  }
  char *end = text + sprintf(text, "\"Number\",\"Text\"\n");
  for (int i = 0; i < 1010; i++) {
    if (there[i]) {
      end += sprintf(end, "\"%d\",\"a \"\"b\"\"\"\n", i);
    }
  }
  start_desk08(model, "Many.V08", data, size);
  CHECK(open_app("Cards.G08"));
  menu(0, 1);
  choose_file("Many.V08");
  CHECK(asking()); /* There are too many */
  press('\n');
  CHECK(word(at.cards) == 1000);
  P08_press_key(&p08, P08_KEY_END);
  settle();
  CHECK(word(at.cur) == 999);
  uint64_t cycles = p08.cycles;
  menu(4, 2);
  printf("  1000 cards are sorted in %d seconds\n",
         (int)((p08.cycles - cycles) / 1000000));
  save_with_name(7, "Sorted");
  CHECK(text_is(DOCUMENTS "Sorted.V08", text));
  press('M' - 0x40);
  CHECK(asking());
  press('\n');
  CHECK(word(at.cards) == 1000 && no_damage());
}

/*------------------------------ Working together ----------------------------*/

/* From one app to an empty document of the next one */
static void other_app(int quit, const char *name) {
  menu(0, quit);
  if (asking()) {
    press('\n');
  }
  frames(60);
  CHECK(settle());
  CHECK(select_name(name));
  P08_press_key(&p08, '\n');
  frames(150);
  CHECK(settle());
  menu(0, 0);
  CHECK(!asking());
}

/* Cells of Sheet are a table in Write and in Slides */
static void test_shared_table(P08_Model model) {
  start_desk08(model, NULL, NULL, 0);
  open_document("Office budget.S08");
  go("A3");
  mods(P08_MOD_SHIFT);
  for (int i = 0; i < 2; i++) {
    press(P08_KEY_DOWN);
    press(P08_KEY_RIGHT);
  }
  mods(0);
  menu(1, 3);
  CHECK(!asking());
  other_app(7, "Office letter.D08");
  write_text("Costs:");
  menu(1, 4);
  write_text("After");
  save_with_name(4, "Test");
#define ROW "\xC0\xC0"
  CHECK(text_is(DOCUMENTS "Test.D08",
                "Costs:\n" ROW "Item\tJanuary\tFebruary\n" ROW
                "Rent\t620.00\t620.00\n" ROW "Food\t310.50\t298.00\nAfter"));
  menu(1, 0); /* The typing, the table, the first word */
  menu(1, 0);
  save();
  CHECK(text_is(DOCUMENTS "Test.D08", "Costs:"));
  other_app(7, "Office talk.P08");
  menu(1, 4);
  save_with_name(4, "Test");
  save_deck();
  const SlideObject *table = NULL;
  for (int i = 0; i < deck_slide(0)[2]; i++) {
    if (strchr(slide_object(0, i)->text, '\t')) {
      table = slide_object(0, i);
    }
  }
  CHECK(table && strcmp(table->text, "Item\tJanuary\tFebruary\n"
                                     "Rent\t620.00\t620.00\n"
                                     "Food\t310.50\t298.00") == 0);
  CHECK(no_damage());
}

/* A letter for every card of the list */
static void test_letters(P08_Model model) {
  static const char letter[] = "\xB0Top\n\xB1"
                               "Foot\n\x81"
                               "Dear \x01<name>\x01,\n"
                               "you are from <Place>. 1 < 2 <Nothing> <Born";
  static char text[60000], longer[12000];
  static const char *const people[][2] = {{"Ada Lovelace", "London"},
                                          {"Alan Turing", "London"},
                                          {"Charles Babbage", "London"}};
  start_desk08(model, "Letter.D08", letter, sizeof(letter) - 1);
  open_document("Office people.C08");
  press('F' - 0x40);
  write_name("London");
  CHECK(word(at.shown_count) == 3);
  menu(0, 8);
  choose_file("Letter.D08");
  CHECK(asking());
  write_name("All");
  CHECK(!asking());
  char *end = text;
  for (int i = 0; i < 3; i++) {
    end += sprintf(end,
                   "%s\x81"
                   "Dear \x01%s\x01,\nyou are from %s. 1 < 2 "
                   "<Nothing> <Born\n",
                   i ? "\xA0\n"
                     : "\xB0Top\n\xB1"
                       "Foot\n",
                   people[i][0], people[i][1]);
  }
  CHECK(text_is(DOCUMENTS "All.D08", text));
  menu(0, 9);
  CHECK(!asking()); /* The cards did not change */
  frames(60);
  settle();
  open_document("All.D08");
  CHECK(windows() == 1 && !asking() && print_document() == 3);

  /* Too many of them */
  memset(longer, 'a', sizeof(longer) - 1);
  start_desk08(model, "Letter.D08", longer, sizeof(longer) - 1);
  open_document("Office people.C08");
  menu(0, 8);
  choose_file("Letter.D08");
  write_name("All");
  CHECK(asking());
  press('\n');
  CHECK(read_file(DOCUMENTS "All.D08", text, sizeof(text)) ==
        4 * 12000 + 3 * 2);
  CHECK(no_damage());
}

/* Documents of the folder Templates are opened without a name */
static void test_templates(P08_Model model) {
  static const char *const names[] = {
      "Letter.D08",  "Report.D08", "Invitation.D08", "Budget.S08",
      "Invoice.S08", "Talk.P08",   "Contacts.C08",   "Collection.C08"};
  static uint8_t before[8000], after[8000];
  start_desk08(model, NULL, NULL, 0);
  for (int i = 0; i < 8; i++) {
    char path[64];
    snprintf(path, sizeof(path), DOCUMENTS "Templates/%s", names[i]);
    size_t size = read_file(path, before, sizeof(before));
    const char *type = strrchr(names[i], '.');
    if (i % 2 == 0) {
      open_document("Templates");
      CHECK(select_name(names[i]));
      P08_press_key(&p08, '\n');
      frames(150);
      settle();
    } else { /* In the window of Open... */
      open_document(type[1] == 'D'   ? "Office letter.D08"
                    : type[1] == 'S' ? "Office budget.S08"
                    : type[1] == 'P' ? "Office talk.P08"
                                     : "Office people.C08");
      menu(0, 1);
      choose_file("Templates");
      choose_file(names[i]);
    }
    CHECK(windows() == 1 && !asking());
    if (type[1] != 'C') { /* There are no cards yet */
      CHECK(print_document() >= 1);
    }
    menu(0, 3); /* Save asks for a name */
    CHECK(asking());
    char name[8] = {'M', '1' + i};
    write_name(name);
    CHECK(!asking());
    snprintf(path, sizeof(path), DOCUMENTS "%s%s", name, type);
    size_t saved = read_file(path, after, sizeof(after));
    CHECK(saved == size && memcmp(before, after, size) == 0);
    save(); /* It has one now */
    menu(0, type[1] == 'C' ? 9 : 7);
    frames(60);
    CHECK(settle() && no_damage());
    CHECK(windows() == 0 || !asking());
    if (!desktop()) { /* Files is open in the folder */
      press('\x1B');
    }
  }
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
  at.slides = ADDRESS(slides, slides);
  at.cur = ADDRESS(cards, cur);
  at.cards = ADDRESS(cards, cards);
  at.shown_count = ADDRESS(cards, shown_count);
  at.pick_data = 0x9C00 + ADDRESS(desk08_kernel, pick_list);
  make_hard_drives();
  switch (atoi(argv[3])) {
  case 1:
    test_setup(model);
    break;
  case 2:
    test_write(model, 500);
    test_old_pictures(model);
    break;
  case 3:
    test_formulas(model, 6);
    break;
  case 4:
    test_sheet(model);
    break;
  case 5:
    test_slides(model);
    break;
  case 6:
    test_damaged(model);
    break;
  case 19:
    test_cards(model, 80);
    break;
  case 21:
    test_shared_table(model);
    test_letters(model);
    break;
  case 22:
    test_templates(model);
    break;
  case 20:
    test_old_cards(model);
    test_many_cards(model);
    break;
  case 7:
    test_changes(model, false);
    test_changes(model, false);
    break;
  case 8:
    test_changes(model, true);
    break;
  case 9:
    test_undo_write(model);
    break;
  case 10:
    test_undo_sheet(model, false);
    break;
  case 11:
    test_undo_sheet(model, true);
    break;
  case 12:
    test_scroll_bars(model);
    break;
  case 13:
    test_print_and_recent(model);
    break;
  case 16:
    test_sheet_formats(model);
    test_functions(model);
    test_charts(model);
    break;
  case 17:
    test_old_slides(model);
    test_slide_objects(model);
    break;
  case 18:
    test_undo_slides(model, 25);
    break;
  case 15:
    test_tools(model);
    break;
  case 14:
    test_formats(model);
    test_tables(model);
    break;
  default:
    test_damaged(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
