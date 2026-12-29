; Desktop - The desktop and file manager of Desk08
;
; Every drive can have a window with one of its folders. The system starts this
; program first, and again when another program ends.

.INC "../Desk08/desk08.asm"

; Each drive has a page for its window
panes = $6800
PANE_WINDOW   = 0   ; See WINDOW
PANE_OPEN     = 12
PANE_COUNT    = 13  ; Number of the entries
PANE_TOP      = 14  ; First visible entry
PANE_SELECTED = 15  ; NONE if it is empty
PANE_TITLE    = 16  ; "A: ", then a name
PANE_PATH     = 40  ; Names of the folders with 0 after each, then 0

PATH_BYTES  = 167 ; One more would not fit into desktop_state
DRIVES      = 3
MAX_ENTRIES = 128
NONE        = $FF

copy_buffer = $6C00 ; 1K
lists       = $7000 ; 4K for each drive, 32 bytes for an entry like on the disk

ROWS       = 10 ; Visible entries
ROW_HEIGHT = 10
LIST_ROW   = 3
ICON_COL   = 36
ICON_ROW   = 20
ICON_STEP  = 40
PICTURE_HEIGHT = 20

; reg = field of the selected pane
.MAC GET reg, field
  LOAD M, pane
  LDI N, field
  LDM reg
.CAM

; field of the selected pane = reg
.MAC SET field, reg
  LOAD M, pane
  LDI N, field
  STM reg
.CAM

.ORG APP_START

  LDI X, 0
@pane: ; Prepares the windows
  STORE index, X
  CALL select_pane
  LDI Z, 0
@byte:
  POINT window_model
  LDR O, Z
  LDM X
  LDI O, 0
  LOAD M, pane
  LDR N, Z
  STM X
  ADI Z, 1
  IFLT Z, PANE_PATH + 1, @byte
  LOAD Y, index ; Windows are a bit further from each other
  LDR X, Y
  SHL X
  SET WINDOW_COL, X
  LDR X, Y
  SHL X
  SHL X
  SHL X
  SHL X
  ADI X, 20
  SET WINDOW_ROW, X
  LOAD X, pane
  SET WINDOW_TITLE, X
  LDI X, PANE_TITLE
  SET WINDOW_TITLE + 1, X
  LDR X, Y
  ADI X, 'A'
  SET PANE_TITLE, X
  LDR Z, Y ; Each one has its own drawing routine
  SHL Z
  POINT draw_routines
  LDR O, Z
  LDM X
  ADI O, 1
  LDM Y
  LDI O, 0
  SET WINDOW_DRAW, X
  SET WINDOW_DRAW + 1, Y
  LOAD X, index
  ADI X, 1
  IFLT X, DRIVES, @pane
  PUT pane, 0
  STORE clip_drive, X ; Nothing is copied
  STORE click_index, X

  TEXT menus
  INT SET_MENUS
  TEXT draw_desktop
  INT SET_DESKTOP

  ; The folder that was open before a program was started
  LOAD X, desktop_state
  IFEQ X, 0, loop
  SUI X, 1
  CALL select_pane
  LDI Z, 0
@path:
  POINT desktop_state + 1
  LDR O, Z
  LDM X
  LDI O, 0
  LDR Y, Z
  ADI Y, PANE_PATH
  LOAD M, pane
  LDR N, Y
  STM X
  ADI Z, 1
  IFLT Z, PATH_BYTES, @path
  PUT desktop_state, 0
  CALL show_pane

loop:
  INT WAIT_EVENT
  STORE event, X
  STORE event + 1, Y
  STORE event + 2, Z
  INT WINDOW_TOP
  IFEQ X, 0, @no_window
  LDR X, Y
  SUI X, panes >> 8
  CALL select_pane
  GOTO @event
@no_window:
  STORE pane, X
@event:
  LOAD X, event
  LOAD Y, event + 1
  LOAD Z, event + 2
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, close
  IFEQ X, EVENT_DESKTOP, icon
  GOTO loop

;----------------------------------- Events -----------------------------------

close:
  LDI X, 0
  SET PANE_OPEN, X
  LOAD Y, pane
  LDI Z, 0
  INT WINDOW_CLOSE
  GOTO loop

icon: ; Column Y, row Z of the desktop
  IFLT Y, ICON_COL, loop
  IFLT Z, ICON_ROW, loop
  SUI Z, ICON_ROW
  LDI X, 0
@next:
  IFLT Z, ICON_STEP, @found
  SUI Z, ICON_STEP
  ADI X, 1
  GOTO @next
