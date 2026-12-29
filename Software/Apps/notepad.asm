; Notepad - Text editor of Desk08
;
; The text itself is in edit08.asm.

.INC "../Desk08/desk08.asm"

buffer   = $7600 ; Until APP_END
TEXT_MAX = APP_END - buffer

DOCUMENT_TYPE = TYPE_TEXT
DOCUMENT_TYPE_2 = DOCUMENT_TYPE

COLUMNS    = 37
ROWS       = 18
ROW_HEIGHT = 9
FIRST_ROW  = 3
CLIP_MAX   = 180 ; Characters of a copied line
STRIDE     = 40 ; Bytes for a row in shown

  APP 0, TYPE_TEXT
  .DEF $00, $00, $00
  .DEF $0F, $FF, $C0
  .DEF $10, $00, $30
  .DEF $10, $00, $28
  .DEF $10, $00, $3C
  .DEF $10, $00, $02
  .DEF $13, $FF, $82
  .DEF $10, $00, $02
  .DEF $13, $FF, $E2
  .DEF $10, $00, $02
  .DEF $13, $FF, $02
  .DEF $10, $00, $02
  .DEF $13, $FF, $E2
  .DEF $10, $00, $02
  .DEF $13, $FC, $02
  .DEF $10, $00, $02
  .DEF $10, $00, $02
  .DEF $1F, $FF, $FE
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  APP_BEGIN

  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  PSH Y
  INT DRAW_BEGIN
  CALL hide_cursor
  POP Y
  CALL edit_key
  CALL show_cursor
  INT DRAW_END
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop

click: ; Column Y, row Z
  STORE column, Y
  STORE pressed_row, Z
  INT DRAW_BEGIN
  CALL hide_cursor
  LOAD Z, pressed_row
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
  POINT text_line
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
  PUT cursor_shown, 0
  GOTO new_text

.INC "../Common08/edit08.asm"

;----------------------------------- Editing ----------------------------------

menu: ; Menu Y, item Z
  IFEQ Y, 0, file_menu
  IFEQ Z, 4, find_text
  IFEQ Z, 5, find_next
  STORE command, Z
  INT DRAW_BEGIN
  CALL hide_cursor
  LOAD X, command
  IFEQ X, 2, @paste
  CALL copy_line
  LOAD X, command
  IFNZ X, @end
  CALL cut_line
  GOTO @end
@paste:
  CALL paste_line
@end:
  CALL show_cursor
  INT DRAW_END
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop

; Y:Z = start of the line of the text that contains the place Y:Z
line_at:
  STORE2 target
@back:
  LOAD2 target
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  DEC2 target
  LOAD2 target
  CALL byte_at
  IFEQ X, '\n', @after
  GOTO @back
@after:
  INC2 target
@end:
  LOAD2 target
  RTS

; X = character at the place Y:Z
byte_at:
  CALL text_address
  LDR M, Y
  LDR N, Z
  LDM X
  RTS

; Copies the line of the cursor with its end, CLIP_MAX characters at most
copy_line:
  LOAD2 cursor
  CALL line_at
  STORE2 clip_place
  STORE2 clip_start
  LDI X, 0
@next:
  STORE clip_length, X
  IFSAME clip_place, length, @end
  LOAD X, clip_length
  IFEQ X, CLIP_MAX, @end
  LOAD2 clip_place
  CALL byte_at
  LOAD Y, clip_length
  POINT clip
  LDR O, Y
  STM X
  LDI O, 0
  PSH X
  INC2 clip_place
  POP Y
  LOAD X, clip_length
  ADI X, 1
  IFEQ Y, '\n', @last
  GOTO @next
@last:
  STORE clip_length, X
@end:
  RTS

; Removes what copy_line has copied
cut_line:
  LOAD2 clip_start
  CALL set_cursor
  LOAD X, clip_length
@next:
  IFEQ X, 0, view_line
  STORE clip_left, X
  DEC2 length
  INC2 gap
  PUT modified, 1
  LOAD X, clip_left
  SUI X, 1
  GOTO @next

; Puts the copied line above the one with the cursor
paste_line:
  LOAD X, clip_length
  IFNZ X, @possible
  RTS
@possible:
  LOAD Y, gap
  IFNZ Y, @fits
  LOAD Y, gap + 1
  POINT @fits
  JLR X, Y
  TEXT text_full
  STORE2 message
  RTS
@fits:
  LOAD2 cursor
  CALL line_at
  STORE2 clip_start
  CALL set_cursor
  LDI X, 0
