; Installer - The common part of the setup programs of Desk08 and Office08
;
; The program includes this and screen.asm, copying.asm, deltree.asm. It has to
; contain these:
;
;   look, leave      Where the user can continue after a problem
;   TARGET_DRIVE     And target, the same
;   PARTS            Number of the parts that the user can select, they are apps
;                    except PART_EXAMPLES, the last one
;   FOLDERS, folder_names
;                    The folders of the disk that are copied: "Desk08" itself is
;                    the first one, the others are in that
;   PART_FILES, part_files
;                    Name and part of the files that are not always copied
;   main_files       The app of each part
;   text_failed, error_disk, error_name

; Every part is selected
select_all:
  LDI Z, 0
  LDI X, 1
@part:
  POINT parts
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, PARTS, @part
  RTS

; The user changes the selected parts, X = the last key
ask_parts:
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
  TEXT keys_parts
  CALL status
  PUT option_count, PARTS
  PUT option_checks, 1
  CALL select_option
  IFEQ X, KEY_ESCAPE, @end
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
  LDI X, KEY_ENTER
@end:
  RTS

; Selects the apps that are installed. The examples are not: the user could have
; changed them.
find_parts:
  LDI X, 0
@part:
  STORE index, X
  CALL open_base
  TEXT name_apps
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
  IFLT X, PART_EXAMPLES, @part
  PUT parts + PART_EXAMPLES, 0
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

; For copying.asm
open_source:
  INT DOS_HOME
  RTS

open_target:
  LOAD X, target
  INT FILE_MOUNT
  RTS

;------------------------------------ Texts -----------------------------------

text_free: .DEF "K\n        Free space       ", 0
text_more: .DEF "more than ", 0
text_free_end: .DEF "K\n", 0
text_no_space:
  .DEF "\n    There is not enough space on the hard drive. Delete some files, or\n"
  .DEF "    choose fewer parts.\n", 0
error_full: .DEF "The hard drive is full. Delete some files, then try it again.\n", 0
text_deleting: .DEF "Deleting ", 0
option_complete: .DEF " Complete installation ", 0
option_custom: .DEF " Custom: choose the parts ", 0
option_back: .DEF " Go back ", 0
option_start: .DEF " Start Desk08 now ", 0
option_dos: .DEF " Go back to DOS ", 0
option_no: .DEF " No, go back ", 0
keys_welcome: .DEF " Enter Continue   Esc Exit to DOS", 0
keys_options: .DEF " Up, Down Select   Enter Continue   Esc Back", 0
keys_parts: .DEF " Up, Down Select   Space Change   Enter Continue   Esc Back", 0
keys_copying: .DEF " Please wait, and do not turn off the computer", 0
keys_problem: .DEF " Enter Try again   Esc Exit to DOS", 0
keys_end: .DEF " Enter Exit to DOS", 0
name_dos: .DEF "DOS", 0
name_desk08: .DEF "Desk08", 0
name_apps: .DEF "Apps", 0
name_documents: .DEF "Documents", 0

;------------------------------------ Data ------------------------------------

parts:         .RES PARTS ; 1 = selected
part_index:    .RES 1
compared:      .RES 2
free:          .RES 2
number:        .RES 2
digit:         .RES 1
printed:       .RES 1
index:         .RES 1
result:        .RES 1
