; Windows - Designs a window with its buttons, texts and menus, a part of Studio08
;
; The window is a real one, it can be moved in the usual way. The panel under it
; shows what is selected. The result is a part of a source file between two
; comments, it is written and read by this app (see splice.asm).

.INC "studio08.asm"

DOCUMENT_TYPE   = TYPE_TEXT
DOCUMENT_TYPE_2 = TYPE_TEXT

MAX_ITEMS   = 16
ITEM_BYTES  = 32
ITEM_TYPE   = 0
ITEM_COL    = 1
ITEM_ROW    = 2
ITEM_WIDTH  = 3
ITEM_TEXT   = 4
TEXT_BYTES  = 24 ; With the 0, there are 4 more in the record

MAX_ENTRIES = 24 ; Of the menus
MENU_BYTES  = 32
MENU_LEVEL = 0  ; 1: name of a menu, 0: item
MENU_TEXT  = 1
LABEL_BYTES = 17 ; Of a menu

NAME_SIZE   = 14 ; Name of the window in the source
NONE        = $FF ; The window itself is selected

MENU_ROWS   = 11 ; In the window for the menus

from   = words
to     = words + 2

  APP 0, APP_NO_FILES
  .DEF %00000000, %00000000, %00000000
  .DEF %01111111, %11111111, %11111110
  .DEF %01001000, %00000000, %00000010
  .DEF %01111111, %11111111, %11111110
  .DEF %01000000, %00000000, %00000010
  .DEF %01011110, %11110110, %00000010
  .DEF %01000000, %00000000, %00000010
  .DEF %01000000, %00000000, %00000010
  .DEF %01000111, %11111100, %00000010
  .DEF %01000100, %00000100, %00000010
  .DEF %01000101, %11110110, %00000010
  .DEF %01000100, %00000101, %00000010
  .DEF %01000111, %11111100, %10000010
  .DEF %01000000, %00000100, %01000010
  .DEF %01000000, %00000100, %00100010
  .DEF %01000000, %00000100, %11110010
  .DEF %01111111, %11111101, %10011110
  .DEF %00000000, %00000111, %00000000
  .DEF %00000000, %00000110, %00000000
  .DEF %00000000, %00000000, %00000000
  APP_BEGIN

  PUT is_open, 0
  CALL start_files
  PUT changed, 1

loop:
  LOAD X, changed
  IFEQ X, 0, @same
  CALL show_design
@same:
  INT WAIT_EVENT
  CALL look_moved
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, @close
  GOTO loop
@close: ; That of the design does nothing
  CALL design_is_top
  IFNZ X, loop
  GOTO quit

look_moved: ; The system moves the window alone. X, Y and Z do not change.
  PSH X
  PSH Y
  PSH Z
  LOAD X, design + WINDOW_COL
  LOAD Y, last_col
  EOR X, Y
  LOAD Y, design + WINDOW_ROW
  LOAD Z, last_row
  EOR Y, Z
  IOR X, Y
  IFEQ X, 0, @end
  PUT modified, 1
  CALL show_panel
@end:
  POP Z
  POP Y
  POP X
  RTS

menu: ; Menu Y, item Z
  IFEQ Y, 1, add_menu
  IFEQ Y, 2, change_menu
  IFEQ Y, 3, edit_menus
  GOTO file_menu

key: ; Y = key
  IFEQ Y, 'S' - $40, @save
  IFEQ Y, KEY_ENTER, change_text
  IFEQ Y, KEY_DELETE, delete_item
  IFEQ Y, KEY_ESCAPE, @window
  IFEQ Y, KEY_PAGE_DOWN, @next
  IFEQ Y, KEY_PAGE_UP, @previous
  LDI X, 0
  LDI Z, 1
  IFEQ Y, KEY_RIGHT, move
  LDI Z, $FF
  IFEQ Y, KEY_LEFT, move
  LDI X, 1
  IFEQ Y, KEY_UP, move
  LDI Z, 1
  IFEQ Y, KEY_DOWN, move
  GOTO loop
@save:
  LDI Z, 2
  GOTO file_menu
@window:
  LDI X, NONE
  GOTO select
@next:
  LOAD X, chosen
  ADI X, 1
  LOAD Y, items
  IFLESS X, Y, select
  LDI X, NONE
  GOTO select
@previous:
  LOAD X, chosen
  IFEQ X, 0, @window
  IFLT X, NONE, @before
  LOAD X, items
  IFEQ X, 0, loop
@before:
  SUI X, 1
select: ; Item X
  STORE chosen, X
refresh: ; Draws the inside of the window again
  TEXT design
  INT WINDOW_REDRAW
  CALL show_panel
  GOTO loop

; Moves what is selected: X = 0: columns, 1: pixel rows, by Z. With Shift, its size
; changes.
move:
  STORE axis, X
  STORE step, Z
  PUT modified, 1
  LOAD X, KEY_MODS
  LDI Y, 1
  AND X, Y
  STORE sizing, X
  LOAD X, chosen
  IFEQ X, NONE, @window
  CALL item_place
  LOAD X, axis
  LOAD M, sizing
  PSH M
  POP N
  PSH X
  LDR X, N
  IFEQ X, 0, @place
  POP X
  IFNZ X, loop ; The height of a control is always the same
  LDI X, ITEM_WIDTH
  GOTO @change
@place:
  POP X
  ADI X, ITEM_COL
@change:
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  LOAD Y, step
  ADD X, Y
  STORE new_value, X
  LOAD X, chosen
  CALL item_place
  LOAD X, sizing
  IFNZ X, @width
  LOAD X, axis
  ADI X, ITEM_COL
  GOTO @put
@width:
  LDI X, ITEM_WIDTH
