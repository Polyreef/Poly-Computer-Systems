; Files - The file manager of Desk08
;
; Every drive can have a window with one of its folders. When an app that was
; started here ends, the desktop starts this again.

.INC "../Desk08/desk08.asm"

; Each drive has a page for its window
panes = $7800
PANE_WINDOW   = 0   ; See WINDOW
PANE_OPEN     = 12
PANE_COUNT    = 13  ; Number of the entries
PANE_TOP      = 14  ; First visible entry
PANE_SELECTED = 15  ; NONE if it is empty
PANE_TITLE    = 16  ; "A: ", then a name
PANE_PATH     = 40  ; Names of the folders with 0 after each, then 0

PATH_BYTES  = 167 ; One more would not fit into desktop_state
DRIVES      = 3
MAX_ENTRIES = 96
NONE        = $FF

block = $7400 ; 1K
lists = $7C00 ; 3K for each drive, 32 bytes for an entry like on the disk

; Copying a folder uses the memory of the lists, they are loaded again after it
COPY_START     = lists
BUFFER_SECTORS = 2

ROWS       = 10 ; Visible entries
ROW_HEIGHT = 10
LIST_ROW   = 3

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

  APP 0, APP_NO_FILES
  .DEF $00, $00, $00
  .DEF $3F, $C0, $00
  .DEF $40, $20, $00
  .DEF $40, $1F, $FC
  .DEF $40, $00, $02
  .DEF $7F, $FF, $FA
  .DEF $40, $00, $06
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $7F, $FF, $FE
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  APP_BEGIN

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

  ; The folder that was open before an app was started, or a drive that was
  ; opened on the desktop
  LOAD X, shell_files
  IFEQ X, 0, @home
  LOAD X, desktop_state
  IFEQ X, 0, @home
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
  CALL show_pane
  INT WINDOW_TOP
  IFNZ X, loop
@home:
  LOAD X, dos_home
  CALL open_drive
  INT WINDOW_TOP
  IFEQ X, 0, quit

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
  GOTO loop

;----------------------------------- Events -----------------------------------

close:
  LDI X, 0
  SET PANE_OPEN, X
  LOAD Y, pane
  LDI Z, 0
  INT WINDOW_CLOSE
  INT WINDOW_TOP
  IFNZ X, loop

quit: ; The desktop is next
  PUT shell_files, 0
  RTS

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
  IFNZ Y, @routine
  IFEQ Z, 2, quit
@routine:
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
  SHL X ; * 12
  SHL X
  LDR Y, X
  SHL X
  ADD X, Y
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
  LDI X, CHAR_OFFICE - CHAR_FILE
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
  GOTO @document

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
  LOAD2 entry
  INT FILE_OPEN
  IFNZ X, error_message
  CALL read_header
  IFEQ X, FILE_ERROR, error_message
  LOAD2 block
  IFEQ Z, '8', @maybe
  GOTO @unknown
@maybe:
  IFEQ Y, 'P', run_dos
  IFEQ Y, 'D', @app
@unknown:
  TEXT text_not_app
  GOTO message
@app:
  LOAD X, SYS_BANKS
  LOAD Y, block + APP_BANKS
  POINT @no_memory
  JLR X, Y
  PUT document, 0
  CALL save_state
  LOAD2 entry
  GOTO start_program
@no_memory:
  TEXT text_no_memory
  GOTO message

@document: ; The app for it is one of those that are installed
  TEXT document
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  CALL find_app
  IFNZ X, @no_app
  CALL save_state
  TEXT input_text
  GOTO start_program
@no_app:
  PUT document, 0
  TEXT text_no_program
  GOTO message

; Reads the first sector of the open file, X = FILE_...
read_header:
  PUT block, 0
  PUT IO_ADDR_H, block >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  RTS

; Finds the app that opens files with the type entry_type: input_text is its
; name, and its folder is selected. X is not 0 if there is none.
find_app:
  LDI X, 0
