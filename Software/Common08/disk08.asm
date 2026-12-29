; Common08 - Disk access for the Poly P08
;
; AUTO contains these routines and offers them as services, so programs do
; not need this file.
;
; disk_count must be the address of 2 free bytes in the RAM.

SECTOR_PAGES = 2

DISK_INSERTED = $01
DISK_ERROR    = $40
DISK_BUSY     = $80

; Reads sector IO_SECTOR of IO_DRIVE to IO_ADDR. X is 0 if it worked.
disk_read:
  CALL disk_select
  PUT DISK_COMMAND, 1
  CALL disk_wait
  IFEQ X, 0, @copy
  RTS
@copy:
  LOAD X, DISK_DATA
  LDR M, Y
  LDR N, Z
  STM X
  CALL disk_next
  IFNZ X, @copy
  GOTO disk_done

; Writes the 512 bytes at IO_ADDR to the disk. X is 0 if it worked.
disk_write:
  CALL disk_select
@copy:
  LDR M, Y
  LDR N, Z
  LDM X
  STORE DISK_DATA, X
  CALL disk_next
  IFNZ X, @copy
  PUT DISK_COMMAND, 2
  CALL disk_wait
  IFEQ X, 0, disk_done
  RTS

; Selects the sector, Y:Z = address of the data
disk_select:
  LOAD X, IO_DRIVE
  STORE DISK_DRIVE, X
  LOAD X, IO_SECTOR_H
  STORE DISK_SECTOR_H, X
  LOAD X, IO_SECTOR_L
  STORE DISK_SECTOR_L, X
  LOAD Y, IO_ADDR_H
  LOAD Z, IO_ADDR_L
  PUT disk_count, 0
  PUT disk_count + 1, SECTOR_PAGES
  RTS

; Waits for the disk, X is 0 if there was no error
disk_wait:
  LOAD X, DISK_STATUS
  IFLT X, DISK_BUSY, @ready
  GOTO disk_wait
@ready:
  IFLT X, DISK_ERROR, @ok
  LDI X, 1
  RTS
@ok:
  LDI X, 0
  RTS

; Moves Y:Z to the next byte, X is 0 after the last one
disk_next:
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  LOAD X, disk_count
  SUI X, 1
  STORE disk_count, X
  IFEQ X, 0, @page
  RTS
@page:
  LOAD X, disk_count + 1
  SUI X, 1
  STORE disk_count + 1, X
  RTS

; Moves IO_SECTOR and IO_ADDR forward
disk_done:
  STORE IO_ADDR_H, Y
  STORE IO_ADDR_L, Z
  LOAD X, IO_SECTOR_L
  ADI X, 1
  STORE IO_SECTOR_L, X
  IFNZ X, @done
  LOAD X, IO_SECTOR_H
  ADI X, 1
  STORE IO_SECTOR_H, X
@done:
  LDI X, 0
  RTS