@found:
  IFLT X, DRIVES, @open
  GOTO loop
@open:
  CALL open_drive
  GOTO loop

click: ; Column Y, row Z of the top window
  IFEQ Y, 28, @arrow
  IFLT Z, LIST_ROW, loop
  SUI Z, LIST_ROW
  LDI X, 0
@next:
  IFLT Z, ROW_HEIGHT, @found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  GOTO @next
@found:
  IFLT X, ROWS, @row
  GOTO loop
@row:
  GET Y, PANE_TOP
  ADD X, Y
  GET Y, PANE_COUNT
  POINT @entry
  JLR X, Y
  GOTO loop

@entry: ; The second click soon after the first one opens it
  STORE index, X
  LOAD X, ticks
  LOAD Y, ticks_high
  LOAD Z, click_time + 1
  STORE click_time + 1, X
  STORE click_length, Y
  POINT @no_borrow
  JLR Z, X
  JER Z, X
  SUI Y, 1
@no_borrow:
  SUB X, Z
  LOAD Z, click_time
  SUB Y, Z
  LOAD Z, click_length
  STORE click_time, Z
  IFNZ Y, @single
  LOAD Y, double_click
  POINT @fast
  JLR X, Y
@single:
  LOAD X, index
  STORE click_index, X
  LOAD Y, pane
  STORE click_pane, Y
  CALL select
  GOTO loop
@fast:
  LOAD X, index
  LOAD Y, click_index
  EOR X, Y
  LOAD Y, pane
  LOAD Z, click_pane
  EOR Y, Z
  IOR X, Y
  IFNZ X, @single
  PUT click_index, NONE
  CALL open_entry
  GOTO loop

@arrow:
  IFLT Z, 50, page_up
  GOTO page_down

key: ; Y = key
  LOAD X, pane
  IFEQ X, 0, loop
  IFEQ Y, KEY_BACKSPACE, @back
  GET X, PANE_COUNT
  IFEQ X, 0, loop
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_LEFT, page_up
  IFEQ Y, KEY_PAGE_UP, page_up
  IFEQ Y, KEY_PAGE_DOWN, page_down
  IFEQ Y, KEY_RIGHT, page_down
  IFEQ Y, KEY_ENTER, @enter
  IFEQ Y, KEY_DELETE, @delete
  GOTO loop
@up:
  GET X, PANE_SELECTED
  IFEQ X, 0, loop
  SUI X, 1
@select:
  CALL select
  GOTO loop
@down:
  GET X, PANE_SELECTED
  ADI X, 1
  GET Y, PANE_COUNT
  POINT @select
  JLR X, Y
  GOTO loop
@enter:
  CALL open_entry
  GOTO loop
@delete:
  CALL delete_entry
  GOTO loop
@back:
  CALL folder_up
  GOTO loop

page_up:
  GET X, PANE_COUNT
  IFEQ X, 0, loop
  GET X, PANE_SELECTED
  IFLT X, ROWS, @first
  SUI X, ROWS
  CALL select
  GOTO loop
@first:
  LDI X, 0
  CALL select
  GOTO loop

page_down:
  GET Y, PANE_COUNT
  IFEQ Y, 0, loop
  GET X, PANE_SELECTED
  ADI X, ROWS
  POINT @select
  JLR X, Y
  LDR X, Y
  SUI X, 1
@select:
  CALL select
  GOTO loop

menu: ; Menu Y, item Z
  SHL Y
  SHL Y
  SHL Y
  ADD Y, Z
  SHL Y
  POINT menu_routines
  LDR O, Y
  LDM X
  ADI O, 1
  LDM Z
  LDI O, 0
  LDR M, X
  LDR N, Z
  JSR
  GOTO loop

about:
  TEXT text_about
  GOTO message

; Shows the text at Y:Z
message:
  LDI X, 0
  INT ASK
  RTS

open_a:
  LDI X, 0
  GOTO open_drive
open_b:
  LDI X, 1
  GOTO open_drive
open_c:
  LDI X, 2

; Opens the window of drive X, or brings it to the top
open_drive:
  CALL select_pane
  GET X, PANE_OPEN
  IFNZ X, show_pane
  LDI X, 0
  SET PANE_PATH, X

; Reads the folder and shows the window. If the disk was changed and the folder
; does not exist, the main folder is opened.
show_pane:
  CALL load_pane
  IFEQ X, 0, @loaded
  LDI X, 0
  SET PANE_PATH, X
  CALL load_pane
  IFEQ X, 0, @loaded
  GOTO error_message
