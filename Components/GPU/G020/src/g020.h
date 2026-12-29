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
| FILE        | g020.h                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly G020 emulator - header file                               |
+-------------+---------------------------------------------------------------*/

#ifndef G020_H
#define G020_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define G020_ID_VALUE 0x02

#define G020_WIDTH 640
#define G020_HEIGHT 400

#define G020_VRAM_SIZE 0x2000
#define G020_CRAM_SIZE 0x0400
#define G020_WINDOW_SIZE 0x1000

typedef enum G020_Register {
  G020_ID = 0x0,
  G020_MODE = 0x1,
  G020_BANK = 0x2,
  G020_FONT = 0x3,
  G020_SCROLL = 0x4,
  G020_CTRL = 0x5,
  G020_STATUS = 0x6,
} G020_Register;

typedef enum G020_Mode {
  G020_MODE_40 = 40,   // 40x25 text
  G020_MODE_80 = 80,   // 80x25 text
  G020_MODE_120 = 120, // 320x200 graphics
} G020_Mode;

typedef enum G020_Bank {
  G020_BANK_VRAM0 = 0x00,
  G020_BANK_VRAM1 = 0x01,
  G020_BANK_FONT = 0x10,
  G020_BANK_CRAM = 0x11,
} G020_Bank;

typedef struct G020 {
  uint8_t mode;
  uint8_t bank;
  uint8_t font;
  uint8_t scroll;
  uint8_t ctrl;
  uint8_t status;

  uint8_t vram[G020_VRAM_SIZE];
  uint8_t cram[G020_CRAM_SIZE];
} G020;

void G020_reset(G020 *gpu);

uint8_t G020_read_reg(G020 *gpu, uint8_t reg);
void G020_write_reg(G020 *gpu, uint8_t reg, uint8_t val);

// The address is relative to the start of the memory window
uint8_t G020_read_mem(const G020 *gpu, uint16_t addr);
void G020_write_mem(G020 *gpu, uint16_t addr, uint8_t val);

// Ends the frame, returns true if an interrupt is requested
bool G020_end_frame(G020 *gpu);

// Draws the screen as G020_WIDTH * G020_HEIGHT 0xAARRGGBB pixels
void G020_render(const G020 *gpu, uint32_t *pixels);

#ifdef __cplusplus
}
#endif

#endif // G020_H
