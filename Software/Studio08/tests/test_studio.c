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
| FILE        | test_studio.c                                                  |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Studio08: setup, editor, Builder and the other tools - test    |
+-------------+---------------------------------------------------------------*/

#include "../../API/tests/system_files.h"
#include "addresses.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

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
  uint16_t app_count, name;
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
    /* A frame can end in the interrupts of the profiler */
    for (int step = 0; p08.timer_ctrl && step < 1000; step++) {
      if (p08.cpu.reg_prg >= at.wait_event && p08.cpu.reg_prg < at.wait_end) {
        break;
      }
      C080_step(&p08.cpu);
    }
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

/* DOS and Desk08, without and with Studio08 */
static uint8_t desk_hard[P08_HARD_SIZE];
static uint8_t studio_hard[P08_HARD_SIZE];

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
  char name[4200];
  FS08 from;
  FS08_Entry entry;
  FS08_Entry entries[64];
  int count = 0;
  uint32_t position = 0;
  load(image, floppy, sizeof(floppy));
  FS08_open(&from, floppy, sizeof(floppy));
  FS08_find(&from, path, &entry);
  FS08_create_folder(to, path);
  while (count < 64 && FS08_next(&from, &entry, &position, &entries[count])) {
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
  memcpy(studio_hard, desk_hard, sizeof(studio_hard));
  FS08_open(&fs, studio_hard, sizeof(studio_hard));
  copy_folder("Release/Disks/Studio08.K08", "Desk08", &fs);
  copy_folder("Release/Disks/Studio08 library.K08", "Desk08", &fs);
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

static bool text_is(const char *path, const char *text) {
  static char data[100000];
  size_t size = read_file(path, data, sizeof(data) - 1);
  data[size] = '\0';
  if (strcmp(data, text) == 0) {
    return true;
  }
  int at = 0; /* Shown from a few lines before the first difference */
  while (data[at] == text[at]) {
    at++;
  }
  at = at < 100 ? 0 : at - 100;
  printf("  %s, from %d:\n[%.300s]\n  instead of:\n[%.300s]\n", path, at,
         data + at, text + at);
  return false;
}

/*---------------------------------- Studio ----------------------------------*/

#define PROJECT "Desk08/Projects/Test/"

/* The hard drive of the test, before it is inserted */
static uint8_t drive_c[P08_HARD_SIZE];

/* An empty project, its main file is Test.A08 */
static FS08 new_drive(const char *source) {
  FS08 fs;
  memcpy(drive_c, studio_hard, sizeof(drive_c));
  FS08_open(&fs, drive_c, sizeof(drive_c));
  if (source) {
    FS08_create_folder(&fs, "Desk08/Projects/Test");
    write_file(&fs, PROJECT "Project.J08", "Test.A08\n", 9);
    write_file(&fs, PROJECT "Test.A08", source, strlen(source));
  }
  return fs;
}

/* Studio opens this file, as if it had been the last one */
static void set_session(FS08 *fs, const char *project, const char *name) {
  uint8_t session[192] = {3};
  memcpy(session + 1, "Desk08\0Projects", 16);
  snprintf((char *)session + 17, 22, "%s", project);
  snprintf((char *)session + 168, 21, "%s", name);
  write_file(fs, "Desk08/Studio/Session.Z08", session, sizeof(session));
}

/* Which program is running: its icon and its first instructions */
static bool running(const char *file) {
  uint8_t data[128];
  return load(file, data, sizeof(data)) == sizeof(data) &&
         memcmp(data, ram(0x5200), sizeof(data)) == 0;
}

static bool in_studio(void) {
  return settle() && !asking() && windows() == 1 &&
         running("Programs/Studio08/Studio.G08");
}

static void start_studio(P08_Model model, const char *floppy) {
  start(model, drive_c, floppy);
  type_text("desk08\n");
  frames(100);
  CHECK(desktop());
  CHECK(open_app("Studio.G08"));
  CHECK(in_studio());
}

static bool open_name(const char *name) {
  return strcmp((char *)ram(at.name), name) == 0;
}

static void write_text(const char *text) {
  for (; *text; text++) {
    P08_press_key(&p08, *text);
    frames(3);
  }
  settle();
}

static void write_name(const char *name) {
  write_text(name);
  press('\n');
}

/* A function key that starts another program */
static void change_program(uint8_t key) {
  P08_press_key(&p08, key);
  frames(60);
  settle();
}

#define F(number) (P08_KEY_F1 + (number) - 1)

static void click(int x, int y) {
  P08_set_mouse(&p08, x, y, 0);
  frames(3);
  P08_set_mouse(&p08, x, y, 1);
  frames(3);
  P08_set_mouse(&p08, x, y, 0);
  frames(3);
}

/* The program in the project is the same as this file, made on the PC */
static bool same_program(const char *path, const char *file) {
  static uint8_t data[2][60000];
  size_t size = read_file(path, data[0], sizeof(data[0]));
  size_t size_2 = load(file, data[1], sizeof(data[1]));
  if (size == size_2 && memcmp(data[0], data[1], size) == 0) {
    return true;
  }
  printf("  %s: %zu bytes, %s: %zu bytes\n", path, size, file, size_2);
  return false;
}

/* From the window of Builder */
static void back_to_studio(void) {
  P08_press_key(&p08, 0x1B);
  frames(60);
  CHECK(in_studio());
}

/*----------------------------------- Setup ----------------------------------*/

static void key(uint8_t code) {
  P08_press_key(&p08, code);
  frames(12);
}

/* Compares a folder of the floppy with the one on the hard drive. Returns the
   files that are different or missing. */
static int compare_folder(const char *path) {
  int different = 0;
  char name[600];
  FS08 from = disk(0);
  FS08_Entry folder_entry, entry;
  uint32_t position = 0;
  if (FS08_find(&from, path, &folder_entry) != FS08_OK) {
    return 1000;
  }
  while (FS08_next(&from, &folder_entry, &position, &entry)) {
    snprintf(name, sizeof(name), "%s/%s", path, entry.name);
    if (entry.type != FS08_FOLDER) {
      different += !same(0, name, 2, name);
    } else if (entry.name[0] != '.') {
      different += compare_folder(name);
    }
  }
  return different;
}

static void start_setup(const char *text) {
  type_text("a:install\n");
  CHECK(wait_for("Welcome to Studio08!"));
  key('\n');
  CHECK(wait_for(text));
}

static void finish_setup(void) {
  CHECK(wait_for("Setup is ready to install"));
  key('\n');
  for (int i = 0; i < 9000 && !on_screen("Insert the disk"); i++) {
    frames(1);
  }
  key('\n'); /* It is still the first one */
  CHECK(wait_for("Insert the disk"));
  insert(0, "Release/Disks/Studio08 library.K08");
  key('\n');
  for (int i = 0; i < 9000 && !on_screen("Studio08 is installed."); i++) {
    frames(1);
  }
  CHECK(on_screen("Studio08 is installed."));
}

static void test_setup(P08_Model model) {
  /* Desk08 is missing */
  FS08 fs;
  memcpy(drive_c, desk_hard, sizeof(drive_c));
  FS08_open(&fs, drive_c, sizeof(drive_c));
  FS08_delete(&fs, "Desk08/Desk08.E08");
  start(model, drive_c, "Release/Disks/Studio08.K08");
  start_setup("Studio08 needs Desk08 1.0 on the hard drive.");
  key(0x1B);
  CHECK(wait_prompt());

  /* The apps are not for an older Desk08 */
  memcpy(drive_c, desk_hard, sizeof(drive_c));
  FS08_open(&fs, drive_c, sizeof(drive_c));
  write_file(&fs, "Desk08/System/Desktop.G08", "G\x20", 2);
  start(model, drive_c, "Release/Disks/Studio08.K08");
  start_setup("Studio08 needs Desk08 1.0");
  key(0x1B);
  CHECK(wait_prompt());

  /* A newer minor version is good */
  memcpy(drive_c, desk_hard, sizeof(drive_c));
  FS08_open(&fs, drive_c, sizeof(drive_c));
  write_file(&fs, "Desk08/System/Desktop.G08", "G\x11", 2);
  start(model, drive_c, "Release/Disks/Studio08.K08");
  start_setup("How would you like to install");

  /* Only the help, without the examples */
  start(model, desk_hard, "Release/Disks/Studio08.K08");
  start_setup("How would you like to install");
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Which parts"));
  key(' ');
  key(P08_KEY_DOWN);
  key(' ');
  key(P08_KEY_DOWN);
  key(' ');
  key(P08_KEY_DOWN);
  key(P08_KEY_DOWN);
  key(' ');
  key('\n');
  finish_setup();
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());
  CHECK(compare_folder("Desk08/Studio/Topics") == 0);
  CHECK(compare_folder("Desk08/Studio/Library") == 0);
  CHECK(compare_folder("Desk08/Studio/Templates") == 0);
  CHECK(exists(2, "Desk08/Studio/Help.G08"));
  CHECK(exists(2, "Desk08/Studio/Builder.G08"));
  CHECK(!exists(2, "Desk08/Studio/Debugger.G08"));
  CHECK(!exists(2, "Desk08/Studio/Designer.G08"));
  CHECK(!exists(2, "Desk08/Studio/Icon editor.G08"));
  CHECK(!exists(2, "Desk08/Studio/Disk maker.G08"));
  CHECK(!exists(2, "Desk08/Studio/App setup.E08"));
  CHECK(!exists(2, "Desk08/Projects"));
  CHECK(no_damage());
  insert(0, "Release/Disks/Studio08.K08");
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));

  /* The rest is added */
  start_setup("Studio08 is already on the hard drive.");
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Which parts"));
  for (int i = 0; i < 5; i++) {
    if (i != 3) {
      key(' ');
    }
    key(P08_KEY_DOWN);
  }
  key('\n');
  finish_setup();
  CHECK(compare_folder("Desk08") == 0);
  insert(0, "Release/Disks/Studio08.K08");
  CHECK(compare_folder("Desk08") == 0);
  CHECK(no_damage());
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  key('\n');
  frames(100);
  CHECK(desktop());
  CHECK(open_app("Studio.G08"));
  CHECK(in_studio());

  /* Removing, the projects stay */
  fs = new_drive("");
  start(model, drive_c, "Release/Disks/Studio08.K08");
  start_setup("Studio08 is already on the hard drive.");
  key(P08_KEY_DOWN);
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Are you sure?"));
  key('\n'); /* No */
  CHECK(wait_for("What would you like to do?"));
  key(P08_KEY_DOWN);
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Are you sure?"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Studio08 is removed."));
  key('\n');
  CHECK(wait_prompt());
  CHECK(!exists(2, "Desk08/Studio"));
  CHECK(!exists(2, "Desk08/Apps/Studio.G08"));
  CHECK(exists(2, PROJECT "Test.A08"));
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  CHECK(no_damage());
}

/*---------------------------------- Editor ----------------------------------*/

#define MAX_TEXT 4000

/* What the editor has to contain, with a selection and the texts for Undo */
#define UNDO_STEPS 60
static char model_text[MAX_TEXT * 2], model_clip[MAX_TEXT * 2];
static int model_cursor, model_mark; /* -1: nothing is selected */

static int line_start(int at) {
  while (at > 0 && model_text[at - 1] != '\n') {
    at--;
  }
  return at;
}

static int line_end(int at) {
  while (model_text[at] && model_text[at] != '\n') {
    at++;
  }
  return at;
}

/* Replaces the selection, or nothing. Returns false if a line would be too
 * long. */
static bool model_put(const char *text) {
  int from = model_cursor, to = model_cursor;
  if (model_mark >= 0) {
    from = model_mark < model_cursor ? model_mark : model_cursor;
    to = model_mark < model_cursor ? model_cursor : model_mark;
  }
  int length = strlen(text);
  if (line_end(to) - to + from - line_start(from) + length > 230 ||
      strlen(model_text) + length > MAX_TEXT) {
    return false;
  }
  memmove(model_text + from + length, model_text + to,
          strlen(model_text + to) + 1);
  memcpy(model_text + from, text, length);
  model_cursor = from + length;
  model_mark = -1;
  return true;
}

static void shift_press(uint8_t key, bool shift) {
  P08_set_mods(&p08, shift ? P08_MOD_SHIFT : 0);
  P08_press_key(&p08, key);
  settle();
  P08_set_mods(&p08, 0);
}

static bool saved_text(const char *text) {
  press('S' - 0x40);
  return !asking() && text_is(PROJECT "Test.A08", text);
}

