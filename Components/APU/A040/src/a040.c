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
| FILE        | a040.c                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly A040 emulator - source file                               |
+-------------+---------------------------------------------------------------*/

#include "a040.h"

#include <string.h>

/* A period has 32 positions. The pitch is in 1/8 Hz, so adding it to the phase
   in every sample goes through a period in the right time. */
#define POSITION_COUNT 32
#define PERIOD (A040_SAMPLE_HZ * 8)
#define POSITION_PHASE (PERIOD / POSITION_COUNT)

#define PEAK 31
#define NOISE_START 0x7FFF

void A040_reset(A040 *apu) {
  memset(apu, 0, sizeof(*apu));
  apu->volume = 15;
  for (int i = 0; i < A040_VOICE_COUNT; i++) {
    apu->voices[i].noise = NOISE_START;
  }
}

/* Returns NULL if the register does not belong to a voice */
static A040_Voice *find_voice(A040 *apu, uint8_t reg) {
  int number = (reg - A040_VOICES) >> 4;
  if (reg < A040_VOICES || number >= A040_VOICE_COUNT ||
      (reg & 0x0F) > A040_PLAY) {
    return NULL;
  }
  return &apu->voices[number];
}

uint8_t A040_read_reg(A040 *apu, uint8_t reg) {
  const A040_Voice *voice = find_voice(apu, reg);
  if (voice) {
    reg &= 0x0F;
    return reg == A040_PLAY ? voice->playing : voice->regs[reg];
  }

  switch (reg) {
  case A040_ID:
    return A040_ID_VALUE;
  case A040_VOLUME:
    return apu->volume;
  case A040_CTRL:
    return apu->ctrl;
  case A040_STATUS: {
    uint8_t status = apu->status;
    apu->status = 0;
    return status;
  }
  case A040_PLAYING: {
    uint8_t playing = 0;
    for (int i = 0; i < A040_VOICE_COUNT; i++) {
      playing |= apu->voices[i].playing << i;
    }
    return playing;
  }
  default:
    return 0;
  }
}

static void set_pitch(A040_Voice *voice) {
  voice->pitch = voice->regs[A040_PITCH_H] << 8 | voice->regs[A040_PITCH_L];
}

static void set_level(A040_Voice *voice) {
  voice->level = voice->regs[A040_LEVEL] & 0x0F;
  voice->fade_steps = 0;
}

static void write_voice(A040_Voice *voice, uint8_t reg, uint8_t val) {
  if (reg == A040_PLAY) {
    voice->playing = val & 0x01;
    voice->phase = 0;
    voice->step_samples = 0;
    voice->steps = 0;
    set_pitch(voice);
    set_level(voice);
    return;
  }

  voice->regs[reg] = val;
  if (reg == A040_PITCH_L) {
    set_pitch(voice);
  } else if (reg == A040_LEVEL) {
    set_level(voice);
  }
}

void A040_write_reg(A040 *apu, uint8_t reg, uint8_t val) {
  A040_Voice *voice = find_voice(apu, reg);
  if (voice) {
    write_voice(voice, reg & 0x0F, val);
  } else if (reg == A040_VOLUME) {
    apu->volume = val & 0x0F;
  } else if (reg == A040_CTRL) {
    apu->ctrl = val;
  }
}

/* -PEAK - PEAK */
static int wave(const A040_Voice *voice) {
  int position = voice->phase / POSITION_PHASE;

  switch (voice->regs[A040_WAVE]) {
  case A040_SQUARE:
    return position < POSITION_COUNT / 2 ? PEAK : -PEAK;
  case A040_PULSE_4:
    return position < POSITION_COUNT / 4 ? PEAK : -PEAK;
  case A040_PULSE_8:
    return position < POSITION_COUNT / 8 ? PEAK : -PEAK;
  case A040_TRIANGLE:
    return position < POSITION_COUNT / 2 ? position * 4 - 30
                                         : 94 - position * 4;
  case A040_SAW:
    return position * 2 - PEAK;
  case A040_NOISE:
    return voice->noise & 1 ? PEAK : -PEAK;
  default:
    return 0;
  }
}

static void move_phase(A040_Voice *voice) {
  uint32_t old = voice->phase / (POSITION_PHASE * 2);
  voice->phase += voice->pitch;

  /* The noise changes at every second position */
  uint32_t changes = voice->phase / (POSITION_PHASE * 2) - old;
  for (uint32_t i = 0; i < changes; i++) {
    uint16_t bit = (voice->noise ^ voice->noise >> 1) & 1;
    voice->noise = voice->noise >> 1 | bit << 14;
  }
  voice->phase %= PERIOD;
}

/* The changes in every 10 ms, returns false if the sound has ended */
static bool step(A040_Voice *voice) {
  voice->steps++;
  uint8_t length = voice->regs[A040_LENGTH];
  if (length && voice->steps >= length) {
    return false;
  }
  if (!length) {
    voice->steps = 0; // A later length counts from here
  }

  int slide = voice->regs[A040_SLIDE];
  voice->pitch += (slide < 0x80 ? slide : slide - 0x100) * 8;
  if (slide && (voice->pitch <= 0 || voice->pitch > 0xFFFF)) {
    return false;
  }

  uint8_t fade = voice->regs[A040_FADE];
  if (fade && ++voice->fade_steps >= fade) {
    voice->fade_steps = 0;
    if (voice->level <= 1) {
      return false;
    }
    voice->level--;
  }
  return true;
}

bool A040_run(A040 *apu, int16_t *sample) {
  bool ended = false;
  int sum = 0;

  for (int i = 0; i < A040_VOICE_COUNT; i++) {
    A040_Voice *voice = &apu->voices[i];
    if (!voice->playing) {
      continue;
    }
    sum += wave(voice) * voice->level;
    move_phase(voice);

    if (++voice->step_samples == A040_STEP_SAMPLES) {
      voice->step_samples = 0;
      if (!step(voice)) {
        voice->playing = false;
        apu->status |= 1 << i;
        ended = true;
      }
    }
  }
  *sample = sum * apu->volume;
  return ended && apu->ctrl & 0x01;
}
