; DOS08 - The command line: DOS/Command
;
; It is loaded again after every program, so it only remembers what is in
; DOS_STATE. A buffer for a text starts at the beginning of a page or its half,
; so a register is enough to go through it.

.INC "dos08.asm"

line     = $5000 ; What the user wrote, or a line of a batch file
argument     = $5080 ; The next word of it
path     = $5100 ; Selected folder of the disk in path_drive
leaf     = $5180 ; The last part of a path: a name that may not exist
from_path = $5200 ; For copying
to_path  = $5280
to_name  = $5300
part     = $5380
list     = $5400 ; Found files, LIST_BYTES for each
LIST_END = $6C00
buffer   = $6C00 ; Until PROGRAM_END
BUFFER_SECTORS = (PROGRAM_END - buffer) / 512

LIST_BYTES = 32 ; Name and type
LIST_MAX   = (LIST_END - list) / LIST_BYTES

PAGE_ROWS = 22 ; DIR and TYPE stop after this many lines

DOS_PROGRAM 32, 0

  LDI X, 0
  STORE GPU_CTRL, X ; The last program could change these
  STORE KEY_CTRL, X
  STORE MOUSE_CTRL, X
  STORE DISK_CTRL, X
  STORE SYS_CTRL, X
  STORE SYS_BANK, X
  STORE SND_CTRL, X
  STORE SND_PLAY, X
  STORE SND_PLAY + SND_VOICE, X
  STORE SND_PLAY + SND_VOICE * 2, X
  STORE SND_PLAY + SND_VOICE * 3, X
  STORE file_data + 34, X ; No open files
  STORE file_data + 51, X
  INT SET_INVERT
  LDI Z, IRQ_FRAME * 2
@vector:
  LOAD X, dos_vector
  LOAD Y, dos_vector + 1
  LDI M, IVT >> 8
  LDR N, Z
  STM X
  ADI N, 1
  STM Y
  ADI Z, 2
  IFLT Z, 16, @vector
  LOAD X, GPU_MODE
  IFEQ X, 80, @text_mode
  PUT GPU_MODE, 80
  INT CLEAR
@text_mode:
  LOAD X, dos_first
  IFEQ X, 0, next_command

  ; DOS has just started
  LDI X, 0
  LDI Z, 0
@clear:
  POINT dos_drive
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, dos_batch_path - dos_drive, @clear
  STORE dos_first, X
  STORE dos_batch_path, X
  LOAD X, dos_system
  STORE dos_drive, X
  SAY text_version
  SAY text_help_hint

  ; The commands in Startup are the first ones
  LOAD X, dos_system
  INT FILE_MOUNT
  TEXT name_startup
  INT FILE_OPEN
  IFNZ X, next_command
  LOAD X, dos_system
  ADI X, 1
  STORE dos_batch, X
  TEXT name_startup
  STORE2 copy_from
  TEXT dos_batch_path + PATH_BYTES
  CALL copy_text

next_command:
  LDI T, STACK & $FF
  LOAD X, dos_batch
  IFNZ X, @batch
  CALL new_line
@ask:
  CALL print_prompt
  INT READ_LINE
  STORE2 copy_from
  TEXT line
  CALL copy_text
  GOTO @run
@batch:
  CALL batch_line
  IFEQ X, 0, next_command
@run:
  CALL run_line
  GOTO next_command

print_prompt:
  LOAD X, dos_drive
  CALL print_drive
  LOAD X, dos_drive
  CALL drive_path
  INT PRINT
  LDI X, '>'
  INT PUT_CHAR
  RTS

; Prints "A:\" for drive X
print_drive:
  ADI X, 'A'
  INT PUT_CHAR
  LDI X, ':'
  INT PUT_CHAR
  LDI X, '\\'
  INT PUT_CHAR
  RTS

; Y:Z = current folder of drive X
drive_path:
  TEXT dos_paths
@next:
  IFEQ X, 0, @end
  SUI X, 1
  ADI Z, PATH_BYTES
  IFLT Z, PATH_BYTES, @carry
  GOTO @next
@carry:
  ADI Y, 1
  GOTO @next
@end:
  RTS

;-------------------------------- Running a line ------------------------------

run_line:
  PUT position, 0
  CALL get_word
  IFNZ X, @word
  RTS
@word:
  LOAD X, argument ; ":" and "REM" are comments, ":" can only be the first one
  IFEQ X, ':', @end
  LOAD X, argument + 2
  IFNZ X, @command
  LOAD X, argument + 1
  IFEQ X, ':', change_drive

@command: ; The letters at the start, so CD\ and CD.. work too
  TEXT commands
@entry:
  STORE2 entry
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, run_program
  LDI X, 0
  STORE index, X
@letter:
  LOAD2 entry
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  LOAD X, entry + 1
  ADI X, 1
  STM X
  IFNZ X, @same_page
  LOAD X, entry
  ADI X, 1
  STM X
@same_page:
  LOAD Z, index
  LDI M, argument >> 8
  LDR N, Z
  ADI N, argument & $FF
  LDM X
  CALL capital
  LDR Y, X
  POP X
  IFEQ X, 0, @name_end
  POINT @matches
  JER X, Y
@skip: ; To the next command
  IFEQ X, 0, @skip_address
  LOAD2 entry
  LDR M, Y
  LDR N, Z
  LDM X
  CALL next_byte
  STORE2 entry
  GOTO @skip
@skip_address:
  LOAD2 entry
  CALL next_byte
  CALL next_byte
  GOTO @entry
@matches:
  LOAD X, index
  ADI X, 1
  STM X
  GOTO @letter
@name_end:
  IFEQ Y, 0, @found
  IFEQ Y, '\\', @glued
  IFEQ Y, '.', @glued
  GOTO @skip_address
@glued: ; The rest of the word is the first argument
  LOAD X, position
  LOAD Y, word_length
  SUB X, Y
  LOAD Y, index
  ADD X, Y
  STORE position, X
@found:
  LOAD2 entry
  LDR M, Y
  LDR N, Z
  LDM X
  ADI N, 1 ; The addresses are never on 2 pages, see commands
  LDM Y
  LDR M, X
  LDR N, Y
  JMP
