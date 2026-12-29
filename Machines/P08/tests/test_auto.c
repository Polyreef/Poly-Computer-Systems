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

static P08 p08;
static uint8_t rom[P08_AUTO_ROM_SIZE + 1];
static uint8_t program[P08_MAIN_RAM_SIZE];
static size_t rom_size;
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

static void start(P08_Model model, const char *name) {
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, rom_size);
  size_t size;
  if (name && load(name, program, sizeof(program), &size)) {
    P08_load_program(&p08, program, size);
  }
  frames(60);
}

static void type(const char *keys) {
  for (; *keys; keys++) {
    P08_press_key(&p08, *keys);
    frames(2);
  }
  frames(30);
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

static void test_start(P08_Model model) {
  start(model, NULL);
  CHECK(on_screen("PERSONAL COMPUTER"));
  CHECK(on_screen(model == P08_MODEL_1 ? "Model 1" : "Model 2"));
  CHECK(on_screen("Type HELP"));
  CHECK(!on_screen("A program is loaded"));
  CHECK(strcmp(row(12), ">") == 0);

  type("run\n");
  CHECK(on_screen("There is no program at 2000"));

  /* The reset button starts it again */
  P08_reset(&p08);
  frames(60);
  CHECK(!on_screen("There is no program"));
  CHECK(on_screen("Type HELP"));
}

static void test_commands(P08_Model model) {
  start(model, NULL);
  type("clear\n");
  CHECK(strcmp(row(0), ">") == 0);
  type("  \nHeLP\n");
  CHECK(on_screen("Change a byte of the memory"));
  type("clear\ninfo\n");
  CHECK(on_screen(model == P08_MODEL_1 ? "40K RAM" : "168K RAM"));
  type("clear\nhel\nhelpp\n");
  CHECK(on_screen("Unknown command: HEL"));
  CHECK(on_screen("Unknown command: HELPP"));

  /* Memory */
  type("clear\nset 20f1 41\nset 20F2 7e\nview 20f0\n");
  CHECK(p08.main_ram[0xF1] == 0x41);
  CHECK(on_screen("20F0: 00 41 7E 00 00 00 00 00 00 00 00 00 00 00 00 00  .A~."));
  CHECK(on_screen("2160: 00"));
  type("clear\nview\n");
  CHECK(strncmp(row(1), "2170: 00", 8) == 0);
  type("view fff0\n");
  CHECK(on_screen("FFF0: "));
  CHECK(on_screen("0000: AA 00 AB FF AC 00"));

  static const char *const bad[] = {"view 12345\n", "view x\n", "view 1g\n",
                                    "set\n", "set 3000\n", "set 3000 100\n"};
  for (int i = 0; i < 6; i++) {
    type("clear\n");
    type(bad[i]);
    CHECK(strcmp(row(1), "Invalid number") == 0);
  }
  CHECK(p08.main_ram[0x1000] == 0);

  type("clear\ncolour 2e\n");
  if (model == P08_MODEL_1) {
    CHECK(on_screen("This model has no colours"));
  } else {
    CHECK(p08.g160.vram[G160_ATTRIBUTES + 1999] == 0x2E);
  }
}

static void test_editing(void) {
  start(P08_MODEL_2, NULL);
  type("clear\n");
  type("\b\binfx\bo\b\b\b\b\b\b");
  CHECK(strcmp(row(0), ">") == 0);

  /* 60 characters at most */
  for (int i = 0; i < 70; i++) {
    type("a");
  }
  CHECK(strlen(row(0)) == 62);
  type("\n");
  CHECK(on_screen("Unknown command: AAAA"));
}

static void test_scrolling(P08_Model model) {
  start(model, NULL);
  type("clear\n");
  for (int i = 0; i < 70; i++) {
    char command[16];
    snprintf(command, sizeof(command), "x%02d\n", i);
    type(command);
  }
  CHECK(strcmp(row(24), ">") == 0);
  CHECK(strcmp(row(23), "Unknown command: X69") == 0);
  CHECK(strcmp(row(22), "> x69") == 0);
  CHECK(strcmp(row(0), "> x58") == 0);
}

static void test_programs(P08_Model model) {
  start(model, "hello.bin");
  CHECK(on_screen("A program is loaded"));
  type("run\nAda\n");
  CHECK(on_screen("Nice to meet you, Ada!"));

  start(model, "triangle.bin");
  type("run\n");
  frames(120);
  const uint8_t *vram =
      model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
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
  CHECK(strcmp(row(0), ">") == 0);
  type("info\n");
  CHECK(on_screen("C080 CPU"));
  CHECK(p08.cpu.regs[C080_S] == 0xFF && p08.cpu.regs[C080_T] >= 0xF0);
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
    test_start(model);
    test_commands(model);
    test_scrolling(model);
    test_programs(model);
  }
  test_editing();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
