; Icons - Draws icons and small pictures, a part of Studio08
;
; A picture is a few .DEF lines with binary numbers in a source file, like the icon
; in the header of an app. Only those lines are changed, see splice.asm.

.INC "studio08.asm"

DOCUMENT_TYPE   = TYPE_TEXT
DOCUMENT_TYPE_2 = TYPE_TEXT

GRID_COL   = 2
GRID_ROW   = 4
SMALL_COL  = 35 ; The picture in its real size
MAX_ROWS   = 32
ROW_BYTES  = 4
PICTURE    = MAX_ROWS * ROW_BYTES

  APP 0, APP_NO_FILES
  .DEF %00000000, %00000000, %00000000
  .DEF %01111111, %11111111, %11100000
  .DEF %01000000, %00000000, %00100000
  .DEF %01011011, %01101101, %10100000
  .DEF %01011011, %01101101, %10100000
  .DEF %01000000, %00000000, %00100000
  .DEF %01011011, %01101100, %00100000
  .DEF %01011011, %01101100, %00110000
  .DEF %01000000, %00000000, %01111000
  .DEF %01011011, %01100000, %11111100
  .DEF %01011011, %01100001, %11111000
  .DEF %01000000, %00000011, %11110000
  .DEF %01011011, %00000111, %11100000
  .DEF %01011011, %00001111, %11000000
  .DEF %01000000, %00001111, %10100000
  .DEF %01000000, %00001111, %00100000
  .DEF %01000000, %00000000, %00100000
  .DEF %01111111, %11111111, %11100000
  .DEF %00000000, %00000000, %00000000
  .DEF %00000000, %00000000, %00000000
  APP_BEGIN

  PUT wanted_picture, 1
  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

menu: ; Menu Y, item Z
  IFEQ Y, 1, edit_menu
  IFEQ Y, 2, picture_menu
  IFLT Z, 2, @first
  GOTO file_menu
@first: ; Another file
  PUT wanted_picture, 1
  GOTO file_menu

key: ; Y = key
  IFEQ Y, 'Z' - $40, undo
  IFEQ Y, 'S' - $40, @save
  CALL keep_undo
  IFEQ Y, KEY_UP, move_up
  IFEQ Y, KEY_DOWN, move_down
  IFEQ Y, KEY_LEFT, move_left
  IFEQ Y, KEY_RIGHT, move_right
  GOTO loop
@save:
  LDI Z, 2
  GOTO file_menu

edit_menu:
  IFEQ Z, 0, undo
  CALL keep_undo
  IFEQ Z, 2, invert
  IFEQ Z, 3, flip_across
  IFEQ Z, 4, flip_down
  LDI X, 0
  LDI Z, 0
@clear:
  SET picture, Z, X
  ADI Z, 1
  IFLT Z, PICTURE, @clear
  GOTO changed

picture_menu:
  IFEQ Z, 0, @icon
  IFEQ Z, 1, @small
  IFEQ Z, 2, @middle
  IFEQ Z, 3, @big
  IFEQ Z, 4, other_size
  GOTO next_picture
@icon:
  LDI Y, 3
  LDI Z, ICON_HEIGHT
  GOTO set_size
@small:
  LDI Y, 1
  LDI Z, 8
  GOTO set_size
@middle:
  LDI Y, 2
  LDI Z, 16
  GOTO set_size
@big:
  LDI Y, 4
  LDI Z, 32
set_size: ; Y bytes, Z rows
  STORE width, Y
  STORE height, Z
changed:
  PUT modified, 1
  GOTO redraw

other_size:
  PUT input_text, 0
  TEXT text_size
  INT INPUT
  IFEQ X, 0, loop
  LDI Z, 0 ; The parts of splice.asm can read it
@copy:
  GET X, input_text, Z
  SET text_line, Z, X
  ADI Z, 1
  IFNZ X, @copy
  PUT line_place, 0
  CALL line_number
  LOAD Z, number + 1
  STORE new_width, Z
  INC line_place ; "x"
  CALL line_number
  IFEQ X, 0, @wrong
  LOAD Y, new_width
  LDI X, 7
  AND X, Y
  IFNZ X, @wrong
  SHR Y
  SHR Y
  SHR Y
  IFEQ Y, 0, @wrong
  IFLT Y, ROW_BYTES + 1, @height
