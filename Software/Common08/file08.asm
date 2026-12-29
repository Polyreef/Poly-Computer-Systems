; Common08 - Files and folders on FS08 disks
;
; See FS08.txt for the format of the disks, and File08.txt for how to use
; these routines. They need AUTO, common08.asm, and these addresses:
;
;   file_data      FILE_DATA_SIZE free bytes in the RAM
;   file_table     512 free bytes, at the beginning of a page
;   file_buffer    512 free bytes, at the beginning of a page
;
; Every name that starts with fs_ is internal.

;----------------------------------- Format -----------------------------------

FS_HEADER       = $1E0 ; In the first sector
FS_HEADER_CHECK = 5    ; Signature and version
FS_HEADER_SIZE  = 7    ; The part after them, in the order of fs_block_size

ENTRY_NAME  = 0  ; 20 characters at most, then at least one 0
ENTRY_TYPE  = 21
ENTRY_FIRST = 22 ; First block, 0 if the file is empty
ENTRY_SIZE  = 24 ; 3 bytes
ENTRY_BYTES = 32

NAME_BYTES    = 21
ENTRIES       = 16 ; In a sector
ROOT_BLOCK    = 1

TYPE_DATA    = 0
TYPE_FOLDER  = 1
TYPE_PROGRAM = 2
TYPE_TEXT    = 3
TYPE_PICTURE = 4

;----------------------------------- Results ----------------------------------

FILE_OK        = 0
FILE_ERROR     = 1 ; The disk cannot be read or written
FILE_NOT_FOUND = 2
FILE_EXISTS    = 3 ; The name is already used in the folder
FILE_FULL      = 4 ; No free space on the disk
FILE_NO_FS     = 5 ; Not an FS08 disk
FILE_BAD_NAME  = 6 ; Empty, too long, or has a wrong character
FILE_DENIED    = 7 ; Not possible with this file or folder
FILE_NOT_EMPTY = 8 ; Only empty folders can be deleted
FILE_END       = 9 ; No more entries or bytes

;------------------------------------ Data ------------------------------------

file_new   = file_data      ; 2 bytes: address of the new name for file_rename
file_entry = file_data + 2  ; 32 bytes: the last entry that was found

; The open file
file_mode   = file_data + 34 ; 0: none, 1: reading, 2: writing
file_drive  = file_data + 35
file_first  = file_data + 36 ; 2 bytes
file_size   = file_data + 38 ; 3 bytes, must follow file_first
file_block  = file_data + 41 ; 2 bytes
file_left   = file_data + 43 ; 3 bytes, must follow file_block
file_sector = file_data + 46 ; Next sector in the block
file_place  = file_data + 47 ; 4 bytes: where its entry is
FILE_STATE  = 17

file_other = file_data + 51 ; The other file, see file_swap

; The disk that is being used
fs_volume     = file_data + 68 ; Its drive, $FF if there is none
fs_block_size = file_data + 69 ; In sectors
fs_blocks     = file_data + 70 ; 2 bytes: the last block
fs_table      = file_data + 72 ; 2 bytes: first sector of the table
fs_first_data = file_data + 74 ; 2 bytes: first sector of block 1

fs_page    = file_data + 76 ; Loaded sector of the table, $FF if there is none
fs_changed = file_data + 77 ; Not 0 if it has to be written
fs_last    = file_data + 78 ; 2 bytes: last block that was given to a file

; The selected folder
fs_drive  = file_data + 80
fs_folder = file_data + 81 ; 2 bytes

; A place in a folder: file_buffer contains its sector
fs_place     = file_data + 83 ; 2 bytes: block
fs_place_sec = file_data + 85 ; Sector in the block
fs_place_num = file_data + 86 ; Entry in the sector
fs_saved     = file_data + 87 ; 4 bytes: another place
fs_has_free  = file_data + 91 ; Not 0 if fs_saved is a free entry

