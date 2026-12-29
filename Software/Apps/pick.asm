; The window for opening a file, or for selecting the folder where a file is
; saved. filemenu.asm includes this, see there.

PICK_ROWS   = 8
PICK_HEIGHT = 10
PICK_TOP    = 16 ; First row of the list
PICK_WIDTH  = 22

pick_entries = pick_memory ; 32 bytes for each
pick_old     = pick_memory + PICK_ROWS * ENTRY_BYTES ; The old folder

; X = 0: the user selects a file with the type DOCUMENT_TYPE, input_text will be
; its name. X = 1: only a folder. The current folder can change. X is 0 if the
; answer is Cancel, then it is the old one again.
pick:
  STORE pick_folder, X
  TEXT text_pick_open
  IFEQ X, 0, @title
  TEXT text_pick_save
@title:
  STORE2 pick_button
  STORE2 pick_window + WINDOW_TITLE
  LDI Z, 0
@keep:
  POINT desktop_state
  LDR O, Z
  LDM X
  POINT pick_old
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, DESKTOP_STATE_BYTES, @keep
  LOAD X, desktop_state
  IFNZ X, @known
  LOAD X, dos_home
  ADI X, 1
  STORE desktop_state, X
  PUT desktop_state + 1, 0
@known:
  CALL pick_start
  PUT modal, 1
  TEXT pick_window
  INT WINDOW_OPEN

@loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_CONTROL, @control
  IFEQ X, EVENT_CLICK, @click
  IFEQ X, EVENT_KEY, @key
  IFEQ X, EVENT_CLOSE, @cancel
  GOTO @loop
@control:
  IFEQ Y, 0, @ok
  IFEQ Y, 1, @drive
@cancel:
  CALL pick_restore
  LDI X, 0
  GOTO @close
@ok:
  LOAD X, pick_folder
  IFNZ X, @done
  GOTO @open
@done:
  LDI X, 1
@close:
  PSH X
  PUT modal, 0
  TEXT pick_window
  INT WINDOW_CLOSE
  POP X
  RTS

@drive: ; The next one
  LOAD X, desktop_state
  IFLT X, 3, @next_drive
  LDI X, 0
@next_drive:
  ADI X, 1
  STORE desktop_state, X
  PUT desktop_state + 1, 0
@new_folder:
  CALL pick_start
@redraw:
  TEXT pick_window
  INT WINDOW_REDRAW
  GOTO @loop

@key: ; Y = key
  IFEQ Y, KEY_ESCAPE, @cancel
  IFEQ Y, KEY_BACKSPACE, @up
  IFEQ Y, KEY_UP, @above
  IFEQ Y, KEY_DOWN, @below
  IFEQ Y, KEY_RIGHT, @open
  IFEQ Y, KEY_LEFT, @up
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  GOTO @loop
@above:
  LOAD X, pick_selected
  IFEQ X, 0, @last_page
  SUI X, 1
  GOTO @select
@below:
  LOAD X, pick_selected
  ADI X, 1
  LOAD Y, pick_count
  POINT @select
  JLR X, Y
@page_down:
  LOAD X, pick_more
  IFEQ X, 0, @loop
  LOAD X, pick_first
  ADI X, PICK_ROWS
  STORE pick_first, X
  CALL pick_read
  GOTO @redraw
@last_page:
  LOAD X, pick_first
  IFEQ X, 0, @loop
  SUI X, PICK_ROWS
  STORE pick_first, X
  CALL pick_read
  PUT pick_selected, PICK_ROWS - 1
  GOTO @redraw
@page_up:
  LOAD X, pick_first
  IFEQ X, 0, @loop
  SUI X, PICK_ROWS
  STORE pick_first, X
  CALL pick_read
  GOTO @redraw

@click: ; Column Y, row Z. The second click on a name opens it.
  IFLT Z, PICK_TOP, @loop
  SUI Z, PICK_TOP
  IFEQ Y, PICK_WIDTH + 1, @arrow
  LDI X, 0
@row:
  IFLT Z, PICK_HEIGHT, @found
  SUI Z, PICK_HEIGHT
  ADI X, 1
  IFLT X, PICK_ROWS, @row
  GOTO @loop
@arrow:
  IFLT Z, PICK_ROWS * PICK_HEIGHT / 2, @page_up
  GOTO @page_down
@found:
  LOAD Y, pick_count
  POINT @entry
  JLR X, Y
  GOTO @loop
