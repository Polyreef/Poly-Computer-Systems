; Desk08 - Setup: installs Desk08 on the hard drive, changes its parts, or
; removes it
;
; A program for DOS, INSTALL on the disk of Desk08. Nothing is written before the
; user has answered everything.

.INC "../DOS08/dos08.asm"

TARGET_DRIVE = DRIVE_C
OPTION_ROW   = 14
SPARE_K      = 8 ; More than the files, for the folders and the table

COPY_START     = $6000 ; For copying.asm
BUFFER_SECTORS = 2     ; 1K, so the bar moves often
startup_buffer = COPY_START ; Not at the same time

; The parts that the user can select
PART_NOTEPAD  = 0
PART_PAINT    = 1
PART_CALC     = 2
PART_EXAMPLES = 3
PARTS         = 4

.MAC OPTION number, text
  PUT options + (number) * 2, (text) >> 8
  PUT options + (number) * 2 + 1, (text) & $FF
.CAM

DOS_PROGRAM 32, 0

  PUT target, TARGET_DRIVE
  LOAD X, dos_home
  IFEQ X, TARGET_DRIVE, wrong_disk

welcome:
  LDI Z, 0 ; Everything is selected
  LDI X, 1
@part:
  POINT parts
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, PARTS, @part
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

; DOS has to be there, and maybe Desk08 is there too
look:
  CALL open_target
  IFNZ X, no_dos
  TEXT name_dos
  INT FOLDER_OPEN
  IFNZ X, no_dos
  CALL open_target
  TEXT name_desk08
  INT FOLDER_OPEN
  IFNZ X, choose_new
  TEXT name_desk08
  INT FILE_OPEN
  IFNZ X, choose_new

  TEXT text_found
  CALL screen
  OPTION 0, option_upgrade
  OPTION 1, option_custom
  OPTION 2, option_remove
  LDI X, 3
  CALL ask_options
  IFEQ X, KEY_ESCAPE, welcome
  IFEQ X, 1, choose_parts
  IFEQ X, 2, remove
  CALL find_installed ; Only what is there already gets newer
  GOTO choose_startup

choose_new:
  TEXT text_new
  CALL screen
  OPTION 0, option_complete
  OPTION 1, option_custom
  LDI X, 2
  CALL ask_options
  IFEQ X, KEY_ESCAPE, welcome
  IFEQ X, 0, choose_startup

choose_parts:
  LDI Z, 0
@mark:
  POINT parts
  LDR O, Z
  LDM X
  POINT option_marks
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, PARTS, @mark
  TEXT text_parts
  CALL screen
  OPTION 0, option_notepad
  OPTION 1, option_paint
  OPTION 2, option_calculator
  OPTION 3, option_examples
  TEXT keys_parts
  CALL status
  PUT option_count, PARTS
  PUT option_checks, 1
  CALL select_option
  IFEQ X, KEY_ESCAPE, look
  LDI Z, 0
@keep:
  POINT option_marks
  LDR O, Z
  LDM X
  POINT parts
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, PARTS, @keep

choose_startup:
  TEXT text_startup
  CALL screen
  OPTION 0, option_no_startup
  OPTION 1, option_startup
  LDI X, 2
  CALL ask_options
  IFEQ X, KEY_ESCAPE, look
  STORE with_computer, X

; The size of everything, and the last question
  CALL count_steps
  IFNZ X, failed
  CALL open_target
  IFNZ X, failed
  INT FILE_SPACE
  IFNZ X, failed
  STORE2 free
  TEXT text_summary
  CALL screen
  LOAD X, total
  INT PRINT_NUMBER
  SAY text_free
  LOAD2 free
  CALL print_free
  SAY text_free_end
  LOAD X, with_computer
  IFEQ X, 0, @no_startup
  SAY text_with_computer
@no_startup:
  LOAD X, free
  IFNZ X, @enough
  LOAD X, total
  ADI X, SPARE_K
  LOAD Y, free + 1
  POINT @enough
  JLR X, Y
  TEXT text_no_space
  INT PRINT
  GOTO problem_keys
