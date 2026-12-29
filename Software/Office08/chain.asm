; The sectors of the open file one after another, for reading them later without
; opening it. It uses words.asm.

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
