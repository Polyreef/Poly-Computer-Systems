; DOS08 - Copies a folder with everything in it, for SYS, INSTALL and Setup
;
; The program contains these:
;
;   open_source    Selects the folder on the first disk that contains it, X =
;                  FILE_...
;   COPY_START     At the start of a page: 8K for this and the buffer after it
;   BUFFER_SECTORS How much is copied in one step
;   open_target    The same for the folder on the other disk
;   wanted_file    X is 0 if the file or folder with the name at item must not be
;                  copied
;   show_file      Called before each file, item = address of its name
;   show_progress  Called after each step
;
; A file has another name until it is complete, so an old one is only replaced
; by a good one.

files       = COPY_START ; Names and types, 32 bytes for each
MAX_FILES   = 128
paths       = COPY_START + $1000 ; Folders to be copied, 64 bytes for each
MAX_PATHS   = 32
PATH_SIZE   = 64
copy_buffer = COPY_START + $2000

; copy_steps = how many times show_progress will be called for the folder with the
; name at Y:Z, 255 at most. X = FILE_...
count_folder:
  PUT copy_steps, 0
  LDI X, 1
  GOTO copy_or_count

; Copies the folder with the name at Y:Z, X = FILE_...
copy_folder:
  LDI X, 0
copy_or_count:
  STORE counting, X
  STORE2 text_from
  TEXT paths
  CALL copy_text
  PUT path_count, 1
  PUT path_number, 0
@folder:
  LOAD X, path_number
  LOAD Y, path_count
  POINT @more
  JLR X, Y
  LDI X, FILE_OK
  RTS
@more:
  CALL open_source
  IFNZ X, @end
  PUT creating, 0
  CALL open_path
  IFNZ X, @end
  CALL list_files
  IFNZ X, @end
  LOAD X, counting
  IFNZ X, @files
  CALL open_target
  IFNZ X, @end
  PUT creating, 1
  CALL open_path
  IFNZ X, @end

@files:
  PUT file_number, 0
@file:
  LOAD X, file_number
  LOAD Y, file_count
  POINT @copy
  JLR X, Y
  LOAD X, path_number
  ADI X, 1
  STORE path_number, X
  GOTO @folder
@copy:
  CALL point_file
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  STORE file_type, X
  CALL wanted_file
  IFEQ X, 0, @next
  LOAD X, file_type
  IFEQ X, TYPE_FOLDER, @add
  LOAD X, counting
  IFNZ X, @count
  CALL copy_one
  IFNZ X, @end
@next:
  LOAD X, file_number
  ADI X, 1
  STORE file_number, X
  GOTO @file
@add:
  CALL add_path
  IFEQ X, 0, @next
@end:
  RTS
@count:
  CALL count_one
  GOTO @next

; Adds the steps of the file at item, it has to be shorter than 64K
count_one:
  LOAD X, item
  LOAD N, item + 1
  LDR M, X
  LDI O, ENTRY_SIZE + 1
  LDM Y
  LDI O, ENTRY_SIZE + 2
  LDM Z
  LDI O, 0
@step:
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  LOAD X, copy_steps
  IFEQ X, 255, @end
  ADI X, 1
  STORE copy_steps, X
  IFLT Y, BUFFER_SECTORS * 2, @end
  SUI Y, BUFFER_SECTORS * 2
  GOTO @step
@end:
  RTS

; item = Y:Z = address of file X
point_file:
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
  STORE2 item
  RTS

; Y:Z = address of path X
point_path:
  LDR Y, X
  SHR Y
  SHR Y
  ADI Y, paths >> 8
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

; Finds everything in the selected folder except "..", X = FILE_...
list_files:
  PUT file_count, 0
  INT FOLDER_FIRST
@next:
  IFEQ X, FILE_END, @done
  IFNZ X, @end
  LOAD X, FILE_ENTRY
  IFEQ X, '.', @maybe_dots
@add:
  LOAD X, file_count
  IFEQ X, MAX_FILES, @full
  CALL point_file
  LDI Z, 0
@copy:
  POINT FILE_ENTRY
  LDR O, Z
  LDM X
  LDI O, 0
  PSH X
  LOAD X, item
  LOAD N, item + 1
  LDR M, X
  LDR O, Z
  POP X
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, ENTRY_BYTES, @copy
  LOAD X, file_count
  ADI X, 1
  STORE file_count, X
@skip:
  INT FOLDER_NEXT
  GOTO @next
@maybe_dots:
  LOAD X, FILE_ENTRY + 1
  LOAD Y, FILE_ENTRY + 2
  IFEQ X, '.', @second
  GOTO @add