fs_stack   = file_data + 92
fs_type    = file_data + 93
fs_index   = file_data + 94
fs_char    = file_data + 95
fs_copied  = file_data + 96
fs_to      = file_data + 97 ; 2 bytes
fs_temp    = file_data + 99 ; 2 bytes
fs_count   = file_data + 101 ; 2 bytes
fs_address = file_data + 103 ; 2 bytes
fs_new     = file_data + 105 ; 2 bytes
fs_old     = file_data + 107 ; 2 bytes
fs_name    = file_data + 109 ; 21 bytes

FILE_DATA_SIZE = 130

;----------------------------------- Macros -----------------------------------

; Every public routine starts with this. An error can then return from any
; depth, see fs_fail.
.MAC FS_START
  STORE fs_stack, T
.CAM

.MAC FAIL error
  LDI X, error
  GOTO fs_fail
.CAM

; Y:Z = 2 bytes at addr
.MAC LOAD2 addr
  LOAD Y, addr
  LOAD Z, (addr) + 1
.CAM

; 2 bytes at addr = Y:Z
.MAC STORE2 addr
  STORE addr, Y
  STORE (addr) + 1, Z
.CAM

.MAC COPY to, from, size
  PUT fs_to, (to) >> 8
  PUT fs_to + 1, (to) & $FF
  TEXT from
  LDI X, size
  CALL fs_copy
.CAM

;----------------------------------- Folders ----------------------------------

; Selects the disk in drive X and its main folder
file_mount:
  FS_START
  CALL fs_load_volume
  LOAD X, fs_volume
  STORE fs_drive, X
  GOTO fs_root

; Selects the main folder
folder_root:
  FS_START
fs_root:
  PUT fs_folder, 0
  PUT fs_folder + 1, ROOT_BLOCK
  GOTO fs_done

; Selects the folder with the name at Y:Z, ".." is the one above it
folder_open:
  FS_START
  CALL fs_begin
  CALL fs_find_existing
  LOAD X, file_entry + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, @folder
  FAIL FILE_DENIED
@folder:
  LOAD2 file_entry + ENTRY_FIRST
  STORE2 fs_folder
  GOTO fs_done

; Copies the first entry of the folder to file_entry
folder_first:
  FS_START
  LOAD X, fs_drive
  CALL fs_load_volume
  CALL fs_first_entry
  GOTO fs_list

; The next one, X is FILE_END after the last one
folder_next:
  FS_START
fs_skip:
  CALL fs_next_entry
  IFEQ X, 0, fs_list
  FAIL FILE_END

fs_list:
  CALL fs_point_entry
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, fs_skip
  CALL fs_take_entry
  GOTO fs_done

; Creates a folder with the name at Y:Z
folder_create:
  FS_START
  CALL fs_begin_new
  CALL fs_reserve
  CALL fs_save_place
  CALL fs_allocate
  PSH Y
  PSH Z
  CALL fs_clear_block

  ; The first entry leads back to this folder
  PUT file_buffer, '.'
  STORE file_buffer + 1, X
  PUT file_buffer + ENTRY_TYPE, TYPE_FOLDER
  LOAD2 fs_folder
  STORE2 file_buffer + ENTRY_FIRST
  CALL fs_write_place

  CALL fs_return_to_place
  PUT fs_type, TYPE_FOLDER
  CALL fs_new_entry
  POP Z
  POP Y
  STORE2 file_entry + ENTRY_FIRST
  CALL fs_put_entry
  GOTO fs_done

;------------------------------------ Files -----------------------------------

; Opens the file with the name at Y:Z for reading
file_open:
  FS_START
  CALL fs_begin
  CALL fs_find_existing
  LOAD X, file_entry + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, fs_denied
  PUT file_mode, 1
fs_set_file:
  LOAD X, fs_volume
  STORE file_drive, X
  COPY file_first, file_entry + ENTRY_FIRST, 5
  COPY file_block, file_entry + ENTRY_FIRST, 5
  PUT file_sector, 0
  COPY file_place, fs_place, 4
  GOTO fs_done

