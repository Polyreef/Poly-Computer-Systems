; Disk maker - Puts an app on a floppy disk with its own setup, a part of Studio08
;
; Studio gives the main file of the project in document, the program is the same
; without ".asm". The disk will contain:
;
;   Install       app_setup.asm
;   Setup data    What it has to know, see setup_data.asm
;   Read me       The one from the project, or a short one
;   Desk08\Apps, Desk08\Documents
;                 The app and the other files. A program for DOS and its files are
;                 in a folder with its name.

.INC "../Desk08/desk08.asm"
.INC "../Apps/decimal_names.asm"
.INC "setup_data.asm"

buffer         = $7800 ; For copying, until the end of the memory
BUFFER_SECTORS = 16

MAX_FILES = 32
ROWS      = 7
LIST_ROW  = 46
FILE_TYPE = 21 ; In a record of the list, after the name
FILE_K    = 22
FILE_MARK = 23 ; 1: it will be on the disk
MAX_K     = 200 ; Setup counts in one byte

LABEL_LENGTH = 12

; Folders for select_folder
IN_PROJECT   = 0
IN_STUDIO    = 1
ON_DISK      = 2
ON_DISK_APP  = 3 ; Where the program is
ON_DISK_DATA = 4 ; And the other files

; Go to addr if a < b, both are registers
.MAC LESS a, b, addr
  POINT addr
  JLR a, b
.CAM

  APP 0, APP_NO_FILES
  .DEF %00000000, %00000000, %00000000
  .DEF %00111111, %11111111, %11111000
  .DEF %00100100, %00000000, %10010100
  .DEF %00100100, %00000110, %10010010
  .DEF %00100100, %00000110, %10010010
  .DEF %00100100, %00000110, %10010010
  .DEF %00100100, %00000000, %10010010
  .DEF %00100111, %11111111, %10000010
  .DEF %00100000, %00000000, %00000010
  .DEF %00100000, %00001000, %00000010
  .DEF %00100000, %00001000, %00000010
  .DEF %00101111, %11001001, %11111010
  .DEF %00101000, %00101010, %00001010
  .DEF %00101000, %00011100, %00001010
  .DEF %00101000, %00001000, %00001010
  .DEF %00101000, %00000000, %00001010
  .DEF %00101000, %00000000, %00001010
  .DEF %00101000, %00000000, %00001010
  .DEF %00111111, %11111111, %11111110
  .DEF %00000000, %00000000, %00000000
  APP_BEGIN

  LDI X, 0
  STORE target, X
  STORE file_count, X
  STORE chosen, X
  STORE top, X
  STORE busy, X
  CALL find_program
  IFEQ X, 0, @found
  LDI X, 0
  INT ASK ; Y:Z is what is missing
  RTS
@found:
  CALL list_files
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_CONTROL, control
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_MENU, @menu
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop
@menu: ; There is only one
  LDR Y, Z
  IFLT Y, 3, control
quit:
  RTS

control: ; Button Y
  IFEQ Y, 0, change_title
  IFEQ Y, 1, change_drive
  GOTO make_disk

change_title:
  LDI Z, 0
@copy:
  GET X, data + SETUP_TITLE, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @copy
  TEXT text_ask_title
  INT INPUT
  IFEQ X, 0, loop
  LOAD X, input_text
  IFEQ X, 0, loop
  LDI Z, 0
@back:
  GET X, input_text, Z
  SET data + SETUP_TITLE, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @back
redraw:
  TEXT window
  INT WINDOW_REDRAW
  GOTO loop

change_drive:
  LOAD X, target
  LDI Y, 1
  EOR X, Y
  STORE target, X
  ADI X, 'A'
  STORE text_letter, X
  STORE text_warning_letter, X
  STORE text_ready_letter, X
  GOTO redraw

key: ; Y = key
  IFEQ Y, KEY_ESCAPE, quit
  IFEQ Y, ' ', toggle
  LOAD X, chosen
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  GOTO loop
@up:
  IFEQ X, 0, loop
  SUI X, 1
  GOTO choose
@down:
  ADI X, 1

choose: ; File X
  LOAD Y, file_count
  LESS X, Y, @there
  GOTO loop
