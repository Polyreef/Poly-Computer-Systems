; Prepares the letters of code.asm, only needed once

; The letters of the font have different widths, but here all of them need the
; same: the narrow ones move to the middle, the wide ones are replaced
glyph_start:
  LOAD X, SYS_MODEL
  SUI X, 1
  STORE tint_on, X
  LDI X, 0
@wide:
  STORE wide_index, X
  GET Y, wide_letters, X
  ADI X, 1
  GET Z, wide_letters, X
  STORE @to + 1, Y
  STORE @to + 3, Z
  LDI Z, 0
@row:
  ADI X, 1
  GET Y, wide_letters, X
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  STM Y
  LDI O, 0
  ADI Z, 1
  IFLT Z, 7, @row
  ADI X, 1
  IFLT X, 4 * 9, @wide
  TEXT font
  LDI X, 0
@next:
  STORE @index + 1, X
  SET glyph_high, X, Y
  SET glyph_low, X, Z
  GET X, font_widths, X
  IFLT X, 5, @narrow
@ready:
  LDI X, 9
  CALL add2
@index:
  LDI X, 0 ; Patched
  ADI X, 1
  IFLT X, 95, @next
  RTS
@narrow: ; 2: 2 pixels to the right, 3 and 4: only 1
  STORE wide_index, X
  LDI X, 0
@move:
  LDR M, Y
  LDR N, Z
  LDR O, X
  PSH X
  LDM X
  SHR X
  STM X
  LDI O, 0
  LOAD M, wide_index
  LDR X, M
  IFEQ X, 2, @again
@moved:
  POP X
  ADI X, 1
  IFLT X, 9, @move
  GOTO @ready
@again:
  POP X
  PSH X
  LDR M, Y
  LDR N, Z
  LDR O, X
  LDM X
  SHR X
  STM X
  LDI O, 0
  GOTO @moved

wide_letters: ; Address, 7 rows
  WORD font + ('M' - ' ') * 9
  .DEF $88, $D8, $A8, $A8, $88, $88, $88
  WORD font + ('W' - ' ') * 9
  .DEF $88, $88, $88, $A8, $A8, $D8, $88
  WORD font + ('m' - ' ') * 9
  .DEF $00, $00, $D0, $A8, $A8, $A8, $A8
  WORD font + ('w' - ' ') * 9
  .DEF $00, $00, $88, $88, $A8, $A8, $50
wide_index: .RES 1