@put:
  CALL add2
  LOAD X, new_value
  LDR M, Y
  LDR N, Z
  STM X
  LOAD X, chosen
  CALL keep_inside
  GOTO refresh

@window:
  LOAD X, sizing
  SHL X
  LOAD Y, axis
  ADD X, Y ; Its place in the WINDOW: column, row, width, height
  GET Y, design, X
  LOAD Z, step
  ADD Y, Z
  SET design, X, Y
  CALL window_inside
  PUT changed, 1
  GOTO loop

; The window has to be on the screen
window_inside:
  LOAD X, design + WINDOW_WIDTH
  IFLT X, 6, @narrow
  IFLT X, 41, @width
  LDI X, 40
  GOTO @width
@narrow:
  LDI X, 6
@width:
  STORE design + WINDOW_WIDTH, X
  LDI Y, 40
  SUB Y, X
  LOAD X, design + WINDOW_COL
  IFLT X, 128, @column
  LDI X, 0
@column:
  IFLESS X, Y, @column_ready
  LDR X, Y
@column_ready:
  STORE design + WINDOW_COL, X
  LOAD X, design + WINDOW_HEIGHT
  IFLT X, 26, @low
  IFLT X, 189, @height
  LDI X, 188
  GOTO @height
@low:
  LDI X, 26
@height:
  STORE design + WINDOW_HEIGHT, X
  LDI Y, 200
  SUB Y, X
  LOAD X, design + WINDOW_ROW
  IFLT X, 12, @top
  IFLESS X, Y, @row_ready
  LDR X, Y
  GOTO @row_ready
@top:
  LDI X, 12
@row_ready:
  STORE design + WINDOW_ROW, X
  RTS

; Item X has to be in the window
keep_inside:
  CALL load_item
  LOAD X, item + ITEM_WIDTH
  IFLT X, 2, @narrow
  IFLT X, 39, @width
@narrow:
  LDI X, 2
@width:
  STORE item + ITEM_WIDTH, X
  LOAD X, item + ITEM_COL
  LOAD Y, design + WINDOW_WIDTH
  SUI Y, 1
  IFLT X, 128, @column
  LDI X, 0
@column:
  IFLESS X, Y, @column_ready
  LDR X, Y
  SUI X, 1
@column_ready:
  STORE item + ITEM_COL, X
  LOAD X, item + ITEM_ROW
  LOAD Y, design + WINDOW_HEIGHT
  SUI Y, TITLE_HEIGHT + 9
  IFLT X, 240, @row
  LDI X, 0
@row:
  IFLESS X, Y, @row_ready
  LDR X, Y
@row_ready:
  STORE item + ITEM_ROW, X

store_item: ; item -> the last one that was loaded
  LDI Z, 0
@next:
  STORE index, Z
  GET X, item, Z
  STORE letter, X
  LOADW from
  LOAD X, index
  CALL add2
  LOAD X, letter
  LDR M, Y
  LDR N, Z
  STM X
  LOAD Z, index
  ADI Z, 1
  IFLT Z, ITEM_BYTES, @next
  RTS

load_item: ; X -> item
  CALL item_place
  STOREW from
  LDI X, 0
@next:
  STORE index, X
  LOADW from
  LOAD X, index
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM Y
  SET item, X, Y
  ADI X, 1
  IFLT X, ITEM_BYTES, @next
  RTS

item_place: ; Y:Z = record X
  TEXT item_list
record: ; Y:Z += X * 32
  PSH X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  CALL add2
  POP X
  SHR X
  SHR X
  SHR X
  ADD Y, X
  RTS

;------------------------------------ Mouse -----------------------------------

design_is_top: ; X is not 0 if it is
  INT WINDOW_TOP
  IFEQ X, 0, @no
  IFEQ Z, design & $FF, @maybe
@no:
  LDI X, 0
  RTS
@maybe:
  IFEQ Y, design >> 8, @yes
  GOTO @no
@yes:
  LDI X, 1
  RTS

click: ; Column Y, row Z
  STORE hit_col, Y
  STORE hit_row, Z
  CALL design_is_top
  IFEQ X, 0, loop
  LOAD X, items ; The last one is on top
@find:
  IFEQ X, 0, @nothing
  SUI X, 1
  STORE chosen, X
  CALL item_box
  LOAD Y, box_col
  LOAD X, hit_col
  IFLESS X, Y, @other
  SUB X, Y
  LOAD Y, box_w
  IFLESS X, Y, @column
  GOTO @other
@column:
  LOAD Y, box_row
  LOAD X, hit_row
  IFLESS X, Y, @other
  SUB X, Y
  LOAD Y, box_h
  IFLESS X, Y, @drag
@other:
  LOAD X, chosen
  GOTO @find
@nothing:
  PUT chosen, NONE
  LOAD X, design + WINDOW_WIDTH ; The corner changes the size
  SUI X, 2
  LOAD Y, hit_col
  IFLESS Y, X, refresh
  LOAD X, design + WINDOW_HEIGHT
  SUI X, TITLE_HEIGHT + 10
  LOAD Y, hit_row
  IFLESS Y, X, refresh
  GOTO @resize

@drag:
  TEXT design
  INT WINDOW_REDRAW
  CALL show_panel
  LOAD X, chosen
  CALL load_item
  LOAD X, item + ITEM_COL
  STORE old_col, X
  LOAD X, item + ITEM_ROW
  STORE old_row, X
