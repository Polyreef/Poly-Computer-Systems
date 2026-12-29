/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |    ____       ___     ___     ___    |                   |
|                   |   / ___|     / _ \   ( _ )   / _ \   |                   |
|                   |  | |     :: | | | |  / _ \  | | | |  |                   |
|                   |  | |___  :: | |_| | | (_) | | |_| |  |                   |
|                   |   \____|     \___/   \___/   \___/   |                   |
|                   |                                      |                   |
|                   |               EMULATOR               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | test_c080.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly C080 emulator - test program                              |
+-------------+---------------------------------------------------------------*/

#include "c080.h"

#include <stdbool.h>
#include <stdio.h>
#include <string.h>

static uint8_t mem[0x10000];
static C080 cpu;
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

static uint8_t mem_read(void *ctx, uint16_t addr) {
  return ((uint8_t *)ctx)[addr];
}

static void mem_write(void *ctx, uint16_t addr, uint8_t val) {
  ((uint8_t *)ctx)[addr] = val;
}

/* Program at 0x1000, stack at 0xFF00, IVT at 0xFE00, M:N + O = 0x2345 */
/* The handler of vector n is at 0x4000 + n * 0x10 */
static void setup(void) {
  memset(mem, 0, sizeof(mem));
  C080_init(&cpu, mem, mem_read, mem_write);
  cpu.reg_prg = 0x1000;
  cpu.reg_irq = 0x00;
  cpu.reg_ivt = 0xFE;
  cpu.regs[C080_S] = 0xFF;
  cpu.regs[C080_M] = 0x23;
  cpu.regs[C080_N] = 0x40;
  cpu.regs[C080_O] = 0x05;
  for (unsigned vec = 0; vec < 128; vec++) {
    unsigned isr = 0x4000 + vec * 0x10;
    mem[0xFE00 + vec * 2] = isr >> 8;
    mem[0xFE01 + vec * 2] = isr & 0xFF;
  }
}

/* Puts an instruction at PRG and executes it */
static void run(uint8_t opc, uint8_t reg, uint8_t byte2) {
  mem[cpu.reg_prg] = (uint8_t)(opc << 3) | reg;
  if (opc & 0x10) {
    mem[(uint16_t)(cpu.reg_prg + 1)] = byte2;
  }
  C080_step(&cpu);
}

/* Runs an instruction on X (and Y), then checks X and the length */
static void check_alu(uint8_t opc, uint8_t x, uint8_t y, uint8_t byte2,
                      uint8_t expected) {
  setup();
  cpu.regs[C080_X] = x;
  cpu.regs[C080_Y] = y;
  run(opc, C080_X, byte2);
  CHECK(cpu.regs[C080_X], expected);
  CHECK(cpu.regs[C080_Y], y);
  CHECK(cpu.reg_prg, opc & 0x10 ? 0x1002 : 0x1001);
}

static void check_branch(uint8_t opc, uint8_t x, uint8_t y, uint8_t byte2,
                         bool taken) {
  setup();
  cpu.regs[C080_X] = x;
  cpu.regs[C080_Y] = y;
  run(opc, C080_X, byte2);
  CHECK(cpu.reg_prg, taken ? 0x2345 : 0x1002);
}

static void test_reset(void) {
  setup();
  C080_trigger_irq(&cpu, 0);
  C080_step(&cpu);
  C080_trigger_irq(&cpu, 1);
  C080_reset(&cpu);
  for (int reg = 0; reg < 8; reg++) {
    CHECK(cpu.regs[reg], 0);
  }
  CHECK(cpu.reg_prg, 0);
  CHECK(cpu.reg_ivt, 0);
  CHECK(cpu.reg_irq, 0x80);
  CHECK(cpu.irq_pending, 0);
  CHECK(cpu.irq_active, 0);
}

