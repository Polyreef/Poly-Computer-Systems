; Setup for the apps of the users: Disk maker puts this on their disks, with the
; name Install
;
; It is a program for DOS. "Setup data" on the disk contains what it installs, see
; SETUP_... in setup_data.asm, and "Read me" is the text of the first screen.

.INC "../DOS08/dos08.asm"
.INC "setup_data.asm"

TARGET_DRIVE = DRIVE_C
OPTION_ROW   = 15
SPARE_K      = 16 ; For folders and the table

COPY_START     = $5000 ; For copying.asm
BUFFER_SECTORS = 2

README_LINES   = 14 ; Of the text that fit on the first screen
README_COLUMNS = 72

PART_EXAMPLES = 1 ; There is only one part, the app itself
PARTS         = 2

; Text of an option
.MAC OPTION number, text
  PUT options + (number) * 2, (text) >> 8
  PUT options + (number) * 2 + 1, (text) & $FF
.CAM

DOS_PROGRAM 32, 0

  PUT target, TARGET_DRIVE
  LOAD X, dos_home
  IFEQ X, TARGET_DRIVE, @wrong_disk
  CALL read_data
  IFNZ X, @wrong_disk
  CALL make_title
  CALL select_all
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DESK08, welcome
  CALL name_to_base ; It is in its own folder
  GOTO welcome
@wrong_disk:
  TEXT text_wrong_disk
  INT PRINT
  RTS

welcome:
  TEXT text_welcome
  CALL screen
  TEXT data + SETUP_TITLE
  INT PRINT
  SAY text_welcome_end
  CALL show_readme
  TEXT keys_welcome
  CALL status
@key:
  CALL get_key
  IFEQ X, KEY_ENTER, look
  IFEQ X, KEY_ESCAPE, leave
  GOTO @key

leave:
  INT CLEAR
  SAY text_left
  RTS

; Is it already there?
look:
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @search
  CALL open_base
  IFNZ X, no_desk08
  TEXT name_desk08
  INT FILE_OPEN
  IFNZ X, no_desk08
@search:
  CALL open_app
  IFNZ X, summary
  TEXT text_found
  CALL screen
  OPTION 0, option_upgrade
  OPTION 1, option_remove
  LDI X, 2
  CALL ask_options
  IFEQ X, KEY_ESCAPE, welcome
  IFEQ X, 1, remove

; The size, and the last question
summary:
  CALL count_steps
  IFNZ X, failed
  CALL open_target
  IFNZ X, failed
  INT FILE_SPACE
  IFNZ X, failed
  STORE2 free
  TEXT text_summary
  CALL screen
  TEXT data + SETUP_TITLE
  INT PRINT
  SAY text_folder
  TEXT name_desk08
  INT PRINT
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @size
  SAY text_apps
@size:
  SAY text_size
  LOAD X, total
  INT PRINT_NUMBER
  SAY text_free
  LOAD2 free
  CALL print_free
  SAY text_free_end
  LOAD X, free
  IFNZ X, @enough
  LOAD X, total
  ADI X, SPARE_K
  IFLT X, SPARE_K, @full ; More than 255
  LOAD Y, free + 1
  POINT @enough
  JLR X, Y
@full:
  TEXT text_no_space
  INT PRINT
  GOTO problem_keys
@enough:
  LOAD X, SYS_BANKS
  LOAD Y, data + SETUP_BANKS
  POINT @no_memory
  JLR X, Y
@ask:
  OPTION 0, option_install
  OPTION 1, option_back
  LDI X, 2
  CALL ask_options
  IFEQ X, 0, install
  GOTO welcome
@no_memory: ; Only a warning, the hard drive could be for another computer
  SAY text_no_memory
  GOTO @ask

install:
  TEXT text_installing
  CALL screen
  TEXT keys_copying
  CALL status
  CALL start_bar
  TEXT name_desk08
  CALL copy_folder
  IFNZ X, failed
  PUT bar, BAR_WIDTH
  CALL draw_bar

  TEXT text_ready
  CALL screen
  TEXT data + SETUP_TITLE
  INT PRINT
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @dos
  SAY text_on_desktop
  OPTION 0, option_start
  GOTO @start
@dos:
  SAY text_in_dos
  TEXT name_desk08
  INT PRINT
  SAY text_in_dos_end
  OPTION 0, option_start_dos
