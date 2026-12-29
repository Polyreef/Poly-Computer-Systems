; DOS08 - Setup: puts DOS on the hard drive
;
; The disk of DOS starts this with a batch file, Startup. Nothing is written to
; the hard drive before the user decides what to do with it.

.INC "dos08.asm"

TARGET_DRIVE = DRIVE_C

STATUS     = VIDEO + 24 * 80
FULL       = ' ' + $80 ; Characters of the progress bar
EMPTY      = $0F
BAR_LEFT   = 14
BAR_WIDTH  = 50 ; A column is 2 %
BAR_ROW    = 12
FILE_ROW   = 9
OPTION_ROW = 14
OPTION_COL = 6

; What is on the hard drive
STATE_NEW   = 0 ; Not formatted
STATE_FILES = 1
STATE_DOS   = 2

COPY_START     = $4800 ; For copying.asm
BUFFER_SECTORS = 2     ; 1K, so the bar moves often
BOOT_STEPS     = 6     ; The first sectors of the disk count as this many steps

DOS_PROGRAM 32, 0

  PUT target, TARGET_DRIVE
  LOAD X, dos_system
  IFEQ X, TARGET_DRIVE, wrong_disk

welcome:
  TEXT text_welcome
  CALL screen
  TEXT keys_welcome
  CALL status
@key:
  CALL get_key
  IFEQ X, KEY_ENTER, look
  IFEQ X, KEY_ESCAPE, leave
  GOTO @key
wrong_disk:
  TEXT text_wrong_disk
  INT PRINT
  RTS

leave:
  INT CLEAR
  SAY text_left
  RTS

; Finds out what is on the hard drive
look:
  LDI X, TARGET_DRIVE
  INT FILE_MOUNT
  IFEQ X, FILE_NO_FS, @new
  IFNZ X, no_drive
  TEXT name_dos
  INT FOLDER_OPEN
  IFEQ X, 0, @dos
  IFEQ X, FILE_NOT_FOUND, @files
  IFEQ X, FILE_DENIED, @files
  GOTO no_drive
@dos:
  LDI X, STATE_DOS
  GOTO choose
@files:
  LDI X, STATE_FILES
  GOTO choose
@new:
  LDI X, STATE_NEW

; The user decides what happens with the hard drive
choose:
  STORE state, X
  IFEQ X, STATE_DOS, @dos
  IFEQ X, STATE_FILES, @files
  TEXT text_new
  CALL screen
  TEXT option_format
  STORE2 options
  TEXT option_back
  GOTO @ask
@dos:
  TEXT text_dos
  CALL screen
  TEXT option_upgrade
  GOTO @keep
@files:
  TEXT text_files
  CALL screen
  TEXT option_keep
@keep:
  STORE2 options
  TEXT option_erase
@ask:
  STORE2 options + 2
  CALL select_option
  IFEQ X, KEY_ESCAPE, welcome
  LOAD Y, state
  IFEQ Y, STATE_NEW, @new
  IFEQ X, 0, install ; formatting is 0
  TEXT text_warning
  CALL screen
  TEXT option_no
  STORE2 options
  TEXT option_yes
  STORE2 options + 2
  CALL select_option
  IFEQ X, 1, @format
  GOTO look
@new:
  IFEQ X, 1, welcome
@format:
  LDI X, 1
  GOTO install_with

install:
  LDI X, 0

; X is 1 if the hard drive has to be formatted
install_with:
  STORE formatting, X
  LDI X, 0
  STORE bar, X
  STORE bar_rest, X
  STORE total, X
  TEXT text_copying
  CALL screen
  TEXT keys_copying
  CALL status
  CALL draw_bar

  ; The disk is read first, so nothing happens to the hard drive if it is bad
  CALL count_steps
  IFNZ X, failed

  LOAD X, formatting
  IFEQ X, 0, @formatted
  TEXT text_formatting
  CALL show_text
  LDI X, TARGET_DRIVE
  TEXT label
  CALL disk_format
  IFNZ X, failed