static void test_alu(void) {
  check_alu(C080_NOT, 0xA5, 0, 0, 0x5A);
  check_alu(C080_SHL, 0x81, 0, 0, 0x02);
  check_alu(C080_SHR, 0x81, 0, 0, 0x40);
  check_alu(C080_ADI, 0xFF, 0, 3, 0x02);
  check_alu(C080_SUI, 0x01, 0, 3, 0xFE);
  check_alu(C080_LDI, 0x00, 0, 0xAB, 0xAB);
  check_alu(C080_LDR, 0x11, 0x22, C080_Y, 0x22);
  check_alu(C080_ADD, 0xF0, 0x22, C080_Y, 0x12);
  check_alu(C080_SUB, 0x10, 0x22, C080_Y, 0xEE);
  check_alu(C080_AND, 0xF0, 0x3C, C080_Y, 0x30);
  check_alu(C080_IOR, 0xF0, 0x3C, C080_Y, 0xFC);
  check_alu(C080_EOR, 0xF0, 0x3C, C080_Y, 0xCC);
  check_alu(C080_NOP, 0x11, 0x22, 0, 0x11);
  check_alu(C080_UNI, 0x11, 0x22, C080_Y, 0x11);
  /* Unused bits of the second byte are ignored */
  check_alu(C080_LDR, 0x11, 0x22, 0xF8 | C080_Y, 0x22);
}

static void test_swap(void) {
  setup();
  cpu.regs[C080_X] = 0x11;
  cpu.regs[C080_Y] = 0x22;
  run(C080_LSR, C080_X, C080_Y);
  CHECK(cpu.regs[C080_X], 0x22);
  CHECK(cpu.regs[C080_Y], 0x11);
  CHECK(cpu.reg_prg, 0x1002);
}

static void test_special_registers(void) {
  setup();
  cpu.regs[C080_X] = 0x5A;
  run(C080_SIR, C080_X, 0);
  CHECK(cpu.reg_irq, 0x5A);
  run(C080_GIR, C080_Y, 0);
  CHECK(cpu.regs[C080_Y], 0x5A);
  cpu.regs[C080_X] = 0xC3;
  run(C080_STR, C080_X, 0);
  CHECK(cpu.reg_ivt, 0xC3);
  run(C080_GTR, C080_Z, 0);
  CHECK(cpu.regs[C080_Z], 0xC3);
  CHECK(cpu.reg_prg, 0x1004);
}

static void test_memory(void) {
  setup();
  cpu.regs[C080_X] = 0x77;
  run(C080_STM, C080_X, 0);
  CHECK(mem[0x2345], 0x77);
  run(C080_LDM, C080_Y, 0);
  CHECK(cpu.regs[C080_Y], 0x77);

  /* The offset carries into the high byte */
  cpu.regs[C080_N] = 0xFF;
  run(C080_STM, C080_X, 0);
  CHECK(mem[0x2404], 0x77);
}

static void test_stack(void) {
  setup();
  cpu.regs[C080_X] = 0x12;
  run(C080_PSH, C080_X, 0);
  CHECK(cpu.regs[C080_T], 0xFF);
  CHECK(mem[0xFFFF], 0x12);
  run(C080_POP, C080_Y, 0);
  CHECK(cpu.regs[C080_Y], 0x12);
  /* The stack pointer wraps inside its page */
  CHECK(cpu.regs[C080_T], 0x00);
  CHECK(cpu.regs[C080_S], 0xFF);
}

static void test_jumps(void) {
  setup();
  run(C080_JMP, 0, 0);
  CHECK(cpu.reg_prg, 0x2345);

  setup();
  run(C080_JSR, 0, 0);
  CHECK(cpu.reg_prg, 0x2345);
  CHECK(mem[0xFFFF], 0x10);
  CHECK(mem[0xFFFE], 0x01);
  run(C080_RTS, 0, 0);
  CHECK(cpu.reg_prg, 0x1001);
  CHECK(cpu.regs[C080_T], 0x00);

  check_branch(C080_JEI, 5, 0, 5, true);
  check_branch(C080_JEI, 5, 0, 6, false);
  check_branch(C080_JLI, 4, 0, 5, true);
  check_branch(C080_JLI, 5, 0, 5, false);
  check_branch(C080_JLI, 0xFF, 0, 1, false);
  check_branch(C080_JER, 5, 5, C080_Y, true);
  check_branch(C080_JER, 5, 6, C080_Y, false);
  check_branch(C080_JLR, 4, 5, C080_Y, true);
  check_branch(C080_JLR, 5, 5, C080_Y, false);
  check_branch(C080_JLR, 0xFF, 1, C080_Y, false);
}

