; Studio - Source editor and projects, the main app of Studio08
;
; The line with the cursor is in current. The lines before it are at the start of
; the document memory, the lines after it are at the end, and the free memory is
; between them. So a letter only changes current, and the other lines do not have
; to be moved until the cursor goes to another line.
;
; Lines are numbered from 0 here. All of them end with '\n' in the memory.

.INC "studio08.asm"

PARTS = 2 ; 0: files, 1: projects and commands

DOCUMENT_TYPE   = TYPE_TEXT
DOCUMENT_TYPE_2 = TYPE_TEXT

ROWS       = 18
STATUS_ROW = 167
LINE_MAX   = 240

before_end  = words
after_start = words + 2
after_end   = words + 4
line_number = words + 6
line_count  = words + 8
top         = words + 10 ; First line in the window
marked      = words + 12 ; The other end of the selected lines
target      = words + 14
place       = words + 16
move_from   = words + 18
move_to     = words + 20
move_size   = words + 22
count       = words + 24
first       = words + 26
shown_line  = words + 28 ; What the status shows
shown_count = words + 30
draw_from   = words + 32
block       = words + 34 ; How many lines are selected
returned    = words + 36

old_state   = pick_memory ; For find_session

row_widths = bytes ; Bytes that are not empty
row_dirty  = bytes + ROWS

  APP 0, APP_NO_FILES
  .DEF $00, $00, $00
  .DEF $7F, $FF, $FE
  .DEF $40, $00, $02
  .DEF $7F, $FF, $FE
  .DEF $40, $00, $02
  .DEF $5E, $00, $02
  .DEF $40, $00, $02
  .DEF $47, $BC, $02
  .DEF $40, $00, $32
  .DEF $47, $78, $7A
  .DEF $40, $00, $F2
  .DEF $5C, $01, $E2
  .DEF $40, $03, $C2
  .DEF $47, $07, $82
  .DEF $40, $0F, $02
  .DEF $47, $8E, $02
  .DEF $40, $08, $02
  .DEF $40, $00, $02
  .DEF $7F, $FF, $FE
  .DEF $00, $00, $00
  APP_BEGIN

  CALL parts_start
  CALL store_start
  IFEQ X, 0, @start
  TEXT text_no_space
  LDI X, 0
  INT ASK
  RTS
@start:
  CALL glyph_start
  LDI X, 0
  STORE next_event, X
  STORE selecting, X
  STORE searched, X
  GOTO start
early_end:
  .RES PART_AREA - early_end ; An error here means that it is too long
  .ORG PART_AREA + PART_SIZE

start:
  NEED 1
  CALL find_session
  NEED 0
  CALL start_files
  LOAD2 session_line
  CALL go_to_line
  LOAD X, session_column
  LOAD Y, current_length
  IFLESS Y, X, loop
  GOTO set_column

loop:
  CALL draw_dirty
  LOAD X, next_event
  IFNZ X, @kept
  CALL draw_status
  INT WAIT_EVENT
  GOTO @event
@kept:
  LOAD2 next_event + 1
  PSH X
  PUT next_event, 0
  POP X
@event:
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit_studio
  GOTO loop
quit_studio:
  NEED 0
  CALL can_discard
  IFEQ X, 0, loop
  NEED 1
  GOTO leave

menu: ; Menu Y, item Z
  IFEQ Y, 0, @file
  NEED 1
  IFEQ Y, 1, edit_menu
  IFEQ Y, 2, search_menu
  IFEQ Y, 3, project_menu
  GOTO tools_menu
@file:
  IFEQ Z, 4, @project
  IFEQ Z, 5, quit_studio
  GOTO file_command
@project:
  NEED 0
  CALL can_discard
  IFEQ X, 0, loop
  NEED 1
  GOTO new_project

file_command:
  NEED 0
  GOTO file_menu

;----------------------------------- Projects ---------------------------------

; These use part 0, but part 1 needs them