; Creates a file with the name at Y:Z and type X, and opens it for writing
file_create:
  FS_START
  STORE fs_type, X
  IFEQ X, TYPE_FOLDER, fs_denied
  CALL fs_begin_new
  CALL fs_reserve
  CALL fs_new_entry
  CALL fs_put_entry
  PUT file_mode, 2
  GOTO fs_set_file

fs_denied:
  FAIL FILE_DENIED

; Reads X sectors at most to IO_ADDR. X is FILE_END if every byte has already
; been read. IO_ADDR moves after the last sector.
file_read:
  FS_START
  STORE fs_count, X
  LOAD X, file_mode
  IFEQ X, 1, @open
  GOTO fs_denied
@open:
  CALL fs_take_address
  LOAD X, file_drive
  CALL fs_use_volume
  CALL fs_is_left
  IFNZ X, @next
  FAIL FILE_END

@next:
  LOAD X, fs_count
  IFEQ X, 0, fs_give_address
  SUI X, 1
  STORE fs_count, X
  CALL fs_is_left
  IFEQ X, 0, fs_give_address
  CALL fs_select_data
  INT READ_SECTOR
  IFNZ X, fs_disk_error
  CALL fs_take_address

  ; 512 bytes less are left, or 0
  LOAD Y, file_left + 1
  LOAD X, file_left
  IFNZ X, @subtract
  IFLT Y, 2, @last
@subtract:
  IFLT Y, 2, @borrow
  GOTO @no_borrow
@borrow:
  SUI X, 1
  STORE file_left, X
@no_borrow:
  SUI Y, 2
  STORE file_left + 1, Y
  GOTO @move
@last:
  PUT file_left + 1, 0
  STORE file_left + 2, X
@move:

  LOAD X, file_sector
  ADI X, 1
  STORE file_sector, X
  LOAD Y, fs_block_size
  POINT @next
  JLR X, Y
  PUT file_sector, 0
  CALL fs_is_left
  IFEQ X, 0, @next
  LOAD2 file_block
  CALL fs_get
  STORE2 file_block
  GOTO @next

fs_give_address:
  LOAD2 fs_address
  STORE2 IO_ADDR_H
  GOTO fs_done

; Writes Y:Z bytes from IO_ADDR to the end of the file, and moves IO_ADDR after
; the last sector. Only the last write can have a size that is not a multiple
; of 512.
file_write:
  FS_START
  STORE2 fs_count
  LOAD X, file_mode
  IFEQ X, 2, @open
  GOTO fs_denied
@open:
  LOAD X, file_size + 2
  IFNZ X, fs_denied
  LOAD X, file_size + 1
  LDI Y, 1
  AND X, Y
  IFNZ X, fs_denied
  CALL fs_take_address
  LOAD X, file_drive
  CALL fs_use_volume

@next:
  LOAD2 fs_count
  IOR Y, Z
  IFEQ Y, 0, fs_give_address

  ; A new block if the file has none, or the last one is full
  LOAD2 file_first
  IOR Y, Z
  IFEQ Y, 0, @first_block
  LOAD X, file_sector
  LOAD Y, fs_block_size
  POINT @write
  JLR X, Y
  CALL fs_allocate
  PSH Y
  PSH Z
  LOAD2 file_block
  STORE2 fs_temp
  POP Z
  POP Y
  PSH Y
  PSH Z
  CALL fs_set
  POP Z
  POP Y
  GOTO @new_block
@first_block:
  CALL fs_allocate
  STORE2 file_first
@new_block:
  STORE2 file_block
  PUT file_sector, 0

