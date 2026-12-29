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
| FILE        | p08.c                                                          |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - source file                                |
+-------------+---------------------------------------------------------------*/

#include "p08.h"

#include <string.h>

typedef enum Device {
  DEVICE_SYSTEM = 0xC0,
  DEVICE_GPU = 0xC1,
  DEVICE_KEYBOARD = 0xC2,
} Device;

typedef enum SystemRegister {
  SYSTEM_MODEL = 0x00,
  SYSTEM_BANKS = 0x01,
  SYSTEM_BANK = 0x02,
  SYSTEM_TIMER = 0x03,
  SYSTEM_CTRL = 0x04,
  SYSTEM_STATUS = 0x05,
} SystemRegister;

typedef enum KeyboardRegister {
  KEYBOARD_DATA = 0x00,
  KEYBOARD_STATUS = 0x01,
  KEYBOARD_CTRL = 0x02,
  KEYBOARD_MODS = 0x03,
} KeyboardRegister;

static uint8_t bank_count(const P08 *p08) {
  return p08->model == P08_MODEL_2 ? P08_BANK_COUNT : 0;
}

static uint8_t read_system(P08 *p08, uint8_t reg) {
  switch (reg) {
  case SYSTEM_MODEL:
    return p08->model;
  case SYSTEM_BANKS:
    return bank_count(p08);
  case SYSTEM_BANK:
    return p08->bank;
  case SYSTEM_TIMER:
    return p08->timer;
  case SYSTEM_CTRL:
    return p08->timer_ctrl;
  case SYSTEM_STATUS: {
    uint8_t status = p08->timer_status;
    p08->timer_status = 0;
    return status;
  }
  default:
    return 0;
  }
}

static uint64_t timer_cycles(const P08 *p08) {
  return (uint64_t)p08->timer * (P08_CLOCK_HZ / 1000);
}

static void write_system(P08 *p08, uint8_t reg, uint8_t val) {
  switch (reg) {
  case SYSTEM_BANK:
    p08->bank = val;
    break;
  case SYSTEM_TIMER:
    p08->timer = val;
    p08->timer_end = p08->cycles + timer_cycles(p08);
    break;
  case SYSTEM_CTRL:
    p08->timer_ctrl = val;
    break;
  default:
    break;
  }
}

static uint8_t read_keyboard(P08 *p08, uint8_t reg) {
  switch (reg) {
  case KEYBOARD_DATA: {
    if (p08->key_count == 0) {
      return 0;
    }
    uint8_t key = p08->keys[0];
    p08->key_count--;
    memmove(p08->keys, p08->keys + 1, p08->key_count);
    return key;
  }
  case KEYBOARD_STATUS:
    return p08->key_count;
  case KEYBOARD_CTRL:
    return p08->key_ctrl;
  case KEYBOARD_MODS:
    return p08->key_mods;
  default:
    return 0;
  }
}

static uint8_t read_device(P08 *p08, uint16_t addr) {
  uint8_t reg = addr & 0xFF;

  switch (addr >> 8) {
  case DEVICE_SYSTEM:
    return read_system(p08, reg);
  case DEVICE_GPU:
    return p08->model == P08_MODEL_2 ? G160_read_reg(&p08->g160, reg)
                                     : G020_read_reg(&p08->g020, reg);
  case DEVICE_KEYBOARD:
    return read_keyboard(p08, reg);
  default:
    return 0;
  }
}

static void write_device(P08 *p08, uint16_t addr, uint8_t val) {
  uint8_t reg = addr & 0xFF;

  switch (addr >> 8) {
  case DEVICE_SYSTEM:
    write_system(p08, reg, val);
    break;
  case DEVICE_GPU:
    if (p08->model == P08_MODEL_2) {
      G160_write_reg(&p08->g160, reg, val);
    } else {
      G020_write_reg(&p08->g020, reg, val);
    }
    break;
  case DEVICE_KEYBOARD:
    if (reg == KEYBOARD_CTRL) {
      p08->key_ctrl = val;
    }
    break;
  default:
    break;
  }
}

