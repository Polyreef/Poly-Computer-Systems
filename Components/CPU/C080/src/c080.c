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
+-------------+--------------------------------------------------+-------------+
|             | This project is licensed under the Zlib licence! |             |
|             +--------------------------------------------------+             |
|                                                                              |
| Copyright (c) 2026-2027 Bence Gyula Veress (Polyreef)                        |
|                                                                              |
| This software is provided ‘as-is’, without any express or implied            |
| warranty. In no event will the authors be held liable for any damages        |
| arising from the use of this software.                                       |
|                                                                              |
| Permission is granted to anyone to use this software for any purpose,        |
| including commercial applications, and to alter it and redistribute it       |
| freely, subject to the following restrictions:                               |
|                                                                              |
| 1. The origin of this software must not be misrepresented; you must not      |
| claim that you wrote the original software. If you use this software         |
| in a product, an acknowledgment in the product documentation would be        |
| appreciated but is not required.                                             |
|                                                                              |
| 2. Altered source versions must be plainly marked as such, and must not be   |
| misrepresented as being the original software.                               |
|                                                                              |
| 3. This notice may not be removed or altered from any source                 |
| distribution.                                                                |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | c080.c                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly C080 emulator - source file                               |
+-------------+----------------------------------------------------------------+
| LICENCE     | Zlib                                                           |
+-------------+---------------------------------------------------------------*/

#include "c080.h"

static inline uint8_t fetch(C080 *cpu) {
  return cpu->read(cpu->ctx, cpu->reg_prg++);
}

static inline void push(C080 *cpu, uint8_t val) {
  uint16_t sp = C080_U8_TO_U16(cpu->regs[C080_S], cpu->regs[C080_T]);
  cpu->regs[C080_T]--;
  sp = C080_U8_TO_U16(cpu->regs[C080_S], cpu->regs[C080_T]);
  cpu->write(cpu->ctx, sp, val);
}

static inline uint8_t pop(C080 *cpu) {
  uint16_t sp = C080_U8_TO_U16(cpu->regs[C080_S], cpu->regs[C080_T]);
  uint8_t val = cpu->read(cpu->ctx, sp);
  cpu->regs[C080_T]++;
  return val;
}

static inline void enter_isr(C080 *cpu, uint8_t vec_num) {
  push(cpu, C080_U16_TO_U8HI(cpu->reg_prg));
  push(cpu, C080_U16_TO_U8LO(cpu->reg_prg));

  uint16_t vec = C080_U8_TO_U16(cpu->reg_ivt, vec_num << 1);
  uint8_t isr_hi = cpu->read(cpu->ctx, vec);
  uint8_t isr_lo = cpu->read(cpu->ctx, vec + 1);
  cpu->reg_prg = C080_U8_TO_U16(isr_hi, isr_lo);
}

void C080_trigger_irq(C080 *cpu, uint8_t irq_num) {
  if (irq_num > 7) {
    return;
  }

  cpu->irq_pending |= 1 << irq_num;
}

void C080_handle_irq(C080 *cpu) {
  // Lower number = higher priority, the NMI (0) always comes first
  for (uint8_t irq_num = 0; irq_num < 8; irq_num++) {
    uint8_t irq_bit = 1 << irq_num;

    // Only a higher priority IRQ can interrupt a running handler
    if (cpu->irq_active & irq_bit) {
      return;
    }

    if (!(cpu->irq_pending & irq_bit)) {
      continue;
    }

    if (irq_num != 0) {
      if (C080_I_MASKED(cpu->reg_irq)) {
        return;
      }

      uint8_t mask = 1 << (7 - irq_num);
      if (cpu->reg_irq & mask) {
        continue;
      }
    }

    cpu->irq_pending &= ~irq_bit;
    cpu->irq_active |= irq_bit;
    enter_isr(cpu, irq_num);
    return;
  }
}