@loaded:
  LOAD Y, pane
  LDI Z, 0
  INT WINDOW_CLOSE
  LDI X, 1
  SET PANE_OPEN, X
  LOAD Y, pane
  LDI Z, 0
  INT WINDOW_OPEN
  RTS

;------------------------------------ Panes -----------------------------------

; Selects the pane of drive X
select_pane:
  LDR Y, X
  ADI Y, panes >> 8
  STORE pane, Y
  SHL X
  SHL X
  SHL X
  SHL X
  ADI X, lists >> 8
  STORE list, X
  RTS

; Y:Z = entry X
entry_address:
  LDR Y, X
  SHR Y
  SHR Y
  SHR Y
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  LOAD X, list
  ADD Y, X
  RTS

; Y:Z = the selected entry, X = its type
selected_entry:
  GET X, PANE_SELECTED
  CALL entry_address
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  RTS

; The same, but only if it can be changed. X is NONE if there is no window, no
; entry, or it is "..".
usable_entry:
  LOAD X, pane
  IFEQ X, 0, @none
  GET X, PANE_COUNT
  IFEQ X, 0, @none
  CALL selected_entry
  STORE entry_type, X
  CALL is_back
  IFNZ X, @none
  LOAD X, entry_type
  RTS
@none:
  LDI X, NONE
  RTS

; X is not 0 if the name at Y:Z is ".."
is_back:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, '.', @second
  GOTO @no
@second:
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDM X
  LDI O, 0
  IFEQ X, '.', @third
  GOTO @no
@third:
  LDR M, Y
  LDR N, Z
  LDI O, 2
  LDM X
  LDI O, 0
  IFEQ X, 0, @yes
@no:
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS

; Selects the folder of the pane on the disk, X = FILE_...
select_folder:
  LOAD Y, pane
  LDI Z, PANE_PATH
  LDR X, Y
  SUI X, panes >> 8

; Selects the folder of drive X with the path at Y:Z
select_path:
  STORE2 path_from
  INT FILE_MOUNT
@next:
  IFNZ X, @end
  LOAD2 path_from
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  INT FOLDER_OPEN
  STORE result, X
  LOAD2 path_from
  CALL text_end
  STORE2 path_from
  LOAD X, result
  GOTO @next
@end:
  RTS

; Y:Z = the address after the text at Y:Z
text_end:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFNZ X, text_end
  RTS

; Reads the names of the folder, X = FILE_...
load_pane:
  CALL select_folder
  IFNZ X, @end
  LDI X, 0
  SET PANE_COUNT, X
  SET PANE_TOP, X
  SET PANE_SELECTED, X
  INT FOLDER_FIRST
@next:
  IFEQ X, FILE_END, @complete
  IFNZ X, @end
  GET X, PANE_COUNT
  IFEQ X, MAX_ENTRIES, @complete
  CALL entry_address
  STORE2 copy_to
  TEXT FILE_ENTRY
  LDI X, ENTRY_BYTES
  CALL copy
  GET X, PANE_COUNT
  ADI X, 1
  SET PANE_COUNT, X
  INT FOLDER_NEXT
  GOTO @next
@complete:
  CALL make_title
  LDI X, 0
@end:
  RTS

; Reads the folder of an open window again, the selection stays at the same
; place
reload_pane:
  GET X, PANE_SELECTED
  STORE old_selected, X
  GET X, PANE_TOP
  STORE old_top, X
  CALL load_pane
  IFNZ X, error_message
  GET Y, PANE_COUNT
  IFEQ Y, 0, redraw_pane
  LOAD X, old_selected
  POINT @possible
  JLR X, Y
  LDR X, Y
  SUI X, 1
@possible:
  SET PANE_SELECTED, X
  LOAD X, old_top
  SET PANE_TOP, X
  CALL make_visible
  GOTO redraw_pane

redraw_pane:
  LOAD Y, pane
  LDI Z, 0
  INT WINDOW_REDRAW
  RTS

; Copies X bytes from Y:Z to copy_to
copy:
  STORE copy_count, X
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  PSH Y
  PSH Z
  LOAD2 copy_to
  LDR M, Y
  LDR N, Z
  STM X
  ADI Z, 1
  IFNZ Z, @same_to
  ADI Y, 1
@same_to:
  STORE2 copy_to
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, @same_from
  ADI Y, 1
@same_from:
  LOAD X, copy_count
  SUI X, 1
  STORE copy_count, X
  IFNZ X, @next
  RTS