@second:
  IFEQ Y, 0, @skip
  GOTO @add
@done:
  LDI X, FILE_OK
@end:
  RTS
@full:
  LDI X, FILE_DENIED
  RTS

; Goes to path path_number from the selected folder. If creating is not 0, the
; missing folders are created. X = FILE_...
open_path:
  LOAD X, path_number
  CALL point_path
  STORE2 item
@part:
  LDI Y, 0
@next:
  PSH Y
  LOAD2 item
  LDR M, Y
  LDR N, Z
  LDM X
  CALL next_byte
  STORE2 item
  POP Y
  STORE separator, X
  IFEQ X, 0, @open
  IFEQ X, '\\', @open
  POINT part
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  GOTO @next
@open:
  LDI X, 0
  POINT part
  LDR O, Y
  STM X
  LDI O, 0
  LOAD X, creating
  IFEQ X, 0, @exists
  TEXT part
  INT FOLDER_CREATE
  IFEQ X, FILE_EXISTS, @exists
  IFNZ X, @end
@exists:
  TEXT part
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD X, separator
  IFNZ X, @part
@end:
  RTS

; Adds the folder at item to the paths, X = FILE_...
add_path:
  LOAD X, path_count
  IFEQ X, MAX_PATHS, @too_many
  LOAD X, path_number
  CALL point_path
  STORE2 text_from
  LOAD X, path_count
  CALL point_path
  CALL copy_text ; Y:Z = its end
  LDR X, Z
  LDI Y, $3F
  AND X, Y
  IFLT X, PATH_SIZE - NAME_BYTES - 1, @fits
@too_many:
  LDI X, FILE_DENIED
  RTS
@fits:
  LDI X, '\\'
  LOAD M, text_to
  LDR N, Z
  STM X
  LOAD Y, text_to
  ADI Z, 1 ; A path does not reach another page
  PSH Y
  PSH Z
  LOAD2 item
  STORE2 text_from
  POP Z
  POP Y
  CALL copy_text
  LOAD X, path_count
  ADI X, 1
  STORE path_count, X
  LDI X, FILE_OK
  RTS

; Copies the file at item, X = FILE_... The folder on the other disk has to be
; selected, and it will be again.
copy_one:
  CALL show_file

  CALL open_source
  IFNZ X, @end
  PUT creating, 0
  LOAD2 item
  STORE2 kept_item
  CALL open_path
  IFNZ X, @end
  LOAD2 kept_item
  STORE2 item
  INT FILE_OPEN
  IFNZ X, @end
  INT FILE_SWAP

  CALL open_target
  IFNZ X, @end
  CALL open_path
  IFNZ X, @end
  LOAD2 kept_item
  STORE2 item
  TEXT name_temporary
  INT FILE_DELETE
  LOAD X, file_type
  TEXT name_temporary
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
  CALL buffer_address
  LDI X, BUFFER_SECTORS
  INT FILE_READ
  PSH X
  INT FILE_SWAP
  POP X
  IFEQ X, FILE_END, @complete
  IFNZ X, @failed
  CALL buffer_address
  LOAD2 amount
  INT FILE_WRITE
  IFNZ X, @failed
  CALL show_progress
  GOTO @part
@complete:
  INT FILE_CLOSE
  IFNZ X, @failed
  LOAD2 item
  INT FILE_DELETE
  IFEQ X, FILE_NOT_FOUND, @rename
  IFNZ X, @failed
@rename:
  LOAD2 item
  STORE2 FILE_NEW
  TEXT name_temporary
  INT FILE_RENAME
  IFNZ X, @failed
@end:
  RTS
@failed:
  PSH X
  INT FILE_CLOSE
  TEXT name_temporary
  INT FILE_DELETE
  POP X
  RTS

buffer_address:
  PUT IO_ADDR_H, copy_buffer >> 8
  PUT IO_ADDR_L, 0
  RTS

; Copies the text at text_from to Y:Z, which will be the address of its end
copy_text:
  STORE2 text_to
@next:
  LOAD2 text_from
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  CALL next_byte
  STORE2 text_from
  LOAD2 text_to
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  IFEQ X, 0, @end
  CALL next_byte
  STORE2 text_to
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

name_temporary: .DEF "DOS new file", 0

counting:    .RES 1 ; 1: count_folder
copy_steps:  .RES 1
path_count:  .RES 1
path_number: .RES 1
file_count:  .RES 1
file_number: .RES 1
file_type:   .RES 1
creating:    .RES 1
separator:   .RES 1
item:        .RES 2
kept_item:   .RES 2
text_from:   .RES 2
text_to:     .RES 2
amount:      .RES 2
part:        .RES PATH_SIZE