@entry:
  LOAD Y, pick_selected
  EOR Y, X
  IFEQ Y, 0, @open
@select:
  PSH X
  CALL pick_invert
  POP X
  STORE pick_selected, X
  CALL pick_invert
  GOTO @loop

@open:
  LOAD X, pick_count
  IFEQ X, 0, @loop
  LOAD X, pick_selected
  CALL pick_address
  STORE2 pick_from
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  IFEQ X, TYPE_FOLDER, @folder
  LOAD X, pick_folder
  IFNZ X, @loop
  LDI Z, 0
@name:
  LOAD X, pick_from
  LOAD N, pick_from + 1
  LDR M, X
  LDR O, Z
  LDM X
  POINT input_text
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  GOTO @done
@folder:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, '.', @maybe_up
@down:
  CALL pick_enter
  GOTO @new_folder
@maybe_up:
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDM X
  LDI O, 0
  IFEQ X, '.', @dots
  GOTO @down
@dots:
  LDR M, Y
  LDR N, Z
  LDI O, 2
  LDM X
  LDI O, 0
  IFNZ X, @down
@up:
  CALL pick_leave
  GOTO @new_folder

; The current folder is the one before pick again
pick_restore:
  LDI Z, 0
@next:
  POINT pick_old
  LDR O, Z
  LDM X
  POINT desktop_state
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, DESKTOP_STATE_BYTES, @next
  RTS

; Z = place of the end of the path in desktop_state, pick_last = the last name
pick_end:
  LDI Z, 1
  STORE pick_last, Z
@next:
  CALL @byte
  IFEQ X, 0, @end
  STORE pick_last, Z
@skip:
  CALL @byte
  ADI Z, 1
  IFNZ X, @skip
  GOTO @next
@end:
  RTS
@byte:
  POINT desktop_state
  LDR O, Z
  LDM X
  LDI O, 0
  RTS

; Goes to the folder above
pick_leave:
  CALL pick_end
  LOAD Z, pick_last
  LDI X, 0
  POINT desktop_state
  LDR O, Z
  STM X
  LDI O, 0
  RTS

; Adds the name at pick_from to the path, if it is not too long
pick_enter:
  CALL pick_end
  IFLT Z, DESKTOP_STATE_BYTES - NAME_BYTES - 1, @fits
  RTS
@fits:
  LDI Y, 0
@next:
  LOAD X, pick_from
  LOAD N, pick_from + 1
  LDR M, X
  LDR O, Y
  LDM X
  POINT desktop_state
  LDR O, Z
  STM X
  LDI O, 0
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @next
  POINT desktop_state
  LDR O, Z
  STM X
  LDI O, 0
  RTS

; Y:Z = entry X of the list
pick_address:
  LDI Y, pick_entries >> 8
  LDI Z, pick_entries & $FF
@next:
  IFEQ X, 0, @end
  SUI X, 1
  ADI Z, ENTRY_BYTES
  IFLT Z, ENTRY_BYTES, @carry
  GOTO @next
@carry:
  ADI Y, 1
  GOTO @next
@end:
  RTS

; Reads the folder from its start, or from pick_first
pick_start:
  PUT pick_first, 0
pick_read:
  LDI X, 0
  STORE pick_count, X
  STORE pick_selected, X
  STORE pick_more, X
  LOAD X, pick_first
  STORE pick_skip, X
  CALL document_folder
  STORE pick_error, X
  IFNZ X, pick_read_end
  INT FOLDER_FIRST
pick_next:
  IFEQ X, FILE_END, pick_read_end
  STORE pick_error, X
  IFNZ X, pick_read_end
  LOAD X, FILE_ENTRY + ENTRY_TYPE ; Only the folders and the right files
pick_type: ; Write changes these two for a moment
  IFEQ X, DOCUMENT_TYPE, pick_use
pick_type_2:
  IFEQ X, DOCUMENT_TYPE_2, pick_use
  IFEQ X, TYPE_FOLDER, pick_use
pick_not:
  INT FOLDER_NEXT
  GOTO pick_next
pick_use:
  LOAD X, pick_skip
  IFEQ X, 0, @visible
  SUI X, 1
  STORE pick_skip, X
  GOTO pick_not
@visible:
  LOAD X, pick_count
  IFEQ X, PICK_ROWS, @more
  CALL pick_address
  STORE2 pick_from
  LDI Z, 0