static void test_selection(const char *text) {
  static char states[UNDO_STEPS + 1][MAX_TEXT * 2];
  strcpy(model_text, text);
  P08_set_mods(&p08, P08_MOD_CONTROL);
  P08_press_key(&p08, P08_KEY_HOME);
  settle();
  P08_set_mods(&p08, 0);
  model_cursor = 0;
  model_mark = -1;
  model_clip[0] = '\0';
  strcpy(states[0], text);
  int steps = 0;
  while (steps < UNDO_STEPS) {
    /* The cursor goes somewhere, with or without selecting */
    bool shift = rand() % 3;
    if (shift && model_mark < 0) {
      model_mark = model_cursor;
    } else if (!shift) {
      model_mark = -1;
    }
    for (int i = rand() % 6 + 1; i > 0; i--) {
      int kind = rand() % 5;
      if (kind == 0) {
        shift_press(P08_KEY_LEFT, shift);
        model_cursor -= model_cursor > 0;
      } else if (kind == 1) {
        shift_press(P08_KEY_RIGHT, shift);
        model_cursor += model_text[model_cursor] != '\0';
      } else if (kind == 2) {
        shift_press(P08_KEY_END, shift);
        model_cursor = line_end(model_cursor);
      } else if (kind == 3) { /* The start of the next line */
        shift_press(P08_KEY_END, shift);
        shift_press(P08_KEY_RIGHT, shift);
        model_cursor = line_end(model_cursor);
        model_cursor += model_text[model_cursor] != '\0';
      } else { /* The end of a line above */
        int lines = rand() % 3 + 1;
        for (int j = 0; j < lines; j++) {
          shift_press(P08_KEY_HOME, shift);
          if (model_text[line_start(model_cursor)] == ' ') {
            shift_press(P08_KEY_HOME, shift);
          }
          shift_press(P08_KEY_LEFT, shift);
          model_cursor = line_start(model_cursor);
          model_cursor -= model_cursor > 0;
        }
      }
    }
    if (model_mark == model_cursor) {
      model_mark = -1;
    }
    char keys[2] = {'A' + rand() % 26, '\0'};
    int kind = rand() % 6;
    if (kind == 0 && model_mark >= 0) { /* Copy */
      press('C' - 0x40);
      int from = model_mark < model_cursor ? model_mark : model_cursor;
      int to = model_mark < model_cursor ? model_cursor : model_mark;
      sprintf(model_clip, "%.*s", to - from, model_text + from);
      continue;
    }
    if (kind <= 2 && model_clip[0]) { /* Paste */
      if (!model_put(model_clip)) {
        continue;
      }
      press('V' - 0x40);
    } else if (kind == 3 && model_mark >= 0) {
      if (!model_put("")) {
        continue;
      }
      press(rand() % 2 ? '\b' : P08_KEY_DELETE);
    } else {
      if (!model_put(keys)) {
        continue;
      }
      press(keys[0]);
    }
    strcpy(states[++steps], model_text);
    if (!saved_text(model_text)) {
      CHECK(!"The changed text is different");
      printf("  step %d, kind %d\n", steps, kind);
      return;
    }
  }
  /* All of them can be taken back, and done again */
  int last = steps; /* The oldest ones can be lost, if the log was full */
  while (last > 0) {
    press('Z' - 0x40);
    press('S' - 0x40);
    if (last < 30 && text_is(PROJECT "Test.A08", states[last])) {
      break;
    }
    if (!text_is(PROJECT "Test.A08", states[--last])) {
      CHECK(!"Undo");
      return;
    }
  }
  CHECK(last < 30);
  for (int i = last + 1; i <= steps; i++) {
    press('Y' - 0x40);
    if (!saved_text(states[i])) {
      CHECK(!"Redo");
      return;
    }
  }
  CHECK(no_damage());

  /* Tab, Shift and Tab, Comment */
  strcpy(model_text, states[steps]);
  P08_set_mods(&p08, P08_MOD_CONTROL);
  P08_press_key(&p08, P08_KEY_HOME);
  settle();
  P08_set_mods(&p08, 0);
  press('X');
  press('\t');
  sprintf(model_clip, "X %s", model_text);
  CHECK(saved_text(model_clip));
  press('Z' - 0x40);
  CHECK(saved_text(model_text));
  shift_press(P08_KEY_DOWN, true);
  shift_press(P08_KEY_DOWN, true);
  shift_press(P08_KEY_END, true);
  press('K' - 0x40);
  press('K' - 0x40);
  CHECK(saved_text(model_text));
  press('\t');
  CHECK(!text_is(PROJECT "Test.A08", model_text) || !saved_text(model_text));
  shift_press('\t', true);
  CHECK(saved_text(model_text));

  /* Replace: all of them, then Undo */
  press('R' - 0x40);
  write_text("line");
  press('\t');
  write_text("Row_");
  press('\n');
  CHECK(asking());
  press('\t');
  press('\t');
  press('\n'); /* All */
  CHECK(asking());
  press('\n');
  int count = 0, length = 0;
  for (const char *c = model_text; *c;) {
    bool here = strncasecmp(c, "line", 4) == 0;
    length += sprintf(model_clip + length, here ? "Row_" : "%c", *c);
    c += here ? 4 : 1;
    count += here;
  }
  CHECK(count > 10);
  CHECK(saved_text(model_clip));
  press('Z' - 0x40);
  CHECK(saved_text(model_text));
  CHECK(no_damage());
}

/* Where a letter is on the screen */
static void mouse_to(int line, int column, int buttons) {
  P08_set_mouse(&p08, 16 + column * 6 + 2, 38 + line * 9 + 4, buttons);
  frames(4);
}

static void test_mouse(P08_Model model) {
  char text[3000], wanted[3000];
  int length = 0;
  for (int i = 0; i < 100; i++) {
    length += sprintf(text + length, "Number%d: LDI X, %d\n", i, i);
  }
  FS08 fs = new_drive(text);
  write_file(&fs, PROJECT "Other.A08", "Other\n", 6);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);

  /* Two clicks select a word */
  mouse_to(2, 11, 0);
  for (int i = 0; i < 2; i++) {
    mouse_to(2, 11, 1);
    mouse_to(2, 11, 0);
  }
  settle();
  write_text("STORE");
  snprintf(wanted, sizeof(wanted), "%.45sSTORE%s", text, text + 48);
  CHECK(saved_text(wanted));

  /* The button Undo, then dragging over the end of two lines */
  click(11 * 8, 30);
  settle();
  CHECK(saved_text(text));
  mouse_to(0, 9, 0);
  mouse_to(0, 9, 1);
  mouse_to(1, 20, 1);
  frames(30);
  mouse_to(2, 9, 1);
  frames(30);
  mouse_to(2, 9, 0);
  settle();
  press(P08_KEY_DELETE);
  snprintf(wanted, sizeof(wanted), "%.9s%s", text, text + 45);
  CHECK(saved_text(wanted));
  press('Z' - 0x40);
  CHECK(saved_text(text));

  /* The scroll bar: the arrow, a page, and the end */
  const uint8_t *top = ram(0x9F0A);
  int bar = 39 * 8 + 4;
  click(bar, 24 + 14 + 153 - 4);
  settle();
  CHECK(top[1] == 1);
  click(bar, 24 + 14 + 120);
  settle();
  CHECK(top[1] == 17);
  P08_set_mouse(&p08, bar, 24 + 14 + 10 + 17 * 125 / 100 + 4, 0);
  frames(4);
  P08_set_mouse(&p08, bar, 24 + 14 + 10 + 17 * 125 / 100 + 4, 1);
  frames(8);
  P08_set_mouse(&p08, bar, 195, 1);
  frames(30);
  P08_set_mouse(&p08, bar, 195, 0);
  settle();
  CHECK(top[1] == 100);
  write_text("End");
  snprintf(wanted, sizeof(wanted), "%sEnd", text);
  CHECK(saved_text(wanted));
  press('Z' - 0x40);
  CHECK(saved_text(text));
  CHECK(no_damage());

  /* Another file, then Recent */
  press('O' - 0x40);
  CHECK(asking());
  for (int i = 0; i < 3; i++) {
    press(P08_KEY_DOWN);
  }
  press('\n');
  CHECK(open_name("Other.A08"));
  menu(0, 2);
  CHECK(asking());
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(open_name("Test.A08"));
  CHECK(exists(2, "Desk08/Studio recent.Z08"));
  press('S' - 0x40);
  CHECK(in_studio());
  CHECK(no_damage());
}

/* Which file is open, with its folder in the project, and the line from 1 */
static bool at_place(const char *folder_name, const char *name, int line) {
  static const char start[] = "Desk08\0Projects\0Test";
  char wanted[60] = {0};
  memcpy(wanted, start, sizeof(start));
  strcpy(wanted + sizeof(start), folder_name);
  const char *state = (char *)ram(0xF6E2 + 1); /* desktop_state */
  int now = *ram(0x9F06) << 8 | *ram(0x9F07);
  size_t size = sizeof(start) + strlen(folder_name) + 1;
  if (in_studio() && open_name(name) && now + 1 == line &&
      memcmp(state, wanted, size) == 0) {
    return true;
  }
  printf("  %s, line %d, %d windows\n", (char *)ram(at.name), now + 1,
         windows());
  return false;
}

/* Something is already in the field of the question */
static void answer(const char *text) {
  for (int i = 0; i < 20; i++) {
    press('\b');
  }
  write_name(text);
}

/* Lists of files, errors, routines, and what was found, in several files */
static void test_project(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  APP_BEGIN\n"
                               "  CALL helper\n"
                               "  RTS\n"
                               ".INC \"Parts/more.A08\"\n"
                               ".INC \"extra.A08\"\n";
  static const char more[] = "helper:\n"
                             "  LDI X, 300\n"
                             "  RTS\n"
                             "more_end: ; needle\n"
                             "@here:\n"
                             ".MAC NOTHING\n"
                             ".CAM\n";
  static const char extra[] = "; The Needle is here\n"
                              "extra:\n"
                              "  RTS";
  FS08 fs = new_drive(source);
  FS08_create_folder(&fs, PROJECT "Parts");
  write_file(&fs, PROJECT "extra.A08", extra, strlen(extra));
  write_file(&fs, PROJECT "Picture.B08", "needle", 6);
  write_file(&fs, PROJECT "Parts/more.A08", more, strlen(more));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);

  /* An error in a file of a folder */
  change_program(F(8));
  CHECK(windows() == 2);
  press('\n');
  CHECK(at_place("Parts", "more.A08", 2));
  press(P08_KEY_END);
  press('\b');
  change_program(F(8)); /* The main file is in the folder above */
  CHECK(exists(2, PROJECT "Test.G08"));
  CHECK(running("Programs/Studio08/Builder.G08"));
  back_to_studio();
  CHECK(at_place("Parts", "more.A08", 2));

  /* The files */
  press('P' - 0x40);
  CHECK(windows() == 2);
  press('\n');
  CHECK(at_place("", "extra.A08", 1));
  press('P' - 0x40);
  press(0x1B);
  CHECK(at_place("", "extra.A08", 1));

  /* Finding, then the next one, and changes are saved */
  write_text("; ");
  press('D' - 0x40);
  answer("needle");
  CHECK(windows() == 2);
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(at_place("Parts", "more.A08", 4));
  press(F(4));
  CHECK(at_place("", "extra.A08", 1));
  CHECK(text_is(PROJECT "extra.A08", "; ; The Needle is here\nextra:\n  RTS"));
  menu(2, 7); /* The same list */
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(at_place("Parts", "more.A08", 4));
  press('D' - 0x40);
  answer("nothing like this");
  CHECK(asking());
  press('\n');
  CHECK(at_place("Parts", "more.A08", 4));

  /* Names in other files */
  press('T' - 0x40);
  answer("extra");
  CHECK(at_place("", "extra.A08", 2));
  press('T' - 0x40);
  answer("helper");
  CHECK(at_place("Parts", "more.A08", 1));

  /* helper, more_end, .MAC NOTHING */
  press('L' - 0x40);
  CHECK(windows() == 2);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(at_place("Parts", "more.A08", 6));
  press('L' - 0x40); /* This one is selected */
  press(P08_KEY_UP);
  press('\n');
  CHECK(at_place("Parts", "more.A08", 4));

  /* Another file, then the same name again */
  menu(3, 5);
  write_name("new.x");
  CHECK(at_place("Parts", "new.A08", 1));
  write_text("fresh:");
  menu(3, 5);
  write_name("more");
  CHECK(asking());
  press('\n');
  CHECK(at_place("Parts", "new.A08", 1));
  CHECK(text_is(PROJECT "Parts/new.A08", "fresh:"));
  CHECK(no_damage());
}

/* More files than what is read together, and many places. The word is where the
   sectors meet too. */
static void test_many_files(P08_Model model) {
  char name[60], text[1200];
  FS08 fs = new_drive("Test:\n");
  FS08_create_folder(&fs, PROJECT "Empty");
  FS08_create_folder(&fs, PROJECT "Parts");
  for (int i = 0; i < 60; i++) {
    int length = sprintf(text, "file_%d:\n;", i);
    memset(text + length, '.', 200);
    length += 200;
    text[length++] = '\n';
    text[length++] = ';';
    memset(text + length, '.', 200);
    length += 200;
    text[length++] = '\n';
    text[length++] = ';';
    while (length < 512 - i % 8) {
      text[length++] = '-';
    }
    length += sprintf(text + length, "common");
    if (i == 7) {
      length = 512; /* A complete sector */
      memcpy(text + 506, "common", 6);
    }
    sprintf(name, PROJECT "%s%d.A08", i < 30 ? "a" : "Parts/b", i);
    write_file(&fs, name, text, length);
  }
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  press('D' - 0x40);
  answer("common");
  CHECK(windows() == 2);
  press(P08_KEY_END);
  for (int i = 0; i < 59; i++) {
    press(P08_KEY_DOWN);
  }
  press('\n');
  CHECK(at_place("Parts", "b59.A08", 4));
  press(F(4));
  CHECK(at_place("", "a0.A08", 4));
  for (int i = 1; i <= 8; i++) {
    press(F(4));
  }
  CHECK(at_place("", "a16.A08", 4));
  press('T' - 0x40);
  answer("file_47");
  CHECK(at_place("Parts", "b47.A08", 1));
  press('P' - 0x40);
  for (int i = 0; i < 25; i++) {
    press(P08_KEY_DOWN);
  }
  press('\n');
  CHECK(at_place("", "a5.A08", 1));

  /* All the places do not fit */
  text[0] = '\0';
  for (int i = 0; i < 100; i++) {
    strcat(text, "many\n");
  }
  for (int i = 0; i < 4; i++) {
    sprintf(name, PROJECT "many%d.A08", i);
    fs = disk(2);
    write_file(&fs, name, text, strlen(text));
  }
  press('D' - 0x40);
  answer("many");
  CHECK(windows() == 2);
  press('\n');
  CHECK(open_name("many0.A08"));
  CHECK(no_damage());
}