; Saves the file if it is needed, X is not 0 if it worked
save_first:
  LOAD X, name
  IFEQ X, 0, @no_name
  LOAD X, modified
  IFEQ X, 0, @saved
  NEED 0
  CALL save
  NEED 1
  LOAD X, message
  IFEQ X, 0, @saved
  CALL show_message
  LDI X, 0
  RTS
@saved:
  LDI X, 1
  RTS
@no_name:
  TEXT text_save_first
  LDI X, 0
  INT ASK
  LDI X, 0
  RTS

; The template of the new project is the open file, its name is in found_word
project_ready:
  NEED 0
  CALL new_document
  CALL load_data
  TEXT found_word
  CALL set_name
  CALL save
  TEXT window
  INT WINDOW_REDRAW
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  STORE pressed, Y
  LOAD X, KEY_LAST ; Shift selects lines
  LDI Z, 1
  AND Z, X
  STORE shift, Z
  IFLT Y, ' ', @control
  IFLT Y, KEY_DELETE, type_letter
@control:
  IFEQ Y, KEY_UP, @lines
  IFEQ Y, KEY_DOWN, @lines
  IFEQ Y, KEY_PAGE_UP, @lines
  IFEQ Y, KEY_PAGE_DOWN, @lines
  LOAD X, selecting
  IFEQ X, 0, @no_lines
  IFEQ Y, KEY_BACKSPACE, @cut
  IFEQ Y, KEY_DELETE, @cut
@no_lines:
  IFEQ Y, KEY_ENTER, enter
  IFEQ Y, KEY_BACKSPACE, backspace
  IFEQ Y, KEY_DELETE, delete
  IFEQ Y, KEY_TAB, tab
  IFEQ Y, KEY_LEFT, left_key
  IFEQ Y, KEY_RIGHT, right_key
  IFEQ Y, KEY_HOME, home
  IFEQ Y, KEY_END, end_key
  NEED 1
  GOTO command_key
@cut: ; Without copying them
  CALL stop_marking
  NEED 1
  GOTO delete_lines

@lines:
  LOAD X, shift
  IFEQ X, 0, @no_mark
  LOAD X, selecting
  IFNZ X, @move
  COPY2 marked, line_number
  PUT selecting, 1
  GOTO @move
@no_mark:
  CALL stop_marking
@move:
  LOAD Y, pressed
  LDI X, 1
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  LDI X, ROWS - 1
  IFEQ Y, KEY_PAGE_UP, @up
@down:
  LOADW line_number
  CALL add2
  GOTO @go
@up:
  LOADW line_number
  IFNZ Y, @far
  IFLESS Z, X, @first
@far:
  CALL sub2
  GOTO @go
@first:
  LDI Z, 0
@go:
  CALL go_to_line
  LOAD X, selecting
  IFEQ X, 0, loop
  CALL all_dirty
  GOTO loop

stop_marking:
  LOAD X, selecting
  IFEQ X, 0, @end
  PUT selecting, 0
  GOTO all_dirty
@end:
  RTS

left_key:
  LOAD X, column
  IFEQ X, 0, @above
  SUI X, 1
  GOTO set_column
@above:
  LOADW line_number
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, loop
  LDI X, 1
  CALL sub2
  CALL go_to_line
end_key:
  LOAD X, current_length
  GOTO set_column

right_key:
  LOAD X, column
  LOAD Y, current_length
  IFSAME X, Y, @below
  ADI X, 1
  GOTO set_column
@below:
  CALL is_last
  IFNZ X, loop
  LOADW line_number
  LDI X, 1
  CALL add2
  CALL go_to_line
  LDI X, 0
  GOTO set_column

home: ; The first character that is not a space, then the start
  LDI Z, 0
@space:
  LOAD X, current_length
  IFSAME X, Z, @start
  GET X, current, Z
  IFEQ X, ' ', @next
  LOAD X, column
  IFSAME X, Z, @start
  LDR X, Z
  GOTO set_column
@next:
  ADI Z, 1
  GOTO @space
@start:
  LDI X, 0

