; Part 1 of Builder: what it does before and after making the program

; main_name = the file, output_name = the same without the last "."
take_names:
  LDI Y, 0
  STORE last_dot, Y
@next:
  GET X, document, Y
  SET main_name, Y, X
  SET output_name, Y, X
  IFEQ X, 0, @end
  IFEQ X, '.', @dot
@step:
  ADI Y, 1
  IFLT Y, NAME_BYTES, @next
@dot:
  STORE last_dot, Y
  GOTO @step
@end:
  LOAD X, last_dot
  IFEQ X, 0, @no_dot
  SET output_name, X, Y ; Y is not 0, it is cut here
  LDI Y, 0
  SET output_name, X, Y
  RTS
@no_dot: ; "Name" makes "Name.app"
  IFLT Y, NAME_BYTES - 4, @add
  LDI Y, NAME_BYTES - 5
@add:
  LDI X, 0
@letter:
  GET Z, extension, X
  SET output_name, Y, Z
  ADI X, 1
  ADI Y, 1
  IFNZ Z, @letter
  RTS

;------------------------------------ Keys ------------------------------------

key:
  IFEQ Y, KEY_ESCAPE, studio
  LOAD X, finished
  IFEQ X, 1, loop
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  GOTO loop
@up:
  LOAD X, selected
  IFEQ X, 0, loop
  SUI X, 1
  GOTO select
@down:
  LOAD X, selected
  ADI X, 1
  LOAD Y, error_count
  IFLESS X, Y, select
  GOTO loop

select: ; Error X
  PSH X
  INT DRAW_BEGIN
  CALL invert_error
  POP X
  STORE selected, X
  CALL invert_error
  CALL draw_file
  INT DRAW_END
  GOTO loop

click: ; Row Z
  LOAD X, finished
  IFEQ X, 1, loop
  IFLT Z, LIST_TOP, loop
  SUI Z, LIST_TOP
  LDI X, 0
@row:
  IFLT Z, LIST_ROW, @found
  SUI Z, LIST_ROW
  ADI X, 1
  GOTO @row
@found:
  LOAD Y, error_count
  IFLESS X, Y, @error
  GOTO loop
@error:
  LOAD Y, selected
  EOR Y, X
  IFEQ Y, 0, go_to_error ; The second click
  GOTO select

control: ; Button Y
  LOAD X, finished
  IFEQ X, 1, @built
  IFEQ Y, 0, go_to_error
  GOTO studio
@built:
  IFEQ Y, 0, run_program
  IFEQ Y, 1, debug_program

;------------------------------------ After -----------------------------------

studio: ; Studio remembers where it was
  LDI X, JOB_NONE
  STORE studio_job, X
  STORE document, X
open_studio:
  INT DOS_HOME
  TEXT name_apps
  INT FOLDER_OPEN
  TEXT name_studio
  INT RUN
  RTS

go_to_error:
  LOAD X, selected
  CALL error_place
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDM X ; File
  LDI O, 2
  LDM Y ; Line
  LDI O, 3
  LDM Z
  LDI O, 0
  STORE2 studio_line
  CALL place_of_file
  LOAD M, files_page
  LDR N, Z
  ADI N, FILE_LIBRARY
  LDM X
  IFNZ X, @library
  LDI Y, 0
@name:
  LOAD M, files_page
  LDR N, Z
  LDR O, Y
  LDM X
  LDI O, 0
  SET document, Y, X
  ADI Y, 1
  IFLT Y, NAME_BYTES, @name
  PUT studio_job, JOB_ERROR
  GOTO open_studio
@library:
  TEXT text_library
  LDI X, 0
  INT ASK
  GOTO loop

debug_program:
  INT DOS_HOME
  TEXT name_studio
  INT FOLDER_OPEN
  CALL output_to_document
  TEXT name_debugger
  INT RUN
  TEXT text_no_debugger
  LDI X, 0
  INT ASK
  GOTO studio

output_to_document:
  LDI Y, 0
@name:
  GET X, output_name, Y
  SET document, Y, X
  ADI Y, 1
  IFLT Y, NAME_BYTES, @name
  RTS

