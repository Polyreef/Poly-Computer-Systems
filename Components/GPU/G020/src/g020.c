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
| FILE        | g020.c                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G020 emulator - source file                               |
+-------------+---------------------------------------------------------------*/

#include "g020.h"

#include <string.h>

#include "g020_font.h"

#define TEXT_ROWS 25
#define BLACK 0xFF000000u
#define WHITE 0xFFFFFFFFu

void G020_reset(G020 *gpu) {
  memset(gpu, 0, sizeof(*gpu));
  gpu->mode = G020_MODE_80;
}

uint8_t G020_read_reg(G020 *gpu, uint8_t reg) {
  switch (reg) {
  case G020_ID:
    return G020_ID_VALUE;
  case G020_MODE:
    return gpu->mode;
  case G020_BANK:
    return gpu->bank;
  case G020_FONT:
    return gpu->font;
  case G020_SCROLL:
    return gpu->scroll;
  case G020_CTRL:
    return gpu->ctrl;
  case G020_STATUS: {
    uint8_t status = gpu->status;
    gpu->status = 0;
    return status;
  }
  default:
    return 0;
  }
}

void G020_write_reg(G020 *gpu, uint8_t reg, uint8_t val) {
  switch (reg) {
  case G020_MODE:
    gpu->mode = val;
    break;
  case G020_BANK:
    gpu->bank = val;
    break;
  case G020_FONT:
    gpu->font = val;
    break;
  case G020_SCROLL:
    gpu->scroll = val;
    break;
  case G020_CTRL:
    gpu->ctrl = val;
    break;
  default:
    break;
  }
}

uint8_t G020_read_mem(const G020 *gpu, uint16_t addr) {
  if (addr >= G020_WINDOW_SIZE) {
    return 0;
  }

  switch (gpu->bank) {
  case G020_BANK_VRAM0:
  case G020_BANK_VRAM1:
    return gpu->vram[gpu->bank * G020_WINDOW_SIZE + addr];
  case G020_BANK_FONT:
    return addr < sizeof(G020_font) ? G020_font[addr] : 0;
  case G020_BANK_CRAM:
    return addr < G020_CRAM_SIZE ? gpu->cram[addr] : 0;
  default:
    return 0;
  }
}

void G020_write_mem(G020 *gpu, uint16_t addr, uint8_t val) {
  if (addr >= G020_WINDOW_SIZE) {
    return;
  }

  switch (gpu->bank) {
  case G020_BANK_VRAM0:
  case G020_BANK_VRAM1:
    gpu->vram[gpu->bank * G020_WINDOW_SIZE + addr] = val;
    break;
  case G020_BANK_CRAM:
    if (addr < G020_CRAM_SIZE) {
      gpu->cram[addr] = val;
    }
    break;
  default:
    break;
  }
}

bool G020_end_frame(G020 *gpu) {
  gpu->status |= 0x01;
  return gpu->ctrl & 0x01;
}

// Draws 8 pixels, each one is scaled to scale_x * 2 output pixels
static void draw_byte(uint32_t *out, uint8_t bits, int scale_x) {
  for (int x = 0; x < 8 * scale_x; x++) {
    uint32_t colour = (bits >> (7 - x / scale_x)) & 1 ? WHITE : BLACK;
    out[x] = colour;
    out[x + G020_WIDTH] = colour;
  }
}

static void render_text(const G020 *gpu, uint32_t *pixels, int cols) {
  const uint8_t *font = gpu->font & 0x01 ? gpu->cram : G020_font;
  int scale_x = G020_WIDTH / (cols * 8);

  for (int line = 0; line < TEXT_ROWS * 8; line++) {
    int row = (line / 8 + gpu->scroll) % TEXT_ROWS;
    uint32_t *out = pixels + line * 2 * G020_WIDTH;

    for (int col = 0; col < cols; col++) {
      uint8_t chr = gpu->vram[row * cols + col];
      uint8_t bits = font[(chr & 0x7F) * 8 + line % 8];
      if (chr & 0x80) {
        bits = ~bits;
      }
      draw_byte(out + col * 8 * scale_x, bits, scale_x);
    }
  }
}

static void render_graphics(const G020 *gpu, uint32_t *pixels) {
  for (int line = 0; line < 200; line++) {
    uint32_t *out = pixels + line * 2 * G020_WIDTH;

    for (int col = 0; col < 40; col++) {
      draw_byte(out + col * 16, gpu->vram[line * 40 + col], 2);
    }
  }
}

void G020_render(const G020 *gpu, uint32_t *pixels) {
  switch (gpu->mode) {
  case G020_MODE_40:
    render_text(gpu, pixels, 40);
    break;
  case G020_MODE_80:
    render_text(gpu, pixels, 80);
    break;
  case G020_MODE_120:
    render_graphics(gpu, pixels);
    break;
  default:
    for (int i = 0; i < G020_WIDTH * G020_HEIGHT; i++) {
      pixels[i] = BLACK;
    }
    break;
  }
}