@wrong:
  TEXT text_wrong_size
  LDI X, 0
  INT ASK
  GOTO loop
@height:
  LOAD Z, number + 1
  IFEQ Z, 0, @wrong
  IFLT Z, MAX_ROWS + 1, set_size
  GOTO @wrong

next_picture: ; In the same file, or the first one again
  LOAD X, name
  IFEQ X, 0, loop
  CALL can_discard
  IFEQ X, 0, loop
  INC wanted_picture
  CALL load_again
  LOAD X, message
  IFNZ X, @message
  LOAD X, block_found
  IFNZ X, redraw
  PUT wanted_picture, 1
  CALL load_again
@message:
  LOAD X, message
  IFEQ X, 0, redraw
  CALL show_message
  GOTO redraw
load_again:
  PUT modified, 0
  CALL clear_block
  GOTO load

;---------------------------------- Changing ----------------------------------

keep_undo: ; Y and Z do not change
  PSH Y
  PSH Z
  LDI Z, 0
@next:
  GET X, picture, Z
  SET old_picture, Z, X
  ADI Z, 1
  IFLT Z, PICTURE, @next
  POP Z
  POP Y
  RTS

undo: ; Again: the change comes back
  LDI Z, 0
@next:
  GET X, picture, Z
  GET Y, old_picture, Z
  SET picture, Z, Y
  SET old_picture, Z, X
  ADI Z, 1
  IFLT Z, PICTURE, @next
  GOTO changed

invert:
  LDI Z, 0
@next:
  GET X, picture, Z
  NOT X
  SET picture, Z, X
  ADI Z, 1
  IFLT Z, PICTURE, @next
  GOTO changed

move_up: ; The first row goes to the end
  LDI X, 1
  GOTO copy_rows
move_down:
  LOAD X, height
  SUI X, 1
copy_rows: ; The first row will be the old row X
  STORE from_row, X
  LDI Z, 0
@row:
  STORE row, Z
  LOAD X, from_row
  LOAD Y, height
  IFLESS X, Y, @inside
  SUB X, Y
  STORE from_row, X
@inside:
  SHL X
  SHL X
  LDR Y, X
  SHL Z
  SHL Z
@byte:
  GET X, old_picture, Y
  SET picture, Z, X
  ADI Y, 1
  ADI Z, 1
  LDI X, ROW_BYTES - 1
  AND X, Z
  IFNZ X, @byte
  INC from_row
  LOAD Z, row
  ADI Z, 1
  LOAD X, height
  IFLESS Z, X, @row
  GOTO changed

flip_down:
  LDI Z, 0
@row:
  STORE row, Z
  LOAD Y, height
  SUI Y, 1
  SUB Y, Z
  SHL Y
  SHL Y
  SHL Z
  SHL Z
@byte:
  GET X, old_picture, Y
  SET picture, Z, X
  ADI Y, 1
  ADI Z, 1
  LDI X, ROW_BYTES - 1
  AND X, Z
  IFNZ X, @byte
  LOAD Z, row
  ADI Z, 1
  LOAD X, height
  IFLESS Z, X, @row
  GOTO changed

move_left:
  LDI X, 1
  GOTO copy_columns
move_right:
  CALL pixel_width
  SUI X, 1
copy_columns: ; The first column will be the old column X
  STORE from_first, X
  PUT from_step, 1
  GOTO columns
flip_across:
  CALL pixel_width
  SUI X, 1
  STORE from_first, X
  PUT from_step, $FF
columns:
  PUT row, 0
@row:
  PUT column, 0
  COPY from_column, from_first
@pixel:
  CALL old_pixel
  LOAD Y, column
  CALL set_pixel
  LOAD X, from_column
  LOAD Y, from_step
  ADD X, Y
  STORE from_column, X
  CALL pixel_width
  LOAD Y, from_column
  IFLESS Y, X, @inside
  PUT from_column, 0 ; Moving to the right comes here after the last one
@inside:
  INC column
  CALL pixel_width
  LOAD Y, column
  IFLESS Y, X, @pixel
  INC row
  LOAD Y, height
  IFLESS X, Y, @row
  GOTO changed