@enough:
  OPTION 0, option_install
  OPTION 1, option_back
  LDI X, 2
  CALL ask_options
  IFEQ X, 0, install
  GOTO look

install:
  TEXT text_installing
  CALL screen
  TEXT keys_copying
  CALL status
  CALL start_bar
  TEXT name_desk08
  CALL copy_folder
  IFNZ X, failed
  LOAD X, with_computer
  CALL startup_write
  IFNZ X, failed
  PUT bar, BAR_WIDTH
  CALL draw_bar

  TEXT text_ready
  CALL screen
  OPTION 0, option_start
  OPTION 1, option_dos
  LDI X, 2
  CALL ask_options
  IFEQ X, 0, start_desk08
  INT CLEAR
  SAY text_later
  RTS

; The same way as the command line starts it
start_desk08:
  CALL open_target
  IFNZ X, failed
  TEXT name_desk08
  INT FOLDER_OPEN
  IFNZ X, failed
  LDI X, TARGET_DRIVE
  STORE dos_drive, X
  STORE dos_home, X
  LOAD2 file_data + 81 ; The open folder, see file08.asm
  STORE2 dos_home + 1
  TEXT name_desk08
  INT FILE_OPEN
  IFNZ X, failed
  INT DOS_START

;----------------------------------- Removing ---------------------------------

remove:
  TEXT text_remove
  CALL screen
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
  LDI X, 0
  CALL startup_write
  IFNZ X, failed
  TEXT name_apps
  CALL delete_part
  IFNZ X, failed
  TEXT name_system
  CALL delete_part
  IFNZ X, failed
  CALL open_base ; The program is the last one, then Setup can be repeated
  IFNZ X, failed
  TEXT name_read_me
  CALL delete_one
  IFNZ X, failed
  TEXT name_desk08
  CALL delete_one
  IFNZ X, failed

  ; The documents of the user stay, but not an empty folder
  TEXT name_documents
  INT FILE_DELETE
  CALL open_target
  TEXT name_desk08
  INT FILE_DELETE
  IFNZ X, @documents
  TEXT text_removed
  GOTO @end
@documents:
  TEXT text_removed_documents
@end:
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

; Deletes the folder at Y:Z, X = FILE_... It can be missing.
delete_part:
  CALL delete_tree
  GOTO missing_ok
delete_one:
  INT FILE_DELETE
missing_ok:
  IFEQ X, FILE_NOT_FOUND, @ok
  RTS
@ok:
  LDI X, FILE_OK
  RTS

; For deltree.asm
open_base:
  CALL open_target
  IFNZ X, @end
  TEXT name_desk08
  INT FOLDER_OPEN
@end:
  RTS

show_deleted:
  TEXT text_deleting
  CALL show_text
  TEXT tree_name
  INT PRINT
  RTS

;----------------------------------- Problems ---------------------------------

no_dos:
  TEXT text_no_dos
  CALL screen
  GOTO problem_keys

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
problem_keys:
  TEXT keys_problem
  CALL status
@key:
  CALL get_key
  IFEQ X, KEY_ENTER, look
  IFEQ X, KEY_ESCAPE, leave
  GOTO @key

;------------------------------------ Parts -----------------------------------

; The user selects one of X options
ask_options:
  STORE option_count, X
  TEXT keys_options
  CALL status
  PUT option_checks, 0
  GOTO select_option

; Prints Y:Z, but everything from 10000 is "more than 9999"
print_free:
  IFLT Y, 10000 >> 8, @number
  SAY text_more
  LDI Y, 9999 >> 8
  LDI Z, 9999 & $FF
@number:
  STORE2 number
  PUT printed, 0
  LDI X, 0
@place:
  STORE index, X
  PUT digit, '0'
@subtract:
  LOAD X, index
  POINT powers
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  LOAD X, number
  POINT @done
  JLR X, Y
  POINT @same
  JER X, Y
  GOTO @fits
@same:
  LOAD X, number + 1
  POINT @done
  JLR X, Z