@write:
  CALL fs_select_data
  INT WRITE_SECTOR
  IFNZ X, fs_disk_error
  CALL fs_take_address
  LOAD X, file_sector
  ADI X, 1
  STORE file_sector, X

  LOAD Y, fs_count
  LOAD X, file_size + 1
  IFLT Y, 2, @last
  SUI Y, 2
  STORE fs_count, Y
  ADI X, 2
  STORE file_size + 1, X
  IFNZ X, @next
  LOAD X, file_size
  ADI X, 1
  STORE file_size, X
  GOTO @next
@last:
  ADD X, Y
  STORE file_size + 1, X
  LOAD X, fs_count + 1
  STORE file_size + 2, X
  GOTO fs_give_address

; Closes the file. The size of a new file is only written here.
file_close:
  FS_START
  LOAD X, file_mode
  IFEQ X, 2, @new
  PUT file_mode, 0
  RTS
@new:
  LOAD X, file_drive
  CALL fs_use_volume
  COPY fs_place, file_place, 4
  CALL fs_read_place
  CALL fs_point_entry
  ADI Z, ENTRY_FIRST
  STORE2 fs_to
  TEXT file_first
  LDI X, 5
  CALL fs_copy
  CALL fs_write_place
  PUT file_mode, 0
  GOTO fs_done

; Swaps the open file with the other one, so 2 files can be used. The other
; one is closed at the start.
file_swap:
  LDI Z, 0
@next:
  POINT file_mode
  LDR O, Z
  LDM X
  POINT file_other
  LDM Y
  STM X
  POINT file_mode
  STM Y
  LDI O, 0
  ADI Z, 1
  IFLT Z, FILE_STATE, @next
  LDI X, FILE_OK
  RTS

; Deletes the file or the empty folder with the name at Y:Z
file_delete:
  FS_START
  CALL fs_begin
  CALL fs_no_dots
  CALL fs_find_existing
  LOAD X, file_entry + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, @folder
  GOTO @delete

@folder:
  CALL fs_save_place
  LOAD2 file_entry + ENTRY_FIRST
  CALL fs_open_place
@entry: ; The first one is always ".."
  CALL fs_next_entry
  IFNZ X, @empty
  CALL fs_point_entry
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @entry
  FAIL FILE_NOT_EMPTY
@empty:
  CALL fs_return_to_place

@delete:
  CALL fs_point_entry
  LDR M, Y
  LDR N, Z
  STM O
  CALL fs_write_place

  LOAD2 file_entry + ENTRY_FIRST
@block:
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, fs_done ; An empty file
  IFEQ Y, $FF, fs_done
  STORE2 fs_temp
  CALL fs_get
  PSH Y
  PSH Z
  LDI Y, 0
  LDI Z, 0
  CALL fs_set
  POP Z
  POP Y
  GOTO @block

; Renames the file or folder with the name at Y:Z, file_new = address of the
; new name
file_rename:
  FS_START
  STORE2 fs_old
  LOAD2 file_new
  STORE2 fs_new
  CALL fs_begin
  CALL fs_no_dots
  CALL fs_find
  STORE fs_type, X ; 0 if the new name is used
  COPY fs_saved, fs_place, 4

  LOAD2 fs_old
  CALL fs_load_name
  CALL fs_no_dots
  PUT fs_has_free, 1 ; Keeps fs_saved
  CALL fs_find_next
  CALL fs_take_found
  LOAD X, fs_type
  IFNZ X, @unused

  ; Only its own name can be used, to change the size of the letters
  LDI Z, 0
@same:
  POINT fs_place
  LDR O, Z
  LDM X
  POINT fs_saved
  LDM Y
  LDI O, 0
  EOR X, Y
  IFNZ X, fs_exists
  ADI Z, 1
  IFLT Z, 4, @same

@unused:
  LOAD2 fs_new
  CALL fs_load_name
  COPY file_entry, fs_name, NAME_BYTES
  CALL fs_put_entry
  GOTO fs_done

fs_exists:
  FAIL FILE_EXISTS

