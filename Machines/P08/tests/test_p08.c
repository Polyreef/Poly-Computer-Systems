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
| FILE        | test_p08.c                                                     |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - test program                               |
+-------------+---------------------------------------------------------------*/

#include "p08.h"

#include <stdio.h>

static P08 p08;
static uint32_t pixels[P08_WIDTH * P08_HEIGHT];
static int checks = 0;
static int failures = 0;

#define CHECK(actual, expected)                                                \
  check(__func__, __LINE__, #actual, (unsigned)(actual), (unsigned)(expected))

static void check(const char *func, int line, const char *expr, unsigned actual,
                  unsigned expected) {
  checks++;
  if (actual != expected) {
    failures++;
    printf("FAIL %s:%d: %s is 0x%X, expected 0x%X\n", func, line, expr, actual,
           expected);
  }
}

static uint8_t rd(uint16_t addr) { return P08_read(&p08, addr); }
static void wr(uint16_t addr, uint8_t val) { P08_write(&p08, addr, val); }

static void test_memory(P08_Model model) {
  P08_init(&p08, model);
  static const uint8_t rom[] = {0x11, 0x22};
  CHECK(P08_load_rom(&p08, rom, sizeof(rom)), true);

  /* Every kind of RAM, first and last byte */
  static const uint16_t ram[] = {0x2000, 0x9FFF, 0xE000, 0xFFFF};
  for (int i = 0; i < 4; i++) {
    wr(ram[i], 0xA0 + i);
  }
  for (int i = 0; i < 4; i++) {
    CHECK(rd(ram[i]), 0xA0 + i);
  }

  wr(0x0000, 0xFF); /* ROM */
  CHECK(rd(0x0000), 0x11);
  CHECK(rd(0x0001), 0x22);
  CHECK(rd(0x1FFF), 0x00);
  wr(0xC800, 0xFF); /* Free device */
  CHECK(rd(0xC800), 0x00);

  /* High RAM */
  bool has_banks = model == P08_MODEL_2;
  CHECK(rd(0xC000), model);
  CHECK(rd(0xC001), has_banks ? 16 : 0);
  for (int bank = 0; bank < 17; bank++) {
    wr(0xC002, bank);
    wr(0xA000, bank + 1);
    wr(0xBFFF, bank + 101);
  }
  for (int bank = 0; bank < 17; bank++) {
    wr(0xC002, bank);
    CHECK(rd(0xC002), bank);
    CHECK(rd(0xA000), has_banks && bank < 16 ? bank + 1 : 0);
    CHECK(rd(0xBFFF), has_banks && bank < 16 ? bank + 101 : 0);
  }

  /* Reset keeps the RAM */
  P08_reset(&p08);
  CHECK(rd(0x2000), 0xA0);
  CHECK(rd(0xC002), 0);

  static uint8_t big[P08_AUTO_ROM_SIZE + 1];
  CHECK(P08_load_rom(&p08, big, P08_AUTO_ROM_SIZE + 1), false);

  /* Turning it off clears the RAM, but not the ROM and the setup memory */
  wr(0xC500, 0x12);
  wr(0xC5FF, 0x34);
  CHECK(p08.setup_changed, true);
  P08_reset(&p08);
  CHECK(rd(0xC500), 0x12);
  P08_power_cycle(&p08);
  CHECK(rd(0x2000), 0);
  CHECK(rd(0xFFFF), 0);
  CHECK(rd(0xA000), 0);
  CHECK(rd(0x0001), 0x22);
  CHECK(rd(0xC500), 0x12);
  CHECK(rd(0xC5FF), 0x34);
}

static void test_video(P08_Model model) {
  P08_init(&p08, model);
  CHECK(rd(0xC100), model == P08_MODEL_2 ? 0x16 : 0x02);
  CHECK(rd(0xC101), 80);
  wr(0xC101, 120);
  wr(0xD000, 0x80);
  CHECK(rd(0xD000), 0x80);
  P08_render(&p08, pixels);
  CHECK(pixels[0], 0xFFFFFFFF);
  CHECK(pixels[2], 0xFF000000);
}

static void test_keyboard(void) {
  P08_init(&p08, P08_MODEL_1);
  CHECK(rd(0xC200), 0);
  for (int i = 0; i < 20; i++) {
    P08_press_key(&p08, 'A' + i);
  }
  CHECK(rd(0xC201), 16);
  for (int i = 0; i < 16; i++) {
    CHECK(rd(0xC200), 'A' + i);
  }
  CHECK(rd(0xC201), 0);
  CHECK(rd(0xC200), 0);
  CHECK(p08.cpu.irq_pending, 0);

  P08_set_mods(&p08, P08_MOD_SHIFT | P08_MOD_ALT);
  CHECK(rd(0xC203), 5);

  /* C204: what was held down when the last key was pressed, not now */
  P08_press_key(&p08, 'X');
  P08_set_mods(&p08, P08_MOD_CONTROL);
  P08_press_key(&p08, 'Y');
  P08_set_mods(&p08, 0);
  CHECK(rd(0xC200), 'X');
  CHECK(rd(0xC204), 5);
  CHECK(rd(0xC200), 'Y');
  CHECK(rd(0xC204), 2);
  CHECK(rd(0xC203), 0);
  wr(0xC202, 1);
  P08_press_key(&p08, 'A');
  CHECK(p08.cpu.irq_pending, 1 << 2);
}

static void disk_command(uint8_t drive, uint16_t sector, uint8_t command) {
  wr(0xC400, drive);
  wr(0xC401, sector >> 8);
  wr(0xC402, sector & 0xFF);
  wr(0xC403, command);
}

static void test_disk(void) {
  static uint8_t image[P08_DISK_SIZE + 1];
  for (int i = 0; i < P08_DISK_SIZE; i++) {
    image[i] = i / 512 + i;
  }

  P08_init(&p08, P08_MODEL_1);
  CHECK(P08_insert_disk(&p08, 0, image, P08_DISK_SIZE - 1, false), false);
  CHECK(P08_insert_disk(&p08, 0, image, P08_DISK_SIZE + 1, false), false);
  CHECK(rd(0xC404), 0x00);
  CHECK(P08_insert_disk(&p08, 0, image, P08_DISK_SIZE, false), true);
  CHECK(P08_insert_disk(&p08, 1, image, P08_DISK_SIZE, true), true);
  CHECK(rd(0xC404), 0x01);

  /* The last sector, it takes 20 ms */
  disk_command(0, 719, 1);
  CHECK(rd(0xC401), 719 >> 8);
  CHECK(rd(0xC402), 719 & 0xFF);
  CHECK(rd(0xC404), 0x81);
  CHECK(rd(0xC405), 0);
  wr(0xC402, 0); /* Ignored while it is busy */
  wr(0xC403, 2);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x81);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x01);
  CHECK(rd(0xC402), 719 & 0xFF);
  int wrong = 0;
  for (int i = 0; i < 512; i++) {
    wrong += rd(0xC405) != image[719 * 512 + i];
  }
  CHECK(wrong, 0);
  CHECK(rd(0xC405), image[719 * 512]); /* Starts again */
  CHECK(p08.cpu.irq_pending, 0);
  CHECK(p08.drives[0].changed, false);

  /* Write */
  wr(0xC406, 1);
  wr(0xC400, 0);
  wr(0xC401, 0);
  wr(0xC402, 5);
  for (int i = 0; i < 512; i++) {
    wr(0xC405, i ^ 0x5A);
  }
  wr(0xC403, 2);
  P08_run_frame(&p08);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x01);
  CHECK(p08.cpu.irq_pending, 1 << 5);
  CHECK(p08.drives[0].changed, true);
  wrong = 0;
  for (int i = 0; i < P08_DISK_SIZE; i++) {
    bool written = i / 512 == 5;
    uint8_t expected = written ? (i % 512) ^ 0x5A : image[i];
    wrong += p08.drives[0].data[i] != expected;
  }
  CHECK(wrong, 0);

  /* Errors: sector, protected disk, missing drive, no disk */
  static const struct {
    uint8_t drive;
    uint16_t sector;
    uint8_t command;
    uint8_t status;
  } errors[] = {{0, 720, 1, 0x41},
                {0, 0xFFFF, 2, 0x41},
                {1, 0, 2, 0x43},
                {1, 0, 1, 0x03},
                {2, 0, 1, 0x40},
                {3, 0, 1, 0x40}};
  for (int i = 0; i < 6; i++) {
    disk_command(errors[i].drive, errors[i].sector, errors[i].command);
    P08_run_frame(&p08);
    P08_run_frame(&p08);
    CHECK(rd(0xC404), errors[i].status);
  }
  CHECK(p08.drives[1].changed, false);
  disk_command(1, 0, 1);
  P08_eject_disk(&p08, 1);
  P08_run_frame(&p08);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x40);

  disk_command(0, 0, 1);
  P08_reset(&p08);
  CHECK(rd(0xC404), 0x01);
}