@fits:
  LOAD X, number + 1
  POINT @no_borrow
  JLR Z, X
  JER Z, X
  ADI Y, 1
@no_borrow:
  SUB X, Z
  STORE number + 1, X
  LOAD X, number
  SUB X, Y
  STORE number, X
  LOAD X, digit
  ADI X, 1
  STORE digit, X
  STORE printed, X
  GOTO @subtract
@done:
  LOAD X, index
  IFEQ X, 6, @print ; The last one is always there
  LOAD X, printed
  IFEQ X, 0, @next
@print:
  LOAD X, digit
  INT PUT_CHAR
@next:
  LOAD X, index
  ADI X, 2
  IFLT X, 8, @place
  RTS
powers: .DEF 1000 >> 8, 1000 & $FF, 0, 100, 0, 10, 0, 1

; total = K of the selected files, X = FILE_...
count_steps:
  PUT total, 0
  LDI X, 0
@folder:
  STORE index, X
  CALL open_source
  IFNZ X, @end
  TEXT name_desk08
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD X, index
  IFEQ X, 0, @opened ; The folder itself, then those in it
  SHL X
  POINT folder_names
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  INT FOLDER_OPEN
  IFNZ X, @end
@opened:
  INT FOLDER_FIRST
@next:
  IFEQ X, FILE_END, @done
  IFNZ X, @end
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, @skip
  TEXT FILE_ENTRY
  STORE2 item
  CALL wanted_file
  IFEQ X, 0, @skip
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
@skip:
  INT FOLDER_NEXT
  GOTO @next
@done:
  LOAD X, index
  ADI X, 1
  IFLT X, FOLDERS, @folder
  LDI X, FILE_OK
@end:
  RTS

; X is 0 if the file at item belongs to a part that is not selected
wanted_file:
  LDI X, 0
@part:
  STORE part_index, X
  LDR Z, X
  SHL Z
  ADD Z, X
  POINT part_files ; 3 bytes for each: name and part
  LDR O, Z
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE2 compared
  CALL same_name
  IFNZ X, @found
  LOAD X, part_index
  ADI X, 1
  IFLT X, PART_FILES, @part
  LDI X, 1
  RTS
@found:
  LOAD X, part_index
  LDR Z, X
  SHL Z
  ADD Z, X
  ADI Z, 2
  POINT part_files
  LDR O, Z
  LDM Y
  POINT parts
  LDR O, Y
  LDM X
  LDI O, 0
  RTS

; X is not 0 if the names at item and compared are the same
same_name:
  LDI Z, 0
@next:
  LOAD X, item
  LOAD N, item + 1
  LDR M, X
  LDR O, Z
  LDM X
  LDI O, 0
  PSH X
  LOAD X, compared
  LOAD N, compared + 1
  LDR M, X
  LDR O, Z
  LDM Y
  LDI O, 0
  POP X
  EOR Y, X
  IFNZ Y, @different
  ADI Z, 1
  IFNZ X, @next
  LDI X, 1
  RTS
@different:
  LDI X, 0
  RTS

; Selects the parts that are installed. Settings is the last app that is copied:
; without it, the installation was not complete, so everything stays selected.
find_installed:
  CALL open_base
  TEXT name_apps
  INT FOLDER_OPEN
  IFNZ X, @end
  TEXT name_settings
  INT FILE_OPEN
  IFNZ X, @end
  LDI X, 0
@part:
  STORE index, X
  CALL open_base
  LOAD X, index
  IFEQ X, PART_EXAMPLES, @documents
  TEXT name_apps
  GOTO @folder
@documents:
  TEXT name_documents
@folder:
  INT FOLDER_OPEN
  IFNZ X, @store
  LOAD X, index
  SHL X
  POINT main_files
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  INT FILE_OPEN
@store:
  LDI Y, 0
  IFNZ X, @missing
  LDI Y, 1
@missing:
  LOAD X, index
  POINT parts
  LDR O, X
  STM Y
  LDI O, 0
  ADI X, 1
  IFLT X, PARTS, @part
@end:
  RTS

; For copying.asm
open_source:
  INT DOS_HOME
  RTS