; Y:Z = free space on the disk in K
file_space:
  FS_START
  LOAD X, fs_drive
  CALL fs_load_volume
  LDI Y, 0
  LDI Z, 0
  STORE2 fs_count
  STORE2 fs_temp
@page:
  LOAD X, fs_temp
  CALL fs_load_page
@block:
  LOAD Z, fs_temp + 1
  CALL fs_point_block
  LDM X
  ADI N, 1
  LDM Y
  IOR X, Y
  IFNZ X, @used
  LOAD2 fs_count
  ADI Z, 1
  STORE fs_count + 1, Z
  IFNZ Z, @used
  ADI Y, 1
  STORE fs_count, Y
@used:
  LOAD2 fs_temp
  LOAD X, fs_blocks + 1
  POINT @not_last
  JLR X, Z
  JLR Z, X
  LOAD X, fs_blocks
  POINT @end
  JER X, Y
@not_last:
  ADI Z, 1
  STORE fs_temp + 1, Z
  IFNZ Z, @block
  ADI Y, 1
  STORE fs_temp, Y
  GOTO @page

@end: ; Blocks -> sectors -> K
  LOAD2 fs_count
  LOAD X, fs_block_size
@double:
  IFLT X, 2, @half
  CALL fs_shift
  SHR X
  GOTO @double
@half:
  LDR X, Y
  SHR Y
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHR Z
  IOR Z, X
  LDI X, FILE_OK
  RTS

;-------------------------------- End of a call -------------------------------

fs_done:
  CALL fs_flush
  LDI X, FILE_OK
  RTS

fs_disk_error:
  LDI X, FILE_ERROR

; Returns from the public routine with error X
fs_fail:
  LOAD T, fs_stack
  IFEQ X, FILE_ERROR, @forget
  PSH X
  CALL fs_flush
  POP X
  RTS

  ; Nothing in the memory can be trusted, the disk will be read again
@forget:
  PUT fs_volume, $FF
  STORE fs_page, X
  PUT fs_changed, 0
  LDI X, FILE_ERROR
  RTS

;----------------------------------- Volume -----------------------------------

; Loads the name at Y:Z and the header of the selected disk. It is always read
; again, because the disk can be a different one now.
fs_begin:
  CALL fs_load_name
  LOAD X, fs_drive

; Loads the header of the disk in drive X
fs_load_volume:
  STORE fs_temp, X
  STORE IO_DRIVE, X
  PUT fs_volume, $FF
  STORE fs_page, X
  PUT fs_changed, 0
  STORE fs_last, X
  STORE fs_last + 1, X
  STORE IO_SECTOR_H, X
  STORE IO_SECTOR_L, X
  CALL fs_buffer_address
  INT READ_SECTOR
  IFNZ X, fs_disk_error

  LDI Z, 0
@check:
  POINT file_buffer + FS_HEADER
  LDR O, Z
  LDM X
  POINT fs_signature
  LDM Y
  LDI O, 0
  EOR X, Y
  IFNZ X, @unknown
  ADI Z, 1
  IFLT Z, FS_HEADER_CHECK, @check
  COPY fs_block_size, file_buffer + FS_HEADER + FS_HEADER_CHECK, FS_HEADER_SIZE
  LOAD X, fs_temp
  STORE fs_volume, X
  RTS
@unknown:
  FAIL FILE_NO_FS

fs_signature: .DEF "FS08", 1

; The same, but only if another disk is being used
fs_use_volume:
  LOAD Y, fs_volume
  POINT @same
  JER X, Y
  GOTO fs_load_volume
@same:
  RTS

;------------------------------------ Table -----------------------------------

; Y:Z += X
fs_add:
  ADD Z, X
  POINT @carry
  JLR Z, X
  RTS
@carry:
  ADI Y, 1
  RTS

; Y:Z *= 2
fs_shift:
  SHL Y
  IFLT Z, $80, @low
  ADI Y, 1
@low:
  SHL Z
  RTS

