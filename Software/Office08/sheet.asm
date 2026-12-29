; Sheet - Spreadsheet of Office08
;
; cells.asm stores the cells, formula.asm calculates them. The grid is drawn row
; by row, only the rows that changed.

.INC "office.asm"

PARTS = 4

DOCUMENT_TYPE   = TYPE_SHEET
DOCUMENT_TYPE_2 = TYPE_TEXT

FILE_VERSION = 1

EDIT_TOP   = 2 ; In the window
HEADER_TOP = 15
GRID_TOP   = 26
GRID_ROWS  = 13
ROW_HEIGHT = 11
GRID_LEFT  = 3 ; Columns for the number of the row

MIN_WIDTH     = 2 ; Of a column, 8 pixels each
MAX_WIDTH     = 20
DEFAULT_WIDTH = 7
ALL_DIGITS    = $FF

heap_end   = words
record     = words + 2
move_from  = words + 4
move_to    = words + 6
move_size  = words + 8
walk       = words + 10
owner      = words + 12
compact_to = words + 14
count      = words + 16
power      = words + 18

edit = bytes      ; The text that is edited, TEXT_MAX letters
cell = bytes + 64 ; A copy of a record

  APP 0, TYPE_SHEET
  .DEF $FF, $FF, $FF
  .DEF $81, $01, $01
  .DEF $81, $01, $01
  .DEF $FF, $FF, $FF
  .DEF $81, $01, $01
  .DEF $BD, $79, $71
  .DEF $81, $01, $01
  .DEF $FF, $FF, $FF
  .DEF $81, $01, $01
  .DEF $B1, $71, $79
  .DEF $81, $01, $01
  .DEF $FF, $FF, $FF
  .DEF $81, $01, $01
  .DEF $B9, $61, $61
  .DEF $81, $01, $01
  .DEF $FF, $FF, $FF
  .DEF $81, $01, $01
  .DEF $BD, $79, $79
  .DEF $81, $01, $01
  .DEF $FF, $FF, $FF
  APP_BEGIN

  CALL parts_start
  CALL store_start
  IFEQ X, 0, @start
  TEXT text_no_space
  LDI X, 0
  INT ASK
  RTS
@start:
  LDI X, 0
  STORE exporting, X
  STORE editing, X
  STORE copied, X
  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, @click
  IFEQ X, EVENT_CLOSE, @close
  GOTO loop
@close:
  CALL finish_edit
  NEED 0
  GOTO quit
@click:
  NEED 2
  GOTO click

menu: ; Y = menu, Z = item
  PSH Y
  PSH Z
  CALL finish_edit
  POP Z
  POP Y
  IFEQ Y, 0, @file
  IFEQ Y, 3, @chart
  NEED 2
  IFEQ Y, 1, edit_menu
  GOTO column_menu
@chart:
  NEED 3
  GOTO chart
@file:
  IFEQ Z, 5, @print
  NEED 0
  IFEQ Z, 6, @csv
  GOTO file_menu
@csv:
  LDI X, TYPE_TEXT
  GOTO export
@print:
  NEED 1
  GOTO print

save_chart: ; Called by part 1
  LDI X, TYPE_PICTURE
  NEED 0
  GOTO export

early_end:
  .RES PART_AREA - early_end ; An error here means that it is too long
  .ORG PART_AREA + PART_SIZE

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  STORE pressed, Y
  LOAD X, editing
  IFNZ X, edit_key
  IFLT Y, ' ', @special
  IFLT Y, KEY_DELETE, @type
@special:
  IFEQ Y, KEY_ENTER, @down
  IFEQ Y, KEY_F1 + 1, @edit
  CALL direction
  IFNZ X, move_cursor
  NEED 2
  LOAD Y, pressed
  IFEQ Y, KEY_BACKSPACE, clear
  IFEQ Y, KEY_DELETE, clear
  IFEQ Y, 'C' - $40, copy
  IFEQ Y, 'X' - $40, cut
  IFEQ Y, 'V' - $40, paste
  GOTO loop
@down:
  PUT pressed, KEY_DOWN
  CALL direction
  GOTO move_cursor
@edit:
  CALL cell_to_edit
  LDI X, 2