set_column: ; X, then waits for the next event
  STORE column, X
  STORE wanted, X
  CALL stop_marking
  CALL cursor_dirty
  CALL show_column
  GOTO loop

type_letter: ; Y
  CALL stop_marking
  LOAD Y, pressed
  LDR X, Y
  CALL insert
  GOTO typed

tab: ; To the next even column
  LDI X, ' '
  CALL insert
  LOAD X, column
  LDI Y, 1
  AND X, Y
  IFEQ X, 0, typed
  LDI X, ' '
  CALL insert
typed:
  LOAD X, column
  GOTO set_column

; Puts X in the line, the cursor is after it
insert:
  PSH X
  CALL changing
  POP X
  LOAD Z, current_length
  IFEQ Z, LINE_MAX, @end
  PSH X
@move: ; What is after the cursor moves to the right
  LOAD Y, column
  IFSAME Z, Y, @put
  SUI Z, 1
  GET X, current, Z
  ADI Z, 1
  SET current, Z, X
  SUI Z, 1
  GOTO @move
@put:
  POP X
  SET current, Z, X
  INC column
  INC current_length
@end:
  RTS

; Called before the line changes: keeps the old one for "Undo line"
changing:
  PUT modified, 1
  LOAD X, line_changed
  IFNZ X, @end
  PUT line_changed, 1
  COPY undo_length, current_length
  LDI Z, 0
@next:
  GET X, current, Z
  SET undo, Z, X
  ADI Z, 1
  IFLT Z, LINE_MAX, @next
@end:
  RTS

delete:
  LOAD X, column
  LOAD Y, current_length
  IFSAME X, Y, @join
  CALL changing
  LOAD Z, column
@next:
  ADI Z, 1
  LOAD X, current_length
  IFSAME X, Z, @deleted
  GET X, current, Z
  SUI Z, 1
  SET current, Z, X
  ADI Z, 1
  GOTO @next
@deleted:
  DEC current_length
  GOTO typed
@join: ; The next line continues this one
  CALL is_last
  IFNZ X, loop
  CALL changing
  LOADW after_start
@letter:
  CALL store_next
  IFEQ X, '\n', @joined
  PSH Y
  LOAD Y, current_length
  IFEQ Y, LINE_MAX, @long
  SET current, Y, X
  ADI Y, 1
  STORE current_length, Y
  POP Y
  GOTO @letter
@long: ; The rest stays there
  POP Y
  LDI X, 1
  CALL sub2
  STOREW after_start
  GOTO @below
@joined:
  STOREW after_start
  DEC2 line_count
@below:
  CALL below_dirty
  GOTO typed

backspace:
  LOAD X, column
  IFEQ X, 0, @join
  SUI X, 1
  STORE column, X
  GOTO delete
@join:
  LOADW line_number
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, loop
  LDI X, 1
  CALL sub2
  CALL go_to_line
  COPY column, current_length
  GOTO delete

; The line is cut in two, the second one starts with the same spaces
enter:
  CALL stop_marking
  CALL is_full
  IFNZ X, loop
  PUT modified, 1
  PUT line_changed, 0
  LDI Z, 0 ; How many spaces
@space:
  LOAD X, column
  IFSAME X, Z, @counted
  GET X, current, Z
  IFEQ X, ' ', @one
  GOTO @counted
@one:
  ADI Z, 1
  GOTO @space
@counted:
  STORE spaces, Z
  LOAD X, current_length
  PSH X
  COPY current_length, column
  CALL push_before
  POP X
  STORE old_length, X
  LOAD Z, spaces ; They stay, the rest is after them
  LOAD Y, column
@rest:
  LOAD X, old_length
  IFSAME X, Y, @cut
  GET X, current, Y
  SET current, Z, X
  ADI Y, 1
  ADI Z, 1
  GOTO @rest
@cut:
  STORE current_length, Z
  INC2 line_number
  INC2 line_count
  LOAD X, cursor_row
  CALL row_is_dirty
  COPY column, spaces
  CALL show_line
  CALL below_dirty
  GOTO typed