@end:
  RTS

; Y:Z += 1
next_byte:
  ADI Z, 1
  IFNZ Z, @end
  ADI Y, 1
@end:
  RTS

capital:
  IFLT X, 'a', @end
  IFLT X, 'z' + 1, @small
@end:
  RTS
@small:
  SUI X, 'a' - 'A'
  RTS

change_drive:
  LOAD X, argument
  CALL drive_number
  IFEQ X, $FF, bad_drive
  STORE path_drive, X
  INT FILE_MOUNT
  IFNZ X, error
  LOAD X, path_drive
  STORE dos_drive, X
  RTS

; X = letter -> number, or $FF
drive_number:
  CALL capital
  SUI X, 'A'
  IFLT X, 3, @end
  LDI X, $FF
@end:
  RTS

;----------------------------------- Programs ---------------------------------

; Looks for the program or batch file in the current folder, in DOS, then in the
; folder with the same name on the current drive and on the drive of DOS: Desk08
; is Desk08\Desk08
run_program:
  CALL resolve
  IFNZ X, unknown
  CALL open_leaf
  IFEQ X, 0, @found
  IFEQ X, FILE_NOT_FOUND, @search
  IFEQ X, FILE_DENIED, @search ; A folder has this name
  GOTO error
@search:
  LOAD X, has_folder
  IFNZ X, unknown
  LOAD X, dos_system
  TEXT name_dos
  CALL select
  IFNZ X, @own_folder
  CALL open_leaf
  IFEQ X, 0, @found
@own_folder:
  LOAD X, dos_drive
  TEXT leaf
  CALL select
  IFNZ X, @system_drive
  CALL open_leaf
  IFEQ X, 0, @found
@system_drive:
  LOAD X, dos_system
  TEXT leaf
  CALL select
  IFNZ X, unknown
  CALL open_leaf
  IFNZ X, unknown
@found:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_TEXT, start_batch
  IFEQ X, TYPE_PROGRAM, @program
  TEXT text_not_program
  GOTO say_line
@program:
  LOAD X, file_data + 80 ; The folder where it was found
  STORE dos_home, X
  LOAD2 file_data + 81
  STORE2 dos_home + 1
  LDI X, 1 ; Its header
  CALL read_buffer
  IFNZ X, error
  LOAD X, buffer
  IFEQ X, 'P', @maybe
  GOTO @desk08
@maybe:
  LOAD X, buffer + 1
  IFEQ X, '8', @dos
@desk08:
  TEXT text_needs_desk08
  GOTO say_line
@dos:
  LOAD X, buffer + 2
  IFLT X, (PROGRAM_END - PROGRAM) / 1024 + 1, @main_ok
  GOTO @no_memory
@main_ok:
  LOAD X, SYS_BANKS
  SHL X ; Banks -> K
  SHL X
  SHL X
  LOAD Y, buffer + 3
  POINT @no_memory
  JLR X, Y
  LOAD X, FILE_SIZE
  IFNZ X, @no_memory
  LOAD X, FILE_SIZE + 1
  IFLT X, (PROGRAM_END - PROGRAM) >> 8, @fits
@no_memory:
  SAY text_no_memory
  SAY text_needs
  LOAD X, buffer + 2
  LDR Y, X
  LOAD X, buffer + 3
  ADD X, Y
  INT PRINT_NUMBER
  SAY text_needs_end
  LOAD X, SYS_BANKS
  SHL X
  SHL X
  SHL X
  ADI X, 32
  INT PRINT_NUMBER
  TEXT text_k_dot
  GOTO say_line

@fits:
  LDI Z, 0 ; The arguments are the rest of the line, without the first spaces
  LOAD Y, position
@space:
  LDI M, line >> 8
  LDR N, Y
  LDM X
  IFEQ X, ' ', @skip
@copy:
  LDI M, line >> 8
  LDR N, Y
  LDM X
  POINT dos_arguments
  LDR O, Z
  STM X
  LDI O, 0
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @copy
  CALL open_leaf
  IFNZ X, error
  LOAD X, dos_drive ; The program starts in the current folder
  PSH X
  CALL drive_path
  POP X
  CALL select
  INT DOS_START
@skip:
  ADI Y, 1
  GOTO @space

unknown:
  TEXT text_unknown
  GOTO say_line

start_batch:
  LOAD X, path_drive
  ADI X, 1
  STORE dos_batch, X
  PUT dos_line, 0
  STORE dos_line + 1, X
  TEXT path
  STORE2 copy_from
  TEXT dos_batch_path
  CALL copy_text
  TEXT leaf
  STORE2 copy_from
  TEXT dos_batch_path + PATH_BYTES
  GOTO copy_text

; Loads the next line of the batch file to line, X is 0 if there are no more.
; The file is read again for each, because the last line could be a program.
batch_line:
  LOAD X, dos_batch
  SUI X, 1
  TEXT dos_batch_path
  CALL select
  IFNZ X, @missing
  TEXT dos_batch_path + PATH_BYTES
  INT FILE_OPEN
  IFNZ X, @missing
  LDI X, BUFFER_SECTORS
  CALL read_buffer
  IFEQ X, 0, @loaded
  IFEQ X, FILE_END, @end
@missing:
  PUT dos_batch, 0
  TEXT text_no_batch
  CALL say_line
  LDI X, 0
  RTS
@end:
  PUT dos_batch, 0
  RTS
@loaded:
  LOAD2 dos_line
  STORE2 entry
  LDI Z, 0
@next:
  STORE index, Z
  LOAD X, entry ; Every byte was used?
  LOAD Y, FILE_SIZE + 1
  POINT @inside
  JLR X, Y
  LOAD X, entry + 1
  LOAD Y, FILE_SIZE + 2
  POINT @inside
  JLR X, Y
  LOAD X, index
  IFEQ X, 0, @end
  LDI X, '\n'
  GOTO @character
@inside:
  LOAD2 entry
  LDI X, buffer >> 8
  ADD Y, X
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  LOAD2 entry
  CALL next_byte
  STORE2 entry
  POP X