@moving:
  LOAD X, mouse_col
  LOAD Y, design + WINDOW_COL
  SUB X, Y
  LOAD Y, hit_col
  SUB X, Y
  LOAD Y, old_col
  ADD X, Y
  STORE new_col, X
  LOAD X, mouse_row
  LOAD Y, design + WINDOW_ROW
  SUB X, Y
  SUI X, TITLE_HEIGHT
  LOAD Y, hit_row
  SUB X, Y
  LOAD Y, old_row
  ADD X, Y
  LOAD Y, item + ITEM_ROW
  LOAD Z, new_col
  LOAD M, item + ITEM_COL
  EOR Z, M
  EOR Y, X
  IOR Z, Y
  IFEQ Z, 0, @same_place
  STORE new_value, X
  LOAD X, chosen
  CALL item_box
  INT DRAW_INVERT ; Removes it
  LOAD X, chosen
  CALL load_item
  LOAD X, new_col
  STORE item + ITEM_COL, X
  LOAD X, new_value
  STORE item + ITEM_ROW, X
  CALL store_item
  LOAD X, chosen
  CALL keep_inside
  LOAD X, chosen
  CALL item_box
  INT DRAW_INVERT
  PUT modified, 1
@same_place:
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  IFNZ X, @moving
  LOAD X, item + ITEM_COL
  LOAD Y, old_col
  EOR X, Y
  LOAD Y, item + ITEM_ROW
  LOAD Z, old_row
  EOR Y, Z
  IOR X, Y
  IFEQ X, 0, loop
  GOTO refresh

@resize:
  CALL show_panel
@sizing:
  LOAD X, mouse_col
  LOAD Y, design + WINDOW_COL
  SUB X, Y
  ADI X, 1
  STORE new_col, X
  LOAD X, mouse_row
  LOAD Y, design + WINDOW_ROW
  SUB X, Y
  ADI X, 2
  STORE new_value, X
  LOAD X, new_col
  STORE design + WINDOW_WIDTH, X
  LOAD X, new_value
  STORE design + WINDOW_HEIGHT, X
  CALL window_inside
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  IFNZ X, @sizing
  LDI X, 0
@item: ; They stay in the window
  STORE item_index, X
  LOAD Y, items
  IFSAME X, Y, @ready
  CALL keep_inside
  LOAD X, item_index
  ADI X, 1
  GOTO @item
@ready:
  PUT modified, 1
  STORE changed, X
  GOTO loop

; The BOX of item X
item_box:
  CALL load_item
  LOAD X, item + ITEM_COL
  STORE box_col, X
  LOAD X, item + ITEM_ROW
  STORE box_row, X
  PUT box_h, BUTTON_HEIGHT
  LOAD X, item + ITEM_TYPE
  IFEQ X, CONTROL_BUTTON, @button
  CALL text_length
  LDR Y, X
  LOAD X, item + ITEM_TYPE
  IFEQ X, CONTROL_LABEL, @label
  ADI Y, 2 ; The checkbox itself
@label:
  IFNZ Y, @width
  LDI Y, 1
@width:
  STORE box_w, Y
  PUT box_h, 8
  RTS
@button:
  LOAD X, item + ITEM_WIDTH
  STORE box_w, X
  RTS

text_length: ; X = letters in the text of item
  LDI X, 0
@next:
  GET Y, item + ITEM_TEXT, X
  IFEQ Y, 0, @end
  ADI X, 1
  GOTO @next
@end:
  RTS

;----------------------------------- Changing ----------------------------------

add_menu: ; Item Z: a button, a text, a checkbox
  LOAD X, items
  IFEQ X, MAX_ITEMS, @full
  LDI X, CONTROL_BUTTON
  IFEQ Z, 0, @type
  LDI X, CONTROL_LABEL
  IFEQ Z, 1, @type
  LDI X, CONTROL_CHECKBOX
@type:
  STORE new_value, X
  LOAD X, items
  CALL load_item ; Only for its place
  LOAD X, new_value
  STORE item + ITEM_TYPE, X
  PUT item + ITEM_COL, 2
  LOAD X, items ; Under the others, if there is place
  LDR Y, X
  SHL X
  SHL X
  SHL X
  SHL X
  ADI X, 6
  STORE item + ITEM_ROW, X
  PUT item + ITEM_WIDTH, 10
  LDI Z, 0
  LOAD X, new_value
@text:
  GET X, text_button, Z
  STORE letter, X
  LOAD X, new_value
  IFEQ X, CONTROL_BUTTON, @this
  GET X, text_label, Z
  STORE letter, X
  LOAD X, new_value
  IFEQ X, CONTROL_LABEL, @this
  GET X, text_checkbox, Z
  STORE letter, X
@this:
  LOAD X, letter
  SET item + ITEM_TEXT, Z, X
  ADI Z, 1
  IFNZ X, @text
  CALL store_item
  LOAD X, items
  STORE chosen, X
  ADI X, 1
  STORE items, X
  LOAD X, chosen
  CALL keep_inside
  PUT modified, 1
  GOTO refresh
@full:
  TEXT text_full
  LDI X, 0
  INT ASK
  GOTO loop

change_menu: ; Item Z
  IFEQ Z, 0, change_text
  IFEQ Z, 1, delete_item
  IFEQ Z, 3, change_name
  IFEQ Z, 4, @close_box
  LOAD X, has_draw
  LDI Y, 1
  EOR X, Y
  STORE has_draw, X
  GOTO @modified
@close_box:
  LOAD X, design + WINDOW_FLAGS
  LDI Y, FLAG_CLOSE
  EOR X, Y
  STORE design + WINDOW_FLAGS, X
  PUT changed, 1
@modified:
  PUT modified, 1
  CALL show_panel
  GOTO loop

change_text: ; Of the item or the window
  LOAD X, chosen
  IFEQ X, NONE, @title
  CALL load_item
  LDI Z, 0
@copy:
  GET X, item + ITEM_TEXT, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @copy
  CALL ask_text
  IFEQ X, 0, loop
  LDI Z, 0
@back:
  GET X, input_text, Z
  SET item + ITEM_TEXT, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @back
  CALL store_item
  GOTO refresh
@title:
  LDI Z, 0