; The title is the last folder of the path, or "Main folder"
make_title:
  LOAD Y, pane
  STORE copy_to, Y
  PUT copy_to + 1, PANE_TITLE + 3
  CALL last_folder
  IFNZ X, @copy
  TEXT text_main
@copy:
  LDI X, NAME_BYTES
  GOTO copy

; Y:Z = last name of the path, X is 0 if the path is empty
last_folder:
  LDI X, 0
  STORE result, X
  LOAD Y, pane
  LDI Z, PANE_PATH
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  STORE result, Z
  CALL text_end
  GOTO @next
@end:
  LOAD Z, result
  LDR X, Z
  RTS

; Goes to the folder above
folder_up:
  CALL last_folder
  IFEQ X, 0, @end
  LDI X, 0
  LDR M, Y
  LDR N, Z
  STM X
  CALL load_pane
  IFNZ X, error_message
  GOTO redraw_pane
@end:
  RTS

; Selects entry X, the window scrolls if it is not visible
select:
  STORE new_selected, X
  GET Y, PANE_SELECTED
  POINT @same
  JER X, Y
  LDR X, Y ; The old one is not inverted any more
  CALL invert_entry
  LOAD X, new_selected
  SET PANE_SELECTED, X
  GET Y, PANE_TOP
  STORE old_top, Y
  CALL make_visible
  GET X, PANE_TOP
  LOAD Y, old_top
  POINT @not_scrolled
  JER X, Y
  GOTO draw_again
@not_scrolled:
  LOAD X, new_selected
  GOTO invert_entry
@same:
  RTS

; Changes PANE_TOP if the selected entry is not visible
make_visible:
  GET X, PANE_SELECTED
  GET Y, PANE_TOP
  POINT @up
  JLR X, Y
  LDR Z, X
  SUB Z, Y
  IFLT Z, ROWS, @end
  SUI X, ROWS - 1
@up:
  SET PANE_TOP, X
@end:
  RTS

;----------------------------------- Drawing ----------------------------------

; The desktop has to be drawn in the box. X is 1 if something was drawn.
draw_desktop:
  LOAD X, box_col
  LOAD Y, box_w
  ADD X, Y
  LDI Y, ICON_COL
  POINT @needed
  JLR Y, X
  LDI X, 0
  RTS
@needed:
  LDI X, 0
@next:
  STORE icon_index, X
  LDI Y, ICON_ROW
@multiply:
  IFEQ X, 0, @row
  ADI Y, ICON_STEP
  SUI X, 1
  GOTO @multiply
@row:
  STORE icon_place, Y
  PUT box_col, ICON_COL
  STORE box_row, Y
  PUT box_w, 3
  PUT box_h, PICTURE_HEIGHT
  LOAD X, icon_index
  IFEQ X, 2, @hard_drive
  TEXT picture_floppy
  GOTO @picture
@hard_drive:
  TEXT picture_hard
@picture:
  INT DRAW_PICTURE
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  LDI X, ICON_COL + 1
  LOAD Y, icon_place
  ADI Y, PICTURE_HEIGHT + 2
  INT SET_CURSOR
  LOAD X, icon_index
  ADI X, 'A'
  INT DRAW_CHAR
  LOAD X, icon_index
  ADI X, 1
  IFLT X, DRIVES, @next
  LDI X, 1
  RTS

draw_routines:
  WORD draw_a
  WORD draw_b
  WORD draw_c

draw_a:
  LDI X, 0
  GOTO draw_pane
draw_b:
  LDI X, 1
  GOTO draw_pane
draw_c:
  LDI X, 2

; Draws the inside of the window of drive X, another one can be selected
draw_pane:
  LOAD Y, pane
  PSH Y
  LOAD Y, list
  PSH Y
  CALL select_pane
  CALL draw_list
  POP Y
  STORE list, Y
  POP Y
  STORE pane, Y
  RTS

draw_again:
  BOX 1, LIST_ROW, 27, ROWS * ROW_HEIGHT
  LDI X, FILL_WHITE
  INT DRAW_FILL

draw_list:
  INT DRAW_BEGIN
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  LDI X, 28
  LDI Y, LIST_ROW
  INT SET_CURSOR
  LDI X, CHAR_UP
  INT DRAW_CHAR
  LDI X, 28
  LDI Y, LIST_ROW + ROWS * ROW_HEIGHT - 9
  INT SET_CURSOR
  LDI X, CHAR_DOWN
  INT DRAW_CHAR

  GET X, PANE_COUNT
  IFNZ X, @not_empty
  WRITE 2, LIST_ROW + 1, text_empty
  INT DRAW_END
  RTS
@not_empty:
  LDI X, 0