pixel_width: ; X
  LOAD X, width
  SHL X
  SHL X
  SHL X
  RTS

; X is not 0 if the pixel in row, from_column was black
old_pixel:
  LOAD Y, from_column
  CALL pixel_place
  GET Z, old_picture, Z
  AND X, Z
  RTS

; The pixel in row, column Y = X, 0 is white
set_pixel:
  PSH X
  CALL pixel_place
  GET Y, picture, Z
  IOR Y, X
  POP M
  PSH X
  LDR X, M
  IFNZ X, @set
  POP X
  EOR Y, X
  SET picture, Z, Y
  RTS
@set:
  POP X
  SET picture, Z, Y
  RTS

pixel_place: ; Column Y in row -> byte Z of the picture, X = its bit
  LOAD Z, row
  SHL Z
  SHL Z
  LDR X, Y
  SHR X
  SHR X
  SHR X
  ADD Z, X
  LDI X, 7
  AND Y, X
  GET X, pixel_bits, Y
  RTS
pixel_bits: .DEF 128, 64, 32, 16, 8, 4, 2, 1

;------------------------------------ Mouse -----------------------------------

click: ; The first pixel changes, the others get the same while the button is down
  CALL keep_undo
  CALL mouse_pixel
  IFEQ X, 0, loop
  CALL picture_bit
  LDI Y, 1
  IFEQ X, 0, @colour
  LDI Y, 0
@colour:
  STORE pen, Y
  PUT modified, 1
@draw:
  LOAD X, pen
  LOAD Y, column
  CALL set_pixel
  INT DRAW_BEGIN
  CALL draw_row
  CALL draw_small
  INT DRAW_END
@wait:
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  IFEQ X, 0, loop
  COPY last_row, row
  COPY last_column, column
  CALL mouse_pixel
  IFEQ X, 0, @wait
  LOAD X, row
  LOAD Y, last_row
  IFSAME X, Y, @same_row
  GOTO @draw
@same_row:
  LOAD X, column
  LOAD Y, last_column
  IFSAME X, Y, @wait
  GOTO @draw

picture_bit: ; X is not 0 if the pixel in row, column is black
  LOAD Y, column
  CALL pixel_place
  GET Z, picture, Z
  AND X, Z
  RTS

; row and column = the pixel under the mouse. X is 0 if there is none.
mouse_pixel:
  LOAD X, window + WINDOW_COL
  ADI X, GRID_COL
  LOAD Y, mouse_col
  SUB Y, X
  CALL pixel_width
  IFLESS Y, X, @column
@none:
  LDI X, 0
  RTS
@column:
  LOAD X, window + WINDOW_ROW
  ADI X, TITLE_HEIGHT + GRID_ROW
  LOAD Z, mouse_row
  IFLESS Z, X, @none
  SUB Z, X
  LDI X, 0
@row:
  LOAD M, cell_height
  PSH M
  POP N
  PSH Y
  LDR Y, N
  IFLESS Z, Y, @found
  SUB Z, Y
  POP Y
  ADI X, 1
  GOTO @row
@found:
  POP Y
  LOAD Z, height
  IFLESS X, Z, @inside
  GOTO @none
@inside:
  STORE row, X
  STORE column, Y
  LDI X, 1
  RTS

;----------------------------------- Drawing ----------------------------------

draw:
  LDI X, 8
  LOAD Y, height
  IFLT Y, 22, @height
  LDI X, 5
@height:
  STORE cell_height, X
  LDI X, 0
@row:
  STORE row, X
  CALL draw_row
  LOAD X, row
  ADI X, 1
  LOAD Y, height
  IFLESS X, Y, @row
  CALL draw_small
  LDI X, SMALL_COL
  LDI Y, 90
  INT SET_CURSOR
  CALL pixel_width
  LDR Z, X
  LDI Y, 0
  INT DRAW_NUMBER
  LDI X, 'x'
  INT DRAW_CHAR
  LDI X, SMALL_COL
  LDI Y, 101
  INT SET_CURSOR
  LDI Y, 0
  LOAD Z, height
  INT DRAW_NUMBER
  RTS