; Starts it. Studio comes back after that: the desktop starts it if shell_return is
; 1.
run_program:
  PUT shell_return, 1
  PUT studio_job, JOB_NONE
  CALL project_folder
  IFNZ X, @problem
  TEXT output_name
  INT FILE_OPEN
  IFNZ X, @problem
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @problem
  INT FILE_CLOSE
  LOAD2 line_bits
  IFEQ Y, 'P', @dos
  CALL project_folder
  TEXT output_name
  INT RUN
@problem:
  PUT shell_return, 0
  TEXT text_no_run
  LDI X, 0
  INT ASK
  GOTO studio
@dos:
  TEXT output_name
  CALL run_dos_program
  GOTO @problem

.INC "../Apps/rundos.asm"

;----------------------------------- Debugger ---------------------------------

; Writes the files, the lines and the names to the file "Debug" in the folder of
; Studio08, see Studio08.txt
write_debug:
  INT DOS_HOME
  TEXT name_studio
  INT FOLDER_OPEN
  IFNZ X, @end
  TEXT name_debug
  INT FILE_DELETE
  LDI X, TYPE_DATA
  TEXT name_debug
  INT FILE_CREATE
  IFNZ X, @end
  CALL write_start
  LDI Y, 0 ; The name of the program, 32 bytes
@program:
  LDI X, 0
  IFLT Y, NAME_BYTES, @letter
  GOTO @put
@letter:
  GET X, output_name, Y
@put:
  CALL write_byte
  ADI Y, 1
  IFLT Y, 32, @program
  LOAD X, output_first
  CALL write_byte
  LOAD X, output_first + 1
  CALL write_byte
  LOAD X, debug_count
  CALL write_byte
  LDI X, 0 ; The rest of 512 bytes
  LDI Y, 512 - 35 - 256
@header:
  CALL write_byte
  SUI Y, 1
  IFNZ Y, @header
@header_2:
  CALL write_byte
  ADI Y, 1
  IFNZ Y, @header_2
  LDI Y, files >> 8 ; 16 files with 32 bytes
  LDI Z, 0
@file:
  LDR M, Y
  LDR N, Z
  LDM X
  CALL write_byte
  ADI Z, 1
  IFNZ Z, @file
  ADI Y, 1
  IFEQ Y, (files >> 8) + 1, @file

  LDI X, 0 ; The lines, a page for 51 of them
@page:
  STORE index, X
  LOAD Y, debug_count
  IFSAME X, Y, @lines_end
  GET Y, debug_pages, X
  LDI Z, 0
@line_byte:
  LOAD X, debug_page
  EOR X, Y
  IFNZ X, @used
  LOAD X, debug_low
  IFLESS Z, X, @used
  LDI X, 0 ; The last page is not full
  GOTO @line_put
@used:
  CALL store_read
@line_put:
  CALL write_byte
  ADI Z, 1
  IFNZ Z, @line_byte
  LOAD X, index
  ADI X, 1
  GOTO @page
@lines_end:

  LDI X, 0 ; The global names: value, 1 for a label, length, letters
@list:
  STORE index, X
  GET Y, heads, X
  LDI M, (heads >> 8) + 1
  LDR N, X
  LDM Z
@name:
  IFEQ Y, 0, @list_end
  PSH Y
  PSH Z
  ADI Z, ENTRY_TEXT
  CALL store_read
  IFEQ X, '!', @skip
  IFEQ X, '.', @skip
  IFLT X, $80, @write
@skip:
  POP Z
  POP Y
  GOTO @next
@write:
  SUI Z, ENTRY_TEXT - ENTRY_VALUE - 1
  CALL store_read
  CALL write_byte
  ADI Z, 1
  CALL store_read
  CALL write_byte
  ADI Z, 1
  CALL store_read
  LDI M, 1
  AND X, M
  CALL write_byte
  ADI Z, 1
  CALL store_read
  CALL write_byte
@name_letter:
  PSH X
  ADI Z, 1
  CALL store_read
  CALL write_byte
  POP X
  SUI X, 1
  IFNZ X, @name_letter
  POP Z
  POP Y
@next:
  PSH Y
  CALL store_read
  LDR M, X
  PSH M
  ADI Z, 1
  CALL store_read
  LDR Z, X
  POP X
  POP Y
  LDR Y, X
  GOTO @name
@list_end:
  LOAD X, index
  ADI X, 1
  IFNZ X, @list
  LDI X, 0
  LDI Z, 4