click: ; Column Y, row Z
  LDI X, 0
  IFLT Z, FIRST_ROW, @found
  SUI Z, FIRST_ROW
@row:
  IFLT Z, ROW_HEIGHT, @found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  IFLT X, ROWS - 1, @row
@found:
  PSH X
  CALL stop_marking
  POP X
  LOADW top
  CALL add2
  CALL go_to_line
  LOAD Y, click_x ; Pixels -> characters
  LOAD Z, click_x + 1
  LDI X, FIRST_COL * 8
  CALL sub2
  IFLT Y, 2, @right
  LDI Y, 0
  LDI Z, 0
@right:
  LDI X, 0
@divide:
  PSH X
  IFNZ Y, @more
  IFLT Z, 6, @divided
@more:
  LDI X, 6
  CALL sub2
  POP X
  ADI X, 1
  GOTO @divide
@divided:
  POP X
  LOAD Y, left
  ADD X, Y
  LOAD Y, current_length
  IFLESS X, Y, set_column
  LDR X, Y
  GOTO set_column

;------------------------------------ Lines -----------------------------------

; X is not 0 if there is no line after the current one
is_last:
  LOADW after_start
  LOAD X, after_end
  EOR Y, X
  LOAD X, after_end + 1
  EOR Z, X
  IOR Y, Z
  LDI X, 1
  IFEQ Y, 0, @end
  LDI X, 0
@end:
  RTS

; X is not 0 if there is no space for more lines, and shows that
is_full:
  LOAD X, after_start
  LOAD Y, before_end
  SUB X, Y
  IFLT X, 3, @full
  LDI X, 0
  RTS
@full:
  TEXT text_full
  LDI X, 0
  INT ASK
  LDI X, 1
  RTS

; Moves the cursor to line Y:Z, or to the last one
go_to_line:
  STOREW target
  LDI X, 0
  STORE line_changed, X
  CALL cursor_dirty
  LOADW line_count
  LDI X, 1
  CALL sub2
  IFLESS2 target, @last
  GOTO @known
@last:
  STOREW target
@known:
  LOADW line_number
  IFLESS2 target, @down
  LOADW target
  IFLESS2 line_number, @up
  GOTO @moved
@down: ; Y:Z = line_number
  CALL push_before
  LOADW target ; The lines between the two are moved at once
  LOAD X, line_number + 1
  CALL sub2
  LOAD X, line_number
  SUB Y, X
  LDI X, 1
  CALL sub2
  STOREW count
  LOADW after_start
  CALL scan_down
  STOREW place
  COPY2 move_from, after_start
  COPY2 move_to, before_end
  LOAD X, after_start + 1
  CALL sub2
  LOAD X, after_start
  SUB Y, X
  STOREW move_size
  LOAD X, before_end + 1
  CALL add2
  LOAD X, before_end
  ADD Y, X
  STOREW before_end
  CALL store_move
  COPY2 after_start, place
  CALL pull_next
  GOTO @moved
@up:
  CALL push_after
  LOADW line_number
  LOAD X, target + 1
  CALL sub2
  LOAD X, target
  SUB Y, X
  LDI X, 1
  CALL sub2
  STOREW count
  LOADW before_end
  CALL scan_up
  STOREW move_from
  STOREW place
  LOADW before_end
  LOAD X, place + 1
  CALL sub2
  LOAD X, place
  SUB Y, X
  STOREW move_size
  LOADW after_start
  LOAD X, move_size + 1
  CALL sub2
  LOAD X, move_size
  SUB Y, X
  STOREW after_start
  STOREW move_to
  CALL store_move
  COPY2 before_end, place
  CALL pull_previous
@moved:
  COPY2 line_number, target
  LOAD X, wanted ; The same column if the line is long enough
  LOAD Y, current_length
  IFLESS X, Y, @column
  LDR X, Y
@column:
  STORE column, X
  CALL show_line
  CALL show_column
  GOTO cursor_dirty

