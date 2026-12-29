; A program for the test of DOS: it needs a model 2, and it leaves everything in
; a bad state at the end

.INC "../dos08.asm"

DOS_PROGRAM 32, 128

  SAY text_arguments
  SAY dos_arguments
  LDI X, ']'
  INT PUT_CHAR
  INT GET_KEY

  ; The folder of the program, then it ends without closing the file
  INT DOS_HOME
  TEXT name
  LDI X, TYPE_DATA
  INT FILE_CREATE

  LDI Y, $30
@page:
  LDI Z, 0
@byte:
  LDR M, Y
  LDR N, Z
  STM Z
  ADI Z, 1
  IFNZ Z, @byte
  ADI Y, 1
  IFLT Y, PROGRAM_END >> 8, @page

  PUT SYS_BANK, 5
  PUT GPU_MODE, 120
  PUT GPU_CTRL, 1
  STORE KEY_CTRL, X
  STORE MOUSE_CTRL, X
  HANDLER IRQ_FRAME, $3000
  LDI O, 9
  LDI T, $40
  LDI X, 0
  INT SET_INVERT
  INT DOS_EXIT

text_arguments: .DEF "Arguments: [", 0
name: .DEF "Not closed", 0