@copy:
  POINT FILE_ENTRY
  LDR O, Z
  LDM Y
  LDI O, 0
  LOAD X, pick_from
  LOAD N, pick_from + 1
  LDR M, X
  LDR O, Z
  STM Y
  LDI O, 0
  ADI Z, 1
  IFLT Z, ENTRY_BYTES, @copy
  LOAD X, pick_count
  ADI X, 1
  STORE pick_count, X
  GOTO pick_not
@more:
  PUT pick_more, 1
pick_read_end:
  RTS

pick_draw:
  LDI X, 1
  LDI Y, 3
  INT SET_CURSOR
  LOAD X, desktop_state
  ADI X, 'A' - 1
  INT DRAW_CHAR
  LDI X, ':'
  INT DRAW_CHAR
  LDI X, ' '
  INT DRAW_CHAR
  CALL pick_end ; The name of the folder
  TEXT text_pick_main
  LOAD X, pick_last
  PSH X
  POINT desktop_state
  LDR O, X
  LDM X
  LDI O, 0
  IFEQ X, 0, @main
  POP X
  TEXT desktop_state
  ADD Z, X
  POINT @carry
  JLR Z, X
  GOTO @title
@carry:
  ADI Y, 1
  GOTO @title
@main:
  POP X
@title:
  INT DRAW_TEXT

  LDI X, PICK_WIDTH + 1
  LDI Y, PICK_TOP + 1
  INT SET_CURSOR
  LDI X, CHAR_UP
  INT DRAW_CHAR
  LDI X, PICK_WIDTH + 1
  LDI Y, PICK_TOP + PICK_ROWS * PICK_HEIGHT - 9
  INT SET_CURSOR
  LDI X, CHAR_DOWN
  INT DRAW_CHAR

  LOAD X, pick_count
  IFNZ X, @list
  LDI X, 2
  LDI Y, PICK_TOP + 1
  INT SET_CURSOR
  TEXT text_pick_empty
  LOAD X, pick_error
  IFEQ X, 0, @print
  TEXT text_pick_error
@print:
  INT DRAW_TEXT
  RTS
@list:
  LDI X, 0
@next:
  STORE pick_line, X
  CALL pick_row
  ADI Y, 1
  LDI X, 1
  INT SET_CURSOR
  LOAD X, pick_line
  CALL pick_address
  STORE2 pick_drawn
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  IFLT X, TYPE_DOCUMENT, @known
  LDI X, CHAR_OFFICE - CHAR_FILE
@known:
  ADI X, CHAR_FILE
  INT DRAW_CHAR
  LDI X, ' '
  INT DRAW_CHAR
  LOAD2 pick_drawn
  INT DRAW_TEXT
  LOAD X, pick_line
  ADI X, 1
  LOAD Y, pick_count
  POINT @next
  JLR X, Y

; Inverts the selected line
pick_invert:
  LOAD X, pick_count
  IFEQ X, 0, @end
  LOAD X, pick_selected
  CALL pick_row
  STORE box_row, Y
  PUT box_col, 1
  PUT box_w, PICK_WIDTH
  PUT box_h, PICK_HEIGHT
  INT DRAW_INVERT
@end:
  RTS

; Y = pixel row of line X
pick_row:
  SHL X
  LDR Y, X
  SHL X
  SHL X
  ADD Y, X
  ADI Y, PICK_TOP
  RTS

pick_window:
  WINDOW 7, 30, 26, 134, FLAG_CLOSE, 0, pick_draw, pick_controls
pick_controls:
  .DEF CONTROL_BUTTON, 1, 102, 7
pick_button:
  .RES 2
  CONTROL CONTROL_BUTTON, 9, 102, 7, text_pick_drive
  CONTROL CONTROL_BUTTON, 17, 102, 8, text_pick_cancel
  .DEF CONTROL_END

text_pick_open:   .DEF "Open", 0
text_pick_save:   .DEF "Here", 0
text_pick_drive:  .DEF "Drive", 0
text_pick_cancel: .DEF "Cancel", 0
text_pick_main:   .DEF "Main folder", 0
text_pick_empty:  .DEF "Nothing to open", 0
text_pick_error:  .DEF "No disk", 0

pick_folder:   .RES 1
pick_first:    .RES 1 ; First visible entry
pick_skip:     .RES 1
pick_count:    .RES 1 ; Visible entries
pick_more:     .RES 1 ; 1 if there are more under them
pick_selected: .RES 1
pick_error:    .RES 1
pick_last:     .RES 1
pick_line:     .RES 1
pick_from:     .RES 2
pick_drawn:    .RES 2
