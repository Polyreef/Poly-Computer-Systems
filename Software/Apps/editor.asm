; Editor - Text editor of Desk08
;
; The text has a gap at the cursor: the part before the cursor is at the start
; of the buffer, the part after it at the end. So typing only writes one byte,
; and only the cursor has to move bytes.
;
; Places in the text are numbers from 0, without the gap. The words are not
; divided between lines if it is possible.

.INC "../Desk08/desk08.asm"

buffer   = $7000 ; Until APP_END
TEXT_MAX = APP_END - buffer

DOCUMENT_TYPE = TYPE_TEXT

COLUMNS    = 37
ROWS       = 18
ROW_HEIGHT = 9
FIRST_ROW  = 3
STRIDE     = 40 ; Bytes for a row in shown

NO_LINE = $FF ; High byte of the start of a line that does not exist

.MAC INC2 addr
  LOAD X, (addr) + 1
  ADI X, 1
  STM X
  IFNZ X, @done
  LOAD X, addr
  ADI X, 1
  STM X
@done:
.CAM

.MAC DEC2 addr
  LOAD X, (addr) + 1
  IFNZ X, @low
  LOAD X, addr
  SUI X, 1
  STM X
@low:
  LOAD X, (addr) + 1
  SUI X, 1
  STM X
.CAM

; Go to target if the 2 bytes at a are the same as the ones at b. Uses X, Y.
.MAC IFSAME a, b, target
  LOAD X, a
  LOAD Y, b
  EOR X, Y
  IFNZ X, @different
  LOAD X, (a) + 1
  LOAD Y, (b) + 1
  EOR X, Y
  IFEQ X, 0, target
@different:
.CAM

; Go to target if the 2 bytes at a < the ones at b. Uses X, Y.
.MAC IFLESS a, b, target
  LOAD X, a
  LOAD Y, b
  POINT target
  JLR X, Y
  POINT @not_less
  JLR Y, X
  LOAD X, (a) + 1
  LOAD Y, (b) + 1
  POINT target
  JLR X, Y
@not_less:
.CAM

.ORG APP_START

  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, file_menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  STORE pressed, Y
  INT DRAW_BEGIN
  CALL hide_cursor
  LOAD Y, pressed
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  CALL @others
  CALL find_cursor ; Up and down go back to this column if a line is shorter
  LOAD X, column
  STORE wanted, X
@end:
  CALL show_cursor
  INT DRAW_END
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop
@up:
  CALL line_up
  GOTO @end
@down:
  CALL line_down
  GOTO @end

@others:
  IFEQ Y, KEY_BACKSPACE, backspace
  IFEQ Y, KEY_DELETE, delete
  IFEQ Y, KEY_ENTER, insert
  IFLT Y, ' ', @none
  IFLT Y, $7F, insert
  IFEQ Y, KEY_LEFT, move_left
  IFEQ Y, KEY_RIGHT, move_right
  IFEQ Y, KEY_HOME, move_home
  IFEQ Y, KEY_END, move_end
  IFEQ Y, KEY_PAGE_UP, page_up
  IFEQ Y, KEY_PAGE_DOWN, page_down
@none:
  RTS

click: ; Column Y, row Z
  STORE column, Y
  STORE pressed, Z
  INT DRAW_BEGIN
  CALL hide_cursor
  LOAD Z, pressed
  LDI X, 0
  IFLT Z, FIRST_ROW, @found
  SUI Z, FIRST_ROW
@row:
  IFLT Z, ROW_HEIGHT, @found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  IFLT X, ROWS - 1, @row
@found:
  STORE row, X
  CALL row_start ; The last line if there is no line there
  IFEQ Y, NO_LINE, @above
  LOAD X, column
  IFEQ X, 0, @first
  SUI X, 1
@first:
  STORE wanted, X
  CALL go_to_row
  CALL show_cursor
  INT DRAW_END
  GOTO loop
@above:
  LOAD X, row
  SUI X, 1
  GOTO @found

insert: ; Y = character
  LOAD2 gap
  IOR Y, Z
  IFEQ Y, 0, @full
  CALL prepare_edit
  LOAD2 cursor
  ADI Y, buffer >> 8
  LOAD X, pressed
  LDR M, Y
  LDR N, Z
  STM X
  INC2 cursor
  INC2 length
  DEC2 gap
  PUT delta, 1
  GOTO edited
@full: ; It cannot ask during drawing
  TEXT text_full
  STORE2 message
  RTS