@start_edit:
  STORE editing, X
  CALL draw_edit
  GOTO loop
@type: ; A new content
  LDI X, 0
  STORE edit, X
  STORE edit_at, X
  STORE edit_length, X
  PUT editing, 1
  GOTO edit_key

; new_row and new_col = the cell after the pressed key, X is 0 if it was another
; key
direction:
  LOAD X, cur_row
  LOAD Z, cur_col
  LOAD Y, pressed
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end_key
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  LDI X, 0
  RTS
@up:
  IFEQ X, 0, @store
  SUI X, 1
  GOTO @store
@down:
  IFEQ X, ROWS - 1, @store
  ADI X, 1
  GOTO @store
@left:
  IFEQ Z, 0, @store
  SUI Z, 1
  GOTO @store
@right:
  IFEQ Z, COLUMNS - 1, @store
  ADI Z, 1
  GOTO @store
@home:
  LDI Z, 0
  GOTO @store
@end_key: ; The last one that is used
  PSH X
  CALL used_cells
  POP X
  LOAD Z, last_col
  GOTO @store
@page_up:
  IFLT X, GRID_ROWS, @top
  SUI X, GRID_ROWS
  GOTO @store
@top:
  LDI X, 0
  GOTO @store
@page_down:
  IFLT X, ROWS - GRID_ROWS, @page
  LDI X, ROWS - 1
  GOTO @store
@page:
  ADI X, GRID_ROWS
@store:
  STORE new_row, X
  STORE new_col, Z
  LDI X, 1
  RTS

; The cursor goes to new_row, new_col, with Shift it selects the cells between
move_cursor:
  CALL mark_selection
  COPY cur_row, new_row
  COPY cur_col, new_col
  LOAD X, KEY_LAST
  LDI Y, 1
  AND X, Y
  IFNZ X, @select
  COPY anchor_row, cur_row
  COPY anchor_col, cur_col
@select:
  CALL mark_selection
  CALL show_cursor
  GOTO update

; Draws everything that was marked, and the text of the cell
update:
  INT DRAW_BEGIN
  CALL draw_marked
  CALL draw_edit
  INT DRAW_END
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop

;----------------------------------- Editing ----------------------------------

; edit = the text of the cell under the cursor
cell_to_edit:
  COPY at_row, cur_row
  COPY at_col, cur_col
  CALL load_cell
  IFNZ X, @copy
  STORE cell + CELL_TEXT, X
@copy:
  LDI Z, 0
@next:
  GET X, cell + CELL_TEXT, Z
  SET edit, Z, X
  ADI Z, 1
  IFNZ X, @next
  SUI Z, 1
  STORE edit_length, Z
  STORE edit_at, Z
  RTS

edit_key: ; Y = key
  LOAD Y, pressed
  LOAD Z, edit_at
  IFLT Y, ' ', @special
  IFLT Y, KEY_DELETE, @letter
@special:
  IFEQ Y, KEY_ENTER, @enter
  IFEQ Y, KEY_ESCAPE, @escape
  IFEQ Y, KEY_BACKSPACE, @backspace
  IFEQ Y, KEY_DELETE, @delete
  IFEQ Y, KEY_F1 + 1, @mode
  LOAD X, editing
  IFEQ X, 1, @finish ; A new content: the arrows go to the next cell
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end_key
@finish:
  CALL direction
  IFEQ X, 0, loop
@move:
  LOAD X, new_row
  PSH X
  LOAD X, new_col
  PSH X
  CALL finish_edit
  POP X
  STORE new_col, X
  POP X
  STORE new_row, X
  GOTO move_cursor
@enter:
  PUT pressed, KEY_DOWN
  GOTO @finish
@escape:
  PUT editing, 0
  GOTO @draw
@mode:
  LDI X, 2
  STORE editing, X
  GOTO loop
@left:
  IFEQ Z, 0, loop
  SUI Z, 1
  GOTO @store
@right:
  LOAD X, edit_length
  IFSAME X, Z, loop
  ADI Z, 1
  GOTO @store
@home:
  LDI Z, 0
  GOTO @store
@end_key:
  LOAD Z, edit_length