/* Types a new line at the end of the file, completes its last name with F2 */
static void complete(const char *line) {
  P08_press_key(&p08, P08_KEY_END);
  write_text("\n");
  write_text(line);
  press(F(2));
}

/* The names can take some time */
static bool wait_windows(int count) {
  for (int i = 0; i < 1200 && windows() != count; i++) {
    frames(1);
  }
  settle();
  return windows() == count;
}

/* Completing and explaining names */
static void test_names(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  APP_BEGIN\n"
                               "  RTS\n"
                               "my_score: .RES 1 ; The points\n"
                               "my_shadow = 7\n"
                               ".MAC MY_SHORT number\n"
                               ".CAM\n"
                               ".INC \"more.A08\"\n"
                               "@never:\n"
                               "  RTS\n"
                               "last:\n"
                               "@near:\n"
                               "@far:\n"
                               "NOP";
  char text[2000];
  strcpy(text, source);
  FS08 fs = new_drive(source);
  static const char more[] = "helper_one:\n  RTS\nHELPER_TWO = 5\n";
  write_file(&fs, PROJECT "more.A08", more, strlen(more));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  press(P08_KEY_PAGE_DOWN);
  press(P08_KEY_PAGE_DOWN);

  /* One name of the system: it is written without a question */
  complete("INT FILE_RENA");
  strcat(text, "\nINT FILE_RENAME");
  CHECK(in_studio());
  CHECK(text_is(PROJECT "Test.A08", source));
  CHECK(saved_text(text));
  press('Z' - 0x40);
  CHECK(text_is(PROJECT "Test.A08", text));
  press('Y' - 0x40);
  CHECK(saved_text(text));

  /* Three names in this file, a macro is one of them */
  complete("LOAD X, My_S");
  CHECK(windows() == 2);
  press(P08_KEY_DOWN);
  press('\n');
  strcat(text, "\nLOAD X, my_shadow");
  CHECK(saved_text(text));
  complete("my_s");
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press('\n');
  strcat(text, "\nMY_SHORT");
  CHECK(saved_text(text));
  complete("my_s");
  press(0x1B);
  CHECK(in_studio());
  strcat(text, "\nmy_s");
  CHECK(saved_text(text));

  /* The names with @ after the last other one */
  complete("GOTO @n");
  strcat(text, "\nGOTO @near");
  CHECK(saved_text(text));

  /* The other files are known when it was built */
  complete("CALL helper_o");
  CHECK(asking());
  press('\n');
  strcat(text, "\nCALL helper_o");
  CHECK(saved_text(text));

  /* A directive, and the longest list */
  complete(".RE");
  strcat(text, "\n.RES");
  CHECK(saved_text(text));
  complete("S");
  CHECK(windows() == 2);
  press(P08_KEY_END);
  for (int i = 0; i < 40; i++) {
    press(P08_KEY_DOWN);
  }
  press(0x1B);
  CHECK(in_studio());

  /* Explaining */
  P08_press_key(&p08, F(7));
  CHECK(wait_windows(2));
  press('\n');
  CHECK(in_studio());
  CHECK(no_damage());

  fs = new_drive(source);
  write_file(&fs, PROJECT "more.A08", more, strlen(more));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  change_program(F(8));
  CHECK(exists(2, PROJECT "Test.G08"));
  back_to_studio();
  press(P08_KEY_PAGE_DOWN);
  press(P08_KEY_PAGE_DOWN);
  strcpy(text, source);
  complete("CALL helper_o");
  strcat(text, "\nCALL helper_one");
  CHECK(saved_text(text));
  complete("LDI X, helper");
  CHECK(windows() == 2);
  press(0x1B);
  strcat(text, "\nLDI X, helper");
  CHECK(saved_text(text));
  press(P08_KEY_UP);
  P08_press_key(&p08, F(7)); /* helper_one */
  CHECK(wait_windows(2));
  press('\n');
  write_text("\nIFLESS2");
  P08_press_key(&p08, F(7));
  CHECK(wait_windows(2));
  press(0x1B);
  CHECK(in_studio());
  CHECK(no_damage());
}

/* Writes the answer to the question of this key */
static void ask_debugger(uint8_t key, const char *text) {
  press(key - 0x40);
  answer(text);
}

/* The program is running until it stops again */
static bool stops(const char *debugger, int limit) {
  frames(20);
  for (int i = 0; i < limit; i++) {
    if (running(debugger) && settle()) {
      return true;
    }
    frames(1);
  }
  return false;
}

/* Addresses in the two debuggers: of apps, and of programs of DOS */
static const struct {
  const char *program;
  uint16_t cursor;
  uint16_t registers; /* M N O S T X Y Z */
  uint16_t panel;
} debuggers[] = {
    {"Programs/Studio08/Debugger.G08", ADDRESS(debugger, cursor),
     ADDRESS(debugger, app_regs), ADDRESS(debugger, panel)},
    {"Programs/Studio08/DOS debugger.G08", ADDRESS(dos_debugger, cursor),
     ADDRESS(dos_debugger, app_regs), ADDRESS(dos_debugger, panel)},
};

static int ram_word(int at) { return *ram(at) << 8 | *ram(at + 1); }
static int debug_line(bool dos) { return ram_word(debuggers[dos].cursor); }
static int debug_x(bool dos) { return *ram(debuggers[dos].registers + 5); }

static void test_debugging(P08_Model model, bool dos) {
  static const char app[] = ".INC \"desk08.A08\"\n"
                            "  APP 0, APP_NO_FILES\n"
                            "  .RES 60\n"
                            "  APP_BEGIN\n";
  static const char program[] = ".INC \"dos08.A08\"\n"
                                "  DOS_PROGRAM 32, 0\n";
  static const char code[] = "  LDI X, 0\n"
                             "  STORE score, X\n"
                             "loop:\n"
                             "  CALL more\n"
                             "  LOAD X, score\n"
                             "  IFLT X, 200, loop\n"
                             "endless:\n"
                             "  GOTO endless\n"
                             "more:\n"
                             "  LOAD X, score\n"
                             "  CALL add_one\n"
                             "  STORE score, X\n"
                             "  RTS\n"
                             "add_one:\n"
                             "  ADI X, 1\n"
                             "  RTS\n"
                             "score: .RES 1\n"
                             "title: .DEF \"Hello\", 0\n"
                             "place: .DEF $12, $34\n";
  const char *debugger = debuggers[dos].program;
  char source[1000];
  int first = dos ? 2 : 4; /* Lines before code */
  snprintf(source, sizeof(source), "%s%s", dos ? program : app, code);
  FS08 fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  P08_press_key(&p08, F(5));
  CHECK(stops(debugger, 3000));
  CHECK(debug_line(dos) == first);

  ask_debugger('W', "score");
  ask_debugger('W', "title, T");
  ask_debugger('W', "place, 2");
  ask_debugger('T', "add_one"); /* Its source */
  CHECK(debug_line(dos) == first + 14);
  press(F(2));
  ask_debugger('B', "score = 100");
  P08_press_key(&p08, F(9));
  CHECK(stops(debugger, 60000));
  CHECK(debug_line(dos) == first + 14);
  CHECK(debug_x(dos) == 100); /* X */
  press('K' - 0x40);
  CHECK(windows() == 2);
  press(P08_KEY_DOWN);
  press('\n'); /* The routine that has called it */
  CHECK(windows() == 1);
  CHECK(debug_line(dos) == first + 10);
  P08_set_mods(&p08, P08_MOD_CONTROL);
  P08_press_key(&p08, 'O' - 0x40); /* Until add_one returns */
  frames(5);
  P08_set_mods(&p08, 0);
  CHECK(stops(debugger, 3000));
  CHECK(debug_line(dos) == first + 11);
  CHECK(debug_x(dos) == 101);

  /* Changing values */
  ask_debugger('E', "X = 150");
  CHECK(debug_x(dos) == 150);
  ask_debugger('E', "score = 199");
  ask_debugger('E', "title = \"Good\"");
  ask_debugger('E', "place, 2 = title");
  ask_debugger('E', "Q = 1");
  CHECK(asking());
  press('\n');
  P08_press_key(
      &p08, F(9)); /* STORE writes 150, so the condition is not true again */
  frames(600);
  CHECK(!running(debugger)); /* It is in the endless loop now */
  P08_set_mods(&p08, 6);
  CHECK(stops(debugger, 600));
  P08_set_mods(&p08, 0);
  CHECK(debug_line(dos) == first + 7);
  CHECK(debug_x(dos) == 200);

  /* The breakpoint, its condition and the watches are there the next time */
  press(F(5));
  CHECK(stops(debugger, 3000));
  P08_press_key(&p08, 0x1B);
  frames(100);
  CHECK(in_studio());
  P08_press_key(&p08, F(5));
  CHECK(stops(debugger, 3000));
  CHECK(*ram(debuggers[dos].panel) == 1);
  P08_press_key(&p08, F(9));
  CHECK(stops(debugger, 60000));
  CHECK(debug_x(dos) == 100);
  ask_debugger('B',
               "score, 2 = $6748"); /* 103 and 'H', too much for a fast one */
  P08_press_key(&p08, F(9));
  CHECK(stops(debugger, 3000));
  CHECK(debug_x(dos) == 103);
  press(0x1B);
  frames(100);
  CHECK(in_studio());
  CHECK(open_name("Test.A08"));
  CHECK(no_damage());
}

/* The other commands: the lists, going to places, continuing somewhere else */
static void test_debugger_lists(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  .RES 60\n"
                               "  APP_BEGIN\n"
                               "  LDI X, 1\n"
                               "  LDI Y, 2\n"
                               "  LDI Z, 3\n"
                               "  STORE one, X\n"
                               "  RTS\n"
                               "one: .RES 1\n";
  const char *debugger = debuggers[0].program;
  FS08 fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  P08_press_key(&p08, F(5));
  CHECK(stops(debugger, 3000));
  press(P08_KEY_DOWN);
  press(F(2));
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press(F(2));
  press('L' - 0x40); /* Lines 6 and 8 */
  CHECK(windows() == 2);
  press('\n'); /* To the first one */
  CHECK(windows() == 1);
  CHECK(debug_line(false) == 5);
  press('L' - 0x40);
  press('\t'); /* Remove */
  press('\t');
  press('\n');
  CHECK(windows() == 2); /* The list again, with only one */
  press('\n');
  CHECK(debug_line(false) == 7);

  press(P08_KEY_UP);
  P08_press_key(&p08, F(4)); /* To LDI Z, not over it */
  CHECK(stops(debugger, 3000));
  CHECK(debug_line(false) == 6);
  CHECK(debug_x(false) == 1);
  CHECK(*ram(debuggers[0].registers + 6) == 2);
  CHECK(*ram(debuggers[0].registers + 7) != 3);
  press(P08_KEY_UP);
  press(P08_KEY_UP);
  press('E' - 0x40);
  answer("X = 9");
  press('N' - 0x40); /* LDI X again */
  press(F(7));
  CHECK(debug_line(false) == 5);
  CHECK(debug_x(false) == 1);

  press('W' - 0x40);
  answer("one");
  CHECK(*ram(debuggers[0].panel) == 1);
  press('G' - 0x40);
  answer("one");
  CHECK(*ram(debuggers[0].panel) == 0);
  press('\t');
  CHECK(*ram(debuggers[0].panel) == 1);
  P08_press_key(&p08, F(3)); /* The screen of the program until a key */
  frames(60);
  CHECK(windows() == 1);
  press('x');
  press(0x1B);
  frames(100);
  CHECK(in_studio());
  CHECK(no_damage());
}

/* A program of DOS writes a text, waits for a key and ends. The debugger is
   there again after each of these. */