backspace:
  LOAD2 cursor
  IOR Y, Z
  IFNZ Y, @possible
  RTS
@possible:
  IFSAME cursor, starts, @top
  GOTO @visible
@top:
  CALL scroll_up
@visible:
  CALL prepare_edit
  DEC2 cursor
  DEC2 length
  INC2 gap
  PUT delta, $FF
  GOTO edited

delete:
  IFSAME cursor, length, @end
  CALL prepare_edit
  DEC2 length
  INC2 gap
  PUT delta, $FF
  GOTO edited
@end:
  RTS

; Remembers which line has to be drawn first: words can move to the line above
prepare_edit:
  CALL find_cursor
  LOAD X, row
  IFEQ X, 0, @first
  SUI X, 1
@first:
  STORE edited_row, X
  RTS

edited:
  PUT modified, 1
  LOAD X, edited_row
  CALL layout
  GOTO follow_cursor

move_left:
  LOAD2 cursor
  IOR Y, Z
  IFEQ Y, 0, @end
  IFSAME cursor, starts, @top
  GOTO @visible
@top:
  CALL scroll_up
@visible:
  LOAD2 cursor
  IFNZ Z, @low
  SUI Y, 1
@low:
  SUI Z, 1
  GOTO set_cursor
@end:
  RTS

move_right:
  IFSAME cursor, length, @end
  LOAD2 cursor
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  CALL set_cursor
  GOTO follow_cursor
@end:
  RTS

move_home:
  PUT wanted, 0
  GOTO go_in_line
move_end:
  PUT wanted, COLUMNS
go_in_line:
  CALL find_cursor
  GOTO go_to_row

line_up:
  CALL find_cursor
  LOAD X, row
  IFNZ X, @visible
  LOAD2 starts
  IOR Y, Z
  IFNZ Y, @scroll
  RTS
@scroll:
  CALL scroll_up
  PUT row, 0
  GOTO go_to_row
@visible:
  SUI X, 1
  STORE row, X
  GOTO go_to_row

line_down:
  CALL find_cursor
  LOAD X, row
  ADI X, 1
  STORE row, X
  CALL row_start
  IFEQ Y, NO_LINE, @end
  LOAD X, row
  IFLT X, ROWS, @visible
  CALL scroll_down
  PUT row, ROWS - 1
@visible:
  GOTO go_to_row
@end:
  RTS

page_down:
  LDI X, ROWS - 1
  STORE row, X
  CALL row_start
  IFEQ Y, NO_LINE, @last
  STORE2 starts
  CALL set_cursor
  LDI X, 0
  GOTO layout_all
@last: ; The end of the text is visible
  LOAD2 length
  GOTO set_cursor

page_up:
  PUT row, ROWS - 1
@next:
  LOAD2 starts
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @top
  CALL line_before
  STORE2 starts
  LOAD X, row
  SUI X, 1
  STORE row, X
  IFNZ X, @next
@top:
  LOAD2 starts
  CALL set_cursor
  LDI X, 0
  GOTO layout_all

; Moves the cursor to the line in row, column wanted or the end of the line
go_to_row:
  LOAD X, row
  CALL row_start
  CALL read_line
  LOAD X, wanted
  LOAD Y, line_last
  POINT @fits
  JLR X, Y
  LDR X, Y
@fits:
  LOAD2 line_start
  ADD Z, X
  POINT @carry
  JLR Z, X
  GOTO set_cursor
@carry:
  ADI Y, 1

; Moves the cursor to Y:Z, the bytes between them go to the other side of the
; gap
set_cursor:
  STORE2 target
@next:
  IFSAME cursor, target, @end
  IFLESS cursor, target, @right
  DEC2 cursor ; The byte before the cursor goes to the end of the gap
  LOAD2 cursor
  ADI Y, buffer >> 8
  LDR M, Y
  LDR N, Z
  LDM X
  STORE moved, X
  LOAD X, gap + 1
  ADD Z, X
  POINT @carry_1
  JLR Z, X
@page_1:
  LOAD X, gap
  ADD Y, X
  LOAD X, moved
  LDR M, Y
  LDR N, Z
  STM X
  GOTO @next
@carry_1:
  ADI Y, 1
  GOTO @page_1
@right:
  LOAD2 cursor
  CALL text_address
  LDR M, Y
  LDR N, Z
  LDM X
  STORE moved, X
  LOAD2 cursor
  ADI Y, buffer >> 8
  LOAD X, moved
  LDR M, Y
  LDR N, Z
  STM X
  INC2 cursor
  GOTO @next