@copy_title:
  GET X, design_title, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @copy_title
  CALL ask_text
  IFEQ X, 0, loop
  LDI Z, 0
@back_title:
  GET X, input_text, Z
  SET design_title, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @back_title
  GOTO refresh

ask_text: ; X is 0 if the answer is Cancel. " cannot be in a text.
  TEXT text_text
ask_this:
  INT INPUT
  IFEQ X, 0, @end
  LDI Z, 0
@next:
  GET X, input_text, Z
  IFEQ X, 0, @ready
  IFEQ X, '"', @quote
@step:
  ADI Z, 1
  GOTO @next
@quote:
  LDI X, $27
  SET input_text, Z, X
  GOTO @step
@ready:
  LDI X, 1
  STORE modified, X
@end:
  RTS

change_name:
  LDI Z, 0
@copy:
  GET X, design_name, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_SIZE, @copy
  TEXT text_name
  CALL ask_this
  IFEQ X, 0, loop
  LDI Z, 0
@line:
  GET X, input_text, Z
  SET text_line, Z, X
  ADI Z, 1
  IFNZ X, @line
  STORE line_place, X
  GET X, text_line, X
  IFLT X, 'A', loop
  PUT name_max, NAME_SIZE
  TEXT design_name
  CALL line_name
  CALL show_panel
  GOTO loop

delete_item:
  LOAD X, chosen
  IFEQ X, NONE, loop
@next: ; The ones after it move
  STORE item_index, X
  ADI X, 1
  LOAD Y, items
  IFSAME X, Y, @moved
  CALL load_item
  LOAD X, item_index
  CALL item_place
  STOREW from
  CALL store_item
  LOAD X, item_index
  ADI X, 1
  GOTO @next
@moved:
  DEC items
  PUT modified, 1
  LDI X, NONE
  GOTO select

;------------------------------------ Menus -----------------------------------

; Item Z of "Menus": the window for changing them
edit_menus:
  PUT modal, 1
  LDI X, 0
  STORE entry, X
  STORE menu_top, X
  TEXT menu_window
  INT WINDOW_OPEN
@loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_CONTROL, @control
  IFEQ X, EVENT_CLICK, @click
  IFEQ X, EVENT_KEY, @key
  IFEQ X, EVENT_CLOSE, @done
  GOTO @loop
@done:
  PUT modal, 0
  TEXT menu_window
  INT WINDOW_CLOSE
  GOTO loop
@control:
  IFEQ Y, 0, @new_menu
  IFEQ Y, 1, @new_item
  IFEQ Y, 2, @change
  IFEQ Y, 3, @delete
  GOTO @done
@key:
  IFEQ Y, KEY_ESCAPE, @done
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_DELETE, @delete
  GOTO @loop
@up:
  LOAD X, entry
  IFEQ X, 0, @loop
  SUI X, 1
  GOTO @select
@down:
  LOAD X, entry
  ADI X, 1
  LOAD Y, entries
  IFLESS X, Y, @select
  GOTO @loop
@click:
  IFLT Z, 4, @loop
  SUI Z, 4
  LDI X, 0
@row:
  IFLT Z, 10, @found
  SUI Z, 10
  ADI X, 1
  GOTO @row
@found:
  IFLT X, MENU_ROWS, @inside
  GOTO @loop
@inside:
  LOAD Y, menu_top
  ADD X, Y
  LOAD Y, entries
  IFLESS X, Y, @select
  GOTO @loop
@select:
  STORE entry, X
@show:
  LOAD X, entry ; It has to be in the list
  LOAD Y, menu_top
  IFLESS X, Y, @scroll
  SUB X, Y
  IFLT X, MENU_ROWS, @draw
  LOAD X, entry
  SUI X, MENU_ROWS - 1
@scroll:
  STORE menu_top, X
@draw:
  TEXT menu_window
  INT WINDOW_REDRAW
  GOTO @loop

@new_menu:
  LDI X, 1
  GOTO @new
@new_item:
  LOAD X, entries
  IFEQ X, 0, @new_menu ; An item needs a menu
  LDI X, 0
@new:
  STORE new_level, X
  LOAD X, entries
  IFEQ X, MAX_ENTRIES, @loop
  PUT input_text, 0
  CALL ask_label
  IFEQ X, 0, @loop
  LOAD X, entries
  IFEQ X, 0, @place
  LOAD X, entry
  ADI X, 1
  LOAD Y, new_level
  IFEQ Y, 0, @place
@after: ; A new menu is after the items of this one
  LOAD Y, entries
  IFSAME X, Y, @place
  STORE item_index, X
  CALL entry_place
  LDR M, Y
  LDR N, Z
  LDM Y
  LOAD X, item_index
  IFNZ Y, @place
  ADI X, 1
  GOTO @after
@place: ; The others move
  STORE entry, X
  LOAD X, entries
@move:
  LOAD Y, entry
  IFSAME X, Y, @free
  SUI X, 1
  STORE item_index, X
  CALL entry_place
  STOREW from
  LDI X, MENU_BYTES
  CALL add2
  STOREW to
  CALL copy_record
  LOAD X, item_index
  GOTO @move
@free:
  INC entries
  LOAD X, entry
  CALL entry_place
  LOAD X, new_level
  LDR M, Y
  LDR N, Z
  STM X
  CALL store_label
  GOTO @show

@change:
  LOAD X, entries
  IFEQ X, 0, @loop
  LOAD X, entry
  CALL entry_place
  LDI X, MENU_TEXT
  CALL add2
  STOREW from
  LDI X, 0
@letter:
  STORE index, X
  LOADW from
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM Y
  LOAD X, index
  SET input_text, X, Y
  ADI X, 1
  IFLT X, LABEL_BYTES, @letter
  CALL ask_label
  IFEQ X, 0, @loop
  CALL store_label
  GOTO @show