@start:
  OPTION 1, option_dos
  LDI X, 2
  CALL ask_options
  STORE index, X
  INT CLEAR
  LOAD X, index
  IFEQ X, 0, start_desk08 ; Or the program, it uses the same name
  RTS

;----------------------------------- Removing ---------------------------------

remove:
  TEXT text_remove
  CALL screen
  TEXT data + SETUP_TITLE
  INT PRINT
  TEXT text_documents
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DESK08, @text
  TEXT text_everything
@text:
  INT PRINT
  OPTION 0, option_no
  OPTION 1, option_yes
  LDI X, 2
  CALL ask_options
  IFEQ X, 1, @remove
  GOTO look
@remove:
  TEXT text_removing
  CALL screen
  TEXT keys_copying
  CALL status
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @folder
  CALL open_apps
  IFNZ X, failed
  TEXT data + SETUP_NAME
  CALL delete_one
  IFNZ X, failed
  GOTO @removed
@folder: ; From the main folder
  PUT name_desk08, 0
  TEXT data + SETUP_NAME
  CALL delete_part
  PSH X
  CALL name_to_base
  POP X
  IFNZ X, failed
@removed:
  TEXT text_removed
  CALL screen
  TEXT keys_end
  CALL status
@wait:
  CALL get_key
  IFEQ X, KEY_ENTER, @leave
  GOTO @wait
@leave:
  INT CLEAR
  RTS

no_desk08:
  TEXT text_no_desk08
  CALL screen
  GOTO problem_keys

;------------------------------------- Data -----------------------------------

; Opens the app if it is installed, X = FILE_...
open_app:
  LOAD X, data + SETUP_KIND
  IFEQ X, SETUP_DOS, @dos
  CALL open_apps
  GOTO @open
@dos:
  CALL open_base
@open:
  IFNZ X, @end
  TEXT data + SETUP_NAME
  INT FILE_OPEN
@end:
  RTS

open_apps:
  CALL open_base
  IFNZ X, @end
  TEXT name_apps
  INT FOLDER_OPEN
@end:
  RTS

name_to_base: ; The folder of a program for DOS has its name
  LDI Z, 0
@next:
  POINT data + SETUP_NAME
  LDR O, Z
  LDM X
  POINT name_desk08
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @next
  RTS

read_data: ; X is not 0 if this is not the disk of an app
  CALL open_source
  IFNZ X, @end
  TEXT name_data
  INT FILE_OPEN
  IFNZ X, @end
  CALL buffer_address
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  LDI Z, 0
@copy:
  POINT copy_buffer
  LDR O, Z
  LDM X
  POINT data
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, SETUP_BYTES, @copy
  LOAD X, data
  IFEQ X, SETUP_SIGN, @ok
  LDI X, FILE_NOT_FOUND
@end:
  RTS
@ok:
  LDI X, FILE_OK
  RTS

make_title: ; "Name Setup" on the top of every screen
  LDI Z, 0
@name:
  POINT data + SETUP_TITLE
  LDR O, Z
  LDM X
  LDI O, 0
  IFEQ X, 0, @end
  POINT title_name
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  GOTO @name
@end:
  LDI Y, 0
@setup:
  POINT text_setup
  LDR O, Y
  LDM X
  POINT title_name
  LDR O, Z
  STM X
  LDI O, 0
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @setup
  RTS

; The first lines of the text on the disk
show_readme:
  CALL open_source
  IFNZ X, @done
  TEXT name_readme
  INT FILE_OPEN
  IFNZ X, @done
  CALL buffer_address
  LDI X, 2
  INT FILE_READ
  IFNZ X, @done
  LOAD2 FILE_SIZE + 1 ; A 0 after its end, or after the 2 sectors
  LOAD X, FILE_SIZE
  IFNZ X, @long
  IFLT Y, 4, @end
@long:
  LDI Y, 4
  LDI Z, 0
@end:
  ADI Y, copy_buffer >> 8
  LDR M, Y
  LDR N, Z
  LDI X, 0
  STM X
  PUT readme_line, 0
  TEXT copy_buffer
  STORE2 readme_from
@line:
  LOAD X, readme_line
  IFEQ X, README_LINES, @done
  ADI X, 1
  STORE readme_line, X
  SAY text_margin
  PUT readme_column, 0
