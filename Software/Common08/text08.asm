; Common08 - Text output and keyboard input for the Poly P08
;
; AUTO contains these routines and offers them as services, so programs do
; not need this file. They work in mode 80, on both models: the G020 ignores
; the attributes, because it does not have that memory bank.
;
; text_data must be the address of TEXT_DATA_SIZE free bytes in the RAM.
; line_data must be the address of a free page.

COLUMNS = 80
ROWS    = 25

LINE_MAX = 60

ATTRIBUTE_BANK = 2

cur_h   = text_data      ; Address of the cursor in the video window
cur_l   = text_data + 1
cur_col = text_data + 2
cur_row = text_data + 3  ; Row in the video RAM
scr_row = text_data + 4  ; Row on the screen
top_row = text_data + 5  ; Row in the video RAM at the top of the screen
colour  = text_data + 6
blink   = text_data + 7
cursor  = text_data + 8  ; 1: the cursor is visible
length  = text_data + 9
fill    = text_data + 10 ; Printed instead of the leading zeros
invert  = text_data + 11 ; $80: new characters are inverted

TEXT_DATA_SIZE = 12

.MAC FILL_10
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
  STM X
  ADI O, 1
.CAM

; Clears the screen with the current colour
text_clear:
  PUT GPU_BANK, 0
  LDI X, 0
  CALL @fill
  PUT GPU_BANK, ATTRIBUTE_BANK
  LOAD X, colour
  CALL @fill
  PUT GPU_BANK, 0
  STORE GPU_SCROLL, X
  STORE cur_l, X
  STORE cur_col, X
  STORE cur_row, X
  STORE scr_row, X
  STORE top_row, X
  STORE cursor, X
  PUT cur_h, VIDEO >> 8
  RTS

; Fills the 8 pages of the text grid with X
@fill:
  TEXT VIDEO
@byte:
  LDR M, Y
  LDR N, Z
  STM X
  ADI Z, 1
  IFNZ Z, @byte
  ADI Y, 1
  IFLT Y, (VIDEO >> 8) + 8, @byte
  RTS

; Fills the row at the cursor with X
text_fill_row:
  LOAD Y, cur_h
  LOAD Z, cur_l
  LDR M, Y
  LDR N, Z
  FILL_10
  FILL_10
  FILL_10
  FILL_10
  FILL_10
  FILL_10
  FILL_10
  FILL_10
  LDI O, 0
  RTS

; Prints X
text_put_char:
  IFEQ X, '\n', text_new_line
  IFEQ X, KEY_BACKSPACE, text_backspace

  LOAD Y, invert
  IOR X, Y
  PSH X
  LOAD Y, cur_h
  LOAD Z, cur_l
  POP X
  LDR M, Y
  LDR N, Z
  STM X

  PUT GPU_BANK, ATTRIBUTE_BANK
  LOAD X, colour
  LDR M, Y
  LDR N, Z
  STM X
  PUT GPU_BANK, 0

  ADI Z, 1
  STORE cur_l, Z
  IFNZ Z, @same_page
  ADI Y, 1
  STORE cur_h, Y
@same_page:
  LOAD X, cur_col
  ADI X, 1
  STORE cur_col, X
  IFEQ X, COLUMNS, text_new_line
  RTS

; Moves the cursor to the next row, scrolls if it was the last one
text_new_line:
  ; Address += COLUMNS - column
  LOAD X, cur_col
  LDI Y, COLUMNS
  SUB Y, X
  LOAD Z, cur_l
  ADD Z, Y
  STORE cur_l, Z
  POINT @carry
  JLR Z, Y
  GOTO @no_carry
@carry:
  LOAD X, cur_h
  ADI X, 1
  STORE cur_h, X
@no_carry:
  PUT cur_col, 0

  ; The rows of the video RAM are used in a circle
  LOAD X, cur_row
  ADI X, 1
  IFLT X, ROWS, @row_ok
  PUT cur_h, VIDEO >> 8
  LDI X, 0
  STORE cur_l, X
@row_ok:
  STORE cur_row, X

  LOAD X, scr_row
  ADI X, 1
  IFLT X, ROWS, @fits

  ; Clear the oldest row, then make it the last one
  LDI X, 0
  CALL text_fill_row
  PUT GPU_BANK, ATTRIBUTE_BANK
  LOAD X, colour
  CALL text_fill_row
  PUT GPU_BANK, 0
  LOAD X, top_row
  ADI X, 1
  IFLT X, ROWS, @top_ok
  LDI X, 0
@top_ok:
  STORE top_row, X
  STORE GPU_SCROLL, X
  RTS
@fits:
  STORE scr_row, X
  RTS

; Removes the character before the cursor, but only in the same row
text_backspace:
  LOAD X, cur_col
  IFNZ X, @not_first
  RTS