@delete: ; A menu goes with its items
  LOAD X, entries
  IFEQ X, 0, @loop
  PUT modified, 1
  LOAD X, entry
  CALL entry_place
  LDR M, Y
  LDR N, Z
  LDM X
  STORE new_level, X
@again:
  LOAD X, entry
@close_up:
  STORE item_index, X
  ADI X, 1
  LOAD Y, entries
  IFLESS X, Y, @more
  DEC entries
  LOAD Y, new_level
  IFEQ Y, 0, @deleted
  LOAD Y, entry ; Is there another item of the menu?
  IFSAME X, Y, @deleted
  LDR X, Y
  CALL entry_place
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @again
@deleted:
  LOAD X, entry
  LOAD Y, entries
  IFLESS X, Y, @show
  IFEQ X, 0, @show
  SUI X, 1
  STORE entry, X
  GOTO @show
@more:
  CALL entry_place
  STOREW from
  LDI X, MENU_BYTES
  CALL sub2
  STOREW to
  CALL copy_record
  LOAD X, item_index
  ADI X, 1
  GOTO @close_up

ask_label:
  TEXT text_menu
  GOTO ask_this

store_label: ; input_text -> the name of entry
  LOAD X, entry
  CALL entry_place
  LDI X, MENU_TEXT
  CALL add2
  STOREW to
  LDI X, 0
@letter:
  STORE index, X
  GET X, input_text, X
  STORE letter, X
  LOADW to
  LOAD X, index
  CALL add2
  LOAD X, letter
  LDR M, Y
  LDR N, Z
  STM X
  LOAD X, index
  ADI X, 1
  IFLT X, LABEL_BYTES - 1, @letter
  LOADW to ; It always ends there
  LDI X, LABEL_BYTES - 1
  CALL add2
  LDR M, Y
  LDR N, Z
  LDI X, 0
  STM X
  RTS

entry_place: ; Y:Z = entry X
  TEXT entry_list
  GOTO record

copy_record: ; from -> to
  LDI X, 0
@next:
  STORE index, X
  LOADW from
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  STORE letter, X
  LOADW to
  LOAD X, index
  CALL add2
  LOAD X, letter
  LDR M, Y
  LDR N, Z
  STM X
  LOAD X, index
  ADI X, 1
  IFLT X, MENU_BYTES, @next
  RTS

draw_menus:
  LDI X, 0
@row:
  STORE item_index, X
  LOAD Y, menu_top
  ADD X, Y
  LOAD Y, entries
  IFLESS X, Y, @there
  RTS
@there:
  CALL entry_place
  STOREW from
  LDR M, Y
  LDR N, Z
  LDM X
  LDI Y, 2
  IFNZ X, @column
  LDI Y, 5
@column:
  PSH Y
  CALL @pixel_row
  POP X
  INT SET_CURSOR
  LOADW from
  LDI X, MENU_TEXT
  CALL add2
  INT DRAW_TEXT
  LOAD X, item_index
  LOAD Y, menu_top
  ADD X, Y
  LOAD Y, entry
  IFSAME X, Y, @chosen
@next:
  LOAD X, item_index
  ADI X, 1
  IFLT X, MENU_ROWS, @row
  RTS
@chosen:
  CALL @pixel_row
  SUI Y, 1
  STORE box_row, Y
  PUT box_col, 1
  PUT box_w, 24
  PUT box_h, 10
  INT DRAW_INVERT
  GOTO @next
@pixel_row: ; Y
  LOAD X, item_index
  LDR Y, X
  SHL Y
  SHL Y
  ADD Y, X
  SHL Y
  ADI Y, 5
  RTS

;----------------------------------- Drawing ----------------------------------

show_design: ; Opens it at its place, over the panel
  LOAD X, is_open
  IFEQ X, 0, @closed
  TEXT design
  INT WINDOW_CLOSE
@closed:
  TEXT design
  INT WINDOW_OPEN
  PUT is_open, 1
  PUT changed, 0

show_panel:
  LOAD X, design + WINDOW_COL
  STORE last_col, X
  LOAD X, design + WINDOW_ROW
  STORE last_row, X
  TEXT window
  INT WINDOW_REDRAW
  RTS

draw_design: ; What is in the window
  LDI X, 0
@item:
  STORE item_index, X
  LOAD Y, items
  IFSAME X, Y, @grip
  CALL draw_item
  LOAD X, item_index
  LOAD Y, chosen
  IFSAME X, Y, @chosen
@next:
  LOAD X, item_index
  ADI X, 1
  GOTO @item
@chosen:
  CALL item_box
  INT DRAW_INVERT
  GOTO @next
@grip: ; Its corner is for changing the size
  LOAD X, design + WINDOW_WIDTH
  SUI X, 2
  STORE box_col, X
  LOAD X, design + WINDOW_HEIGHT
  SUI X, TITLE_HEIGHT + 9
  STORE box_row, X
  PUT box_w, 1
  PUT box_h, 7
  LDI X, FILL_GREY
  INT DRAW_FILL
  RTS

draw_item: ; Item X, as the system does
  CALL item_box
  LOAD X, item + ITEM_TYPE
  IFEQ X, CONTROL_BUTTON, @button
  LOAD X, item + ITEM_COL
  LOAD Y, item + ITEM_ROW
  INT SET_CURSOR
  LOAD X, item + ITEM_TYPE
  IFEQ X, CONTROL_LABEL, @text
  LDI X, CHAR_UNCHECKED
  INT DRAW_CHAR
  LDI X, ' '
  INT DRAW_CHAR
@text:
  TEXT item + ITEM_TEXT
  INT DRAW_TEXT
  RTS