@character:
  LOAD Z, index
  IFEQ X, '\n', @line_end
  IFLT X, ' ', @next
  IFEQ Z, LINE_BYTES - 1, @next
  LDI M, line >> 8
  LDR N, Z
  STM X
  ADI Z, 1
  GOTO @next
@line_end:
  LDI M, line >> 8
  LDR N, Z
  STM O
  LOAD2 entry
  STORE2 dos_line
  LOAD X, line
  IFEQ X, '@', @quiet ; It is not shown
  CALL print_prompt
  TEXT line
  CALL say_line
  LDI X, 1
  RTS
@quiet:
  PUT line, ' '
  LDI X, 1
  RTS

;------------------------------------ Paths -----------------------------------

; Copies the next word of the line to word, X = its length. "" can be used for a
; name with spaces.
get_word:
  LOAD Y, position
  LDI Z, 0
  PUT quoted, ' '
@space:
  LDI M, line >> 8
  LDR N, Y
  LDM X
  IFEQ X, ' ', @skip
  IFEQ X, '"', @quote
@next:
  LDI M, line >> 8
  LDR N, Y
  LDM X
  IFEQ X, 0, @end
  PSH Y
  LOAD Y, quoted
  POINT @word_end
  JER X, Y
  POP Y
  LDI M, argument >> 8
  LDR N, Z
  ADI N, argument & $FF
  STM X
  ADI Y, 1
  ADI Z, 1
  GOTO @next
@skip:
  ADI Y, 1
  GOTO @space
@quote:
  STORE quoted, X
  ADI Y, 1
  GOTO @next
@word_end:
  POP Y
  ADI Y, 1
@end:
  STORE position, Y
  LDI M, argument >> 8
  LDR N, Z
  ADI N, argument & $FF
  STM O
  ADI N, 1 ; The second character of an empty word is also 0
  STM O
  LDR X, Z
  STORE word_length, X
  RTS

; Selects the folder of the path in word. leaf = the part after the last "\",
; path_drive and path = the folder. X = FILE_...
resolve:
  LOAD X, dos_drive
  STORE path_drive, X
  LDI Z, 0
  STORE has_folder, Z
  LOAD X, argument + 1
  IFEQ X, ':', @drive
  GOTO @mount
@drive:
  LOAD X, argument
  CALL drive_number
  IFEQ X, $FF, @no_drive
  STORE path_drive, X
  LDI Z, 2
  STORE has_folder, Z
@mount:
  STORE path_index, Z
  CALL path_character
  IFEQ X, 0, @from_current
  IFEQ X, '\\', @from_root
@from_current:
  LOAD X, path_drive
  PSH X
  CALL drive_path
  POP X
  CALL select
  IFEQ X, FILE_NOT_FOUND, @lost
  IFNZ X, @end
  GOTO @part
@lost: ; Another disk was inserted
  LOAD X, path_drive
  CALL drive_path
  LDR M, Y
  LDR N, Z
  STM O
@from_root:
  LOAD X, path_drive
  TEXT text_empty
  CALL select
  IFNZ X, @end
  CALL path_character
  IFEQ X, '\\', @skip
  GOTO @part
@skip:
  LOAD X, path_index
  ADI X, 1
  STM X
  STORE has_folder, X

@part:
  PUT index, 0
@next:
  CALL path_character
  IFEQ X, 0, @last
  IFEQ X, '\\', @folder
  LOAD Z, index
  IFEQ Z, NAME_BYTES - 1, @too_long
  LDI M, leaf >> 8
  LDR N, Z
  ADI N, leaf & $FF
  STM X
  ADI Z, 1
  STORE index, Z
  LOAD X, path_index
  ADI X, 1
  STM X
  GOTO @next
@last:
  CALL @finish
  LDI X, 0
@end:
  RTS
@folder:
  LOAD X, path_index
  ADI X, 1
  STM X
  STORE has_folder, X
  CALL @finish
  CALL enter
  IFEQ X, 0, @part
  RTS
@finish:
  LOAD Z, index
  LDI M, leaf >> 8
  LDR N, Z
  ADI N, leaf & $FF
  STM O
  RTS
@no_drive:
  LDI X, ERROR_DRIVE
  RTS
@too_long:
  LDI X, FILE_BAD_NAME
  RTS

; X = character of word at path_index, "/" is the same as "\"
path_character:
  LOAD Z, path_index
  LDI M, argument >> 8
  LDR N, Z
  ADI N, argument & $FF
  LDM X
  IFEQ X, '/', @slash
  RTS
@slash:
  LDI X, '\\'
  RTS

; Opens the folder with the name in leaf, and adds it to path. X = FILE_...
enter:
  LOAD X, leaf
  IFEQ X, 0, @end
  IFEQ X, '.', @dot
@folder:
  TEXT leaf
  INT FOLDER_OPEN
  IFNZ X, @end
  CALL path_end
  IFEQ Z, path & $FF, @copy
  LDI M, path >> 8
  LDR N, Z
  LDI X, '\\'
  STM X
  ADI Z, 1
@copy:
  LDI Y, 0
@next:
  POINT FILE_ENTRY
  LDR O, Y
  LDM X
  LDI O, 0
  LDI M, path >> 8
  LDR N, Z
  STM X
  IFEQ X, 0, @done
  ADI Y, 1
  ADI Z, 1
  IFLT Z, (path & $FF) + PATH_BYTES, @next
  PUT path, 0 ; It would not fit into dos_paths
  LDI X, ERROR_LONG
  RTS
@done:
  LDI X, 0
  STORE leaf, X
@end:
  RTS
@dot:
  LOAD X, leaf + 1
  IFEQ X, 0, @done
  IFEQ X, '.', @maybe_up
  GOTO @folder
@maybe_up:
  LOAD X, leaf + 2
  IFNZ X, @folder
  TEXT leaf
  INT FOLDER_OPEN
  IFNZ X, @end
  CALL path_end
