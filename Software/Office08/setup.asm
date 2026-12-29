; Office08 - Setup: installs Office08 for Desk08, changes its parts, or removes
; it
;
; A program for DOS, INSTALL on the disk of Office08. Nothing is written before
; the user has answered everything. The files of the system are also on the disk:
; an older Desk08 cannot start Sheet, and its Files does not know the documents.

.INC "../DOS08/dos08.asm"

TARGET_DRIVE = DRIVE_C
OPTION_ROW   = 13
SPARE_K      = 72 ; More than the files: the swap file, folders and the table

COPY_START     = $6000 ; For copying.asm
BUFFER_SECTORS = 2     ; 1K, so the bar moves often

; The parts that the user can select
PART_WRITE    = 0
PART_SHEET    = 1
PART_SLIDES   = 2
PART_CARDS    = 3
PART_EXAMPLES = 4
PARTS         = 5

APPS = PART_EXAMPLES

; Text of an option
.MAC OPTION number, text
  PUT options + (number) * 2, (text) >> 8
  PUT options + (number) * 2 + 1, (text) & $FF
.CAM

DOS_PROGRAM 32, 0

  PUT target, TARGET_DRIVE
  LOAD X, dos_home
  IFEQ X, TARGET_DRIVE, wrong_disk

welcome:
  CALL select_all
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

; Desk08 has to be there, and maybe some of the apps are there too
look:
  CALL open_base
  IFNZ X, no_desk08
  TEXT name_desk08
  INT FILE_OPEN
  IFNZ X, no_desk08
  CALL find_parts
  LDI X, 0
  LDI Z, 0
@installed:
  POINT parts
  LDR O, Z
  LDM Y
  LDI O, 0
  IOR X, Y
  ADI Z, 1
  IFLT Z, APPS, @installed
  IFEQ X, 0, choose_new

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
  GOTO summary ; Only what is there already gets newer

choose_new:
  CALL select_all
  TEXT text_new
  CALL screen
  OPTION 0, option_complete
  OPTION 1, option_custom
  LDI X, 2
  CALL ask_options
  IFEQ X, KEY_ESCAPE, welcome
  IFEQ X, 0, summary

choose_parts:
  TEXT text_parts
  CALL screen
  OPTION 0, option_write
  OPTION 1, option_sheet
  OPTION 2, option_slides
  OPTION 3, option_cards
  OPTION 4, option_examples
  CALL ask_parts
  IFEQ X, KEY_ESCAPE, look

; The size of everything, and the last question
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
  LDI X, 0
@part: ; The names of the selected parts
  STORE index, X
  POINT parts
  LDR O, X
  LDM Y
  LDI O, 0
  IFEQ Y, 0, @next
  SHL X
  POINT part_names
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  INT PRINT
@next:
  LOAD X, index
  ADI X, 1
  IFLT X, PARTS, @part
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
  CALL open_base
  IFNZ X, failed
  TEXT name_swap
  CALL delete_one
  IFNZ X, failed
  LDI X, 0
@app:
  STORE index, X
  CALL open_base
  IFNZ X, failed
  TEXT name_apps
  INT FOLDER_OPEN
  IFNZ X, failed
  LOAD X, index
  SHL X
  POINT main_files
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  CALL delete_one
  IFNZ X, failed
  LOAD X, index
  ADI X, 1
  IFLT X, APPS, @app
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

.INC "../Desk08/installer.asm"
.INC "../DOS08/screen.asm"
.INC "../DOS08/copying.asm"
.INC "../Common08/deltree.asm"

;------------------------------------ Texts -----------------------------------

text_title: .DEF "\n  Office08 Setup\n", 0

text_welcome:
  .DEF "\n    Welcome to Office08!\n\n"
  .DEF "    Office08 contains four apps for Desk08:\n\n"
  .DEF "        Write        Letters and longer texts, with pictures\n"
  .DEF "        Sheet        Tables that calculate, and charts\n"
  .DEF "        Slides       Presentations on the whole screen\n"
  .DEF "        Cards        Addresses, collections and other lists\n\n"
  .DEF "    They work on both models of the P08, and they can print.\n\n"
  .DEF "    To continue, press Enter. To go back to DOS, press Esc.\n", 0
text_new:
  .DEF "\n    How would you like to install Office08?\n\n"
  .DEF "    The complete installation contains every app and a few examples. In\n"
  .DEF "    the custom one, you can choose the parts.\n\n"
  .DEF "    The apps will be on the desktop of Desk08.\n", 0
text_found:
  .DEF "\n    Office08 is already on the hard drive.\n\n"
  .DEF "    An upgrade replaces its apps with the version on this disk. Your\n"
  .DEF "    documents stay as they are.\n\n"
  .DEF "    What would you like to do?\n", 0
