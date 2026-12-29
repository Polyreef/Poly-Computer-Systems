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
| FILE        | test_auto.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | AUTO - test program                                            |
+-------------+---------------------------------------------------------------*/

#include "p08.h"

#include <stdio.h>
#include <string.h>

#define KEY_F(number) ((char)(P08_KEY_F1 + (number) - 1))

static P08 p08;
static uint8_t rom[P08_AUTO_ROM_SIZE + 1];
static size_t rom_size;
static uint8_t image[P08_DISK_SIZE + 1];
static uint8_t hard_image[P08_HARD_SIZE];
static const char *folder;
static int checks = 0;
static int failures = 0;

static bool load(const char *name, uint8_t *data, size_t max, size_t *size) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s", folder, name);
  FILE *file = fopen(path, "rb");
  if (!file) {
    printf("Cannot open %s\n", path);
    return false;
  }
  *size = fread(data, 1, max, file);
  fclose(file);
  return true;
}

static void frames(int count) {
  for (int i = 0; i < count; i++) {
    P08_run_frame(&p08);
  }
}

static void turn_on(P08_Model model) {
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, rom_size);
}

static void insert(int drive, const char *name) {
  size_t size;
  if (load(name, image, sizeof(image), &size)) {
    P08_insert_disk(&p08, drive, image, size, false);
  }
}

/* The hard drive starts with the program, or it is empty if name is NULL */
static void insert_hard(const char *name) {
  size_t size;
  memset(hard_image, 0, sizeof(hard_image));
  if (!name || load(name, hard_image, sizeof(hard_image), &size)) {
    P08_insert_disk(&p08, P08_HARD_DRIVE, hard_image, P08_HARD_SIZE, false);
  }
}

static void press(uint8_t key) {
  P08_press_key(&p08, key);
  frames(30);
}