@there:
  STORE chosen, X
  LOAD Y, top
  LESS X, Y, @scroll
  SUB X, Y
  IFLT X, ROWS, redraw
  LOAD X, chosen
  SUI X, ROWS - 1
@scroll:
  STORE top, X
  GOTO redraw

click: ; Row Z
  IFLT Z, LIST_ROW, loop
  SUI Z, LIST_ROW
  LDI X, 0
@row:
  IFLT Z, 10, @found
  SUI Z, 10
  ADI X, 1
  GOTO @row
@found:
  IFLT X, ROWS, @inside
  GOTO loop
@inside:
  LOAD Y, top
  ADD X, Y
  LOAD Y, file_count
  LESS X, Y, @there
  GOTO loop
@there:
  STORE chosen, X

toggle:
  LOAD X, file_count
  IFEQ X, 0, loop
  LOAD X, chosen
  CALL record
  LDR M, Y
  LDR N, Z
  LDI O, FILE_MARK
  LDM X
  LDI Y, 1
  EOR X, Y
  STM X
  LDI O, 0
  GOTO redraw

;------------------------------------ Files -----------------------------------

; The program of the project -> data. X is 0 if it is there, or Y:Z = the problem
find_program:
  LDI Y, 0
  LDI X, $FF
  STORE last_dot, X
@next:
  GET X, document, Y
  SET data + SETUP_NAME, Y, X
  IFEQ X, 0, @end
  IFEQ X, '.', @dot
@step:
  ADI Y, 1
  IFLT Y, NAME_BYTES, @next
@dot:
  STORE last_dot, Y
  GOTO @step
@end:
  IFEQ Y, 0, @no_project
  LOAD Y, last_dot
  IFEQ Y, $FF, @no_project
  LDI X, 0
  SET data + SETUP_NAME, Y, X
  STORE document, X
  LDI Z, 0 ; The first title is the same
@title:
  GET X, data + SETUP_NAME, Z
  SET data + SETUP_TITLE, Z, X
  ADI Z, 1
  IFNZ X, @title

  CALL document_folder
  IFNZ X, @no_program
  TEXT data + SETUP_NAME
  INT FILE_OPEN
  IFNZ X, @no_program
  LOAD2 FILE_SIZE
  CALL size_in_k
  STORE program_k, X
  CALL to_buffer
  LDI X, 1
  INT FILE_READ
  IFNZ X, @no_program
  PUT data, SETUP_SIGN
  LOAD X, buffer
  IFEQ X, 'D', @desk08
  IFEQ X, 'P', @dos
@no_program:
  TEXT text_no_program
  LDI X, 1
  RTS
@no_project:
  TEXT text_no_project
  LDI X, 1
  RTS
@desk08:
  PUT data + SETUP_KIND, SETUP_DESK08
  LOAD X, buffer + APP_BANKS
  GOTO @banks
@dos:
  PUT data + SETUP_KIND, SETUP_DOS
  LOAD X, buffer + 3 ; K -> banks
  SHR X
  SHR X
  SHR X
@banks:
  STORE data + SETUP_BANKS, X
  LDI X, 0
  RTS

; X = K of FILE_SIZE, rounded up, 255 if it is more
size_in_k:
  LOAD X, FILE_SIZE
  IFNZ X, @much
  LOAD X, FILE_SIZE + 1
  LOAD Z, FILE_SIZE + 2
  GOTO k_from_bytes
@much:
  LDI X, 255
  RTS

k_from_bytes: ; X:Z = bytes
  LDI Y, 3
  AND Y, X
  IOR Y, Z
  SHR X
  SHR X
  IFEQ Y, 0, @whole
  ADI X, 1
@whole:
  RTS

; The other files of the project, except those that only Studio needs
list_files:
  CALL document_folder
  IFNZ X, @end
  INT FOLDER_FIRST
@next:
  IFNZ X, @end
  LOAD X, file_count
  IFEQ X, MAX_FILES, @end
  CALL is_wanted
  IFEQ X, 0, @skip
  LOAD X, file_count
  CALL record
  STORE2 address
  LDI Z, 0