@back: ; Until the last "\"
  IFEQ Z, path & $FF, @cut
  SUI Z, 1
  LDI M, path >> 8
  LDR N, Z
  LDM X
  IFEQ X, '\\', @cut
  GOTO @back
@cut:
  LDI M, path >> 8
  LDR N, Z
  STM O
  GOTO @done

; Z, M:N = the end of path
path_end:
  LDI Z, path & $FF
@next:
  LDI M, path >> 8
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  ADI Z, 1
  GOTO @next
@end:
  LDI M, path >> 8
  LDR N, Z
  RTS

; Selects the folder at Y:Z on drive X, X = FILE_...
select:
  STORE path_drive, X
  STORE2 copy_from
  TEXT path
  CALL copy_text
  LOAD X, path_drive
  INT FILE_MOUNT
  IFNZ X, @end
  LDI Z, 0
@part:
  LDI Y, 0
@next:
  STORE select_index, Z
  LDI M, path >> 8
  LDR N, Z
  LDM X
  IFEQ X, 0, @open
  IFEQ X, '\\', @open
  LDI M, part >> 8
  LDR N, Y
  ADI N, part & $FF
  STM X
  ADI Y, 1
  ADI Z, 1
  GOTO @next
@open:
  IFEQ Y, 0, @root
  LDI M, part >> 8
  LDR N, Y
  ADI N, part & $FF
  STM O
  PSH X
  TEXT part
  INT FOLDER_OPEN
  POP Y
  IFNZ X, @end
  IFEQ Y, 0, @end
  LOAD Z, select_index
  ADI Z, 1
  GOTO @part
@root:
  LDI X, 0
@end:
  RTS

open_leaf:
  TEXT leaf
  INT FILE_OPEN
  RTS

; Copies the text at copy_from to Y:Z
copy_text:
  STORE2 copy_to
@next:
  LOAD2 copy_from
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  CALL next_byte
  STORE2 copy_from
  LOAD2 copy_to
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  IFEQ X, 0, @end
  CALL next_byte
  STORE2 copy_to
  GOTO @next
@end:
  RTS

; Reads X sectors at most to buffer
read_buffer:
  PSH X
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, 0
  POP X
  INT FILE_READ
  RTS

; Finds the files that match leaf in the selected folder. "*" at the end means
; any characters. X = FILE_..., count = number of files.
make_list:
  LDI X, 0
  STORE count, X
  LOAD X, leaf ; "*.*" is everything too
  IFEQ X, '*', @all
  GOTO @start
@all:
  PUT leaf + 1, 0
@start:
  PUT entry, list >> 8
  PUT entry + 1, 0
  INT FOLDER_FIRST
@next:
  IFEQ X, FILE_END, @end
  IFNZ X, @error
  CALL matches
  IFEQ X, 0, @skip
  LOAD X, count
  IFEQ X, LIST_MAX, @end
  ADI X, 1
  STORE count, X
  LDI Z, 0
@copy:
  POINT FILE_ENTRY
  LDR O, Z
  LDM X
  LDI O, 0
  PSH X
  LOAD X, entry
  LOAD N, entry + 1
  LDR M, X
  LDR O, Z
  POP X
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, LIST_BYTES, @copy
  LOAD2 entry
  LDI X, LIST_BYTES
  CALL add
  STORE2 entry
@skip:
  INT FOLDER_NEXT
  GOTO @next
@end:
  LDI X, 0
  LOAD Y, count
  IFNZ Y, @error
  LDI X, FILE_NOT_FOUND
@error:
  RTS

; X is not 0 if FILE_ENTRY matches leaf. ".." never does.
matches:
  LOAD X, FILE_ENTRY
  IFEQ X, '.', @maybe_dots
@start:
  LDI Z, 0
@next:
  LDI M, leaf >> 8
  LDR N, Z
  ADI N, leaf & $FF
  LDM X
  IFEQ X, '*', @yes
  CALL capital
  PSH X
  POINT FILE_ENTRY
  LDR O, Z
  LDM X
  LDI O, 0
  CALL capital
  LDR Y, X
  POP X
  POINT @same
  JER X, Y
@no:
  LDI X, 0
  RTS
@same:
  ADI Z, 1
  IFNZ X, @next
@yes:
  LDI X, 1
  RTS
@maybe_dots:
  LOAD X, FILE_ENTRY + 1
  IFEQ X, '.', @second
  GOTO @start
@second:
  LOAD X, FILE_ENTRY + 2
  IFEQ X, 0, @no
  GOTO @start

; Y:Z += X
add:
  ADD Z, X
  POINT @carry
  JLR Z, X
  RTS
@carry:
  ADI Y, 1
  RTS

; Copies the name of file X in the list to leaf, X = its type
take_item:
  TEXT list
@next:
  IFEQ X, 0, @found
  PSH X
  LDI X, LIST_BYTES
  CALL add
  POP X
  SUI X, 1
  GOTO @next
@found:
  STORE2 copy_from
  LDI O, ENTRY_TYPE
  LDR M, Y
  LDR N, Z
  LDM X
  LDI O, 0
  PSH X
  TEXT leaf
  CALL copy_text
  POP X
  RTS

;----------------------------------- Messages ---------------------------------

say_line:
  INT PRINT
new_line:
  LDI X, '\n'
  INT PUT_CHAR
  RTS

bad_drive:
  LDI X, ERROR_DRIVE

ERROR_DRIVE = 10 ; After FILE_...
ERROR_LONG  = 11

; Prints the message of error X
error:
  TEXT error_texts
@next:
  IFEQ X, 1, say_line
  PSH X
@skip:
  LDR M, Y
  LDR N, Z
  LDM X
  CALL next_byte
  IFNZ X, @skip
  POP X
  SUI X, 1
  GOTO @next

; Asks a question, X is not 0 if the answer is yes
ask:
  INT PRINT
  SAY text_yes_no
@wait:
  INT GET_KEY
  CALL capital
  IFEQ X, 'Y', @yes
  IFEQ X, 'N', @no
  IFEQ X, KEY_ESCAPE, @no
  GOTO @wait
@yes:
  TEXT text_yes
  CALL say_line
  LDI X, 1
  RTS
