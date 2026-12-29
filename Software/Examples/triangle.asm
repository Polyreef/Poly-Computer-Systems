; Triangle - Draws the Sierpinski triangle in graphics mode
;
; A pixel is lit if (x & y) == 0. The 8 pixels of a byte only differ in the
; low 3 bits of x, so each byte is either 0 or a pattern that depends on y.

.INC "../Common08/common08.asm"

.ORG BOOT_AREA

  PUT GPU_PAL2, $0E ; Yellow on black, the G020 ignores it
  PUT GPU_BANK, 0
  CALL clear_bank
  PUT GPU_BANK, 1
  CALL clear_bank
  PUT GPU_BANK, 0
  PUT GPU_MODE, 120

  PUT addr_h, VIDEO >> 8
  PUT addr_l, 0
  LDI Y, 0
@row:
  ; X = pattern of the row
  LDR X, Y
  LDI Z, 7
  AND X, Z
  LDI Z, patterns & $FF
  ADD Z, X
  LDI M, patterns >> 8
  LDR N, Z
  LDM X
  STORE pattern, X

  LDI Z, 0
@byte:
  ; X = 0 outside of the triangle, it is 32 bytes wide in the middle
  LDI X, 0
  IFLT Z, 4, @write
  IFLT Z, 36, @inside
  GOTO @write
@inside:
  LDR X, Z
  SUI X, 4
  SHL X
  SHL X
  SHL X
  AND X, Y
  IFNZ X, @empty
  LOAD X, pattern
  GOTO @write
@empty:
  LDI X, 0

@write:
  PSH Y
  LOAD Y, addr_l
  LOAD M, addr_h
  LDR N, Y
  STM X
  ADI Y, 1
  STORE addr_l, Y
  IFNZ Y, @same_page
  LOAD Y, addr_h
  ADI Y, 1
  IFLT Y, (VIDEO >> 8) + 16, @same_bank
  PUT GPU_BANK, 1
  LDI Y, VIDEO >> 8
@same_bank:
  STORE addr_h, Y
@same_page:
  POP Y

  ADI Z, 1
  IFLT Z, 40, @byte
  ADI Y, 1
  IFLT Y, 200, @row

@wait:
  LOAD X, KEY_STATUS
  IFEQ X, 0, @wait
  LOAD X, KEY_DATA
  RTS

; Fills the video window with 0
clear_bank:
  TEXT VIDEO
@byte:
  LDR M, Y
  LDR N, Z
  STM O
  ADI Z, 1
  IFNZ Z, @byte
  ADI Y, 1
  IFLT Y, (VIDEO >> 8) + 16, @byte
  RTS

patterns: .DEF $FF, $AA, $CC, $88, $F0, $A0, $C0, $80

addr_h:  .RES 1
addr_l:  .RES 1
pattern: .RES 1

SYSTEM_DISK 1
