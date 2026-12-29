/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |      ____    _     __       ___      |                   |
|                   |     / ___|  / |   / /_     / _ \     |                   |
|                   |    | |  _   | |  | '_ \   | | | |    |                   |
|                   |    | |_| |  | |  | (_) |  | |_| |    |                   |
|                   |     \____|  |_|   \___/    \___/     |                   |
|                   |                                      |                   |
|                   |               EMULATOR               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | test_g160.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G160 emulator - test program                              |
+-------------+---------------------------------------------------------------*/

#include "g160.h"

#include <stdio.h>
#include <string.h>

#define BLACK 0xFF000000
#define WHITE 0xFFFFFFFF

static G160 gpu;
static uint32_t pixels[G160_WIDTH * G160_HEIGHT];
static int checks = 0;
static int failures = 0;

#define CHECK(actual, expected)                                                \
  check(__func__, __LINE__, #actual, (unsigned)(actual), (unsigned)(expected))

static void check(const char *func, int line, const char *expr, unsigned actual,
                  unsigned expected) {
  checks++;
  if (actual != expected) {
    failures++;
    printf("FAIL %s:%d: %s is 0x%X, expected 0x%X\n", func, line, expr, actual,
           expected);
  }
}

/* Writes to a video RAM address */
static void poke(uint16_t addr, uint8_t val) {
  G160_write_reg(&gpu, G160_BANK, addr / G160_WINDOW_SIZE);
  G160_write_mem(&gpu, addr % G160_WINDOW_SIZE, val);
}

static void poke_bank(uint8_t bank, uint16_t addr, uint8_t val) {
  G160_write_reg(&gpu, G160_BANK, bank);
  G160_write_mem(&gpu, addr, val);
}

static uint8_t peek_bank(uint8_t bank, uint16_t addr) {
  G160_write_reg(&gpu, G160_BANK, bank);
  return G160_read_mem(&gpu, addr);
}

static void render(uint8_t mode) {
  G160_write_reg(&gpu, G160_MODE, mode);
  memset(pixels, 0x55, sizeof(pixels));
  G160_render(&gpu, pixels);
}

/* Counts the wrong pixels: a w * h area holds count equally wide colours, */
/* everything outside of it must have the colour rest */
static int wrong_pixels(int left, int top, int w, int h, const uint32_t *area,
                        int count, uint32_t rest) {
  int wrong = 0;
  for (int y = 0; y < G160_HEIGHT; y++) {
    for (int x = 0; x < G160_WIDTH; x++) {
      bool inside = x >= left && x < left + w && y >= top && y < top + h;
      uint32_t expected = inside ? area[(x - left) * count / w] : rest;
      wrong += pixels[y * G160_WIDTH + x] != expected;
    }
  }
  return wrong;
}

static void test_registers(void) {
  memset(&gpu, 0xAA, sizeof(gpu));
  G160_reset(&gpu);
  static const uint8_t defaults[16] = {0x16, 80,   0,    0,   0,
                                       0,    0,    0x0F, 0x0B, 0xDF};
  for (uint8_t reg = 0; reg < 16; reg++) {
    CHECK(G160_read_reg(&gpu, reg), defaults[reg]);
  }

  for (uint8_t reg = 0; reg < 16; reg++) {
    G160_write_reg(&gpu, reg, 0x40 + reg);
  }
  for (uint8_t reg = 0; reg < 16; reg++) {
    bool writable = reg >= G160_MODE && reg <= G160_PAL4B && reg != G160_STATUS;
    CHECK(G160_read_reg(&gpu, reg),
          writable ? 0x40 + reg : (reg == G160_ID ? 0x16 : 0));
  }
}

static void test_memory(void) {
  G160_reset(&gpu);
  for (uint8_t bank = 0; bank < 4; bank++) {
    poke_bank(bank, 0xFFF, 0x11 * (bank + 1));
  }
  poke_bank(G160_BANK_CRAM, 0x7FF, 0x77);
  for (uint8_t bank = 0; bank < 4; bank++) {
    CHECK(peek_bank(bank, 0xFFF), 0x11 * (bank + 1));
    CHECK(gpu.vram[bank * 0x1000 + 0xFFF], 0x11 * (bank + 1));
  }
  CHECK(peek_bank(G160_BANK_CRAM, 0x7FF), 0x77);

  /* The font ROM is read-only, the rest is unused */
  uint8_t old = peek_bank(G160_BANK_FONT, 'A' * 16 + 5);
  poke_bank(G160_BANK_FONT, 'A' * 16 + 5, (uint8_t)~old);
  CHECK(peek_bank(G160_BANK_FONT, 'A' * 16 + 5), old);
  CHECK(peek_bank(G160_BANK_FONT, 0x800), 0);
  poke_bank(G160_BANK_CRAM, 0x800, 0xFF);
  CHECK(peek_bank(G160_BANK_CRAM, 0x800), 0);
  poke_bank(0x04, 0, 0xFF);
  CHECK(peek_bank(0x04, 0), 0);
  poke_bank(G160_BANK_VRAM0, 0x1000, 0xFF);
  CHECK(peek_bank(G160_BANK_VRAM0, 0x1000), 0);
  CHECK(gpu.vram[0x1000], 0);
}

static void test_text(void) {
  /* Light red (12) on blue (1), row 3 of the character is 0xB1 */
  const uint32_t f = 0xFFFF5555;
  const uint32_t b = 0xFF0000AA;
  const uint32_t row[8] = {f, b, f, f, b, b, b, f};
  const uint32_t inverted[8] = {b, f, b, b, f, f, f, b};

  for (int cols = 40; cols <= 80; cols += 40) {
    int w = 640 / cols;
    int cell = 25 * cols - 1;

    /* Only the last cell is coloured, the attribute selects its font */
    G160_reset(&gpu);
    for (int line = 0; line < 16; line++) {
      poke_bank(G160_BANK_CRAM, 1 * 16 + line, 0xB1);
    }
    poke(cell, 0x01);
    poke(0x2000 + cell, 0x9C);
    render(cols);
    CHECK(wrong_pixels(640 - w, 384, w, 16, row, 8, BLACK), 0);

    /* Bit 7 of the character swaps the colours */
    poke(cell, 0x81);
    render(cols);
    CHECK(wrong_pixels(640 - w, 384, w, 16, inverted, 8, BLACK), 0);

    /* The attributes scroll together with the characters */
    G160_write_reg(&gpu, G160_SCROLL, 24);
    render(cols);
    CHECK(wrong_pixels(640 - w, 0, w, 16, inverted, 8, BLACK), 0);
    G160_write_reg(&gpu, G160_SCROLL, 255); /* 255 mod 25 = 5 */
    render(cols);
    CHECK(wrong_pixels(640 - w, 304, w, 16, inverted, 8, BLACK), 0);
  }

  /* The FONT register selects character RAM without the attribute bit */
  G160_reset(&gpu);
  poke_bank(G160_BANK_CRAM, 1 * 16 + 3, 0xF0);
  poke(0, 0x01);
  G160_write_reg(&gpu, G160_FONT, 1);
  render(80);
  CHECK(wrong_pixels(0, 3, 4, 1, (const uint32_t[]){WHITE}, 1, BLACK), 0);

  /* The lines of the font ROM are drawn in order */
  G160_reset(&gpu);
  poke(0, 'A');
  render(80);
  int wrong = 0;
  for (int line = 0; line < 16; line++) {
    uint8_t bits = peek_bank(G160_BANK_FONT, 'A' * 16 + line);
    for (int x = 0; x < 8; x++) {
      bool lit = (bits >> (7 - x)) & 1;
      wrong += pixels[line * G160_WIDTH + x] != (lit ? WHITE : BLACK);
    }
  }
  CHECK(wrong, 0);
}

static void test_colours(void) {
  static const uint32_t irgb[16] = {
      0xFF000000, 0xFF0000AA, 0xFF00AA00, 0xFF00AAAA, 0xFFAA0000, 0xFFAA00AA,
      0xFFAAAA00, 0xFFAAAAAA, 0xFF555555, 0xFF5555FF, 0xFF55FF55, 0xFF55FFFF,
      0xFFFF5555, 0xFFFF55FF, 0xFFFFFF55, 0xFFFFFFFF};

  G160_reset(&gpu);
  for (int i = 0; i < 16; i++) {
    poke(i, 0x80); /* Inverted empty character: only foreground */
    poke(0x2000 + i, i);
    poke(16 + i, 0x00); /* Empty character: only background */
    poke(0x2000 + 16 + i, (i & 7) << 4);
  }
  render(80);
  for (int i = 0; i < 16; i++) {
    CHECK(pixels[i * 8], irgb[i]);
    CHECK(pixels[(16 + i) * 8], irgb[i & 7]);
  }
}

static void test_graphics(void) {
  const uint32_t y = 0xFFFFFF55; /* 14 */
  const uint32_t g = 0xFF00AA00; /* 2 */
  const uint32_t pair[8] = {y, g, y, y, g, g, g, y};

  /* The last byte of each mode, colour 0 fills the rest of the screen */
  G160_reset(&gpu);
  memset(gpu.vram, 0, sizeof(gpu.vram));
  G160_write_reg(&gpu, G160_PAL2, 0x2E);
  G160_write_reg(&gpu, G160_SCROLL, 5); /* No effect */
  poke(0x1F3F, 0xB1);
  render(120);
  CHECK(wrong_pixels(624, 398, 16, 2, pair, 8, g), 0);

  poke(0x1F3F, 0);
  poke(0x3E7F, 0xB1);
  render(240);
  CHECK(wrong_pixels(632, 398, 8, 2, pair, 8, g), 0);

  G160_write_reg(&gpu, G160_PAL4A, 0x24);
  G160_write_reg(&gpu, G160_PAL4B, 0x9E);
  poke(0x3E7F, 0x1B); /* 0, 1, 2, 3 */
  const uint32_t quad[4] = {g, 0xFFAA0000, 0xFF5555FF, y};
  render(124);
  CHECK(wrong_pixels(632, 398, 8, 2, quad, 4, g), 0);

  render(99);
  CHECK(wrong_pixels(0, 0, 0, 0, NULL, 1, BLACK), 0);
}

static void test_frame(void) {
  G160_reset(&gpu);
  CHECK(G160_end_frame(&gpu), false);
  CHECK(G160_read_reg(&gpu, G160_STATUS), 1);
  CHECK(G160_read_reg(&gpu, G160_STATUS), 0);
  G160_write_reg(&gpu, G160_CTRL, 1);
  CHECK(G160_end_frame(&gpu), true);
}

int main(void) {
  test_registers();
  test_memory();
  test_text();
  test_colours();
  test_graphics();
  test_frame();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