@store:
  STORE edit_at, Z
@draw:
  CALL draw_edit
  GOTO loop
@letter:
  LDR X, Y
  CALL edit_insert
  LOAD X, KEY_STATUS ; The next one is drawn with it
  IFNZ X, loop
  GOTO @draw
@backspace:
  IFEQ Z, 0, loop
  SUI Z, 1
  STORE edit_at, Z
@delete:
  LOAD X, edit_length
  IFSAME X, Z, loop
  SUI X, 1
  STORE edit_length, X
@next:
  LDR Y, Z
  ADI Y, 1
  GET X, edit, Y
  SET edit, Z, X
  LDR Z, Y
  IFNZ X, @next
  GOTO @draw

; Inserts the letter X
edit_insert:
  LOAD Y, edit_length
  IFEQ Y, TEXT_MAX, @full
  ADI Y, 1
  STORE edit_length, Y
  LOAD Z, edit_at
@next:
  GET Y, edit, Z ; Everything moves after it
  SET edit, Z, X
  LDR X, Y
  ADI Z, 1
  IFNZ X, @next
  SET edit, Z, X
  INC edit_at
@full:
  RTS

; The edited text gets into the cell
finish_edit:
  LOAD X, editing
  IFNZ X, @editing
  RTS
@editing:
  PUT editing, 0
  COPY at_row, cur_row
  COPY at_col, cur_col
  CALL put_cell

; After a change: calculates the formulas, draws the rows
changed:
  PUT modified, 1
  LOAD X, cur_row
  CALL mark_row
  CALL calculate
  GOTO draw_marked

; calculate calls this if the value of the formula in cell is different
cell_changed:
  LOAD X, cell + CELL_ROW

; Row X has to be drawn
mark_row:
  LOAD Y, view_row
  IFLESS X, Y, @end
  SUB X, Y
  IFLT X, GRID_ROWS, @visible
@end:
  RTS
@visible:
  LDI Y, 1
  SET marked, X, Y
  RTS

mark_all:
  LDI Z, 0
  LDI X, 1
@next:
  SET marked, Z, X
  ADI Z, 1
  IFLT Z, GRID_ROWS, @next
  PUT header_marked, 1
  RTS

; The rows of the selection
mark_selection:
  CALL order_selection
  LOAD X, row_1
@next:
  PSH X
  CALL mark_row
  POP X
  LOAD Y, row_2
  ADI X, 1
  IFLESS Y, X, @end
  GOTO @next
@end:
  RTS

; row_1, col_1 - row_2, col_2 = the selection
order_selection:
  LOAD X, cur_row
  LOAD Y, anchor_row
  IFLESS X, Y, @rows
  LSR X, Y
@rows:
  STORE row_1, X
  STORE row_2, Y
  LOAD X, cur_col
  LOAD Y, anchor_col
  IFLESS X, Y, @columns
  LSR X, Y
@columns:
  STORE col_1, X
  STORE col_2, Y
  RTS

; last_row and last_col = the last ones that are used
used_cells:
  LDI X, 0
  STORE last_row, X
  STORE last_col, X
  CALL walk_start
@next:
  CALL walk_next
  IFEQ X, 0, @end
  LOAD X, cell + CELL_ROW
  LOAD Y, last_row
  IFLESS X, Y, @column
  STORE last_row, X
@column:
  LOAD X, cell + CELL_COL
  LOAD Y, last_col
  IFLESS X, Y, @next
  STORE last_col, X
  GOTO @next
@end:
  RTS

;------------------------------------ View ------------------------------------

; col_starts and col_ends = place of the visible columns, view_end = the one
; after them. The last one can be cut.
lay_columns:
  LOAD X, view_col
  LDI Z, GRID_LEFT
@next:
  SET col_starts, X, Z
  GET Y, col_widths, X
  ADD Z, Y
  SET col_ends, X, Z
  ADI X, 1
  IFEQ X, COLUMNS, @end
  IFLT Z, LINE_BYTES, @next
@end:
  STORE view_end, X
  RTS