; Y:Z = the place after count lines from Y:Z
scan_down:
  LOAD X, count
  IFNZ X, @page
  LOAD X, count + 1
  IFNZ X, @page
  RTS
@page:
  CALL store_at
  LDR X, M
  STORE @from + 1, X
  PSH Y
  LDR Y, N ; The low byte is the same
@from:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  ADI Z, 1
  IFEQ X, '\n', @line
  IFNZ Z, @from
@next_page:
  POP Y
  ADI Y, 1
  GOTO @page
@line:
  DEC2 count
  LOAD X, count
  LOAD Y, count + 1
  IOR X, Y
  IFEQ X, 0, @end
  IFNZ Z, @from
  GOTO @next_page
@end:
  POP Y
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  RTS

; Y:Z = start of the line that is count lines before the one at Y:Z
scan_up:
  LOAD X, count
  IFNZ X, @start
  LOAD X, count + 1
  IFNZ X, @start
  RTS
@start:
  INC2 count ; The end of the line before those is searched
@back:
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end ; The first line
  LDI X, 1
  CALL sub2
  CALL store_at
  LDR X, M
  STORE @from + 1, X
@from:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  IFEQ X, '\n', @line
@next:
  IFEQ Z, 0, @back
  SUI Z, 1
  GOTO @from
@line:
  PSH Y
  DEC2 count
  LOAD X, count
  LOAD Y, count + 1
  IOR X, Y
  POP Y
  IFNZ X, @next
  LDI X, 1
  GOTO add2
@end:
  RTS

; current -> the end of the lines before it
push_before:
  LOADW before_end
  LDI X, 0
@next:
  STORE index, X
  LOAD M, current_length
  EOR X, M
  IFEQ X, 0, @end
  LOAD X, index
  GET X, current, X
  CALL store_put
  LOAD X, index
  ADI X, 1
  GOTO @next
@end:
  LDI X, '\n'
  CALL store_put
  STOREW before_end
  RTS

; current -> the start of the lines after it
push_after:
  LOADW after_start
  LOAD X, current_length
  CALL sub2
  LDI X, 1
  CALL sub2
  STOREW after_start
  LDI X, 0
@next:
  STORE index, X
  LOAD M, current_length
  EOR X, M
  IFEQ X, 0, @end
  LOAD X, index
  GET X, current, X
  CALL store_put
  LOAD X, index
  ADI X, 1
  GOTO @next
@end:
  LDI X, '\n'
  GOTO store_write

; The next line -> current
pull_next:
  LOADW after_start
  CALL pull_line
  STOREW after_start
  RTS

; The previous line -> current
pull_previous:
  PUT2 count, 1
  LOADW before_end
  CALL scan_up
  STOREW before_end ; Continues in pull_line

pull_line: ; The line at Y:Z -> current
  LDI X, 0
@next:
  STORE index, X
  CALL store_next
  IFEQ X, '\n', @end
  PSH Y
  LOAD Y, index
  SET current, Y, X
  POP Y
  LOAD X, index
  ADI X, 1
  GOTO @next
@end:
  COPY current_length, index
  RTS

;------------------------------------ View ------------------------------------

; The window moves if the cursor is not in it. cursor_row is its row.
show_line:
  LOADW line_number
  IFLESS2 top, @above
  LOAD X, top + 1
  CALL sub2
  LOAD X, top
  SUB Y, X
  IFNZ Y, @below
  IFLT Z, ROWS, @inside
@below: ; The line will be in the middle
@above:
  LOADW line_number
  LDI X, ROWS / 2
  IFNZ Y, @far
  IFLESS Z, X, @first
@far:
  CALL sub2
  GOTO @set
@first:
  LDI Z, 0
@set:
  STOREW top
  CALL all_dirty
  LOAD Z, line_number + 1
  LOAD X, top + 1
  SUB Z, X
@inside:
  STORE cursor_row, Z
  RTS

