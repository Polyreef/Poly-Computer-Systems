; Lines of a source file in a window, the letters have 6 pixels. The apps of
; Studio08 share this. code_start.asm must run once before it.
;
; The program has to contain these:
;
;   ROWS        How many lines there are
;   row_widths  A byte for each of them: how much of it is not empty
;   is_marked   X is not 0 if row has to be inverted

COLUMNS    = 48
GROUPS     = COLUMNS / 4 ; 4 letters are 3 bytes
ROW_HEIGHT = 9
FIRST_ROW  = 2
FIRST_COL  = 2 ; There is a mark before the text

TINT_WORD    = $55 ; Blue
TINT_COMMENT = $AA ; Grey

; Draws the line at the start of the page X, with shown_length letters, at row. If
; with_cursor is not 0, the cursor is in column.
draw_line:
  STORE @from + 1, X
  STORE text_page, X
  CALL is_marked
  STORE inverted, X

  ; What is visible -> cells, as numbers of letters
  LOAD Z, left
  LDI Y, 0
@cell:
  LOAD X, shown_length
  IFLESS Z, X, @from
  LDI X, 0
  GOTO @store
@from:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  SUI X, ' '
  IFLT X, 95, @store
  LDI X, 0
@store:
  SET cells, Y, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, COLUMNS, @cell

  LOAD X, shown_length ; Groups that have something in them
  LOAD Y, left
  IFLESS Y, X, @visible
  LDR X, Y
@visible:
  SUB X, Y
  LOAD Y, with_cursor
  IFEQ Y, 0, @width
  LOAD Y, column
  LOAD Z, left
  SUB Y, Z
  ADI Y, 1
  IFLESS Y, X, @width
  LDR X, Y
@width:
  IFLT X, COLUMNS, @groups
  LDI X, COLUMNS
@groups:
  ADI X, 3
  SHR X
  SHR X
  LOAD Y, inverted
  IFEQ Y, 0, @normal
  LDI X, GROUPS
@normal:
  LDR Y, X
  SHL Y
  ADD Y, X ; Bytes
  LOAD X, row
  GET Z, row_widths, X
  SET row_widths, X, Y
  IFLESS Y, Z, @old
  LDR Z, Y
@old: ; The old text has to disappear too
  IFEQ Z, 0, @end
  STORE stride, Z
  CALL draw_cells
  LOAD X, with_cursor
  IFEQ X, 0, @no_cursor
  CALL add_cursor
@no_cursor:
  LOAD X, inverted
  IFEQ X, 0, @show
  CALL invert_line
@show:
  LOAD X, row
  LDR Y, X
  SHL Y
  SHL Y
  SHL Y
  ADD Y, X
  ADI Y, FIRST_ROW
  STORE line_row, Y
  PUT box_col, FIRST_COL
  COPY box_row, line_row
  COPY box_w, stride
  PUT box_h, ROW_HEIGHT
  TEXT line_bits
  INT DRAW_PICTURE
  LOAD X, inverted
  IFNZ X, @end
  LOAD X, tint_on
  IFNZ X, tint_line
@end:
  RTS

; Draws the cells in line_bits, stride bytes for each pixel row
draw_cells:
  LOAD X, stride
  STORE @stride_1 + 1, X
  STORE @stride_2 + 1, X
  LDI X, 0
@group: ; X = first cell
  STORE cell, X
  GET Y, cells, X
  GET Z, glyph_high, Y
  GET Y, glyph_low, Y
  STORE @glyph_0 + 1, Z
  STORE @glyph_0 + 3, Y
  ADI X, 1
  GET Y, cells, X
  GET Z, glyph_high, Y
  GET Y, glyph_low, Y
  STORE @glyph_1 + 1, Z
  STORE @glyph_1 + 3, Y
  ADI X, 1
  GET Y, cells, X
  GET Z, glyph_high, Y
  GET Y, glyph_low, Y
  STORE @glyph_2 + 1, Z
  STORE @glyph_2 + 3, Y
  ADI X, 1
  GET Y, cells, X
  GET Z, glyph_high, Y
  GET Y, glyph_low, Y
  STORE @glyph_3 + 1, Z
  STORE @glyph_3 + 3, Y
  SUI X, 3 ; Column = cell / 4 * 3
  LDR Y, X
  SHR Y
  SHR Y
  SUB X, Y
  STORE @to + 3, X
  PUT @to + 1, line_bits >> 8
  LDI Z, 0
@row:
  LDR O, Z
@glyph_3:
  LDI M, 0 ; Patched
  LDI N, 0
  LDM Y
  SHR Y
  SHR Y
@glyph_2:
  LDI M, 0 ; Patched
  LDI N, 0
  LDM X
  SHL X
  SHL X
  SHL X
  SHL X
  IOR X, Y
  PSH X
  LDM X
  SHR X
  SHR X
  SHR X
  SHR X
@glyph_1:
  LDI M, 0 ; Patched
  LDI N, 0
  LDM Y
  SHL Y
  SHL Y
  IOR X, Y
  PSH X
  LDM Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
@glyph_0:
  LDI M, 0 ; Patched
  LDI N, 0
  LDM X
  IOR X, Y
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  LDI O, 0
  STM X
  LDI O, 1
  POP X
  STM X
  LDI O, 2
  POP X
  STM X
  LDI O, 0
  LOAD X, @to + 3
@stride_1:
  ADI X, 0 ; Patched
  STM X
@stride_2:
  LDI Y, 0 ; Patched
  IFLESS X, Y, @page
