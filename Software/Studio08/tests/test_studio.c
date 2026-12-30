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
  printf("  %s:\n[%.1500s]\n  instead of:\n[%.1500s]\n", path, data, text);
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

  /* The first two lines are marked and copied, then they are put above the
     second one */
  press('S' - 0x40);
  for (int i = 0; i < 100; i++) {
    press(P08_KEY_UP);
  }
  press(P08_KEY_HOME);
  P08_set_mods(&p08, 1);
  press(P08_KEY_DOWN);
  P08_set_mods(&p08, 0);
  press('C' - 0x40);
  press(P08_KEY_HOME);
  press('V' - 0x40);
  press('S' - 0x40);
  CHECK(!asking());
  static char copied[MAX_TEXT * 2];
  int first = strchr(text, '\n') + 1 - text;
  int both = strchr(text + first, '\n') + 1 - text;
  snprintf(copied, sizeof(copied), "%.*s%.*s%s", first, text, both, text,
           text + first);
  CHECK(text_is(PROJECT "Test.A08", copied));
  CHECK(no_damage());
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

/* An app that needs more files from this repository */
static void build_app(P08_Model model, const char *name, const char *file,
                      const char *const *more) {
  static char source[60000];
  char path[1200];
  FS08 fs = new_drive("");
  FS08_delete(&fs, PROJECT "Test.A08");
  for (int i = -1; i < 0 || more[i]; i++) {
    const char *from = i < 0 ? name : more[i];
    snprintf(path, sizeof(path), "%s/../Software/%s", folder, from);
    FILE *input = fopen(path, "rb");
    if (!input) {
      printf("Cannot open %s\n", path);
      exit(1);
    }
    size_t size = fread(source, 1, sizeof(source), input);
    fclose(input);
    snprintf(path, sizeof(path), PROJECT "%s",
             i < 0 ? "Test.A08" : strrchr(from, '/') + 1);
    write_file(&fs, path, source, size);
  }
  set_session(&fs, "Test", "Test.A08");
  start_studio(model, NULL);
  P08_press_key(&p08, F(8));
  frames(model == P08_MODEL_1 ? 6000 : 100); /* It is slow, but it gets there */
  settle();
  CHECK(running("Programs/Studio08/Builder.G08"));
  CHECK(same_program(PROJECT "Test.G08", file));
}

static void test_builder(P08_Model model) {
  static const char *const files[] = {
      "Library/Desk08/rundos.A08", "Library/Setup/startup.A08",
      "Desk08/System/shell.A08", "Desk08/System/documents.A08", NULL};
  static const char *const desktop[] = {
      "Desk08/System/shell.A08",         "Desk08/System/documents.A08",
      "Desk08/Apps/Desktop/events.A08",  "Desk08/Apps/Desktop/items.A08",
      "Desk08/Apps/Desktop/drawing.A08", "Desk08/Apps/Desktop/apps.A08",
      "Desk08/Apps/Desktop/groups.A08",  NULL};
  static const char *const none[] = {NULL};
  build_project(model, "Snake", "Programs/Desk08/Snake.G08");
  build_project(model, "Calculator", "Programs/Desk08/Calculator.G08");
  build_app(model, "Desk08/Apps/Desktop/desktop.A08",
            "Tests/Desktop.G08", desktop);
  build_app(model, "Desk08/Apps/settings.A08", "Tests/Settings.G08",
            files);
  build_app(model, "Desk08/Apps/demo.A08", "Programs/Desk08/Demo.G08", none);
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
  CHECK(running("Programs/Studio08/Builder.G08"));
  CHECK(!exists(2, PROJECT "Test.G08"));

  /* The third error, in line 7 */
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  P08_press_key(&p08, '\n');
  frames(60);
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
  menu(0, 4);
  for (int i = 0; i < template; i++) {
    press('\t');
  }
  press('\n');
  write_name(name);
  CHECK(in_studio());
}

static void test_templates(P08_Model model) {
  static const char *const names[] = {"One", "Two", "Three", "Four", "Five"};
  char path[64], file[32];
  new_drive(NULL);
  start_studio(model, NULL);
  for (int i = 0; i < 5; i++) {
    new_project(i, names[i]);
    snprintf(file, sizeof(file), "%s.A08", names[i]);
    CHECK(open_name(file));
    snprintf(path, sizeof(path), "Desk08/Projects/%s/%s.%s", names[i], names[i],
             i == 3 ? "E08" : "G08");
    P08_press_key(&p08, F(9));
    if (i == 2) { /* The game never waits */
      for (int j = 0; j < 4000 && !exists(2, path); j++) {
        frames(1);
      }
      frames(400);
      CHECK(windows() == 1 && !running("Programs/Studio08/Builder.G08"));
      click(7 * 8 + 4, 36);
    } else if (i == 3) { /* The one for DOS */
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
      if (i == 4) {
        press('\n');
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
  menu(0, 4);
  press('\n');
  write_name("One");
  CHECK(asking());
  press('\n');
  CHECK(in_studio());
}

/*----------------------------------- Tools ----------------------------------*/

enum { DESIGNER, ICONS, SOUNDS, MAKER };
static const char *const tools[] = {
    "Programs/Studio08/Designer.G08", "Programs/Studio08/Icon editor.G08",
    "Programs/Studio08/Sound editor.G08", "Programs/Studio08/Disk maker.G08"};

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
  CHECK(strstr(after, "  .DEF \"File\", 0\n    .DEF \"Quit\", MENU_KEY, 'Q', 0\n"));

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
  CHECK(strstr(after, "  .DEF \"File\", 0\n    .DEF \"Quit\", MENU_KEY, 'Q', 0\n  .DEF 0\n"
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

static void test_icons(P08_Model model) {
  start_tool(model, "Templates/Game.A08");
  open_tool(ICONS);
  menu(1, 1); /* Invert */
  press('S' - 0x40);
  read_source(after);
  CHECK(same_outside("  .DEF %", "  APP_BEGIN"));
  CHECK(strstr(after, "  .DEF %11111111, %11111111, %11111111\n"
                      "  .DEF %10000000, %00000000, %00000001\n"));
  menu(1, 1); /* And back */
  press('S' - 0x40);
  read_source(after);
  CHECK(strcmp(before, after) == 0);
  menu(2, 5);          /* The next one in the file is the ball */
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
  menu(2, 1); /* Coin, twice */
  menu(2, 1);
  press('S' - 0x40);
  press('S' - 0x40);
  read_source(after);
  CHECK(strstr(after, "\ncoin: SOUND "));
  CHECK(strstr(after, "\ncoin2: SOUND "));
  CHECK(strstr(after, "SOUND 880, WAVE_SQUARE, 10, 1, 8, 0\n"));
  CHECK(strstr(after, "WAVE_SAW, 10, 2, 20, -4\n"));
  CHECK(strstr(after, strstr(before, "picture:\n")));
  CHECK(strncmp(before, after, strstr(before, "sound_caught:") - before) == 0);
  close_tool();
  change_program(F(8));
  CHECK(exists(2, PROJECT "Test.G08"));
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
    test_icons(model);
    test_sounds(model);
    break;
  case 6:
    test_maker(model, false);
    test_maker(model, true);
    break;
  default:
    test_help(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
