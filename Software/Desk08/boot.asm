; Desk08 - Start of the system disk
;
; AUTO loads this to the boot area. It contains the file routines, which stay
; here, and it uses them to load the system: System/Kernel

.INC "desk08.asm"

KERNEL       = $2000
KERNEL_PAGES = $32 ; It must end before APP_START

.ORG BOOT_AREA

  STORE system_drive, X

  ; The file services
  LDI Z, 0
@vector:
  POINT services
  LDR O, Z
  LDM X
  POINT IVT + FILE_MOUNT * 2
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, services_end - services, @vector
  PUT file_mode, 0
  STORE file_other, X

  LOAD X, system_drive
  INT FILE_MOUNT
  IFNZ X, error
  TEXT name_folder
  INT FOLDER_OPEN
  IFNZ X, error
  TEXT name_kernel
  INT FILE_OPEN
  IFNZ X, error
  PUT IO_ADDR_H, KERNEL >> 8
  PUT IO_ADDR_L, 0
  LDI X, KERNEL_PAGES / 2
  INT FILE_READ
  IFNZ X, error
  GOTO KERNEL

error:
  SAY text_error
  INT GET_KEY
  RTS

services:
  WORD file_mount
  WORD folder_root
  WORD folder_open
  WORD folder_first
  WORD folder_next
  WORD folder_create
  WORD file_open
  WORD file_create
  WORD file_read
  WORD file_write
  WORD file_close
  WORD file_swap
  WORD file_delete
  WORD file_rename
  WORD file_space
services_end:

name_folder: .DEF "System", 0
name_kernel: .DEF "Kernel", 0

text_error:
  .DEF "Cannot load Desk08, the system files are missing or damaged.\n"
  .DEF "Press any key to restart. ", 0

; The FS08 header is before the signature
SYSTEM_DISK 8

.INC "../Common08/file08.asm"

file_routines_end:
