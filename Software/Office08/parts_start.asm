; Finds the sectors of the parts of the app, for parts.asm. This has to be the
; first one, because the file of the app is still known then. It uses
; store_start.asm, and it is also after the end of the app.

FIRST_SECTORS = (APP_END - APP_START) / 512 ; The system loads these

parts_start:
  CALL chain_start
  COPY part_drive, chain_drive
  LDI X, 0 ; Number of the sector in the file
@block:
  STORE part_sector, X
  CALL chain_sector
  LOAD X, fs_block_size
@sector: ; X = how many are left in the block
  PSH X
  CALL @store
  LDI X, 1
  CALL add2
  INC part_sector
  IFEQ X, FIRST_SECTORS + (PARTS - 1) * PART_SECTORS, @end
  POP X
  SUI X, 1
  IFNZ X, @sector
  CALL chain_next
  LOAD X, part_sector
  GOTO @block
@end:
  POP X
  RTS

@store: ; Sector Y:Z is part_sector
  LOAD X, part_sector
  IFLT X, FIRST_SECTORS, @first
  SUI X, FIRST_SECTORS - PART_SECTORS
  GOTO @found
@first: ; Part 0 is in the second one and after it
  IFEQ X, 0, @no
  SUI X, 1
  IFLT X, PART_SECTORS, @found
@no:
  RTS
@found:
  SHL X
  SET part_places, X, Y
  ADI X, 1
  SET part_places, X, Z
  RTS

part_sector: .RES 1
