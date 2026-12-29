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
| FILE        | c080.h                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly C080 emulator - header file                               |
+-------------+----------------------------------------------------------------+
| LICENCE     | Zlib                                                           |
+-------------+---------------------------------------------------------------*/

#ifndef C080_H
#define C080_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define C080_HI5(byte) (byte >> 3)
#define C080_LO3(byte) (byte & 0x7)
#define C080_LONG(opc) (opc & 0x10)

#define C080_U8_TO_U16(hi, lo) ((hi << 8) | lo)
#define C080_U16_TO_U8HI(word) (word >> 8)
#define C080_U16_TO_U8LO(word) (word & 0xFF)

#define C080_I_MASKED(irq) (irq & 0x80)

typedef enum C080_Register {
  C080_M = 0,
  C080_N = 1,
  C080_O = 2,
  C080_S = 3,
  C080_T = 4,
  C080_X = 5,
  C080_Y = 6,
  C080_Z = 7,
} C080_Register;

typedef enum C080_Opcode {
  C080_NOP = 0x00,
  C080_JMP = 0x01,
  C080_JSR = 0x02,
  C080_RTS = 0x03,
  C080_RTI = 0x04,
  C080_NOT = 0x05,
  C080_SHL = 0x06,
  C080_SHR = 0x07,
  C080_SIR = 0x08,
  C080_GIR = 0x09,
  C080_STR = 0x0A,
  C080_GTR = 0x0B,
  C080_STM = 0x0C,
  C080_LDM = 0x0D,
  C080_PSH = 0x0E,
  C080_POP = 0x0F,
  C080_INT = 0x10,
  C080_ADI = 0x11,
  C080_SUI = 0x12,
  C080_JEI = 0x13,
  C080_JLI = 0x14,
  C080_LDI = 0x15,
  C080_LDR = 0x16,
  C080_LSR = 0x17,
  C080_ADD = 0x18,
  C080_SUB = 0x19,
  C080_AND = 0x1A,
  C080_IOR = 0x1B,
  C080_EOR = 0x1C,
  C080_JER = 0x1D,
  C080_JLR = 0x1E,
  C080_UNI = 0x1F,
} C080_Opcode;

typedef struct C080 {
  uint8_t regs[8];

  uint8_t reg_irq;
  uint8_t reg_ivt;

  uint16_t reg_prg;

  uint8_t irq_pending; // Bit n: IRQ n is waiting
  uint8_t irq_active;  // Bit n: the handler of IRQ n is running

  void *ctx;

  uint8_t (*read)(void *ctx, uint16_t);
  void (*write)(void *ctx, uint16_t, uint8_t);
} C080;

// Requests a hardware interrupt (0: NMI, 1-7: maskable), others are ignored
void C080_trigger_irq(C080 *cpu, uint8_t irq_num);
// Called by C080_step, there is no need to call it separately
void C080_handle_irq(C080 *cpu);

// Enters a waiting interrupt (if any), then executes one instruction
void C080_step(C080 *cpu);
void C080_reset(C080 *cpu);
void C080_init(C080 *cpu, void *ctx, uint8_t (*read)(void *ctx, uint16_t),
               void (*write)(void *ctx, uint16_t, uint8_t));

void C080_nop(C080 *cpu);
void C080_jmp(C080 *cpu);
void C080_jsr(C080 *cpu);
void C080_rts(C080 *cpu);
void C080_rti(C080 *cpu);
void C080_not(C080 *cpu, uint8_t reg);
void C080_shl(C080 *cpu, uint8_t reg);
void C080_shr(C080 *cpu, uint8_t reg);
void C080_sir(C080 *cpu, uint8_t src);
void C080_gir(C080 *cpu, uint8_t dst);
void C080_str(C080 *cpu, uint8_t src);
void C080_gtr(C080 *cpu, uint8_t dst);
void C080_stm(C080 *cpu, uint8_t src);
void C080_ldm(C080 *cpu, uint8_t dst);
void C080_psh(C080 *cpu, uint8_t src);
void C080_pop(C080 *cpu, uint8_t dst);
void C080_int(C080 *cpu, uint8_t imm);
void C080_adi(C080 *cpu, uint8_t reg, uint8_t imm);
void C080_sui(C080 *cpu, uint8_t reg, uint8_t imm);
void C080_jei(C080 *cpu, uint8_t reg, uint8_t imm);
void C080_jli(C080 *cpu, uint8_t reg, uint8_t imm);
void C080_ldi(C080 *cpu, uint8_t dst, uint8_t imm);
void C080_ldr(C080 *cpu, uint8_t dst, uint8_t src);
void C080_lsr(C080 *cpu, uint8_t dst, uint8_t src);
void C080_add(C080 *cpu, uint8_t dst, uint8_t src);
void C080_sub(C080 *cpu, uint8_t dst, uint8_t src);
void C080_and(C080 *cpu, uint8_t dst, uint8_t src);
void C080_ior(C080 *cpu, uint8_t dst, uint8_t src);
void C080_eor(C080 *cpu, uint8_t dst, uint8_t src);
void C080_jer(C080 *cpu, uint8_t dst, uint8_t src);
void C080_jlr(C080 *cpu, uint8_t dst, uint8_t src);
void C080_uni(C080 *cpu, uint8_t dst, uint8_t src);

#ifdef __cplusplus
}
#endif

#endif // C080_H