@name:
  GET X, FILE_ENTRY, Z
  CALL put_record
  ADI Z, 1
  IFLT Z, FILE_TYPE + 1, @name
  LOAD X, FILE_ENTRY + ENTRY_SIZE
  LDI Y, 255
  IFNZ X, @size
  LOAD X, FILE_ENTRY + ENTRY_SIZE + 1
  LOAD Z, FILE_ENTRY + ENTRY_SIZE + 2
  CALL k_from_bytes
  LDR Y, X
@size:
  LDR X, Y
  LDI Z, FILE_K
  CALL put_record
  LDI X, 0
  LDI Z, FILE_MARK
  CALL put_record
  LOAD X, file_count
  ADI X, 1
  STORE file_count, X
@skip:
  INT FOLDER_NEXT
  GOTO @next
@end:
  RTS

put_record: ; Byte Z of the record at address = X, Z does not change
  PSH X
  LOAD X, address
  LOAD N, address + 1
  LDR M, X
  POP X
  LDR O, Z
  STM X
  LDI O, 0
  RTS

; X is 0 if FILE_ENTRY is a folder, a source file, the program, "Project" or
; "Read me"
is_wanted:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, @no
  TEXT data + SETUP_NAME
  CALL is_entry
  IFNZ X, @no
  TEXT name_project
  CALL is_entry
  IFNZ X, @no
  TEXT name_readme
  CALL is_entry
  IFNZ X, @no
  LDI Z, 0
@find: ; Does it end with ".asm"?
  GET X, FILE_ENTRY, Z
  IFEQ X, 0, @yes
  IFEQ X, '.', @dot
@step:
  ADI Z, 1
  GOTO @find
@dot:
  LDI Y, 0
@compare:
  GET X, name_extension, Y
  STORE letter, X
  LDR X, Z
  ADD X, Y
  GET X, FILE_ENTRY, X
  LOAD N, letter
  LDR O, N
  EOR X, O
  LDI O, 0
  IFNZ X, @step
  LOAD X, letter
  ADI Y, 1
  IFNZ X, @compare
@no:
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS

is_entry: ; X is not 0 if the name at Y:Z is that of FILE_ENTRY
  STORE2 address
  LDI Z, 0
@next:
  LOAD X, address
  LOAD N, address + 1
  LDR M, X
  LDR O, Z
  LDM Y
  LDI O, 0
  GET X, FILE_ENTRY, Z
  EOR X, Y
  IFNZ X, @no
  ADI Z, 1
  IFNZ Y, @next
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS

record: ; Y:Z = record X
  LDR Y, X
  SHR Y
  SHR Y
  SHR Y
  ADI Y, files >> 8
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

;----------------------------------- The disk ---------------------------------

make_disk:
  LOAD X, program_k ; Is it too much?
  STORE total_k, X
  LDI X, 0
@add:
  STORE index, X
  LOAD Y, file_count
  LESS X, Y, @more
  LOAD X, total_k
  IFLT X, MAX_K + 1, @fits
@too_much:
  TEXT text_too_much
  GOTO @message
@more:
  CALL record
  STORE2 address
  LDR M, Y
  LDR N, Z
  LDI O, FILE_MARK
  LDM X
  LDI O, FILE_K
  LDM Y
  LDI O, 0
  IFEQ X, 0, @not_marked
  LOAD X, total_k
  ADD X, Y
  LESS X, Y, @too_much
  STORE total_k, X
@not_marked:
  LOAD X, index
  ADI X, 1
  GOTO @add

@fits:
  TEXT text_warning
  LDI X, 1
  INT ASK
  IFEQ X, 0, loop
  PUT busy, 1
  TEXT text_formatting
  CALL show_status
  LDI Z, 0 ; The label is shorter than the title
@label:
  GET X, data + SETUP_TITLE, Z
  SET disk_label, Z, X
  ADI Z, 1
  IFLT Z, LABEL_LENGTH, @label
  LOAD X, target
  TEXT disk_label
  CALL disk_format
  IFNZ X, @failed
  CALL write_disk
  IFNZ X, @failed
  PUT busy, 0
  TEXT window
  INT WINDOW_REDRAW
  TEXT text_ready
