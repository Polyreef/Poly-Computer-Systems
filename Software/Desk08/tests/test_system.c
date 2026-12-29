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
| FILE        | test_system.c                                                  |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Desk08: setup, desktop, calculator, notepad, programs of DOS |
- test
+-------------+---------------------------------------------------------------*/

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
  uint16_t app_count, selected, pane;
  uint16_t shown, length, cursor, gap;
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

static void menu(int number, int item) {
  P08_press_key(&p08, P08_KEY_F1 + 9);
  frames(10);
  int downs = number ? item : item + 1;
  for (int i = 0; i < number + downs; i++) {
    P08_press_key(&p08, i < number ? P08_KEY_RIGHT : P08_KEY_DOWN);
    frames(10);
  }
  press('\n');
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

static const char *const parts[] = {
    "Desk08/Desk08.E08",           "Desk08/System/Desktop.G08",
    "Desk08/Apps/Files.G08",       "Desk08/Apps/Settings.G08",
    "Desk08/Apps/Notepad.G08",     "Desk08/Apps/Paint.G08",
    "Desk08/Apps/Calculator.G08",  "Desk08/Documents/Welcome.T08",
    "Desk08/Documents/Picture.I08"};

/* Bits: which parts are there, and the same as on the floppy */
static int installed(void) {
  int result = 0;
  for (int i = 0; i < 9; i++) {
    result |= same(0, parts[i], 2, parts[i]) << i;
  }
  return result;
}

static void test_setup(P08_Model model) {
  /* DOS is missing */
  static uint8_t empty[P08_HARD_SIZE];
  static uint8_t floppy[P08_DISK_SIZE];
  FS08 fs;
  load("Release/Disks/DOS08.K08", floppy, sizeof(floppy));
  FS08_open(&fs, floppy, sizeof(floppy));
  FS08_delete(&fs, "Startup.B08");
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, floppy, sizeof(floppy), false);
  P08_insert_disk(&p08, 2, empty, sizeof(empty), false);
  insert(1, "Release/Disks/Desk08.K08");
  CHECK(wait_prompt());
  type("b:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 needs DOS08 1.0 on the hard drive."));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());

  /* The same with a DOS that does not have DOS_VERSION: as an unused service */
  start(model, dos_hard, "Release/Disks/Desk08.K08");
  memcpy(ram(0xFE00 + 0x1C * 2), ram(0xFE00 + 0x1D * 2), 2);
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("needs DOS08 1.0"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  type("cls\na:\\desk08\\desk08\n");
  CHECK(wait_for("Desk08 needs DOS08 1.0."));
  key(' ');
  CHECK(wait_prompt());

  /* An app does not run in DOS */
  SHOWS("a:\\desk08\\apps\\files", "This is an app for Desk08");

  /* Complete, then it is started */
  start(model, dos_hard, "Release/Disks/Desk08.K08");
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("How would you like to install"));
  key('\n');
  CHECK(memcmp(p08.drives[2].data, dos_hard, P08_HARD_SIZE) == 0);
  finish_setup(false);
  CHECK(installed() == 0x1FF && no_damage() && !exists(2, "Startup.B08"));
  CHECK(same(0, "Desk08/Desk08.E08", 2, "Desk08/Desk08.E08"));
  key('\n');
  frames(200);
  CHECK(desktop() && apps() == 5);
  quit_to_dos();
}

