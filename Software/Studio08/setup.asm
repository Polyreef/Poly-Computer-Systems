; Studio08 - Setup: installs Studio08 for Desk08, changes its parts, or removes
; it
;
; A program for DOS, INSTALL on the disk of Studio08. Nothing is written before
; the user has answered everything. The newest system and desktop are also on the
; disk: an older Desk08 does not go back to Studio when a program ends.

.INC "../DOS08/dos08.asm"

TARGET_DRIVE = DRIVE_C
OPTION_ROW   = 13

COPY_START     = $6000 ; For copying.asm
BUFFER_SECTORS = 4     ; 2K, a step of the bar

; The parts that the user can select
PART_DEBUGGER = 0
PART_EDITORS  = 1
PART_MAKER    = 2
PART_HELP     = 3
PART_EXAMPLES = 4
PARTS         = 5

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
  CALL open_base
  TEXT name_apps
  INT FOLDER_OPEN
  IFNZ X, choose_new
  TEXT name_studio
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
  OPTION 0, option_debugger
  OPTION 1, option_editors
  OPTION 2, option_maker
  OPTION 3, option_help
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
  LOAD Z, total ; 2K each
  LDR Y, Z
  SHL Z
  LDI X, 7
@high:
  SHR Y
  SUI X, 1
  IFNZ X, @high
  CALL print_free
  SAY text_free
  LOAD2 free
  CALL print_free
  SAY text_free_end
  LOAD X, free ; It has to be more than 512K, that is always enough
  IFLT X, 2, @full
  GOTO @enough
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
  TEXT name_studio ; The folder
  CALL delete_part
  IFNZ X, failed
  CALL open_base
  IFNZ X, failed
  TEXT name_apps
  INT FOLDER_OPEN
  IFNZ X, failed
  TEXT name_studio
  CALL delete_one
  IFNZ X, failed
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

text_title: .DEF "\n  Studio08 Setup\n", 0

text_welcome:
  .DEF "\n    Welcome to Studio08!\n\n"
  .DEF "    Studio08 contains everything for making your own apps for Desk08 and\n"
  .DEF "    programs for DOS, on this computer:\n\n"
  .DEF "        Studio       Projects and the source editor\n"
  .DEF "        Builder      Makes a program from the source\n"
  .DEF "        Debugger     Shows a program step by step\n"
  .DEF "        Editors      For windows, icons and sounds\n"
  .DEF "        Disk maker   Your own disks with a setup\n"
  .DEF "        Help         Tutorials, and help for every word\n\n"
  .DEF "    To continue, press Enter. To go back to DOS, press Esc.\n", 0
text_new:
  .DEF "\n    How would you like to install Studio08?\n\n"
  .DEF "    The complete installation contains every tool and the examples. In the\n"
  .DEF "    custom one, you can choose the parts.\n\n"
  .DEF "    Studio will be on the desktop of Desk08.\n", 0
text_found:
  .DEF "\n    Studio08 is already on the hard drive.\n\n"
  .DEF "    An upgrade replaces it with the version on this disk. Your projects\n"
  .DEF "    stay as they are.\n\n"
  .DEF "    What would you like to do?\n", 0
text_parts:
  .DEF "\n    Which parts would you like to install?\n\n"
  .DEF "    Studio and Builder are always installed. Parts that are already on the\n"
  .DEF "    hard drive are not deleted. The examples replace the old ones if you\n"
  .DEF "    have changed them.\n\n"
  .DEF "    Space changes the selected one.\n", 0
text_summary:
  .DEF "\n    Setup is ready to install Studio08.\n\n"
  .DEF "        Folder           C:\\Desk08\n"
  .DEF "        Parts            Studio, ", 0
text_size: ; It is after ", "
  .DEF "Desk08 update\n"
  .DEF "        Size             ", 0
text_installing:
  .DEF "\n    Setup is installing Studio08 on the hard drive.\n\n"
  .DEF "    This takes about a minute.\n", 0