@message:
  LDI X, 0
  INT ASK
  GOTO loop
@failed:
  PSH X
  PUT busy, 0
  TEXT window
  INT WINDOW_REDRAW
  POP X
  TEXT text_disk_full
  IFEQ X, FILE_FULL, @message
  TEXT text_no_setup
  IFEQ X, FILE_NOT_FOUND, @message
  TEXT text_disk_error
  GOTO @message

write_disk: ; X = FILE_...
  CALL make_folders
  IFNZ X, @end

  ; Setup
  TEXT name_setup
  STORE2 source_name
  TEXT name_install
  STORE2 target_name
  LDI Y, IN_STUDIO
  LDI Z, ON_DISK
  CALL copy_file
  IFNZ X, @end
  CALL write_data
  IFNZ X, @end
  CALL write_readme
  IFNZ X, @end

  ; The program
  TEXT data + SETUP_NAME
  STORE2 source_name
  STORE2 target_name
  LDI Y, IN_PROJECT
  LDI Z, ON_DISK_APP
  CALL copy_file
  IFNZ X, @end

  LDI X, 0
@file:
  STORE index, X
  LOAD Y, file_count
  LESS X, Y, @more
  LDI X, 0
@end:
  RTS
@more:
  CALL record
  STORE2 source_name
  STORE2 target_name
  LDR M, Y
  LDR N, Z
  LDI O, FILE_MARK
  LDM X
  LDI O, 0
  IFEQ X, 0, @next
  LDI Y, IN_PROJECT
  LDI Z, ON_DISK_DATA
  CALL copy_file
  IFNZ X, @end
@next:
  LOAD X, index
  ADI X, 1
  GOTO @file

make_folders:
  LOAD X, target
  INT FILE_MOUNT
  IFNZ X, @end
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @dos
  TEXT name_desk08
  INT FOLDER_CREATE
  IFNZ X, @end
  TEXT name_desk08
  INT FOLDER_OPEN
  IFNZ X, @end
  TEXT name_apps
  INT FOLDER_CREATE
  IFNZ X, @end
  TEXT name_documents
  GOTO @create
@dos:
  TEXT data + SETUP_NAME
@create:
  INT FOLDER_CREATE
@end:
  RTS

select_folder: ; X = IN_... or ON_..., the result is FILE_...
  IFEQ X, IN_PROJECT, document_folder
  IFEQ X, IN_STUDIO, @studio
  STORE wanted_folder, X
  LOAD X, target
  INT FILE_MOUNT
  IFNZ X, @end
  LOAD X, wanted_folder
  IFEQ X, ON_DISK, @main
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @dos
  TEXT name_desk08
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD X, wanted_folder
  TEXT name_apps
  IFEQ X, ON_DISK_APP, @open
  TEXT name_documents
@open:
  INT FOLDER_OPEN
@end:
  RTS
@main:
  LDI X, 0
  RTS
@dos:
  TEXT data + SETUP_NAME
  GOTO @open
@studio:
  INT DOS_HOME
  TEXT name_studio
  GOTO @open

; Copies source_name from the folder Y to target_name in the folder Z, X = FILE_...
copy_file:
  STORE source_folder, Y
  STORE target_folder, Z
  TEXT text_copying
  CALL show_status
  LOAD2 target_name
  INT DRAW_TEXT
  LOAD X, source_folder
  CALL select_folder
  IFNZ X, @end
  LOAD2 source_name
  INT FILE_OPEN
  IFNZ X, @end
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  STORE type, X
  INT FILE_SWAP
  LOAD X, target_folder
  CALL select_folder
  IFNZ X, @end
  LOAD X, type
  LOAD2 target_name
  INT FILE_CREATE
  IFNZ X, @end
@part:
  INT FILE_SWAP
  LOAD X, FILE_SIZE + 5 ; What is left, see file_left in file08.asm
  LOAD Y, FILE_SIZE + 6
  LOAD Z, FILE_SIZE + 7
  IFNZ X, @full
  IFLT Y, BUFFER_SECTORS * 2, @amount
@full:
  LDI Y, BUFFER_SECTORS * 2
  LDI Z, 0