static void test_hard_drive(void) {
  static uint8_t image[P08_HARD_SIZE];
  for (int i = 0; i < P08_HARD_SIZE; i++) {
    image[i] = i / 512 * 7 + i;
  }

  P08_init(&p08, P08_MODEL_1);
  CHECK(P08_insert_disk(&p08, 2, image, P08_DISK_SIZE, false), false);
  wr(0xC400, 2);
  CHECK(rd(0xC404), 0x00);
  CHECK(rd(0xC407) << 8 | rd(0xC408), 0);
  CHECK(P08_insert_disk(&p08, 2, image, P08_HARD_SIZE, false), true);
  CHECK(rd(0xC404), 0x01);
  CHECK(rd(0xC407) << 8 | rd(0xC408), 20480);
  CHECK(P08_insert_disk(&p08, 0, image, P08_DISK_SIZE, false), true);
  wr(0xC400, 0);
  CHECK(rd(0xC407) << 8 | rd(0xC408), 720);
  wr(0xC400, 3);
  CHECK(rd(0xC407) << 8 | rd(0xC408), 0);

  /* The last sector, it takes 5 ms */
  disk_command(2, 20479, 1);
  CHECK(p08.disk_end - p08.cycles, 5000);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x01);
  int wrong = 0;
  for (int i = 0; i < 512; i++) {
    wrong += rd(0xC405) != image[20479 * 512 + i];
  }
  CHECK(wrong, 0);
  disk_command(2, 20480, 1);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x41);

  /* Only the written sector is marked as changed */
  for (int i = 0; i < 512; i++) {
    wr(0xC405, 0xE5);
  }
  disk_command(2, 12345, 2);
  P08_run_frame(&p08);
  CHECK(rd(0xC404), 0x01);
  CHECK(p08.drives[2].changed, true);
  CHECK(p08.drives[0].changed, false);
  int changed = 0;
  wrong = 0;
  for (int i = 0; i < P08_HARD_SIZE; i++) {
    uint8_t expected = i / 512 == 12345 ? 0xE5 : image[i];
    wrong += p08.drives[2].data[i] != expected;
  }
  for (int i = 0; i < 20480; i++) {
    changed += p08.drives[2].changed_sectors[i];
  }
  CHECK(wrong, 0);
  CHECK(changed, 1);
  CHECK(p08.drives[2].changed_sectors[12345], true);
  P08_clear_changes(&p08, 2);
  CHECK(p08.drives[2].changed, false);
  CHECK(p08.drives[2].changed_sectors[12345], false);

  P08_power_cycle(&p08);
  CHECK(p08.drives[2].inserted, true);
  CHECK(p08.drives[2].data[12345 * 512], 0xE5);
}