static void test_dos_program(P08_Model model) {
  static const char source[] = ".INC \"dos08.A08\"\n"
                               "  DOS_PROGRAM 32, 0\n"
                               "  LDI X, 'A'\n"
                               "  INT PUT_CHAR\n"
                               "  INT GET_KEY\n"
                               "  STORE pressed, X\n"
                               "  INT DOS_EXIT\n"
                               "pressed: .RES 1\n";
  const char *debugger = debuggers[1].program;
  FS08 fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  P08_press_key(&p08, F(5));
  CHECK(stops(debugger, 3000));
  P08_press_key(&p08, F(8));
  CHECK(stops(debugger, 3000));
  P08_press_key(&p08, F(8)); /* Over PUT_CHAR */
  CHECK(stops(debugger, 3000));
  CHECK(debug_line(true) == 4);
  P08_press_key(&p08, F(8)); /* It waits for a key now */
  frames(400);
  CHECK(!running(debugger));
  P08_press_key(&p08, 'k');
  CHECK(stops(debugger, 3000));
  CHECK(debug_line(true) == 5);
  CHECK(debug_x(true) == 'k');
  P08_press_key(&p08, F(9));
  CHECK(stops(debugger, 3000));
  CHECK(asking()); /* It has ended */
  press('\n');
  press(0x1B);
  frames(100);
  CHECK(in_studio());
  CHECK(open_name("Test.A08"));
  CHECK(no_damage());
}

/* Checker: each typical mistake once, and the correct ways of the same */
static void test_checker(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  .RES 60\n"
                               "  APP_BEGIN\n"
                               "start:\n"
                               "  LOAD X, score ; \"a\n"
                               "  PUT lives, 3\n"
                               "  IFEQ X, 5, start\n"
                               "  LDI Y, 3\n"
                               "  INT DRAW_END\n"
                               "  SET score, Y, X\n"
                               "  LDR O, Z\n"
                               "  LDM X\n"
                               "  CALL start\n"
                               "  CALL DRAW_END\n"
                               "  IFLT X, 0, start\n"
                               "  LDI X, ';'\n"
                               "  MINE Y, 4\n"
                               "  ADD Z, X\n"
                               "title: .DEF \"Hello;\"\n"
                               "score: .RES 1\n"
                               "lives: .DEF \"A \", 0, \", \"\n"
                               "good:\n"
                               "  PUT lives, 0\n"
                               "  STORE score, X\n"
                               "  LDR O, Z\n"
                               "  LDM X\n"
                               "  LDI O, 0\n"
                               "  INT WAIT_EVENT\n"
                               "  IFEQ Y, 5, good\n"
                               "  RTS\n"
                               ".INC \"more.A08\"\n";
  static const char more[] = "; Nothing\n"
                             ".MAC MINE reg, value\n"
                             "  LDI X, value\n"
                             "  ADD reg, X\n"
                             ".CAM\n"
                             "last:\n"
                             "  .DEF \"The end\"";
  static const struct {
    const char *file;
    int line;
    const char *text;
  } wanted[] = {
      {"more.A08", 7, "This text has no 0 at its end"},
      {"Test.A08", 8, "PUT in line 7 has changed X"},
      {"Test.A08", 11, "INT in line 10 has changed Y"},
      {"Test.A08", 14, "O must be 0 here"},
      {"Test.A08", 15, "This is a service, it needs INT"},
      {"Test.A08", 16, "Nothing is less than 0"},
      {"Test.A08", 19, "MINE in line 18 has changed X"},
      {"Test.A08", 20, "The program runs into this data"},
      {"Test.A08", 20, "This text has no 0 at its end"},
  };
  const int count = sizeof(wanted) / sizeof(*wanted);
  static char list[10000];
  FS08 fs = new_drive(source);
  write_file(&fs, PROJECT "more.A08", more, strlen(more));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  menu_start(3, 3);
  CHECK(wait_windows(2));
  size_t size = read_file("Desk08/Studio/Results.W08", list, sizeof(list));
  CHECK(size == 512 + 128 * (size_t)count);
  for (int i = 0; i < count && 512 + 128 * i < (int)size; i++) {
    const char *entry = list + 512 + 128 * i;
    int line = (uint8_t)entry[0] << 8 | (uint8_t)entry[1];
    bool good = line == wanted[i].line &&
                strcmp(entry + 3, wanted[i].file) == 0 &&
                strcmp(entry + 45, wanted[i].text) == 0;
    if (!good) {
      printf("  %s %d: %s\n", entry + 3, line, entry + 45);
    }
    CHECK(good);
  }
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(at_place("", "Test.A08", 8));

  /* Without mistakes */
  fs = new_drive("start:\n  RTS\n");
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  menu_start(3, 3);
  for (int i = 0; i < 1200 && !asking(); i++) {
    frames(1);
  }
  settle();
  CHECK(asking());
  press('\n');
  frames(60);
  CHECK(in_studio());
  CHECK(open_name("Test.A08"));
  CHECK(no_damage());
}

/* Random changes in Studio and in an array, the saved text must be the same */
static void test_editor(P08_Model model, int count) {
  static char text[MAX_TEXT + 1];
  int length = 0, cursor = 0;
  for (int i = 0; i < 30; i++) {
    length += sprintf(text + length, "line%d: ADI X, %d ; %.*s\n", i, i, i,
                      "The quick brown fox jumps over the lazy dog");
  }
  text[--length] = '\0';
  FS08 fs = new_drive(text);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  CHECK(open_name("Test.A08"));
  for (int i = 0; i < count; i++) {
    int line = cursor, end = cursor;
    while (line > 0 && text[line - 1] != '\n') {
      line--;
    }
    while (end < length && text[end] != '\n') {
      end++;
    }
    uint8_t key = 'a' + rand() % 26;
    int kind = rand() % 100;
    if (kind < 40 && end - line < 100) {
      memmove(text + cursor + 1, text + cursor, length - cursor + 1);
      text[cursor++] = key;
      length++;
    } else if (kind < 45) { /* The new line starts with the same spaces */
      int spaces = 0;
      while (line + spaces < cursor && text[line + spaces] == ' ') {
        spaces++;
      }
      key = '\n';
      memmove(text + cursor + 1 + spaces, text + cursor, length - cursor + 1);
      text[cursor] = '\n';
      memset(text + cursor + 1, ' ', spaces);
      cursor += 1 + spaces;
      length += 1 + spaces;
    } else if (kind < 60) {
      key = '\b';
      int before_it = line - 1; /* The start of the line above */
      while (before_it > 0 && text[before_it - 1] != '\n') {
        before_it--;
      }
      if (cursor == line && end - before_it > 240) { /* It would be cut */
        key = P08_KEY_HOME;
      } else if (cursor > 0) {
        cursor--;
        memmove(text + cursor, text + cursor + 1, length - cursor);
        length--;
      }
    } else if (kind < 70) {
      key = P08_KEY_DELETE;
      int after_it = end + 1; /* The end of the line below */
      while (after_it < length && text[after_it] != '\n') {
        after_it++;
      }
      if (cursor == end && after_it - line > 240) {
        key = P08_KEY_END;
      } else if (cursor < length) {
        memmove(text + cursor, text + cursor + 1, length - cursor);
        length--;
      }
    } else if (kind < 78) {
      key = P08_KEY_LEFT;
      cursor -= cursor > 0;
    } else if (kind < 86) {
      key = P08_KEY_RIGHT;
      cursor += cursor < length;
    } else if (kind < 90) {
      key = P08_KEY_HOME;
      cursor = line;
    } else if (kind < 94) {
      key = P08_KEY_END;
      cursor = end;
    } else { /* To the start of another line */
      P08_press_key(&p08, P08_KEY_HOME);
      frames(4);
      settle();
      cursor = line;
      if (kind < 97 && line > 0) {
        key = P08_KEY_UP;
        cursor--;
        while (cursor > 0 && text[cursor - 1] != '\n') {
          cursor--;
        }
      } else if (kind >= 97 && end < length) {
        key = P08_KEY_DOWN;
        cursor = end + 1;
      } else {
        key = P08_KEY_HOME;
      }
    }
    P08_press_key(&p08, key);
    frames(rand() % 4 ? 2 : 12); /* Fast typing too */
    if (i % 10 == 9) {           /* The keyboard remembers 16 keys */
      settle();
    }
    if (i % 100 == 99) {
      press('S' - 0x40);
      CHECK(!asking());
      if (!text_is(PROJECT "Test.A08", text)) {
        CHECK(!"The text is different");
        return;
      }
    }
  }
  CHECK(no_damage());

  test_selection(text);
}

/*---------------------------------- Builder ---------------------------------*/

static void build_project(P08_Model model, const char *project,
                          const char *file) {
  char name[32], path[64];
  FS08 fs = new_drive(NULL);
  snprintf(name, sizeof(name), "%s.A08", project);
  set_session(&fs, project, name);
  start_studio(model, NULL);
  CHECK(open_name(name));
  change_program(F(8));
  CHECK(running("Programs/Studio08/Builder.G08"));
  snprintf(path, sizeof(path), "Desk08/Projects/%s/%s.G08", project, project);
  CHECK(same_program(path, file));
  CHECK(no_damage());
}

/* Adds a source file from this repository and the ones it includes to the
   project, each in a folder with the name of its own. The library of Studio08
   has some of them already. */
static void add_source(FS08 *fs, const char *name, const char *main) {
  static char source[60000], added[200][100];
  static int count;
  char path[1200], short_name[100];
  if (!main) {
    count = 0;
    main = name;
  }
  for (int i = 0; i < count; i++) {
    if (!strcmp(added[i], name)) {
      return;
    }
  }
  snprintf(added[count++], sizeof(added[0]), "%s", name);

  const char *file = strrchr(name, '/') + 1, *start = file - 1;
  while (start > name && start[-1] != '/') {
    start--;
  }
  snprintf(path, sizeof(path), "Desk08/Studio/Library/%s", file);
  FS08_Entry entry;
  if (!strncmp(name, "API/", 4) || (!strncmp(name, "Library/", 8) &&
                                    FS08_find(fs, path, &entry) == FS08_OK)) {
    return;
  }
  snprintf(path, sizeof(path), "%s/../Software/%s", folder, name);
  FILE *input = fopen(path, "rb");
  if (!input) {
    printf("Cannot open %s\n", path);
    exit(1);
  }
  size_t size = fread(source, 1, sizeof(source) - 1, input);
  fclose(input);
  source[size] = '\0';
  bool same_folder = !strncmp(name, main, (size_t)(file - name)) &&
                     !strchr(main + (file - name), '/');
  if (name == main) {
    strcpy(short_name, "Test.A08");
  } else {
    if (!same_folder) {
      snprintf(path, sizeof(path), PROJECT "%.*s", (int)(file - 1 - start),
               start);
      FS08_create_folder(fs, path);
    }
    snprintf(short_name, sizeof(short_name), "%s", same_folder ? file : start);
  }
  snprintf(path, sizeof(path), PROJECT "%s", short_name);
  write_file(fs, path, (const uint8_t *)source, size);

  /* What it includes, before the next one replaces source */
  char *more = malloc(size + 1);
  strcpy(more, source);
  char *line = more;
  line[strcspn(line, "\n")] = '\0';
  while (line) {
    char included[60], full[200];
    char *next = line + strlen(line) + 1;
    if (sscanf(line, " .INC \"%59[^\"]\"", included) == 1) {
      snprintf(full, sizeof(full), "%.*s", (int)(file - name), name);
      const char *rest = included;
      while (!strncmp(rest, "../", 3)) {
        full[strlen(full) - 1] = '\0'; /* The last / and what is before it */
        *(strrchr(full, '/') ? strrchr(full, '/') + 1 : full) = '\0';
        rest += 3;
      }
      strncat(full, rest, sizeof(full) - strlen(full) - 1);
      add_source(fs, full, main);
    }
    line = next < more + size ? next : NULL;
    if (line) {
      line[strcspn(line, "\n")] = '\0';
    }
  }
  free(more);
}

/* Builder waits for a button. It can need minutes for the biggest programs. */
static bool built(void) {
  for (int i = 0; i < 20; i++) {
    frames(1);
    if (p08.cpu.reg_prg < at.wait_event || p08.cpu.reg_prg >= at.wait_end) {
      return false;
    }
  }
  return true;
}

/* A program of this repository, it must be the same as what PolyASM makes */
static void build_source(P08_Model model, const char *name, const char *file) {
  char path[64];
  const char *type = strrchr(file, '.');
  FS08 fs = new_drive("");
  FS08_delete(&fs, PROJECT "Test.A08");
  add_source(&fs, name, NULL);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  P08_press_key(&p08, F(8));
  frames(300);
  while (running("Programs/Studio08/Builder.G08") && !built()) {
    frames(60);
  }
  CHECK(running("Programs/Studio08/Builder.G08"));
  snprintf(path, sizeof(path), PROJECT "Test%s",
           !strcmp(type, ".E08") || !strcmp(type, ".G08") ? type : ".M08");
  CHECK(same_program(path, file));
  CHECK(no_damage());
}

/* Builder keeps the names of the library, but not after it has changed */
static void test_saved_library(P08_Model model) {
  static uint8_t library[40000];
  const char *path = "Desk08/Studio/Library/desk08.A08";
  FS08 fs = new_drive(".INC \"desk08.A08\"\n.ORG $5200\n  LDI X, NEW\n");
  size_t size = strlen("NEW = 7\n");
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  change_program(F(8)); /* An error: there is no NEW */
  CHECK(!exists(2, PROJECT "Test.M08"));
  CHECK(exists(2, "Desk08/Studio/Library.W08"));
  back_to_studio();

  FS08_open(&fs, p08.drives[2].data, P08_HARD_SIZE);
  size_t old = read_file(path, library, sizeof(library) - size);
  for (int value = 7; value < 9; value++) {
    memcpy(library + old, value == 7 ? "NEW = 7\n" : "NEW = 8\n", size);
    FS08_delete(&fs, path);
    write_file(&fs, path, library, old + size);
    for (int i = 0; i < 2; i++) { /* The second time from the file */
      uint8_t program[8] = {0};
      change_program(F(8));
      CHECK(read_file(PROJECT "Test.M08", program, sizeof(program)) == 2);
      CHECK(program[1] == value);
      back_to_studio();
    }
  }
  CHECK(no_damage());
}