@last:
  CALL write_byte
  SUI Z, 1
  IFNZ Z, @last
  CALL write_end
  INT FILE_CLOSE
@end:
  RTS

;----------------------------------- Errors -----------------------------------

draw_errors:
  WRITE 2, 5, text_errors
  LDI X, 0
@error:
  STORE index, X
  CALL draw_error
  LOAD X, index
  ADI X, 1
  LOAD Y, error_count
  IFLESS X, Y, @error
  CALL invert_error
  GOTO draw_file

; Error index: its line, what it is, the name
draw_error:
  LOAD X, index
  CALL error_row
  LDI X, 1
  INT SET_CURSOR
  LOAD X, index
  CALL error_place
  STORE2 error_at
  LDR M, Y
  LDR N, Z
  LDI O, 2
  LDM Y
  LDI O, 3
  LDM Z
  LDI O, 0
  INT DRAW_NUMBER
  LOAD X, index
  CALL error_row
  LDI X, 6
  INT SET_CURSOR
  LOAD2 error_at
  LDR M, Y
  LDR N, Z
  LDM X
  TEXT error_texts
@find:
  SUI X, 1
  IFEQ X, 0, @print
  PSH X
@letter:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFNZ X, @letter
  POP X
  GOTO @find
@print:
  INT DRAW_TEXT
  LOAD2 error_at
  ADI Z, 4
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  LDI X, ' '
  INT DRAW_CHAR
  LOAD2 error_at ; What fits in the window
  ADI Z, 4
  LDI O, 13
  LDR M, Y
  LDR N, Z
  LDI X, 0
  STM X
  LDI O, 0
  LDM X ; "!" is before the names of instructions in the memory
  IFEQ X, '!', @instruction
  LDI X, 0
@instruction:
  IFEQ X, 0, @name
  ADI Z, 1
@name:
  INT DRAW_TEXT
@end:
  RTS

error_row: ; Y = pixel row of error X
  LDR Y, X
  SHL Y
  SHL Y
  ADD Y, X
  SHL Y
  ADI Y, LIST_TOP + 1
  RTS

invert_error: ; The selected one
  LOAD X, selected
  CALL error_row
  SUI Y, 1
  STORE box_row, Y
  PUT box_col, 1
  PUT box_w, 38
  PUT box_h, LIST_ROW
  INT DRAW_INVERT
  RTS

draw_file: ; Name of the file of the selected error
  WRITE 18, 5, text_in
  LOAD X, selected
  CALL error_place
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDM X
  LDI O, 0
  CALL place_of_file
  LOAD Y, files_page
  LDI X, 0
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @spaces
  PSH Y
  PSH Z
  INT DRAW_CHAR
  POP Z
  POP Y
  ADI Z, 1
  GOTO @next
@spaces:
  LDI X, 31 ; It starts at 32
  AND Z, X
@space:
  IFLT Z, 18, @more
  RTS
@more:
  PSH Z
  LDI X, ' '
  INT DRAW_CHAR
  POP Z
  ADI Z, 1
  GOTO @space

error_texts:
  .DEF "Unknown name:", 0
  .DEF "Used twice:", 0
  .DEF "Unknown instruction:", 0
  .DEF "The value is wrong", 0
  .DEF "A value is missing", 0
  .DEF "This is a register:", 0
  .DEF "A register is needed", 0
  .DEF "The number is wrong", 0
  .DEF "Does not fit in a byte", 0
  .DEF "Division by 0", 0
  .DEF "The shift is wrong", 0
  .DEF "Too many operands", 0
  .DEF "Not enough operands", 0
  .DEF "The text has no end", 0
  .DEF "Unknown code after \\", 0
  .DEF "The address is wrong", 0
  .DEF "The address is used twice", 0
  .DEF "The value must be known", 0
  .DEF "Too deep", 0
  .DEF "Cannot open:", 0
  .DEF "Not possible in a macro", 0
  .DEF ".CAM is missing or extra", 0
  .DEF "The line is too long", 0
  .DEF "The program is too big", 0
  .DEF "The disk is full or bad", 0
  .DEF "Two labels in a line", 0
  .DEF "The name is wrong:", 0
  .DEF "Too many files:", 0