static void type(const char *keys) {
  for (; *keys; keys++) {
    press(*keys);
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
    uint8_t c = vram[(number + scroll) % 25 * 80 + i] & 0x7F;
    text[i] = c < 0x20 ? ' ' : c;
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

/* Waits until the text appears, 10 seconds at most */
static bool wait_for(const char *text) {
  for (int i = 0; i < 600; i++) {
    if (on_screen(text)) {
      return true;
    }
    frames(1);
  }
  return false;
}

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    printf("FAIL line %d (model %d): %s\n", line, p08.model, what);
    for (int i = 0; i < 25; i++) {
      printf("  |%s\n", row(i));
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

static uint8_t colour(void) { return p08.g160.vram[G160_ATTRIBUTES + 1999]; }

static void test_no_disk(P08_Model model) {
  bool model_2 = model == P08_MODEL_2;
  turn_on(model);
  CHECK(wait_for("Drive C     : None"));
  CHECK(on_screen("Drive B     : Empty"));
  frames(10);
  CHECK(on_screen("Basic Input/Output System"));
  CHECK(on_screen(model_2 ? "Poly P08 Model 2" : "Poly P08 Model 1"));
  CHECK(on_screen(model_2 ? "G160, 16 colours" : "G020, monochrome"));
  CHECK(on_screen("Main RAM    :  32K OK"));
  CHECK(on_screen(model_2 ? "High RAM    : 128K OK" : "High RAM    : None"));
  CHECK(on_screen("Sound       : A040, 4 voices"));
  CHECK(on_screen("Drive A     : Empty"));
  CHECK(on_screen("using default settings"));
  CHECK(strcmp(row(23), " Press F1 to enter SETUP") == 0);
  CHECK(strcmp(row(24), model_2 ? " AUTO-1.0-P08-2-C080-G160-A040"
                                : " AUTO-1.0-P08-1-C080-G020-A040") == 0);
  CHECK(!on_screen("NO SYSTEM DISK"));
  CHECK(wait_for("NO SYSTEM DISK"));

  /* There is no prompt, it only checks the drives again */
  type("help\n");
  CHECK(!on_screen("help"));
  CHECK(on_screen("NO SYSTEM DISK"));

  /* An empty disk */
  memset(image, 0, sizeof(image));
  P08_insert_disk(&p08, 0, image, P08_DISK_SIZE, false);
  press(' ');
  CHECK(on_screen("Drive A     : Data disk"));
  CHECK(on_screen("NO SYSTEM DISK"));

  /* F1 also works here */
  press(P08_KEY_F1);
  CHECK(on_screen("AUTO SETUP"));
  press(P08_KEY_ESCAPE);
  press('y');
  CHECK(wait_for("NO SYSTEM DISK"));

  insert(1, "Release/Disks/Examples/Hello.K08");
  press(' ');
  CHECK(wait_for("Hello! What is your name?"));
}

static void test_boot(P08_Model model) {
  turn_on(model);
  insert(0, "Release/Disks/Examples/Hello.K08");
  CHECK(wait_for("Drive A     : System disk"));
  CHECK(wait_for("Hello! What is your name?"));
  CHECK(strcmp(row(0), "Hello! What is your name?") == 0);
  CHECK(model == P08_MODEL_1 || colour() == 0x1F);
  type("Adam\b\n");
  CHECK(on_screen("Nice to meet you, Ada!"));

  /* AUTO starts again when the system returns */
  type(" ");
  CHECK(wait_for("Basic Input/Output System"));
  CHECK(wait_for("Hello! What is your name?"));

  /* Without a signature, it is not a system disk */
  p08.drives[0].data[510] = 0;
  P08_reset(&p08);
  CHECK(wait_for("NO SYSTEM DISK"));

  /* The second sector cannot be read: drive B is tried next */
  turn_on(model);
  insert(0, "Release/Disks/Examples/Hello.K08");
  p08.drives[0].data[509] = 8;
  CHECK(wait_for("Starting from drive A"));
  P08_eject_disk(&p08, 0);
  CHECK(wait_for("Cannot read the disk in drive A"));
  CHECK(wait_for("NO SYSTEM DISK"));
  press(' ');
  CHECK(!on_screen("Cannot read"));

  /* Every sector of the boot area, but not more */
  static const uint8_t halt[] = {0xA8, 0xE0, 0xA9, 0x04, 0x08};
  for (int count = 0; count <= 9; count++) {
    turn_on(model);
    memset(image, 0, sizeof(image));
    memcpy(image, halt, sizeof(halt));
    for (int i = 1; i < 10; i++) {
      image[i * 512] = image[i * 512 + 511] = i;
    }
    image[509] = count;
    image[510] = 0x50;
    image[511] = 0x08;
    P08_insert_disk(&p08, 0, image, P08_DISK_SIZE, true);
    if (count == 0 || count == 9) {
      CHECK(wait_for("NO SYSTEM DISK"));
      continue;
    }
    wait_for("Starting from drive A");
    frames(60);
    int loaded = 0;
    while (loaded < 7 && p08.auto_ram[(loaded + 1) * 512] == loaded + 1 &&
           p08.auto_ram[(loaded + 1) * 512 + 511] == loaded + 1) {
      loaded++;
    }
    CHECK(loaded == count - 1);
    CHECK(p08.cpu.reg_prg >= 0xE000 && p08.cpu.reg_prg <= 0xE005);
    CHECK(p08.cpu.regs[C080_O] == 0);
  }
}

static void test_disk_write(P08_Model model) {
  turn_on(model);
  insert(1, "Release/Disks/Examples/Counter.K08");
  CHECK(wait_for("Times this disk was started: 1"));
  for (int i = 2; i <= 12; i++) {
    type(" ");
    wait_for("Press F1");
    wait_for("Times this disk was started");
  }
  CHECK(wait_for("Times this disk was started: 12"));
  CHECK(p08.drives[1].data[512] == 12);

  /* The largest number, on a protected disk nothing changes */
  p08.drives[1].data[512] = 254;
  type(" ");
  CHECK(wait_for("Times this disk was started: 255"));
  p08.drives[1].protected = true;
  type(" ");
  CHECK(wait_for("The disk cannot be read or written."));
  CHECK(p08.drives[1].data[512] == 255);
}

static void test_hard_drive(P08_Model model) {
  turn_on(model);
  insert_hard(NULL);
  CHECK(wait_for("Drive C     : 10M, no system"));
  CHECK(wait_for("NO SYSTEM DISK"));

  /* It is the last by default: a data disk does not stop it */
  insert_hard("Release/Disks/Examples/Counter.K08");
  memset(image, 0, sizeof(image));
  P08_insert_disk(&p08, 0, image, P08_DISK_SIZE, false);
  P08_reset(&p08);
  CHECK(wait_for("Drive C     : 10M, system"));
  CHECK(wait_for("Starting from drive C"));
  CHECK(wait_for("Times this disk was started: 1"));
  CHECK(p08.drives[P08_HARD_DRIVE].data[512] == 1);

  /* A system disk in drive B is before it */
  insert(1, "Release/Disks/Examples/Hello.K08");
  P08_reset(&p08);
  CHECK(wait_for("Starting from drive B"));
  CHECK(wait_for("What is your name?"));

  /* Unless it is selected in the setup */
  P08_reset(&p08);
  wait_for("Press F1");
  press(P08_KEY_F1);
  wait_for("AUTO SETUP");
  frames(40);
  press(P08_KEY_LEFT);
  CHECK(on_screen("[Hard drive C   ]"));
  press(P08_KEY_RIGHT);
  CHECK(on_screen("[Drive A        ]"));
  press(P08_KEY_LEFT);
  press(KEY_F(10));
  press('y');
  CHECK(wait_for("Starting from drive C"));
  CHECK(!on_screen("default settings"));
  CHECK(wait_for("Times this disk was started: 2"));

  /* The floppy disks are still tried after it */
  P08_eject_disk(&p08, P08_HARD_DRIVE);
  P08_reset(&p08);
  CHECK(wait_for("Drive C     : None"));
  CHECK(wait_for("What is your name?"));

  /* A drive that does not exist is not a valid setting */
  p08.setup[1]++;
  p08.setup[4]++;
  P08_reset(&p08);
  CHECK(wait_for("using default settings"));
}

/* Is the character at the start of the value inverted? */
static bool selected(int number) {
  const uint8_t *vram =
      p08.model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  return vram[number * 80 + 22] == ('[' | 0x80);
}

static void test_setup(P08_Model model) {
  bool model_2 = model == P08_MODEL_2;
  turn_on(model);
  P08_press_key(&p08, P08_KEY_F1); /* Even if it is pressed early */
  CHECK(wait_for("AUTO SETUP"));
  frames(40);
  CHECK(on_screen("First drive        [Drive A        ]"));
  CHECK(on_screen("Memory test        [Quick          ]"));
  CHECK(on_screen("The drive that is checked"));
  CHECK(on_screen("SYSTEM COLOURS") == model_2);
  CHECK(on_screen("Sample") == model_2);
  CHECK(on_screen(model_2 ? "128K High RAM" : "no High RAM"));
  CHECK(on_screen("Startup sound      [On             ]"));
  CHECK(selected(5) && !selected(6) && !selected(7));

  /* Without saving */
  press(P08_KEY_RIGHT);
  CHECK(on_screen("[Drive B        ]"));
  press(P08_KEY_ESCAPE);
  CHECK(on_screen("Exit without saving? (Y/N)"));
  press('n');
  CHECK(!on_screen("Exit without saving?"));
  CHECK(on_screen("[Drive B        ]"));
  press(P08_KEY_ESCAPE);
  press('y');
  CHECK(wait_for("using default settings"));
  CHECK(!p08.setup_changed);

  /* Change everything */
  press(P08_KEY_F1);
  press(P08_KEY_RIGHT);
  press(P08_KEY_DOWN);
  press(P08_KEY_ENTER);
  CHECK(on_screen("[Drive B        ]"));
  CHECK(on_screen("[Full           ]"));
  CHECK(!on_screen("The drive that is checked"));
  CHECK(on_screen("Full:  Checks every byte"));
  CHECK(!selected(5) && selected(6));
  press(P08_KEY_DOWN);
  press(P08_KEY_RIGHT);
  CHECK(on_screen("[Off            ]"));
  CHECK(on_screen("A short beep"));
  if (model_2) {
    press(P08_KEY_DOWN);
    press(P08_KEY_RIGHT);
    CHECK(on_screen("Text               [Black"));
    press('+'); /* Blue is skipped, it is the background */
    CHECK(on_screen("Text               [Green"));
    press(P08_KEY_DOWN);
    press(P08_KEY_LEFT);
    CHECK(on_screen("Background         [Black"));
    press('-');
    CHECK(on_screen("Background         [Light grey"));
    CHECK(p08.g160.vram[G160_ATTRIBUTES + 14 * 80 + 25] == 0x72);
    CHECK(colour() == 0x1F); /* The setup screen keeps its own */
  }
  press(P08_KEY_DOWN);
  CHECK(selected(5));
  press(P08_KEY_UP);
  CHECK(selected(model_2 ? 12 : 7));
  press(KEY_F(10));
  CHECK(on_screen("Save and restart? (Y/N)"));
  press(P08_KEY_ESCAPE);
  CHECK(!p08.setup_changed);
  press(KEY_F(10));
  press(P08_KEY_ENTER);
  CHECK(p08.setup_changed);

  /* The settings are kept */
  P08_power_cycle(&p08);
  CHECK(wait_for("NO SYSTEM DISK"));
  CHECK(!on_screen("default settings"));

  /* Drive B is the first now, the system starts with the new colours */
  insert(0, "Release/Disks/Examples/Hello.K08");
  insert(1, "Release/Disks/Examples/Counter.K08");
  type(" ");
  CHECK(wait_for("Times this disk"));
  CHECK(!model_2 || colour() == 0x72);

  /* Damaged setup memory */
  P08_eject_disk(&p08, 0);
  P08_eject_disk(&p08, 1);
  p08.setup[3] ^= 0x10;
  P08_power_cycle(&p08);
  CHECK(wait_for("using default settings"));

  /* Default settings */
  press(P08_KEY_F1);
  press(P08_KEY_RIGHT);
  press(KEY_F(9));
  CHECK(on_screen("Load default settings? (Y/N)"));
  press('N');
  CHECK(on_screen("[Drive B        ]"));
  press(KEY_F(9));
  press('Y');
  CHECK(on_screen("[Drive A        ]"));
}

/* Samples with a sound until the text appears */
static int listen(const char *text) {
  int loud = 0;
  for (int i = 0; i < 600 && !on_screen(text); i++) {
    P08_run_frame(&p08);
    for (int j = 0; j < p08.sound_count; j++) {
      loud += p08.sound[j] != 0;
    }
  }
  return loud;
}

static void test_sound(P08_Model model) {
  turn_on(model);
  CHECK(listen("NO SYSTEM DISK") == 12 * 625); /* 120 ms */
  P08_reset(&p08);
  CHECK(listen("NO SYSTEM DISK") == 12 * 625);

  /* Turned off in the setup */
  press(P08_KEY_F1);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  press(P08_KEY_RIGHT);
  press(KEY_F(10));
  P08_press_key(&p08, 'y');
  CHECK(listen("NO SYSTEM DISK") == 0);
  P08_power_cycle(&p08);
  CHECK(listen("NO SYSTEM DISK") == 0);
  CHECK(!on_screen("default settings"));

  /* The settings of AUTO v4 are still valid */
  static const uint8_t old[] = {0x08, 0, 1, 0x1F, 0x55 + 0x08 + 1 + 0x1F};
  memset(p08.setup, 0, sizeof(p08.setup));
  memcpy(p08.setup, old, sizeof(old));
  P08_power_cycle(&p08);
  CHECK(listen("NO SYSTEM DISK") == 12 * 625);
  CHECK(!on_screen("default settings"));
}

/* A bit of the RAM that is always 0 */
static uint16_t fault_address;

static uint8_t read_fault(void *ctx, uint16_t addr) {
  uint8_t value = P08_read(ctx, addr);
  return addr == fault_address ? value & 0xF7 : value;
}

static void turn_on_faulty(uint16_t addr) {
  P08_init(&p08, P08_MODEL_2);
  C080_init(&p08.cpu, &p08, read_fault, P08_write);
  P08_load_rom(&p08, rom, rom_size);
  fault_address = addr;
}

static void test_fault(void) {
  static const uint16_t addresses[] = {0x2000, 0x9F0F, 0xBF00};
  for (int i = 0; i < 3; i++) {
    turn_on_faulty(addresses[i]);
    CHECK(wait_for("MEMORY ERROR"));
    CHECK(on_screen("K ERROR"));
    CHECK(on_screen("32K OK") == (i == 2));
    press(' ');
    CHECK(wait_for("NO SYSTEM DISK"));
  }

  /* Only the full test finds this one, and it takes longer */
  turn_on_faulty(0x9FFF);
  CHECK(wait_for("Drive A"));
  uint64_t quick = p08.frames;
  CHECK(!on_screen("MEMORY ERROR"));
  press(P08_KEY_F1);
  wait_for("AUTO SETUP");
  frames(40);
  press(P08_KEY_DOWN);
  press(P08_KEY_RIGHT);
  press(KEY_F(10));
  press('y');
  P08_reset(&p08);
  frames(5);
  uint64_t start = p08.frames;
  CHECK(wait_for("MEMORY ERROR"));
  CHECK(p08.frames - start > quick + 60);
}

static bool expected[200][320];

/* The same line as in mouse.A08: diagonal first, then straight */
static void draw_line(int x, int y, int to_x, int to_y, bool lit) {
  expected[y][x] = lit;
  while (x != to_x || y != to_y) {
    x += (to_x > x) - (to_x < x);
    y += (to_y > y) - (to_y < y);
    expected[y][x] = lit;
  }
}

/* The screen must be the drawing with the inverted pointer over it */
static int wrong_pixels(int mouse_x, int mouse_y) {
  static const uint8_t shape[] = {0x80, 0xC0, 0xE0, 0xF0,
                                  0xF8, 0xE0, 0x90, 0x10};
  const uint8_t *vram =
      p08.model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  int wrong = 0;
  for (int y = 0; y < 200; y++) {
    for (int x = 0; x < 320; x++) {
      int column = x - mouse_x;
      int line = y - mouse_y;
      bool pointer = column >= 0 && column < 8 && line >= 0 && line < 8 &&
                     shape[line] & (0x80 >> column);
      bool lit = vram[y * 40 + x / 8] & (0x80 >> x % 8);
      wrong += lit != (expected[y][x] != pointer);
    }
  }
  return wrong;
}

static void test_paint(P08_Model model) {
  turn_on(model);
  insert_hard("Release/Disks/Examples/Mouse.K08");
  wait_for("Starting from drive C");
  frames(90);
  memset(expected, 0, sizeof(expected));
  CHECK(wrong_pixels(160, 100) == 0);

  /* Corners, the middle of the 9-bit column, and the row where the bank of
     the video window changes */
  static const struct {
    int x, y, buttons;
  } moves[] = {{0, 0, 0},     {319, 199, 1}, {319, 0, 1},  {0, 199, 1},
               {250, 102, 0}, {262, 102, 1}, {255, 90, 1}, {256, 110, 1},
               {317, 197, 0}, {124, 95, 0},  {130, 108, 1}, {0, 0, 2},
               {319, 199, 2}, {313, 50, 0},  {7, 193, 3},  {128, 102, 0}};
  int x = 160;
  int y = 100;
  int old_buttons = 0;
  for (size_t i = 0; i < sizeof(moves) / sizeof(moves[0]); i++) {
    int buttons = moves[i].buttons;
    P08_set_mouse(&p08, moves[i].x, moves[i].y, buttons);
    frames(15);
    if (buttons) {
      if (!old_buttons) { /* A new line starts here */
        x = moves[i].x;
        y = moves[i].y;
      }
      draw_line(x, y, moves[i].x, moves[i].y, buttons == 1);
    }
    x = moves[i].x;
    y = moves[i].y;
    old_buttons = buttons;
    CHECK(wrong_pixels(x, y) == 0);
  }

  /* A click between two frames draws a pixel */
  P08_set_mouse(&p08, 40, 60, 0);
  P08_set_mouse(&p08, 40, 60, 1);
  P08_set_mouse(&p08, 40, 60, 0);
  frames(5);
  expected[60][40] = true;
  CHECK(wrong_pixels(40, 60) == 0);

  press(' ');
  memset(expected, 0, sizeof(expected));
  CHECK(wrong_pixels(40, 60) == 0);
  press(P08_KEY_ESCAPE);
  CHECK(wait_for("Basic Input/Output System"));
}

static void test_triangle(P08_Model model) {
  turn_on(model);
  insert(0, "Release/Disks/Examples/Triangle.K08");
  wait_for("Starting from drive A");
  frames(240);
  const uint8_t *vram = model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  int wrong = 0;
  for (int y = 0; y < 200; y++) {
    for (int x = -32; x < 288; x++) {
      int column = x + 32;
      bool lit = vram[y * 40 + column / 8] & (0x80 >> column % 8);
      wrong += lit != (x >= 0 && x < 256 && (x & y) == 0);
    }
  }
  CHECK(wrong == 0);
  type(" ");
  CHECK(wait_for("Basic Input/Output System"));
}

int main(int argc, char *argv[]) {
  if (argc != 2) {
    printf("Usage: %s BUILD_FOLDER\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  if (!load("Release/AUTO.R08", rom, sizeof(rom), &rom_size)) {
    return 1;
  }

  for (int model = P08_MODEL_1; model <= P08_MODEL_2; model++) {
    test_no_disk(model);
    test_boot(model);
    test_disk_write(model);
    test_hard_drive(model);
    test_setup(model);
    test_paint(model);
    test_triangle(model);
  }
  test_sound(P08_MODEL_1);
  test_sound(P08_MODEL_2);
  test_fault();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