; The picture with 8 bytes for each pixel: the lines between them are thin
draw_row:
  LDI Y, 0
@pixel:
  STORE cell, Y
  CALL pixel_place
  GET Z, picture, Z
  AND X, Z
  LDI Y, $FE ; The rows of the cell, and the last one
  LDI Z, 0
  IFNZ X, @black
  LDI Y, 1
  LDI Z, $55
@black:
  STORE cell_last, Z
  LOAD Z, cell
  LOAD X, cell_height
  SUI X, 1
@line:
  SET expanded, Z, Y
  PSH X
  CALL pixel_width
  ADD Z, X
  POP X
  SUI X, 1
  IFNZ X, @line
  LOAD Y, cell_last
  SET expanded, Z, Y
  CALL pixel_width
  LOAD Y, cell
  ADI Y, 1
  IFLESS Y, X, @pixel

  STORE box_w, X
  PUT box_col, GRID_COL
  LOAD Y, row
  LOAD X, cell_height
  LDI Z, GRID_ROW
@down:
  IFEQ Y, 0, @there
  ADD Z, X
  SUI Y, 1
  GOTO @down
@there:
  STORE box_row, Z
  STORE box_h, X
  TEXT expanded
  INT DRAW_PICTURE
  RTS

draw_small: ; Black on white, and the other way
  LDI X, 0
  CALL @one
  LDI X, $FF
@one:
  STORE small_mask, X
  LDI Y, 0 ; Without the bytes that are not used
  LDI Z, 0
@byte:
  GET X, picture, Y
  PSH Y
  LOAD Y, small_mask
  EOR X, Y
  POP Y
  SET expanded, Z, X
  ADI Z, 1
  ADI Y, 1
  LDI X, ROW_BYTES - 1
  AND X, Y
  LOAD M, width
  PSH M
  POP N
  PSH Y
  LDR Y, N
  EOR X, Y
  POP Y
  IFNZ X, @not_last
  LDI X, $100 - ROW_BYTES
  ADI Y, ROW_BYTES - 1
  AND Y, X
@not_last:
  LDR X, Y
  SHR X
  SHR X
  PSH Y
  LOAD Y, height
  IFLESS X, Y, @more
  POP Y
  PUT box_col, SMALL_COL
  COPY box_w, width
  COPY box_h, height
  LDI Y, GRID_ROW
  LOAD X, small_mask
  IFEQ X, 0, @top
  LDI Y, GRID_ROW + 40
@top:
  STORE box_row, Y
  TEXT expanded
  INT DRAW_PICTURE
  RTS
@more:
  POP Y
  GOTO @byte

;------------------------------------ Files -----------------------------------

clear_block:
  LDI X, 0
  LDI Z, 0
@next:
  SET picture, Z, X
  SET old_picture, Z, X
  ADI Z, 1
  IFLT Z, PICTURE, @next
  STORE pictures, X
  STORE run_width, X
  PUT width, 3
  PUT height, ICON_HEIGHT
  RTS

find_block:
  CALL read_row
  LOAD Y, run_width
  STORE run_width, X
  IFEQ X, 0, @no
  IFNZ Y, @no ; Another row of a picture that is not wanted
  INC pictures
  LOAD Y, wanted_picture
  EOR X, Y
  IFNZ X, @no
  COPY width, run_width
  PUT height, 0
  CALL keep_row
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS

in_block:
  CALL read_row
  LOAD Y, width
  IFSAME X, Y, keep_row
@no:
  LDI X, 0
  RTS
keep_row: ; X is 0 if there are too many
  LOAD Z, height
  IFEQ Z, MAX_ROWS, @full
  SHL Z
  SHL Z
  LDI Y, 0
@byte:
  GET X, row_bytes, Y
  SET picture, Z, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, ROW_BYTES, @byte
  INC height
  LDI X, 1
  RTS
@full:
  LDI X, 0
end_block:
  RTS

; row_bytes = the binary numbers after .DEF in this line, X = how many
read_row:
  LDI X, 0
  STORE line_place, X
  STORE row_count, X
  STORE row_bytes, X
  STORE row_bytes + 1, X
  STORE row_bytes + 2, X
  STORE row_bytes + 3, X
  TEXT text_def
  CALL line_is
  IFEQ X, 0, @end
