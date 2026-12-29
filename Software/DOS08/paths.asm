; DOS08 - Paths like B:\Games\Notes, for the command line and programs
;
; The program contains these addresses in the RAM, 128 bytes for each:
;
;   line, path             At the start of a page
;   argument, leaf, part   At the start or in the middle of a page
;
; get_word uses line, with position = 0 at the start.
;
; To use a path: copy it to argument, call resolve, then the folder is selected
; and leaf is the name of the file.

ERROR_DRIVE = 10 ; Results after FILE_...
ERROR_LONG  = 11

; Copies the next word of the line to argument, X = its length. "" can be used
; for a name with spaces.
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

; Selects the folder of the path in argument. leaf = the part after the last
; "\", path_drive and path = the folder. X = FILE_...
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

; X = character of argument at path_index, "/" is the same as "\"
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

; X = letter -> number, or $FF
drive_number:
  CALL capital
  SUI X, 'A'
  IFLT X, 3, @end
  LDI X, $FF
@end:
  RTS

text_empty: .DEF 0

position:     .RES 1 ; In line
word_length:  .RES 1
quoted:       .RES 1
index:        .RES 1
copy_from:    .RES 2
copy_to:      .RES 2
path_drive:   .RES 1
path_index:   .RES 1
has_folder:   .RES 1 ; Not 0 if there was a drive or a folder in the path
select_index: .RES 1