static void test_builder(P08_Model model) {
  test_saved_library(model);
  build_project(model, "Snake", "Programs/Desk08/Snake.G08");
  build_project(model, "Calculator", "Programs/Desk08/Calculator.G08");
  build_source(model, "Examples/mouse.A08", "Programs/Examples/Mouse.O08");
  build_source(model, "Desk08/Apps/Desktop/desktop.A08",
               "Programs/Desk08/Desktop.G08");
}

/* Bigger ones: the command line, an app with parts, and the system with
   addresses that are not ascending */
static void test_big_programs(P08_Model model) {
  build_source(model, "DOS08/Command/command.A08",
               "Programs/DOS08/Command.E08");
  build_source(model, "Desk08/Apps/Files/files.A08",
               "Programs/Desk08/Files.G08");
}

static void test_system_programs(P08_Model model) {
  build_source(model, "Desk08/System/kernel.A08", "Programs/Desk08/Desk08.E08");
}

/* Builder makes itself */
static void test_itself(P08_Model model) {
  build_source(model, "Studio08/Builder/builder.A08",
               "Programs/Studio08/Builder.G08");
}

static void test_errors(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  APP_BEGIN\n"
                               "  LOAD X, nothing\n"
                               "  LDI X, 300\n"
                               "  WHAT X\n"
                               "  RTS\n";
  FS08 fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  change_program(F(9)); /* It must not start */
  CHECK(running("Programs/Studio08/Studio.G08"));
  CHECK(windows() == 2); /* The list */
  CHECK(!exists(2, PROJECT "Test.G08"));

  /* The third error, in line 7 */
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press('\n');
  CHECK(in_studio());
  CHECK(open_name("Test.A08"));
  CHECK(*ram(0x9F07) == 6); /* line_number, from 0 */

  /* Correcting them */
  press(P08_KEY_HOME);
  write_text(";");
  press(P08_KEY_UP);
  press(P08_KEY_HOME);
  write_text(";");
  press(P08_KEY_UP);
  press(P08_KEY_HOME);
  write_text(";");
  change_program(F(9));
  CHECK(exists(2, PROJECT "Test.G08"));
  CHECK(in_studio()); /* The app has only an RTS */
  CHECK(no_damage());
}

/*--------------------------------- Templates --------------------------------*/

static void new_project(int template, const char *name) {
  menu(0, 5);
  for (int i = 0; i < template; i++) {
    press('\t');
  }
  press('\n');
  write_name(name);
  CHECK(in_studio());
}

static void test_templates(P08_Model model) {
  static const char *const names[] = {"One",   "Two",  "Papers", "Pieces",
                                      "Three", "Four", "Five"};
  char path[64], file[32];
  new_drive(NULL);
  start_studio(model, NULL);
  for (int i = 0; i < 7; i++) {
    new_project(i, names[i]);
    snprintf(file, sizeof(file), "%s.A08", names[i]);
    CHECK(open_name(file));
    snprintf(path, sizeof(path), "Desk08/Projects/%s/%s.%s", names[i], names[i],
             i == 5 ? "E08" : "G08");
    P08_press_key(&p08, F(9));
    if (i == 4) { /* The game never waits */
      for (int j = 0; j < 4000 && !exists(2, path); j++) {
        frames(1);
      }
      frames(400);
      CHECK(windows() == 1 && !running("Programs/Studio08/Builder.G08"));
      click(7 * 8 + 4, 36);
    } else if (i == 5) { /* The one for DOS */
      CHECK(wait_for("Press a key:"));
      CHECK(on_screen("Hello from Four!"));
      type_text("a");
      CHECK(wait_for("Press a key to continue"));
      type_text("a");
    } else {
      frames(60);
      settle();
      CHECK(windows() == 1);
      CHECK(!running("Programs/Studio08/Builder.G08") &&
            !running("Programs/Studio08/Studio.G08"));
      if (i == 6) {
        press('\n');
      } else if (i == 2) { /* A square, a saved file, the same after opening */
        click(12 * 8 + 4, 24 + 20 + 14);
        press('S' - 0x40);
        write_name("Dots");
        menu(1, 0);
        press('O' - 0x40);
        press('\n'); /* Lose the changes */
        press(P08_KEY_DOWN);
        press('\n');
        settle();
        char dots[400];
        size_t size = read_file("Desk08/Projects/Papers/Dots.T08", dots, 400);
        CHECK(size == 21 * 14 && dots[2 * 21 + 3] == '#' && dots[20] == '\n');
        CHECK(!asking() && windows() == 1);
        click(8 * 8 + 12, 26);
      } else if (i == 3) { /* Both parts */
        press('\t');
        press('\n');
        P08_set_mods(&p08, 1);
        press('\t');
        P08_set_mods(&p08, 0);
        press('\n');
        click(5 * 8 + 12, 56);
      } else {
        click((i ? 8 : 9) * 8 + 4, 56);
      }
    }
    frames(100);
    CHECK(exists(2, path));
    CHECK(in_studio());
    CHECK(open_name(file));
  }
  CHECK(text_is("Desk08/Projects/One/Project.J08", "One.A08\n"));
  CHECK(no_damage());

  /* This name is used */
  menu(0, 5);
  press('\n');
  write_name("One");
  CHECK(asking());
  press('\n');
  CHECK(in_studio());
}

/*----------------------------------- Tools ----------------------------------*/

enum { DESIGNER, ICONS, SOUNDS, TUNES, MAKER, VIEWER, PROFILER };
static const char *const tools[] = {
    "Programs/Studio08/Designer.G08",     "Programs/Studio08/Icon editor.G08",
    "Programs/Studio08/Sound editor.G08", "Programs/Studio08/Tune editor.G08",
    "Programs/Studio08/Disk maker.G08",   "Programs/Studio08/Viewer.G08",
    "Programs/Studio08/Profiler.G08"};

static void open_tool(int tool) {
  menu_start(4, tool);
  frames(100);
  CHECK(settle());
  CHECK(running(tools[tool]));
}

static void close_tool(void) { /* With its menu */
  menu_start(0, 4);
  frames(100);
  CHECK(in_studio());
}

static char before[60000], after[60000];

static size_t read_source(char *text) {
  size_t size = read_file(PROJECT "Test.A08", text, 59999);
  text[size] = '\0';
  return size;
}

/* A file from this repository */
static const char *template_text(const char *name) {
  static char text[20000];
  char path[1200];
  snprintf(path, sizeof(path), "%s/../Software/Studio08/%s", folder, name);
  FILE *input = fopen(path, "rb");
  if (!input) {
    printf("Cannot open %s\n", path);
    exit(1);
  }
  text[fread(text, 1, sizeof(text) - 1, input)] = '\0';
  fclose(input);
  for (char *c = text; *c; c++) {
    if (*c == '`') {
      *c = 'T';
    }
  }
  return text;
}

static void start_tool(P08_Model model, const char *template) {
  FS08 fs = new_drive(template_text(template));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  read_source(before);
}

/* The same text until the first and after the second part */
static bool same_outside(const char *start, const char *end) {
  char *a = strstr(before, start), *b = strstr(after, start);
  if (!a || !b || a - before != b - after ||
      memcmp(before, after, a - before) != 0) {
    return false;
  }
  a = strstr(a, end);
  b = strstr(b, end);
  return a && b && strcmp(a, b) == 0;
}

static void test_designer(P08_Model model) {
  start_tool(model, "Templates/Window.A08");
  open_tool(DESIGNER);

  /* Saving without a change does not change the file */
  P08_press_key(&p08, ' ');
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(before, after) == 0);

  menu(1, 0); /* A new button, 3 columns to the right and wider */
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  P08_set_mods(&p08, 1);
  press(P08_KEY_RIGHT);
  P08_set_mods(&p08, 0);
  press('\n');
  for (int i = 0; i < 6; i++) {
    press('\b');
  }
  write_name("Beep \"it\"");
  menu(1, 2); /* A checkbox */
  press('S' - 0x40);
  press('S' - 0x40); /* Twice */
  read_source(after);
  CHECK(same_outside("; Made with Windows", "; End of Windows"));
  CHECK(strstr(after, "CONTROL CONTROL_BUTTON, 5, 22, 11, window_text_2\n"));
  CHECK(strstr(after, "window_text_2: .DEF \"Beep 'it'\", 0\n"));
  CHECK(strstr(after, "CONTROL CONTROL_CHECKBOX, 2, 38, "));
  CHECK(strstr(after, "window_text_3: .DEF \"Checkbox\", 0\n"));
  CHECK(strstr(after,
               "  .DEF \"File\", 0\n    .DEF \"Quit\", MENU_KEY, 'Q', 0\n"));

  /* The menus: another menu with an item, then the item is deleted */
  menu(3, 0);
  press('\n'); /* New menu */
  write_name("Extra");
  press('\t');
  press('\n'); /* New item */
  write_name("Thing^F12");
  press('\n');
  write_name("Other^s");
  press('\n');
  write_name("More^F1");
  press(0x1B);
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(
      after,
      "  .DEF \"File\", 0\n    .DEF \"Quit\", MENU_KEY, 'Q', 0\n  .DEF 0\n"
      "  .DEF \"Extra\", 0\n"
      "    .DEF \"Thing\", MENU_KEY, KEY_F1 + 11, 0\n"
      "    .DEF \"Other\", MENU_KEY, 'S', 0\n"
      "    .DEF \"More\", MENU_KEY, KEY_F1, 0\n"
      "  .DEF 0\n  .DEF 0\n; End of Windows"));

  static char again[sizeof(after)];
  strcpy(again, after);
  close_tool();
  open_tool(DESIGNER); /* It reads the keys too */
  P08_press_key(&p08, ' ');
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(again, after) == 0);
  close_tool();
  change_program(F(9)); /* It works */
  CHECK(!running("Programs/Studio08/Builder.G08") && windows() == 1 &&
        !asking());
  click(9 * 8 + 4, 56);
  frames(60);
  CHECK(in_studio());

  /* A file without a window gets one */
  start_tool(model, "Templates/Empty.A08");
  open_tool(DESIGNER);
  menu(1, 1);
  press('S' - 0x40);
  read_source(after);
  CHECK(strncmp(before, after, strlen(before) - 1) == 0);
  CHECK(strstr(after, "; Made with Windows"));
  CHECK(strstr(after, "CONTROL CONTROL_LABEL, 2, 6, "));
  CHECK(no_damage());
}

/* Every type of control, the marks of menu items and the flags. Then the window
   is tried, and the app is built. */
static void test_all_controls(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  .RES 60\n"
                               "  APP_BEGIN\n"
                               "  TEXT window\n"
                               "  INT WINDOW_OPEN\n"
                               "loop:\n"
                               "  INT WAIT_EVENT\n"
                               "  IFEQ X, EVENT_CLOSE, end\n"
                               "  GOTO loop\n"
                               "end:\n"
                               "  RTS\n"
                               "my_line:\n"
                               "  TEXT a_line\n"
                               "  LDI X, 0\n"
                               "  RTS\n"
                               "a_line: .DEF \"A line\", 0\n";
  static const char expected[] =
      "; Made with Windows, change it there:\n"
      "window: WINDOW 8, 30, 24, 120, FLAG_CLOSE + FLAG_SIZE, window_title, 0, "
      "window_controls\n"
      "window_title: .DEF \"Window\", 0\n"
      "window_controls:\n"
      "  CONTROL CONTROL_RADIO, 2, 6, 0, window_text_1\n"
      "  CONTROL CONTROL_RADIO, 2, 17, 1, window_text_2\n"
      "  CONTROL CONTROL_FIELD, 2, 38, 14, window_data_3\n"
      "  CONTROL CONTROL_LIST, 2, 54, 20, window_data_4\n"
      "  CONTROL CONTROL_SCROLL, 22, 47, 1, window_data_5\n"
      "  .DEF CONTROL_END\n"
      "window_text_1: .DEF \"Choice\", 0\n"
      "window_text_2: .DEF \"Choice\", 0\n"
      "window_data_3: FIELD_DATA 8, window_text_3\n"
      "window_text_3: .DEF \"Name\", 0\n"
      "  .RES 4\n"
      "window_data_4: LIST_DATA 5, 12, my_line\n"
      "window_data_5: SCROLL_DATA 60, 3, 9\n"
      "menus:\n"
      "  .DEF \"View\", 0\n"
      "    .DEF MENU_CHECKED, \"Grid\", MENU_KEY, 'G', 0\n"
      "  .DEF 0\n"
      "  .DEF 0\n"
      "; End of Windows\n";
  FS08 fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  open_tool(DESIGNER);
  P08_press_key(&p08, ' ');
  settle();
  P08_set_mods(&p08, 1); /* Higher */
  for (int i = 0; i < 30; i++) {
    press(P08_KEY_DOWN);
  }
  P08_set_mods(&p08, 0);
  for (int i = 0; i < 10; i++) {
    press(P08_KEY_UP);
  }
  menu(2, 6);        /* Size box */
  menu(1, 3);        /* Radio button */
  press('D' - 0x40); /* Another one */
  press('E' - 0x40); /* It is chosen */
  menu(1, 4);        /* Field */
  press('\n');
  write_name("Name");
  press('E' - 0x40);
  answer("8");
  menu(1, 5); /* List */
  press('\n');
  answer("my line"); /* Only a name is possible */
  press('\n');
  answer("my_line");
  press('E' - 0x40);
  answer("12");
  menu(1, 6); /* Scroll bar */
  for (int i = 0; i < 20; i++) {
    press(P08_KEY_RIGHT);
  }
  press('E' - 0x40);
  answer("3, 9");

  press('M' - 0x40);
  press('\n');
  write_name("View");
  press('\t');
  press('\n');
  write_name("Grid^G");
  for (int i = 0; i < 3; i++) {
    press('\t');
  }
  press('\n'); /* Grey */
  press('\n'); /* A tick */
  press(0x1B);

  press('S' - 0x40);
  read_source(after);
  CHECK(strncmp(after, source, strlen(source)) == 0);
  CHECK(strstr(after, expected));
  if (!strstr(after, expected)) {
    printf("%s\n", after);
  }

  /* It reads the same */
  static char again[sizeof(after)];
  strcpy(again, after);
  close_tool();
  open_tool(DESIGNER);
  P08_press_key(&p08, ' ');
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(again, after) == 0);

  /* Trying it */
  P08_press_key(&p08, F(9));
  settle();
  CHECK(windows() == 2);
  press('x'); /* In the field */
  press(P08_KEY_DOWN);
  press(0x1B);
  CHECK(windows() == 2); /* The design again */
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(again, after) == 0);
  close_tool();

  change_program(F(9));
  CHECK(!running("Programs/Studio08/Builder.G08") && windows() == 1 &&
        !asking());
  CHECK(no_damage());
}