@next:
  STORE line, X
  GET Y, PANE_TOP
  ADD X, Y
  GET Y, PANE_COUNT
  POINT @draw
  JLR X, Y
  GOTO @end
@draw:
  CALL draw_entry
  LOAD X, line
  ADI X, 1
  IFLT X, ROWS, @next
@end:
  GET X, PANE_SELECTED
  CALL invert_entry
  INT DRAW_END
  RTS

; Y = row of the entry in line
line_row:
  LOAD X, line
  SHL X
  LDR Y, X
  SHL X
  SHL X
  ADD Y, X
  ADI Y, LIST_ROW
  RTS

; Draws entry X in line
draw_entry:
  CALL entry_address
  STORE2 drawn_entry
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  STORE drawn_type, X
  CALL line_row
  ADI Y, 1
  LDI X, 1
  INT SET_CURSOR
  LOAD2 drawn_entry
  CALL is_back
  IFNZ X, @back
  LOAD X, drawn_type
  IFLT X, 5, @known
  LDI X, 0
@known:
  ADI X, CHAR_FILE
  GOTO @icon
@back:
  LDI X, CHAR_BACK
@icon:
  INT DRAW_CHAR
  LDI X, ' '
  INT DRAW_CHAR
  LOAD2 drawn_entry
  INT DRAW_TEXT
  LOAD X, drawn_type
  IFEQ X, TYPE_FOLDER, @end

  ; The size in K, rounded up
  LOAD2 drawn_entry
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_SIZE
  LDM Y
  ADI O, 1
  LDM Z
  ADI O, 1
  LDM X
  LDI O, 0
  IFEQ X, 0, @even
  ADI Z, 1
  IFNZ Z, @even
  ADI Y, 1
@even: ; Y:Z is now in 256 bytes
  ADI Z, 3
  IFLT Z, 3, @carry
  GOTO @divide
@carry:
  ADI Y, 1
@divide:
  CALL half
  CALL half
  STORE2 drawn_size

  LDI X, 27 ; The numbers end in the same column
  IFNZ Y, @four_digits
  IFLT Z, 10, @1
  IFLT Z, 100, @2
  GOTO @3
@four_digits:
  IFLT Y, 3, @3
  IFLT Y, 4, @maybe_3
  IFLT Y, $27, @4
  SUI X, 1
@4:
  SUI X, 1
  GOTO @3
@maybe_3:
  IFLT Z, 232, @3 ; 3 * 256 + 232 = 1000
  GOTO @4
@3:
  SUI X, 1
@2:
  SUI X, 1
@1:
  SUI X, 1
  PSH X
  CALL line_row
  ADI Y, 1
  POP X
  INT SET_CURSOR
  LOAD2 drawn_size
  INT DRAW_NUMBER
  LDI X, 'K'
  INT DRAW_CHAR
@end:
  RTS

; Y:Z / 2
half:
  LDR X, Y
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHR Y
  SHR Z
  IOR Z, X
  RTS

; Inverts entry X if it is visible
invert_entry:
  GET Y, PANE_TOP
  POINT @end
  JLR X, Y
  SUB X, Y
  IFLT X, ROWS, @visible
@end:
  RTS
@visible:
  STORE line, X
  CALL line_row
  STORE box_row, Y
  PUT box_col, 1
  PUT box_w, 27
  PUT box_h, ROW_HEIGHT
  INT DRAW_INVERT
  RTS

;------------------------------------ Files -----------------------------------

; The message for result X
error_message:
  IFLT X, 9, @known
  LDI X, 1
@known:
  SHL X
  POINT error_texts
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  GOTO message

nothing_selected:
  TEXT text_select
  GOTO message

open_entry:
  LOAD X, pane
  IFEQ X, 0, nothing_selected
  GET X, PANE_COUNT
  IFEQ X, 0, nothing_selected
  CALL selected_entry
  STORE entry_type, X
  STORE2 entry
  CALL is_back
  IFNZ X, folder_up
  LOAD X, entry_type
  IFEQ X, TYPE_FOLDER, @folder
  IFEQ X, TYPE_PROGRAM, @program
  IFEQ X, TYPE_TEXT, @text
  IFEQ X, TYPE_PICTURE, @picture
  TEXT text_no_program
  GOTO message

@folder: ; Adds it to the path
  CALL path_end
  IFLT Z, PANE_PATH + PATH_BYTES - NAME_BYTES, @fits
  TEXT text_too_deep
  GOTO message
