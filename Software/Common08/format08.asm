; Common08 - Formatting FS08 disks, needs file08.asm

FS_LABEL       = FS_HEADER + FS_HEADER_CHECK + FS_HEADER_SIZE
FS_LABEL_BYTES = 13 ; 12 characters and a 0

; Deletes everything from the disk in drive X, and makes it an empty FS08 disk
; with the label at Y:Z (1 - 12 characters). It has to be selected with
; file_mount after that.
disk_format:
  FS_START
  STORE fs_type, X
  CALL fs_load_name
  LOAD X, fs_name + FS_LABEL_BYTES - 1
  IFEQ X, 0, @name_ok
  FAIL FILE_BAD_NAME
@name_ok:

  ; The size of the disk decides how it is divided
  LOAD X, fs_type
  STORE DISK_DRIVE, X
  LOAD X, DISK_SIZE_L
  LOAD Y, DISK_SIZE_H
  IFEQ Y, 720 >> 8, @maybe_floppy
  IFEQ Y, 20480 >> 8, @maybe_hard
  GOTO fs_disk_error
@maybe_floppy:
  IFEQ X, 720 & $FF, @floppy
  GOTO fs_disk_error
@maybe_hard:
  IFEQ X, 20480 & $FF, @hard
  GOTO fs_disk_error
@floppy:
  COPY fs_block_size, fs_floppy, FS_HEADER_SIZE
  GOTO @start
@hard:
  COPY fs_block_size, fs_hard, FS_HEADER_SIZE
@start:
  LOAD X, fs_type
  STORE fs_volume, X
  PUT fs_changed, 0

  ; The table, from its last sector to the first
  LDI Z, 0
@clear:
  LDI M, file_table >> 8
  LDR N, Z
  STM O
  ADI M, 1
  STM O
  ADI Z, 1
  IFNZ Z, @clear
  LOAD X, fs_first_data + 1
  LOAD Y, fs_table + 1
  SUB X, Y
@page:
  SUI X, 1
  STORE fs_page, X
  IFNZ X, @write
  PUT file_table, $FF ; Block 0 does not exist, block 1 is the main folder
  STORE file_table + 1, X
  STORE file_table + 2, X
  STORE file_table + 3, X
@write:
  CALL fs_select_page
  INT WRITE_SECTOR
  IFNZ X, fs_disk_error
  LOAD X, fs_page
  IFNZ X, @page

  LDI Y, 0
  LDI Z, ROOT_BLOCK
  CALL fs_clear_block

  ; The header is written last, file_buffer is still full of 0
  COPY file_buffer + FS_HEADER, fs_signature, FS_HEADER_CHECK
  COPY file_buffer + FS_HEADER + FS_HEADER_CHECK, fs_block_size, FS_HEADER_SIZE
  COPY file_buffer + FS_LABEL, fs_name, FS_LABEL_BYTES
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  CALL fs_buffer_address
  INT WRITE_SECTOR
  IFNZ X, fs_disk_error
  GOTO fs_done

; In the order of fs_block_size: sectors in a block, blocks, first sector of
; the table, first sector of block 1
fs_floppy: .DEF 1, 709 >> 8, 709 & $FF, 0, 8, 0, 11
fs_hard:   .DEF 4, 5113 >> 8, 5113 & $FF, 0, 8, 0, 28