@button:
  LDI X, FILL_WHITE
  INT DRAW_FILL
  LOAD X, item_index
  CALL item_box
  INT DRAW_FRAME
  CALL text_length
  LOAD Y, item + ITEM_WIDTH
  SUB Y, X
  SHR Y
  LOAD X, item + ITEM_COL
  ADD X, Y
  LOAD Y, item + ITEM_ROW
  ADI Y, 3
  INT SET_CURSOR
  GOTO @text

draw: ; The panel
  LOAD X, chosen
  IFEQ X, NONE, @window
  CALL load_item
  LOAD X, item + ITEM_TYPE
  SHL X
  GET Y, type_names, X
  ADI X, 1
  GET Z, type_names, X
  PSH Y
  PSH Z
  LDI X, 1
  LDI Y, 3
  INT SET_CURSOR
  POP Z
  POP Y
  INT DRAW_TEXT
  TEXT item + ITEM_TEXT
  INT DRAW_TEXT
  LDI X, 1
  LDI Y, 14
  INT SET_CURSOR
  TEXT text_column
  LOAD X, item + ITEM_COL
  CALL draw_value
  TEXT text_row
  LOAD X, item + ITEM_ROW
  CALL draw_value
  LOAD X, item + ITEM_TYPE
  IFEQ X, CONTROL_BUTTON, @width
  GOTO @hint
@width:
  TEXT text_width
  LOAD X, item + ITEM_WIDTH
  CALL draw_value
@hint:
  WRITE 1, 25, text_hint
  RTS
@window:
  WRITE 1, 3, text_window
  TEXT design_name
  INT DRAW_TEXT
  LOAD X, design + WINDOW_FLAGS
  TEXT text_close
  IFNZ X, @flags
  TEXT text_no_close
@flags:
  INT DRAW_TEXT
  LDI X, 1
  LDI Y, 14
  INT SET_CURSOR
  TEXT text_column
  LOAD X, design + WINDOW_COL
  CALL draw_value
  TEXT text_row
  LOAD X, design + WINDOW_ROW
  CALL draw_value
  TEXT text_width
  LOAD X, design + WINDOW_WIDTH
  CALL draw_value
  TEXT text_height
  LOAD X, design + WINDOW_HEIGHT
  CALL draw_value
  LOAD X, has_draw
  IFEQ X, 0, @hint
  WRITE 1, 25, text_has_draw
  RTS

draw_value: ; Text Y:Z, then the number X
  PSH X
  INT DRAW_TEXT
  POP Z
  LDI Y, 0
  INT DRAW_NUMBER
  RTS

;------------------------------------ Files -----------------------------------

clear_block: ; A window with nothing in it
  LDI X, 0
  STORE items, X
  STORE entries, X
  STORE has_draw, X
  STORE block_ended, X
  STORE texts, X
  STORE menu_state, X
  PUT chosen, NONE
  PUT changed, 1
  LDI Z, 0
@name:
  GET X, text_new_name, Z
  SET design_name, Z, X
  ADI Z, 1
  IFNZ X, @name
  LDI Z, 0
@title:
  GET X, text_new_title, Z
  SET design_title, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @title
  LDI Z, 0
@window:
  GET X, new_design, Z
  STORE letter, X
  LOAD Y, is_open ; Closing it needs its old place
  IFEQ Y, 0, @put
  PSH Z
  TEXT design
  INT WINDOW_CLOSE
  PUT is_open, 0
  POP Z
@put:
  LOAD X, letter
  SET design, Z, X
  ADI Z, 1
  IFLT Z, WINDOW_BYTES, @window
  RTS

find_block:
  PUT line_place, 0
  TEXT text_start
  GOTO line_is

in_block:
  LDI X, 0
  STORE line_place, X
  LOAD Y, block_ended
  IFEQ Y, 0, @inside
  RTS
@inside:
  TEXT text_end
  CALL line_is
  IFEQ X, 0, @not_end
  LDI X, 1
  STORE block_ended, X
  RTS
@not_end:
  TEXT text_control
  CALL line_is
  IFNZ X, @control
  TEXT text_def
  CALL line_is
  IFNZ X, @entry
  TEXT text_menus
  CALL line_is
  IFNZ X, @menus
  PUT name_max, 32 ; A name, then WINDOW or a text
  TEXT scratch
  CALL line_name
  TEXT text_window_macro
  CALL line_is
  IFNZ X, @window
  TEXT text_text_macro
  CALL line_is
  IFNZ X, @text
  GOTO @yes

@window:
  LDI Z, 0
@name:
  GET X, scratch, Z
  SET design_name, Z, X
  ADI Z, 1
  IFLT Z, NAME_SIZE - 1, @name
  LDI X, 0
  SET design_name, Z, X
@number:
  STORE item_index, X
  CALL line_number
  LOAD Y, number + 1
  LOAD X, item_index
  SET design, X, Y
  ADI X, 1
  IFLT X, 4, @number
  TEXT scratch
  CALL line_name
  CALL line_comma
  LDI Y, 0
  LOAD X, scratch
  IFEQ X, '0', @no_close
  LDI Y, FLAG_CLOSE
@no_close:
  STORE design + WINDOW_FLAGS, Y
  TEXT scratch ; The name of the title
  CALL line_name
  CALL line_comma
  TEXT scratch
  CALL line_name
  LDI Y, 0
  LOAD X, scratch
  IFEQ X, '0', @no_draw
  LDI Y, 1
@no_draw:
  STORE has_draw, Y
  CALL window_inside
  GOTO @yes

@text: ; The first one is the title, the others belong to the controls
  PUT name_max, INPUT_LENGTH + 1
  LOAD X, texts
  IFEQ X, 0, @title
  SUI X, 1
  LOAD Y, items
  IFLESS X, Y, @its_text
  GOTO @yes