static void test_software_interrupts(void) {
  setup();
  cpu.reg_irq = 0xFF; /* INT cannot be masked */
  run(C080_INT, 0, 0x08);
  CHECK(cpu.reg_prg, 0x4080);
  run(C080_RTS, 0, 0);
  CHECK(cpu.reg_prg, 0x1002);
  run(C080_INT, 0, 0x7F);
  CHECK(cpu.reg_prg, 0x47F0);

  /* The top bit is ignored, so the vector stays inside the IVT */
  setup();
  run(C080_INT, 0, 0x88);
  CHECK(cpu.reg_prg, 0x4080);

  /* INT inside a hardware handler does not end it */
  setup();
  C080_trigger_irq(&cpu, 3);
  run(C080_NOP, 0, 0);
  run(C080_INT, 0, 0x08);
  run(C080_RTS, 0, 0);
  CHECK(cpu.irq_active, 1 << 3);
}

/* C080_step enters the handler, then executes the NOP (0x00) found there */
static void test_hardware_interrupts(void) {
  for (uint8_t irq = 0; irq < 8; irq++) {
    unsigned isr = 0x4000 + irq * 0x10;

    setup();
    C080_trigger_irq(&cpu, irq);
    C080_step(&cpu);
    CHECK(cpu.reg_prg, isr + 1);
    CHECK(cpu.irq_pending, 0);
    CHECK(cpu.irq_active, 1 << irq);
    run(C080_RTI, 0, 0);
    CHECK(cpu.reg_prg, 0x1000);
    CHECK(cpu.irq_active, 0);
    CHECK(cpu.regs[C080_T], 0);

    /* Masked by its own bit: waits, then runs when unmasked */
    setup();
    cpu.reg_irq = 0x80 >> irq;
    C080_trigger_irq(&cpu, irq);
    C080_step(&cpu);
    CHECK(cpu.reg_prg, irq == 0 ? isr + 1 : 0x1001);
    cpu.reg_irq = 0;
    C080_step(&cpu);
    CHECK(cpu.reg_prg, irq == 0 ? isr + 2 : isr + 1);

    /* Not affected by the mask bits of the others */
    setup();
    cpu.reg_irq = 0x7F & ~(0x80 >> irq);
    C080_trigger_irq(&cpu, irq);
    C080_step(&cpu);
    CHECK(cpu.reg_prg, isr + 1);

    /* Masked by I, except the NMI */
    setup();
    cpu.reg_irq = 0x80;
    C080_trigger_irq(&cpu, irq);
    C080_step(&cpu);
    CHECK(cpu.reg_prg, irq == 0 ? isr + 1 : 0x1001);
  }

  setup();
  C080_trigger_irq(&cpu, 8);
  C080_trigger_irq(&cpu, 255);
  CHECK(cpu.irq_pending, 0);
}

static void test_interrupt_priority(void) {
  /* Nothing is lost, the lowest number goes first */
  setup();
  C080_trigger_irq(&cpu, 0);
  C080_trigger_irq(&cpu, 5);
  C080_trigger_irq(&cpu, 3);
  C080_step(&cpu);
  CHECK(cpu.reg_prg, 0x4001);
  run(C080_RTI, 0, 0);
  C080_step(&cpu);
  CHECK(cpu.reg_prg, 0x4031);
  run(C080_RTI, 0, 0);
  C080_step(&cpu);
  CHECK(cpu.reg_prg, 0x4051);
  run(C080_RTI, 0, 0);
  CHECK(cpu.reg_prg, 0x1000);

  /* A masked IRQ does not block a lower priority one */
  setup();
  cpu.reg_irq = 0x80 >> 2;
  C080_trigger_irq(&cpu, 2);
  C080_trigger_irq(&cpu, 4);
  C080_step(&cpu);
  CHECK(cpu.reg_prg, 0x4041);

  /* The same or a lower priority waits for the handler to finish */
  setup();
  C080_trigger_irq(&cpu, 3);
  C080_step(&cpu);
  C080_trigger_irq(&cpu, 3);
  C080_trigger_irq(&cpu, 4);
  C080_step(&cpu);
  CHECK(cpu.reg_prg, 0x4032);
  CHECK(cpu.regs[C080_T], 0xFE);

  /* A higher priority interrupts it, and RTI ends only that one */
  C080_trigger_irq(&cpu, 1);
  C080_step(&cpu);
  CHECK(cpu.reg_prg, 0x4011);
  CHECK(cpu.irq_active, (1 << 1) | (1 << 3));
  run(C080_RTI, 0, 0);
  CHECK(cpu.reg_prg, 0x4032);
  CHECK(cpu.irq_active, 1 << 3);
}

int main(void) {
  test_reset();
  test_alu();
  test_swap();
  test_special_registers();
  test_memory();
  test_stack();
  test_jumps();
  test_software_interrupts();
  test_hardware_interrupts();
  test_interrupt_priority();

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