/* The mouse goes from a pixel to another one, they are 8 x 8 */
static void drag_pixels(int row, int column, int to_row, int to_column) {
  P08_set_mouse(&p08, column * 8 + 20, row * 8 + 32, 1);
  frames(10);
  P08_set_mouse(&p08, to_column * 8 + 20, to_row * 8 + 32, 1);
  frames(60);
  P08_set_mouse(&p08, to_column * 8 + 20, to_row * 8 + 32, 0);
  settle();
}

/* The picture with this name in the source, as a text with # and . */
static const char *picture_rows(const char *name) {
  static char rows[2000];
  int length = 0;
  press('S' - 0x40);
  read_source(after);
  char *line = strstr(after, name);
  while (line && (line = strchr(line, '\n')) &&
         strncmp(line + 1, "  .DEF %", 8) == 0) {
    line++;
    for (const char *c = line; *c != '\n'; c++) {
      if (*c == '0' || *c == '1') {
        rows[length++] = *c == '1' ? '#' : '.';
      }
    }
    rows[length++] = '\n';
  }
  rows[length] = '\0';
  return rows;
}

static bool same_picture(const char *name, const char *rows) {
  const char *now = picture_rows(name);
  if (strcmp(now, rows) != 0) {
    printf("%s\n", now);
    return false;
  }
  return true;
}

static void test_icons(P08_Model model) {
  start_tool(model, "Templates/Game.A08");
  open_tool(ICONS);
  menu(2, 0); /* Invert */
  press('S' - 0x40);
  read_source(after);
  CHECK(same_outside("  .DEF %", "  APP_BEGIN"));
  CHECK(strstr(after, "  .DEF %11111111, %11111111, %11111111\n"
                      "  .DEF %10000000, %00000000, %00000001\n"));
  menu(2, 0); /* And back */
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(before, after) == 0);
  menu(3, 5);          /* The next one in the file is the ball */
  press(P08_KEY_DOWN); /* Its last row is the first one now */
  press('S' - 0x40);
  read_source(after);
  CHECK(same_outside("picture:\n", "player:"));
  CHECK(strstr(after, "picture:\n  .DEF %00111100\n  .DEF %00111100\n"
                      "  .DEF %01111110\n"));
  press('Z' - 0x40);
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(before, after) == 0);

  /* A new one in the same file, with every tool */
  menu(3, 7);
  answer("a ball"); /* Not a name */
  press('\n');
  menu(3, 7);
  answer("shapes");
  menu(3, 2); /* 16 x 16 */
  press('3');
  drag_pixels(0, 0, 6, 6);
  press('5');
  drag_pixels(0, 8, 7, 15);
  press('7');
  drag_pixels(3, 3, 3, 3);
  press('2');
  drag_pixels(8, 0, 11, 7);
  press('4');
  drag_pixels(15, 10, 13, 8); /* From below */
  press('6');
  drag_pixels(9, 11, 13, 15);
  press('1');
  drag_pixels(13, 0, 14, 0);
  static const char kept[] = "#######...####..\n"
                             "#######..#....#.\n"
                             "#######.#......#\n"
                             "#######.#......#\n"
                             "#######.#......#\n"
                             "#######.#......#\n"
                             "#######..#....#.\n"
                             "..........####..\n"
                             "##..............\n"
                             "..##........###.\n"
                             "....##.....#####\n"
                             "......##...#####\n"
                             "...........#####\n"
                             "#.......###.###.\n"
                             "#.......###.....\n"
                             "........###.....\n";
  CHECK(same_picture("shapes:", kept));

  menu(2, 3); /* Four times a quarter */
  CHECK(strcmp(picture_rows("shapes:"), kept) != 0);
  menu(2, 3);
  menu(2, 3);
  menu(2, 3);
  CHECK(same_picture("shapes:", kept));
  menu(2, 1);
  menu(2, 2);
  press('Z' - 0x40);
  press('Z' - 0x40);
  CHECK(same_picture("shapes:", kept));
  press('Y' - 0x40);
  CHECK(strcmp(picture_rows("shapes:"), kept) != 0);
  press('Z' - 0x40);
  for (int i = 0; i < 20; i++) { /* More than Undo can have */
    press(P08_KEY_LEFT);
  }
  for (int i = 0; i < 20; i++) {
    press('Z' - 0x40);
  }
  for (int i = 0; i < 20; i++) {
    press('Y' - 0x40);
  }
  for (int i = 0; i < 12; i++) {
    press(P08_KEY_LEFT);
  }
  CHECK(same_picture("shapes:", kept));

  /* Through the clipboard, and through the file */
  press('C' - 0x40);
  menu(3, 6); /* The one before it */
  press('V' - 0x40);
  menu(3, 5);
  CHECK(asking()); /* The changes are not saved */
  press(0x1B);
  CHECK(same_picture("picture:", kept));
  menu(3, 5);
  menu(3, 0); /* The size of an icon */
  press('Z' - 0x40);
  CHECK(same_picture("shapes:", kept));
  close_tool();
  CHECK(no_damage());
}

static void test_sounds(P08_Model model) {
  start_tool(model, "Templates/Game.A08");
  open_tool(SOUNDS);
  press(P08_KEY_RIGHT); /* The pitch of the first one */
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "sound_caught: SOUND 890, WAVE_SQUARE, 10, 1, 8, 0\n"));
  CHECK(strstr(after, "sound_lost: "));
  press(P08_KEY_LEFT);
  menu(3, 1); /* Coin, twice */
  menu(3, 1);
  press('S' - 0x40);
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\ncoin: SOUND "));
  CHECK(strstr(after, "\ncoin2: SOUND "));
  CHECK(strstr(after, "SOUND 880, WAVE_SQUARE, 10, 1, 8, 0\n"));
  CHECK(strstr(after, "WAVE_SAW, 10, 2, 20, -4\n"));
  CHECK(strstr(after, strstr(before, "picture:\n")));
  CHECK(strncmp(before, after, strstr(before, "sound_caught:") - before) == 0);

  /* Undo, notes instead of numbers, copies and random sounds */
  static char with_coins[sizeof(after)];
  strcpy(with_coins, after);
  press('D' - 0x40);
  menu(2, 2); /* Its pitch, as a note */
  answer("f#4");
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\ncoin3: SOUND 370, WAVE_PULSE_4, "));
  press('E' - 0x40);
  answer("A8");
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\ncoin3: SOUND 7040, WAVE_PULSE_4, "));
  press('E' - 0x40);
  answer("Bb1");
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\ncoin3: SOUND 58, WAVE_PULSE_4, "));
  menu(2, 4); /* Delete */
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(after, with_coins) == 0);
  press('Z' - 0x40);
  press('Z' - 0x40);
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\ncoin3: SOUND 7040, WAVE_PULSE_4, "));
  press('Y' - 0x40);
  press('Y' - 0x40);
  press('Y' - 0x40);
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(after, with_coins) == 0);
  for (int i = 0; i < 20; i++) { /* Until it is full */
    menu(3, 8);
    if (asking()) {
      press('\n');
      break;
    }
  }
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\nsound: SOUND "));
  CHECK(strstr(after, "\nsound10: SOUND "));
  close_tool();
  change_program(F(8));
  CHECK(exists(2, PROJECT "Test.G08"));
  CHECK(no_damage());
}

/* A step of the grid, row 0 is the top one */
static void grid_mouse(int column, int row, int buttons) {
  P08_set_mouse(&p08, (4 + column) * 8 + 4, 24 + 17 + row * 6 + 3, buttons);
}

static void drag_note(int row, int from, int to) {
  grid_mouse(from, row, 1);
  frames(40);
  grid_mouse(to, row, 1);
  frames(60);
  grid_mouse(to, row, 0);
  settle();
}

static bool same_tune(const char *wanted) {
  static char tune[20000];
  press('S' - 0x40);
  tune[read_file(PROJECT "Tune.Q08", tune, sizeof(tune) - 1)] = 0;
  if (strcmp(tune, wanted) != 0) {
    printf("%s\n", tune);
    return false;
  }
  return true;
}

static void open_tune(void) { /* The only one in the folder */
  menu(0, 1);
  CHECK(asking());
  press(P08_KEY_DOWN);
  P08_press_key(&p08, '\n');
  frames(60);
  settle();
}

static int tune_pitch(int voice) { /* In Hz */
  return (A040_read_reg(&p08.a040, 0x10 + voice * 16) << 8 |
          A040_read_reg(&p08.a040, 0x11 + voice * 16)) /
         8;
}

/* The notes of all voices in the file, with the same names, and without the
   silence at the end */
static void tune_notes(char *notes) {
  static char text[20000];
  int length = 0;
  text[read_file(PROJECT "Tune.Q08", text, sizeof(text) - 1)] = '\0';
  for (int voice = '1'; voice <= '3'; voice++) {
    int end = length;
    notes[length++] = voice;
    for (char *line = text; (line = strchr(line, '\n'));) {
      if (*++line != voice) {
        continue;
      }
      while (*++line && *line != '\n') {
        if (*line == '-' || *line == '.') {
          notes[length++] = *line;
        } else if (*line >= 'A' && *line <= 'G') {
          static const int places[] = {9, 11, 0, 2, 4, 5, 7};
          int place = places[*line++ - 'A'];
          if (*line == '#' || *line == 'b') {
            place += *line++ == '#' ? 1 : -1;
          }
          notes[length++] = 'a' + place;
          notes[length++] = *line;
        } else {
          continue;
        }
        end = *line == '.' ? end : length;
      }
    }
    length = end;
  }
  notes[length] = '\0';
}

