; Builder - Makes a program from its source, a part of Studio08
;
; Studio starts it, the file is in document. The assembler itself is in
; assemble.asm.

.INC "studio08.asm"

PARTS = 2 ; 0: the assembler, 1: what is before and after it

LIST_TOP   = 30
LIST_ROW   = 10

move_from = words + 2
move_to   = words + 4
move_size = words + 6

  APP 0, APP_NO_FILES
  .RES 60
  APP_BEGIN

  GOTO start
early_end:
  .RES PART_AREA - early_end
  .ORG PART_AREA + PART_SIZE

start:

  CALL parts_start
  CALL store_start
  STORE store_problem, X
  LDI X, 0
  STORE finished, X
  STORE selected, X
  TEXT window
  INT WINDOW_OPEN
  LOAD X, store_problem
  IFNZ X, no_store

build:
  NEED 1
  CALL take_names
  CALL prepare
  NEED 0
  CALL assemble
  ADI X, 1
  STORE finished, X
  NEED 1
  IFEQ X, 3, studio ; The user has stopped it
  IFEQ X, 1, @built
  PUT selected, 0
  TEXT controls_errors
  GOTO @show
@built:
  CALL write_debug
  LOAD X, studio_job
  IFEQ X, JOB_RUN, run_program
  IFEQ X, JOB_DEBUG, debug_program
  TEXT controls_built
@show: ; It is opened again, because it has buttons now
  STORE2 window + WINDOW_CONTROLS
  TEXT window
  INT WINDOW_CLOSE
  TEXT window
  INT WINDOW_OPEN
loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_CONTROL, control
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, studio
  GOTO loop

no_store:
  NEED 1
  CALL take_names
  TEXT text_no_store
  LDI X, 0
  INT ASK
  GOTO studio

;------------------------------------ Names -----------------------------------

project_folder:
  GOTO document_folder

library_folder:
  INT DOS_HOME
  TEXT name_studio
  INT FOLDER_OPEN
  IFNZ X, @end
  TEXT name_library
  INT FOLDER_OPEN
@end:
  RTS

.INC "../Apps/document.asm"

;----------------------------------- Drawing ----------------------------------

show_progress:
  INT DRAW_BEGIN
  CALL draw_progress
  INT DRAW_END
  INT POLL_EVENT
  IFEQ X, EVENT_KEY, @key
  IFEQ X, EVENT_CLOSE, @stop
@go_on:
  LDI X, 0
  RTS
@key:
  IFEQ Y, KEY_ESCAPE, @stop
  GOTO @go_on
@stop:
  LDI X, 1
  RTS

draw_progress: ; What is always the same is only drawn when the window is
  LOAD X, file_now
  LOAD Y, shown_file
  EOR X, Y
  LOAD Y, pass
  LOAD Z, shown_pass
  EOR Y, Z
  IOR X, Y
  IFEQ X, 0, @line
  COPY shown_file, file_now
  COPY shown_pass, pass
  BOX 8, 60, 24, 8
  LDI X, FILL_WHITE
  INT DRAW_FILL
  BOX 8, 76, 24, 8
  LDI X, FILL_WHITE
  INT DRAW_FILL
  LDI X, 8
  LDI Y, 60
  INT SET_CURSOR
  TEXT text_finding
  LOAD X, pass
  IFLT X, 2, @step
  TEXT text_writing
@step:
  INT DRAW_TEXT
  LDI X, 8
  LDI Y, 76
  INT SET_CURSOR
  LOAD X, file_now
  CALL place_of_file
  LOAD Y, files_page
  INT DRAW_TEXT
@line:
  LDI X, 8
  LDI Y, 92
  INT SET_CURSOR
  LOAD2 line_number
  INT DRAW_NUMBER
  TEXT text_spaces
  INT DRAW_TEXT
  RTS

draw:
  LOAD X, finished
  IFEQ X, 0, @building
  IFEQ X, 1, @built
  GOTO draw_errors
@building:
  WRITE 2, 20, text_building
  TEXT output_name
  INT DRAW_TEXT
  WRITE 2, 60, text_pass
  WRITE 2, 76, text_file
  WRITE 2, 92, text_line
  WRITE 2, 150, text_stop
  PUT shown_file, 255
  RTS
@built:
  WRITE 2, 20, output_name
  TEXT text_ready
  INT DRAW_TEXT
  WRITE 2, 44, text_size
  LOAD2 output_size
  INT DRAW_NUMBER
  TEXT text_bytes
  INT DRAW_TEXT
  RTS

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, title, draw, controls_none
controls_none:
  .DEF CONTROL_END
controls_errors:
  CONTROL CONTROL_BUTTON, 2, 157, 14, text_go
  CONTROL CONTROL_BUTTON, 18, 157, 10, text_studio
  .DEF CONTROL_END
controls_built:
  CONTROL CONTROL_BUTTON, 2, 157, 9, text_run
  CONTROL CONTROL_BUTTON, 13, 157, 9, text_debug
  CONTROL CONTROL_BUTTON, 24, 157, 10, text_studio
  .DEF CONTROL_END

title:         .DEF "Builder", 0
text_building: .DEF "Building ", 0
text_pass:     .DEF "Step: ", 0
text_file:     .DEF "File: ", 0
text_line:     .DEF "Line: ", 0
text_spaces:   .DEF "  ", 0
text_finding:  .DEF "Finding names", 0
text_writing:  .DEF "Writing the program", 0
text_stop:     .DEF "Esc stops it.", 0
text_errors:   .DEF "Errors:", 0
text_in:       .DEF "In ", 0
text_ready:    .DEF " is ready.", 0
text_size:     .DEF "Its size is ", 0
text_bytes:    .DEF " bytes.", 0
text_go:       .DEF "Go to error", 0
text_studio:   .DEF "Studio", 0
text_run:      .DEF "Run", 0
text_debug:    .DEF "Debug", 0
text_library:  .DEF "This line is in a file of\nDesk08, not in the project.", 0
text_no_store: .DEF "There is not enough space\nfor building on drive C.", 0
text_no_run:   .DEF "The program cannot start.", 0
text_no_debugger: .DEF "The debugger is not installed.", 0

name_apps:     .DEF "Apps", 0
name_studio:   .DEF "Studio", 0
name_library:  .DEF "Library", 0
name_debugger: .DEF "Debugger", 0
name_debug:    .DEF "Debug", 0
extension:     .DEF ".app", 0

.INC "assemble.asm"
.INC "../Office08/store.asm"
.INC "../Office08/parts.asm"

main_name:   .RES NAME_BYTES
output_name: .RES NAME_BYTES
last_dot:    .RES 1
finished:    .RES 1 ; 0: building, 1: ready, 2: errors, 3: stopped
selected:    .RES 1
index:       .RES 1
shown_file:  .RES 1 ; What the progress shows now
shown_pass:  .RES 1
store_problem: .RES 1

data_end:
  .ORG ((data_end + $FF) >> 8) * $100
.INC "assemble_data.asm"

program_end:
  .RES STORE_LIMIT - program_end ; An error here means that it is too long

  .ORG program_end
.INC "../Office08/store_start.asm"
.INC "../Office08/parts_start.asm"

  .ORG PART_AREA
.INC "assemble_macros.asm"
  PART 1
.INC "assemble_start.asm"
.INC "builder_end.asm"
  .ORG APP_END + PART_SIZE - 1
  .DEF 0 ; The last part is complete in the file too