; The same with the columns
show_column:
  LOAD X, column
  LOAD Y, left
  IFLESS X, Y, @move
  SUB X, Y
  IFLT X, COLUMNS, @end
@move:
  LOAD X, column
  LDI Y, 0
  IFLT X, COLUMNS, @set
  LDR Y, X
  SUI Y, COLUMNS - 16
@set:
  STORE left, Y
  GOTO all_dirty
@end:
  RTS

all_dirty:
  LDI X, 0
  GOTO dirty_from
below_dirty: ; From the line of the cursor
  LOAD X, cursor_row
dirty_from:
  LDI Y, 1
  SET row_dirty, X, Y
  ADI X, 1
  IFLT X, ROWS, dirty_from
  RTS

cursor_dirty:
  LOAD X, cursor_row
row_is_dirty:
  LDI Y, 1
  SET row_dirty, X, Y
  RTS

;----------------------------------- Drawing ----------------------------------

draw: ; The system draws the window
  LDI X, 0
  LDI Y, 0
@row:
  SET row_widths, X, Y
  ADI X, 1
  IFLT X, ROWS, @row
  PUT shown_line, $FF
  GOTO all_dirty

; Draws the changed rows, the one with the cursor is the first. It stops when
; something happens, that is in next_event then.
draw_dirty:
  LOAD X, cursor_row
  GET Y, row_dirty, X
  IFEQ Y, 0, @others
  LDI Y, 0
  SET row_dirty, X, Y
  STORE row, X
  PUT with_cursor, 1
  COPY shown_length, current_length
  LDI X, current >> 8
  CALL draw_line
@others:
  PUT with_cursor, 0
  LDI X, 0 ; The rows above it
@search:
  LOAD Y, cursor_row
  IFSAME X, Y, @below
  GET Y, row_dirty, X
  IFNZ Y, @above
  ADI X, 1
  GOTO @search
@above:
  STORE row, X
  LOAD Y, cursor_row
  SUB Y, X
  PUT count, 0
  STORE count + 1, Y
  LOADW before_end
  CALL scan_up
  STOREW draw_from
@above_next:
  CALL draw_row
  IFNZ X, @end
  LOAD X, row
  LOAD Y, cursor_row
  IFLESS X, Y, @above_next
@below:
  LOAD X, cursor_row
  ADI X, 1
  STORE row, X
  COPY2 draw_from, after_start
@below_next:
  LOAD X, row
  IFEQ X, ROWS, @end
  CALL draw_row
  IFEQ X, 0, @below_next
@end:
  RTS

; Draws row if it has changed, its line is at draw_from. Goes to the next one. X
; is not 0 if it has to stop.
draw_row:
  LOADW draw_from
  LOAD X, row
  GET X, row_dirty, X
  STORE wanted_row, X
  LOAD X, after_end ; After the last line
  EOR X, Y
  IFNZ X, @line
  LOAD X, after_end + 1
  EOR X, Z
  IFNZ X, @line
  LDI X, 0
  STORE shown_length, X
  GOTO @fetched
@line:
  CALL fetch_line
  STOREW draw_from
@fetched:
  LOAD X, wanted_row
  IFEQ X, 0, @next
  LOAD X, row
  LDI Y, 0
  SET row_dirty, X, Y
  LDI X, fetched >> 8
  CALL draw_line
  INC row
  INT POLL_EVENT
  STORE next_event, X
  IFEQ X, 0, @end
  STORE2 next_event + 1
  LDI X, 1
@end:
  RTS
@next:
  INC row
  LDI X, 0
  RTS

; The line at Y:Z -> fetched, Y:Z = the next one
fetch_line:
  LDI X, 0
  STORE shown_length, X
@page:
  CALL store_at
  LDR X, M
  STORE @from + 1, X
  PSH Y
  LOAD Y, shown_length
@from:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  ADI Z, 1
  LDI M, fetched >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  IFEQ X, '\n', @end
  IFNZ Z, @from
  STORE shown_length, Y
  POP Y
  ADI Y, 1
  GOTO @page
