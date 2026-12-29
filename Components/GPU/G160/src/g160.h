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
| FILE        | g160.h                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G160 emulator - header file                               |
+-------------+---------------------------------------------------------------*/

#ifndef G160_H
#define G160_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define G160_ID_VALUE 0x16

#define G160_WIDTH 640
#define G160_HEIGHT 400

#define G160_VRAM_SIZE 0x4000
#define G160_CRAM_SIZE 0x0800
#define G160_WINDOW_SIZE 0x1000

// Start of the attribute grid in the video RAM (text modes)
#define G160_ATTRIBUTES 0x2000

typedef enum G160_Register {
  G160_ID = 0x0,
  G160_MODE = 0x1,
  G160_BANK = 0x2,
  G160_FONT = 0x3,
  G160_SCROLL = 0x4,
  G160_CTRL = 0x5,
  G160_STATUS = 0x6,
  G160_PAL2 = 0x7,
  G160_PAL4A = 0x8,
  G160_PAL4B = 0x9,
} G160_Register;

typedef enum G160_Mode {
  G160_MODE_40 = 40,   // 40x25 text
  G160_MODE_80 = 80,   // 80x25 text
  G160_MODE_120 = 120, // 320x200 2-colour graphics
  G160_MODE_124 = 124, // 320x200 4-colour graphics
  G160_MODE_240 = 240, // 640x200 2-colour graphics
} G160_Mode;

typedef enum G160_Bank {
  G160_BANK_VRAM0 = 0x00,
  G160_BANK_VRAM1 = 0x01,
  G160_BANK_VRAM2 = 0x02,
  G160_BANK_VRAM3 = 0x03,
  G160_BANK_FONT = 0x10,
  G160_BANK_CRAM = 0x11,
} G160_Bank;

typedef struct G160 {
  uint8_t mode;
  uint8_t bank;
  uint8_t font;
  uint8_t scroll;
  uint8_t ctrl;
  uint8_t status;
  uint8_t pal2;
  uint8_t pal4a;
  uint8_t pal4b;

  uint8_t vram[G160_VRAM_SIZE];
  uint8_t cram[G160_CRAM_SIZE];
} G160;

void G160_reset(G160 *gpu);

uint8_t G160_read_reg(G160 *gpu, uint8_t reg);
void G160_write_reg(G160 *gpu, uint8_t reg, uint8_t val);

// The address is relative to the start of the memory window
uint8_t G160_read_mem(const G160 *gpu, uint16_t addr);
void G160_write_mem(G160 *gpu, uint16_t addr, uint8_t val);

// Ends the frame, returns true if an interrupt is requested
bool G160_end_frame(G160 *gpu);

// Draws the screen as G160_WIDTH * G160_HEIGHT 0xAARRGGBB pixels
void G160_render(const G160 *gpu, uint32_t *pixels);

#ifdef __cplusplus
}
#endif

#endif // G160_H