@its_text:
  CALL item_place
  LDI X, ITEM_TEXT
  CALL add2
  GOTO @string
@title:
  TEXT design_title
@string:
  CALL line_string
  INC texts
  GOTO @yes

@control:
  LOAD X, items
  IFEQ X, MAX_ITEMS, @yes
  CALL load_item
  PUT item + ITEM_TEXT, 0
  TEXT text_type_button
  LDI X, CONTROL_BUTTON
  CALL @type
  TEXT text_type_label
  LDI X, CONTROL_LABEL
  CALL @type
  TEXT text_type_checkbox
  LDI X, CONTROL_CHECKBOX
  CALL @type
  CALL line_number
  COPY item + ITEM_COL, number + 1
  CALL line_number
  COPY item + ITEM_ROW, number + 1
  CALL line_number
  COPY item + ITEM_WIDTH, number + 1
  CALL store_item
  INC items
  GOTO @yes
@type:
  STORE new_value, X
  CALL line_is
  IFEQ X, 0, @other_type
  COPY item + ITEM_TYPE, new_value
@other_type:
  RTS

@menus:
  PUT menu_state, 1
  GOTO @yes
@entry: ; menu_state 1: the name of a menu is next, 2: an item
  LOAD X, menu_state
  IFEQ X, 0, @yes
  LOAD X, entries
  IFEQ X, MAX_ENTRIES, @yes
  PUT name_max, LABEL_BYTES
  LOAD X, entries
  CALL entry_place
  LDI X, MENU_TEXT
  CALL add2
  CALL line_string
  IFEQ X, 0, @zero
  LOAD X, entries
  CALL entry_place
  LDI X, 2
  LOAD M, menu_state
  PSH M
  POP N
  SUB X, N
  LDR M, Y
  LDR N, Z
  STM X
  PUT menu_state, 2
  INC entries
  GOTO @yes
@zero: ; Two of them are the end
  LOAD X, menu_state
  SUI X, 1
  STORE menu_state, X
@yes:
  LDI X, 1
end_block:
  RTS

write_header:
  RTS

write_block:
  LOAD X, block_found
  IFNZ X, @start
  PUT block_found, 1
  CALL new_line
  LOAD2 block_start
  LDI X, 1
  CALL add2
  STORE2 block_start
  PUT2 new_lines, 0
@start:
  TEXT text_start
  CALL write_line
  CALL write_name
  TEXT text_window_macro
  CALL write_text
  LDI X, 0
@number:
  STORE item_index, X
  GET X, design, X
  CALL write_small
  CALL write_comma
  LOAD X, item_index
  ADI X, 1
  IFLT X, 4, @number
  TEXT text_flag
  LOAD X, design + WINDOW_FLAGS
  CALL @or_zero
  CALL write_comma
  CALL write_name
  TEXT text_title_name
  CALL write_text
  CALL write_comma
  TEXT text_draw_name
  LOAD X, has_draw
  CALL @or_zero
  CALL write_comma
  CALL write_name
  TEXT text_controls_name
  CALL write_text
  CALL new_line
  CALL write_name
  TEXT text_title_name
  CALL write_text
  TEXT text_text_macro
  CALL write_text
  TEXT design_title
  CALL write_string
  TEXT text_zero
  CALL write_line

  CALL write_name
  TEXT text_controls_name
  CALL write_text
  LDI X, ':'
  CALL write_byte
  CALL new_line
  LDI X, 0
@control:
  STORE item_index, X
  LOAD Y, items
  IFSAME X, Y, @controls_end
  CALL load_item
  TEXT text_control
  CALL write_indented
  LOAD X, item + ITEM_TYPE
  SHL X
  GET Y, type_words, X
  ADI X, 1
  GET Z, type_words, X
  CALL write_text
  LOAD X, item + ITEM_COL
  CALL write_small
  CALL write_comma
  LOAD X, item + ITEM_ROW
  CALL write_small
  CALL write_comma
  LOAD X, item + ITEM_WIDTH
  CALL write_small
  CALL write_comma
  CALL @text_name
  CALL new_line
  LOAD X, item_index
  ADI X, 1
  GOTO @control
@controls_end:
  TEXT text_control_end
  CALL write_line
  LDI X, 0
@text:
  STORE item_index, X
  LOAD Y, items
  IFSAME X, Y, @texts_end
  CALL load_item
  CALL @text_name
  TEXT text_text_macro
  CALL write_text
  TEXT item + ITEM_TEXT
  CALL write_string
  TEXT text_zero
  CALL write_line
  LOAD X, item_index
  ADI X, 1
  GOTO @text
@texts_end:

  LOAD X, entries
  IFEQ X, 0, @end
  TEXT text_menus
  CALL write_line
  LDI X, 0
@entry:
  STORE item_index, X
  LOAD Y, entries
  IFSAME X, Y, @entries_end
  CALL entry_place
  STOREW from
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @item
  LOAD X, item_index
  IFEQ X, 0, @name ; The first one has none before it
  TEXT text_last
  CALL write_line
  GOTO @name
@item:
  TEXT text_spaces
  CALL write_text
@name:
  TEXT text_def
  CALL write_indented
  LOADW from
  LDI X, MENU_TEXT
  CALL add2
  CALL write_string
  TEXT text_zero
  CALL write_line
  LOAD X, item_index
  ADI X, 1
  GOTO @entry
@entries_end:
  TEXT text_last
  CALL write_line
  TEXT text_last
  CALL write_line
@end:
  TEXT text_end
  GOTO write_line

@or_zero: ; The text Y:Z, or 0 if X is 0
  IFNZ X, write_text
  GOTO write_small
@text_name:
  CALL write_name
  TEXT text_text_name
  CALL write_text
  LOAD X, item_index
  ADI X, 1
  GOTO write_small