@formatted:
  TEXT name_dos
  CALL copy_folder
  IFNZ X, failed
  TEXT text_system
  CALL show_text
  CALL copy_boot
  IFNZ X, failed
  PUT bar, BAR_WIDTH
  CALL draw_bar

  TEXT text_ready
  CALL screen
  TEXT keys_ready
  CALL status
@wait:
  CALL get_key
  IFEQ X, KEY_ENTER, @restart
  GOTO @wait
@restart: ; It would start from the disk again
  LOAD X, dos_system
  STORE DISK_DRIVE, X
  LOAD X, DISK_SIZE_H
  LOAD Y, DISK_SIZE_L
  IOR X, Y
  IFEQ X, 0, @go
  TEXT text_still_there
  CALL status
  GOTO @wait
@go:
  LDI M, 0
  LDI N, 0
  JMP

no_drive:
  TEXT text_no_drive
  GOTO problem

; Shows the error X, the user can try it again
failed:
  STORE result, X
  TEXT text_failed
  CALL screen
  LOAD X, result
  TEXT error_disk
  IFEQ X, FILE_FULL, @full
  IFEQ X, FILE_DENIED, @name
  GOTO @print
@full:
  TEXT error_full
  GOTO @print
@name:
  TEXT error_name
@print:
  INT PRINT
  GOTO problem_keys

problem:
  CALL screen
problem_keys:
  TEXT keys_problem
  CALL status
@key:
  CALL get_key
  IFEQ X, KEY_ENTER, look
  IFEQ X, KEY_ESCAPE, leave
  GOTO @key

;----------------------------------- Screen -----------------------------------

; Clears the screen, then prints the title and the text at Y:Z
screen:
  PSH Y
  PSH Z
  INT CLEAR
  SAY text_title
  PUT column, 0
@line:
  LDI X, $10 ; ─
  INT PUT_CHAR
  LOAD X, column
  ADI X, 1
  STORE column, X
  IFLT X, 80, @line
  POP Z
  POP Y
  INT PRINT
  RTS

; Shows the text at Y:Z in the last row, inverted. PUT_CHAR would scroll at its
; end.
status:
  LDI X, 0
@next:
  STORE column, X
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @fill
  CALL @put
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  LOAD X, column
  ADI X, 1
  GOTO @next
@fill:
  LDI X, ' '
  CALL @put
  LOAD X, column
  ADI X, 1
  STORE column, X
  IFLT X, 80, @fill
  RTS
@put:
  ADI X, $80
  PSH Y
  LOAD Y, column
  POINT STATUS
  LDR O, Y
  STM X
  LDI O, 0
  POP Y
  RTS

; X = the next key, without a cursor
get_key:
  LOAD X, KEY_STATUS
  IFEQ X, 0, get_key
  LOAD X, KEY_DATA
  RTS

; The user selects one of the 2 texts at options. X = 0, 1 or KEY_ESCAPE
select_option:
  PUT selected, 0
  TEXT keys_options
  CALL status
@draw:
  LDI X, 0
  CALL @option
  LDI X, 1
  CALL @option
@key:
  CALL get_key
  IFEQ X, KEY_UP, @other
  IFEQ X, KEY_DOWN, @other
  IFEQ X, KEY_ESCAPE, @end
  IFEQ X, KEY_ENTER, @enter
  GOTO @key
@other: ; There are only 2
  LOAD X, selected
  LDI Y, 1
  EOR X, Y
  STORE selected, X
  GOTO @draw
@enter:
  LOAD X, selected
@end:
  RTS

@option: ; Draws option X
  STORE option, X
  LDR Y, X
  SHL Y
  ADI Y, OPTION_ROW
  LDI X, OPTION_COL
  INT MOVE_CURSOR
  LOAD X, option
  LOAD Y, selected
  EOR X, Y
  IFNZ X, @print
  LDI X, $80
  INT SET_INVERT
