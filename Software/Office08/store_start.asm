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

.INC "chain.asm"
