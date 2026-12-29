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
| FILE        | p08.h                                                          |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - header file                                |
+-------------+---------------------------------------------------------------*/

#ifndef P08_H
#define P08_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "c080.h"
#include "g020.h"
#include "g160.h"

#define P08_CLOCK_HZ 1000000
#define P08_FRAME_HZ 60

#define P08_WIDTH 640
#define P08_HEIGHT 400

#define P08_AUTO_ROM 0x0000
#define P08_MAIN_RAM 0x2000
#define P08_HIGH_RAM 0xA000
#define P08_DEVICES 0xC000
#define P08_VIDEO 0xD000
#define P08_AUTO_RAM 0xE000

#define P08_AUTO_ROM_SIZE 0x2000
#define P08_MAIN_RAM_SIZE 0x8000
#define P08_AUTO_RAM_SIZE 0x2000
#define P08_BANK_SIZE 0x2000
#define P08_BANK_COUNT 16

#define P08_KEY_BUFFER 16

#define P08_DRIVE_COUNT 2
#define P08_SECTOR_SIZE 512
#define P08_SECTOR_COUNT 720
#define P08_DISK_SIZE (P08_SECTOR_COUNT * P08_SECTOR_SIZE)
#define P08_SECTOR_CYCLES 20000 // 20 ms

#define P08_SETUP_SIZE 256

typedef enum P08_Model {
  P08_MODEL_1 = 1, // G020, no High RAM
  P08_MODEL_2 = 2, // G160, 128K High RAM
} P08_Model;

typedef enum P08_Irq {
  P08_IRQ_FRAME = 1,
  P08_IRQ_KEYBOARD = 2,
  P08_IRQ_TIMER = 3,
  P08_IRQ_DISK = 5,
} P08_Irq;

typedef enum P08_Key {
  P08_KEY_BACKSPACE = 0x08,
  P08_KEY_TAB = 0x09,
  P08_KEY_ENTER = 0x0A,
  P08_KEY_ESCAPE = 0x1B,
  P08_KEY_DELETE = 0x7F,
  P08_KEY_UP = 0x80,
  P08_KEY_DOWN = 0x81,
  P08_KEY_LEFT = 0x82,
  P08_KEY_RIGHT = 0x83,
  P08_KEY_HOME = 0x84,
  P08_KEY_END = 0x85,
  P08_KEY_PAGE_UP = 0x86,
  P08_KEY_PAGE_DOWN = 0x87,
  P08_KEY_F1 = 0x91,
} P08_Key;

typedef enum P08_Mod {
  P08_MOD_SHIFT = 0x01,
  P08_MOD_CONTROL = 0x02,
  P08_MOD_ALT = 0x04,
} P08_Mod;

typedef struct P08_Drive {
  uint8_t data[P08_DISK_SIZE];
  bool inserted;
  bool protected; // The disk cannot be written
  bool changed;   // Set when a sector is written
} P08_Drive;

typedef struct P08 {
  P08_Model model;

  C080 cpu;
  G020 g020; // Model 1
  G160 g160; // Model 2

  uint8_t auto_rom[P08_AUTO_ROM_SIZE];
  uint8_t main_ram[P08_MAIN_RAM_SIZE];
  uint8_t high_ram[P08_BANK_COUNT * P08_BANK_SIZE];
  uint8_t auto_ram[P08_AUTO_RAM_SIZE];

  uint64_t cycles;
  uint64_t frames;

  uint8_t bank;

  uint8_t timer;
  uint8_t timer_ctrl;
  uint8_t timer_status;
  uint64_t timer_end; // In cycles

  uint8_t keys[P08_KEY_BUFFER];
  uint8_t key_count;
  uint8_t key_ctrl;
  uint8_t key_mods;

  P08_Drive drives[P08_DRIVE_COUNT];
  uint8_t disk_drive;
  uint16_t disk_sector;
  uint8_t disk_command; // 0 if the controller is not busy
  bool disk_error;
  uint8_t disk_ctrl;
  uint8_t disk_buffer[P08_SECTOR_SIZE];
  uint16_t disk_position;
  uint64_t disk_end; // In cycles

  uint8_t setup[P08_SETUP_SIZE]; // Battery-backed
  bool setup_changed;            // Set when it is written
} P08;

// Turns the computer on, the AUTO ROM is empty
void P08_init(P08 *p08, P08_Model model);
void P08_reset(P08 *p08);

// Turns it off and on: clears the RAM, keeps the disks and the setup memory
void P08_power_cycle(P08 *p08);

// Returns false if the data is too big
bool P08_load_rom(P08 *p08, const uint8_t *data, size_t size);

// Returns false if the size is not P08_DISK_SIZE
bool P08_insert_disk(P08 *p08, int drive, const uint8_t *data, size_t size,
                     bool protected);
void P08_eject_disk(P08 *p08, int drive);

// The key is an ASCII character or a P08_Key
void P08_press_key(P08 *p08, uint8_t key);
void P08_set_mods(P08 *p08, uint8_t mods);

// Runs the computer until the end of the frame
void P08_run_frame(P08 *p08);

// Draws the screen as P08_WIDTH * P08_HEIGHT 0xAARRGGBB pixels
void P08_render(const P08 *p08, uint32_t *pixels);

// Used by the CPU, each call takes a cycle
uint8_t P08_read(void *ctx, uint16_t addr);
void P08_write(void *ctx, uint16_t addr, uint8_t val);

#endif // P08_H