text_parts:
  .DEF "\n    Which parts would you like to install?\n\n"
  .DEF "    Parts that are already on the hard drive are not deleted. The examples\n"
  .DEF "    replace the old ones if you have changed them.\n\n"
  .DEF "    Space changes the selected one.\n", 0
text_summary:
  .DEF "\n    Setup is ready to install Office08.\n\n"
  .DEF "        Folder           C:\\DESK08\n"
  .DEF "        Parts            ", 0
text_size: ; It is after ", " or nothing
  .DEF "Desk08 update\n"
  .DEF "        Size             ", 0
text_installing:
  .DEF "\n    Setup is installing Office08 on the hard drive.\n\n"
  .DEF "    This takes a few seconds.\n", 0
text_ready:
  .DEF "\n    Office08 is installed.\n\n"
  .DEF "    Its apps are on the desktop of Desk08. A document can also be opened\n"
  .DEF "    in Files, it starts its app.\n", 0
text_remove:
  .DEF "\n    Setup will remove the apps of Office08.\n\n"
  .DEF "    Your documents are not deleted, and Desk08 stays too.\n\n"
  .DEF "    Are you sure?\n", 0
text_removing:
  .DEF "\n    Setup is removing Office08 from the hard drive.\n", 0
text_removed:
  .DEF "\n    Office08 is removed.\n\n"
  .DEF "    Your documents are still on the hard drive.\n", 0
text_no_desk08:
  .DEF "\n    Office08 needs Desk08 on the hard drive.\n\n"
  .DEF "    Insert the disk of Desk08 first, and install it:\n\n"
  .DEF "        A:\n"
  .DEF "        INSTALL\n\n"
  .DEF "    Then insert this disk again, and start INSTALL here too.\n", 0
text_failed:
  .DEF "\n    Setup could not finish.\n\n    ", 0
error_disk:
  .DEF "One of the disks cannot be used. Is the disk of Office08 in the drive?\n", 0
error_name:
  .DEF "A file or folder on the hard drive cannot be changed: a folder has the\n"
  .DEF "    name of a file.\n", 0
text_wrong_disk:
  .DEF "Start this from the floppy disk of Office08.\n", 0
text_left:
  .DEF "INSTALL starts the setup of Office08 again.\n", 0
text_later:
  .DEF "Write DESK08 to start Desk08 with Office08.\n", 0

option_upgrade:  .DEF " Upgrade Office08 ", 0
option_remove:   .DEF " Remove Office08 ", 0
option_write:    .DEF " Write: letters and texts ", 0
option_sheet:    .DEF " Sheet: tables and charts ", 0
option_slides:   .DEF " Slides: presentations ", 0
option_cards:    .DEF " Cards: lists and addresses ", 0
option_examples: .DEF " Examples: a document for every app ", 0
option_install:  .DEF " Install Office08 now ", 0
option_yes:      .DEF " Yes, remove Office08 ", 0

part_names:
  WORD part_write
  WORD part_sheet
  WORD part_slides
  WORD part_cards
  WORD part_examples
part_write:    .DEF "Write, ", 0
part_sheet:    .DEF "Sheet, ", 0
part_slides:   .DEF "Slides, ", 0
part_cards:    .DEF "Cards, ", 0
part_examples: .DEF "Examples, ", 0

name_write:  .DEF "Write", 0
name_sheet:  .DEF "Sheet", 0
name_slides: .DEF "Slides", 0
name_cards:  .DEF "Cards", 0
name_swap:   .DEF "Office swap", 0
name_system: .DEF "System", 0
name_letter: .DEF "Office letter", 0
name_budget: .DEF "Office budget", 0
name_talk:   .DEF "Office talk", 0
name_people: .DEF "Office people", 0
name_chart:  .DEF "Office chart", 0

FOLDERS = 4
folder_names:
  .RES 2 ; Desk08 itself
  WORD name_apps
  WORD name_system
  WORD name_documents

; The files that belong to a part, others are always copied
PART_FILES = 9
part_files:
  WORD name_write
  .DEF PART_WRITE
  WORD name_sheet
  .DEF PART_SHEET
  WORD name_slides
  .DEF PART_SLIDES
  WORD name_cards
  .DEF PART_CARDS
  WORD name_letter
  .DEF PART_EXAMPLES
  WORD name_budget
  .DEF PART_EXAMPLES
  WORD name_talk
  .DEF PART_EXAMPLES
  WORD name_people
  .DEF PART_EXAMPLES
  WORD name_chart
  .DEF PART_EXAMPLES
main_files: ; Those that show that a part is installed
  WORD name_write
  WORD name_sheet
  WORD name_slides
  WORD name_cards

;------------------------------------ Data ------------------------------------

target: .RES 1

program_end:
  .RES COPY_START - program_end ; An error here means that the program is too long