@fits:
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  CALL path_end ; Only 0 after the name
  CALL path_zero
  CALL load_pane
  IFEQ X, 0, redraw_pane
  PSH X
  CALL last_folder
  CALL path_zero
  POP X
  GOTO error_message

@program:
  CALL select_folder
  IFNZ X, error_message
  PUT document, 0
  CALL save_state
  LOAD2 entry
  GOTO start_program

@text: ; These programs are in the folder of Desk08
  TEXT name_editor
  GOTO @document
@picture:
  TEXT name_paint
@document:
  STORE2 opener
  TEXT document
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  INT DOS_HOME
  TEXT name_programs
  INT FOLDER_OPEN
  IFNZ X, @no_opener
  CALL save_state
  LOAD2 opener
  INT RUN
  PUT desktop_state, 0
@no_opener:
  TEXT text_no_opener
  GOTO message

quit:
  PUT desktop_state, 0
  INT DOS_EXIT

; Starts the program with the name at Y:Z
start_program:
  INT RUN
  STORE result, X ; Only if it was not possible
  PUT desktop_state, 0
  LOAD X, result
  GOTO error_message

; The folder will be opened again after the program, and the program can use it
save_state:
  LDI Z, 0
@path:
  LDR Y, Z
  ADI Y, PANE_PATH
  LOAD M, pane
  LDR N, Y
  LDM X
  POINT desktop_state + 1
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, PATH_BYTES, @path
  LOAD X, pane
  SUI X, (panes >> 8) - 1
  STORE desktop_state, X
  RTS

; Y:Z = the end of the path
path_end:
  LOAD Y, pane
  LDI Z, PANE_PATH
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  CALL text_end
  GOTO @next
@end:
  RTS

path_zero:
  LDI X, 0
  LDR M, Y
  LDR N, Z
  STM X
  RTS

; The entry is only remembered here
copy_entry:
  CALL usable_entry
  IFEQ X, NONE, nothing_selected
  IFEQ X, TYPE_FOLDER, @folder
  STORE clip_type, X
  STORE2 entry
  TEXT clip_name
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  TEXT clip_path
  STORE2 copy_to
  LOAD Y, pane
  LDI Z, PANE_PATH
  LDI X, PATH_BYTES
  CALL copy
  LOAD X, pane
  SUI X, (panes >> 8) - 1
  STORE clip_drive, X
  RTS
@folder:
  TEXT text_no_folders
  GOTO message

paste_entry:
  LOAD X, clip_drive
  IFEQ X, 0, @nothing
  LOAD X, pane
  IFEQ X, 0, @nothing
  TEXT input_text
  STORE2 copy_to
  TEXT clip_name
  LDI X, NAME_BYTES
  CALL copy
@again:
  LOAD X, clip_drive
  SUI X, 1
  TEXT clip_path
  CALL select_path
  IFNZ X, error_message
  TEXT clip_name
  INT FILE_OPEN
  IFNZ X, error_message
  LOAD X, FILE_SIZE
  STORE left, X
  LOAD X, FILE_SIZE + 1
  STORE left + 1, X
  LOAD X, FILE_SIZE + 2
  STORE left + 2, X
  INT FILE_SWAP
  CALL select_folder
  IFNZ X, error_message
  LOAD X, clip_type
  TEXT input_text
  INT FILE_CREATE
  IFEQ X, FILE_EXISTS, @exists
  IFNZ X, error_message

@part:
  LOAD X, left
  LOAD Y, left + 1
  LOAD Z, left + 2
  IOR X, Y
  IOR X, Z
  IFEQ X, 0, @complete
  INT FILE_SWAP
  CALL @buffer
  LDI X, 2
  INT FILE_READ
  STORE result, X
  INT FILE_SWAP
  LOAD X, result
  IFNZ X, @failed

  ; 1K, or the rest
  LOAD X, left
  LOAD Y, left + 1
  LOAD Z, left + 2
  IFNZ X, @whole
  IFLT Y, 4, @last
@whole:
  POINT @no_borrow
  LDI Z, 3
  JLR Z, Y
  SUI X, 1
@no_borrow:
  SUI Y, 4
  STORE left, X
  STORE left + 1, Y
  LDI Y, 4
  LDI Z, 0
  GOTO @write
@last:
  PUT left + 1, 0
  STORE left + 2, X
@write:
  PSH Y
  PSH Z
  CALL @buffer
  POP Z
  POP Y
  INT FILE_WRITE
  IFEQ X, 0, @part

@failed: ; Half of a file is not left on the disk
  PSH X
  INT FILE_CLOSE
  TEXT input_text
  INT FILE_DELETE
  CALL reload_pane
  POP X
  GOTO error_message