@print:
  LOAD X, option
  SHL X
  POINT options
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  INT PRINT
  LDI X, 0
  INT SET_INVERT
  RTS

;---------------------------------- Progress ----------------------------------

; total = steps of the installation, X = FILE_... A folder in the folder DOS is
; not counted, there is none.
count_steps:
  PUT total, BOOT_STEPS
  CALL open_source
  IFNZ X, @end
  TEXT name_dos
  INT FOLDER_OPEN
  IFNZ X, @end
  INT FOLDER_FIRST
@next:
  IFEQ X, FILE_END, @done
  IFNZ X, @end
  LOAD2 FILE_ENTRY + ENTRY_SIZE + 1 ; Bytes -> K, rounded up
  LDI X, 3
  AND X, Y
  SHR Y
  SHR Y
  IOR X, Z
  IFEQ X, 0, @whole
  ADI Y, 1
@whole:
  LOAD X, total
  ADD X, Y
  STORE total, X
  INT FOLDER_NEXT
  GOTO @next
@done:
  LDI X, FILE_OK
@end:
  RTS

; For copying.asm: 1K was copied, the bar gets BAR_WIDTH / total longer
show_progress:
  LOAD X, bar_rest
  ADI X, BAR_WIDTH
@column:
  LOAD Y, total
  POINT @store
  JLR X, Y
  SUB X, Y
  PSH X
  LOAD X, bar
  ADI X, 1
  STORE bar, X
  POP X
  GOTO @column
@store:
  STORE bar_rest, X

draw_bar:
  LDI X, BAR_LEFT
  LDI Y, BAR_ROW
  INT MOVE_CURSOR
  LDI X, 0
@next:
  STORE column, X
  LOAD Y, bar
  POINT @full
  JLR X, Y
  LDI X, EMPTY
  GOTO @put
@full:
  LDI X, FULL
@put:
  INT PUT_CHAR
  LOAD X, column
  ADI X, 1
  IFLT X, BAR_WIDTH, @next
  LDI X, ' '
  INT PUT_CHAR
  LOAD X, bar
  SHL X
  INT PRINT_NUMBER
  LDI X, '%'
  INT PUT_CHAR
  RTS

; For copying.asm: shows the name of the file
show_file:
  TEXT text_file
  CALL show_text
  LOAD2 item
  INT PRINT
  RTS

; Shows the text at Y:Z above the bar
show_text:
  PSH Y
  PSH Z
  LDI X, BAR_LEFT
  LDI Y, FILE_ROW
  INT MOVE_CURSOR
  SAY text_spaces
  LDI X, BAR_LEFT
  LDI Y, FILE_ROW
  INT MOVE_CURSOR
  POP Z
  POP Y
  INT PRINT
  RTS

open_source:
  LOAD X, dos_system
  INT FILE_MOUNT
  RTS

.INC "copying.asm"
.INC "bootcopy.asm"
.INC "../Common08/file08.asm"
.INC "../Common08/format08.asm"

;------------------------------------ Texts -----------------------------------

text_title: .DEF "\n  DOS08 Setup\n", 0

text_welcome:
  .DEF "\n    Welcome to Setup.\n\n"
  .DEF "    This program puts DOS08 on the hard drive of your computer, so it\n"
  .DEF "    can start without a floppy disk.\n\n"
  .DEF "      - To set up DOS08 now, press Enter.\n\n"
  .DEF "      - To use DOS08 from the floppy disk, press Esc. Write SETUP to\n"
  .DEF "        come back here.\n\n"
  .DEF "    Nothing is changed on the hard drive until you decide what to do.\n", 0
text_new:
  .DEF "\n    The hard drive is not formatted yet.\n\n"
  .DEF "    Setup can format it, then DOS08 will be installed on it. If another\n"
  .DEF "    system is using this hard drive, everything will be deleted.\n", 0