; Scrolls until the cursor is visible
show_cursor:
  LDI Z, 0 ; Does it move?
  LOAD X, cur_row
  LOAD Y, view_row
  IFLESS X, Y, @up
  SUB X, Y
  IFLT X, GRID_ROWS, @columns
  LOAD X, cur_row ; More than what is needed, because it is not fast
  SUI X, GRID_ROWS - 4
  IFLT X, ROWS - GRID_ROWS, @store_row
  LDI X, ROWS - GRID_ROWS
  GOTO @store_row
@up:
  IFLT X, 4, @first
  SUI X, 3
  GOTO @store_row
@first:
  LDI X, 0
@store_row:
  STORE view_row, X
  LDI Z, 1
@columns:
  LOAD X, cur_col
  LOAD Y, view_col
  IFLESS X, Y, @left
@right:
  LOAD X, cur_col
  LOAD Y, view_col
  IFSAME X, Y, @done
  LOAD Y, view_end
  IFLESS X, Y, @partly
@more:
  INC view_col
  PSH Z
  CALL lay_columns
  POP Z
  LDI Z, 1
  GOTO @right
@partly:
  GET X, col_ends, X
  IFLT X, LINE_BYTES + 1, @done
  GOTO @more
@left:
  STORE view_col, X
  CALL lay_columns
  LDI Z, 1
@done:
  IFNZ Z, mark_all
  RTS

draw: ; The system draws the window
  CALL mark_all
  CALL draw_marked
  GOTO draw_edit

draw_marked:
  LOAD X, header_marked
  IFEQ X, 0, @rows
  PUT header_marked, 0
  CALL draw_header
@rows:
  LDI X, 0
@next:
  STORE drawn, X
  GET Y, marked, X
  IFEQ Y, 0, @skip
  LDI Y, 0
  SET marked, X, Y
  LOAD Y, view_row
  ADD X, Y
  STORE draw_row, X
  CALL render_row
  CALL select_cells
  LOAD X, drawn
  LDI Y, GRID_TOP
@place:
  IFEQ X, 0, @show
  ADI Y, ROW_HEIGHT
  SUI X, 1
  GOTO @place
@show:
  LDI X, ROW_HEIGHT
  CALL type_show
@skip:
  LOAD X, drawn
  ADI X, 1
  IFLT X, GRID_ROWS, @next
  RTS

; The letters of the columns
draw_header:
  CALL type_clear
  PUT type_style, BOLD
  LOAD X, view_col
@next:
  PSH X
  GET Y, col_starts, X
  GET Z, col_ends, X
  ADD Z, Y ; The middle
  SHR Z
  STORE type_col, Z
  LDI Y, 1
  STORE type_bit, Y
  ADI X, 'A'
  CALL type_char
  POP X
  ADI X, 1
  LOAD Y, view_end
  IFLESS X, Y, @next
  LDI X, 0
  STORE type_col, X
  STORE type_bit, X
  PUT type_height, ROW_HEIGHT
  LDI Y, LINE_BYTES
  LDI Z, 0
  CALL type_invert
  LDI X, ROW_HEIGHT
  LDI Y, HEADER_TOP
  CALL type_show
  BOX 1, HEADER_TOP - 1, LINE_BYTES, 1
  LDI X, FILL_BLACK
  INT DRAW_FILL
  RTS

; Draws draw_row in line_bits, printing is not 0 if it is without the numbers
; and the lines
render_row:
  CALL type_clear
  LDI X, 0
  STORE type_style, X
  STORE covered, X
  LOAD X, printing
  IFNZ X, @cells
  PUT type_bit, 2
  LOAD X, draw_row
  ADI X, 1
  CALL type_number
@cells:
  COPY draw_col, view_col
@cell:
  COPY at_row, draw_row
  COPY at_col, draw_col
  CALL load_cell
  IFEQ X, 0, @line
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_TEXT, @text
  CALL draw_value
  GOTO @line
@text:
  CALL draw_label
@line:
  LOAD X, printing
  IFNZ X, @next
  LOAD X, draw_col
  LOAD Y, covered ; A long text continues here
  IFLESS X, Y, @next
  GET X, col_starts, X
  CALL draw_line
