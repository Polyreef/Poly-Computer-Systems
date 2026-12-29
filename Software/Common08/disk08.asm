; Common08 - Disk access for the Poly P08
;
; AUTO contains these routines and offers them as services, so programs do
; not need this file.
;
; disk_count must be the address of DISK_COUNT_SIZE free bytes in the RAM.
;
; If the data starts at the beginning of a page (IO_ADDR_L is 0), the stack
; pointer is used as a second address register. It is 10 times faster, but
; interrupts must wait until the end (3 ms), because they need the stack.

DISK_COUNT_SIZE = 5

disk_irq   = disk_count + 2
disk_stack = disk_count + 3

DISK_ROUNDS = 32 ; 16 bytes in each

SECTOR_PAGES = 2

DISK_INSERTED = $01
DISK_ERROR    = $40
DISK_BUSY     = $80

; S = page of the data, Z = DISK_ROUNDS
.MAC BORROW_STACK
  GIR X
  STORE disk_irq, X
  LDI X, $80
  SIR X
  STORE disk_stack, S
  STORE disk_stack + 1, T
  LDR S, Y
  LDI Z, DISK_ROUNDS
.CAM

.MAC RETURN_STACK
  LOAD S, disk_stack
  LOAD T, disk_stack + 1
  LOAD X, disk_irq
  SIR X
.CAM

; 2 bytes from the disk to the stack pointer, in the right order
.MAC DISK_TO_STACK
  LDM X
  LDM Y
  PSH Y
  PSH X
  ADI T, 4
.CAM

; 2 bytes from the stack pointer to the disk
.MAC STACK_TO_DISK
  POP X
  STM X
  POP X
  STM X
.CAM

; Reads sector IO_SECTOR of IO_DRIVE to IO_ADDR. X is 0 if it worked.
disk_read:
  CALL disk_select
  PUT DISK_COMMAND, 1
  CALL disk_wait
  IFEQ X, 0, @loaded
  RTS
@loaded:
  IFNZ Z, @copy
  BORROW_STACK
  LDI T, 2
@round:
  POINT DISK_DATA
  DISK_TO_STACK
  DISK_TO_STACK
  DISK_TO_STACK
  DISK_TO_STACK
  DISK_TO_STACK
  DISK_TO_STACK
  DISK_TO_STACK
  DISK_TO_STACK
  SUI Z, 1
  IFEQ Z, DISK_ROUNDS / 2, @page
  IFNZ Z, @round
  RETURN_STACK
  CALL disk_skip
  GOTO disk_done
@page:
  ADI S, 1
  GOTO @round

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
  IFNZ Z, @copy
  BORROW_STACK
  LDI T, 0
@round:
  POINT DISK_DATA
  STACK_TO_DISK
  STACK_TO_DISK
  STACK_TO_DISK
  STACK_TO_DISK
  STACK_TO_DISK
  STACK_TO_DISK
  STACK_TO_DISK
  STACK_TO_DISK
  SUI Z, 1
  IFEQ Z, DISK_ROUNDS / 2, @page
  IFNZ Z, @round
  RETURN_STACK
  PUT DISK_COMMAND, 2
  CALL disk_skip
  GOTO disk_finish
@page:
  ADI S, 1
  GOTO @round

@copy:
  LDR M, Y
  LDR N, Z
  LDM X
  STORE DISK_DATA, X
  CALL disk_next
  IFNZ X, @copy
  PUT DISK_COMMAND, 2

; Waits for the end of the command, then moves forward if it worked
disk_finish:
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

; Y:Z = address after the data
disk_skip:
  LOAD Y, IO_ADDR_H
  ADI Y, SECTOR_PAGES
  LDI Z, 0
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
