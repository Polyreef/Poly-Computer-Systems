; Runs a program in DOS from an app that uses document.asm. The batch file
; System\Run does it, and starts Desk08 again after that, with the word STUDIO, so
; the desktop goes back to Studio.

; Runs the program with the name at Y:Z in the folder that is open in Files. It
; only returns if that is not possible.
run_dos_program:
  STORE2 dos_name
  PUT dos_place, 0 ; The folder becomes the current one of its drive
  LDI X, 1 ; desktop_state: drive + 1, names with a 0 after each, 0
@folder:
  STORE dos_from, X
  POINT desktop_state
  LDR O, X
  LDM X
  LDI O, 0
  IFNZ X, @letter
  LOAD X, dos_from ; A name has ended, or all of them
  ADI X, 1
  POINT desktop_state
  LDR O, X
  LDM X
  LDI O, 0
  IFEQ X, 0, @path_end
  LOAD X, dos_from
  IFEQ X, 1, @path_end
  LDI X, '\\'
@letter:
  LOAD Y, dos_place
  IFLT Y, DOS_PATH_BYTES - 1, @fits
  RTS
@fits:
  POINT dos_path
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  STORE dos_place, Y
  LOAD X, dos_from
  ADI X, 1
  GOTO @folder
@path_end:
  LOAD Y, dos_place
  LDI X, 0
  POINT dos_path
  LDR O, Y
  STM X
  LDI O, 0

  LDI Y, 0 ; The batch file
  STORE dos_place, Y
  TEXT dos_batch_1
  CALL @add
  LOAD2 dos_name
  CALL @add
  TEXT dos_batch_2
  CALL @add
  LOAD X, dos_home
  ADI X, 'A'
  STORE dos_batch_3 + 1, X
  TEXT dos_batch_3
  CALL @add
  INT DOS_HOME
  TEXT dos_system_name
  INT FOLDER_OPEN
  IFNZ X, @end
  TEXT dos_run_name
  INT FILE_DELETE
  LDI X, TYPE_TEXT
  TEXT dos_run_name
  INT FILE_CREATE
  IFNZ X, @end
  PUT IO_ADDR_H, dos_buffer >> 8
  PUT IO_ADDR_L, dos_buffer & $FF
  LDI Y, 0
  LOAD Z, dos_place
  INT FILE_WRITE
  INT FILE_CLOSE
  IFNZ X, @end

  LOAD X, desktop_state
  SUI X, 1
  STORE dos_drive, X
  TEXT dos_paths ; + the drive * DOS_PATH_BYTES
@drive:
  IFEQ X, 0, @address
  SUI X, 1
  ADI Z, DOS_PATH_BYTES
  IFLT Z, DOS_PATH_BYTES, @carry
  GOTO @drive
@carry:
  ADI Y, 1
  GOTO @drive
@address:
  STORE @to + 1, Y
  STORE @to + 3, Z
  LDI Y, 0
@path:
  POINT dos_path
  LDR O, Y
  LDM X
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  STM X
  LDI O, 0
  ADI Y, 1
  IFNZ X, @path
  LOAD X, dos_home
  ADI X, 1
  STORE dos_batch, X
  LDI X, 0
  STORE dos_line, X
  STORE dos_line + 1, X
  LDR Y, X
@batch_folder:
  POINT dos_folder_name
  LDR O, Y
  LDM X
  POINT dos_batch_path
  STM X
  LDI O, 0
  ADI Y, 1
  IFNZ X, @batch_folder
  LDR Y, X
@batch_name:
  POINT dos_run_name
  LDR O, Y
  LDM X
  POINT dos_batch_path + DOS_PATH_BYTES
  STM X
  LDI O, 0
  ADI Y, 1
  IFNZ X, @batch_name
  INT DOS_EXIT
@end:
  RTS
@add: ; Adds the text at Y:Z to the batch file
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  PSH Y
  LOAD Y, dos_place
  POINT dos_buffer
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  STORE dos_place, Y
  POP Y
  ADI Z, 1
  IFNZ Z, @add
  ADI Y, 1
  GOTO @add

dos_batch_1: .DEF "@\".\\", 0
dos_batch_2: .DEF "\"\n@PAUSE\n", 0
dos_batch_3: .DEF "@C:\\DESK08\\DESK08 STUDIO\n", 0
dos_system_name: .DEF "System", 0
dos_run_name:    .DEF "Run", 0
dos_folder_name: .DEF "Desk08\\System", 0

dos_name:  .RES 2
dos_place: .RES 1
dos_from:  .RES 1
dos_path:  .RES DOS_PATH_BYTES
dos_buffer: .RES 100