; Selects sector X of block Y:Z
fs_select_block:
  PSH X
  IFNZ Z, @no_borrow
  SUI Y, 1
@no_borrow:
  SUI Z, 1
  LOAD X, fs_block_size
@double:
  IFLT X, 2, @add
  CALL fs_shift
  SHR X
  GOTO @double
@add:
  LOAD X, fs_first_data + 1
  CALL fs_add
  LOAD X, fs_first_data
  ADD Y, X
  POP X

; Selects sector Y:Z + X
fs_select_sector:
  CALL fs_add
  STORE2 IO_SECTOR_H
  LOAD X, fs_volume
  STORE IO_DRIVE, X
  RTS

fs_select_page:
  LOAD2 fs_table
  LOAD X, fs_page
  CALL fs_select_sector
  PUT IO_ADDR_H, file_table >> 8
  PUT IO_ADDR_L, 0
  RTS

; Loads sector X of the table
fs_load_page:
  LOAD Y, fs_page
  POINT @loaded
  JER X, Y
  PSH X
  CALL fs_flush
  POP X
  STORE fs_page, X
  CALL fs_select_page
  INT READ_SECTOR
  IFNZ X, fs_disk_error
@loaded:
  RTS

; Writes the table to the disk if it has changed
fs_flush:
  LOAD X, fs_changed
  IFNZ X, @write
  RTS
@write:
  CALL fs_select_page
  INT WRITE_SECTOR
  IFNZ X, fs_disk_error
  STORE fs_changed, X
  RTS

; M:N = place of the block with the low byte Z in the loaded sector
fs_point_block:
  LDR X, Z
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  ADI X, file_table >> 8
  LDR M, X
  LDR N, Z
  SHL N
  RTS

; Y:Z = the block after block Y:Z, $FFFF if it is the last, 0 if it is free
fs_get:
  PSH Z
  LDR X, Y
  CALL fs_load_page
  POP Z
  CALL fs_point_block
  LDM Y
  ADI N, 1
  LDM Z
  RTS

; The block after block fs_temp will be Y:Z
fs_set:
  PSH Y
  PSH Z
  LOAD X, fs_temp
  CALL fs_load_page
  LOAD Z, fs_temp + 1
  CALL fs_point_block
  POP Z
  POP Y
  STM Y
  ADI N, 1
  STM Z
  PUT fs_changed, 1
  RTS

; Y:Z = a free block, it is marked as the last one of a file
fs_allocate:
  LOAD2 fs_last
  STORE2 fs_temp ; The search ends here
@next:
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  LOAD X, fs_blocks
  POINT @check
  JLR Y, X
  POINT @last_page
  JER X, Y
  GOTO @start
@last_page:
  LOAD X, fs_blocks + 1
  POINT @start
  JLR X, Z
  GOTO @check
@start: ; Block 0 is never free
  LDI Y, 0
  LDI Z, 0
@check:
  PSH Y
  PSH Z
  CALL fs_get
  LDR X, Y
  IOR X, Z
  POP Z
  POP Y
  IFEQ X, 0, @found
  LOAD X, fs_temp
  EOR X, Y
  IFNZ X, @next
  LOAD X, fs_temp + 1
  EOR X, Z
  IFNZ X, @next
  FAIL FILE_FULL

@found:
  STORE2 fs_last
  STORE2 fs_temp
  LDI Y, $FF
  LDI Z, $FF
  CALL fs_set
  LOAD2 fs_last
  RTS

;----------------------------------- Entries ----------------------------------

fs_buffer_address:
  PUT IO_ADDR_H, file_buffer >> 8
  PUT IO_ADDR_L, 0
  RTS

fs_select_place:
  LOAD2 fs_place
  LOAD X, fs_place_sec
  CALL fs_select_block
  GOTO fs_buffer_address

fs_write_place:
  CALL fs_select_place
  INT WRITE_SECTOR
  IFNZ X, fs_disk_error
  RTS

