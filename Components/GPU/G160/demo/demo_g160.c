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
| FILE        | demo_g160.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G160 emulator - test screens (needs SDL3)                 |
+-------------+---------------------------------------------------------------*/

#include "g160.h"

#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

static G160 gpu;
static uint32_t pixels[G160_WIDTH * G160_HEIGHT];

static void poke(uint16_t addr, uint8_t val) {
  G160_write_reg(&gpu, G160_BANK, addr / G160_WINDOW_SIZE);
  G160_write_mem(&gpu, addr % G160_WINDOW_SIZE, val);
}

static void put_text(int cols, int x, int y, const char *text, uint8_t invert) {
  for (int i = 0; text[i]; i++) {
    poke(y * cols + x + i, (uint8_t)text[i] | invert);
  }
}

static void put_box(int cols, int x, int y, int w, int h) {
  for (int i = 1; i < w - 1; i++) {
    poke(y * cols + x + i, 0x10);
    poke((y + h - 1) * cols + x + i, 0x10);
  }
  for (int i = 1; i < h - 1; i++) {
    poke((y + i) * cols + x, 0x11);
    poke((y + i) * cols + x + w - 1, 0x11);
  }
  poke(y * cols + x, 0x14);
  poke(y * cols + x + w - 1, 0x12);
  poke((y + h - 1) * cols + x, 0x15);
  poke((y + h - 1) * cols + x + w - 1, 0x13);
}

static void put_charset(int cols, int x, int y, uint8_t invert) {
  put_box(cols, x, y, 18, 10);
  for (int i = 0; i < 128; i++) {
    poke((y + 1 + i / 16) * cols + x + 1 + i % 16, i | invert);
  }
}

static void put_colour(int cols, int x, int y, int w, int h, uint8_t attr) {
  for (int row = y; row < y + h; row++) {
    for (int col = x; col < x + w; col++) {
      poke(G160_ATTRIBUTES + row * cols + col, attr);
    }
  }
}

/* A smiley in the character RAM */
static void load_custom_character(void) {
  static const uint8_t smiley[16] = {0x00, 0x3C, 0x42, 0x81, 0x81, 0xA5,
                                     0xA5, 0x81, 0x81, 0xA5, 0x99, 0x81,
                                     0x42, 0x3C, 0x00, 0x00};
  G160_write_reg(&gpu, G160_BANK, G160_BANK_CRAM);
  for (int line = 0; line < 16; line++) {
    G160_write_mem(&gpu, line, smiley[line]);
  }
}

static void show_text(int cols) {
  G160_reset(&gpu);
  G160_write_reg(&gpu, G160_MODE, cols);
  load_custom_character();

  put_colour(cols, 0, 0, cols, 25, 0x1F);
  put_box(cols, 0, 0, cols, 25);
  put_text(cols, 2, 0, " Poly G160 ", 0x80);
  put_text(cols, 2, 2,
           cols == 80 ? "Mode 80: 80x25 text" : "Mode 40: 40x25 text", 0);
  put_colour(cols, 2, 2, 8, 1, 0x1E);
  put_text(cols, 2, 4, "The quick brown fox jumps over", 0);
  put_text(cols, 2, 5, "the lazy dog. 0123456789", 0);
  put_text(cols, 2, 7, "Inverted text", 0x80);
  put_text(cols, 17, 7, "Custom:", 0);
  put_colour(cols, 25, 7, 6, 1, 0x9E);
  put_text(cols, 2, 9, "Font ROM:", 0);
  put_charset(cols, 1, 10, 0);
  put_colour(cols, 1, 10, 18, 10, 0x0A);

  /* Every foreground on every background */
  put_text(cols, 21, 9, "Colours:", 0);
  put_box(cols, 21, 10, 18, 10);
  for (int back = 0; back < 8; back++) {
    for (int fore = 0; fore < 16; fore++) {
      poke((11 + back) * cols + 22 + fore, 'A' + fore);
      poke(G160_ATTRIBUTES + (11 + back) * cols + 22 + fore, back << 4 | fore);
    }
  }
  put_text(cols, 2, 22, "1 - 5: Mode   Up, Down: Scroll", 0);
}

/* Sets a pixel in the current graphics mode */
static void put_pixel(int x, int y, uint8_t colour) {
  int bits = gpu.mode == G160_MODE_124 ? 2 : 1;
  int width = gpu.mode == G160_MODE_240 ? 640 : 320;
  if (x < 0 || x >= width || y < 0 || y >= 200) {
    return;
  }

  int bit = (y * width + x) * bits;
  uint16_t addr = bit / 8;
  int shift = 8 - bits - bit % 8;
  uint8_t mask = ((1 << bits) - 1) << shift;
  G160_write_reg(&gpu, G160_BANK, addr / G160_WINDOW_SIZE);
  uint8_t val = G160_read_mem(&gpu, addr % G160_WINDOW_SIZE);
  val = (val & ~mask) | ((colour << shift) & mask);
  G160_write_mem(&gpu, addr % G160_WINDOW_SIZE, val);
}