@end:
  SUI Y, 1
  STORE shown_length, Y
  POP Y
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  RTS

; X is not 0 if row is selected
is_marked:
  LOAD X, selecting
  IFNZ X, @maybe
  RTS
@maybe:
  LOADW top
  LOAD X, row
  CALL add2
  STOREW place
  IFLESS2 marked, @before_mark ; It is after the cursor, or not selected
  LOADW line_number
  IFLESS2 place, @after
@yes:
  LDI X, 1
  RTS
@after: ; marked <= place, but the cursor is above: only the mark itself
  LOADW marked
  IFLESS2 place, @no
  GOTO @yes
@before_mark: ; place < marked
  LOADW place
  IFLESS2 line_number, @no
  GOTO @yes
@no:
  LDI X, 0
  RTS

draw_status:
  LOADW line_number
  LOAD X, shown_line
  EOR X, Y
  IFNZ X, @draw
  LOAD X, shown_line + 1
  EOR X, Z
  IFNZ X, @draw
  LOADW line_count
  LOAD X, shown_count
  EOR X, Y
  IFNZ X, @draw
  LOAD X, shown_count + 1
  EOR X, Z
  IFNZ X, @draw
  RTS
@draw:
  COPY2 shown_line, line_number
  COPY2 shown_count, line_count
  WRITE FIRST_COL, STATUS_ROW, text_line
  LOADW line_number
  LDI X, 1
  CALL add2
  INT DRAW_NUMBER
  TEXT text_of
  INT DRAW_TEXT
  LOADW line_count
  INT DRAW_NUMBER
  TEXT text_spaces
  INT DRAW_TEXT
  RTS

;------------------------------------ Files -----------------------------------

new_file: ; One empty line
  LDI X, 0
  STORE current_length, X
  STORE before_end, X
  STORE before_end + 1, X
  PUT2 after_start, STORE_SIZE
  COPY2 after_end, after_start
  PUT2 line_count, 1
go_to_start:
  LDI X, 0
  STORE column, X
  STORE wanted, X
  STORE left, X
  STORE line_number, X
  STORE line_number + 1, X
  STORE top, X
  STORE top + 1, X
  STORE cursor_row, X
  STORE line_changed, X
  STORE selecting, X
  GOTO all_dirty

; Reads the open file
load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_TEXT, @known
  PUT2 message, text_wrong
  RTS
@known:
  LOAD X, FILE_SIZE
  IFNZ X, @long
  LOAD X, FILE_SIZE + 1
  IFLT X, (STORE_SIZE >> 8) - 4, @fits
@long:
  PUT2 message, text_too_long
  RTS
@fits: ; All the lines are after the cursor first
  CALL read_start
  LDI Y, STORE_SIZE >> 8
  LDI Z, 0
  LOAD X, FILE_SIZE + 2
  CALL sub2
  LOAD X, FILE_SIZE + 1
  SUB Y, X
  SUI Y, 1 ; The names in a template can be longer
  STOREW after_start
  STOREW place
  PUT2 line_count, 1
  PUT index, 0
@next:
  CALL read_byte
  IFNZ Y, @end
  IFEQ X, '\n', @line_end
  IFEQ X, KEY_TAB, @space
  IFEQ X, '`', @name
  IFLT X, ' ', @next ; Other systems can have more at the end of a line
  IFLT X, $7F, @put
  LDI X, '?'
  GOTO @put
@space:
  LDI X, ' '
@put:
  CALL @store
  INC index
  IFLT X, LINE_MAX, @next
  PUT2 message, text_long_line
  RTS
@name: ; The name of the new project, only templates have this
  LDI Z, 0
@letter:
  GET X, input_text, Z
  IFEQ X, 0, @next
  PSH Z
  CALL @store
  INC index
  POP Z
  ADI Z, 1
  GOTO @letter
@line_end:
  CALL @store
  PUT index, 0
  INC2 line_count
  GOTO @next
@store:
  LOADW place
  CALL store_put
  STOREW place
  RTS
