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
  CHECK(wait_for("Drive B     : Empty"));
  frames(10);
  CHECK(on_screen("Basic Input/Output System"));
  CHECK(on_screen(model_2 ? "Poly P08 Model 2" : "Poly P08 Model 1"));
  CHECK(on_screen(model_2 ? "G160, 16 colours" : "G020, monochrome"));
  CHECK(on_screen("Main RAM    :  32K OK"));
  CHECK(on_screen(model_2 ? "High RAM    : 128K OK" : "High RAM    : None"));
  CHECK(on_screen("Drive A     : Empty"));
  CHECK(on_screen("using default settings"));
  CHECK(strcmp(row(23), " Press F1 to enter SETUP") == 0);
  CHECK(strcmp(row(24), model_2 ? " AUTO3-P08-2-C080-G160"
                                : " AUTO3-P08-1-C080-G020") == 0);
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

  insert(1, "hello.img");
  press(' ');
  CHECK(wait_for("Hello! What is your name?"));
}

static void test_boot(P08_Model model) {
  turn_on(model);
  insert(0, "hello.img");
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
  insert(0, "hello.img");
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
  insert(1, "counter.img");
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
  CHECK(selected(5) && !selected(7));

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
  press(P08_KEY_LEFT);
  press(P08_KEY_DOWN);
  press(P08_KEY_ENTER);
  CHECK(on_screen("[Drive B        ]"));
  CHECK(on_screen("[Full           ]"));
  CHECK(!on_screen("The drive that is checked"));
  CHECK(on_screen("Full:  Checks every byte"));
  CHECK(!selected(5) && selected(7));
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
  insert(0, "hello.img");
  insert(1, "counter.img");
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

static void test_triangle(P08_Model model) {
  turn_on(model);
  insert(0, "triangle.img");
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
  if (!load("auto.bin", rom, sizeof(rom), &rom_size)) {
    return 1;
  }

  for (int model = P08_MODEL_1; model <= P08_MODEL_2; model++) {
    test_no_disk(model);
    test_boot(model);
    test_disk_write(model);
    test_setup(model);
    test_triangle(model);
  }
  test_fault();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