text_ready:
  .DEF "\n    Studio08 is installed.\n\n"
  .DEF "    Open Studio on the desktop of Desk08. For the first steps, press F1\n"
  .DEF "    there. The examples are in C:\\Desk08\\Projects.\n", 0
text_remove:
  .DEF "\n    Setup will remove Studio08.\n\n"
  .DEF "    Your projects in C:\\Desk08\\Projects are not deleted, and Desk08 stays\n"
  .DEF "    too.\n\n"
  .DEF "    Are you sure?\n", 0
text_removing:
  .DEF "\n    Setup is removing Studio08 from the hard drive.\n", 0
text_removed:
  .DEF "\n    Studio08 is removed.\n\n"
  .DEF "    Your projects are still on the hard drive.\n", 0
text_no_desk08:
  .DEF "\n    Studio08 needs Desk08 on the hard drive.\n\n"
  .DEF "    Insert the disk of Desk08 first, and install it:\n\n"
  .DEF "        A:\n"
  .DEF "        INSTALL\n\n"
  .DEF "    Then insert this disk again, and start INSTALL here too.\n", 0
text_failed:
  .DEF "\n    Setup could not finish.\n\n    ", 0
error_disk:
  .DEF "One of the disks cannot be used. Is the disk of Studio08 in the drive?\n", 0
error_name:
  .DEF "A file or folder on the hard drive cannot be changed: a folder has the\n"
  .DEF "    name of a file.\n", 0
text_wrong_disk:
  .DEF "Start this from the floppy disk of Studio08.\n", 0
text_left:
  .DEF "INSTALL starts the setup of Studio08 again.\n", 0
text_later:
  .DEF "Write DESK08 to start Desk08 with Studio08.\n", 0

option_upgrade:  .DEF " Upgrade Studio08 ", 0
option_remove:   .DEF " Remove Studio08 ", 0
option_debugger: .DEF " Debugger ", 0
option_editors:  .DEF " Editors for windows, icons and sounds ", 0
option_maker:    .DEF " Disk maker ", 0
option_help:     .DEF " Help: tutorials and every word ", 0
option_examples: .DEF " Examples: a game, a calculator and more ", 0
option_install:  .DEF " Install Studio08 now ", 0
option_yes:      .DEF " Yes, remove Studio08 ", 0

part_names:
  WORD part_debugger
  WORD part_editors
  WORD part_maker
  WORD part_help
  WORD part_examples
part_debugger: .DEF "Debugger, ", 0
part_editors:  .DEF "Editors, ", 0
part_maker:    .DEF "Disk maker, ", 0
part_help:     .DEF "Help,\n                         ", 0
part_examples: .DEF "Examples, ", 0

name_studio:   .DEF "Studio", 0
name_debugger: .DEF "Debugger", 0
name_designer: .DEF "Designer", 0
name_icons:    .DEF "Icon editor", 0
name_sounds:   .DEF "Sound editor", 0
name_maker:    .DEF "Disk maker", 0
name_setup:    .DEF "App setup", 0
name_help:     .DEF "Help", 0
name_topics:   .DEF "Topics", 0
name_projects: .DEF "Projects", 0

; The files and folders that belong to a part, others are always copied. The help
; topics must have other names.
PART_FILES = 9
part_files:
  WORD name_debugger
  .DEF PART_DEBUGGER
  WORD name_designer
  .DEF PART_EDITORS
  WORD name_icons
  .DEF PART_EDITORS
  WORD name_sounds
  .DEF PART_EDITORS
  WORD name_maker
  .DEF PART_MAKER
  WORD name_setup
  .DEF PART_MAKER
  WORD name_help
  .DEF PART_HELP
  WORD name_topics
  .DEF PART_HELP
  WORD name_projects
  .DEF PART_EXAMPLES
main_folder = name_studio
main_files: ; Those that show that a part is installed
  WORD name_debugger
  WORD name_designer
  WORD name_maker
  WORD name_help

;------------------------------------ Data ------------------------------------

target: .RES 1

program_end:
  .RES COPY_START - program_end ; An error here means that the program is too long
