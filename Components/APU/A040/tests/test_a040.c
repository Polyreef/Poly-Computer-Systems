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
| FILE        | test_a040.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly A040 emulator - test program                              |
+-------------+---------------------------------------------------------------*/

#include "a040.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static A040 apu;
static int interrupts;
static int checks = 0;
static int failures = 0;

#define CHECK(actual, expected)                                                \
  check(__func__, __LINE__, #actual, (actual), (expected))

static void check(const char *func, int line, const char *expr, int actual,
                  int expected) {
  checks++;
  if (actual != expected) {
    failures++;
    printf("FAIL %s:%d: %s is %d, expected %d\n", func, line, expr, actual,
           expected);
  }
}

static uint8_t voice_reg(int voice, uint8_t reg) {
  return A040_VOICES + voice * 0x10 + reg;
}

static void set(int voice, uint8_t reg, uint8_t val) {
  A040_write_reg(&apu, voice_reg(voice, reg), val);
}

static void start(int voice, uint16_t pitch, uint8_t wave, uint8_t level) {
  set(voice, A040_PITCH_H, pitch >> 8);
  set(voice, A040_PITCH_L, pitch & 0xFF);
  set(voice, A040_WAVE, wave);
  set(voice, A040_LEVEL, level);
  set(voice, A040_PLAY, 1);
}

static int16_t run(int samples) { /* Returns the last one */
  int16_t sample = 0;
  for (int i = 0; i < samples; i++) {
    interrupts += A040_run(&apu, &sample);
  }
  return sample;
}

/* The periods in the next samples, they start where the wave goes up */
static int periods(int samples) {
  int count = 0;
  int16_t last = run(1);
  for (int i = 0; i < samples; i++) {
    int16_t now = run(1);
    count += last < 0 && now >= 0;
    last = now;
  }
  return count;
}

static void reset(void) {
  A040_reset(&apu);
  interrupts = 0;
}

static void test_registers(void) {
  memset(&apu, 0xAA, sizeof(apu));
  reset();
  for (int reg = 0; reg < 256; reg++) {
    CHECK(A040_read_reg(&apu, reg), reg == 0 ? 4 : reg == 1 ? 15 : 0);
  }
  CHECK(run(1000), 0);

  for (int reg = 0; reg < 256; reg++) {
    A040_write_reg(&apu, reg, reg ^ 0xFF);
  }
  CHECK(A040_read_reg(&apu, A040_ID), 4);
  CHECK(A040_read_reg(&apu, A040_VOLUME), 0x0E);
  CHECK(A040_read_reg(&apu, A040_CTRL), 0xFD);
  CHECK(A040_read_reg(&apu, A040_STATUS), 0);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 0); /* Bit 0 was 0 */
  for (int reg = 5; reg < 256; reg++) {
    bool used = reg >= 0x10 && reg < 0x50 && (reg & 0x0F) < 7;
    CHECK(A040_read_reg(&apu, reg), used ? reg ^ 0xFF : 0);
  }
}

static void test_pitch(void) {
  static const int pitches[] = {55, 262, 440, 1000, 4000};
  for (int wave = A040_SQUARE; wave <= A040_SAW; wave++) {
    for (int i = 0; i < 5; i++) {
      reset();
      start(i % 4, pitches[i] * 8, wave, 15);
      int difference = periods(A040_SAMPLE_HZ) - pitches[i];
      CHECK(abs(difference) <= 1, true);
    }
  }
  reset();
  start(0, 0xFFFF, A040_SQUARE, 15); /* The highest one */
  CHECK(abs(periods(A040_SAMPLE_HZ) - 8192) <= 1, true);
  start(0, 4, A040_SQUARE, 15); /* 0.5 Hz */
  CHECK(run(A040_SAMPLE_HZ) > 0, true);
  CHECK(run(A040_SAMPLE_HZ) < 0, true);

  /* Both bytes change together */
  reset();
  start(0, 440 * 8, A040_SQUARE, 15);
  set(0, A040_PITCH_H, 880 * 8 >> 8);
  CHECK(abs(periods(A040_SAMPLE_HZ) - 440) <= 1, true);
  set(0, A040_PITCH_L, 880 * 8 & 0xFF);
  CHECK(abs(periods(A040_SAMPLE_HZ) - 880) <= 1, true);
}