@end:
  RTS

;------------------------------------ Lines -----------------------------------

; Y:Z = address of the place Y:Z in the text
text_address:
  LOAD X, cursor
  POINT @before
  JLR Y, X
  POINT @same_page
  JER X, Y
  GOTO @after
@same_page:
  LOAD X, cursor + 1
  POINT @before
  JLR Z, X
@after:
  LOAD X, gap + 1
  ADD Z, X
  POINT @carry
  JLR Z, X
@page:
  LOAD X, gap
  ADD Y, X
@before:
  ADI Y, buffer >> 8
  RTS
@carry:
  ADI Y, 1
  GOTO @page

; Reads the line that starts at Y:Z to line: line_length, line_last = the last
; column where the cursor can be, next_start = start of the next line
read_line:
  STORE2 line_start
  LDI X, 0
  STORE line_length, X
  STORE line_last, X
  STORE word_start, X
  IFEQ Y, NO_LINE, @no_next
  CALL text_address
  STORE2 from

  LOAD X, length + 1 ; Bytes until the end of the text, 255 at most
  LOAD Z, line_start + 1
  LOAD Y, length
  POINT @no_borrow
  JLR Z, X
  JER Z, X
  SUI Y, 1
@no_borrow:
  SUB X, Z
  LOAD Z, line_start
  EOR Y, Z
  IFEQ Y, 0, @near
  LDI X, $FF
@near:
  STORE rest, X

  LOAD2 cursor ; Where the gap starts
  ADI Y, buffer >> 8
  STORE2 gap_start
@next:
  LOAD X, rest
  IFEQ X, 0, @end_of_text
  SUI X, 1
  STORE rest, X
  LOAD2 from
  LOAD X, gap_start + 1
  POINT @maybe_gap
  JER X, Z
@no_gap:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  STORE from, Y
  STORE from + 1, Z
  IFEQ X, '\n', @new_line
  LOAD Y, line_length
  IFEQ Y, COLUMNS, @full
  POINT line
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  STORE line_length, Y
  IFEQ X, ' ', @space
  GOTO @next
@space:
  STORE word_start, Y
  GOTO @next

@maybe_gap:
  LOAD X, gap_start
  POINT @gap
  JER X, Y
  GOTO @no_gap
@gap: ; Continues after it
  LOAD X, gap + 1
  ADD Z, X
  POINT @gap_carry
  JLR Z, X
@gap_page:
  LOAD X, gap
  ADD Y, X
  GOTO @no_gap
@gap_carry:
  ADI Y, 1
  GOTO @gap_page

@end_of_text:
  LOAD X, line_length
  STORE line_last, X
@no_next:
  PUT next_start, NO_LINE
  STORE next_start + 1, X
  RTS

@new_line: ; The next line is after it
  LOAD X, line_length
  STORE line_last, X
  ADI X, 1
  GOTO @set_next

@full: ; X = the first character that did not fit
  IFEQ X, ' ', @new_line
  LOAD X, word_start
  IFNZ X, @word
  LDI X, COLUMNS ; There is only one word
@word:
  STORE line_length, X
  LDR Y, X
  SUI Y, 1
  STORE line_last, Y
@set_next: ; X characters after the start
  LOAD2 line_start
  ADD Z, X
  POINT @next_carry
  JLR Z, X
  GOTO @store_next
@next_carry:
  ADI Y, 1
@store_next:
  STORE2 next_start
  RTS

; Y:Z = start of the line in row X
row_start:
  SHL X
  POINT starts
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  RTS

; Y:Z = start of the line before the one that starts at Y:Z
line_before:
  STORE2 old_start
  STORE2 target

  ; Goes back to the start of the paragraph
@back:
  DEC2 target
  LOAD2 target
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @start
  LDR X, Z ; The character before target
  IFNZ X, @low
  SUI Y, 1
@low:
  SUI Z, 1
  CALL text_address
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, '\n', @start
  GOTO @back

  ; Then forward to the last line before the old one
@start:
  LOAD2 target
  CALL read_line
  LOAD X, next_start
  IFEQ X, NO_LINE, @found
  IFLESS next_start, old_start, @forward
@found:
  LOAD2 target
  RTS
@forward:
  LOAD2 next_start
  STORE2 target
  GOTO @start

scroll_up:
  LOAD2 starts
  CALL line_before
  STORE2 starts
  LDI X, 0
  GOTO layout_all

scroll_down:
  LOAD2 starts + 2
  STORE2 starts
  LDI X, 0