open_target:
  LOAD X, target
  INT FILE_MOUNT
  RTS

.INC "../DOS08/screen.asm"
.INC "../DOS08/copying.asm"
.INC "../Common08/deltree.asm"
.INC "startup.asm"

;------------------------------------ Texts -----------------------------------

text_title: .DEF "\n  Desk08 Setup\n", 0

text_welcome:
  .DEF "\n    Welcome to Desk08!\n\n"
  .DEF "    Desk08 is a system with windows, menus and a mouse pointer. It works\n"
  .DEF "    together with DOS08: you can go back to DOS any time, and Desk08 can\n"
  .DEF "    also start the programs of DOS.\n\n"
  .DEF "    Setup installs it on the hard drive, with these apps:\n\n"
  .DEF "        Files        Copies, renames and deletes files\n"
  .DEF "        Notepad      Writes texts\n"
  .DEF "        Paint        Draws pictures\n"
  .DEF "        Calculator   Adds, subtracts, multiplies and divides\n"
  .DEF "        Settings     Colours, sound and the mouse\n\n"
  .DEF "    To continue, press Enter. To go back to DOS, press Esc.\n", 0
text_new:
  .DEF "\n    How would you like to install Desk08?\n\n"
  .DEF "    The complete installation contains every app and a few examples. In\n"
  .DEF "    the custom one, you can choose the parts.\n\n"
  .DEF "    It will be in the folder C:\\DESK08.\n", 0
text_found:
  .DEF "\n    Desk08 is already on the hard drive.\n\n"
  .DEF "    An upgrade replaces it with the version on this disk. Your documents,\n"
  .DEF "    settings and other apps stay where they are.\n\n"
  .DEF "    What would you like to do?\n", 0
text_parts:
  .DEF "\n    Which parts would you like to install?\n\n"
  .DEF "    The system, Files and Settings are always installed. Parts that are\n"
  .DEF "    already on the hard drive are not deleted.\n\n"
  .DEF "    Space changes the selected one.\n", 0
text_startup:
  .DEF "\n    Would you like to start Desk08 with the computer?\n\n"
  .DEF "    If not, write DESK08 in DOS to start it. This can be changed later in\n"
  .DEF "    Settings.\n", 0
text_summary:
  .DEF "\n    Setup is ready to install Desk08.\n\n"
  .DEF "        Folder           C:\\DESK08\n"
  .DEF "        Size             ", 0
text_free:     .DEF "K\n        Free space       ", 0
text_more:     .DEF "more than ", 0
text_free_end: .DEF "K\n", 0
text_with_computer: .DEF "        Startup          with the computer\n", 0
text_no_space:
  .DEF "\n    There is not enough space on the hard drive. Delete some files, or\n"
  .DEF "    choose fewer parts.\n", 0
text_installing:
  .DEF "\n    Setup is installing Desk08 on the hard drive.\n\n"
  .DEF "    This takes a few seconds.\n", 0
text_ready:
  .DEF "\n    Desk08 is installed.\n\n"
  .DEF "    To start it from DOS, write DESK08.\n\n"
  .DEF "    There are more apps on the disk \"Desk08 apps\". Insert it, open drive A\n"
  .DEF "    in Desk08, then open Install.\n", 0
text_remove:
  .DEF "\n    Setup will remove Desk08 and every app that was installed for it.\n\n"
  .DEF "    Your files in the folder C:\\DESK08\\DOCUMENTS are not deleted, and DOS08\n"
  .DEF "    stays too.\n\n"
  .DEF "    Are you sure?\n", 0
text_removing:
  .DEF "\n    Setup is removing Desk08 from the hard drive.\n", 0
text_removed:
  .DEF "\n    Desk08 is removed.\n", 0
text_removed_documents:
  .DEF "\n    Desk08 is removed.\n\n"
  .DEF "    Your files are still in the folder C:\\DESK08.\n", 0
text_no_dos:
  .DEF "\n    Desk08 needs DOS08 on the hard drive.\n\n"
  .DEF "    Start the computer with the disk of DOS08 first, its Setup installs it.\n"
  .DEF "    Then insert this disk again, and write:\n\n"
  .DEF "        A:\n"
  .DEF "        INSTALL\n", 0