@no:
  TEXT text_no
  CALL say_line
  LDI X, 0
  RTS

; One more line was printed, it waits at the end of the screen. X is 0 if the
; user pressed Escape.
count_line:
  LOAD X, rows
  ADI X, 1
  STM X
  IFLT X, PAGE_ROWS, @end
  PUT rows, 0
  SAY text_more
  INT GET_KEY
  PSH X
  CALL new_line
  POP X
  IFEQ X, KEY_ESCAPE, @stop
@end:
  LDI X, 1
  RTS
@stop:
  LDI X, 0
  RTS

; Prints the 3 bytes in number, 8 characters wide
print_number:
  PUT index, 0
  STORE printed, X
@place:
  PUT digit, 0
@subtract: ; number - place
  LOAD Z, index
  POINT places + 2
  LDR O, Z
  LDM Y
  LDI O, 0
  LOAD X, number + 2
  LDI Z, 0
  POINT @no_borrow_1
  JLR Y, X
  JER Y, X
  LDI Z, 1
@no_borrow_1:
  SUB X, Y
  STORE difference + 2, X
  PSH Z
  LOAD Z, index
  POINT places + 1
  LDR O, Z
  LDM Y
  LDI O, 0
  POP Z
  LOAD X, number + 1
  CALL @middle
  STORE difference + 1, X
  PSH Z
  LOAD Z, index
  POINT places
  LDR O, Z
  LDM Y
  LDI O, 0
  POP Z
  LOAD X, number
  CALL @middle
  STORE difference, X
  IFNZ Z, @digit ; The place is larger than the rest
  STORE number, X
  LOAD X, difference + 1
  STORE number + 1, X
  LOAD X, difference + 2
  STORE number + 2, X
  LOAD X, digit
  ADI X, 1
  STM X
  STORE printed, X
  GOTO @subtract
@digit:
  LOAD X, printed
  IFNZ X, @print
  LOAD X, index
  IFEQ X, 21, @print ; The last one
  LDI X, ' '
  GOTO @put
@print:
  LOAD X, digit
  ADI X, '0'
@put:
  INT PUT_CHAR
  LOAD X, index
  ADI X, 3
  STM X
  IFLT X, 24, @place
  RTS
@middle: ; X = X - Y - Z, Z = the next borrow
  PSH Z
  LDI Z, 0
  POINT @no_borrow_2
  JLR Y, X
  JER Y, X
  LDI Z, 1
@no_borrow_2:
  SUB X, Y
  POP Y
  IFEQ Y, 0, @middle_end
  IFNZ X, @not_zero
  LDI Z, 1
@not_zero:
  SUI X, 1
@middle_end:
  RTS

places: ; 3 bytes each
  .DEF $98, $96, $80 ; 10000000
  .DEF $0F, $42, $40
  .DEF $01, $86, $A0
  .DEF $00, $27, $10
  .DEF $00, $03, $E8
  .DEF $00, $00, $64
  .DEF $00, $00, $0A
  .DEF $00, $00, $01

;----------------------------------- Commands ---------------------------------

command_help:
  TEXT text_help
  GOTO say_line

command_ver:
  TEXT text_version
  GOTO say_line

command_cls:
  INT CLEAR
  RTS

command_rem:
  RTS

command_echo:
  LOAD Z, position
  TEXT line
  LOAD X, position
  CALL add
  GOTO say_line

command_pause:
  SAY text_pause
  INT GET_KEY
  GOTO new_line

command_mem:
  SAY text_mem_model
  LOAD X, SYS_MODEL
  INT PRINT_NUMBER
  SAY text_mem_main
  LOAD X, SYS_BANKS
  SHL X
  SHL X
  SHL X
  INT PRINT_NUMBER
  TEXT text_mem_high
  GOTO say_line

command_restart:
  LDI M, 0
  LDI N, 0
  JMP

; Loads the argument, and resolves it. X is not 0 if there was a problem, and
; the message was printed.
need_path:
  CALL get_word
  IFNZ X, @word
  TEXT text_missing
  CALL say_line
  LDI X, 1
  RTS
@word:
  CALL resolve
  IFNZ X, @error
  RTS
@error:
  CALL error
  LDI X, 1
  RTS

command_cd:
  CALL get_word
  IFNZ X, @change
  LOAD X, dos_drive
  CALL print_drive
  LOAD X, dos_drive
  CALL drive_path
  GOTO say_line
@change:
  CALL resolve
  IFNZ X, error
  CALL enter
  IFNZ X, @error
  LOAD X, path_drive
  CALL drive_path
  STORE2 copy_to
  TEXT path
  STORE2 copy_from
  LOAD2 copy_to
  GOTO copy_text
@error:
  IFEQ X, FILE_DENIED, @not_folder
  GOTO error
@not_folder:
  TEXT text_not_folder
  GOTO say_line

command_md:
  CALL need_path
  IFNZ X, @end
  TEXT leaf
  INT FOLDER_CREATE
  IFNZ X, error
@end:
  RTS

command_rd:
  CALL need_path
  IFNZ X, @end
  CALL leaf_type
  IFEQ X, TYPE_FOLDER, @delete
  IFEQ X, $FF, @end
  TEXT text_not_folder
  GOTO say_line
@delete:
  CALL is_current
  IFNZ X, @current
  TEXT leaf
  INT FILE_DELETE
  IFNZ X, error
@end:
  RTS
@current:
  TEXT text_current
  GOTO say_line

; X is not 0 if path and leaf are the start of the current folder of the drive
is_current:
  CALL path_end
  IFEQ Z, path & $FF, @compare
  LDI M, path >> 8
  LDR N, Z
  LDI X, '\\'
  STM X
  ADI Z, 1
@compare: ; First path, then leaf: Y is the place in the current folder
  LDI Y, 0
  PSH Z
  LOAD X, path_drive
  CALL drive_path
  STORE2 entry
  POP Z
  STORE index, Z
  LDI Z, 0
@path:
  LOAD X, index
  POINT @leaf
  JER X, Z
  LDI M, path >> 8
  LDR N, Z
  LDM X
  CALL @same
  IFNZ X, @no
  ADI Z, 1
  GOTO @path