; Finds and draws the lines from row X
layout_all:
  LDI Y, 0
  STORE delta, Y

; The same after an edit: delta is 1 or $FF, the change of the length. It stops
; if the rest is only further in the text.
layout:
  STORE line_row, X
  CALL row_start
@next:
  CALL read_line
  CALL draw_line
  LOAD X, line_row
  ADI X, 1
  STORE line_row, X
  LOAD Y, delta
  IFEQ Y, 0, @store

  CALL row_start
  IFEQ Y, NO_LINE, @compare
  LOAD X, delta
  CALL shift
@compare:
  LOAD X, next_start
  EOR X, Y
  IFNZ X, @store
  LOAD X, next_start + 1
  EOR X, Z
  IFEQ X, 0, @shift_rest
@store:
  LOAD X, line_row
  SHL X
  LOAD2 next_start
  POINT starts
  LDR O, X
  STM Y
  ADI O, 1
  STM Z
  LDI O, 0
  LOAD X, line_row
  IFLT X, ROWS, @next
  RTS

@shift_rest:
  LOAD X, line_row
  CALL row_start
  IFEQ Y, NO_LINE, @end
  LOAD X, delta
  CALL shift
  LOAD X, line_row
  SHL X
  POINT starts
  LDR O, X
  STM Y
  ADI O, 1
  STM Z
  LDI O, 0
  LOAD X, line_row
  ADI X, 1
  STORE line_row, X
  IFLT X, ROWS + 1, @shift_rest
@end:
  RTS

; Y:Z += X, which is 1 or $FF
shift:
  IFEQ X, 1, @up
  IFNZ Z, @low
  SUI Y, 1
@low:
  SUI Z, 1
  RTS
@up:
  ADI Z, 1
  IFNZ Z, @end
  ADI Y, 1
@end:
  RTS

; row and column = place of the cursor, row is ROWS if it is under the window
find_cursor:
  PUT row, 0
@next:
  LOAD X, row
  ADI X, 1
  CALL row_start
  IFEQ Y, NO_LINE, @found
  STORE2 target
  IFLESS cursor, target, @found
  LOAD X, row
  ADI X, 1
  STORE row, X
  IFLT X, ROWS, @next
  RTS
@found:
  LOAD X, row
  CALL row_start
  LOAD X, cursor + 1
  SUB X, Z
  STORE column, X
  RTS

; Scrolls down until the cursor is visible
follow_cursor:
  CALL find_cursor
  LOAD X, row
  IFLT X, ROWS, @end
  CALL scroll_down
  GOTO follow_cursor
@end:
  RTS

;----------------------------------- Drawing ----------------------------------

; The system draws the window: everything has to be drawn on the white
draw:
  LDI Z, 0
@clear:
  LDI X, ' '
  POINT shown
  LDR O, Z
  STM X
  ADI M, 1
  STM X
  ADI M, 1
  STM X
  LDI O, 0
  ADI Z, 1
  IFNZ Z, @clear
  LDI X, 0
  CALL layout_all

show_cursor:
  CALL follow_cursor
  LOAD X, column
  ADI X, 1
  STORE cursor_col, X
  LOAD X, row
  CALL row_place
  STORE cursor_row, Y
  PUT cursor_shown, 1

invert_cursor:
  LOAD X, cursor_col
  STORE box_col, X
  LOAD X, cursor_row
  STORE box_row, X
  PUT box_w, 1
  PUT box_h, ROW_HEIGHT - 1
  INT DRAW_INVERT
  RTS

hide_cursor:
  LOAD X, cursor_shown
  IFNZ X, @hide
  RTS
@hide:
  PUT cursor_shown, 0
  GOTO invert_cursor

; Y = pixel row of the text row X
row_place:
  LDR Y, X
  SHL Y
  SHL Y
  SHL Y
  ADD Y, X
  ADI Y, FIRST_ROW
  RTS

; Draws the line in line_row, but only the characters that have changed
draw_line:
  ; shown + line_row * STRIDE
  LOAD X, line_row
  TEXT shown
@multiply:
  IFEQ X, 0, @address
  SUI X, 1
  ADI Z, STRIDE
  IFLT Z, STRIDE, @carry
  GOTO @multiply
@carry:
  ADI Y, 1
  GOTO @multiply
@address:
  STORE2 shown_line
  LDI X, 0
  STORE drawing, X
@next:
  STORE draw_col, X
  LOAD Y, line_length
  POINT @inside
  JLR X, Y
  LDI Y, ' '
  GOTO @character