static void test_custom(P08_Model model) {
  /* Without Paint and the examples, Desk08 starts with the computer. The user
     has a Startup already. */
  static uint8_t with_startup[P08_HARD_SIZE];
  FS08 fs;
  memcpy(with_startup, dos_hard, sizeof(dos_hard));
  FS08_open(&fs, with_startup, sizeof(with_startup));
  FS08_write(&fs, "Startup.B08", (const uint8_t *)"ECHO Hello", 10);
  start(model, with_startup, "Release/Disks/Desk08.K08");
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("How would you like to install"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Which parts") && on_screen("[X]  Paint"));
  key(P08_KEY_DOWN);
  key(' ');
  CHECK(on_screen("[ ]  Paint"));
  key(P08_KEY_UP);
  key(P08_KEY_UP);
  key(' ');
  CHECK(on_screen("[ ]  Examples") && on_screen("[X]  Notepad"));
  key('\n');
  finish_setup(true);
  CHECK(installed() == 0x05F && no_damage());
  CHECK(text_is(2, "Startup.B08", "ECHO Hello\nDESK08\n"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());
  P08_eject_disk(&p08, 0);
  P08_power_cycle(&p08);
  frames(700);
  CHECK(desktop() && apps() == 4);

  /* Upgrade: an old file is replaced, the missing parts stay missing, the
     documents and other apps are kept */
  quit_to_dos();
  CHECK(wait_prompt());
  fs = disk(2);
  FS08_write(&fs, "Desk08/System/Desktop.G08", dos_hard, 3000);
  FS08_write(&fs, "Desk08/Documents/Letter.T08", (const uint8_t *)"Hello", 5);
  add(&fs, "Desk08/Apps/Snake.G08", "Programs/Desk08/Snake.G08");
  insert(0, "Release/Disks/Desk08.K08");
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 is already on the hard drive."));
  key('\n');
  finish_setup(false);
  CHECK(installed() == 0x05F && no_damage());
  CHECK(text_is(2, "Desk08/Documents/Letter.T08", "Hello"));
  CHECK(text_is(2, "Startup.B08", "ECHO Hello\n") &&
        exists(2, "Desk08/Apps/Snake.G08"));

  /* Removing it, the letter stays */
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 is already"));
  key(P08_KEY_UP);
  key('\n');
  CHECK(wait_for("Setup will remove Desk08"));
  key('\n'); /* No */
  CHECK(wait_for("Desk08 is already") && exists(2, "Desk08/Desk08.E08"));
  key(P08_KEY_UP);
  key('\n');
  CHECK(wait_for("Setup will remove Desk08"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Desk08 is removed.") && wait_for("Your files are still"));
  CHECK(!exists(2, "Desk08/Desk08.E08") && !exists(2, "Desk08/Apps") &&
        !exists(2, "Desk08/System") && exists(2, "Desk08/Documents/Letter.T08"));
  CHECK(exists(2, "Mine.R08") && exists(2, "DOS/Command.E08") && no_damage());
  key('\n');
  CHECK(wait_prompt());

  /* The hard drive is full */
  fs = disk(2);
  static uint8_t filler[P08_HARD_SIZE];
  FS08_write(&fs, "Filler.W08", filler, FS08_free_space(&fs) - 40000);
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("How would you like to install"));
  key('\n');
  CHECK(wait_for("start Desk08 with the computer?"));
  key('\n');
  CHECK(wait_for("There is not enough space"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && !exists(2, "Desk08/Desk08.E08") && no_damage());
}

/* The power goes out during an upgrade */
static void test_power(P08_Model model, const uint8_t *drive) {
  static P08 before;
  static uint8_t after[P08_HARD_SIZE];
  start(model, drive, "Release/Disks/Desk08.K08");
  FS08 fs = disk(2);
  FS08_write(&fs, "Desk08/Documents/Letter.T08", (const uint8_t *)"Hello", 5);
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 is already"));
  key('\n');
  CHECK(wait_for("start Desk08 with the computer?"));
  key('\n');
  CHECK(wait_for("Setup is ready to install"));
  before = p08;
  P08_press_key(&p08, '\n');
  int length = 0;
  for (; !on_screen("Desk08 is installed.") && length < 3000; length++) {
    frames(1);
  }
  int bad = 0;
  for (int i = 0; i < 25; i++) {
    p08 = before;
    P08_press_key(&p08, '\n');
    frames(rand() % length);
    fs = disk(2);
    bad += !text_is(2, "Desk08/Documents/Letter.T08", "Hello") ||
           !exists(2, "DOS/Command.E08");
    memcpy(after, p08.drives[2].data, sizeof(after));
    if (i % 6 == 0) { /* Setup can be started again */
      start(model, after, "Release/Disks/Desk08.K08");
      type("a:install\n");
      CHECK(wait_for("Welcome to Desk08!"));
      key('\n');
      CHECK(wait_for("Desk08 is already"));
      key('\n');
      finish_setup(false);
      CHECK(installed() == 0x1FF);
    }
  }
  CHECK(bad == 0);
}

/*---------------------------------- Desktop ---------------------------------*/

static void start_desk08(P08_Model model, const uint8_t *drive) {
  start(model, drive, NULL);
  type("desk08\n");
  frames(100);
  CHECK(desktop());
}

static void test_desktop(P08_Model model, const uint8_t *drive) {
  static uint8_t before[16000];
  start_desk08(model, drive);
  uint8_t *vram = model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  size_t size = model == P08_MODEL_2 ? 16000 : 8000;
  memcpy(before, vram, size);

  /* The keys stay on the icons */
  static const uint8_t keys[] = {P08_KEY_LEFT, P08_KEY_RIGHT, P08_KEY_UP,
                                 P08_KEY_DOWN};
  for (int i = 0; i < 60; i++) {
    press(keys[rand() % 4]);
    CHECK(*ram(0xF7F2) < 5);
  }
  while (*ram(0xF7F2)) {
    press(P08_KEY_LEFT);
  }
  CHECK(memcmp(before, vram, size) == 0);

  /* About, a menu over the icons, a question over them */
  menu(0, 0);
  CHECK(asking());
  press('\n');
  CHECK(!asking() && memcmp(before, vram, size) == 0);

  /* A click selects, a double click opens: Paint is the third one */
  click(12 * 8 * 2 + 40, 25);
  settle();
  CHECK(*ram(0xF7F2) == 2 && windows() == 0);
  frames(300);
  click(12 * 8 * 2 + 40, 25);
  click(12 * 8 * 2 + 40, 25);
  P08_set_mouse(&p08, 319, 199, 0);
  frames(100);
  settle();
  CHECK(windows() == 1);
  menu(0, 4);
  frames(60);
  CHECK(desktop() && *ram(0xF7F2) == 2);

  /* A drive that is empty, then one with a disk */
  click(36 * 8 + 5, 25);
  click(36 * 8 + 5, 25);
  frames(100);
  settle();
  CHECK(asking());
  press('\n');
  CHECK(windows() == 1 && *ram(at.pane) == 0x7A); /* C instead of it */
  menu(0, 1);
  frames(60);
  CHECK(desktop());

  /* A document of the examples is opened from Files, then Files comes back */
  P08_press_key(&p08, 'c');
  frames(100);
  settle();
  CHECK(windows() == 1);
  CHECK(select_name("Desk08"));
  press('\n');
  CHECK(strcmp((char *)ram(0x7A10), "C: Desk08") == 0);
  CHECK(select_name("Documents"));
  press('\n');
  CHECK(strcmp((char *)ram(0x7A10), "C: Documents") == 0);
  CHECK(select_name("Picture.I08"));
  P08_press_key(&p08, '\n');
  frames(120);
  settle();
  CHECK(!asking() && ram(0x6FFE)[0] == 32 && ram(0x6FFE)[1] == 160);
  menu(0, 4);
  frames(120);
  settle();
  CHECK(windows() == 1 && strcmp((char *)ram(0x7A10), "C: Documents") == 0);

  /* An app that is not an app */
  menu(0, 1);
  frames(60);
  CHECK(desktop());
  FS08 fs = disk(2);
  FS08_write(&fs, "Desk08/Apps/Bad.G08", dos_hard, 100);
  add(&fs, "Desk08/Apps/Big.G08", "Programs/Desk08/Calculator.G08");
  FS08_Entry big;
  FS08_find(&fs, "Desk08/Apps/Big.G08", &big);
  static uint8_t data[40000];
  FS08_read(&fs, &big, data);
  data[2] = 16; /* It needs a model 2 */
  FS08_write(&fs, "Desk08/Apps/Big.G08", data, big.size);
  data[1] = 0x20; /* For another major version of Desk08 */
  data[2] = 0;
  FS08_write(&fs, "Desk08/Apps/Old.G08", data, big.size);
  menu(0, 2);
  CHECK(desktop() && apps() == 8);
  CHECK(open_app("Old.G08") && asking());
  press('\n');
  CHECK(desktop());
  CHECK(open_app("Bad.G08") && asking());
  press('\n');
  CHECK(desktop());
  CHECK(open_app("Big.G08") && asking() == (model == P08_MODEL_1));
  P08_press_key(&p08, model == P08_MODEL_1 ? '\n' : P08_KEY_F1 + 9);
  frames(60);
  press(P08_KEY_ESCAPE);

  /* More apps than what fits on a page */
  start_desk08(model, drive);
  fs = disk(2);
  for (int i = 0; i < 30; i++) {
    char name[40];
    snprintf(name, sizeof(name), "Desk08/Apps/Number %d.G08", i);
    add(&fs, name, "Programs/Desk08/Demo.G08");
  }
  menu(0, 2);
  CHECK(apps() == 35 && *ram(0xF7F1) == 0);
  menu(0, 1);
  CHECK(*ram(0xF7F1) == 15 && *ram(0xF7F2) == 15);
  press(P08_KEY_PAGE_DOWN);
  CHECK(*ram(0xF7F1) == 30);
  CHECK(open_app("Number 29.G08"));
  press(P08_KEY_PAGE_DOWN);
  P08_power_cycle(&p08);
  CHECK(wait_prompt());
}

/* A DOS program from Files, and back */
static void test_dos_programs(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  insert(0, "Release/Disks/Desk08 apps.K08");
  P08_press_key(&p08, 'a');
  frames(100);
  settle();
  CHECK(strcmp((char *)ram(0x7C00), "Install.E08") == 0);
  P08_press_key(&p08, '\n');
  CHECK(wait_for("Install more files for Desk08 on drive C? (Y/N)"));
  type("y");
  CHECK(wait_for("Press a key to continue"));
  type(" ");
  frames(200);
  CHECK(desktop() && apps() == 7 && no_damage());
  CHECK(open_app("Snake.G08"));
  press(P08_KEY_ESCAPE);
  frames(60);
  CHECK(desktop());

  /* Its folder becomes the current one, and Quit to DOS still works */
  FS08 fs = disk(2);
  FS08_create_folder(&fs, "Some folder");
  FS08_create_folder(&fs, "Some folder/And one");
  add(&fs, "Some folder/And one/My edit.E08", "Programs/DOS08/Edit.E08");
  P08_press_key(&p08, 'c');
  frames(100);
  settle();
  press(P08_KEY_PAGE_DOWN);
  press('\n');
  CHECK(strcmp((char *)ram(0x7A10), "C: Some folder") == 0);
  press(P08_KEY_DOWN);
  press('\n');
  press(P08_KEY_DOWN);
  P08_press_key(&p08, '\n');
  frames(300);
  CHECK(text_mode());
  type("x");
  P08_press_key(&p08, P08_KEY_ESCAPE);
  frames(30);
  type("n");
  CHECK(wait_for("Press a key to continue"));
  type(" ");
  frames(300);
  CHECK(desktop());
  quit_to_dos();
  CHECK(wait_prompt() && strcmp(last_row(), "C:\\Some folder\\And one>") == 0);
  SHOWS("ver", "DOS08 version 1.0");
  CHECK(no_damage());
}

/*--------------------------------- Calculator -------------------------------*/

static void show(char *text) { /* What is on the display, without the spaces */
  const char *shown = (char *)ram(at.shown);
  int length = 0;
  for (int i = 0; i < 14; i++) {
    if (shown[i] != ' ') {
      text[length++] = shown[i];
    }
  }
  text[length] = '\0';
}

static bool shows(const char *expected) {
  char text[20];
  show(text);
  if (strcmp(text, expected) != 0) {
    printf("  %s instead of %s\n", text, expected);
    return false;
  }
  return true;
}

static void calculate(const char *keys) {
  for (; *keys; keys++) {
    press(*keys);
  }
}

/* The value * 10000 as the calculator shows it */
static void expected_text(long long value, char *text) {
  char digits[40];
  snprintf(digits, sizeof(digits), "%lld.%04lld", llabs(value) / 10000,
           llabs(value) % 10000);
  char *end = digits + strlen(digits) - 1;
  while (*end == '0') {
    *end-- = '\0';
  }
  if (*end == '.') {
    *end = '\0';
  }
  sprintf(text, "%s%s", value < 0 ? "-" : "", digits);
}

static void test_calculator(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  CHECK(open_app("Calculator.G08") && shows("0"));
  static const char *const examples[][2] = {
      {"C1+2\n", "3"},
      {"C0.1+0.2=", "0.3"},
      {"C1/3=", "0.3333"},
      {"C2/3=", "0.6667"},
      {"C5-8=", "-3"},
      {"C5-8=*2=", "-6"},
      {"C2+3*4=", "20"},
      {"C99999999+1=", "Notpossible"},
      {"C1/0=", "Notpossible"},
      {"C1/0=5", "Notpossible"},
      {"C200*5%=", "10"},
      {"C12.50", "12.50"},
      {"C007", "7"},
      {"C1.23456", "1.2345"},
      {"C5+-3=", "2"},
      {"C3-3=", "0"},
      {"C0-0=", "0"},
      {"C9999.9999*9999.9999=", "99999998"},
      {"C10000*10000=", "Notpossible"},
      {"C0.01*0.01=", "0.0001"},
      {"C0.01*0.004=", "0"},
      {"C5+3==", "8"},
      {"C5.", "5."}};
  for (size_t i = 0; i < sizeof(examples) / sizeof(examples[0]); i++) {
    calculate(examples[i][0]);
    CHECK(shows(examples[i][1]) || !printf("  %s\n", examples[i][0]));
  }
  calculate("C123");
  press(P08_KEY_BACKSPACE);
  CHECK(shows("12"));
  calculate(".5");
  press(P08_KEY_BACKSPACE);
  CHECK(shows("12."));
  press(P08_KEY_BACKSPACE);
  press(P08_KEY_BACKSPACE);
  CHECK(shows("1"));
  press(P08_KEY_BACKSPACE);
  CHECK(shows("0"));
  click(9 * 8 + 1 * 8 + 5 * 8 + 10, 26 + 12 + 26 + 20 + 5); /* 8 */
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
  CHECK(shows("8"));

  /* The same in C */
  for (int i = 0; i < 150; i++) {
    long long limit = i % 3 ? 100000000 : 1000000000000;
    long long a = ((long long)rand() * 32768 + rand()) % limit;
    long long b = ((long long)rand() * 32768 + rand()) % limit;
    if (i % 5 == 0) {
      b %= 100000;
    }
    bool minus = i % 4 == 0; /* 0 - a is the first number */
    char op = "+-*/"[rand() % 4];
    char keys[100];
    char text[60];
    snprintf(keys, sizeof(keys),
             "C%s%lld.%04lld%c%lld.%04lld=", minus ? "0-" : "", a / 10000,
             a % 10000, op, b / 10000, b % 10000);
    a = minus ? -a : a;
    __extension__ typedef __int128 Long;
    Long result;
    if (op == '+') {
      result = a + b;
    } else if (op == '-') {
      result = a - b;
    } else {
      Long top = op == '*' ? (Long)a * b : (Long)a * 10000;
      Long bottom = op == '*' ? 10000 : b;
      if (bottom == 0) {
        continue;
      }
      bool negative = top < 0;
      top = negative ? -top : top;
      result = (top * 2 + bottom) / (bottom * 2);
      if (op == '/') { /* The calculator only looks at the next digit */
        result = (top * 10 / bottom + 5) / 10;
      }
      result = negative ? -result : result;
    }
    if (result >= 1000000000000 || result <= -1000000000000) {
      strcpy(text, "Notpossible");
    } else {
      expected_text((long long)result, text);
    }
    calculate(keys);
    CHECK(shows(text) || !printf("  %s\n", keys));
  }
}

/*----------------------------------- Notepad --------------------------------*/

static bool text_now(const char *text) {
  int length = word(at.length);
  int cursor = word(at.cursor);
  char now[400];
  if (length != (int)strlen(text) || length >= 400) {
    printf("  The length is %d\n", length);
    return false;
  }
  memcpy(now, ram(0x7600), cursor);
  memcpy(now + cursor, ram(0x7600 + cursor + word(at.gap)), length - cursor);
  return memcmp(now, text, length) == 0;
}

static void write_input(const char *text) {
  for (int i = 0; i < 20; i++) {
    press(P08_KEY_BACKSPACE);
  }
  calculate(text);
  press('\n');
}

static void test_notepad(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  CHECK(open_app("Notepad.G08"));
  calculate("One\nTwo\nThree\nFour");
  press(P08_KEY_UP);
  press(P08_KEY_UP); /* Two */
  menu(1, 1);        /* Copy line */
  CHECK(text_now("One\nTwo\nThree\nFour"));
  press(P08_KEY_UP);
  menu(1, 2); /* Paste line */
  CHECK(text_now("Two\nOne\nTwo\nThree\nFour") && word(at.cursor) == 4);
  menu(1, 0); /* Cut line */
  CHECK(text_now("Two\nTwo\nThree\nFour") && word(at.cursor) == 4);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  menu(1, 2);
  CHECK(text_now("Two\nTwo\nThree\nOne\nFour"));
  press(P08_KEY_PAGE_DOWN);
  menu(1, 0); /* The last one has no end */
  CHECK(text_now("Two\nTwo\nThree\nOne\n"));
  menu(1, 0); /* Nothing there */
  CHECK(text_now("Two\nTwo\nThree\nOne\n"));

  menu(1, 3); /* Find */
  CHECK(asking());
  write_input("TWO");
  CHECK(!asking() && word(at.cursor) == 0);
  menu(1, 4);
  CHECK(word(at.cursor) == 4);
  menu(1, 4);
  CHECK(word(at.cursor) == 0);
  menu(1, 3);
  write_input("nothing");
  CHECK(asking());
  press('\n');
  CHECK(!asking() && word(at.cursor) == 0);

  /* A long text, the place is not visible at first */
  for (int i = 0; i < 40; i++) {
    menu(1, 1);
    menu(1, 2);
  }
  press(P08_KEY_UP);
  for (int i = 0; i < 5; i++) {
    press(P08_KEY_PAGE_UP);
  }
  int length = word(at.length);
  menu(1, 3);
  write_input("one");
  CHECK(!asking() && word(at.cursor) == length - 4);
  menu(1, 3);
  write_input("two");
  CHECK(!asking() && word(at.cursor) == 0);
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
  at.pane = ADDRESS(files, pane);
  at.shown = ADDRESS(calculator, shown);
  at.length = ADDRESS(notepad, length);
  at.cursor = ADDRESS(notepad, cursor);
  at.gap = ADDRESS(notepad, gap);
  make_hard_drive();

  /* The same as after a complete installation */
  static uint8_t full[P08_HARD_SIZE];
  static uint8_t floppy[P08_DISK_SIZE];
  static uint8_t data[40000];
  FS08 from;
  FS08 to;
  memcpy(full, dos_hard, sizeof(full));
  load("Release/Disks/Desk08.K08", floppy, sizeof(floppy));
  FS08_open(&from, floppy, sizeof(floppy));
  FS08_open(&to, full, sizeof(full));
  FS08_create_folder(&to, "Desk08");
  FS08_create_folder(&to, "Desk08/System");
  FS08_create_folder(&to, "Desk08/Apps");
  FS08_create_folder(&to, "Desk08/Documents");
  static const int order[] = {0, 1, 2, 4, 5, 6, 3, 7, 8};
  for (int i = 0; i < 9; i++) {
    FS08_Entry file;
    FS08_find(&from, parts[order[i]], &file);
    FS08_read(&from, &file, data);
    FS08_write(&to, parts[order[i]], data, file.size);
  }

  switch (atoi(argv[3])) {
  case 1:
    test_setup(model);
    test_custom(model);
    break;
  case 2:
    test_power(model, full);
    break;
  case 3:
    test_desktop(model, full);
    test_dos_programs(model, full);
    break;
  default:
    test_calculator(model, full);
    test_notepad(model, full);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
