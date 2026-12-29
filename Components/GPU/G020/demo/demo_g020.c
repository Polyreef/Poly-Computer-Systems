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
| FILE        | demo_g020.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G020 emulator - test screens (needs SDL3)                 |
+-------------+---------------------------------------------------------------*/

#include "g020.h"

#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

static G020 gpu;
static uint32_t pixels[G020_WIDTH * G020_HEIGHT];

static void poke(uint16_t addr, uint8_t val) {
  G020_write_reg(&gpu, G020_BANK, addr / G020_WINDOW_SIZE);
  G020_write_mem(&gpu, addr % G020_WINDOW_SIZE, val);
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

static void show_text(int cols) {
  G020_reset(&gpu);
  G020_write_reg(&gpu, G020_MODE, cols);

  put_box(cols, 0, 0, cols, 25);
  put_text(cols, 2, 0, " Poly G020 ", 0x80);
  put_text(cols, 2, 2,
           cols == 80 ? "Mode 80: 80x25 text" : "Mode 40: 40x25 text", 0);
  put_text(cols, 2, 4, "The quick brown fox jumps over", 0);
  put_text(cols, 2, 5, "the lazy dog. 0123456789", 0);
  put_text(cols, 2, 7, "Inverted text", 0x80);
  put_text(cols, 2, 9, "Font ROM:", 0);
  put_charset(cols, 1, 10, 0);
  put_charset(cols, 21, 10, 0x80);
  put_text(cols, 2, 22, "1, 2, 3: Mode   Up, Down: Scroll", 0);
}

static void put_pixel(int x, int y) {
  if (x < 0 || x >= 320 || y < 0 || y >= 200) {
    return;
  }

  uint16_t addr = y * 40 + x / 8;
  G020_write_reg(&gpu, G020_BANK, addr / G020_WINDOW_SIZE);
  uint8_t val = G020_read_mem(&gpu, addr % G020_WINDOW_SIZE);
  G020_write_mem(&gpu, addr % G020_WINDOW_SIZE, val | (0x80 >> (x % 8)));
}

static void show_graphics(void) {
  G020_reset(&gpu);
  G020_write_reg(&gpu, G020_MODE, G020_MODE_120);

  for (int x = 0; x < 320; x++) {
    put_pixel(x, 0);
    put_pixel(x, 199);
    put_pixel(x, 150 + (int)(SDL_sinf(x * 0.06f) * 30));
  }
  for (int y = 0; y < 200; y++) {
    put_pixel(0, y);
    put_pixel(319, y);
  }

  /* A ball, shaded with an ordered dither pattern */
  static const int dither[4][4] = {
      {0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};
  for (int y = -45; y <= 45; y++) {
    for (int x = -45; x <= 45; x++) {
      float z2 = 45.0f * 45.0f - x * x - y * y;
      if (z2 < 0) {
        continue;
      }
      float light = (-x - y + SDL_sqrtf(z2)) / (45.0f * 1.75f);
      if (light * 16 > dither[y & 3][x & 3]) {
        put_pixel(80 + x, 60 + y);
      }
    }
  }

  for (int i = 0; i <= 100; i += 5) {
    for (int t = 0; t <= 100; t++) {
      put_pixel(190 + i * t / 100, 10 + i + (100 - i) * t / 100 - i * t / 100);
    }
  }
}

int main(int argc, char *argv[]) {
  (void)argc;
  (void)argv;

  SDL_Window *window = NULL;
  SDL_Renderer *renderer = NULL;
  if (!SDL_Init(SDL_INIT_VIDEO) ||
      !SDL_CreateWindowAndRenderer("Poly G020", G020_WIDTH, G020_HEIGHT,
                                   SDL_WINDOW_RESIZABLE, &window, &renderer)) {
    SDL_Log("SDL error: %s", SDL_GetError());
    return 1;
  }

  SDL_Texture *texture =
      SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888,
                        SDL_TEXTUREACCESS_STREAMING, G020_WIDTH, G020_HEIGHT);
  if (!texture) {
    SDL_Log("SDL error: %s", SDL_GetError());
    SDL_Quit();
    return 1;
  }
  SDL_SetTextureScaleMode(texture, SDL_SCALEMODE_NEAREST);
  SDL_SetRenderLogicalPresentation(renderer, G020_WIDTH, G020_HEIGHT,
                                   SDL_LOGICAL_PRESENTATION_LETTERBOX);

  show_text(80);

  bool running = true;
  while (running) {
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
      if (event.type == SDL_EVENT_QUIT) {
        running = false;
      } else if (event.type == SDL_EVENT_KEY_DOWN) {
        uint8_t scroll = G020_read_reg(&gpu, G020_SCROLL);
        switch (event.key.key) {
        case SDLK_1:
          show_text(40);
          break;
        case SDLK_2:
          show_text(80);
          break;
        case SDLK_3:
          show_graphics();
          break;
        case SDLK_UP:
          G020_write_reg(&gpu, G020_SCROLL, (scroll + 24) % 25);
          break;
        case SDLK_DOWN:
          G020_write_reg(&gpu, G020_SCROLL, (scroll + 1) % 25);
          break;
        case SDLK_ESCAPE:
          running = false;
          break;
        default:
          break;
        }
      }
    }

    G020_render(&gpu, pixels);
    SDL_UpdateTexture(texture, NULL, pixels, G020_WIDTH * sizeof(uint32_t));
    SDL_RenderClear(renderer);
    SDL_RenderTexture(renderer, texture, NULL, NULL);
    SDL_RenderPresent(renderer);
    SDL_Delay(16);
  }

  SDL_Quit();
  return 0;
}