@inside:
  POINT line
  LDR O, X
  LDM Y
  LDI O, 0
  IFLT Y, ' ', @unknown
  IFLT Y, $7F, @character
@unknown:
  LDI Y, '?'
@character:
  PSH Y
  LOAD2 shown_line
  LDR M, Y
  LDR N, Z
  LDR O, X
  POP Y
  LDM X
  STM Y
  LDI O, 0
  POINT @same
  JER X, Y
  PSH Y
  LOAD X, drawing
  IFNZ X, @draw
  PUT drawing, 1
  LOAD X, line_row
  CALL row_place
  LOAD X, draw_col
  ADI X, 1
  INT SET_CURSOR
@draw:
  POP X
  INT DRAW_CHAR
  GOTO @drawn
@same:
  PUT drawing, 0
@drawn:
  LOAD X, draw_col
  ADI X, 1
  IFLT X, COLUMNS, @next
  RTS

;------------------------------------ Files -----------------------------------

new_file:
  LDI X, 0
  STORE cursor, X
  STORE cursor + 1, X
  STORE length, X
  STORE length + 1, X
  STORE starts, X
  STORE starts + 1, X
  STORE wanted, X
  STORE cursor_shown, X
  PUT gap, TEXT_MAX >> 8
  PUT gap + 1, TEXT_MAX & $FF
  RTS

load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_TEXT, @text
  IFEQ X, TYPE_DATA, @text
  TEXT message_not_text
  GOTO @problem
@text:
  LOAD X, FILE_SIZE
  IFNZ X, @too_big
  LOAD2 FILE_SIZE + 1
  IFLT Y, TEXT_MAX >> 8, @fits
@too_big:
  TEXT message_too_big
@problem:
  STORE2 message
  RTS
@fits:
  STORE2 loaded
  IOR Y, Z
  IFEQ Y, 0, @end ; Empty
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, 0
  LDI X, TEXT_MAX / 512
  INT FILE_READ
  IFNZ X, set_message

  ; The cursor is at the end, then it goes to the start
  LOAD2 loaded
  STORE2 cursor
  STORE2 length
  LDI X, 0
  SUB X, Z
  STORE gap + 1, X
  LDI X, TEXT_MAX >> 8
  IFEQ Z, 0, @no_borrow
  SUI X, 1
@no_borrow:
  SUB X, Y
  STORE gap, X
  LDI Y, 0
  LDI Z, 0
  GOTO set_cursor
@end:
  RTS

write_data:
  LOAD2 cursor ; The text must be in one piece
  STORE2 old_cursor
  LOAD2 length
  CALL set_cursor
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, 0
  LOAD2 length
  INT FILE_WRITE
  STORE written, X
  LOAD2 old_cursor
  CALL set_cursor
  LOAD X, written
  RTS

.INC "files.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF 0

window:
  WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

text_new:     .DEF "New text", 0
text_open:    .DEF "Name of the text to open:", 0
text_save_as: .DEF "Save it with this name:", 0
text_discard: .DEF "The text is not saved.\nContinue without saving it?", 0
text_full:    .DEF "The text is too long.", 0

message_not_text:  .DEF "This file is not a text.", 0
message_too_big:   .DEF "This file is too big,\nthe limit is 12K.", 0

name_temporary: .DEF "Editor new file", 0

;------------------------------------ Data ------------------------------------

length: .RES 2
cursor: .RES 2
gap:    .RES 2 ; Free bytes at the cursor

starts:     .RES (ROWS + 1) * 2 ; Of the visible lines, and the one after them
line:       .RES COLUMNS        ; Loaded by read_line
line_start: .RES 2
next_start: .RES 2
line_length: .RES 1
line_last:  .RES 1
word_start: .RES 1
rest:       .RES 1
from:       .RES 2
gap_start:  .RES 2
old_start:  .RES 2
target:     .RES 2
moved:      .RES 1

line_row:   .RES 1
delta:      .RES 1
edited_row: .RES 1

row:    .RES 1 ; Of the cursor
column: .RES 1
wanted: .RES 1
pressed: .RES 1

cursor_shown: .RES 1
cursor_col:   .RES 1
cursor_row:   .RES 1

draw_col:   .RES 1
drawing:    .RES 1
shown_line: .RES 2

loaded:     .RES 2
old_cursor: .RES 2
written:    .RES 1

shown: .RES 768 ; Characters on the screen
program_end: ; Must be before buffer