@next:
  ADI Z, 1
  IFLT Z, ROW_HEIGHT, @row
  LOAD X, cell
  ADI X, 4
  LDR Y, X ; Until stride
  SHR Y
  SHR Y
  LDR Z, Y
  SHL Z
  ADD Z, Y
  LOAD Y, stride
  IFLESS Z, Y, @group
  RTS
@page:
  INC @to + 1
  GOTO @next

; The cursor is an inverted letter
add_cursor:
  LOAD X, column
  LOAD Y, left
  SUB X, Y
  LDR Y, X ; * 6 = pixel
  SHL X
  ADD X, Y
  LDR Z, X ; * 3, it can be more than 255 after the next one
  LDI Y, 3
  AND Y, X
  SHL Y ; Bits
  SHR Z
  SHR Z ; Byte
  LDI X, $FC
  STORE mask, X
  LDI X, 0
  STORE mask + 1, X
@shift:
  IFEQ Y, 0, @shifted
  LOAD X, mask + 1
  SHR X
  STORE mask + 1, X
  LOAD X, mask
  PSH X
  SHR X
  STORE mask, X
  POP X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  LOAD M, mask + 1
  IOR X, M
  STORE mask + 1, X
  SUI Y, 1
  GOTO @shift
@shifted:
  LDI Y, line_bits >> 8
  LDI X, 0
@row:
  STORE index, X
  LOAD X, mask
  CALL @change
  LOAD X, mask + 1
  ADI Z, 1
  CALL @change
  SUI Z, 1
  LOAD X, stride
  ADD Z, X
  IFLESS Z, X, @page
@same_page:
  LOAD X, index
  ADI X, 1
  IFLT X, ROW_HEIGHT, @row
  RTS
@page:
  ADI Y, 1
  GOTO @same_page
@change: ; The pixels X at Y:Z, a line never ends at the end of a page
  LDR M, Y
  LDR N, Z
  LDM O
  EOR X, O
  LDI O, 0
  STM X
  RTS

invert_line:
  LDI Z, 0
@next:
  LDI M, line_bits >> 8
  LDR N, Z
  LDM X
  NOT X
  STM X
  ADI M, 1
  LDM X
  NOT X
  STM X
  ADI Z, 1
  IFNZ Z, @next
  RTS

; The first word of the line will be blue, the comment grey. Letters with
; different colours are never in the same byte, there is a space between them.
tint_line:
  LOAD X, text_page
  STORE @character + 1, X
  STORE @quoted + 1, X
  LDI Z, 0
@space:
  LOAD X, shown_length
  IFSAME X, Z, @end
  CALL @character
  IFEQ X, ' ', @next_space
  GOTO @word
@next_space:
  ADI Z, 1
  GOTO @space
@word: ; A label stays black
  IFEQ Z, 0, @label
@instruction:
  STORE tint_start, Z
@letter:
  LOAD X, shown_length
  IFSAME X, Z, @word_end
  CALL @character
  IFEQ X, ' ', @word_end
  IFEQ X, ';', @word_end
  ADI Z, 1
  GOTO @letter
@word_end:
  PSH Z
  LDI X, TINT_WORD
  CALL tint
  POP Z
  GOTO @comment
@label:
  IFEQ X, '.', @instruction
@comment:
  LOAD X, shown_length
  IFSAME X, Z, @end
  CALL @character
  IFEQ X, ';', @found
  IFEQ X, '"', @string
  IFEQ X, $27, @string
@go_on:
  ADI Z, 1
  GOTO @comment
@string: ; Until the same character
  LDR Y, X
@string_next:
  ADI Z, 1
  LOAD X, shown_length
  IFSAME X, Z, @end
@quoted:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  IFSAME X, Y, @go_on
  IFEQ X, '\\', @code
  GOTO @string_next
@code:
  ADI Z, 1
  LOAD X, shown_length
  IFSAME X, Z, @end
  GOTO @string_next
@found:
  STORE tint_start, Z
  LOAD Z, shown_length
  LDI X, TINT_COMMENT
  GOTO tint
@end:
  RTS
@character:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  RTS

; Changes the colour from the letter tint_start until Z to X
tint:
  STORE tint_bits, X
  LOAD Y, left
  IFLESS Y, Z, @visible
  RTS
@visible:
  SUB Z, Y
  IFLT Z, COLUMNS, @end_inside
  LDI Z, COLUMNS
@end_inside:
  LOAD X, tint_start
  IFLESS X, Y, @cut
  SUB X, Y
  GOTO @start_inside
@cut:
  LDI X, 0
@start_inside:
  IFLESS X, Z, @something
  RTS
@something:
  LDR Y, X ; First byte = start * 3 / 4
  SHL Y
  ADD Y, X
  SHR Y
  SHR Y
  LDR X, Z ; Last one = (end * 3 + 3) / 4
  SHL X
  ADD X, Z
  ADI X, 3
  SHR X
  SHR X
  SUB X, Y
  STORE box_w, X
  ADI Y, FIRST_COL
  STORE box_col, Y
  COPY box_row, line_row
  PUT box_h, ROW_HEIGHT
  LOAD X, tint_bits
  INT DRAW_TINT
  RTS

row:          .RES 1
column:       .RES 1
left:         .RES 1 ; First column in the window
with_cursor:  .RES 1
shown_length: .RES 1

inverted:   .RES 1
text_page:  .RES 1
stride:     .RES 1
cell:       .RES 1
mask:       .RES 2
line_row:   .RES 1
tint_start: .RES 1
tint_on:    .RES 1 ; Not 0 if the line is a part of a program, only on model 2
tint_bits:  .RES 1

cells: .RES COLUMNS

glyph_high: .RES 96 ; Address of each letter in the font
glyph_low:  .RES 96

.INC "../Office08/small_font.asm"