static void test_tunes(P08_Model model) {
  static const char small[] = "Short\n; By nobody\nSpeed 4\nVoice 2 0 15 0\n"
                              "1 C#5 Db5 | Bb4 - . C5\n2 . - | F#4 C4 G4";
  FS08 fs = new_drive("  RTS\n");
  write_file(&fs, PROJECT "Tune.Q08", small, sizeof(small) - 1);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  open_tool(TUNES);
  open_tune();
  CHECK(!asking());
  /* The same notes, in the order of the editor */
#define SMALL                                                                  \
  "1 C#5 C#5 | A#4 -   .   C5 \n"                                              \
  "2 .   -   | F#4 C4  G4  .  \n"
#define HEAD "Short\n; By nobody\nSpeed 4\nVoice 1 1 10 8\nVoice 2 0 15 0\n\n"
  CHECK(same_tune(HEAD SMALL));

  /* The first note is C#5, 12 rows from the top. */
  drag_note(12, 0, 0); /* Away */
  CHECK(same_tune(HEAD "1 .   C#5 | A#4 -   .   C5 \n"
                       "2 .   -   | F#4 C4  G4  .  \n"));
  press('Z' - 0x40);
  CHECK(same_tune(HEAD SMALL));
  drag_note(10, 2, 4); /* A D#5 with 3 steps instead of the A#4 */
  CHECK(same_tune(HEAD "1 C#5 C#5 | D#5 -   -   C5 \n"
                       "2 .   -   | F#4 C4  G4  .  \n"));
  press('Z' - 0x40);
  CHECK(same_tune(HEAD SMALL));
  press('Y' - 0x40);
  press('Z' - 0x40);
  CHECK(same_tune(HEAD SMALL));
  drag_note(10, 7, 8); /* After the end: one more bar */
  CHECK(same_tune(HEAD "1 C#5 C#5 | A#4 -   .   C5  | .   D#5 -   .  \n"
                       "2 .   -   | F#4 C4  G4  .   | .   .   .   .  \n"));
  press('Z' - 0x40);
  CHECK(same_tune(HEAD SMALL));

  /* With the keyboard */
  press(P08_KEY_END);
  press('2');
  press('c'); /* The nearest C, E and G */
  press('-');
  press('e');
  press('G'); /* G# */
  press('.');
  CHECK(same_tune(HEAD "1 C#5 C#5 | A#4 -   .   C5  | .   .   .   .  \n"
                       "2 .   -   | F#4 C4  G4  .   | C5  -   E5  G#5\n"));
  for (int i = 0; i < 4; i++) {
    press('Z' - 0x40);
  }
  CHECK(same_tune(HEAD SMALL));

  /* Bars */
  press(P08_KEY_HOME);
  for (int i = 0; i < 3; i++) {
    press(P08_KEY_RIGHT);
  }
  press('C' - 0x40);
  press(P08_KEY_END);
  press('V' - 0x40);
  press('V' - 0x40);
#define BAR_1 "A#4 -   .   C5  "
#define BAR_2 "F#4 C4  G4  .   "
#define LAST_1 "A#4 -   .   C5 "
#define LAST_2 "F#4 C4  G4  .  "
  CHECK(same_tune(HEAD "1 C#5 C#5 | " BAR_1 "| " BAR_1 "| " LAST_1 "\n"
                       "2 .   -   | " BAR_2 "| " BAR_2 "| " LAST_2 "\n"));
  press(P08_KEY_HOME);
  press('K' - 0x40); /* Without the short one */
  press('Z' - 0x40);
  CHECK(same_tune(HEAD "1 C#5 C#5 | " BAR_1 "| " BAR_1 "| " LAST_1 "\n"
                       "2 .   -   | " BAR_2 "| " BAR_2 "| " LAST_2 "\n"));
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  press('B' - 0x40);
#define SILENT ".   .   .   .   "
  CHECK(same_tune(HEAD "1 C#5 C#5 | " SILENT "| " BAR_1 "| " LAST_1 "\n"
                       "2 .   -   | " SILENT "| " BAR_2 "| " LAST_2 "\n\n"
                       "1 " LAST_1 "\n2 " LAST_2 "\n"));
  press('Z' - 0x40);
  menu(1, 6); /* The end is here */
  CHECK(same_tune("Short\n; By nobody\nSpeed 4\nVoice 1 1 10 8\n\n"
                  "1 C#5 C#5\n"));
  press('Z' - 0x40);
  press('Z' - 0x40);
  press('Z' - 0x40);
  CHECK(same_tune(HEAD SMALL));

  /* Playing: 6 steps with 4 frames */
  P08_press_key(&p08, F(9));
  frames(6);
  CHECK(tune_pitch(0) == 554);
  frames(12);
  CHECK(tune_pitch(0) == 466 && tune_pitch(1) >= 261);
  frames(30);
  CHECK(settle());
  press(P08_KEY_HOME);
  P08_press_key(&p08, ' ');
  frames(6);
  P08_press_key(&p08, ' '); /* Stop */
  CHECK(settle());
  close_tool();

  /* The tunes of Desk08 have the same notes after saving */
  static const char *const names[] = {"For Elise", "Greensleeves",
                                      "Korobeiniki"};
  for (int i = 0; i < 3; i++) {
    static char notes[2][20000];
    char name[200];
    snprintf(name, sizeof(name), "../Desk08/Documents/Music/%s.Q08", names[i]);
    fs = new_drive("  RTS\n");
    write_file(&fs, PROJECT "Tune.Q08", template_text(name),
               strlen(template_text(name)));
    set_session(&fs, "Test", "Test.A08");
    start_studio(model, NULL);
    open_tool(TUNES);
    open_tune();
    CHECK(!asking());
    tune_notes(notes[0]);
    press('S' - 0x40);
    tune_notes(notes[1]);
    CHECK(strlen(notes[0]) > 100 && strcmp(notes[0], notes[1]) == 0);
    close_tool();
  }

  /* One that is too long */
  static char many[9000] = "Long\n";
  for (int i = 0; i < 1100; i++) {
    strcat(many, i % 16 ? " C4" : "\n1 C4");
  }
  fs = new_drive("  RTS\n");
  write_file(&fs, PROJECT "Tune.Q08", many, strlen(many));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  open_tool(TUNES);
  open_tune();
  CHECK(asking());
  press('\n');
  close_tool();
  CHECK(no_damage());
}

/* The disk of an app, then its setup in DOS */
static void test_maker(P08_Model model, bool dos) {
  static uint8_t made[P08_DISK_SIZE];
  const char *name = dos ? "Test/Test.E08" : "Desk08/Apps/Test.G08";
  const char *data = dos ? "Test/Level.W08" : "Desk08/Documents/Level.W08";
  FS08 fs = new_drive(
      template_text(dos ? "Templates/DOS.A08" : "Templates/Empty.A08"));
  write_file(&fs, PROJECT "Level.W08", "12345", 5);
  write_file(&fs, PROJECT "Not this.W08", "12345", 5);
  write_file(&fs, PROJECT "Read me.T08", "A good app.\n\nReally!\n", 21);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, "Release/Disks/DOS08.K08");

  /* It has to be built first */
  menu_start(4, MAKER);
  frames(100);
  settle();
  CHECK(asking());
  P08_press_key(&p08, '\n');
  frames(60);
  CHECK(in_studio());
  change_program(F(8));
  back_to_studio();

  open_tool(MAKER);
  press(' '); /* The first file */
  menu(0, 0);
  write_name("ing");
  menu(0, 2);
  CHECK(asking());
  P08_press_key(&p08, '\n');
  frames(200);
  CHECK(settle());
  CHECK(asking()); /* It is ready */
  press('\n');
  CHECK(same(0, name, 2, dos ? PROJECT "Test.E08" : PROJECT "Test.G08"));
  CHECK(same(0, data, 2, PROJECT "Level.W08"));
  CHECK(
      !exists(0, dos ? "Test/Not this.W08" : "Desk08/Documents/Not this.W08"));
  CHECK(same(0, "Install.E08", 2, "Desk08/Studio/App setup.E08"));
  CHECK(same(0, "Read me.T08", 2, PROJECT "Read me.T08"));
  CHECK(!exists(0, "DOS")); /* The disk was full of other files */
  CHECK(no_damage());
  memcpy(made, p08.drives[0].data, sizeof(made));

  start(model, desk_hard, NULL);
  P08_insert_disk(&p08, 0, made, sizeof(made), false);
  for (int i = 0; i < 2; i++) { /* The second one is an upgrade */
    type_text("a:install\n");
    CHECK(wait_for("Welcome to Testing!"));
    CHECK(wait_for("A good app."));
    CHECK(wait_for("Really!"));
    key('\n');
    if (i) {
      CHECK(wait_for("It is already on the hard drive."));
      key('\n');
    }
    CHECK(wait_for("Setup is ready to start."));
    key('\n');
    CHECK(wait_for("The installation is ready."));
    CHECK(same(0, name, 2, name));
    CHECK(same(0, data, 2, data));
    CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
    if (i == 0 && dos) { /* Start it */
      key('\n');
      CHECK(wait_for("Hello from T!"));
      type_text("a");
    } else {
      key(P08_KEY_DOWN);
      key('\n');
    }
    CHECK(wait_prompt());
  }
  type_text("a:install\n");
  CHECK(wait_for("Welcome to Testing!"));
  key('\n');
  CHECK(wait_for("It is already on the hard drive."));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Are you sure?"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("It is removed."));
  key('\n');
  CHECK(wait_prompt());
  CHECK(!exists(2, name));
  CHECK(exists(2, data) == !dos); /* A document stays */
  CHECK(same_system(desk_hard, p08.drives[2].data, P08_HARD_SIZE));
  CHECK(no_damage());
}

/*---------------------------------- Debugger --------------------------------*/

static void test_debugger(P08_Model model) {
  FS08 fs = new_drive(template_text("Templates/Window.A08"));
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  change_program(F(5));
  CHECK(running("Programs/Studio08/Debugger.G08") && windows() == 1);
  for (int i = 0; i < 4; i++) { /* Until it waits for an event */
    P08_press_key(&p08, F(i % 2 ? 7 : 8));
    frames(20);
    settle();
  }
  P08_press_key(&p08, F(9));
  frames(300); /* The app waits, but not in the system */
  CHECK(!running("Programs/Studio08/Debugger.G08"));
  click(14 * 8, 118); /* Its button */
  frames(100);
  P08_set_mods(&p08, 6); /* Control and Alt */
  frames(60);
  P08_set_mods(&p08, 0);
  frames(60);
  settle();
  CHECK(running("Programs/Studio08/Debugger.G08"));
  press(F(5)); /* Restart */
  frames(60);
  settle();
  CHECK(running("Programs/Studio08/Debugger.G08"));
  P08_press_key(&p08, 0x1B);
  frames(100);
  CHECK(in_studio());
  CHECK(open_name("Test.A08"));
  CHECK(no_damage());
}

/*------------------------------------ Help ----------------------------------*/

/* The examples of the first tutorial are copied to Studio one by one, that is a
   complete app */
static void test_help(P08_Model model) {
  uint16_t topic = ADDRESS(studio08_help, topic);
  uint16_t top = ADDRESS(studio08_help, top);
  static char tutorial[20000];
  int length = 0, blocks = 0;
  bool inside = false;
  const char *text = template_text("Help/Manual/Tutorial 1.H08");
  for (const char *line = text; *line; line = strchr(line, '\n') + 1) {
    if (*line == '|') {
      length += sprintf(tutorial + length, "%.*s",
                        (int)(strchr(line, '\n') - line), line + 1);
    }
    blocks += *line == '|' && !inside;
    inside = *line == '|';
  }

  /* The first start: the help opens without a file */
  new_drive(NULL);
  start_studio(model, NULL);
  change_program(F(1));
  CHECK(running("Programs/Studio08/Help.G08"));
  CHECK(strcmp((char *)ram(topic), "Contents") == 0);
  P08_press_key(&p08, 0x1B);
  frames(60);
  CHECK(in_studio());
  CHECK(open_name(""));

  FS08 fs = new_drive("  LDI X, 5\n");
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  change_program(F(1));
  CHECK(running("Programs/Studio08/Help.G08"));
  CHECK(strcmp((char *)ram(topic), "Instructions") == 0);
  P08_press_key(&p08, 0x1B);
  frames(60);
  CHECK(in_studio());
  press('A' - 0x40);
  press('X' - 0x40);

  for (int i = 0; i < blocks; i++) {
    change_program(F(1));
    CHECK(running("Programs/Studio08/Help.G08"));
    menu(1, 0);
    write_name("tutorial 1");
    CHECK(strcmp((char *)ram(topic), "Tutorial 1") == 0);
    int number = 0, line_number = 0;
    inside = false;
    for (const char *line = text; *line; line = strchr(line, '\n') + 1) {
      number += *line == '|' && !inside;
      inside = *line == '|';
      if (number == i + 1) {
        break;
      }
      line_number++;
    }
    /* The top of the window has to be after the example before this */
    for (int j = 0; j < 80 && *ram(top) + 3 <= line_number; j++) {
      press(P08_KEY_DOWN);
    }
    menu(1, 0); /* Going somewhere else and back does not change it */
    write_name("DRAW_FILL");
    CHECK(strcmp((char *)ram(topic), "Drawing") == 0);
    press('\b');
    CHECK(strcmp((char *)ram(topic), "Tutorial 1") == 0);
    menu(0, 2);
    CHECK(asking());
    press('\n');
    P08_press_key(&p08, 0x1B);
    frames(60);
    CHECK(in_studio());
    press('V' - 0x40);
  }
  press('S' - 0x40);
  size_t size = read_source(after);
  while (size && after[size - 1] == '\n') {
    after[--size] = '\0';
  }
  while (length && tutorial[length - 1] == '\n') {
    tutorial[--length] = '\0';
  }
  if (strcmp(after, tutorial) != 0) {
    CHECK(!"The tutorial is different");
    printf("[%s]\n", after);
  }
  change_program(F(9));
  CHECK(!running("Programs/Studio08/Builder.G08") && windows() == 1 &&
        !asking());
  CHECK(no_damage());
}

static int word_at(int address) {
  return *ram(address) << 8 | *ram(address + 1);
}

/* The labels of the program in the viewer: how many there are, or 0 if
   something is wrong. The same ones are read from Debug.N08 here. */
static int viewer_labels(int part, bool parts) {
  static uint8_t debug[100000];
  int size = read_file("Desk08/Studio/Debug.N08", (char *)debug, sizeof(debug));
  int place = 512 * (1 + (debug[35] + 7) / 8) + 256 * debug[34], count = 0;
  int shown = word_at(ADDRESS(viewer, label_count));
  int labels = ADDRESS(viewer, labels), last = 0;
  long sum = 0, found = 0;
  while (place < size && debug[place + 3]) {
    int address = debug[place] << 8 | debug[place + 1], kind = debug[place + 2];
    bool inside = address >= 0x5400 && address < 0x6400 && parts;
    if ((kind & 1) && address >= 0x5200 && address <= 0xA0FF &&
        kind >> 4 == (inside ? part : 0)) {
      count++;
      sum +=
          address + place - 512 * (1 + (debug[35] + 7) / 8) - 256 * debug[34];
    }
    place += 4 + debug[place + 3];
  }
  for (int i = 0; i < shown; i++) {
    int address = word_at(labels + 4 * i);
    found += address + word_at(labels + 4 * i + 2) - 3;
    if (address < last) {
      return 0;
    }
    last = address;
  }
  if (shown != count || found != sum) {
    printf("  %d labels instead of %d\n", shown, count);
    return 0;
  }
  return shown;
}