@next:
  STORE index, X
  INT DOS_HOME
  TEXT name_apps
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD X, index ; Files are opened between them, so it starts again
  STORE skipped, X
  INT FOLDER_FIRST
@skip:
  IFNZ X, @end
  LOAD X, skipped
  IFEQ X, 0, @check
  SUI X, 1
  STORE skipped, X
  INT FOLDER_NEXT
  GOTO @skip
@check:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_PROGRAM, @program
@no:
  LOAD X, index
  ADI X, 1
  IFNZ X, @next
  LDI X, FILE_NOT_FOUND
@end:
  RTS
@program:
  TEXT input_text
  STORE2 copy_to
  TEXT FILE_ENTRY
  LDI X, NAME_BYTES
  CALL copy
  TEXT input_text
  INT FILE_OPEN
  IFNZ X, @end
  CALL read_header
  IFNZ X, @no
  LOAD2 block
  IFEQ Y, 'D', @app
  GOTO @no
@app:
  LOAD X, block + APP_TYPE
  LOAD Y, entry_type
  EOR X, Y
  IFNZ X, @no
  RTS

; Runs the program at entry in DOS. A batch file does it, and starts Desk08
; again after that.
run_dos:
  ; The folder becomes the current one: "Folder\Folder"
  LOAD X, pane
  SUI X, panes >> 8
  STORE index, X
  TEXT dos_paths
@multiply:
  IFEQ X, 0, @address
  ADI Z, DOS_PATH_BYTES
  IFLT Z, DOS_PATH_BYTES, @carry
@page:
  SUI X, 1
  GOTO @multiply
@carry:
  ADI Y, 1
  GOTO @page
@address:
  STORE2 copy_to
  CALL path_end ; Without the last 0
  IFLT Z, PANE_PATH + DOS_PATH_BYTES, @fits
  TEXT text_too_deep
  GOTO message
@fits:
  STORE path_last, Z
  LDI Y, PANE_PATH
@character:
  STORE skipped, Y
  LOAD M, pane
  LDR N, Y
  LDM X
  IFNZ X, @store
  ADI Y, 1
  LOAD Z, path_last
  POINT @separator
  JLR Y, Z
  GOTO @store
@separator:
  LDI X, '\\'
@store:
  PSH X
  LOAD2 copy_to
  LDR M, Y
  LDR N, Z
  STM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  STORE2 copy_to
  POP X
  LOAD Y, skipped
  ADI Y, 1
  IFNZ X, @character

  TEXT batch_name
  STORE2 copy_to
  LOAD2 entry
  LDI X, NAME_BYTES
  CALL copy
  TEXT batch_name
  CALL text_end
  IFNZ Z, @low ; The place of its 0
  SUI Y, 1
@low:
  SUI Z, 1
  STORE2 copy_to
  TEXT batch_end
  LDI X, batch_last - batch_end
  CALL copy
  LOAD X, dos_home
  ADI X, 'A'
  STORE batch_drive, X
  TEXT batch_restart
  LDI X, batch_restart_end - batch_restart
  CALL copy
  INT DOS_HOME
  TEXT name_system
  INT FOLDER_OPEN
  IFNZ X, error_message
  TEXT name_run
  INT FILE_DELETE
  LDI X, TYPE_TEXT
  TEXT name_run
  INT FILE_CREATE
  IFNZ X, error_message
  PUT IO_ADDR_H, batch >> 8
  PUT IO_ADDR_L, batch & $FF
  LOAD Z, copy_to + 1 ; It is shorter than a page
  LDI X, batch & $FF
  SUB Z, X
  LDI Y, 0
  INT FILE_WRITE
  PSH X
  INT FILE_CLOSE
  POP Y
  IOR X, Y
  IFNZ X, error_message

  LOAD X, index
  STORE dos_drive, X
  LOAD X, dos_home
  ADI X, 1
  STORE dos_batch, X
  LDI X, 0
  STORE dos_line, X
  STORE dos_line + 1, X
  TEXT dos_batch_path
  STORE2 copy_to
  TEXT batch_folder
  LDI X, batch_folder_end - batch_folder
  CALL copy
  TEXT dos_batch_path + DOS_PATH_BYTES
  STORE2 copy_to
  TEXT name_run
  LDI X, 4
  CALL copy
  INT DOS_EXIT