text_files:
  .DEF "\n    There is no DOS on the hard drive, but it is formatted, and it can\n"
  .DEF "    contain files.\n\n"
  .DEF "    What would you like to do?\n", 0
text_dos:
  .DEF "\n    DOS08 is already on the hard drive.\n\n"
  .DEF "    Setup can replace it with the version on this disk. Your files and\n"
  .DEF "    programs stay where they are.\n\n"
  .DEF "    What would you like to do?\n", 0
text_warning:
  .DEF "\n    WARNING!\n\n"
  .DEF "    Every file and program on the hard drive will be deleted. They\n"
  .DEF "    cannot be brought back.\n\n"
  .DEF "    Are you sure?\n", 0
text_copying:
  .DEF "\n    Setup is installing DOS08 on the hard drive.\n\n"
  .DEF "    This takes a few seconds.\n", 0
text_ready:
  .DEF "\n    DOS08 is installed.\n\n"
  .DEF "    Take the disk out of the drive, then press Enter to restart the\n"
  .DEF "    computer. It will start from the hard drive.\n\n"
  .DEF "    To install a program, insert its disk, and write:\n\n"
  .DEF "        A:\n"
  .DEF "        INSTALL\n\n"
  .DEF "    HELP shows the commands of DOS08.\n", 0
text_no_drive:
  .DEF "\n    Setup cannot use the hard drive.\n\n"
  .DEF "    There is no hard drive in this computer, or it is damaged. DOS08\n"
  .DEF "    also works from the floppy disk.\n", 0
text_failed:
  .DEF "\n    The installation is not complete.\n\n    ", 0
error_disk: .DEF "One of the disks cannot be used. Is the disk of DOS08 in the drive?\n", 0
error_full: .DEF "The hard drive is full. Delete some files, then try it again.\n", 0
error_name:
  .DEF "There is a file with the name DOS on the hard drive. Rename it, then\n"
  .DEF "    try it again.\n", 0
text_wrong_disk:
  .DEF "Setup only works from the floppy disk of DOS08.\n", 0
text_left:
  .DEF "DOS08 is running from the floppy disk. SETUP puts it on the hard drive.\n", 0

option_format:  .DEF " Format the hard drive, and install DOS08 ", 0
option_back:    .DEF " Go back ", 0
option_upgrade: .DEF " Upgrade DOS08, and keep my files ", 0
option_keep:    .DEF " Install DOS08, and keep my files ", 0
option_erase:   .DEF " Delete everything, and make a new installation ", 0
option_no:      .DEF " No, go back ", 0
option_yes:     .DEF " Yes, delete everything ", 0

keys_welcome: .DEF " Enter Continue   Esc Exit to DOS", 0
keys_options: .DEF " Up, Down Select   Enter Continue   Esc Back", 0
keys_copying: .DEF " Please wait, and do not turn off the computer", 0
keys_ready:   .DEF " Enter Restart", 0
keys_problem: .DEF " Enter Try again   Esc Exit to DOS", 0
text_still_there: .DEF " The disk is still in the drive. Take it out, then press Enter.", 0

text_formatting: .DEF "Formatting the hard drive", 0
text_file:       .DEF "Copying ", 0
text_system:     .DEF "Preparing the hard drive to start", 0
text_spaces:     .DEF "                                        ", 0

name_dos: .DEF "DOS", 0
label:    .DEF "Hard drive", 0

;------------------------------------ Data ------------------------------------

state:      .RES 1
formatting: .RES 1
options:    .RES 4
selected:   .RES 1
option:     .RES 1
column:     .RES 1
total:      .RES 1 ; 205 at most, because of bar_rest
bar:        .RES 1
bar_rest:   .RES 1
result:     .RES 1
program_end:
  .RES COPY_START - program_end ; An error here means that the program is too long
