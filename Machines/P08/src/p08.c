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
  DEVICE_SOUND = 0xC3,
  DEVICE_DISK = 0xC4,
  DEVICE_SETUP = 0xC5,
  DEVICE_MOUSE = 0xC6,
  DEVICE_PRINTER = 0xC7,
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
  KEYBOARD_LAST = 0x04,
} KeyboardRegister;

typedef enum DiskRegister {
  DISK_DRIVE = 0x00,
  DISK_SECTOR_H = 0x01,
  DISK_SECTOR_L = 0x02,
  DISK_COMMAND = 0x03,
  DISK_STATUS = 0x04,
  DISK_DATA = 0x05,
  DISK_CTRL = 0x06,
  DISK_SIZE_H = 0x07,
  DISK_SIZE_L = 0x08,
} DiskRegister;

typedef enum DiskCommand {
  DISK_READ = 1,
  DISK_WRITE = 2,
} DiskCommand;

typedef enum DiskStatus {
  DISK_INSERTED = 0x01,
  DISK_PROTECTED = 0x02,
  DISK_ERROR = 0x40,
  DISK_BUSY = 0x80,
} DiskStatus;

typedef enum MouseRegister {
  MOUSE_X_H = 0x00,
  MOUSE_X_L = 0x01,
  MOUSE_Y = 0x02,
  MOUSE_BUTTONS = 0x03,
  MOUSE_CTRL = 0x04,
  MOUSE_STATUS = 0x05,
} MouseRegister;

typedef enum PrinterRegister {
  PRINTER_STATUS = 0x00,
  PRINTER_DATA = 0x01,
  PRINTER_COMMAND = 0x02,
  PRINTER_MODE = 0x03,
  PRINTER_FEED = 0x04,
  PRINTER_LINE_H = 0x05,
  PRINTER_LINE_L = 0x06,
} PrinterRegister;

typedef enum PrinterCommand {
  PRINTER_ROW = 1,
  PRINTER_EJECT = 2,
  PRINTER_END = 3,
} PrinterCommand;

typedef enum PrinterStatus {
  PRINTER_READY = 0x01,
  PRINTER_BUSY = 0x80,
} PrinterStatus;

#define PRINTER_DOUBLE 0x01 /* Mode */

/* The pressed buttons are bits 1 and 2 */
#define MOUSE_CHANGED 0x01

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
    p08->last_mods = p08->pressed_mods[0];
    p08->key_count--;
    memmove(p08->keys, p08->keys + 1, p08->key_count);
    memmove(p08->pressed_mods, p08->pressed_mods + 1, p08->key_count);
    return key;
  }
  case KEYBOARD_STATUS:
    return p08->key_count;
  case KEYBOARD_CTRL:
    return p08->key_ctrl;
  case KEYBOARD_MODS:
    return p08->key_mods;
  case KEYBOARD_LAST:
    return p08->last_mods;
  default:
    return 0;
  }
}

/* Returns NULL if there is no such drive */
static P08_Drive *current_drive(P08 *p08) {
  return p08->disk_drive < P08_DRIVE_COUNT ? &p08->drives[p08->disk_drive]
                                           : NULL;
}

/* In sectors, 0 if there is no disk */
static uint16_t disk_size(P08 *p08) {
  const P08_Drive *drive = current_drive(p08);
  return drive && drive->inserted ? drive->size / P08_SECTOR_SIZE : 0;
}

static uint8_t read_disk(P08 *p08, uint8_t reg) {
  switch (reg) {
  case DISK_DRIVE:
    return p08->disk_drive;
  case DISK_SECTOR_H:
    return p08->disk_sector >> 8;
  case DISK_SECTOR_L:
    return p08->disk_sector & 0xFF;
  case DISK_STATUS: {
    const P08_Drive *drive = current_drive(p08);
    uint8_t status = 0;
    if (drive && drive->inserted) {
      status |= DISK_INSERTED;
      status |= drive->protected ? DISK_PROTECTED : 0;
    }
    status |= p08->disk_error ? DISK_ERROR : 0;
    status |= p08->disk_command ? DISK_BUSY : 0;
    return status;
  }
  case DISK_DATA: {
    if (p08->disk_command) {
      return 0;
    }
    uint8_t data = p08->disk_buffer[p08->disk_position];
    p08->disk_position = (p08->disk_position + 1) % P08_SECTOR_SIZE;
    return data;
  }
  case DISK_CTRL:
    return p08->disk_ctrl;
  case DISK_SIZE_H:
    return disk_size(p08) >> 8;
  case DISK_SIZE_L:
    return disk_size(p08) & 0xFF;
  default:
    return 0;
  }
}