; Starts the app with the name at Y:Z
start_program:
  INT RUN
  STORE result, X ; Only if it was not possible
  PUT shell_files, 0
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
  PUT shell_files, 1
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

paste_entry:
  LOAD X, clip_drive
  IFEQ X, 0, @nothing
  LOAD X, pane
  IFEQ X, 0, @nothing
  LOAD X, clip_type
  IFEQ X, TYPE_FOLDER, paste_folder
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
  PUT IO_ADDR_H, block >> 8
  PUT IO_ADDR_L, 0
  RTS

; Copies the folder with everything in it
paste_folder:
  CALL is_inside
  IFNZ X, @inside
  CALL select_folder
  IFNZ X, error_message
  TEXT clip_name
  INT FILE_OPEN
  IFEQ X, FILE_NOT_FOUND, @free
  IFEQ X, FILE_ERROR, error_message
  LDI X, FILE_EXISTS
  GOTO error_message
@inside:
  TEXT text_inside
  GOTO message
@free:
  TEXT text_copying
  CALL progress
  TEXT clip_name
  CALL copy_folder

; X = FILE_... The lists were overwritten, they are loaded before anything is
; drawn.
finish:
  STORE kept_result, X
  LOAD X, pane
  STORE kept_pane, X
  LDI X, 0
@pane:
  STORE index, X
  CALL select_pane
  GET X, PANE_OPEN
  IFEQ X, 0, @next
  CALL load_pane
  IFEQ X, 0, @next
  LDI X, 0
  SET PANE_COUNT, X
@next:
  LOAD X, index
  ADI X, 1
  IFLT X, DRIVES, @pane
  LOAD X, kept_pane
  SUI X, panes >> 8
  CALL select_pane
  LDI Y, 0
@redraw: ; Every window that can be under the last one
  STORE index, Y
  ADI Y, panes >> 8
  LDI Z, PANE_OPEN
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @closed
  LDI Z, 0
  INT WINDOW_REDRAW
@closed:
  LOAD Y, index
  ADI Y, 1
  IFLT Y, DRIVES, @redraw
  TEXT progress_window
  INT WINDOW_CLOSE
  LOAD X, kept_result
  IFNZ X, error_message
  RTS

; Shows the window with the title at Y:Z
progress:
  STORE2 progress_window + WINDOW_TITLE
  TEXT progress_window
  INT WINDOW_OPEN
  RTS

; X is not 0 if the open folder is in the copied one
is_inside:
  LOAD X, clip_drive
  SUI X, 1
  ADI X, panes >> 8
  LOAD Y, pane
  EOR X, Y
  IFNZ X, @no
  LDI Z, 0
@path: ; The path until its last 0
  POINT clip_path
  LDR O, Z
  LDM X
  LDI O, 0
  IFEQ X, 0, @name
@part:
  POINT clip_path
  LDR O, Z
  LDM X
  LDI O, 0
  CALL @compare
  IFNZ Y, @no
  ADI Z, 1
  IFNZ X, @part
  GOTO @path
@name:
  LDI Y, 0
@letter:
  STORE skipped, Y
  POINT clip_name
  LDR O, Y
  LDM X
  LDI O, 0
  CALL @compare
  IFNZ Y, @no
  LOAD Y, skipped
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @letter
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS
@compare: ; Y = X ^ byte Z of the path of the pane
  PSH Z
  ADI Z, PANE_PATH
  LOAD M, pane
  LDR N, Z
  LDM Y
  EOR Y, X
  POP Z
  RTS