@next:
  LOAD X, draw_col
  ADI X, 1
  STORE draw_col, X
  LOAD Y, view_end
  IFLESS X, Y, @cell
  LOAD X, printing
  IFNZ X, @end
  LDI Z, 0 ; Under the row
  LDI X, $11
@under:
  SET line_bits + (ROW_HEIGHT - 1) * LINE_BYTES, Z, X
  ADI Z, 1
  IFLT Z, LINE_BYTES, @under
@end:
  RTS

; A line on the left side of byte X
draw_line:
  LDR Z, X
  LDI Y, line_bits >> 8
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  LDI O, $80
  IOR X, O
  LDI O, 0
  STM X
  ADI Z, LINE_BYTES * 2
  IFLT Z, LINE_BYTES * 2, @page
  GOTO @next
@page:
  ADI Y, 1
  IFEQ Y, (line_bits >> 8) + 2, @end
  GOTO @next
@end:
  RTS

; The text of cell, it continues in the empty cells after it
draw_label:
  LOAD X, draw_col
  GET Y, col_starts, X
  STORE type_col, Y
  PUT type_bit, 3
  LOAD X, draw_col
@more:
  GET Y, col_ends, X
  IFLT Y, LINE_BYTES, @inside
  LDI Y, LINE_BYTES
@inside:
  STORE text_limit, Y
  ADI X, 1
  STORE covered, X
  LOAD Y, view_end
  IFSAME X, Y, @draw
  STORE at_col, X
  CALL find_cell
  IFNZ X, @draw
  LOAD X, at_col
  GOTO @more
@draw:
  LDI Z, 0
  LOAD X, cell + CELL_TEXT
  IFEQ X, $27, @skip ; ' only shows that it is a text
@next:
  GET X, cell + CELL_TEXT, Z
  IFEQ X, 0, @end
  PSH Z
  STORE letter, X
  CALL type_width
  LOAD Y, type_bit ; Is there enough space for it?
  ADD X, Y
  LOAD Y, type_col
@byte:
  IFLT X, 9, @last
  SUI X, 8
  ADI Y, 1
  GOTO @byte
@last:
  POP Z
  LOAD X, text_limit
  IFLESS Y, X, @fits
@end:
  RTS
@fits:
  PSH Z
  LOAD X, letter
  CALL type_char
  POP Z
@skip:
  ADI Z, 1
  GOTO @next

; The value of cell, on the right side
draw_value:
  CALL value_text
  LDI Y, 2 ; Its width
  LDI Z, 0
@width:
  GET X, shown, Z
  IFEQ X, 0, @draw
  PSH Y
  PSH Z
  CALL type_width
  POP Z
  POP Y
  ADD Y, X
  ADI Z, 1
  GOTO @width
@draw:
  LOAD X, draw_col
  GET Z, col_ends, X
  GET X, col_starts, X
@byte:
  SUI Z, 1
  IFLT Y, 9, @last
  SUI Y, 8
  GOTO @byte
@last:
  IFLESS Z, X, @too_wide
  STORE type_col, Z
  LDI X, 8
  SUB X, Y
  STORE type_bit, X
  TEXT shown
  GOTO type_text
@too_wide:
  STORE type_col, X
  PUT type_bit, 2
  LOAD X, draw_col
  GET Y, col_widths, X
@mark:
  PSH Y
  LDI X, '#'
  CALL type_char
  POP Y
  SUI Y, 1
  IFNZ Y, @mark
  RTS

; shown = the value of cell as a text
value_text:
  LOAD X, cell + CELL_ERROR
  IFNZ X, @error
  CALL unpack
  CALL entry_to_total
  LOAD X, cell + CELL_COL
  GET X, col_digits, X
  STORE digits, X
  CALL round_to
  LDI Y, 0
  LOAD X, total + SIGN
  IFEQ X, 0, @positive
  LDI X, '-'
  CALL @add
@positive:
  LDI Z, 0
@zero: ; The first digits that are 0
  GET X, total, Z
  IFNZ X, @digit
  IFEQ Z, WHOLE - 1, @digit
  ADI Z, 1
  GOTO @zero
