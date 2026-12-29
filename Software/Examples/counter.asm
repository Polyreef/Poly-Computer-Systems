; Counter - Counts how many times the disk was started
;
; The number is in sector 1, the first one after this program.

.INC "../Common08/common08.asm"

buffer = MAIN_RAM

.ORG BOOT_AREA

  STORE drive, X ; AUTO starts the system with the number of the drive

  CALL select
  INT READ_SECTOR
  IFNZ X, error
  LOAD X, buffer
  ADI X, 1
  STORE buffer, X
  CALL select
  INT WRITE_SECTOR
  IFNZ X, error

  SAY text_count
  LOAD X, buffer
  INT PRINT_NUMBER
  SAY text_times
  GOTO end

error:
  SAY text_error
end:
  SAY text_restart
  INT GET_KEY
  RTS

; Selects sector 1 and the buffer
select:
  LOAD X, drive
  STORE IO_DRIVE, X
  PUT IO_SECTOR_H, 0
  PUT IO_SECTOR_L, 1
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, buffer & $FF
  RTS

text_count:   .DEF "Times this disk was started: ", 0
text_times:   .DEF "\n", 0
text_error:   .DEF "The disk cannot be read or written.\n", 0
text_restart: .DEF "\nPress any key to restart. ", 0

drive: .RES 1

SYSTEM_DISK 1
