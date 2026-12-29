; The letters of Office08: every one has its own width, and can be bold,
; underlined or large. The text is drawn in line_bits, then shown in a window or
; printed.
;
; line_bits has 38 bytes for a row, so 304 pixels, and 18 rows at most.

LINE_BYTES = 38
FONT_ROWS  = 9

BOLD      = 1 ; Bits of type_style
UNDERLINE = 2
LARGE     = 4

OP_SHR_X = $3D
OP_SHL_Y = $36

; Makes line_bits empty
type_clear:
  LDI X, 0
  STORE type_col, X
  STORE type_bit, X
  LDR Z, X
@next:
  LDI M, line_bits >> 8
  LDR N, Z
  STM X
  ADI M, 1
  STM X
  ADI M, 1
  STM X
  ADI Z, 1
  IFNZ Z, @next
  RTS

; Y = place of the letter X in the font, 0 - 94
type_index:
  LDR Y, X
  SUI Y, ' '
  IFLT Y, 95, @end
  LDI Y, '?' - ' '
@end:
  RTS

; X = width of the letter X, with the space after it
type_width:
  CALL type_index
  GET X, font_widths, Y
  LOAD Y, type_style
  LDI Z, BOLD
  AND Z, Y
  ADD X, Z
  LDI Z, LARGE
  AND Z, Y
  IFEQ Z, 0, @end
  SHL X
@end:
  RTS

; Moves X pixels to the right
type_move:
  LOAD Y, type_bit
  ADD X, Y
  LDI Y, 7
  AND Y, X
  STORE type_bit, Y
  SHR X
  SHR X
  SHR X
  LOAD Y, type_col
  ADD X, Y
  STORE type_col, X
  RTS

; Draws the text at Y:Z
type_text:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  PSH Y
  PSH Z
  CALL type_char
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, type_text
  ADI Y, 1
  GOTO type_text
@end:
  RTS

; Draws the letter X, and moves after it
type_char:
  STORE type_letter, X
  LOAD Y, type_col ; Nothing is drawn after the end of the line
  IFLT Y, LINE_BYTES, @fits
  RTS
@fits:
  CALL type_index

  ; Y:Z = font + place * 9
  LDR Z, Y
  PSH Y
  LDR X, Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHL Z
  SHL Z
  SHL Z
  CALL add2
  LDI X, font & $FF
  CALL add2
  ADI Y, font >> 8
  LOAD X, type_style
  IFNZ X, @change
  POP X ; Most letters are drawn directly
  LDI X, FONT_ROWS
  CALL type_blit
  LOAD X, type_letter
  CALL type_width
  GOTO type_move
@change:
  STORE @row + 1, Y
  STORE @row + 3, Z
  POP Y
  GET X, font_widths, Y
  LDI Y, 0
  SUB Y, X
  ADI Y, 8 ; 8 - width: the bits that the underline does not need
  LDI X, $FF
@mask:
  IFEQ Y, 0, @masked
  SHL X
  SUI Y, 1
  GOTO @mask
@masked:
  STORE type_mask, X

  LOAD X, type_style
  LDI Y, BOLD
  AND Y, X
  STORE type_bold, Y
  LDI Y, UNDERLINE
  AND Y, X
  STORE type_under, Y

  LDI Z, 0 ; The rows of the letter -> type_glyph
@row:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  LDI O, 0
  LOAD Y, type_bold
  IFEQ Y, 0, @thin
  LDR Y, X
  SHR Y
  IOR X, Y
@thin:
  IFLT Z, FONT_ROWS - 1, @store
  LOAD Y, type_under
  IFEQ Y, 0, @store
  LOAD Y, type_mask
  IOR X, Y
  LOAD Y, type_bold
  IFEQ Y, 0, @store
  LDR Y, X
  SHR Y
  IOR X, Y
@store:
  SET type_glyph, Z, X
  ADI Z, 1
  IFLT Z, FONT_ROWS, @row

  LOAD X, type_style
  LDI Y, LARGE
  AND X, Y
  IFNZ X, @large
  LDI X, FONT_ROWS
  TEXT type_glyph
  CALL type_blit
  LOAD X, type_letter
  CALL type_width
  GOTO type_move

@large: ; Every pixel is 2x2, so it is two pictures: the left and the right half
  LDI X, 0
  CALL type_half
  LDI X, FONT_ROWS * 2
  TEXT type_big
  CALL type_blit
  LOAD X, type_letter
  CALL type_width
  PSH X
  INC type_col
  IFLT X, LINE_BYTES, @right
  POP X
  RTS
@right:
  LDI X, 1
  CALL type_half
  LDI X, FONT_ROWS * 2
  TEXT type_big
  CALL type_blit
  DEC type_col
  POP X
  GOTO type_move

; type_big = the left (X = 0) or the right half of type_glyph
type_half:
  STORE type_side, X
  LDI Z, 0
@next:
  GET X, type_glyph, Z
  LOAD Y, type_side
  IFNZ Y, @right
  SHR X
  SHR X
  SHR X
  SHR X
@right:
  LDI Y, $0F
  AND X, Y
  GET X, type_doubles, X
  PSH Z
  SHL Z
  SET type_big, Z, X
  ADI Z, 1
  SET type_big, Z, X
  POP Z
  ADI Z, 1
  IFLT Z, FONT_ROWS, @next
  RTS