@complete:
  INT FILE_CLOSE
  IFNZ X, error_message
  GOTO reload_pane

@exists:
  TEXT text_new_name
  INT INPUT
  IFNZ X, @again
  RTS
@nothing:
  TEXT text_no_copy
  GOTO message
@buffer:
  PUT IO_ADDR_H, copy_buffer >> 8
  PUT IO_ADDR_L, 0
  RTS

new_folder:
  LOAD X, pane
  IFEQ X, 0, nothing_selected
  PUT input_text, 0
  TEXT text_new_folder
  INT INPUT
  IFEQ X, 0, @end
  CALL select_folder
  IFNZ X, error_message
  TEXT input_text
  INT FOLDER_CREATE
  IFNZ X, error_message
  GOTO reload_pane
@end:
  RTS

rename_entry:
  CALL usable_entry
  IFEQ X, NONE, nothing_selected
  STORE2 entry
  TEXT input_text
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  TEXT text_new_name_of
  INT INPUT
  IFEQ X, 0, @end
  CALL select_folder
  IFNZ X, error_message
  PUT FILE_NEW, input_text >> 8
  PUT FILE_NEW + 1, input_text & $FF
  LOAD2 entry
  INT FILE_RENAME
  IFNZ X, error_message
  GOTO reload_pane
@end:
  RTS

delete_entry:
  CALL usable_entry
  IFEQ X, NONE, nothing_selected
  STORE2 entry
  TEXT text_delete_name
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  TEXT text_delete
  LDI X, 1
  INT ASK
  IFEQ X, 0, @end
  CALL select_folder
  IFNZ X, error_message
  LOAD2 entry
  INT FILE_DELETE
  IFNZ X, error_message
  GOTO reload_pane
@end:
  RTS

free_space:
  LOAD X, pane
  IFEQ X, 0, nothing_selected
  CALL select_folder
  IFNZ X, error_message
  INT FILE_SPACE
  IFNZ X, error_message
  STORE2 size

  ; The number as text, the zeros at the start are left out
  LDI X, 0
  STORE place, X
  STORE started, X
  TEXT text_space_number
  STORE2 copy_to
@place:
  PUT digit, '0'
@subtract:
  LOAD X, place
  POINT places
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  LOAD X, size
  POINT @done
  JLR X, Y
  POINT @same_high
  JER X, Y
  GOTO @fits
@same_high:
  LOAD X, size + 1
  POINT @done
  JLR X, Z
@fits:
  LOAD X, size + 1
  POINT @no_borrow
  JLR Z, X
  JER Z, X
  ADI Y, 1
@no_borrow:
  SUB X, Z
  STORE size + 1, X
  LOAD X, size
  SUB X, Y
  STORE size, X
  LOAD X, digit
  ADI X, 1
  STORE digit, X
  STORE started, X
  GOTO @subtract
@done:
  LOAD X, place
  ADI X, 2
  STORE place, X
  LOAD Y, started
  IFNZ Y, @digit
  IFLT X, 10, @place
@digit:
  LOAD X, digit
  STORE started, X
  LOAD2 copy_to
  LDR M, Y
  LDR N, Z
  STM X
  LDI X, 1
  ADD Z, X
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  STORE2 copy_to
  LOAD X, place
  IFLT X, 10, @place
  TEXT text_space_end
  LDI X, text_space_last - text_space_end
  CALL copy
  TEXT text_space
  GOTO message

places:
  .DEF 10000 >> 8, 10000 & $FF, 1000 >> 8, 1000 & $FF, 0, 100, 0, 10, 0, 1

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "Desk08", 0, "About...", 0, "-", 0, "Quit to DOS", 0, 0
  .DEF "File", 0, "Open", 0, "Copy", 0, "Paste", 0, "-", 0, "New folder...", 0
  .DEF "Rename...", 0, "Delete...", 0, 0
  .DEF "Disk", 0, "Drive A", 0, "Drive B", 0, "Drive C", 0, "-", 0
  .DEF "Free space", 0, 0
  .DEF 0

menu_routines: ; 8 for each menu
  WORD about
  .RES 2
  WORD quit
  .RES 10
  WORD open_entry
  WORD copy_entry
  WORD paste_entry
  .RES 2 ; The line
  WORD new_folder
  WORD rename_entry
  WORD delete_entry
  .RES 2
  WORD open_a
  WORD open_b
  WORD open_c
  .RES 2
  WORD free_space

