; DOS08 - The part that is always in the memory
;
; AUTO loads this to the boot area. It contains the file routines, and it loads
; the command line, DOS/Command, when a program ends. So the whole main memory
; belongs to the program.

.INC "dos08.asm"

.ORG BOOT_AREA

  GOTO boot

; Loads the open file and starts it
start:
  LDI X, $80
  SIR X
  LDI S, STACK >> 8
  LDI T, STACK & $FF
  CALL load
  IFNZ X, exit
  CALL PROGRAM + DOS_HEADER

; Starts the command line
exit:
  LDI O, 0
  LDI X, $80
  SIR X
  LDI S, STACK >> 8
  LDI T, STACK & $FF
  LOAD X, dos_system
  INT FILE_MOUNT
  IFNZ X, @missing
  TEXT name_folder
  INT FOLDER_OPEN
  IFNZ X, @missing
  TEXT name_command
  INT FILE_OPEN
  IFNZ X, @missing
  CALL load
  IFNZ X, @missing
  GOTO PROGRAM + DOS_HEADER
@missing:
  PUT GPU_MODE, 80
  INT CLEAR
  SAY text_missing
  INT GET_KEY
  GOTO exit

load:
  PUT IO_ADDR_H, PROGRAM >> 8
  PUT IO_ADDR_L, 0
  LDI X, (PROGRAM_END - PROGRAM) / 512
  INT FILE_READ
  RTS

name_folder:  .DEF "DOS", 0
name_command: .DEF "Command", 0
text_missing: .DEF "Insert the disk of DOS, press a key ", 0

.ORG DOS_STATE
  .DEF 1 ; dos_first
  .RES 5

; Only needed once, the state will be here
boot:
  STORE dos_system, X
  LOAD2 IVT + IRQ_FRAME * 2
  STORE2 dos_vector
  LDI X, 0
  STORE file_mode, X
  STORE file_other, X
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
  HANDLER DOS_EXIT, exit
  HANDLER DOS_START, start
  HANDLER DOS_HOME, home
  GOTO exit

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

; The FS08 header is before the signature
SYSTEM_DISK 8

.INC "../Common08/file08.asm"

home:
  LOAD X, dos_home
  STORE fs_drive, X
  LOAD2 dos_home + 1
  STORE2 fs_folder
  LDI X, FILE_OK
  RTS
resident_end: ; Must be before dos_home