static void write_disk(P08 *p08, uint8_t reg, uint8_t val) {
  if (reg == DISK_CTRL) {
    p08->disk_ctrl = val;
    return;
  }
  if (p08->disk_command) {
    return;
  }

  switch (reg) {
  case DISK_DRIVE:
    p08->disk_drive = val;
    p08->disk_position = 0;
    break;
  case DISK_SECTOR_H:
    p08->disk_sector = (p08->disk_sector & 0x00FF) | (val << 8);
    p08->disk_position = 0;
    break;
  case DISK_SECTOR_L:
    p08->disk_sector = (p08->disk_sector & 0xFF00) | val;
    p08->disk_position = 0;
    break;
  case DISK_COMMAND:
    if (val == DISK_READ || val == DISK_WRITE) {
      p08->disk_command = val;
      p08->disk_error = false;
      p08->disk_position = 0;

      const P08_Drive *drive = current_drive(p08);
      p08->disk_end =
          p08->cycles + (drive ? drive->sector_cycles : P08_SECTOR_CYCLES);
    }
    break;
  case DISK_DATA:
    p08->disk_buffer[p08->disk_position] = val;
    p08->disk_position = (p08->disk_position + 1) % P08_SECTOR_SIZE;
    break;
  default:
    break;
  }
}

static uint8_t read_mouse(P08 *p08, uint8_t reg) {
  switch (reg) {
  case MOUSE_X_H:
    /* The rest of the position belongs to this, even if the mouse moves */
    p08->mouse_low = p08->mouse_x & 0xFF;
    p08->mouse_row = p08->mouse_y;
    return p08->mouse_x >> 8;
  case MOUSE_X_L:
    return p08->mouse_low;
  case MOUSE_Y:
    return p08->mouse_row;
  case MOUSE_BUTTONS:
    return p08->mouse_buttons;
  case MOUSE_CTRL:
    return p08->mouse_ctrl;
  case MOUSE_STATUS: {
    uint8_t status = p08->mouse_status;
    p08->mouse_status = 0;
    return status;
  }
  default:
    return 0;
  }
}

static uint8_t read_printer(const P08 *p08, uint8_t reg) {
  switch (reg) {
  case PRINTER_STATUS:
    return PRINTER_READY | (p08->print_command ? PRINTER_BUSY : 0);
  case PRINTER_MODE:
    return p08->print_mode;
  case PRINTER_LINE_H:
    return p08->print_line >> 8;
  case PRINTER_LINE_L:
    return p08->print_line & 0xFF;
  default:
    return 0;
  }
}

static void start_printer(P08 *p08, uint8_t command) {
  p08->print_command = command;
  p08->print_end = p08->cycles + (command == PRINTER_ROW ? P08_ROW_CYCLES
                                                         : P08_EJECT_CYCLES);
}

/* Puts the row on the page once, or twice with double dots. Rows under the end
   of the page are lost. */
static void print_row(P08 *p08) {
  uint8_t row[P08_PAGE_ROW_SIZE];
  bool doubled = p08->print_mode & PRINTER_DOUBLE;
  for (int i = 0; i < P08_PAGE_ROW_SIZE; i++) {
    row[i] = p08->print_row[doubled ? i / 2 : i];
    if (doubled) {
      uint8_t half = i % 2 ? row[i] & 0x0F : row[i] >> 4;
      row[i] = 0;
      for (int bit = 0; bit < 4; bit++) {
        row[i] |= half >> bit & 1 ? 3 << bit * 2 : 0;
      }
    }
  }
  for (int i = 0; i < (doubled ? 2 : 1); i++) {
    if (p08->print_line < P08_PAGE_HEIGHT) {
      memcpy(p08->page + p08->print_line * P08_PAGE_ROW_SIZE, row,
             sizeof(row));
      p08->print_line++;
    }
  }
  memset(p08->print_row, 0, sizeof(p08->print_row));
  p08->print_position = 0;
}