@amount:
  STORE2 amount
  CALL to_buffer
  LDI X, BUFFER_SECTORS
  INT FILE_READ
  PSH X
  INT FILE_SWAP
  POP X
  IFEQ X, FILE_END, @complete
  IFNZ X, @end
  CALL to_buffer
  LOAD2 amount
  INT FILE_WRITE
  IFEQ X, 0, @part
@end:
  RTS
@complete:
  INT FILE_CLOSE
  RTS

to_buffer:
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, buffer & $FF
  RTS

write_data: ; "Setup data"
  LDI X, ON_DISK
  CALL select_folder
  IFNZ X, @end
  LDI X, TYPE_DATA
  TEXT name_data
  INT FILE_CREATE
  IFNZ X, @end
  PUT IO_ADDR_H, data >> 8
  PUT IO_ADDR_L, data & $FF
  LDI Y, 0
  LDI Z, SETUP_BYTES
  INT FILE_WRITE
  IFNZ X, @end
  INT FILE_CLOSE
@end:
  RTS

; The text that Setup shows: "Read me" of the project, or only one line
write_readme:
  TEXT name_readme
  STORE2 source_name
  STORE2 target_name
  LDI Y, IN_PROJECT
  LDI Z, ON_DISK
  CALL copy_file
  IFEQ X, FILE_NOT_FOUND, @new
  RTS
@new:
  LDI X, ON_DISK
  CALL select_folder
  IFNZ X, @end
  LDI X, TYPE_TEXT
  TEXT name_readme
  INT FILE_CREATE
  IFNZ X, @end
  PUT IO_ADDR_H, default_readme >> 8
  PUT IO_ADDR_L, default_readme & $FF
  LDI Y, 0
  LDI Z, default_end - default_readme
  INT FILE_WRITE
  IFNZ X, @end
  INT FILE_CLOSE
@end:
  RTS

;----------------------------------- Drawing ----------------------------------

show_status: ; The text at Y:Z, under the list
  PSH Y
  PSH Z
  BOX 1, 116, 34, 10
  LDI X, FILL_WHITE
  INT DRAW_FILL
  LDI X, 2
  LDI Y, 117
  INT SET_CURSOR
  POP Z
  POP Y
  INT DRAW_TEXT
  RTS

draw:
  WRITE 2, 4, text_program
  TEXT data + SETUP_NAME
  INT DRAW_TEXT
  LOAD X, data + SETUP_KIND
  TEXT text_for_desk08
  IFEQ X, SETUP_DESK08, @kind
  TEXT text_for_dos
@kind:
  INT DRAW_TEXT
  WRITE 2, 14, text_title
  TEXT data + SETUP_TITLE
  INT DRAW_TEXT
  WRITE 2, 24, text_drive
  WRITE 2, 36, text_others
  LOAD X, file_count
  IFNZ X, @list
  WRITE 4, LIST_ROW, text_none
  RTS
@list:
  LOAD X, busy
  IFNZ X, @rows
  WRITE 2, 117, text_hint
@rows:
  LDI X, 0
@row:
  STORE drawn, X
  LOAD Y, top
  ADD X, Y
  LOAD Y, file_count
  LESS X, Y, @there
  RTS
@there:
  CALL record
  STORE2 drawn_from
  LDI X, 2
  CALL @pixel_row
  INT SET_CURSOR
  LOAD2 drawn_from
  LDR M, Y
  LDR N, Z
  LDI O, FILE_MARK
  LDM X
  LDI O, 0
  ADI X, CHAR_UNCHECKED ; CHAR_CHECKED is the next one
  INT DRAW_CHAR
  LDI X, ' '
  INT DRAW_CHAR
  LOAD2 drawn_from
  INT DRAW_TEXT
  LDI X, 27
  CALL @pixel_row
  INT SET_CURSOR
  LOAD2 drawn_from
  LDR M, Y
  LDR N, Z
  LDI O, FILE_K
  LDM Z
  LDI O, 0
  LDI Y, 0
  INT DRAW_NUMBER
  LDI X, 'K'
  INT DRAW_CHAR
  LOAD X, drawn
  LOAD Y, top
  ADD X, Y
  LOAD Y, chosen
  POINT @chosen
  JER X, Y