write_name:
  TEXT design_name
  GOTO write_text
write_line:
  CALL write_text
  GOTO new_line
write_indented:
  LDI X, ' '
  CALL write_byte
  CALL write_byte
  GOTO write_text

.INC "splice.asm"
.INC "../Apps/filemenu.asm"
.INC "../Apps/filedata.asm"
.INC "../Office08/stream.asm"
.INC "../Office08/words.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 0, 152, 40, 48, FLAG_CLOSE, text_new, draw, 0

menu_window: WINDOW 6, 22, 28, 166, FLAG_CLOSE, title_menus, draw_menus, menu_controls
menu_controls:
  CONTROL CONTROL_BUTTON, 1, 119, 7, text_add_menu
  CONTROL CONTROL_BUTTON, 9, 119, 7, text_add_item
  CONTROL CONTROL_BUTTON, 17, 119, 8, text_change
  CONTROL CONTROL_BUTTON, 1, 128 + 7, 8, text_delete
  CONTROL CONTROL_BUTTON, 17, 128 + 7, 8, text_ok
  .DEF CONTROL_END

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save  ^S", 0, "Save as...", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF "Add", 0, "Button", 0, "Text", 0, "Checkbox", 0, 0
  .DEF "Change", 0, "Text...   Enter", 0, "Delete      Del", 0, "-", 0
  .DEF "Window name...", 0, "Close box", 0, "Draw routine", 0, 0
  .DEF "Menus", 0, "Change...", 0, 0
  .DEF 0

text_new:      .DEF "Windows", 0
title_menus:   .DEF "Menus", 0
text_add_menu: .DEF "Menu", 0
text_add_item: .DEF "Item", 0
text_change:   .DEF "Text", 0
text_delete:   .DEF "Delete", 0
text_ok:       .DEF "OK", 0
text_text:     .DEF "Text:", 0
text_name:     .DEF "Name in the source:", 0
text_menu:     .DEF "Text (- is a line):", 0
text_full:     .DEF "There are too many controls.", 0
text_save_as:  .DEF "Save as:", 0
text_discard:  .DEF "The changes are not saved.\nContinue without them?", 0
name_temporary: .DEF "Studio new file", 0

text_button:   .DEF "Button", 0
text_label:    .DEF "Text", 0
  .RES 2
text_checkbox: .DEF "Checkbox", 0
type_names:
  .DEF 0, 0
  WORD type_label
  WORD type_button
  WORD type_checkbox
type_label:    .DEF "Text: ", 0
type_button:   .DEF "Button: ", 0
type_checkbox: .DEF "Checkbox: ", 0
text_column:   .DEF "Col ", 0
text_row:      .DEF "  Row ", 0
text_width:    .DEF "  Width ", 0
text_height:   .DEF "  Height ", 0
text_window:   .DEF "Window: ", 0
text_close:    .DEF ", close box", 0
text_no_close: .DEF ", no close box", 0
text_has_draw: .DEF "The routine draw is called.", 0
text_hint:     .DEF "Arrows move, with Shift: size", 0

text_start:   .DEF "; Made with Windows, change it there:", 0
text_end:     .DEF "; End of Windows", 0
text_window_macro: .DEF ": WINDOW ", 0
text_text_macro: .DEF ": .DEF ", 0
text_control: .DEF "CONTROL ", 0
text_def:     .DEF ".DEF ", 0
text_menus:   .DEF "menus:", 0
text_flag:    .DEF "FLAG_CLOSE", 0
text_draw_name: .DEF "draw", 0
text_title_name: .DEF "_title", 0
text_controls_name: .DEF "_controls", 0
text_text_name: .DEF "_text_", 0
text_zero:    .DEF ", 0", 0
text_control_end: .DEF "  .DEF CONTROL_END", 0
text_last:    .DEF "  .DEF 0", 0
text_spaces:  .DEF "  ", 0
type_words:
  .DEF 0, 0
  WORD text_type_label
  WORD text_type_button
  WORD text_type_checkbox
text_type_label:    .DEF "CONTROL_LABEL, ", 0
text_type_button:   .DEF "CONTROL_BUTTON, ", 0
text_type_checkbox: .DEF "CONTROL_CHECKBOX, ", 0

text_new_name:  .DEF "window", 0
text_new_title: .DEF "Window", 0
  .RES INPUT_LENGTH - 6
new_design: WINDOW 8, 40, 24, 90, FLAG_CLOSE, design_title, draw_design, 0

;------------------------------------ Data ------------------------------------

design:       .RES WINDOW_BYTES
design_name:  .RES NAME_SIZE
design_title: .RES INPUT_LENGTH + 1

is_open:   .RES 1 ; The design
changed:   .RES 1 ; It has to be opened again
last_col:  .RES 1
last_row:  .RES 1
has_draw:  .RES 1
items:     .RES 1
chosen:    .RES 1 ; Item, or NONE
entries:   .RES 1
entry:     .RES 1
menu_top:  .RES 1
new_level: .RES 1
axis:      .RES 1
step:      .RES 1
sizing:    .RES 1
new_value: .RES 1
new_col:   .RES 1
old_col:   .RES 1
old_row:   .RES 1
hit_col:   .RES 1
hit_row:   .RES 1
index:     .RES 1
item_index: .RES 1
letter:    .RES 1
texts:     .RES 1
menu_state: .RES 1
block_ended: .RES 1
scratch:   .RES 32
item:      .RES ITEM_BYTES
item_list: .RES MAX_ITEMS * ITEM_BYTES
entry_list: .RES (MAX_ENTRIES + 1) * MENU_BYTES

pages:
  .ORG ((pages + $FF) >> 8) * $100
source:    .RES 512
text_line: .RES 256
memory_end:
  .RES line_bits - memory_end ; An error here means that it is too long