static void test_waves(void) {
  /* The time above the middle, the lowest and the highest sample */
  static const int high[] = {5000, 2500, 1250, 5000, 5000};
  static const int peak[] = {31, 31, 31, 30, 31};
  for (int wave = A040_SQUARE; wave <= A040_SAW; wave++) {
    reset();
    A040_write_reg(&apu, A040_VOLUME, 1);
    start(0, 50, wave, 1); /* 6.25 Hz, 10000 samples in a period */
    int above = 0;
    int low = 0;
    int top = 0;
    for (int i = 0; i < 10000; i++) {
      int sample = run(1);
      above += sample > 0;
      low = sample < low ? sample : low;
      top = sample > top ? sample : top;
    }
    CHECK(abs(above - high[wave]) <= 1, true);
    CHECK(low, -peak[wave]);
    CHECK(top, peak[wave]);
  }

  /* The noise is balanced, and does not repeat soon */
  reset();
  A040_write_reg(&apu, A040_VOLUME, 1);
  start(0, 1000 * 8, A040_NOISE, 1);
  int sum = 0;
  int changes = 0;
  int last = 0;
  for (int i = 0; i < A040_SAMPLE_HZ; i++) {
    int sample = run(1);
    CHECK(abs(sample), 31);
    sum += sample;
    changes += sample != last;
    last = sample;
  }
  CHECK(abs(sum) < A040_SAMPLE_HZ * 31 / 20, true);
  CHECK(changes > 7000 && changes < 9000, true); /* Half of 16000 */

  reset();
  start(0, 1000, 6, 15); /* No such wave */
  CHECK(run(100), 0);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 1);
}

static void test_volume(void) {
  reset();
  for (int i = 0; i < 4; i++) {
    start(i, 8, A040_SQUARE, 15);
  }
  CHECK(A040_read_reg(&apu, A040_PLAYING), 15);
  CHECK(run(1), 31 * 15 * 15 * 4); /* The loudest one fits */
  set(1, A040_PLAY, 0);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 13);
  CHECK(A040_read_reg(&apu, voice_reg(1, A040_PLAY)), 0);
  CHECK(run(1), 31 * 15 * 15 * 3);
  A040_write_reg(&apu, A040_VOLUME, 0xF2);
  CHECK(run(1), 31 * 15 * 2 * 3);
  set(0, A040_LEVEL, 5);
  CHECK(run(1), 31 * (5 + 15 + 15) * 2);
  A040_write_reg(&apu, A040_VOLUME, 0);
  CHECK(run(1), 0);
  CHECK(A040_read_reg(&apu, A040_STATUS), 0);
}

static void test_length(void) {
  reset();
  A040_write_reg(&apu, A040_CTRL, 1);
  set(2, A040_LENGTH, 7);
  start(2, 8, A040_SQUARE, 15);
  CHECK(run(7 * 625 - 1) != 0, true);
  CHECK(A040_read_reg(&apu, A040_STATUS), 0);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 4);
  run(1);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 0);
  CHECK(interrupts, 1);
  CHECK(A040_read_reg(&apu, A040_STATUS), 4);
  CHECK(A040_read_reg(&apu, A040_STATUS), 0);
  CHECK(run(10000), 0);
  CHECK(interrupts, 1);

  /* Again with only PLAY, started again in the middle, then stopped */
  set(2, A040_PLAY, 1);
  run(5 * 625);
  set(2, A040_PLAY, 1);
  run(6 * 625);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 4);
  set(2, A040_PLAY, 0);
  run(10000);
  CHECK(interrupts, 1);
  CHECK(A040_read_reg(&apu, A040_STATUS), 0);

  /* Without an interrupt, and without an end */
  A040_write_reg(&apu, A040_CTRL, 0);
  set(2, A040_PLAY, 1);
  set(1, A040_PLAY, 1);
  run(62500 * 5);
  CHECK(interrupts, 1);
  CHECK(A040_read_reg(&apu, A040_STATUS), 4);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 2);
}

static void test_fade(void) {
  reset();
  A040_write_reg(&apu, A040_VOLUME, 1);
  set(0, A040_FADE, 3);
  start(0, 1, A040_SQUARE, 4); /* High for 4 seconds */
  for (int level = 4; level > 0; level--) {
    CHECK(run(1), 31 * level);
    CHECK(run(3 * 625 - 1), 31 * level);
  }
  CHECK(run(1), 0);
  CHECK(A040_read_reg(&apu, A040_STATUS), 1);
  CHECK(A040_read_reg(&apu, voice_reg(0, A040_LEVEL)), 4);

  set(0, A040_PLAY, 1);
  run(6 * 625);
  set(0, A040_LEVEL, 9);
  CHECK(run(3 * 625), 31 * 9);
  CHECK(run(1), 31 * 8);
}

static void test_slide(void) {
  reset();
  set(0, A040_SLIDE, 10);
  start(0, 1000 * 8, A040_SQUARE, 15); /* 1000 - 1990 Hz in a second */
  CHECK(abs(periods(A040_SAMPLE_HZ) - 1495) <= 2, true);
  CHECK(A040_read_reg(&apu, voice_reg(0, A040_PITCH_H)), 1000 * 8 >> 8);
  run(A040_SAMPLE_HZ * 7); /* Over the highest one */
  CHECK(A040_read_reg(&apu, A040_STATUS), 1);

  set(0, A040_SLIDE, 0x100 - 10); /* 1000 Hz lasts for 100 steps */
  set(0, A040_PLAY, 1);
  run(99 * 625);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 1);
  run(625);
  CHECK(A040_read_reg(&apu, A040_PLAYING), 0);
  CHECK(A040_read_reg(&apu, A040_STATUS), 1);
}

int main(void) {
  test_registers();
  test_pitch();
  test_waves();
  test_volume();
  test_length();
  test_fade();
  test_slide();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
