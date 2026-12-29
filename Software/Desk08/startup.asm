; Desk08 - Starting with the computer: the line DESK08 in the batch file Startup.
; Settings and the setup program use this.
;
; The program contains these:
;
;   startup_drive   Its value is the drive of DOS
;   startup_buffer  1K for the file, then 1K for the new one, at the start of a
;                   page

STARTUP_MAX = 1000 ; Bytes

; X = FILE_..., startup_found is not 0 if Startup contains the line
startup_read:
  LDI X, 0
  STORE startup_found, X
  STORE startup_length, X
  STORE startup_length + 1, X
  LOAD X, startup_drive
  INT FILE_MOUNT
  IFNZ X, @end
  TEXT name_startup
  INT FILE_OPEN
  IFEQ X, FILE_NOT_FOUND, @missing
  IFNZ X, @end
  LOAD X, FILE_SIZE
  IFNZ X, @too_long
  LOAD2 FILE_SIZE + 1
  IFLT Y, STARTUP_MAX >> 8, @fits
@too_long:
  INT FILE_CLOSE
  LDI X, FILE_DENIED
  RTS
@fits:
  STORE2 startup_length
  IOR Y, Z
  IFEQ Y, 0, @missing
  PUT IO_ADDR_H, startup_buffer >> 8
  PUT IO_ADDR_L, 0
  LDI X, 2
  INT FILE_READ
  IFNZ X, @end
  CALL startup_filter
@missing:
  LDI X, FILE_OK
@end:
  RTS

; Copies the file without the line of Desk08 to the second half of the buffer,
; startup_new = the end of the copy
startup_filter:
  LDI X, 0
  STORE startup_place, X
  STORE startup_place + 1, X
  PUT startup_new, (startup_buffer + $400) >> 8
  PUT startup_new + 1, 0
@line:
  LOAD2 startup_new
  STORE2 startup_line
  LDI X, 0
  STORE startup_match, X
@next:
  LOAD X, startup_place ; The end?
  LOAD Y, startup_length
  POINT @more
  JLR X, Y
  LOAD X, startup_place + 1
  LOAD Y, startup_length + 1
  POINT @more
  JLR X, Y
  CALL @check
  RTS
@more:
  LOAD2 startup_place
  ADI Y, startup_buffer >> 8
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  LOAD2 startup_place
  CALL startup_step
  STORE2 startup_place
  LOAD2 startup_new
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  PSH X
  CALL startup_step
  STORE2 startup_new
  POP X
  IFEQ X, '\n', @line_end

  ; startup_match = letters of "DESK08" that were found, $FF if it is different
  IFEQ X, 13, @next
  LOAD Y, startup_match
  IFEQ X, '@', @ignored
  IFEQ X, ' ', @space
@letter:
  IFLT X, 'a', @capital
  IFLT X, 'z' + 1, @small
@capital:
  IFLT Y, 6, @compare
@different:
  PUT startup_match, $FF
  GOTO @next
@small:
  SUI X, 'a' - 'A'
  GOTO @capital
@compare:
  POINT startup_text
  LDR O, Y
  LDM Z
  LDI O, 0
  EOR X, Z
  IFNZ X, @different
  ADI Y, 1
  STORE startup_match, Y
  GOTO @next
@ignored:
  IFEQ Y, 0, @next
  GOTO @different
@space: ; Before or after it
  IFEQ Y, 0, @next
  IFEQ Y, 6, @next
  GOTO @different
@line_end:
  CALL @check
  GOTO @line
@check: ; The line is removed if it is the right one
  LOAD X, startup_match
  IFEQ X, 6, @remove
  RTS
@remove:
  PUT startup_found, 1
  LOAD2 startup_line
  STORE2 startup_new
  RTS

; Y:Z += 1
startup_step:
  ADI Z, 1
  IFNZ Z, @end
  ADI Y, 1
@end:
  RTS

; Desk08 starts with the computer if X is 1, but not if it is 0. X = FILE_...
startup_write:
  STORE startup_wanted, X
  CALL startup_read
  IFNZ X, @end
  LOAD X, startup_found
  LOAD Y, startup_wanted
  EOR X, Y
  IFNZ X, @change
@end:
  RTS
@change:
  LOAD2 startup_length
  IOR Y, Z
  IFNZ Y, @filtered
  PUT startup_new, (startup_buffer + $400) >> 8
  PUT startup_new + 1, 0
@filtered:
  LOAD X, startup_wanted
  IFEQ X, 0, @write

  ; The new line is the last one, on its own
  LOAD2 startup_new
  LDR X, Y
  LDI M, (startup_buffer + $400) >> 8
  EOR X, M
  IOR X, Z
  IFEQ X, 0, @add
  IFNZ Z, @low
  SUI Y, 1
@low:
  SUI Z, 1
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, '\n', @add
  LDI X, '\n'
  CALL @put
@add:
  LDI Z, 0
@letter:
  STORE startup_place, Z
  POINT startup_text
  LDR O, Z
  LDM X
  LDI O, 0
  IFEQ X, 0, @write
  CALL @put
  LOAD Z, startup_place
  ADI Z, 1
  GOTO @letter

@write:
  LOAD X, startup_drive
  INT FILE_MOUNT
  IFNZ X, @end
  TEXT name_new
  INT FILE_DELETE
  LOAD2 startup_new
  LDI X, (startup_buffer + $400) >> 8
  SUB Y, X
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @empty
  STORE2 startup_length
  LDI X, TYPE_TEXT
  TEXT name_new
  INT FILE_CREATE
  IFNZ X, @end
  PUT IO_ADDR_H, (startup_buffer + $400) >> 8
  PUT IO_ADDR_L, 0
  LOAD2 startup_length
  INT FILE_WRITE
  PSH X
  INT FILE_CLOSE
  POP Y
  IOR X, Y
  IFNZ X, @failed
  CALL @delete
  IFNZ X, @failed
  PUT FILE_NEW, name_startup >> 8
  PUT FILE_NEW + 1, name_startup & $FF
  TEXT name_new
  INT FILE_RENAME
  RTS
@empty: ; Nothing is left in it
@delete:
  TEXT name_startup
  INT FILE_DELETE
  IFEQ X, FILE_NOT_FOUND, @none
  RTS
@none:
  LDI X, FILE_OK
  RTS
@failed:
  PSH X
  TEXT name_new
  INT FILE_DELETE
  POP X
  RTS

@put: ; Adds X to the new file
  PSH X
  LOAD2 startup_new
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  CALL startup_step
  STORE2 startup_new
  RTS

startup_text: .DEF "DESK08\n", 0
name_startup: .DEF "Startup", 0
name_new:     .DEF "Startup new", 0

startup_found:  .RES 1
startup_wanted: .RES 1
startup_match:  .RES 1
startup_length: .RES 2
startup_place:  .RES 2
startup_line:   .RES 2
startup_new:    .RES 2