@end:
  LDI X, '\n'
  CALL @store
  COPY2 after_end, place
  LOAD X, file_error
  IFNZ X, set_message
  PUT2 before_end, 0
  CALL pull_next
  GOTO go_to_start

; Writes the lines to the open file
write_data:
  CALL write_start
  LDI Y, 0
  LDI Z, 0
@before:
  IFLESS2 before_end, @before_byte
  LDI X, 0
@current:
  STORE index, X
  LOAD Y, current_length
  IFSAME X, Y, @after
  GET X, current, X
  CALL write_byte
  LOAD X, index
  ADI X, 1
  GOTO @current
@before_byte:
  CALL store_next
  CALL write_byte
  GOTO @before
@after: ; The last line does not have an end
  CALL is_last
  IFNZ X, write_end
  LDI X, '\n'
  CALL write_byte
  LOADW after_end
  LDI X, 1
  CALL sub2
  STOREW target
  LOADW after_start
@after_byte:
  CALL store_next
  CALL write_byte
  IFLESS2 target, @after_byte
  GOTO write_end

.INC "../Office08/store.asm"
.INC "../Office08/parts.asm"
.INC "code.asm"
.INC "../Apps/filedata.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0
  .DEF "New project...", 0, "Quit", 0, 0
  .DEF "Edit", 0, "Cut lines", 0, "Copy lines", 0, "Paste lines", 0, "-", 0
  .DEF "Undo line", 0, "Select all", 0, 0
  .DEF "Search", 0, "Find...", 0, "Find next", 0, "-", 0
  .DEF "Go to line...", 0, "Go to name...", 0, 0
  .DEF "Project", 0, "Build  F8", 0, "Run    F9", 0, "Debug  F5", 0, "-", 0
  .DEF "This is the main file", 0, 0
  .DEF "Tools", 0, "Windows", 0, "Icons", 0, "Sounds", 0, "Disk maker", 0
  .DEF "-", 0, "Help   F1", 0, 0
  .DEF 0

text_new:     .DEF "Studio", 0
text_line:    .DEF "Line ", 0
text_of:      .DEF " of ", 0
text_spaces:  .DEF "      ", 0
text_save_first: .DEF "Save this file first.", 0
text_no_space: .DEF "Studio needs more space\non drive C.", 0
text_full:     .DEF "The memory is full.", 0
text_wrong:    .DEF "This is not a text.", 0
text_too_long: .DEF "The file is too long.", 0
text_long_line: .DEF "A line of the file is too\nlong for Studio.", 0

;------------------------------------ Data ------------------------------------

next_event: .RES 3 ; It came while the lines were drawn

pressed:   .RES 1
shift:     .RES 1
selecting: .RES 1

wanted:         .RES 1 ; Where it would be if the lines were long enough
current_length: .RES 1
undo_length:    .RES 1
line_changed:   .RES 1
cursor_row:     .RES 1
index:          .RES 1
spaces:         .RES 1
old_length:     .RES 1

wanted_row:   .RES 1

searched:     .RES NAME_BYTES
found_word:   .RES NAME_BYTES
session_line: .RES 2
session_column: .RES 1
job:          .RES 1
template:     .RES 1

pages:
  .ORG ((pages + $FF) >> 8) * $100
current: .RES 256
undo:    .RES 256
fetched: .RES 256

program_end:
  .RES STORE_LIMIT - program_end ; An error here means that it is too long

  .ORG program_end
.INC "../Office08/store_start.asm"
.INC "../Office08/parts_start.asm"

.INC "code_start.asm"

  .ORG PART_AREA
.INC "../Apps/filemenu.asm"

text_save_as:   .DEF "Save as:", 0
text_discard:   .DEF "The changes are not saved.\nContinue without them?", 0
name_temporary: .DEF "Studio new file", 0

  PART 1
.INC "studio_tools.asm"
  .ORG APP_END + PART_SIZE - 1
  .DEF 0 ; The last part is complete in the file too