void C080_step(C080 *cpu) {
  C080_handle_irq(cpu);

  uint8_t byte1 = fetch(cpu);
  uint8_t byte2 = 0;
  uint8_t opc = C080_HI5(byte1);
  if (C080_LONG(opc)) {
    byte2 = fetch(cpu);
  }

  switch (opc) {
  case C080_NOP:
    C080_nop(cpu);
    break;
  case C080_JMP:
    C080_jmp(cpu);
    break;
  case C080_JSR:
    C080_jsr(cpu);
    break;
  case C080_RTS:
    C080_rts(cpu);
    break;
  case C080_RTI:
    C080_rti(cpu);
    break;
  case C080_NOT:
    C080_not(cpu, C080_LO3(byte1));
    break;
  case C080_SHL:
    C080_shl(cpu, C080_LO3(byte1));
    break;
  case C080_SHR:
    C080_shr(cpu, C080_LO3(byte1));
    break;
  case C080_SIR:
    C080_sir(cpu, C080_LO3(byte1));
    break;
  case C080_GIR:
    C080_gir(cpu, C080_LO3(byte1));
    break;
  case C080_STR:
    C080_str(cpu, C080_LO3(byte1));
    break;
  case C080_GTR:
    C080_gtr(cpu, C080_LO3(byte1));
    break;
  case C080_STM:
    C080_stm(cpu, C080_LO3(byte1));
    break;
  case C080_LDM:
    C080_ldm(cpu, C080_LO3(byte1));
    break;
  case C080_PSH:
    C080_psh(cpu, C080_LO3(byte1));
    break;
  case C080_POP:
    C080_pop(cpu, C080_LO3(byte1));
    break;
  case C080_INT:
    C080_int(cpu, byte2);
    break;
  case C080_ADI:
    C080_adi(cpu, C080_LO3(byte1), byte2);
    break;
  case C080_SUI:
    C080_sui(cpu, C080_LO3(byte1), byte2);
    break;
  case C080_JEI:
    C080_jei(cpu, C080_LO3(byte1), byte2);
    break;
  case C080_JLI:
    C080_jli(cpu, C080_LO3(byte1), byte2);
    break;
  case C080_LDI:
    C080_ldi(cpu, C080_LO3(byte1), byte2);
    break;
  case C080_LDR:
    C080_ldr(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_LSR:
    C080_lsr(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_ADD:
    C080_add(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_SUB:
    C080_sub(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_AND:
    C080_and(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_IOR:
    C080_ior(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_EOR:
    C080_eor(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_JER:
    C080_jer(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_JLR:
    C080_jlr(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  case C080_UNI:
    C080_uni(cpu, C080_LO3(byte1), C080_LO3(byte2));
    break;
  }
}

void C080_reset(C080 *cpu) {
  for (unsigned long reg = 0; reg < sizeof(cpu->regs); reg++) {
    cpu->regs[reg] = 0x00;
  }
  cpu->reg_irq = 0x80; // IRQs 1-7 are masked until the program is ready
  cpu->reg_ivt = 0x00;
  cpu->reg_prg = 0x0000;

  cpu->irq_pending = 0x00;
  cpu->irq_active = 0x00;
}

void C080_init(C080 *cpu, void *ctx, uint8_t (*read)(void *, uint16_t),
               void (*write)(void *, uint16_t, uint8_t)) {
  C080_reset(cpu);

  cpu->ctx = ctx;
  cpu->read = read;
  cpu->write = write;
}

void C080_nop(C080 *cpu) { (void)cpu; }

void C080_jmp(C080 *cpu) {
  cpu->reg_prg =
      C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) + cpu->regs[C080_O];
}

void C080_jsr(C080 *cpu) {
  uint8_t prg_hi = C080_U16_TO_U8HI(cpu->reg_prg);
  uint8_t prg_lo = C080_U16_TO_U8LO(cpu->reg_prg);
  push(cpu, prg_hi);
  push(cpu, prg_lo);

  cpu->reg_prg =
      C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) + cpu->regs[C080_O];
}

void C080_rts(C080 *cpu) {
  uint8_t prg_lo = pop(cpu);
  uint8_t prg_hi = pop(cpu);
  cpu->reg_prg = C080_U8_TO_U16(prg_hi, prg_lo);
}

void C080_rti(C080 *cpu) {
  // The running handler is always the active IRQ with the highest priority,
  // which is the lowest set bit
  cpu->irq_active &= cpu->irq_active - 1;

  uint8_t prg_lo = pop(cpu);
  uint8_t prg_hi = pop(cpu);
  cpu->reg_prg = C080_U8_TO_U16(prg_hi, prg_lo);
}

void C080_not(C080 *cpu, uint8_t reg) { cpu->regs[reg] = ~cpu->regs[reg]; }

void C080_shl(C080 *cpu, uint8_t reg) { cpu->regs[reg] <<= 1; }

void C080_shr(C080 *cpu, uint8_t reg) { cpu->regs[reg] >>= 1; }

void C080_sir(C080 *cpu, uint8_t src) { cpu->reg_irq = cpu->regs[src]; }

void C080_gir(C080 *cpu, uint8_t dst) { cpu->regs[dst] = cpu->reg_irq; }

void C080_str(C080 *cpu, uint8_t src) { cpu->reg_ivt = cpu->regs[src]; }

void C080_gtr(C080 *cpu, uint8_t dst) { cpu->regs[dst] = cpu->reg_ivt; }

void C080_stm(C080 *cpu, uint8_t src) {
  uint16_t mem =
      C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) + cpu->regs[C080_O];
  cpu->write(cpu->ctx, mem, cpu->regs[src]);
}

void C080_ldm(C080 *cpu, uint8_t dst) {
  uint16_t mem =
      C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) + cpu->regs[C080_O];
  cpu->regs[dst] = cpu->read(cpu->ctx, mem);
}

void C080_psh(C080 *cpu, uint8_t src) { push(cpu, cpu->regs[src]); }

void C080_pop(C080 *cpu, uint8_t dst) { cpu->regs[dst] = pop(cpu); }

void C080_int(C080 *cpu, uint8_t imm) {
  // The IVT has 128 vectors, so the top bit is ignored
  enter_isr(cpu, imm & 0x7F);
}

void C080_adi(C080 *cpu, uint8_t reg, uint8_t imm) { cpu->regs[reg] += imm; }

void C080_sui(C080 *cpu, uint8_t reg, uint8_t imm) { cpu->regs[reg] -= imm; }

void C080_jei(C080 *cpu, uint8_t reg, uint8_t imm) {
  if (cpu->regs[reg] == imm) {
    cpu->reg_prg = C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) +
                   cpu->regs[C080_O];
  }
}

void C080_jli(C080 *cpu, uint8_t reg, uint8_t imm) {
  if (cpu->regs[reg] < imm) {
    cpu->reg_prg = C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) +
                   cpu->regs[C080_O];
  }
}

void C080_ldi(C080 *cpu, uint8_t dst, uint8_t imm) { cpu->regs[dst] = imm; }

void C080_ldr(C080 *cpu, uint8_t dst, uint8_t src) {
  cpu->regs[dst] = cpu->regs[src];
}

void C080_lsr(C080 *cpu, uint8_t dst, uint8_t src) {
  uint8_t tmp = cpu->regs[dst];
  cpu->regs[dst] = cpu->regs[src];
  cpu->regs[src] = tmp;
}

void C080_add(C080 *cpu, uint8_t dst, uint8_t src) {
  cpu->regs[dst] += cpu->regs[src];
}

void C080_sub(C080 *cpu, uint8_t dst, uint8_t src) {
  cpu->regs[dst] -= cpu->regs[src];
}

void C080_and(C080 *cpu, uint8_t dst, uint8_t src) {
  cpu->regs[dst] &= cpu->regs[src];
}

void C080_ior(C080 *cpu, uint8_t dst, uint8_t src) {
  cpu->regs[dst] |= cpu->regs[src];
}

void C080_eor(C080 *cpu, uint8_t dst, uint8_t src) {
  cpu->regs[dst] ^= cpu->regs[src];
}

void C080_jer(C080 *cpu, uint8_t dst, uint8_t src) {
  if (cpu->regs[dst] == cpu->regs[src]) {
    cpu->reg_prg = C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) +
                   cpu->regs[C080_O];
  }
}

void C080_jlr(C080 *cpu, uint8_t dst, uint8_t src) {
  if (cpu->regs[dst] < cpu->regs[src]) {
    cpu->reg_prg = C080_U8_TO_U16(cpu->regs[C080_M], cpu->regs[C080_N]) +
                   cpu->regs[C080_O];
  }
}

void C080_uni(C080 *cpu, uint8_t dst, uint8_t src) {
  (void)cpu;
  (void)dst;
  (void)src;
}
