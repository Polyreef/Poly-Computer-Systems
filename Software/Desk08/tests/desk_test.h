/* Desk08 in the tests: starts it, uses it like a person, and looks at its memory
   and disks. For test_system.c and test_more.c. */
#ifndef DESK_TEST_H
#define DESK_TEST_H

#pragma GCC diagnostic ignored "-Wunused-function"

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

static void type(const char *text) {
  for (; *text; text++) {
    P08_press_key(&p08, *text);
    frames(2);
  }
}

/* Writes a command to an empty screen, and waits until it ends */
static bool run(const char *command) {
  type("cls\n");
  frames(4);
  wait_prompt();
  type(command);
  type("\n");
  frames(4);
  return wait_prompt();
}

#define RUN(command) CHECK(run(command))
#define SHOWS(command, text) CHECK(run(command) && on_screen(text))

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
  uint16_t help_text, app_count, shown_count, group_names, selected, pane;
  uint16_t shown, length, cursor, gap, mark, menu_system, menu_item, ask_text;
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

static int word(uint16_t addr) { return ram(addr)[0] << 8 | ram(addr)[1]; }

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

static void press(uint8_t key) {
  P08_press_key(&p08, key);
  settle();
}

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

static void click(int x, int y) {
  for (int i = 0; i < 9; i++) {
    P08_set_mouse(&p08, x, y, i / 3 == 1);
    frames(1);
  }
}

static bool asking(void) { return modal(); }
static int windows(void) { return *ram(at.window_count); }
static int apps(void) { return *ram(at.app_count); }
static const char *app_name(int i) { return (char *)ram(0x7000 + i * 32); }

static void quit_to_dos(void) { /* From the desktop */
  P08_press_key(&p08, P08_KEY_F1 + 9);
  frames(10);
  for (int i = 0; i < 4; i++) {
    P08_press_key(&p08, P08_KEY_DOWN);
    frames(10);
  }
  P08_press_key(&p08, '\n');
  frames(60);
  CHECK(wait_prompt());
}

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

/* The hard drive of the tests: DOS, then the files of the user */
static uint8_t dos_hard[P08_HARD_SIZE];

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

static void add(FS08 *fs, const char *path, const char *file) {
  static uint8_t data[40000];
  size_t size = load(file, data, sizeof(data));
  if (FS08_write(fs, path, data, size) != FS08_OK) {
    printf("Cannot add %s\n", path);
    exit(1);
  }
}

static void make_hard_drive(void) {
  FS08 fs;
  static uint8_t boot[8192];
  FS08_format(dos_hard, sizeof(dos_hard), "Hard drive");
  FS08_open(&fs, dos_hard, sizeof(dos_hard));
  FS08_install_boot(&fs, boot, load("Programs/DOS08/Boot.O08", boot, sizeof(boot)));
  FS08_create_folder(&fs, "DOS");
  add(&fs, "DOS/Command.E08", "Programs/DOS08/Command.E08");
  add(&fs, "DOS/Edit.E08", "Programs/DOS08/Edit.E08");
  add(&fs, "Mine.R08", "Release/AUTO.R08");
}

static bool text_is(int drive, const char *path, const char *text) {
  static char data[100000];
  FS08 fs = disk(drive);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.size != strlen(text)) {
    return false;
  }
  FS08_read(&fs, &file, (uint8_t *)data);
  return memcmp(data, text, file.size) == 0;
}

static void key(uint8_t code) {
  P08_press_key(&p08, code);
  frames(12);
}

/* The rest of the installation, after the question about starting */
static void finish_setup(bool with_computer) {
  CHECK(wait_for("start Desk08 with the computer?"));
  if (with_computer) {
    key(P08_KEY_DOWN);
  }
  key('\n');
  CHECK(wait_for("Setup is ready to install"));
  frames(60);
  CHECK(on_screen("with the computer") == with_computer);
  key('\n');
  CHECK(wait_for("Desk08 is installed."));
}

static void start_desk08(P08_Model model, const uint8_t *drive) {
  start(model, drive, NULL);
  type("desk08\n");
  frames(100);
  CHECK(desktop());
}

static void find_addresses(void) {
  at.wait_event = ADDRESS(desk08_kernel, wait_event);
  at.wait_end = ADDRESS(desk08_kernel, window_hit);
  at.pointer_busy = ADDRESS(desk08_kernel, pointer_busy);
  at.window_count = ADDRESS(desk08_kernel, window_count);
  at.window_list = ADDRESS(desk08_kernel, window_list);
  at.help_text = ADDRESS(desk08_help, text);
  at.app_count = ADDRESS(desktop, app_count);
  at.shown_count = ADDRESS(desktop, shown_count);
  at.group_names = ADDRESS(desktop, group_names);
  at.pane = ADDRESS(files, pane);
  at.shown = ADDRESS(calculator, shown);
  at.length = ADDRESS(notepad, length);
  at.cursor = ADDRESS(notepad, cursor);
  at.gap = ADDRESS(notepad, gap);
  at.mark = ADDRESS(notepad, mark);
  at.menu_system = ADDRESS(desk08_kernel, menu_system);
  at.ask_text = ADDRESS(desk08_kernel, ask_text);
  at.menu_item = ADDRESS(desk08_kernel, menu_item);
}

static void copy_folder(FS08 *from, FS08 *to, const char *path) {
  static uint8_t data[100000];
  FS08_Entry folder, file;
  FS08_create_folder(to, path);
  FS08_find(from, path, &folder);
  uint32_t position = 0;
  while (FS08_next(from, &folder, &position, &file)) {
    char name[80];
    if (strcmp(file.name, "..") == 0) {
      continue;
    }
    snprintf(name, sizeof(name), "%s/%s", path, file.name);
    if (file.type == FS08_FOLDER) {
      copy_folder(from, to, name);
    } else {
      FS08_read(from, &file, data);
      FS08_write(to, name, data, file.size);
    }
  }
}

/* The same as after a complete installation */
static void make_full(uint8_t *drive) {
  static uint8_t floppy[P08_DISK_SIZE];
  FS08 from, to;
  memcpy(drive, dos_hard, sizeof(dos_hard));
  load("Release/Disks/Desk08.K08", floppy, sizeof(floppy));
  FS08_open(&from, floppy, sizeof(floppy));
  FS08_open(&to, drive, P08_HARD_SIZE);
  copy_folder(&from, &to, "Desk08");
}

#endif
