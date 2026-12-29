; DOS08 - INSTALL [drive:]
;
; This program is on every disk with something to install. It copies the folders
; that are next to it, C is the drive if there is no other.
;
; A folder contains a program with the same name, so DOS finds it: Games\Games.
; If there is no such program, the files belong to one that is already
; installed, for example more levels of a game.

.INC "dos08.asm"

names      = $3800 ; The folders, 32 bytes for each
MAX_NAMES  = 32
HIGH_START = 32 ; K of the main memory, it is the same everywhere

DOS_PROGRAM 32, 0

  LOAD X, dos_arguments
  IFEQ X, 0, @hard_drive
  CALL get_drive
  IFEQ X, $FF, @end
  GOTO @drive
@hard_drive:
  LDI X, DRIVE_C
@drive:
  STORE target, X
  ADI X, 'A'
  STORE text_letter, X
  LOAD X, target
  LOAD Y, dos_home
  POINT @same
  JER X, Y
  CALL open_target
  IFNZ X, say_error

  CALL find_names
  IFNZ X, say_error
  PUT current, 0
@next:
  LOAD X, current
  LOAD Y, name_count
  POINT @install
  JLR X, Y
@end:
  RTS
@same:
  TEXT text_same
  GOTO say_line

@install:
  CALL point_name
  STORE2 name
  CALL check_program
  IFNZ X, say_error
  LOAD X, wanted
  IFEQ X, 0, @skip
  LOAD2 name
  CALL copy_folder
  IFNZ X, @failed
  LOAD2 name
  INT PRINT
  LOAD X, is_program
  IFEQ X, 0, @added
  SAY text_installed
  LOAD2 name
  CALL say_line
  GOTO @skip
@added:
  TEXT text_added
  CALL say_line
@skip:
  LOAD X, current
  ADI X, 1
  STORE current, X
  GOTO @next
@failed:
  CALL say_error
  TEXT text_incomplete
  GOTO say_line

; Decides if the folder at name can be installed, wanted is not 0 if the user
; wants it. X = FILE_...
check_program:
  PUT wanted, 0
  STORE is_program, X
  CALL open_source
  LOAD2 name
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD2 name
  INT FILE_OPEN
  IFEQ X, FILE_NOT_FOUND, @part
  IFNZ X, @end
  CALL buffer_address
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  PUT is_program, 1

  ; The user can move the disk to another computer, so it is only a warning
  LOAD X, SYS_BANKS
  SHL X ; Banks -> K
  SHL X
  SHL X
  LOAD Y, copy_buffer + 3
  POINT @no_memory
  JLR X, Y
@ask:
  SAY text_install
  LOAD2 name
  INT PRINT
  TEXT text_on_drive
  CALL ask
  STORE wanted, X
  LDI X, FILE_OK
@end:
  RTS

@no_memory:
  LOAD2 name
  INT PRINT
  SAY text_needs
  LOAD X, copy_buffer + 2
  LOAD Y, copy_buffer + 3
  ADD X, Y
  INT PRINT_NUMBER
  SAY text_has
  LOAD X, SYS_BANKS
  SHL X
  SHL X
  SHL X
  ADI X, HIGH_START
  INT PRINT_NUMBER
  TEXT text_will_not
  CALL say_line
  GOTO @ask

@part: ; Its program has to be there already
  CALL open_target
  IFNZ X, @end
  LOAD2 name
  INT FOLDER_OPEN
  IFEQ X, 0, @search
  GOTO @missing
@search:
  LOAD2 name
  INT FILE_OPEN
  IFNZ X, @missing
  SAY text_install
  SAY text_programs
  LOAD2 name
  INT PRINT
  TEXT text_on_drive
  CALL ask
  STORE wanted, X
  LDI X, FILE_OK
  RTS
@missing:
  SAY text_first
  LOAD2 name
  CALL say_line
  LDI X, FILE_OK
  RTS

; Copies the names of the folders to names, X = FILE_...
find_names:
  CALL open_source
  CALL list_files
  IFNZ X, @end
  PUT name_count, 0
  STORE current, X
@next:
  LOAD X, current
  LOAD Y, file_count
  POINT @more
  JLR X, Y
  LDI X, FILE_OK
@end:
  RTS
@more:
  CALL point_file
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  IFEQ X, TYPE_FOLDER, @folder
@skip:
  LOAD X, current
  ADI X, 1
  STORE current, X
  GOTO @next
@folder:
  LOAD X, name_count
  IFEQ X, MAX_NAMES, @skip
  LOAD2 item
  STORE2 text_from
  LOAD X, name_count
  CALL point_name
  CALL copy_text
  LOAD X, name_count
  ADI X, 1
  STORE name_count, X
  GOTO @skip

; Y:Z = address of name X
point_name:
  CALL point_file
  SUI Y, (files - names) >> 8
  RTS

; For copying.asm
open_source:
  INT DOS_HOME
  RTS

COPY_START     = $4000 ; For copying.asm
BUFFER_SECTORS = 32

open_target:
  LOAD X, target
  INT FILE_MOUNT
  RTS

wanted_file: ; Everything
  LDI X, 1
  RTS

show_file:
  SAY text_file
  LOAD2 item
  GOTO say_line

show_progress:
  RTS

text_file: .DEF "  ", 0

.INC "tools.asm"
.INC "copying.asm"

text_usage:   .DEF "INSTALL [drive:], for example: INSTALL C:", 0
text_same:    .DEF "Install it on another drive, for example: INSTALL C:", 0
text_install: .DEF "Install ", 0
text_programs: .DEF "more files for ", 0
text_on_drive: .DEF " on drive "
text_letter:  .DEF "C?", 0
text_needs:   .DEF " needs ", 0
text_has:     .DEF "K memory, this computer has ", 0
text_will_not: .DEF "K. It will not start here.", 0
text_first:   .DEF "This can only be installed after ", 0
text_installed: .DEF " is installed. To start it, write ", 0
text_added:   .DEF ": the files are installed.", 0
text_incomplete: .DEF "The installation is not complete.", 0

name:       .RES 2
current:    .RES 1
name_count: .RES 1
wanted:     .RES 1
is_program: .RES 1

target: .RES 1 ; Number of the other drive

program_end:
  .RES names - program_end ; An error here means that the program is too long
