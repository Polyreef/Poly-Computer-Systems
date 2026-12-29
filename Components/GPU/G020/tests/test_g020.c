/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |    ____     ___     ____      ___    |                   |
|                   |   / ___|   / _ \   |___ \    / _ \   |                   |
|                   |  | |  _   | | | |    __) |  | | | |  |                   |
|                   |  | |_| |  | |_| |   / __/   | |_| |  |                   |
|                   |   \____|   \___/   |_____|   \___/   |                   |
|                   |                                      |                   |
|                   |               EMULATOR               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | test_g020.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G020 emulator - test program                              |
+-------------+---------------------------------------------------------------*/

#include "g020.h"

#include <stdio.h>
#include <string.h>

static G020 gpu;
static uint32_t pixels[G020_WIDTH * G020_HEIGHT];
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

static void poke(uint8_t bank, uint16_t addr, uint8_t val) {
  G020_write_reg(&gpu, G020_BANK, bank);
  G020_write_mem(&gpu, addr, val);
}

static uint8_t peek(uint8_t bank, uint16_t addr) {
  G020_write_reg(&gpu, G020_BANK, bank);
  return G020_read_mem(&gpu, addr);
}

static void render(uint8_t mode) {
  G020_write_reg(&gpu, G020_MODE, mode);
  memset(pixels, 0x55, sizeof(pixels));
  G020_render(&gpu, pixels);
}

/* Counts the wrong output pixels, only the given 8 pixels may be lit */
static int wrong_pixels(int left, int top, int scale_x, uint8_t bits) {
  int wrong = 0;
  for (int y = 0; y < G020_HEIGHT; y++) {
    for (int x = 0; x < G020_WIDTH; x++) {
      int col = (x - left) / scale_x;
      bool inside = x >= left && col < 8 && y >= top && y < top + 2;
      bool lit = inside && ((bits >> (7 - col)) & 1);
      wrong += pixels[y * G020_WIDTH + x] != (lit ? 0xFFFFFFFF : 0xFF000000);
    }
  }
  return wrong;
}

static void test_registers(void) {
  memset(&gpu, 0xAA, sizeof(gpu));
  G020_reset(&gpu);
  CHECK(G020_read_reg(&gpu, G020_ID), 0x02);
  CHECK(G020_read_reg(&gpu, G020_MODE), 80);
  for (uint8_t reg = G020_BANK; reg < 16; reg++) {
    CHECK(G020_read_reg(&gpu, reg), 0);
  }

  for (uint8_t reg = 0; reg < 16; reg++) {
    G020_write_reg(&gpu, reg, 0x40 + reg);
  }
  CHECK(G020_read_reg(&gpu, G020_ID), 0x02);
  for (uint8_t reg = G020_MODE; reg <= G020_CTRL; reg++) {
    CHECK(G020_read_reg(&gpu, reg), 0x40 + reg);
  }
  for (uint8_t reg = G020_STATUS; reg < 16; reg++) {
    CHECK(G020_read_reg(&gpu, reg), 0);
  }
}

static void test_memory(void) {
  G020_reset(&gpu);
  poke(G020_BANK_VRAM0, 0xFFF, 0x11);
  poke(G020_BANK_VRAM1, 0xFFF, 0x22);
  poke(G020_BANK_CRAM, 0x3FF, 0x33);
  CHECK(peek(G020_BANK_VRAM0, 0xFFF), 0x11);
  CHECK(peek(G020_BANK_VRAM1, 0xFFF), 0x22);
  CHECK(peek(G020_BANK_CRAM, 0x3FF), 0x33);
  CHECK(gpu.vram[0x0FFF], 0x11);
  CHECK(gpu.vram[0x1FFF], 0x22);

  /* The font ROM is read-only, the rest is unused */
  uint8_t old = peek(G020_BANK_FONT, 'A' * 8);
  poke(G020_BANK_FONT, 'A' * 8, (uint8_t)~old);
  CHECK(peek(G020_BANK_FONT, 'A' * 8), old);
  CHECK(peek(G020_BANK_FONT, 0x400), 0);
  poke(G020_BANK_CRAM, 0x400, 0xFF);
  CHECK(peek(G020_BANK_CRAM, 0x400), 0);
  poke(0x02, 0, 0xFF);
  CHECK(peek(0x02, 0), 0);
  poke(G020_BANK_VRAM0, 0x1000, 0xFF);
  CHECK(peek(G020_BANK_VRAM0, 0x1000), 0);
  CHECK(gpu.vram[0x1000], 0);
}

static void test_text(void) {
  for (int cols = 40; cols <= 80; cols += 40) {
    int scale_x = 80 / cols;

    /* Character 1 has a single lit row, in the last cell of the screen */
    G020_reset(&gpu);
    poke(G020_BANK_CRAM, 1 * 8 + 3, 0xB1);
    poke(G020_BANK_VRAM0, 25 * cols - 1, 0x01);
    G020_write_reg(&gpu, G020_FONT, 1);
    render(cols);
    CHECK(wrong_pixels(640 - 8 * scale_x, (24 * 8 + 3) * 2, scale_x, 0xB1), 0);

    /* Scrolling moves it up, the rows wrap around */
    G020_write_reg(&gpu, G020_SCROLL, 24);
    render(cols);
    CHECK(wrong_pixels(640 - 8 * scale_x, 3 * 2, scale_x, 0xB1), 0);
    G020_write_reg(&gpu, G020_SCROLL, 255); /* 255 mod 25 = 5 */
    render(cols);
    CHECK(wrong_pixels(640 - 8 * scale_x, (19 * 8 + 3) * 2, scale_x, 0xB1), 0);
  }

  /* Bit 7 inverts */
  G020_reset(&gpu);
  for (int row = 0; row < 8; row++) {
    poke(G020_BANK_CRAM, 1 * 8 + row, row == 0 ? 0x4E : 0xFF);
  }
  poke(G020_BANK_VRAM0, 0, 0x81);
  G020_write_reg(&gpu, G020_FONT, 1);
  render(80);
  CHECK(wrong_pixels(0, 0, 1, 0xB1), 0);

  /* An empty screen is black with the font ROM */
  G020_reset(&gpu);
  render(80);
  CHECK(wrong_pixels(0, 0, 1, 0), 0);
}

static void test_graphics(void) {
  G020_reset(&gpu);
  G020_write_reg(&gpu, G020_SCROLL, 5); /* No effect */
  poke(G020_BANK_VRAM1, 0xF3F, 0xB1);
  render(120);
  CHECK(wrong_pixels(624, 398, 2, 0xB1), 0);

  render(99);
  CHECK(wrong_pixels(0, 0, 1, 0), 0);
}

static void test_frame(void) {
  G020_reset(&gpu);
  CHECK(G020_end_frame(&gpu), false);
  CHECK(G020_read_reg(&gpu, G020_STATUS), 1);
  CHECK(G020_read_reg(&gpu, G020_STATUS), 0);
  G020_write_reg(&gpu, G020_CTRL, 1);
  CHECK(G020_end_frame(&gpu), true);
}

int main(void) {
  test_registers();
  test_memory();
  test_text();
  test_graphics();
  test_frame();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