uint8_t P08_read(void *ctx, uint16_t addr) {
  P08 *p08 = ctx;
  p08->cycles++;

  if (addr < P08_MAIN_RAM) {
    return p08->auto_rom[addr];
  }
  if (addr < P08_HIGH_RAM) {
    return p08->main_ram[addr - P08_MAIN_RAM];
  }
  if (addr < P08_DEVICES) {
    if (p08->bank >= bank_count(p08)) {
      return 0;
    }
    return p08->high_ram[p08->bank * P08_BANK_SIZE + addr - P08_HIGH_RAM];
  }
  if (addr < P08_VIDEO) {
    return read_device(p08, addr);
  }
  if (addr < P08_AUTO_RAM) {
    return p08->model == P08_MODEL_2
               ? G160_read_mem(&p08->g160, addr - P08_VIDEO)
               : G020_read_mem(&p08->g020, addr - P08_VIDEO);
  }
  return p08->auto_ram[addr - P08_AUTO_RAM];
}

void P08_write(void *ctx, uint16_t addr, uint8_t val) {
  P08 *p08 = ctx;
  p08->cycles++;

  if (addr < P08_MAIN_RAM) {
    return;
  }
  if (addr < P08_HIGH_RAM) {
    p08->main_ram[addr - P08_MAIN_RAM] = val;
  } else if (addr < P08_DEVICES) {
    if (p08->bank < bank_count(p08)) {
      p08->high_ram[p08->bank * P08_BANK_SIZE + addr - P08_HIGH_RAM] = val;
    }
  } else if (addr < P08_VIDEO) {
    write_device(p08, addr, val);
  } else if (addr < P08_AUTO_RAM) {
    if (p08->model == P08_MODEL_2) {
      G160_write_mem(&p08->g160, addr - P08_VIDEO, val);
    } else {
      G020_write_mem(&p08->g020, addr - P08_VIDEO, val);
    }
  } else {
    p08->auto_ram[addr - P08_AUTO_RAM] = val;
  }
}

void P08_init(P08 *p08, P08_Model model) {
  memset(p08, 0, sizeof(*p08));
  p08->model = model;
  C080_init(&p08->cpu, p08, P08_read, P08_write);
  P08_reset(p08);
}

void P08_reset(P08 *p08) {
  C080_reset(&p08->cpu);
  G020_reset(&p08->g020);
  G160_reset(&p08->g160);

  p08->bank = 0;

  p08->timer = 0;
  p08->timer_ctrl = 0;
  p08->timer_status = 0;

  p08->key_count = 0;
  p08->key_ctrl = 0;
}

bool P08_load_rom(P08 *p08, const uint8_t *data, size_t size) {
  if (size > sizeof(p08->auto_rom)) {
    return false;
  }
  memset(p08->auto_rom, 0, sizeof(p08->auto_rom));
  memcpy(p08->auto_rom, data, size);
  return true;
}

bool P08_load_program(P08 *p08, const uint8_t *data, size_t size) {
  if (size > sizeof(p08->main_ram)) {
    return false;
  }
  memcpy(p08->main_ram, data, size);
  return true;
}

void P08_press_key(P08 *p08, uint8_t key) {
  if (p08->key_count == P08_KEY_BUFFER) {
    return;
  }
  p08->keys[p08->key_count++] = key;

  if (p08->key_ctrl & 0x01) {
    C080_trigger_irq(&p08->cpu, P08_IRQ_KEYBOARD);
  }
}

void P08_set_mods(P08 *p08, uint8_t mods) { p08->key_mods = mods; }

static void update_timer(P08 *p08) {
  if (p08->timer == 0 || p08->cycles < p08->timer_end) {
    return;
  }
  p08->timer_end += timer_cycles(p08);
  p08->timer_status |= 0x01;

  if (p08->timer_ctrl & 0x01) {
    C080_trigger_irq(&p08->cpu, P08_IRQ_TIMER);
  }
}

void P08_run_frame(P08 *p08) {
  p08->frames++;
  uint64_t end = p08->frames * P08_CLOCK_HZ / P08_FRAME_HZ;

  while (p08->cycles < end) {
    C080_step(&p08->cpu);
    update_timer(p08);
  }

  bool irq = p08->model == P08_MODEL_2 ? G160_end_frame(&p08->g160)
                                       : G020_end_frame(&p08->g020);
  if (irq) {
    C080_trigger_irq(&p08->cpu, P08_IRQ_FRAME);
  }
}

void P08_render(const P08 *p08, uint32_t *pixels) {
  if (p08->model == P08_MODEL_2) {
    G160_render(&p08->g160, pixels);
  } else {
    G020_render(&p08->g020, pixels);
  }
}