@next:
  LOAD X, drawn
  ADI X, 1
  IFLT X, ROWS, @row
  RTS
@chosen:
  CALL @pixel_row
  SUI Y, 1
  STORE box_row, Y
  PUT box_col, 1
  PUT box_w, 33
  PUT box_h, 10
  INT DRAW_INVERT
  GOTO @next
@pixel_row: ; Y, X does not change
  LOAD Z, drawn
  LDR Y, Z
  SHL Y
  SHL Y
  ADD Y, Z
  SHL Y
  ADI Y, LIST_ROW
  RTS

.INC "../Apps/document.asm"
.INC "../Common08/file08.asm"
.INC "../Common08/format08.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 2, 20, 36, 166, FLAG_CLOSE, text_maker, draw, controls
controls:
  CONTROL CONTROL_BUTTON, 2, 134, 9, text_title_button
  CONTROL CONTROL_BUTTON, 12, 134, 9, text_drive_button
  CONTROL CONTROL_BUTTON, 22, 134, 11, text_make
  .DEF CONTROL_END

menus:
  .DEF "Disk", 0, "Title...", 0, "Other drive", 0, "Make disk", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF 0

text_maker:        .DEF "Disk maker", 0
text_title_button: .DEF "Title", 0
text_drive_button: .DEF "Drive", 0
text_make:         .DEF "Make disk", 0
text_program:      .DEF "Program: ", 0
text_for_desk08:   .DEF " (Desk08)", 0
text_for_dos:      .DEF " (DOS)", 0
text_title:        .DEF "Title:   ", 0
text_drive:        .DEF "Drive:   "
text_letter:       .DEF "A", 0
text_others:       .DEF "Other files for the disk:", 0
text_none:         .DEF "None", 0
text_hint:         .DEF "Space or a click selects them.", 0
text_formatting:   .DEF "Formatting the disk...", 0
text_copying:      .DEF "Writing ", 0

text_ask_title:  .DEF "Title of the app:", 0
text_no_project: .DEF "Start this from Studio, with\nthe app open.", 0
text_no_program: .DEF "The program is not there.\nBuild it first, with F8.", 0
text_warning:    .DEF "Everything on the disk in\ndrive "
text_warning_letter: .DEF "A will be deleted.", 0
text_ready:      .DEF "The disk is ready. In DOS:\n"
text_ready_letter: .DEF "A:, then INSTALL", 0
text_too_much:   .DEF "These files are too long for\none disk.", 0
text_disk_full:  .DEF "The disk is full.", 0
text_disk_error: .DEF "The disk cannot be written.\nIs it in the drive?", 0
text_no_setup:   .DEF "A file is missing. Install\nStudio08 again.", 0

default_readme:
  .DEF "This app was made with Studio08.\n"
default_end:

name_studio:    .DEF "Studio", 0
name_setup:     .DEF "App setup", 0
name_install:   .DEF "Install", 0
name_data:      .DEF "Setup data", 0
name_readme:    .DEF "Read me", 0
name_project:   .DEF "Project", 0
name_extension: .DEF ".asm", 0
name_desk08:    .DEF "Desk08", 0
name_apps:      .DEF "Apps", 0
name_documents: .DEF "Documents", 0

;------------------------------------ Data ------------------------------------

target:        .RES 1 ; Drive
busy:          .RES 1
file_count:    .RES 1
chosen:        .RES 1
top:           .RES 1
drawn:         .RES 1
drawn_from:    .RES 2
index:         .RES 1
letter:        .RES 1
last_dot:      .RES 1
type:          .RES 1
program_k:     .RES 1
total_k:       .RES 1
address:       .RES 2
amount:        .RES 2
source_name:   .RES 2
target_name:   .RES 2
source_folder: .RES 1
target_folder: .RES 1
wanted_folder: .RES 1
data:          .RES SETUP_BYTES
disk_label:    .RES LABEL_LENGTH + 1

pages:
  .ORG ((pages + $FF) >> 8) * $100
files: .RES MAX_FILES * 32
program_end:
  .RES buffer - program_end ; An error here means that it is too long