static unsigned mouse_x(void) {
  unsigned high = rd(0xC600);
  return high << 8 | rd(0xC601);
}

static void test_mouse(void) {
  P08_init(&p08, P08_MODEL_1);
  CHECK(mouse_x(), 160);
  CHECK(rd(0xC602), 100);
  CHECK(rd(0xC605), 0);

  P08_set_mouse(&p08, 300, 150, 0);
  CHECK(mouse_x(), 300);
  CHECK(rd(0xC602), 150);
  CHECK(rd(0xC605), 0x01);
  CHECK(rd(0xC605), 0x00);
  P08_set_mouse(&p08, 300, 150, 0); /* Nothing changes */
  CHECK(rd(0xC605), 0x00);

  /* It stops at the edges */
  P08_set_mouse(&p08, 1000, 200, 0);
  CHECK(mouse_x(), 319);
  CHECK(rd(0xC602), 199);
  P08_set_mouse(&p08, -1, -500, 0);
  CHECK(mouse_x(), 0);
  CHECK(rd(0xC602), 0);

  /* A move between the reads does not mix two positions */
  P08_set_mouse(&p08, 255, 10, 0);
  CHECK(rd(0xC600), 0);
  P08_set_mouse(&p08, 256, 20, 0);
  CHECK(rd(0xC601), 255);
  CHECK(rd(0xC602), 10);
  CHECK(mouse_x(), 256);
  CHECK(rd(0xC602), 20);

  /* A quick click is not lost */
  rd(0xC605);
  P08_set_mouse(&p08, 256, 20, P08_BUTTON_RIGHT);
  CHECK(rd(0xC603), 0x02);
  P08_set_mouse(&p08, 256, 20, 0);
  CHECK(rd(0xC603), 0x00);
  CHECK(rd(0xC605), 0x05);
  P08_set_mouse(&p08, 256, 20, P08_BUTTON_LEFT);
  CHECK(rd(0xC605), 0x03);
  P08_set_mouse(&p08, 257, 20, P08_BUTTON_LEFT); /* Held, not pressed again */
  CHECK(rd(0xC605), 0x01);
  CHECK(p08.cpu.irq_pending, 0);

  wr(0xC600, 0xFF); /* Read-only */
  CHECK(mouse_x(), 257);
  wr(0xC604, 1);
  CHECK(rd(0xC604), 1);
  P08_set_mouse(&p08, 257, 20, 0);
  CHECK(p08.cpu.irq_pending, 1 << 6);

  /* Reset turns off the interrupt, the mouse stays where it is */
  P08_reset(&p08);
  CHECK(rd(0xC604), 0);
  CHECK(rd(0xC605), 0);
  CHECK(mouse_x(), 257);
}