@digit:
  GET X, total, Z
  ADI X, '0'
  CALL @add
  ADI Z, 1
  IFEQ Z, DIGITS, @end
  IFLT Z, WHOLE, @digit
  LOAD X, digits
  IFEQ X, ALL_DIGITS, @rest
  ADI X, WHOLE
  IFSAME X, Z, @end
@point:
  IFEQ Z, WHOLE, @add_point
  GOTO @digit
@add_point:
  LDI X, '.'
  CALL @add
  GOTO @digit
@rest: ; Is there a digit that is not 0?
  PSH Z
@look:
  GET X, total, Z
  IFNZ X, @more
  ADI Z, 1
  IFLT Z, DIGITS, @look
  POP Z
@end:
  LDI X, 0
@add:
  SET shown, Y, X
  ADI Y, 1
  RTS
@more:
  POP Z
  GOTO @point
@error:
  SHL X
  GET Y, error_texts - 2, X
  ADI X, 1
  GET Z, error_texts - 2, X
  STORE @copy + 1, Y
  STORE @copy + 3, Z
  LDI Y, 0
@copy:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Y
  LDM X
  LDI O, 0
  SET shown, Y, X
  ADI Y, 1
  IFNZ X, @copy
  RTS

; The selected cells of draw_row are inverted
select_cells:
  CALL order_selection
  LOAD X, draw_row
  LOAD Y, row_1
  IFLESS X, Y, @end
  LOAD Y, row_2
  IFLESS Y, X, @end
  LOAD X, col_1
  LOAD Y, view_col
  IFLESS Y, X, @start
  LDR X, Y
@start:
  LOAD Y, view_end
  IFLESS X, Y, @visible
@end:
  RTS
@visible:
  GET X, col_starts, X
  STORE type_col, X
  PUT type_bit, 1
  PUT type_height, ROW_HEIGHT - 1
  LOAD X, col_2
  LOAD Y, view_end
  IFLESS X, Y, @last
  LDR X, Y
  SUI X, 1
@last:
  LOAD Y, view_col
  IFLESS X, Y, @end
  GET Y, col_ends, X
  LDI Z, 0
  IFLT Y, LINE_BYTES + 1, @invert
  LDI Y, LINE_BYTES
@invert:
  GOTO type_invert

; The line at the top: the name of the cell and its text
draw_edit:
  LOAD X, editing
  IFNZ X, @draw
  CALL cell_to_edit
@draw:
  CALL type_clear
  PUT type_style, BOLD
  PUT type_bit, 2
  LOAD X, cur_col
  ADI X, 'A'
  CALL type_char
  LOAD X, cur_row
  ADI X, 1
  CALL type_number
  PUT type_style, 0
  LDI Z, 0
@from: ; The first letters are left out if the cursor would not be visible
  STORE edit_from, Z
  PUT type_col, 4
  PUT type_bit, 0
@measure:
  LOAD X, edit_at
  IFSAME X, Z, @fits
  GET X, edit, Z
  PSH Z
  CALL type_width
  CALL type_move
  POP Z
  ADI Z, 1
  LOAD X, type_col
  IFLT X, LINE_BYTES - 1, @measure
  LOAD Z, edit_from
  ADI Z, 8
  GOTO @from
@fits:
  LOAD X, editing
  IFEQ X, 0, @text
  LDI X, FONT_ROWS + 1
  TEXT cursor_glyph
  CALL type_blit
@text:
  PUT type_col, 4
  PUT type_bit, 0
  LOAD Z, edit_from
@next:
  GET X, edit, Z
  IFEQ X, 0, @show
  PSH Z
  CALL type_char
  POP Z
  ADI Z, 1
  LOAD X, type_col
  IFLT X, LINE_BYTES - 1, @next
@show:
  LDI X, ROW_HEIGHT
  LDI Y, EDIT_TOP
  GOTO type_show

cursor_glyph: .DEF $80, $80, $80, $80, $80, $80, $80, $80, $80, $80

write_data: ; Called by part 0
  LOAD X, exporting
  IFEQ X, TYPE_PICTURE, @picture
  GOTO write_sheet
@picture:
  NEED 3
  CALL write_picture
  NEED 0
  RTS

PICTURE_ROWS = 160