window_model:
  WINDOW 0, 0, 30, ROWS * ROW_HEIGHT + 18, FLAG_CLOSE, 0, 0, 0
  .DEF 0, 0, 0, 0
  .DEF "A: ", 0
  .RES 21

text_main: .DEF "Main folder", 0
  .RES NAME_BYTES - 12

text_about: .DEF "Desk08\nThe system of the Poly P08", 0
text_empty: .DEF "Empty", 0
text_select: .DEF "Open a drive and\nselect a file first.", 0
text_no_program: .DEF "There is no program\nfor this file yet.", 0
text_no_opener: .DEF "The program for this file is\nnot in the folder Desk08:\nPrograms/Editor or Paint", 0
name_programs: .DEF "Programs", 0
name_editor: .DEF "Editor", 0
name_paint: .DEF "Paint", 0
text_too_deep: .DEF "There are too many folders\ninside each other.", 0
text_no_folders: .DEF "Folders cannot be copied,\nonly the files in them.", 0
text_no_copy: .DEF "Copy a file first, then\nopen the folder for it.", 0
text_new_name: .DEF "This name is already used.\nName of the copy:", 0
text_new_folder: .DEF "Name of the new folder:", 0
text_new_name_of: .DEF "New name:", 0
text_delete: .DEF "Do you want to delete this?\n"
text_delete_name: .RES NAME_BYTES
text_space: .DEF "Free space on the disk:\n"
text_space_number: .RES 5 + 2
text_space_end: .DEF "K", 0
text_space_last:

error_texts:
  WORD text_error
  WORD text_error
  WORD text_not_found
  WORD text_exists
  WORD text_full
  WORD text_no_fs
  WORD text_bad_name
  WORD text_denied
  WORD text_not_empty
text_error: .DEF "There is no disk in the\ndrive, or it is damaged.", 0
text_not_found: .DEF "It is not on the disk\nany more.", 0
text_exists: .DEF "This name is already used.", 0
text_full: .DEF "The disk is full.", 0
text_no_fs: .DEF "This disk does not have\nfiles that Desk08 can use.", 0
text_bad_name: .DEF "This name cannot be used.", 0
text_denied: .DEF "This is not possible\nwith this file.", 0
text_not_empty: .DEF "The folder is not empty.", 0

picture_floppy:
  .DEF $00, $00, $00
  .DEF $3F, $FF, $FC
  .DEF $42, $00, $62
  .DEF $42, $00, $62
  .DEF $42, $00, $62
  .DEF $42, $00, $62
  .DEF $43, $FF, $C2
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $47, $FF, $E2
  .DEF $44, $00, $22
  .DEF $45, $FF, $A2
  .DEF $44, $00, $22
  .DEF $45, $FF, $A2
  .DEF $44, $00, $22
  .DEF $45, $F8, $22
  .DEF $44, $00, $22
  .DEF $7F, $FF, $FE
  .DEF $00, $00, $00
  .DEF $00, $00, $00

picture_hard:
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $0F, $FF, $F0
  .DEF $10, $00, $08
  .DEF $20, $00, $04
  .DEF $40, $00, $02
  .DEF $FF, $FF, $FF
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $9F, $FF, $81
  .DEF $80, $00, $19
  .DEF $9F, $FF, $99
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $FF, $FF, $FF
  .DEF $60, $00, $06
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00

;------------------------------------ Data ------------------------------------

pane:         .RES 1 ; Page of the selected pane, 0 if there is none
list:         .RES 1 ; Page of its entries
event:        .RES 3
index:        .RES 1
line:         .RES 1
result:       .RES 1
opener: .RES 2 ; Name of the program for a document
entry:        .RES 2
entry_type:   .RES 1
size:         .RES 2
path_from:    .RES 2
copy_to:      .RES 2
copy_count:   .RES 1
old_selected: .RES 1
new_selected: .RES 1
old_top:      .RES 1
drawn_entry:  .RES 2 ; Windows are drawn again after a question, so the drawing
drawn_type:   .RES 1 ; routines must not change the variables of the others
drawn_size:   .RES 2
icon_index:   .RES 1
icon_place:   .RES 1
click_time:   .RES 2
click_length: .RES 1
click_index:  .RES 1
click_pane:   .RES 1
left:         .RES 3 ; Bytes of the file that are not copied yet
place:        .RES 1
digit:        .RES 1
started:      .RES 1
clip_drive:   .RES 1 ; Drive of the copied file + 1, or 0
clip_type:    .RES 1
clip_name:    .RES NAME_BYTES
clip_path:    .RES PATH_BYTES
program_end: ; Must be before panes