/* The CPU runs NOPs from the empty ROM, all interrupts are masked */
static void test_timing(void) {
  P08_init(&p08, P08_MODEL_2);
  for (int i = 0; i < 60; i++) {
    P08_run_frame(&p08);
  }
  CHECK(p08.cycles, 1000000);
  CHECK(p08.cpu.irq_pending, 0);
  CHECK(rd(0xC106), 1);
  CHECK(rd(0xC106), 0);

  wr(0xC105, 1);
  P08_run_frame(&p08);
  CHECK(p08.cpu.irq_pending, 1 << 1);

  /* 10 ms timer: once in the first 16.7 ms, polled */
  P08_init(&p08, P08_MODEL_1);
  wr(0xC003, 10);
  CHECK(rd(0xC005), 0);
  P08_run_frame(&p08);
  CHECK(rd(0xC005), 1);
  CHECK(rd(0xC005), 0);
  CHECK(p08.cpu.irq_pending, 0);
  CHECK(p08.timer_end, 20001);
  wr(0xC004, 1);
  P08_run_frame(&p08);
  CHECK(p08.cpu.irq_pending, 1 << 3);
  wr(0xC003, 0);
  rd(0xC005);
  P08_run_frame(&p08);
  CHECK(rd(0xC005), 0);
}

/* A program counts timer interrupts: 1 second with a 100 ms timer */
static void test_interrupts(void) {
  static const uint8_t rom[] = {
      0xAB, 0xFF,       /* 00: LDI S, 0xFF */
      0xAD, 0xFE,       /* 02: LDI X, 0xFE */
      0x55,             /* 04: STR X */
      0xA8, 0xFE,       /* 05: LDI M, 0xFE */
      0xA9, 0x07,       /* 07: LDI N, 0x07 */
      0xAD, 0x40,       /* 09: LDI X, 0x40 */
      0x65,             /* 0B: STM X (vector 3 = 0x0040) */
      0xA8, 0xC0,       /* 0C: LDI M, 0xC0 */
      0xA9, 0x04,       /* 0E: LDI N, 0x04 */
      0xAD, 0x01,       /* 10: LDI X, 1 */
      0x65,             /* 12: STM X (timer interrupt) */
      0xA9, 0x03,       /* 13: LDI N, 0x03 */
      0xAD, 0x64,       /* 15: LDI X, 100 */
      0x65,             /* 17: STM X (timer period) */
      0xAD, 0x00,       /* 18: LDI X, 0 */
      0x45,             /* 1A: SIR X */
      0xA8, 0x00,       /* 1B: LDI M, 0x00 */
      0xA9, 0x1F,       /* 1D: LDI N, 0x1F */
      0x08,             /* 1F: JMP */
      [0x40] = 0x8F, 1, /* 40: ADI Z, 1 */
      0x20,             /* 42: RTI */
  };
  P08_init(&p08, P08_MODEL_1);
  P08_load_rom(&p08, rom, sizeof(rom));
  for (int i = 0; i < 63; i++) {
    P08_run_frame(&p08);
  }
  CHECK(p08.cpu.regs[C080_Z], 10);
  CHECK(p08.cpu.regs[C080_T], 0);
  CHECK(p08.cpu.irq_active, 0);
}

static int loud_samples(void) { /* In the next frame */
  int count = 0;
  P08_run_frame(&p08);
  for (int i = 0; i < p08.sound_count; i++) {
    count += p08.sound[i] != 0;
  }
  return count;
}