.INC "parts.asm"
.INC "cells.asm"
.INC "formula.asm"
.INC "../Apps/decimal.asm"
.INC "store.asm"
.INC "type.asm"
.INC "../Apps/filedata.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Print", 0, "Save as CSV", 0, "-", 0, "Quit", 0, 0
  .DEF "Edit", 0, "Cut", 0, "Copy", 0, "Paste", 0, "Clear", 0, "-", 0
  .DEF "Insert row", 0, "Delete row", 0, 0
  .DEF "Column", 0, "Wider", 0, "Narrower", 0, "-", 0, "All digits", 0
  .DEF "No decimals", 0, "2 decimals", 0, 0
  .DEF "Chart", 0, "Bars", 0, "Lines", 0, "Pie", 0, 0
  .DEF 0

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

error_texts:
  WORD text_syntax
  WORD text_big
  WORD text_divide
  WORD text_loop
text_syntax: .DEF "Error", 0
text_big:    .DEF "Too big", 0
text_divide: .DEF "Div/0", 0
text_loop:   .DEF "Loop", 0

text_new:      .DEF "New sheet", 0
text_full:     .DEF "The sheet is full.", 0
text_no_space: .DEF "There is no space for the swap\nfile on drive C.", 0

;------------------------------------ Data ------------------------------------

; The columns, both are in the file
col_widths: .RES COLUMNS
col_digits: .RES COLUMNS

col_starts: .RES COLUMNS ; Of the visible ones
col_ends:   .RES COLUMNS
marked:     .RES GRID_ROWS ; Rows that have to be drawn

formula: .RES TEXT_MAX + 4
numbers: .RES NUMBERS * NUMBER
shown:   .RES 16

editing:        .RES 1
exporting:      .RES 1 ; Type of the file, or 0
chart_kind:     .RES 1
copied:         .RES 1
pressed:        .RES 1
cur_row:        .RES 1
cur_col:        .RES 1
anchor_row:     .RES 1
anchor_col:     .RES 1
new_row:        .RES 1
new_col:        .RES 1
view_row:       .RES 1
view_col:       .RES 1
view_end:       .RES 1
at_row:         .RES 1
at_col:         .RES 1
row_1:          .RES 1
row_2:          .RES 1
col_1:          .RES 1
col_2:          .RES 1
from_row:       .RES 1
from_col:       .RES 1
from_row_2:     .RES 1
from_col_2:     .RES 1
to_row:         .RES 1
to_col:         .RES 1
row_step:       .RES 1
col_step:       .RES 1
height:         .RES 1
width:          .RES 1
backwards:      .RES 1
shift_rows:     .RES 1
shift_cols:     .RES 1
shift_from:     .RES 1
shift_all:      .RES 1
adjusting:      .RES 1
last_row:       .RES 1
last_col:       .RES 1
header_marked:  .RES 1
drawn:          .RES 1
draw_row:       .RES 1
draw_col:       .RES 1
printing:       .RES 1
covered:        .RES 1
text_limit:     .RES 1
letter:         .RES 1
digits:         .RES 1
edit_at:        .RES 1
edit_length:    .RES 1
edit_from:      .RES 1
loaded_type:    .RES 1
quoted:         .RES 1
part:           .RES 1
part_size:      .RES 1
digit:          .RES 1
at:             .RES 1
formulas:       .RES 1
progress:       .RES 1
new_error:      .RES 1
stack_s:        .RES 1
stack_t:        .RES 1
numbers_used:   .RES 1
operator:       .RES 1
ref_row:        .RES 1
ref_col:        .RES 1
ref_fixed:      .RES 1
range_row:      .RES 1
range_col:      .RES 1
function_kind:  .RES 1
function_start: .RES 1

program_end:
  .RES STORE_LIMIT - program_end ; An error here means that it is too long
  .ORG program_end

.INC "store_start.asm"
.INC "parts_start.asm"

  .ORG PART_AREA
.INC "sheet_files.asm"
  PART 1
.INC "sheet_print.asm"
  PART 2
.INC "sheet_edit.asm"
  PART 3
.INC "chart.asm"
  .ORG APP_END + (PARTS - 1) * PART_SIZE - 1
  .DEF 0 ; The last part is complete in the file too
