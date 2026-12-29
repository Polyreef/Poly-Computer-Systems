; DOS08 - SYS drive:
;
; Copies DOS to a formatted disk: the folder DOS, then the first sectors. The
; first sector is the last one, because it makes the disk a system disk.

.INC "dos08.asm"

boot_sectors = $6000 ; 4K
header       = $7000 ; First sector of the other disk
FS_HEADER    = $1E0

DOS_PROGRAM 32, 0

  CALL get_drive
  IFEQ X, $FF, end
  STORE target, X
  LOAD Y, dos_system
  POINT @same
  JER X, Y

  CALL open_target
  IFNZ X, say_error
  TEXT name_dos
  CALL copy_folder
  IFNZ X, say_error

  PUT IO_ADDR_H, boot_sectors >> 8
  LDI Y, 8
  LOAD X, dos_system
  CALL read
  IFNZ X, say_error
  PUT IO_ADDR_H, header >> 8
  LDI Y, 1
  LOAD X, target
  CALL read
  IFNZ X, say_error

  ; The header of the other disk stays
  LDI Z, FS_HEADER & $FF
@header:
  LDI M, (header >> 8) + 1
  LDR N, Z
  LDM X
  LDI M, (boot_sectors >> 8) + 1
  STM X
  ADI Z, 1
  IFLT Z, $FD, @header
  PUT IO_SECTOR_L, 1
  PUT IO_ADDR_H, (boot_sectors >> 8) + 2
  PUT IO_ADDR_L, 0
  PUT count, 7
@sector:
  INT WRITE_SECTOR
  IFNZ X, @error
  LOAD X, count
  SUI X, 1
  STORE count, X
  IFNZ X, @sector
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, boot_sectors >> 8
  INT WRITE_SECTOR
  IFNZ X, @error
  TEXT text_ready
  GOTO say_line
@error:
  LDI X, FILE_ERROR
  GOTO say_error
@same:
  TEXT text_same
  GOTO say_line
end:
  RTS

; Reads the first Y sectors of drive X to the page IO_ADDR_H, X = FILE_...
read:
  STORE IO_DRIVE, X
  STORE count, Y
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
@next:
  INT READ_SECTOR
  IFNZ X, @error
  LOAD X, count
  SUI X, 1
  STORE count, X
  IFNZ X, @next
  RTS
@error:
  LDI X, FILE_ERROR
  RTS

; For copying.asm
open_source:
  LOAD X, dos_system
  INT FILE_MOUNT
  RTS

.INC "tools.asm"
.INC "copying.asm"

name_dos:   .DEF "DOS", 0
text_usage: .DEF "SYS drive:, for example: SYS C:", 0
text_same:  .DEF "DOS was started from this disk, it is already there.", 0
text_ready: .DEF "DOS is on the disk, the computer can start from it.", 0

count: .RES 1