; For copying.asm and deltree.asm
open_source:
  LOAD X, clip_drive
  SUI X, 1
  TEXT clip_path
  GOTO select_path

open_target:
open_base:
  GOTO select_folder

wanted_file:
  LDI X, 1
  RTS

show_file:
  LOAD2 item
  GOTO show_name
show_deleted:
  TEXT tree_name
show_name:
  PSH Y
  PSH Z
  INT DRAW_BEGIN
  BOX 1, 8, 24, 10
  LDI X, FILL_WHITE
  INT DRAW_FILL
  LDI X, 2
  LDI Y, 9
  INT SET_CURSOR
  POP Z
  POP Y
  INT DRAW_TEXT
  INT DRAW_END
show_progress:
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
  LOAD X, entry_type
  IFEQ X, TYPE_FOLDER, @folder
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
@folder:
  TEXT text_delete_folder
  LDI X, 1
  INT ASK
  IFEQ X, 0, @end
  TEXT text_deleting
  CALL progress
  TEXT text_delete_name
  CALL delete_tree
  GOTO finish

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
  .DEF "Files", 0, "About...", 0, "-", 0, "Quit", 0, 0
  .DEF "File", 0, "Open", 0, "Copy", 0, "Paste", 0, "-", 0, "New folder...", 0
  .DEF "Rename...", 0, "Delete...", 0, 0
  .DEF "Disk", 0, "Drive A", 0, "Drive B", 0, "Drive C", 0, "-", 0
  .DEF "Free space", 0, 0
  .DEF 0

menu_routines: ; 8 for each menu
  WORD about
  .RES 14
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

text_about: .DEF "Files\nThe file manager of Desk08", 0
text_empty: .DEF "Empty", 0
text_select: .DEF "Open a drive and\nselect a file first.", 0
text_no_program: .DEF "There is no app for this\nfile. Is it installed?", 0
text_not_app: .DEF "This program is not for\nthis computer.", 0
text_no_memory: .DEF "Not enough memory, this app\nneeds a model 2.", 0
name_apps: .DEF "Apps", 0
name_system: .DEF "System", 0
name_run: .DEF "Run", 0
text_too_deep: .DEF "There are too many folders\ninside each other.", 0
text_inside: .DEF "A folder cannot be copied\ninto itself.", 0
text_copying: .DEF "Copying", 0
text_deleting: .DEF "Deleting", 0
text_no_copy: .DEF "Copy a file first, then\nopen the folder for it.", 0
text_new_name: .DEF "This name is already used.\nName of the copy:", 0
text_new_folder: .DEF "Name of the new folder:", 0
text_new_name_of: .DEF "New name:", 0
text_delete_folder: .DEF "Everything in it will be\ndeleted too.\n"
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

progress_window:
  WINDOW 7, 80, 26, 40, 0, 0, 0, 0

; This becomes the batch file, less than 256 bytes
batch: .DEF "@\".\\"
batch_name: .RES NAME_BYTES + 40
batch_end: .DEF "\"\n@PAUSE\n"
batch_last:
batch_restart: .DEF "@"
batch_drive: .DEF "C:\\DESK08\\DESK08\n"
batch_restart_end:
batch_folder: .DEF "Desk08\\System", 0
batch_folder_end:

;------------------------------------ Data ------------------------------------

pane:         .RES 1 ; Page of the selected pane, 0 if there is none
list:         .RES 1 ; Page of its entries
event:        .RES 3
index:        .RES 1
line:         .RES 1
result:       .RES 1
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
skipped:      .RES 1
path_last:    .RES 1
kept_result:  .RES 1
kept_pane:    .RES 1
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

.INC "../DOS08/copying.asm"
.INC "../Common08/deltree.asm"

program_end:
  .RES block - program_end ; An error here means that the program is too long