@leaf:
  STORE index, Z
  LDI Z, 0
@next:
  LDI M, leaf >> 8
  LDR N, Z
  ADI N, leaf & $FF
  LDM X
  IFEQ X, 0, @end
  CALL @same
  IFNZ X, @no
  ADI Z, 1
  GOTO @next
@end: ; The name has to end there too
  CALL @take
  IFEQ X, 0, @yes
  IFEQ X, '\\', @yes
@no:
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS
@same: ; X is 0 if it is the same as the next one in the current folder
  CALL capital
  PSH X
  CALL @take
  CALL capital
  LDR Y, X
  POP X
  EOR X, Y
  RTS
@take:
  PSH Z
  LOAD2 entry
  LDR M, Y
  LDR N, Z
  LDM X
  CALL next_byte
  STORE2 entry
  POP Z
  RTS

; X = type of the file leaf, or $FF after a message
leaf_type:
  CALL make_list
  IFNZ X, @error
  LOAD X, count
  IFEQ X, 1, @one
  LDI X, FILE_BAD_NAME
@error:
  CALL error
  LDI X, $FF
  RTS
@one:
  LDI X, 0
  GOTO take_item

command_ren:
  CALL need_path
  IFNZ X, @end
  CALL get_word
  IFNZ X, @rename
  TEXT text_missing
  GOTO say_line
@rename:
  CALL is_current
  IFNZ X, @current
  TEXT argument
  STORE2 FILE_NEW
  TEXT leaf
  INT FILE_RENAME
  IFNZ X, error
@end:
  RTS
@current:
  TEXT text_current
  GOTO say_line

command_del:
  CALL need_path
  IFNZ X, @end
  CALL has_star
  IFEQ X, 0, @sure
  TEXT text_del_all
  CALL ask
  IFEQ X, 0, @end
@sure:
  CALL make_list
  IFNZ X, error
  PUT item, 0
  STORE done, X
@next:
  LOAD X, item
  CALL take_item
  IFEQ X, TYPE_FOLDER, @skip
  TEXT leaf
  INT FILE_DELETE
  IFNZ X, error
  LOAD X, done
  ADI X, 1
  STM X
@skip:
  LOAD X, item
  ADI X, 1
  STM X
  LOAD Y, count
  POINT @next
  JLR X, Y
  LOAD X, done
  IFNZ X, @end
  TEXT text_use_rd
  GOTO say_line
@end:
  RTS

; X is not 0 if there is a "*" in leaf
has_star:
  LDI Z, leaf & $FF
@next:
  LDI M, leaf >> 8
  LDR N, Z
  LDM X
  ADI Z, 1
  IFEQ X, 0, @end
  IFEQ X, '*', @end
  GOTO @next
@end:
  RTS

command_type:
  CALL need_path
  IFNZ X, @end
  CALL open_leaf
  IFNZ X, error
  PUT rows, 0
@part:
  LOAD X, FILE_SIZE + 5 ; What is left, see file_left in file08.asm
  STORE left, X
  LOAD2 FILE_SIZE + 6
  STORE2 left + 1
  LDI X, BUFFER_SECTORS
  CALL read_buffer
  IFEQ X, FILE_END, new_line
  IFNZ X, error
  TEXT buffer
  STORE2 entry
@next:
  LOAD X, left
  LOAD Y, left + 1
  IOR X, Y
  LOAD Y, left + 2
  IOR X, Y
  IFEQ X, 0, new_line
  LOAD2 entry
  IFEQ Y, PROGRAM_END >> 8, @part
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  CALL next_byte
  STORE2 entry
  LOAD X, left + 2 ; left -= 1
  SUI X, 1
  STM X
  IFEQ X, $FF, @borrow
@counted:
  POP X
  IFEQ X, '\n', @line
  IFLT X, ' ', @dot
  IFLT X, $7F, @print
@dot:
  LDI X, '.'
@print:
  INT PUT_CHAR
  GOTO @next
@line:
  CALL new_line
  CALL count_line
  IFNZ X, @next
@end:
  RTS
@borrow:
  LOAD X, left + 1
  SUI X, 1
  STM X
  IFEQ X, $FF, @borrow_high
  GOTO @counted
@borrow_high:
  LOAD X, left
  SUI X, 1
  STM X
  GOTO @counted

;-------------------------------------- DIR -----------------------------------

command_dir:
  CALL get_word
  CALL resolve ; The current folder if there is no word
  IFNZ X, error
  CALL has_star
  IFNZ X, @list
  LOAD X, leaf
  IFEQ X, 0, @everything
  CALL enter
  IFEQ X, 0, @everything
  IFEQ X, FILE_DENIED, @list ; It is a file
  GOTO error
@everything:
  PUT leaf, '*'
  PUT leaf + 1, 0
@list:
  PUT rows, 4
  LOAD X, path_drive ; The label is in the first sector
  STORE IO_DRIVE, X
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, buffer >> 8
  INT READ_SECTOR
  IFNZ X, error
  SAY text_dir_disk
  LOAD X, path_drive
  ADI X, 'A'
  INT PUT_CHAR
  SAY text_dir_label
  TEXT buffer + $1EC
  CALL say_line
  SAY text_dir_folder
  LOAD X, path_drive
  CALL print_drive
  TEXT path
  CALL say_line
  CALL new_line

  CALL make_list
  IFNZ X, @problem
  PUT item, 0
@next:
  LOAD X, item
  CALL take_item
  STORE type, X
  LDI X, ' '
  INT PUT_CHAR
  SAY leaf
  LDI Z, leaf & $FF ; Spaces until column 24
@length:
  LDI M, leaf >> 8
  LDR N, Z
  LDM X
  IFEQ X, 0, @pad
  ADI Z, 1
  GOTO @length
@pad:
  PSH Z
  LDI X, ' '
  INT PUT_CHAR
  POP Z
  ADI Z, 1
  IFLT Z, (leaf & $FF) + 23, @pad
  LOAD X, type
  IFLT X, 5, @known
  LDI X, 0