/* Going down in the instructions and back shows the same ones */
static bool same_way(int steps) {
  static int places[400];
  for (int i = 0; i < steps; i++) {
    places[i] = word_at(ADDRESS(viewer, top_at));
    if (i && places[i] <= places[i - 1]) {
      return false;
    }
    P08_press_key(&p08, P08_KEY_PAGE_DOWN);
    settle();
  }
  int rows = 0;
  for (int i = steps - 1; i >= 0; i--) {
    P08_press_key(&p08, P08_KEY_PAGE_UP);
    settle();
    rows += word_at(ADDRESS(viewer, top_at)) == places[i];
  }
  return rows >= steps - 1; /* Data can look like other instructions */
}

/* The names, the instructions and the bytes of the last program */
static void test_viewer(P08_Model model) {
  start_tool(model, "Templates/Files.A08");
  change_program(F(8));
  back_to_studio();
  open_tool(VIEWER);
  CHECK(viewer_labels(0, false) > 10);
  int biggest = ADDRESS(viewer, biggest);
  int count = *ram(ADDRESS(viewer, biggest_count)), last = 0xFFFF;
  for (int i = 0; i < count; i++) {
    int number = word_at(biggest + 2 * i), size;
    int next = ADDRESS(viewer, labels) + 4 * number + 4;
    if (number + 1 < word_at(ADDRESS(viewer, label_count))) {
      size = word_at(next) - word_at(next - 4);
    } else {
      size = word_at(ADDRESS(viewer, last_used)) - word_at(next - 4);
    }
    CHECK(size > 0 && size <= last);
    last = size;
  }
  menu(1, 1);
  press(P08_KEY_DOWN);
  int address = word_at(ADDRESS(viewer, labels) + 4);
  press('\n'); /* Its instructions */
  CHECK(*ram(ADDRESS(viewer, view)) == 2);
  CHECK(word_at(ADDRESS(viewer, top_at)) == address);
  press('\b');
  CHECK(*ram(ADDRESS(viewer, view)) == 1);
  press('G' - 0x40);
  answer("document_folder");
  int folder_at = word_at(ADDRESS(viewer, top_at));
  CHECK(folder_at > 0x5240);
  press('G' - 0x40);
  answer("$5260");
  CHECK(word_at(ADDRESS(viewer, top_at)) == 0x5260);
  press('G' - 0x40);
  answer("nothing");
  CHECK(asking());
  press('\n');
  press('\b');
  CHECK(word_at(ADDRESS(viewer, top_at)) == folder_at);
  menu(1, 2);
  press(P08_KEY_HOME);
  CHECK(same_way(5));
  menu(1, 3);
  press(P08_KEY_HOME);
  CHECK(same_way(3));
  menu(0, 0); /* Without a file */
  press(0x1B);
  menu(0, 1);
  frames(100);
  CHECK(in_studio());
  CHECK(no_damage());
}

/* Runs Checker over the open project, and compares how much it has found */
static void check_project(const char *main_file, int wanted) {
  char list[1024];
  CHECK(open_name(main_file));
  menu_start(3, 3);
  if (wanted == 0) {
    for (int i = 0; i < 6000 && !asking() && windows() != 2; i++) {
      frames(1);
    }
    settle();
    if (!asking()) {
      read_file("Desk08/Studio/Results.W08", list, sizeof(list));
      printf("  %s %d: %s\n", list + 515, (uint8_t)list[513], list + 557);
    }
    CHECK(asking());
    return;
  }
  CHECK(wait_windows(2));
  size_t size = read_file("Desk08/Studio/Results.W08", list, sizeof(list));
  CHECK(size == 512 + 128 * (size_t)wanted);
  for (size_t i = 512; i < size && size != 512 + 128 * (size_t)wanted;
       i += 128) {
    printf("  %s %d: %s\n", list + i + 3, (uint8_t)list[i + 1], list + i + 45);
  }
}

/* What users start from has none of the typical mistakes. Tutorial 6 has two.
 */
static void test_checked_texts(P08_Model model) {
  static const char *const names[] = {"Window", "Files", "Document", "Parts",
                                      "Game",   "DOS",   "Empty"};
  new_drive(NULL);
  start_studio(model, NULL);
  for (int i = 0; i < 7; i++) {
    char file[32];
    snprintf(file, sizeof(file), "%s.A08", names[i]);
    new_project(i, names[i]);
    check_project(file, 0);
    press('\n');
  }
  FS08 fs = new_drive(NULL);
  set_session(&fs, "Tasks", "Tasks.A08");
  start_studio(model, NULL);
  check_project("Tasks.A08", 0);

  static char source[20000];
  strcpy(source, template_text("Templates/Empty.A08"));
  char *end = strstr(source, "APP_BEGIN\n") + 10;
  const char *text = template_text("Help/Manual/Tutorial 6.H08");
  while (*text) {
    size_t length = strcspn(text, "\n");
    if (*text == '|') {
      memcpy(end, text + 1, length);
      end += length;
    }
    text += length + (text[length] != 0);
  }
  *end = 0;
  fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  check_project("Test.A08", 2);
  CHECK(no_damage());
}

/* The example with parts: it is built and used, then the viewer and the
   profiler look at it */
static void test_tasks(P08_Model model) {
  FS08 fs = new_drive(NULL);
  set_session(&fs, "Tasks", "Tasks.A08");
  start_studio(model, NULL);

  /* The document is on the disk on model 1. A full list of names and a long
     line must not change where: the file has to stay the same. */
  static char old[60000], now[60000];
  size_t size = read_file("Desk08/Projects/Tasks/Tasks.A08", old, 60000);
  press('T' - 0x40);
  answer("draw_task");
  P08_press_key(&p08, P08_KEY_END);
  press('\n');
  type_text("  INT WI");
  press(F(2));
  settle();
  CHECK(windows() == 2);
  press(0x1B);
  press('\n');
  for (int i = 0; i < 230; i++) {
    type_text(";");
  }
  press(P08_KEY_UP);
  press(P08_KEY_DOWN);
  type_text(";");
  for (int i = 0; i < 40; i++) {
    press('Z' - 0x40);
  }
  press('S' - 0x40);
  CHECK(read_file("Desk08/Projects/Tasks/Tasks.A08", now, 60000) == size &&
        memcmp(old, now, size) == 0);
  CHECK(no_damage());
  change_program(F(9));
  CHECK(!running("Programs/Studio08/Builder.G08") && windows() == 1);
  static const char *const names[] = {"Water the plants", "Buy milk", "Sleep"};
  for (int i = 0; i < 3; i++) {
    press('A' - 0x40);
    answer(names[i]);
  }
  press(' ');
  press('U' - 0x40);
  press(P08_KEY_UP);
  press(' ');
  press('\n');
  write_name(" now");
  press('S' - 0x40);
  write_name("Week");
  CHECK(text_is("Desk08/Projects/Tasks/Week.T08",
                "[x] Water the plants now\n[x] Sleep\n[ ] Buy milk\n"));
  menu(0, 4); /* Print */
  menu(1, 6); /* Delete all done */
  press(P08_KEY_DELETE);
  press('S' - 0x40);
  CHECK(text_is("Desk08/Projects/Tasks/Week.T08", ""));
  menu_start(0, 5);
  frames(60);
  CHECK(in_studio());

  open_tool(VIEWER);
  for (int part = 0; part < 3; part++) {
    CHECK(viewer_labels(part, true) > 90);
    P08_press_key(&p08, F(4));
    settle();
  }
  CHECK(*ram(ADDRESS(viewer, part)) == 0);
  press('G' - 0x40);
  answer("delete_done");
  CHECK(word_at(ADDRESS(viewer, top_at)) >= 0x5400);
  menu(0, 1);
  frames(100);
  CHECK(in_studio());

  open_tool(PROFILER);
  change_program(F(9));
  for (int i = 0; i < 20; i++) {
    press('A' - 0x40);
    answer("Something");
  }
  menu(1, 6);
  menu(0, 5);
  CHECK(asking());
  change_program('\n');
  CHECK(running(tools[PROFILER]));
  CHECK(word_at(ADDRESS(profiler, sample_count)) > 100);
  menu(0, 1);
  frames(100);
  CHECK(in_studio());
  CHECK(no_damage());
}

/* A program with known times: long_one needs three times as much as short_one,
   and fills only uses a service */
static void test_profiler(P08_Model model) {
  static const char source[] = ".INC \"desk08.A08\"\n"
                               "  APP 0, APP_NO_FILES\n"
                               "  APP_BEGIN\n"
                               "  LDI X, 90\n"
                               "  CALL long_one\n"
                               "  LDI X, 90\n"
                               "  CALL short_one\n"
                               "  CALL fills\n"
                               "  INT WAIT_EVENT\n"
                               "  RTS\n"
                               "long_one:\n"
                               "  CALL turns\n"
                               "  CALL turns\n"
                               "  NOP\n"
                               "@next:\n"
                               "  LDI Y, 0\n"
                               "@inside:\n"
                               "  SUI Y, 1\n"
                               "  IFNZ Y, @inside\n"
                               "  SUI X, 1\n"
                               "  IFNZ X, @next\n"
                               "turns:\n"
                               "  RTS\n"
                               "short_one:\n"
                               "  LDI Y, 86\n"
                               "@inside:\n"
                               "  SUI Y, 1\n"
                               "  IFNZ Y, @inside\n"
                               "  SUI X, 1\n"
                               "  IFNZ X, short_one\n"
                               "  RTS\n"
                               "fills:\n"
                               "  LDI Z, 20\n"
                               "@next:\n"
                               "  PSH Z\n"
                               "  BOX 5, 50, 20, 100\n"
                               "  LDI X, FILL_GREY\n"
                               "  INT DRAW_FILL\n"
                               "  POP Z\n"
                               "  SUI Z, 1\n"
                               "  IFNZ Z, @next\n"
                               "  RTS\n";
  FS08 fs = new_drive(source);
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  change_program(F(8));
  back_to_studio();
  open_tool(PROFILER);
  change_program(F(9));
  CHECK(!running(tools[PROFILER]));
  frames(600);
  change_program(' ');
  CHECK(running(tools[PROFILER]));
  /* Samples of long_one, short_one, and the service: DRAW_FILL is $32 */
  int biggest = ADDRESS(profiler, biggest), counts = ADDRESS(profiler, counts);
  int samples = word_at(ADDRESS(profiler, sample_count));
  int own = word_at(ADDRESS(profiler, own_count));
  CHECK(samples > 60 && *ram(ADDRESS(profiler, biggest_count)) >= 3);
  menu(1, 1);
  CHECK(*ram(ADDRESS(profiler, biggest_count)) >= 2);
  int first = word_at(counts + 2 * word_at(biggest));
  int second = word_at(counts + 2 * word_at(biggest + 2));
  CHECK(first * 10 > second * 20 && first * 10 < second * 40);
  CHECK(first + second >= own - 4);
  menu(1, 2);
  CHECK(word_at(biggest) == 0x32);
  CHECK(word_at(counts + 2 * 0x32) >= samples - own - 4);
  P08_press_key(&p08, F(9)); /* Again */
  frames(700);
  change_program(' ');
  CHECK(running(tools[PROFILER]));
  CHECK(abs(word_at(ADDRESS(profiler, sample_count)) - samples) < 10);
  menu(0, 1);
  frames(100);
  CHECK(in_studio());
  CHECK(no_damage());
}

/*----------------------------------- Main -----------------------------------*/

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
  at.name = ADDRESS(studio, name);
  make_hard_drives();
  switch (atoi(argv[3])) {
  case 1:
    test_setup(model);
    break;
  case 2:
    test_editor(model, 800);
    test_mouse(model);
    test_errors(model);
    break;
  case 3:
    test_builder(model);
    break;
  case 4:
    test_templates(model);
    test_debugger(model);
    break;
  case 5:
    test_designer(model);
    test_all_controls(model);
    test_icons(model);
    test_sounds(model);
    test_tunes(model);
    break;
  case 6:
    test_maker(model, false);
    test_maker(model, true);
    break;
  case 7:
    test_help(model);
    break;
  case 8:
    test_big_programs(model);
    break;
  case 9:
    test_system_programs(model);
    break;
  case 11:
    test_project(model);
    break;
  case 12:
    test_many_files(model);
    break;
  case 13:
    test_names(model);
    break;
  case 14:
    test_checker(model);
    break;
  case 15:
    test_debugging(model, false);
    test_debugger_lists(model);
    break;
  case 16:
    test_debugging(model, true);
    test_dos_program(model);
    break;
  case 17:
    test_viewer(model);
    test_profiler(model);
    break;
  case 18:
    test_tasks(model);
    break;
  case 19:
    test_checked_texts(model);
    break;
  default:
    test_itself(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