static void show_graphics(uint8_t mode) {
  G160_reset(&gpu);
  G160_write_reg(&gpu, G160_MODE, mode);
  for (int bank = 0; bank < 4; bank++) {
    G160_write_reg(&gpu, G160_BANK, bank);
    for (int addr = 0; addr < G160_WINDOW_SIZE; addr++) {
      G160_write_mem(&gpu, addr, 0);
    }
  }
  if (mode == G160_MODE_120) {
    G160_write_reg(&gpu, G160_PAL2, 0x1E); /* Yellow on blue */
  } else if (mode == G160_MODE_240) {
    G160_write_reg(&gpu, G160_PAL2, 0x0A); /* Light green on black */
  }

  int width = mode == G160_MODE_240 ? 640 : 320;
  int wide = width / 320; /* Mode 240 has twice as many pixels in a row */
  int levels = mode == G160_MODE_124 ? 3 : 1;

  for (int x = 0; x < width; x++) {
    put_pixel(x, 0, levels);
    put_pixel(x, 199, levels);
    put_pixel(x, 150 + (int)(SDL_sinf(x * 0.06f / wide) * 30), 1);
    put_pixel(x, 150 + (int)(SDL_cosf(x * 0.06f / wide) * 30), levels - 1);
  }
  for (int y = 0; y < 200; y++) {
    put_pixel(0, y, levels);
    put_pixel(width - 1, y, levels);
  }

  /* A ball, shaded with an ordered dither pattern */
  static const int dither[4][4] = {
      {0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};
  for (int y = -45; y <= 45; y++) {
    for (int x = -45 * wide; x <= 45 * wide; x++) {
      float fx = (float)x / wide;
      float z2 = 45.0f * 45.0f - fx * fx - y * y;
      if (z2 < 0) {
        continue;
      }
      float light = (-fx - y + SDL_sqrtf(z2)) / (45.0f * 1.75f);
      if (light < 0) {
        light = 0;
      }
      int level = (int)(light * levels * 16 + 15 - dither[y & 3][x & 3]) / 16;
      put_pixel(80 * wide + x, 60 + y, level > levels ? levels : level);
    }
  }

  for (int i = 0; i <= 100; i += 5) {
    int steps = 100 * wide;
    for (int t = 0; t <= steps; t++) {
      put_pixel(190 * wide + i * t / 100, 10 + i + (100 - 2 * i) * t / steps,
                1 + i / 5 % levels);
    }
  }
}

int main(int argc, char *argv[]) {
  (void)argc;
  (void)argv;

  SDL_Window *window = NULL;
  SDL_Renderer *renderer = NULL;
  if (!SDL_Init(SDL_INIT_VIDEO) ||
      !SDL_CreateWindowAndRenderer("Poly G160", G160_WIDTH, G160_HEIGHT,
                                   SDL_WINDOW_RESIZABLE, &window, &renderer)) {
    SDL_Log("SDL error: %s", SDL_GetError());
    return 1;
  }

  SDL_Texture *texture =
      SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888,
                        SDL_TEXTUREACCESS_STREAMING, G160_WIDTH, G160_HEIGHT);
  if (!texture) {
    SDL_Log("SDL error: %s", SDL_GetError());
    SDL_Quit();
    return 1;
  }
  SDL_SetTextureScaleMode(texture, SDL_SCALEMODE_NEAREST);
  SDL_SetRenderLogicalPresentation(renderer, G160_WIDTH, G160_HEIGHT,
                                   SDL_LOGICAL_PRESENTATION_LETTERBOX);

  show_text(80);

  bool running = true;
  while (running) {
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
      if (event.type == SDL_EVENT_QUIT) {
        running = false;
      } else if (event.type == SDL_EVENT_KEY_DOWN) {
        uint8_t scroll = G160_read_reg(&gpu, G160_SCROLL);
        switch (event.key.key) {
        case SDLK_1:
          show_text(40);
          break;
        case SDLK_2:
          show_text(80);
          break;
        case SDLK_3:
          show_graphics(G160_MODE_120);
          break;
        case SDLK_4:
          show_graphics(G160_MODE_124);
          break;
        case SDLK_5:
          show_graphics(G160_MODE_240);
          break;
        case SDLK_UP:
          G160_write_reg(&gpu, G160_SCROLL, (scroll + 24) % 25);
          break;
        case SDLK_DOWN:
          G160_write_reg(&gpu, G160_SCROLL, (scroll + 1) % 25);
          break;
        case SDLK_ESCAPE:
          running = false;
          break;
        default:
          break;
        }
      }
    }

    G160_render(&gpu, pixels);
    SDL_UpdateTexture(texture, NULL, pixels, G160_WIDTH * sizeof(uint32_t));
    SDL_RenderClear(renderer);
    SDL_RenderTexture(renderer, texture, NULL, NULL);
    SDL_RenderPresent(renderer);
    SDL_Delay(16);
  }

  SDL_Quit();
  return 0;
}