fs_save_place:
  COPY fs_saved, fs_place, 4
  RTS

fs_return_to_place:
  COPY fs_place, fs_saved, 4
  GOTO fs_read_place

; Goes to the first entry of the folder
fs_first_entry:
  LOAD2 fs_folder

; Goes to the first entry of block Y:Z
fs_open_place:
  STORE2 fs_place
  PUT fs_place_sec, 0
  STORE fs_place_num, X

fs_read_place:
  CALL fs_select_place
  INT READ_SECTOR
  IFNZ X, fs_disk_error
  RTS

; Goes to the next entry, X is not 0 if there are no more
fs_next_entry:
  LOAD X, fs_place_num
  ADI X, 1
  IFLT X, ENTRIES, @entry
  LOAD X, fs_place_sec
  ADI X, 1
  LOAD Y, fs_block_size
  POINT @sector
  JLR X, Y
  LOAD2 fs_place
  CALL fs_get
  IFEQ Y, $FF, @end
  GOTO fs_open_place
@sector:
  STORE fs_place_sec, X
  PUT fs_place_num, 0
  GOTO fs_read_place
@entry:
  STORE fs_place_num, X
  LDI X, 0
  RTS
@end:
  LDI X, 1
  RTS

; Y:Z = address of the entry
fs_point_entry:
  LOAD Z, fs_place_num
  LDR Y, Z
  SHR Y
  SHR Y
  SHR Y
  ADI Y, file_buffer >> 8
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

; Copies the entry to file_entry
fs_take_entry:
  PUT fs_to, file_entry >> 8
  PUT fs_to + 1, file_entry & $FF
  CALL fs_point_entry
  LDI X, ENTRY_BYTES
  GOTO fs_copy

; Writes file_entry to its place
fs_put_entry:
  CALL fs_point_entry
  STORE2 fs_to
  TEXT file_entry
  LDI X, ENTRY_BYTES
  CALL fs_copy
  GOTO fs_write_place

; file_entry = an empty file with the name fs_name and the type fs_type
fs_new_entry:
  LDI Z, 0
@clear:
  POINT file_entry
  LDR O, Z
  LDI X, 0
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, ENTRY_BYTES, @clear
  COPY file_entry, fs_name, NAME_BYTES
  LOAD X, fs_type
  STORE file_entry + ENTRY_TYPE, X
  RTS

; Fills block Y:Z with 0, then goes to its first entry
fs_clear_block:
  STORE2 fs_place
  LDI Z, 0
@byte:
  LDI M, file_buffer >> 8
  LDR N, Z
  STM O
  ADI M, 1
  STM O
  ADI Z, 1
  IFNZ Z, @byte
  STORE fs_place_num, Z
  LOAD X, fs_block_size
@sector:
  SUI X, 1
  STORE fs_place_sec, X
  CALL fs_write_place
  LOAD X, fs_place_sec
  IFNZ X, @sector
  RTS

; Looks for fs_name in the folder. X is 0 if it is there. If not, fs_saved is
; the first free entry, or fs_has_free is 0.
fs_find:
  PUT fs_has_free, 0
fs_find_next:
  CALL fs_first_entry
@entry:
  CALL fs_point_entry
  LDR M, Y
  LDR N, Z
  LDM X
  IFNZ X, @used
  LOAD X, fs_has_free
  IFNZ X, @next
  PUT fs_has_free, 1
  CALL fs_save_place
  GOTO @next
@used:
  CALL fs_compare
  IFEQ X, 0, @found
@next:
  CALL fs_next_entry
  IFEQ X, 0, @entry
@found:
  RTS

; The same, but it has to be there, and it is copied to file_entry
fs_find_existing:
  CALL fs_find
fs_take_found:
  IFEQ X, 0, fs_take_entry
  FAIL FILE_NOT_FOUND