@next:
  STORE clip_left, X
  POINT clip
  LDR O, X
  LDM X
  LDI O, 0
  PSH X
  LOAD2 cursor
  ADI Y, buffer >> 8
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  INC2 cursor
  INC2 length
  DEC2 gap
  PUT modified, 1
  LOAD X, clip_left
  ADI X, 1
  LOAD Y, clip_length
  POINT @next
  JLR X, Y

; Draws everything. The text has changed after clip_start, which is the start of
; a line.
view_line:
  IFLESS clip_start, starts, @scroll
  GOTO @draw
@scroll:
  LOAD2 clip_start
  STORE2 starts
@draw:
  LDI X, 0
  CALL layout_all
  CALL find_cursor
  LOAD X, column
  STORE wanted, X
  RTS

find_text:
  LDI Z, 0
@copy:
  POINT searched
  LDR O, Z
  LDM X
  POINT input_text
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @copy
  TEXT text_find
  INT INPUT
  IFEQ X, 0, loop
  LDI Z, 0
@keep:
  POINT input_text
  LDR O, Z
  LDM X
  POINT searched
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @keep

; Goes to the next place after the cursor. It continues from the start at the
; end of the text.
find_next:
  LOAD X, searched
  IFEQ X, 0, loop
  LOAD2 cursor
  STORE2 clip_place
@next:
  IFSAME clip_place, length, @wrap
  INC2 clip_place
  GOTO @check
@wrap:
  LDI X, 0
  STORE clip_place, X
  STORE clip_place + 1, X
@check:
  LOAD2 clip_place
  STORE2 clip_start
  LDI Z, 0
@letter:
  STORE clip_left, Z
  POINT searched
  LDR O, Z
  LDM X
  LDI O, 0
  IFEQ X, 0, @found
  CALL small
  PSH X
  IFSAME clip_start, length, @different_end
  LOAD2 clip_start
  CALL byte_at
  CALL small
  POP Y
  EOR X, Y
  IFNZ X, @different
  INC2 clip_start
  LOAD Z, clip_left
  ADI Z, 1
  GOTO @letter
@different_end:
  POP X
@different:
  IFSAME clip_place, cursor, @nothing
  GOTO @next
@nothing:
  TEXT text_nothing
  LDI X, 0
  INT ASK
  GOTO loop

@found: ; The view starts with its line on the screen
  INT DRAW_BEGIN
  CALL hide_cursor
  LOAD2 clip_place
  CALL set_cursor
  LOAD2 cursor
  CALL line_at
@line:
  STORE2 clip_start
  CALL read_line
  LOAD X, next_start
  IFEQ X, NO_LINE, @view
  IFLESS cursor, next_start, @view
  LOAD2 next_start
  GOTO @line
@view:
  LOAD2 clip_start
  STORE2 starts
  CALL view_line
  CALL show_cursor
  INT DRAW_END
  GOTO loop

; X = the letter as a small one
small:
  IFLT X, 'A', @end
  IFLT X, 'Z' + 1, @capital
@end:
  RTS
@capital:
  ADI X, 'a' - 'A'
  RTS

.INC "filemenu.asm"
.INC "filedata.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF "Edit", 0, "Cut line", 0, "Copy line", 0, "Paste line", 0, "-", 0
  .DEF "Find...", 0, "Find next", 0, 0
  .DEF 0

window:
  WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

text_new:     .DEF "New text", 0
text_save_as: .DEF "Save it with this name:", 0
text_discard: .DEF "The text is not saved.\nContinue without saving it?", 0
text_find:    .DEF "Find this text:", 0
text_nothing: .DEF "It is not in the text.", 0
text_full:    .DEF "The text is too long.", 0

message_not_text:  .DEF "This file is not a text.", 0
message_too_big:   .DEF "This file is too big,\nthe limit is 10K.", 0

name_temporary: .DEF "Notepad new file", 0

;------------------------------------ Data ------------------------------------

cursor_shown: .RES 1
cursor_col:   .RES 1
cursor_row:   .RES 1

pressed_row:  .RES 1

draw_col:   .RES 1
drawing:    .RES 1
shown_line: .RES 2

shown: .RES 768 ; Characters on the screen

clip:        .RES CLIP_MAX ; The copied line
clip_length: .DEF 0
clip_start:  .RES 2
clip_place:  .RES 2
clip_left:   .RES 1
command:     .RES 1
searched:    .DEF 0
  .RES NAME_BYTES - 1

pick_memory: .RES PICK_ROWS * ENTRY_BYTES + DESKTOP_STATE_BYTES
program_end:
  .RES buffer - program_end ; An error here means that the program is too long
