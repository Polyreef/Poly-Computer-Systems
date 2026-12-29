; Prepares the document memory of store.asm. This is after the end of the app, so
; the document replaces it: it can only be used once.

; Must be the first one, X is not 0 if there is no space for the swap file
store_start:
  LOAD X, SYS_BANKS
  IFEQ X, 0, @main
  LDI X, 0
  RTS
@main:
  LDI Z, 0 ; store_at will be swap_at
@patch:
  GET X, @jump, Z
  SET store_at, Z, X
  ADI Z, 1
  IFLT Z, @jump_end - @jump, @patch
  GOTO swap_start
@jump:
  GOTO swap_at
@jump_end:

; Finds the swap file or makes a new one, and its sectors
swap_start:
  INT DOS_HOME
  TEXT swap_name
  INT FILE_OPEN
  IFEQ X, FILE_NOT_FOUND, @create
  IFNZ X, @end
  LOAD X, FILE_SIZE + 1
  IFEQ X, STORE_SIZE >> 8, @opened
  INT FILE_CLOSE ; Not complete
  TEXT swap_name
  INT FILE_DELETE
  GOTO @create
@opened:
  LOAD X, fs_block_size
  SUI X, SWAP_BLOCK
  IFNZ X, @end
  CALL chain_start
  COPY swap_drive, chain_drive
  INT FILE_CLOSE
  LDI X, 0
@block: ; X = place in swap_sectors
  STORE swap_count, X
  CALL chain_sector
  LOAD X, swap_count
  SET swap_sectors, X, Y
  ADI X, 1
  SET swap_sectors, X, Z
  ADI X, 1
  IFEQ X, SWAP_PARTS / SWAP_BLOCK * 2, @ready
  STORE swap_count, X
  CALL chain_next
  LOAD X, swap_count
  GOTO @block

@create:
  LDI X, TYPE_DATA
  TEXT swap_name
  INT FILE_CREATE
  IFNZ X, @end
  LDI X, STORE_SIZE / $2000 ; What is in it does not matter
@write:
  STORE swap_count, X
  PUT IO_ADDR_H, $20
  PUT IO_ADDR_L, 0
  LDI Y, $20
  LDI Z, 0
  INT FILE_WRITE
  IFNZ X, @full
  LOAD X, swap_count
  SUI X, 1
  IFNZ X, @write
  INT FILE_CLOSE
  GOTO swap_start
@full:
  INT FILE_CLOSE
  TEXT swap_name
  INT FILE_DELETE
  LDI X, FILE_FULL
@end:
  RTS

@ready: ; The memory contains the first parts, whatever is in them
  LDI Z, 0
@frame:
  LDR X, Z
  SET swap_parts, Z, X
  LDI X, 0
  SET swap_dirty, Z, X
  SET swap_ages, Z, X
  ADI Z, 1
  IFLT Z, SWAP_FRAMES, @frame
  LDI X, 0
  STORE store_dirty, X
  STORE swap_now, X
  STORE swap_frame, X
  STORE swap_clock, X
  PUT swap_base, store_main >> 8
  LDI X, 0
  RTS

swap_name: .DEF "Office swap", 0

swap_count: .RES 1

;------------------------------ Sectors of a file -----------------------------

; These are in the memory of file08.asm after a file is opened
fs_file_drive = file_data + 35
fs_file_first = file_data + 36
fs_block_size = file_data + 69
fs_table      = file_data + 72
fs_first_data = file_data + 74

; Starts with the first block of the open file
chain_start:
  COPY chain_drive, fs_file_drive
  COPY2 chain_block, fs_file_first
  PUT chain_part, $FF
  RTS

; Y:Z = first sector of the block
chain_sector:
  LOAD2 chain_block
  LDI X, 1 ; The first block is 1
  CALL sub2
  LOAD X, fs_block_size
@double:
  IFEQ X, 1, @add
  SHR X
  SHL Y
  IFLT Z, $80, @low
  ADI Y, 1
@low:
  SHL Z
  GOTO @double
@add:
  LOAD X, fs_first_data
  ADD Y, X
  LOAD X, fs_first_data + 1
  GOTO add2

; Goes to the next block, it is in the table
chain_next:
  LOAD X, chain_block
  LOAD Y, chain_part
  EOR Y, X
  IFEQ Y, 0, @loaded
  STORE chain_part, X
  LOAD2 fs_table
  CALL add2
  STORE IO_SECTOR_H, Y
  STORE IO_SECTOR_L, Z
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  COPY IO_DRIVE, chain_drive
  INT READ_SECTOR
@loaded:
  LOAD Z, chain_block + 1
  LDI X, line_bits >> 8
  IFLT Z, 128, @first_half
  ADI X, 1
@first_half:
  SHL Z
  LDR M, X
  LDR N, Z
  LDM Y
  LDI O, 1
  LDM Z
  LDI O, 0
  STORE2 chain_block
  RTS

chain_block: .RES 2
chain_drive: .RES 1
chain_part:  .RES 1 ; Sector of the table that is loaded