text_failed:
  .DEF "\n    Setup could not finish.\n\n    ", 0
error_disk: .DEF "One of the disks cannot be used. Is the disk of Desk08 in the drive?\n", 0
error_full: .DEF "The hard drive is full. Delete some files, then try it again.\n", 0
error_name:
  .DEF "A file or folder on the hard drive cannot be changed: there is a file\n"
  .DEF "    with the name Desk08, or the file Startup is too long.\n", 0
text_wrong_disk:
  .DEF "Start this from the floppy disk of Desk08.\n", 0
text_left:
  .DEF "INSTALL starts the setup of Desk08 again.\n", 0
text_later:
  .DEF "Write DESK08 to start Desk08.\n", 0
text_deleting: .DEF "Deleting ", 0

option_complete:   .DEF " Complete installation ", 0
option_custom:     .DEF " Custom: choose the parts ", 0
option_upgrade:    .DEF " Upgrade Desk08 ", 0
option_remove:     .DEF " Remove Desk08 ", 0
option_notepad:    .DEF " Notepad ", 0
option_paint:      .DEF " Paint ", 0
option_calculator: .DEF " Calculator ", 0
option_examples:   .DEF " Examples: a text and a picture ", 0
option_no_startup: .DEF " Start DOS, and I will write DESK08 ", 0
option_startup:    .DEF " Start Desk08 with the computer ", 0
option_install:    .DEF " Install Desk08 now ", 0
option_back:       .DEF " Go back ", 0
option_start:      .DEF " Start Desk08 now ", 0
option_dos:        .DEF " Go back to DOS ", 0
option_no:         .DEF " No, go back ", 0
option_yes:        .DEF " Yes, remove Desk08 ", 0

keys_welcome: .DEF " Enter Continue   Esc Exit to DOS", 0
keys_options: .DEF " Up, Down Select   Enter Continue   Esc Back", 0
keys_parts:   .DEF " Up, Down Select   Space Change   Enter Continue   Esc Back", 0
keys_copying: .DEF " Please wait, and do not turn off the computer", 0
keys_problem: .DEF " Enter Try again   Esc Exit to DOS", 0
keys_end:     .DEF " Enter Exit to DOS", 0

name_dos:        .DEF "DOS", 0
name_desk08:     .DEF "Desk08", 0
name_apps:       .DEF "Apps", 0
name_system:     .DEF "System", 0
name_documents:  .DEF "Documents", 0
name_read_me:    .DEF "Read me", 0
name_notepad:    .DEF "Notepad", 0
name_paint:      .DEF "Paint", 0
name_calculator: .DEF "Calculator", 0
name_settings:   .DEF "Settings", 0
name_letter:     .DEF "Welcome", 0
name_picture:    .DEF "Picture", 0

FOLDERS = 4
folder_names:
  .RES 2 ; Desk08 itself
  WORD name_apps
  WORD name_system
  WORD name_documents

; The files that belong to a part, others are always copied
PART_FILES = 5
part_files:
  WORD name_notepad
  .DEF PART_NOTEPAD
  WORD name_paint
  .DEF PART_PAINT
  WORD name_calculator
  .DEF PART_CALC
  WORD name_letter
  .DEF PART_EXAMPLES
  WORD name_picture
  .DEF PART_EXAMPLES
main_files: ; Those that show that a part is installed
  WORD name_notepad
  WORD name_paint
  WORD name_calculator
  WORD name_letter

;------------------------------------ Data ------------------------------------

target:        .RES 1
startup_drive: .DEF TARGET_DRIVE
parts:         .RES PARTS ; 1 = selected
part_index:    .RES 1
compared:      .RES 2
with_computer: .RES 1
free:          .RES 2
number:        .RES 2
digit:         .RES 1
printed:       .RES 1
index:         .RES 1
result:        .RES 1

program_end:
  .RES COPY_START - program_end ; An error here means that the program is too long
