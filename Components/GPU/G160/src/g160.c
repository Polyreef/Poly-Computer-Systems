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
| FILE        | g160.c                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G160 emulator - source file                               |
+-------------+---------------------------------------------------------------*/

#include "g160.h"

#include <string.h>

#include "g160_font.h"

#define TEXT_ROWS 25
#define CHAR_HEIGHT 16
#define BLACK 0xFF000000u

static const uint32_t colours[16] = {
    0xFF000000, 0xFF0000AA, 0xFF00AA00, 0xFF00AAAA, 0xFFAA0000, 0xFFAA00AA,
    0xFFAAAA00, 0xFFAAAAAA, 0xFF555555, 0xFF5555FF, 0xFF55FF55, 0xFF55FFFF,
    0xFFFF5555, 0xFFFF55FF, 0xFFFFFF55, 0xFFFFFFFF,
};

void G160_reset(G160 *gpu) {
  memset(gpu, 0, sizeof(*gpu));
  gpu->mode = G160_MODE_80;
  gpu->pal2 = 0x0F;
  gpu->pal4a = 0x0B;
  gpu->pal4b = 0xDF;

  // White on black, so the programs of the G020 look the same
  memset(gpu->vram + G160_ATTRIBUTES, 0x0F, 80 * TEXT_ROWS);
}

uint8_t G160_read_reg(G160 *gpu, uint8_t reg) {
  switch (reg) {
  case G160_ID:
    return G160_ID_VALUE;
  case G160_MODE:
    return gpu->mode;
  case G160_BANK:
    return gpu->bank;
  case G160_FONT:
    return gpu->font;
  case G160_SCROLL:
    return gpu->scroll;
  case G160_CTRL:
    return gpu->ctrl;
  case G160_STATUS: {
    uint8_t status = gpu->status;
    gpu->status = 0;
    return status;
  }
  case G160_PAL2:
    return gpu->pal2;
  case G160_PAL4A:
    return gpu->pal4a;
  case G160_PAL4B:
    return gpu->pal4b;
  default:
    return 0;
  }
}

void G160_write_reg(G160 *gpu, uint8_t reg, uint8_t val) {
  switch (reg) {
  case G160_MODE:
    gpu->mode = val;
    break;
  case G160_BANK:
    gpu->bank = val;
    break;
  case G160_FONT:
    gpu->font = val;
    break;
  case G160_SCROLL:
    gpu->scroll = val;
    break;
  case G160_CTRL:
    gpu->ctrl = val;
    break;
  case G160_PAL2:
    gpu->pal2 = val;
    break;
  case G160_PAL4A:
    gpu->pal4a = val;
    break;
  case G160_PAL4B:
    gpu->pal4b = val;
    break;
  default:
    break;
  }
}

uint8_t G160_read_mem(const G160 *gpu, uint16_t addr) {
  if (addr >= G160_WINDOW_SIZE) {
    return 0;
  }

  switch (gpu->bank) {
  case G160_BANK_VRAM0:
  case G160_BANK_VRAM1:
  case G160_BANK_VRAM2:
  case G160_BANK_VRAM3:
    return gpu->vram[gpu->bank * G160_WINDOW_SIZE + addr];
  case G160_BANK_FONT:
    return addr < sizeof(G160_font) ? G160_font[addr] : 0;
  case G160_BANK_CRAM:
    return addr < G160_CRAM_SIZE ? gpu->cram[addr] : 0;
  default:
    return 0;
  }
}

void G160_write_mem(G160 *gpu, uint16_t addr, uint8_t val) {
  if (addr >= G160_WINDOW_SIZE) {
    return;
  }

  switch (gpu->bank) {
  case G160_BANK_VRAM0:
  case G160_BANK_VRAM1:
  case G160_BANK_VRAM2:
  case G160_BANK_VRAM3:
    gpu->vram[gpu->bank * G160_WINDOW_SIZE + addr] = val;
    break;
  case G160_BANK_CRAM:
    if (addr < G160_CRAM_SIZE) {
      gpu->cram[addr] = val;
    }
    break;
  default:
    break;
  }
}

bool G160_end_frame(G160 *gpu) {
  gpu->status |= 0x01;
  return gpu->ctrl & 0x01;
}

static void render_text(const G160 *gpu, uint32_t *pixels, int cols) {
  int scale_x = G160_WIDTH / (cols * 8);

  for (int line = 0; line < TEXT_ROWS * CHAR_HEIGHT; line++) {
    int row = (line / CHAR_HEIGHT + gpu->scroll) % TEXT_ROWS;
    uint32_t *out = pixels + line * G160_WIDTH;

    for (int col = 0; col < cols; col++) {
      uint8_t chr = gpu->vram[row * cols + col];
      uint8_t attr = gpu->vram[G160_ATTRIBUTES + row * cols + col];

      bool custom = (gpu->font & 0x01) || (attr & 0x80);
      const uint8_t *font = custom ? gpu->cram : G160_font;
      uint8_t bits = font[(chr & 0x7F) * CHAR_HEIGHT + line % CHAR_HEIGHT];
      if (chr & 0x80) {
        bits = ~bits;
      }

      uint32_t back = colours[(attr >> 4) & 0x07];
      uint32_t fore = colours[attr & 0x0F];
      for (int x = 0; x < 8 * scale_x; x++) {
        *out++ = (bits >> (7 - x / scale_x)) & 1 ? fore : back;
      }
    }
  }
}

// Draws 200 lines, each one is scaled to 2 output lines
static void render_graphics(const G160 *gpu, uint32_t *pixels, int width,
                            int pixel_bits, const uint32_t *palette) {
  int scale_x = G160_WIDTH / width;
  int byte_pixels = 8 / pixel_bits;
  int line_bytes = width / byte_pixels;
  uint8_t mask = (1 << pixel_bits) - 1;

  for (int line = 0; line < G160_HEIGHT / 2; line++) {
    const uint8_t *src = gpu->vram + line * line_bytes;
    uint32_t *out = pixels + line * 2 * G160_WIDTH;

    for (int x = 0; x < G160_WIDTH; x++) {
      int pixel = x / scale_x;
      int shift = 8 - pixel_bits * (pixel % byte_pixels + 1);
      out[x] = palette[(src[pixel / byte_pixels] >> shift) & mask];
    }
    memcpy(out + G160_WIDTH, out, G160_WIDTH * sizeof(*out));
  }
}

void G160_render(const G160 *gpu, uint32_t *pixels) {
  const uint32_t palette2[2] = {
      colours[gpu->pal2 >> 4],
      colours[gpu->pal2 & 0x0F],
  };
  const uint32_t palette4[4] = {
      colours[gpu->pal4a >> 4],
      colours[gpu->pal4a & 0x0F],
      colours[gpu->pal4b >> 4],
      colours[gpu->pal4b & 0x0F],
  };

  switch (gpu->mode) {
  case G160_MODE_40:
    render_text(gpu, pixels, 40);
    break;
  case G160_MODE_80:
    render_text(gpu, pixels, 80);
    break;
  case G160_MODE_120:
    render_graphics(gpu, pixels, 320, 1, palette2);
    break;
  case G160_MODE_124:
    render_graphics(gpu, pixels, 320, 2, palette4);
    break;
  case G160_MODE_240:
    render_graphics(gpu, pixels, 640, 1, palette2);
    break;
  default:
    for (int i = 0; i < G160_WIDTH * G160_HEIGHT; i++) {
      pixels[i] = BLACK;
    }
    break;
  }
}
