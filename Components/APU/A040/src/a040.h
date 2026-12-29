/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |      _       ___    _  _      ___    |                   |
|                   |     / \     / _ \  | || |    / _ \   |                   |
|                   |    / _ \   | | | | | || |_  | | | |  |                   |
|                   |   / ___ \  | |_| | |__   _| | |_| |  |                   |
|                   |  /_/   \_\  \___/     |_|    \___/   |                   |
|                   |                                      |                   |
|                   |               EMULATOR               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | a040.h                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly A040 emulator - header file                               |
+-------------+---------------------------------------------------------------*/

#ifndef A040_H
#define A040_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define A040_ID_VALUE 0x04

#define A040_VOICE_COUNT 4
#define A040_SAMPLE_HZ 62500
#define A040_SAMPLE_CYCLES 16 // Of a 1 MHz clock
#define A040_STEP_SAMPLES 625 // 10 ms

typedef enum A040_Register {
  A040_ID = 0x00,
  A040_VOLUME = 0x01,
  A040_CTRL = 0x02,
  A040_STATUS = 0x03,
  A040_PLAYING = 0x04,
  A040_VOICES = 0x10, // 0x10 for each voice
} A040_Register;

typedef enum A040_VoiceRegister {
  A040_PITCH_H = 0x0,
  A040_PITCH_L = 0x1,
  A040_WAVE = 0x2,
  A040_LEVEL = 0x3, // Volume of the voice
  A040_FADE = 0x4,
  A040_LENGTH = 0x5,
  A040_SLIDE = 0x6,
  A040_PLAY = 0x7,
} A040_VoiceRegister;

typedef enum A040_Wave {
  A040_SQUARE = 0,
  A040_PULSE_4 = 1,
  A040_PULSE_8 = 2,
  A040_TRIANGLE = 3,
  A040_SAW = 4,
  A040_NOISE = 5,
} A040_Wave;

typedef struct A040_Voice {
  uint8_t regs[A040_PLAY]; // As they were written

  bool playing;
  int32_t pitch; // The current ones
  uint8_t level;

  uint32_t phase;
  uint16_t noise; // Shift register, 15 bits
  uint16_t step_samples;
  uint8_t fade_steps;
  uint16_t steps; // Since the start
} A040_Voice;

typedef struct A040 {
  uint8_t volume;
  uint8_t ctrl;
  uint8_t status;
  A040_Voice voices[A040_VOICE_COUNT];
} A040;

void A040_reset(A040 *apu);

uint8_t A040_read_reg(A040 *apu, uint8_t reg);
void A040_write_reg(A040 *apu, uint8_t reg, uint8_t val);

// Makes the next sample, returns true if an interrupt is requested
bool A040_run(A040 *apu, int16_t *sample);

#ifdef __cplusplus
}
#endif

#endif // A040_H