@not_first:
  SUI X, 1
  STORE cur_col, X
  LOAD Y, cur_h
  LOAD Z, cur_l
  IFNZ Z, @same_page
  SUI Y, 1
  STORE cur_h, Y
@same_page:
  SUI Z, 1
  STORE cur_l, Z
  LDR M, Y
  LDR N, Z
  STM O
  RTS

; Prints the text at Y:Z
text_print:
  LDR M, Y
  LDR N, Z
  LDM X
  IFNZ X, @next
  RTS
@next:
  PSH Y
  PSH Z
  CALL text_put_char
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, text_print
  ADI Y, 1
  GOTO text_print

; Prints X as 2 hexadecimal digits
text_print_hex:
  PSH X
  SHR X
  SHR X
  SHR X
  SHR X
  CALL @digit
  POP X
  LDI Y, $0F
  AND X, Y
@digit:
  ADI X, '0'
  IFLT X, '9' + 1, text_put_char
  ADI X, 'A' - '9' - 1
  GOTO text_put_char

; Prints X as a decimal number
text_print_number:
  LDI Y, 0
  GOTO number_start

; The same, but always 3 characters wide
text_print_padded:
  LDI Y, ' '

number_start:
  STORE fill, Y
  LDI Y, 100
  CALL @digit
  LDI Y, 10
  CALL @digit
  ADI X, '0'
  GOTO text_put_char

; Prints X / Y, X = remainder
@digit:
  LDI Z, '0'
@subtract:
  POINT @divided
  JLR X, Y
  SUB X, Y
  ADI Z, 1
  GOTO @subtract
@divided:
  PSH X
  IFEQ Z, '0', @zero
  PUT fill, '0'
  LDR X, Z
  GOTO @print
@zero:
  LOAD X, fill
  IFEQ X, 0, @skip
@print:
  CALL text_put_char
@skip:
  POP X
  RTS

; Moves the cursor to column X, row Y
text_move_cursor:
  STORE cur_col, X
  STORE scr_row, Y
  LOAD Z, top_row
  ADD Y, Z
  IFLT Y, ROWS, @row_ok
  SUI Y, ROWS
@row_ok:
  STORE cur_row, Y

  ; X:Z = VIDEO + row * COLUMNS + column
  LDR Z, X
  LDI X, VIDEO >> 8
@next:
  IFEQ Y, 0, @done
  SUI Y, 1
  ADI Z, COLUMNS
  IFLT Z, COLUMNS, @carry
  GOTO @next
@carry:
  ADI X, 1
  GOTO @next
@done:
  STORE cur_h, X
  STORE cur_l, Z
  RTS

text_set_colour:
  STORE colour, X
  RTS

text_set_invert:
  STORE invert, X
  RTS

; Waits for a key with a blinking cursor, returns it in X
text_get_key:
  PUT blink, 0
  CALL @toggle
@wait:
  LOAD X, KEY_STATUS
  IFNZ X, @key
  LOAD X, GPU_STATUS
  IFEQ X, 0, @wait
  LOAD X, blink
  ADI X, 1
  STORE blink, X
  LDI Y, $1F
  AND X, Y
  IFNZ X, @wait
  CALL @toggle
  GOTO @wait
@key:
  LOAD X, cursor
  IFEQ X, 0, @hidden
  CALL @toggle
@hidden:
  LOAD X, KEY_DATA
  RTS

; Shows or hides the cursor by inverting the character
@toggle:
  LOAD Y, cur_h
  LOAD Z, cur_l
  LDR M, Y
  LDR N, Z
  LDM X
  ADI X, $80
  STM X
  LOAD X, cursor
  LDI Y, 1
  EOR X, Y
  STORE cursor, X
  RTS

; Reads a line, returns its address in Y:Z and its length in X
text_read_line:
  PUT length, 0
@next:
  CALL text_get_key
  IFEQ X, KEY_ENTER, @enter
  IFEQ X, KEY_BACKSPACE, @backspace
  IFLT X, ' ', @next
  IFLT X, KEY_DELETE, @character
  GOTO @next

@character:
  LOAD Z, length
  IFEQ Z, LINE_MAX, @next
  LDI M, line_data >> 8
  LDR N, Z
  STM X
  ADI Z, 1
  STORE length, Z
  CALL text_put_char
  GOTO @next

@backspace:
  LOAD Z, length
  IFEQ Z, 0, @next
  SUI Z, 1
  STORE length, Z
  CALL text_backspace
  GOTO @next

@enter:
  LOAD Z, length
  LDI M, line_data >> 8
  LDR N, Z
  STM O
  CALL text_new_line
  LOAD X, length
  TEXT line_data
  RTS

; Waits for the end of the current frame
text_wait_frame:
  LOAD X, GPU_STATUS
@wait:
  LOAD X, GPU_STATUS
  IFEQ X, 0, @wait
  RTS
