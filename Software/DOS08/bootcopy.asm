; DOS08 - Copies the first sectors of the disk of DOS to the drive target, for SYS
; and Setup
;
; The first one is written last, because it makes the disk a system disk. It uses
; the memory of copying.asm, which has to be included too.

boot_sectors = copy_buffer         ; 4K
boot_header  = copy_buffer + $1000 ; First sector of the other disk

; X = FILE_...
copy_boot:
  PUT IO_ADDR_H, boot_sectors >> 8
  LDI Y, 8
  LOAD X, dos_system
  CALL read_boot
  IFNZ X, @end
  PUT IO_ADDR_H, boot_header >> 8
  LDI Y, 1
  LOAD X, target
  CALL read_boot
  IFNZ X, @end

  ; The FS08 header of the other disk stays
  LDI Z, FS_HEADER & $FF
@header:
  LDI M, (boot_header >> 8) + 1
  LDR N, Z
  LDM X
  LDI M, (boot_sectors >> 8) + 1
  STM X
  ADI Z, 1
  IFLT Z, $FD, @header
  PUT IO_SECTOR_L, 1
  PUT IO_ADDR_H, (boot_sectors >> 8) + 2
  PUT IO_ADDR_L, 0
  PUT boot_count, 7
@sector:
  INT WRITE_SECTOR
  IFNZ X, @error
  LOAD X, boot_count
  SUI X, 1
  STORE boot_count, X
  IFNZ X, @sector
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, boot_sectors >> 8
  INT WRITE_SECTOR
  IFNZ X, @error
@end:
  RTS
@error:
  LDI X, FILE_ERROR
  RTS

; Reads the first Y sectors of drive X to the page IO_ADDR_H, X = FILE_...
read_boot:
  STORE IO_DRIVE, X
  STORE boot_count, Y
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
@next:
  INT READ_SECTOR
  IFNZ X, @error
  LOAD X, boot_count
  SUI X, 1
  STORE boot_count, X
  IFNZ X, @next
  RTS
@error:
  LDI X, FILE_ERROR
  RTS

boot_count: .RES 1