@number:
  CALL line_char
  IFEQ X, '%', @binary
@end:
  LOAD X, row_count
  RTS
@binary:
  LOAD X, row_count
  IFEQ X, ROW_BYTES, @not_this
  LDI Y, 0
@digit:
  INC line_place
  LDR Z, X
  GET X, text_line, Z
  SUI X, '0'
  IFLT X, 2, @bit
  LOAD X, row_count
  SET row_bytes, X, Y
  ADI X, 1
  STORE row_count, X
  CALL line_char
  IFEQ X, ',', @comma
  GOTO @end
@comma:
  CALL line_comma
  GOTO @number
@bit:
  SHL Y
  IOR Y, X
  GOTO @digit
@not_this:
  LDI X, 0
  RTS

write_header:
  TEXT text_header
  CALL write_text
  GOTO new_line

write_block:
  LOAD X, block_found
  IFNZ X, @rows
  PUT block_found, 1 ; A new one gets a name
  CALL new_line
  TEXT text_label
  CALL write_text
  CALL new_line
  LOAD2 block_start
  LOAD X, new_lines + 1
  CALL add2
  STORE2 block_start
  PUT2 new_lines, 0
@rows:
  PUT row, 0
@row:
  TEXT text_def_row
  CALL write_text
  PUT column, 0
@byte:
  LDI X, '%'
  CALL write_byte
@bit:
  CALL picture_bit
  LDI Y, '0'
  IFEQ X, 0, @white
  LDI Y, '1'
@white:
  LDR X, Y
  CALL write_byte
  INC column
  LDI Y, 7
  AND Y, X
  IFNZ Y, @bit
  LDR Y, X
  CALL pixel_width
  IFSAME X, Y, @row_end
  CALL write_comma
  GOTO @byte
@row_end:
  CALL new_line
  INC row
  LOAD Y, height
  IFLESS X, Y, @row
  RTS

.INC "splice.asm"
.INC "../Apps/filemenu.asm"
.INC "../Apps/filedata.asm"
.INC "../Office08/stream.asm"
.INC "../Office08/words.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save  ^S", 0, "Save as...", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF "Edit", 0, "Undo  ^Z", 0, "-", 0, "Invert", 0, "Flip across", 0
  .DEF "Flip down", 0, "Clear", 0, 0
  .DEF "Picture", 0, "24 x 20: icon", 0, " 8 x 8", 0, "16 x 16", 0, "32 x 32", 0
  .DEF "Other size...", 0, "-", 0, "Next in file", 0, 0
  .DEF 0

text_new:        .DEF "Icons", 0
text_size:       .DEF "Size (width x height):", 0
text_wrong_size: .DEF "The width can be 8, 16, 24\nor 32, the height 1 - 32.", 0
text_save_as:    .DEF "Save as:", 0
text_discard:    .DEF "The changes are not saved.\nContinue without them?", 0
name_temporary:  .DEF "Studio new file", 0

text_header:  .DEF "; A picture for DRAW_PICTURE", 0
text_label:   .DEF "picture:", 0
text_def:     .DEF ".DEF", 0
text_def_row: .DEF "  .DEF ", 0

;------------------------------------ Data ------------------------------------

wanted_picture: .RES 1 ; Which one in the file, from 1
pictures:    .RES 1
run_width:   .RES 1
width:       .RES 1 ; In bytes
height:      .RES 1
new_width:   .RES 1
row:         .RES 1
column:      .RES 1
last_row:    .RES 1
last_column: .RES 1
from_row:    .RES 1
from_first:  .RES 1
from_column: .RES 1
from_step:   .RES 1
pen:         .RES 1
cell:        .RES 1
cell_last:   .RES 1
cell_height: .RES 1
small_mask:  .RES 1
row_count:   .RES 1
row_bytes:   .RES ROW_BYTES
picture:     .RES PICTURE
old_picture: .RES PICTURE

pages:
  .ORG ((pages + $FF) >> 8) * $100
source:    .RES 512
text_line: .RES 256
expanded:  .RES 256
memory_end:
  .RES line_bits - memory_end ; An error here means that it is too long