static void write_printer(P08 *p08, uint8_t reg, uint8_t val) {
  if (p08->print_command) {
    return;
  }

  switch (reg) {
  case PRINTER_DATA:
    p08->print_row[p08->print_position++] = val;
    if (p08->print_position ==
        P08_PAGE_ROW_SIZE / (p08->print_mode & PRINTER_DOUBLE ? 2 : 1)) {
      start_printer(p08, PRINTER_ROW);
    }
    break;
  case PRINTER_COMMAND:
    if (val >= PRINTER_ROW && val <= PRINTER_END) {
      start_printer(p08, val);
    }
    break;
  case PRINTER_MODE:
    p08->print_mode = val;
    memset(p08->print_row, 0, sizeof(p08->print_row));
    p08->print_position = 0;
    break;
  case PRINTER_FEED:
    p08->print_line += val;
    if (p08->print_line > P08_PAGE_HEIGHT) {
      p08->print_line = P08_PAGE_HEIGHT;
    }
    break;
  default:
    break;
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
  case DEVICE_SOUND:
    return A040_read_reg(&p08->a040, reg);
  case DEVICE_DISK:
    return read_disk(p08, reg);
  case DEVICE_SETUP:
    return p08->setup[reg];
  case DEVICE_MOUSE:
    return read_mouse(p08, reg);
  case DEVICE_PRINTER:
    return read_printer(p08, reg);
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
  case DEVICE_SOUND:
    A040_write_reg(&p08->a040, reg, val);
    break;
  case DEVICE_DISK:
    write_disk(p08, reg, val);
    break;
  case DEVICE_SETUP:
    p08->setup[reg] = val;
    p08->setup_changed = true;
    break;
  case DEVICE_MOUSE:
    if (reg == MOUSE_CTRL) {
      p08->mouse_ctrl = val;
    }
    break;
  case DEVICE_PRINTER:
    write_printer(p08, reg, val);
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
  for (int i = 0; i < P08_FLOPPY_COUNT; i++) {
    p08->drives[i].data = p08->floppy_data[i];
    p08->drives[i].size = P08_DISK_SIZE;
    p08->drives[i].sector_cycles = P08_SECTOR_CYCLES;
  }
  p08->drives[P08_HARD_DRIVE].data = p08->hard_data;
  p08->drives[P08_HARD_DRIVE].size = P08_HARD_SIZE;
  p08->drives[P08_HARD_DRIVE].sector_cycles = P08_HARD_SECTOR_CYCLES;
  p08->mouse_x = P08_MOUSE_WIDTH / 2;
  p08->mouse_y = P08_MOUSE_HEIGHT / 2;
  C080_init(&p08->cpu, p08, P08_read, P08_write);
  P08_reset(p08);
}

void P08_reset(P08 *p08) {
  C080_reset(&p08->cpu);
  G020_reset(&p08->g020);
  G160_reset(&p08->g160);
  A040_reset(&p08->a040);

  p08->bank = 0;

  p08->timer = 0;
  p08->timer_ctrl = 0;
  p08->timer_status = 0;

  p08->key_count = 0;
  p08->last_mods = 0;
  p08->key_ctrl = 0;

  p08->mouse_low = 0;
  p08->mouse_row = 0;
  p08->mouse_ctrl = 0;
  p08->mouse_status = 0;

  p08->disk_drive = 0;
  p08->disk_sector = 0;
  p08->disk_command = 0;
  p08->disk_error = false;
  p08->disk_ctrl = 0;
  p08->disk_position = 0;

  /* What is already on the page stays there */
  memset(p08->print_row, 0, sizeof(p08->print_row));
  p08->print_position = 0;
  p08->print_mode = 0;
  p08->print_command = 0;
}

void P08_power_cycle(P08 *p08) {
  memset(p08->main_ram, 0, sizeof(p08->main_ram));
  memset(p08->high_ram, 0, sizeof(p08->high_ram));
  memset(p08->auto_ram, 0, sizeof(p08->auto_ram));
  P08_reset(p08);
}

bool P08_load_rom(P08 *p08, const uint8_t *data, size_t size) {
  if (size > sizeof(p08->auto_rom)) {
    return false;
  }
  memset(p08->auto_rom, 0, sizeof(p08->auto_rom));
  memcpy(p08->auto_rom, data, size);
  return true;
}

bool P08_insert_disk(P08 *p08, int drive, const uint8_t *data, size_t size,
                     bool protected) {
  if (size != p08->drives[drive].size) {
    return false;
  }
  memcpy(p08->drives[drive].data, data, size);
  p08->drives[drive].inserted = true;
  p08->drives[drive].protected = protected;
  P08_clear_changes(p08, drive);
  return true;
}

void P08_eject_disk(P08 *p08, int drive) {
  p08->drives[drive].inserted = false;
  P08_clear_changes(p08, drive);
}

void P08_clear_changes(P08 *p08, int drive) {
  p08->drives[drive].changed = false;
  memset(p08->drives[drive].changed_sectors, 0,
         sizeof(p08->drives[drive].changed_sectors));
}

void P08_press_key(P08 *p08, uint8_t key) {
  if (p08->key_count == P08_KEY_BUFFER) {
    return;
  }
  p08->keys[p08->key_count] = key;
  p08->pressed_mods[p08->key_count] = p08->key_mods;
  p08->key_count++;

  if (p08->key_ctrl & 0x01) {
    C080_trigger_irq(&p08->cpu, P08_IRQ_KEYBOARD);
  }
}

void P08_set_mods(P08 *p08, uint8_t mods) { p08->key_mods = mods; }

static int limit(int value, int count) {
  if (value < 0) {
    return 0;
  }
  return value < count ? value : count - 1;
}

void P08_set_mouse(P08 *p08, int x, int y, uint8_t buttons) {
  x = limit(x, P08_MOUSE_WIDTH);
  y = limit(y, P08_MOUSE_HEIGHT);
  if (x == p08->mouse_x && y == p08->mouse_y && buttons == p08->mouse_buttons) {
    return;
  }

  uint8_t pressed = buttons & ~p08->mouse_buttons;
  p08->mouse_x = x;
  p08->mouse_y = y;
  p08->mouse_buttons = buttons;
  p08->mouse_status |= MOUSE_CHANGED | pressed << 1;

  if (p08->mouse_ctrl & 0x01) {
    C080_trigger_irq(&p08->cpu, P08_IRQ_MOUSE);
  }
}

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

static void update_disk(P08 *p08) {
  if (!p08->disk_command || p08->cycles < p08->disk_end) {
    return;
  }

  P08_Drive *drive = current_drive(p08);
  bool write = p08->disk_command == DISK_WRITE;
  if (!drive || !drive->inserted || p08->disk_sector >= disk_size(p08) ||
      (write && drive->protected)) {
    p08->disk_error = true;
  } else {
    uint8_t *sector = drive->data + p08->disk_sector * P08_SECTOR_SIZE;
    if (write) {
      memcpy(sector, p08->disk_buffer, P08_SECTOR_SIZE);
      drive->changed = true;
      drive->changed_sectors[p08->disk_sector] = true;
    } else {
      memcpy(p08->disk_buffer, sector, P08_SECTOR_SIZE);
    }
  }
  p08->disk_command = 0;

  if (p08->disk_ctrl & 0x01) {
    C080_trigger_irq(&p08->cpu, P08_IRQ_DISK);
  }
}

static void update_printer(P08 *p08) {
  if (!p08->print_command || p08->cycles < p08->print_end) {
    return;
  }
  if (p08->print_command == PRINTER_ROW) {
    print_row(p08);
  } else {
    /* The end of a document only ejects a page that is not empty */
    if (p08->print_command == PRINTER_EJECT || p08->print_line > 0) {
      memcpy(p08->printed_page, p08->page, sizeof(p08->page));
      p08->page_printed = true;
    }
    p08->document_printed |= p08->print_command == PRINTER_END;
    memset(p08->page, 0, sizeof(p08->page));
    p08->print_line = 0;
  }
  p08->print_command = 0;
}

static void update_sound(P08 *p08) {
  while (p08->cycles >= p08->sound_next) {
    int16_t sample;
    if (A040_run(&p08->a040, &sample)) {
      C080_trigger_irq(&p08->cpu, P08_IRQ_SOUND);
    }
    if (p08->sound_count < P08_SOUND_SIZE) {
      p08->sound[p08->sound_count++] = sample;
    }
    p08->sound_next += A040_SAMPLE_CYCLES;
  }
}

void P08_run_frame(P08 *p08) {
  p08->sound_count = 0;
  p08->frames++;
  uint64_t end = p08->frames * P08_CLOCK_HZ / P08_FRAME_HZ;

  while (p08->cycles < end) {
    C080_step(&p08->cpu);
    update_timer(p08);
    update_disk(p08);
    update_printer(p08);
    update_sound(p08);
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