static void test_sound(void) {
  P08_init(&p08, P08_MODEL_1);
  CHECK(rd(0xC300), 0x04);
  CHECK(rd(0xC301), 15);
  uint64_t samples = 0;
  for (int i = 0; i < 60; i++) {
    CHECK(loud_samples(), 0);
    CHECK(p08.sound_count < P08_SOUND_SIZE, true);
    samples += p08.sound_count;
  }
  CHECK(samples >= P08_SOUND_HZ - 1 && samples <= P08_SOUND_HZ + 1, true);

  /* Voice 3 for 20 ms, with an interrupt */
  wr(0xC302, 1);
  wr(0xC340, 0x0D);
  wr(0xC341, 0xC0);
  wr(0xC343, 15);
  wr(0xC345, 2);
  wr(0xC347, 1);
  CHECK(rd(0xC304), 0x08);
  CHECK(loud_samples() > 1000, true);
  CHECK(p08.cpu.irq_pending, 0);
  loud_samples();
  CHECK(p08.cpu.irq_pending, 1 << 4);
  CHECK(rd(0xC303), 0x08);
  CHECK(loud_samples(), 0);

  /* A reset stops it */
  wr(0xC345, 0);
  wr(0xC347, 1);
  CHECK(loud_samples() > 1000, true);
  P08_reset(&p08);
  CHECK(loud_samples(), 0);
  CHECK(rd(0xC302), 0);
}

static void feed_printer(uint8_t command) {
  wr(0xC702, command);
  CHECK(rd(0xC700), 0x81);
  while (rd(0xC700) & 0x80) {
    P08_run_frame(&p08);
  }
}

static int black_dots(void) {
  int count = 0;
  for (int i = 0; i < P08_PAGE_SIZE; i++) {
    for (int bit = 0; bit < 8; bit++) {
      count += p08.printed_page[i] >> bit & 1;
    }
  }
  return count;
}

static void test_printer(void) {
  P08_init(&p08, P08_MODEL_1);
  CHECK(rd(0xC700), 0x01);
  feed_printer(3); /* Nothing to eject */
  CHECK(p08.page_printed, false);
  CHECK(p08.document_printed, true);
  p08.document_printed = false;

  /* A full row prints itself, a short one needs a command */
  for (int i = 0; i < 96; i++) {
    wr(0xC701, i);
  }
  CHECK(rd(0xC700), 0x81);
  wr(0xC701, 0xFF); /* It is busy, this is lost */
  P08_run_frame(&p08);
  CHECK(rd(0xC700), 0x01);
  wr(0xC701, 0x80);
  feed_printer(1);
  CHECK(rd(0xC706), 2);
  wr(0xC704, 200);
  wr(0xC704, 100);
  CHECK(rd(0xC705) << 8 | rd(0xC706), 302);
  wr(0xC703, 1);
  wr(0xC701, 0xA5);
  feed_printer(1);
  CHECK(rd(0xC705) << 8 | rd(0xC706), 304);
  feed_printer(2);
  CHECK(p08.page_printed, true);
  CHECK(p08.document_printed, false);
  CHECK(p08.printed_page[95], 95);
  CHECK(p08.printed_page[96], 0x80);
  CHECK(p08.printed_page[97], 0);
  for (int row = 302; row < 304; row++) {
    CHECK(p08.printed_page[row * 96], 0xCC);
    CHECK(p08.printed_page[row * 96 + 1], 0x33);
  }
  CHECK(rd(0xC706), 0);

  /* The next page is empty, rows after its end are lost */
  p08.page_printed = false;
  for (int i = 0; i < 5; i++) {
    wr(0xC704, 217);
  }
  wr(0xC701, 0xFF);
  feed_printer(1);
  CHECK(rd(0xC705) << 8 | rd(0xC706), 1087);
  wr(0xC701, 0xFF);
  feed_printer(1);
  CHECK(rd(0xC705) << 8 | rd(0xC706), 1088);
  wr(0xC701, 0xFF);
  feed_printer(1);
  feed_printer(3);
  CHECK(p08.page_printed, true);
  CHECK(p08.document_printed, true);
  CHECK(black_dots(), 16 * 3);
}

int main(void) {
  test_memory(P08_MODEL_1);
  test_memory(P08_MODEL_2);
  test_video(P08_MODEL_1);
  test_video(P08_MODEL_2);
  test_keyboard();
  test_disk();
  test_hard_drive();
  test_mouse();
  test_sound();
  test_printer();
  test_timing();
  test_interrupts();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