@known:
  SHL X
  SHL X
  SHL X
  TEXT text_types
  CALL add
  INT PRINT
  LOAD X, type
  IFEQ X, TYPE_FOLDER, @no_size
  LOAD X, item
  CALL item_address
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_SIZE
  LDM X
  LDI O, ENTRY_SIZE + 1
  LDM Y
  LDI O, ENTRY_SIZE + 2
  LDM Z
  LDI O, 0
  STORE number, X
  STORE2 number + 1
  CALL print_number
@no_size:
  CALL new_line
  CALL count_line
  IFEQ X, 0, @end
  LOAD X, item
  ADI X, 1
  STM X
  LOAD Y, count
  POINT @next
  JLR X, Y
@space:
  LDI X, ' '
  INT PUT_CHAR
  LOAD X, count
  INT PRINT_NUMBER
  SAY text_dir_files
  INT FILE_SPACE
  STORE2 number + 1
  PUT number, 0
  CALL print_number
  TEXT text_dir_free
  GOTO say_line
@problem:
  IFEQ X, FILE_NOT_FOUND, @space
  GOTO error
@end:
  RTS

; Y:Z = address of file X in the list
item_address:
  TEXT list
@next:
  IFEQ X, 0, @end
  PSH X
  LDI X, LIST_BYTES
  CALL add
  POP X
  SUI X, 1
  GOTO @next
@end:
  RTS

;------------------------------------- COPY -----------------------------------

command_copy:
  CALL need_path
  IFNZ X, @end
  CALL has_star
  STORE star, X
  CALL make_list
  IFNZ X, error
  LOAD X, path_drive
  STORE from_drive, X
  TEXT path
  STORE2 copy_from
  TEXT from_path
  CALL copy_text

  ; The other one is a folder or a new name. Without it, the current folder.
  CALL get_word
  CALL resolve
  IFNZ X, error
  CALL enter
  IFEQ X, 0, @folder
  IFEQ X, FILE_NOT_FOUND, @folder
  IFEQ X, FILE_DENIED, @folder ; This name is used by a file
  GOTO error
@folder:
  LOAD X, path_drive
  STORE to_drive, X
  TEXT path
  STORE2 copy_from
  TEXT to_path
  CALL copy_text
  TEXT leaf
  STORE2 copy_from
  TEXT to_name
  CALL copy_text
  LOAD X, to_name
  IFEQ X, 0, @start
  LOAD X, star
  IFEQ X, 0, @start
  TEXT text_not_folder ; More files cannot have the same name
  GOTO say_line

@start:
  PUT item, 0
  STORE done, X
@next:
  LOAD X, item
  CALL take_item
  IFEQ X, TYPE_FOLDER, @skip
  STORE type, X
  LOAD X, star
  IFEQ X, 0, @quiet
  TEXT leaf
  CALL say_line
@quiet:
  CALL copy_file
  IFNZ X, @end
@skip:
  LOAD X, item
  ADI X, 1
  STM X
  LOAD Y, count
  POINT @next
  JLR X, Y
  LDI X, ' '
  INT PUT_CHAR
  LOAD X, done
  INT PRINT_NUMBER
  TEXT text_copied
  GOTO say_line
@end:
  RTS

; Copies the file leaf from from_path to to_path. It has another name until it
; is complete. X is not 0 if there was an error, after its message.
copy_file:
  LOAD X, from_drive
  TEXT from_path
  CALL select
  IFNZ X, copy_error
  CALL open_leaf
  IFNZ X, copy_error
  INT FILE_SWAP

  LOAD X, to_name ; The new name is the same if there is no other
  IFNZ X, @named
  TEXT leaf
  STORE2 new_name
  GOTO @select
@named:
  TEXT to_name
  STORE2 new_name
@select:
  LOAD X, to_drive
  TEXT to_path
  CALL select
  IFNZ X, copy_error
  LOAD2 new_name
  INT FILE_OPEN ; Is there one with this name?
  IFEQ X, FILE_NOT_FOUND, @create
  IFNZ X, copy_error
  CALL same_file
  IFEQ X, 0, @itself
  INT FILE_CLOSE
  LOAD2 new_name
  INT PRINT
  TEXT text_replace
  CALL ask
  IFNZ X, @create
  LDI X, 0 ; Only this one is left out
  RTS
@itself:
  TEXT text_itself
  CALL say_line
  LDI X, 1
  RTS

@create:
  TEXT name_temporary
  INT FILE_DELETE
  LOAD X, type
  TEXT name_temporary
  INT FILE_CREATE
  IFNZ X, copy_error
@part:
  INT FILE_SWAP
  LOAD X, FILE_SIZE + 5 ; What is left of it
  LOAD Y, FILE_SIZE + 6
  LOAD Z, FILE_SIZE + 7
  IFNZ X, @full
  IFLT Y, BUFFER_SECTORS * 2, @amount
@full:
  LDI Y, BUFFER_SECTORS * 2
  LDI Z, 0
@amount:
  STORE2 amount
  LDI X, BUFFER_SECTORS
  CALL read_buffer
  PSH X
  INT FILE_SWAP
  POP X
  IFEQ X, FILE_END, @complete
  IFNZ X, @failed
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, 0
  LOAD2 amount
  INT FILE_WRITE
  IFNZ X, @failed
  GOTO @part

@complete:
  INT FILE_CLOSE
  IFNZ X, @failed
  LOAD2 new_name
  INT FILE_DELETE
  IFEQ X, FILE_NOT_FOUND, @rename
  IFNZ X, @failed
@rename:
  LOAD2 new_name
  STORE2 FILE_NEW
  TEXT name_temporary
  INT FILE_RENAME
  IFNZ X, @failed
  LOAD X, done
  ADI X, 1
  STM X
  LDI X, 0
  RTS
@failed:
  PSH X
  INT FILE_CLOSE
  TEXT name_temporary
  INT FILE_DELETE
  POP X
copy_error:
  CALL error
  LDI X, 1
  RTS

; X is 0 if the open file is the other one: the same drive and place
same_file:
  LOAD X, file_data + 35
  LOAD Y, file_data + 51 + 1
  EOR X, Y
  IFNZ X, @end
  LDI Z, 0