type_doubles: ; 4 pixels -> 8
  .DEF $00, $03, $0C, $0F, $30, $33, $3C, $3F
  .DEF $C0, $C3, $CC, $CF, $F0, $F3, $FC, $FF

; Adds X rows at Y:Z to line_bits, 8 pixels each, at type_col and type_bit
type_blit:
  STORE type_rows, X
  STORE @from + 1, Y
  STORE @from + 3, Z

  ; The 8 instructions that move the pixels: first X to the right, then Y to the
  ; left. Only those are changed that were not the same for the last letter.
  LOAD Y, type_bit
  LOAD Z, type_shift
@slot:
  IFLESS Z, Y, @more
  IFLESS Y, Z, @fewer
  STORE type_shift, Z

  PUT @to + 1, line_bits >> 8
  COPY @to + 3, type_col
  LDI Z, 0
@from:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  LDI O, 0
  IFEQ X, 0, @empty
  LDR Y, X
@shift:
  .DEF OP_SHL_Y, OP_SHL_Y, OP_SHL_Y, OP_SHL_Y
  .DEF OP_SHL_Y, OP_SHL_Y, OP_SHL_Y, OP_SHL_Y
  PSH Z
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  LDI O, 0
  LDM Z
  IOR Z, X
  STM Z
  LDI O, 1
  LDM Z
  IOR Z, Y
  STM Z
  LDI O, 0
  POP Z
@empty:
  LOAD X, @to + 3
  ADI X, LINE_BYTES
  STM X
  IFLT X, LINE_BYTES, @page
@row:
  ADI Z, 1
  LOAD X, type_rows
  IFLESS Z, X, @from
  RTS
@page:
  INC @to + 1
  GOTO @row
@more:
  LDI X, OP_SHR_X
  SET @shift, Z, X
  ADI Z, 1
  GOTO @slot
@fewer:
  SUI Z, 1
  LDI X, OP_SHL_Y
  SET @shift, Z, X
  GOTO @slot

; Inverts the pixels in type_height rows, from type_col and type_bit until
; column Y, bit Z
type_invert:
  STORE type_end_col, Y
  LDI X, $FF
@end_mask:
  IFEQ Z, 0, @end_ready
  SHR X
  SUI Z, 1
  GOTO @end_mask
@end_ready:
  NOT X
  STORE type_end_mask, X
  LDI X, $FF
  LOAD Z, type_bit
@start_mask:
  IFEQ Z, 0, @column
  SHR X
  SUI Z, 1
  GOTO @start_mask
@column: ; X = pixels
  LOAD Y, type_col
  LOAD Z, type_end_col
  IFLESS Z, Y, @end
  IFLESS Y, Z, @whole
  LOAD Z, type_end_mask
  AND X, Z
@whole:
  IFEQ Y, LINE_BYTES, @end
  STORE type_mask, X
  LDI Z, 0
  LDI X, line_bits >> 8
@row:
  PSH X
  LDR M, X
  LDR N, Y
  LDM X
  PSH Y
  PSH M
  PSH N
  LOAD Y, type_mask
  EOR X, Y
  POP N
  POP M
  STM X
  POP Y
  POP X
  ADI Y, LINE_BYTES
  IFLT Y, LINE_BYTES, @page
@same_page:
  ADI Z, 1
  PSH Y
  LOAD Y, type_height
  IFLESS Z, Y, @again
  POP Y
  INC type_col
  LDI X, $FF
  GOTO @column
@again:
  POP Y
  GOTO @row
@page:
  ADI X, 1
  GOTO @same_page
@end:
  RTS

; Shows X rows of it in pixel row Y of the window
type_show:
  STORE box_h, X
  STORE box_row, Y
  PUT box_col, 1
  PUT box_w, LINE_BYTES
  TEXT line_bits
  INT DRAW_PICTURE
  RTS

; Draws the number X, 0 - 255
type_number:
  LDI Y, 100
  LDI Z, 0
  CALL @digit
  LDI Y, 10
  CALL @digit
  LDI Z, 1 ; The last one is always there
  LDI Y, 1
@digit: ; Z is not 0 if there was a digit before
  PSH Z
  LDI Z, '0'
@subtract:
  IFLESS X, Y, @found
  SUB X, Y
  ADI Z, 1
  GOTO @subtract
@found:
  POP Y
  STORE type_rest, X
  LDR X, Z
  IFNZ Y, @draw
  IFEQ X, '0', @skip
@draw:
  CALL type_char
  LDI Z, 1
  GOTO @rest
@skip:
  LDI Z, 0
@rest:
  LOAD X, type_rest
  RTS

type_col:   .RES 1 ; Place of the next letter: byte and bit
type_bit:   .RES 1
type_style: .RES 1

type_height:   .RES 1 ; For type_invert
type_end_col:  .RES 1
type_end_mask: .RES 1
type_letter:   .RES 1
type_rest:     .RES 1
type_mask:     .RES 1
type_bold:     .RES 1
type_under:    .RES 1
type_side:     .RES 1
type_rows:     .RES 1
type_shift:    .RES 1
type_glyph:    .RES FONT_ROWS
type_big:      .RES FONT_ROWS * 2

.INC "small_font.asm"