@next:
  LOAD2 readme_from
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @done
  PSH X
  CALL next_byte
  STORE2 readme_from
  POP X
  IFEQ X, '\n', @line_end
  IFLT X, ' ', @next
  LOAD Y, readme_column
  IFEQ Y, README_COLUMNS, @next ; The rest does not fit
  ADI Y, 1
  STORE readme_column, Y
  INT PUT_CHAR
  GOTO @next
@line_end:
  INT PUT_CHAR
  GOTO @line
@done:
  RTS

.INC "../Desk08/installer.asm"
.INC "../DOS08/screen.asm"
.INC "../DOS08/copying.asm"
.INC "../Common08/deltree.asm"

;------------------------------------ Texts -----------------------------------

text_title: .DEF "\n  "
title_name: .RES NAME_BYTES + 7
text_setup: .DEF " Setup\n", 0

text_welcome: .DEF "\n    Welcome to ", 0
text_welcome_end: .DEF "!\n\n", 0
text_margin: .DEF "    ", 0
text_found:
  .DEF "\n    It is already on the hard drive.\n\n"
  .DEF "    An upgrade replaces it with the version on this disk.\n\n"
  .DEF "    What would you like to do?\n", 0
text_summary:
  .DEF "\n    Setup is ready to start.\n\n"
  .DEF "        Name             ", 0
text_folder:
  .DEF "\n        Folder           C:\\", 0
text_apps: .DEF "\\Apps", 0
text_size:
  .DEF "\n        Size             ", 0
text_no_memory:
  .DEF "\n    This computer does not have enough memory for it, so it will not\n"
  .DEF "    start here.\n", 0
text_installing:
  .DEF "\n    Setup is copying the files to the hard drive.\n", 0
text_ready:
  .DEF "\n    The installation is ready.\n\n    ", 0
text_on_desktop:
  .DEF " is on the desktop of Desk08.\n", 0
text_in_dos:
  .DEF " can be started from DOS, write its name:\n\n        ", 0
text_in_dos_end: .DEF "\n", 0
text_remove:
  .DEF "\n    Setup will remove ", 0
text_documents:
  .DEF ".\n\n    The documents are not deleted.\n\n"
  .DEF "    Are you sure?\n", 0
text_everything:
  .DEF ".\n\n    Everything in its folder is deleted, also what it has saved there.\n\n"
  .DEF "    Are you sure?\n", 0
text_removing:
  .DEF "\n    Setup is deleting the files from the hard drive.\n", 0
text_removed:
  .DEF "\n    It is removed.\n", 0
text_no_desk08:
  .DEF "\n    This needs Desk08 on the hard drive.\n\n"
  .DEF "    Insert the disk of Desk08 first, and install it:\n\n"
  .DEF "        A:\n"
  .DEF "        INSTALL\n\n"
  .DEF "    Then insert this disk again, and start INSTALL here too.\n", 0
text_failed:
  .DEF "\n    Setup could not finish.\n\n    ", 0
error_disk:
  .DEF "One of the disks cannot be used. Is the right disk in the drive?\n", 0
error_name:
  .DEF "A file or folder on the hard drive cannot be changed: a folder has the\n"
  .DEF "    name of a file.\n", 0
text_wrong_disk:
  .DEF "Start this from the floppy disk that Disk maker has made.\n", 0
text_left:
  .DEF "INSTALL starts this setup again.\n", 0

option_upgrade:   .DEF " Upgrade it ", 0
option_remove:    .DEF " Remove it ", 0
option_install:   .DEF " Install it now ", 0
option_yes:       .DEF " Yes, remove it ", 0
option_start_dos: .DEF " Start it now ", 0

name_data:   .DEF "Setup data", 0
name_readme: .DEF "Read me", 0

main_folder = name_apps
PART_FILES = 1
part_files:
  WORD data + SETUP_NAME
  .DEF 0
main_files:
  WORD data + SETUP_NAME

;------------------------------------ Data ------------------------------------

target:        .RES 1
readme_line:   .RES 1
readme_column: .RES 1
readme_from:   .RES 2
data:          .RES SETUP_BYTES

program_end:
  .RES COPY_START - program_end ; An error here means that the program is too long
