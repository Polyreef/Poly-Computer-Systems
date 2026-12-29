; Office08 - Names and macros for its apps
;
; This file does not add any bytes to the program. An app includes it first, and
; the routines (store.asm, type.asm, print.asm...) after its own code.

.OPT ; Shorter programs

.INC "../Desk08/desk08.asm"
.INC "../Apps/decimal_names.asm"

;----------------------------------- Memory -----------------------------------

; The end of the app area. The app and store.asm can use what is before it.
line_bits   = $9B00 ; Text that is drawn, also for reading and writing files
pick_memory = $9D00 ; For pick.asm: line_bits is not needed while that is open,
                    ; only its last 168 bytes, from $9E00, have to be kept
words       = $9F00 ; Variables with 2 bytes, for LOADW, STOREW and IFLESS2
bytes       = $9F40 ; Other variables of the app

; Parts that are only loaded when they are needed, see parts.asm
PART_AREA    = APP_START + 512
PART_SECTORS = 8
PART_SIZE    = PART_SECTORS * 512

;----------------------------------- Macros -----------------------------------

; Go to addr if a < b, both are registers
.MAC IFLESS a, b, addr
  POINT addr
  JLR a, b
.CAM

; Go to addr if a == b
.MAC IFSAME a, b, addr
  POINT addr
  JER a, b
.CAM

; Go to addr if Y:Z < the number at word, which must be in the page of words.
; Uses X.
.MAC IFLESS2 word, addr
  LDI X, (word) & $FF
  CALL less2
  IFNZ X, addr
.CAM

; The byte at to = the one at from, uses X
.MAC COPY to, from
  LOAD X, from
  STORE to, X
.CAM

; LOAD2 and STORE2 for the variables in the page of words, they are shorter
.MAC LOADW addr
  POINT addr
  LDM Y
  ADI N, 1
  LDM Z
.CAM

.MAC STOREW addr
  POINT addr
  STM Y
  ADI N, 1
  STM Z
.CAM

.MAC COPY2 to, from
  COPY to, from
  COPY (to) + 1, (from) + 1
.CAM

; The start of a part, and its end
.MAC PART number
  .ORG APP_END + (number - 1) * PART_SIZE
  .RUN PART_AREA
.CAM

; Loads the part, no register changes
.MAC NEED number
  PSH X
  LDI X, number
  CALL need_part
  POP X
.CAM

.MAC PUT2 to, value
  PUT to, (value) >> 8
  PUT (to) + 1, (value) & $FF
.CAM

; Adds or subtracts 1, X = the new value
.MAC INC at
  LOAD X, at
  ADI X, 1
  STM X
.CAM

.MAC DEC at
  LOAD X, at
  SUI X, 1
  STM X
.CAM

; The same with 2 bytes, X is not useful after them
.MAC INC2 at
  INC (at) + 1
  IFNZ X, @done
  INC at
@done:
.CAM

.MAC DEC2 at
  DEC (at) + 1
  IFLT X, $FF, @done
  DEC at
@done:
.CAM