@next:
  POINT file_data + 47
  LDR O, Z
  LDM X
  POINT file_data + 51 + 13
  LDM Y
  LDI O, 0
  EOR X, Y
  IFNZ X, @end
  ADI Z, 1
  IFLT Z, 4, @next
  LDI X, 0
@end:
  RTS

;------------------------------------- Data -----------------------------------

command_table_start:
; It fits on one page, so the addresses can be loaded easily
.ORG (command_table_start + $FF) & $FF00
commands:
  .DEF "HELP", 0
  WORD command_help
  .DEF "VER", 0
  WORD command_ver
  .DEF "CLS", 0
  WORD command_cls
  .DEF "DIR", 0
  WORD command_dir
  .DEF "CD", 0
  WORD command_cd
  .DEF "MD", 0
  WORD command_md
  .DEF "RD", 0
  WORD command_rd
  .DEF "COPY", 0
  WORD command_copy
  .DEF "DEL", 0
  WORD command_del
  .DEF "REN", 0
  WORD command_ren
  .DEF "TYPE", 0
  WORD command_type
  .DEF "MEM", 0
  WORD command_mem
  .DEF "ECHO", 0
  WORD command_echo
  .DEF "PAUSE", 0
  WORD command_pause
  .DEF "REM", 0
  WORD command_rem
  .DEF "RESTART", 0
  WORD command_restart
  .DEF 0

text_version: .DEF "DOS08 version 1\n", 0
text_help_hint: .DEF "HELP shows the commands.\n", 0
text_help:
  .DEF "DIR [path]         Shows the files\n"
  .DEF "CD [folder]        Shows or changes the current folder, CD .. goes back\n"
  .DEF "A: B: C:           Changes the current drive\n"
  .DEF "TYPE file          Shows a text\n"
  .DEF "COPY file [path]   Copies files, * at the end means any characters\n"
  .DEF "DEL file           Deletes files\n"
  .DEF "REN file name      Renames a file or a folder\n"
  .DEF "MD folder          Creates a folder\n"
  .DEF "RD folder          Deletes an empty folder\n"
  .DEF "MEM                Shows the memory\n"
  .DEF "CLS, VER, RESTART\n"
  .DEF "ECHO, PAUSE, REM   For batch files: texts that contain commands\n"
  .DEF "FORMAT drive:      Deletes everything from a disk\n"
  .DEF "SYS drive:         Copies DOS to a disk\n\n"
  .DEF "The name of a program starts it. Names with spaces need \"\".", 0
text_unknown:      .DEF "There is no such command or program.", 0
text_not_program:  .DEF "This file is not a program.", 0
text_needs_desk08: .DEF "This program cannot run in DOS, it needs Desk08.", 0
text_no_memory:    .DEF "Not enough memory.\n", 0
text_needs:        .DEF "This program needs ", 0
text_needs_end:    .DEF "K, this computer has ", 0
text_k_dot:        .DEF "K for programs.", 0
text_no_batch:     .DEF "The batch file is missing.", 0
text_missing:      .DEF "Something is missing after the command, see HELP.", 0
text_not_folder:   .DEF "This is not a folder.", 0
text_current:      .DEF "This folder is being used, go to another one first.", 0
text_use_rd:       .DEF "Use RD to delete a folder.", 0
text_del_all:      .DEF "Delete all of them?", 0
text_yes_no:       .DEF " (Y/N) ", 0
text_yes:          .DEF "Yes", 0
text_no:           .DEF "No", 0
text_more:         .DEF "Press a key to continue, Esc to stop ", 0
text_pause:        .DEF "Press a key to continue ", 0
text_replace:      .DEF " already exists. Replace it?", 0
text_itself:       .DEF "A file cannot be copied to itself.", 0
text_copied:       .DEF " file(s) copied", 0
text_mem_model:    .DEF "Poly P08 Model ", 0
text_mem_main:     .DEF "\nMain memory: 32K, all of it is free for programs\nHigh memory: ", 0
text_mem_high:     .DEF "K", 0
text_dir_disk:     .DEF " Disk in drive ", 0
text_dir_label:    .DEF ": ", 0
text_dir_folder:   .DEF " Folder ", 0
text_dir_files:    .DEF " file(s),", 0
text_dir_free:     .DEF "K free", 0
text_empty:        .DEF 0

text_types: ; 8 bytes for each
  .DEF "Data   ", 0
  .DEF "Folder ", 0
  .DEF "Program", 0
  .DEF "Text   ", 0
  .DEF "Picture", 0

error_texts: ; From FILE_ERROR
  .DEF "The disk cannot be used. Is there a disk in the drive?", 0
  .DEF "There is no such file or folder.", 0
  .DEF "This name already exists.", 0
  .DEF "The disk is full.", 0
  .DEF "The disk is not formatted, see FORMAT.", 0
  .DEF "This name cannot be used.", 0
  .DEF "This is not possible with a folder or this file.", 0
  .DEF "The folder is not empty.", 0
  .DEF "The file has ended.", 0
  .DEF "There is no such drive.", 0
  .DEF "The path is too long.", 0

name_startup:   .DEF "Startup", 0
name_dos:       .DEF "DOS", 0
name_temporary: .DEF "DOS new file", 0

position:    .RES 1 ; In line
word_length: .RES 1
quoted:      .RES 1
index:       .RES 1
entry:       .RES 2
copy_from:   .RES 2
copy_to:     .RES 2
path_drive:  .RES 1
path_index:  .RES 1
has_folder:  .RES 1 ; Not 0 if there was a drive or a folder in the path
select_index: .RES 1
count:       .RES 1
item:        .RES 1
done:        .RES 1
type:        .RES 1
rows:        .RES 1
number:      .RES 3
difference:  .RES 3
digit:       .RES 1
printed:     .RES 1
left:        .RES 3
star:        .RES 1
from_drive:  .RES 1
to_drive:    .RES 1
new_name:    .RES 2
amount:      .RES 2
command_end: ; Must be before line