; X is 0 if the entry at Y:Z has the name fs_name, the size of the letters does
; not matter
fs_compare:
  PUT fs_index, 0
@next:
  LOAD X, fs_index
  POINT fs_name
  LDR O, X
  LDM X
  LDI O, 0
  CALL fs_capital
  STORE fs_char, X
  LDR M, Y
  LDR N, Z
  LDM X
  CALL fs_capital
  PSH Y
  LOAD Y, fs_char
  EOR X, Y
  POP Y
  IFNZ X, @end
  LOAD X, fs_char
  IFEQ X, 0, @end
  ADI Z, 1
  LOAD X, fs_index
  ADI X, 1
  STORE fs_index, X
  GOTO @next
@end:
  RTS

fs_capital:
  IFLT X, 'a', @done
  IFLT X, 'z' + 1, @small
@done:
  RTS
@small:
  SUI X, 'a' - 'A'
  RTS

; The start of the routines that create something: the name must be new
fs_begin_new:
  CALL fs_begin
  CALL fs_no_dots
  CALL fs_find
  IFEQ X, 0, fs_exists
  RTS

; Goes to a free entry, the folder gets a new block if there is none
fs_reserve:
  LOAD X, fs_has_free
  IFNZ X, fs_return_to_place
  CALL fs_allocate
  PSH Y
  PSH Z
  LOAD2 fs_place
  STORE2 fs_temp
  POP Z
  POP Y
  PSH Y
  PSH Z
  CALL fs_set
  POP Z
  POP Y
  GOTO fs_clear_block

;------------------------------------ Names -----------------------------------

; Copies the name at Y:Z to fs_name, and fills the rest of it with 0
fs_load_name:
  PUT fs_index, 0
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  IFLT X, ' ', @bad
  IFLT X, $7F, @ascii
@bad:
  FAIL FILE_BAD_NAME
@ascii:
  IFEQ X, '/', @bad
  PSH Y
  LOAD Y, fs_index
  IFEQ Y, NAME_BYTES - 1, @bad
  POINT fs_name
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  STORE fs_index, Y
  POP Y
  ADI Z, 1
  IFNZ Z, @next
  ADI Y, 1
  GOTO @next

@end:
  LOAD Y, fs_index
  IFEQ Y, 0, @bad
  LDI X, 0
@fill:
  POINT fs_name
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  IFLT Y, NAME_BYTES, @fill
  RTS

; ".." cannot be created, deleted or renamed
fs_no_dots:
  LOAD X, fs_name
  IFEQ X, '.', @second
  RTS
@second:
  LOAD X, fs_name + 1
  IFEQ X, '.', @third
  RTS
@third:
  LOAD X, fs_name + 2
  IFEQ X, 0, fs_denied
  RTS

;------------------------------------ Data ------------------------------------

; X is 0 if every byte of the file has been read
fs_is_left:
  LOAD X, file_left
  LOAD Y, file_left + 1
  IOR X, Y
  LOAD Y, file_left + 2
  IOR X, Y
  RTS

; Selects the next sector of the file, and fs_address
fs_select_data:
  LOAD2 file_block
  LOAD X, file_sector
  CALL fs_select_block
  LOAD2 fs_address
  STORE2 IO_ADDR_H
  RTS

fs_take_address:
  LOAD2 IO_ADDR_H
  STORE2 fs_address
  RTS

; Copies X bytes from Y:Z to fs_to
fs_copy:
  STORE fs_copied, X
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  LOAD X, fs_to
  LOAD N, fs_to + 1
  LDR M, X
  POP X
  STM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  LOAD X, fs_to + 1
  ADI X, 1
  STORE fs_to + 1, X
  IFNZ X, @to_same_page
  LOAD X, fs_to
  ADI X, 1
  STORE fs_to, X
@to_same_page:
  LOAD X, fs_copied
  SUI X, 1
  STORE fs_copied, X
  IFNZ X, @next
  RTS
