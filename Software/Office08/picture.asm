; Shows or prints a picture of 256x160 pixels from a file, 15 or 16 rows at a
; time

PICTURE_ROWS = 160
PICTURE_ROW  = 32 ; Bytes
picture_data = line_bits + PICTURE_ROW

; Opens the picture with the name at Y:Z in the folder of the document. X is not
; 0 if there is a problem.
picture_open:
  PSH Y
  PSH Z
  CALL document_folder
  POP Z
  POP Y
  IFNZ X, @end
  INT FILE_OPEN
  IFNZ X, @end
  LOAD X, FILE_SIZE + 1
  IFEQ X, (PICTURE_ROWS * PICTURE_ROW + 2) >> 8, @size
  LDI X, 1
  RTS
@size:
  LOAD X, FILE_SIZE + 2
  SUI X, (PICTURE_ROWS * PICTURE_ROW + 2) & $FF
@end:
  RTS

; Reads the next rows to picture_data + picture_from, X = their number
picture_read:
  PUT IO_ADDR_H, picture_data >> 8
  PUT IO_ADDR_L, picture_data & $FF
  LDI X, 1
  INT FILE_READ
  RTS

; Calls the routine at picture_use + 1 and + 3 for every part: Y:Z = rows, X =
; their number. The rows continue in the next sector: 2 bytes are at the start
; of the file, so 30 bytes of the last one are kept.
picture_parts:
  PUT picture_left, PICTURE_ROWS
  CALL picture_read
  IFNZ X, @end
  TEXT picture_data + 2
  LDI X, 15
@part:
  STORE picture_count, X
  PSH Y
  PSH Z
  LOAD Y, picture_left
  SUB Y, X
  STORE picture_left, Y
  POP Z
  POP Y
  CALL picture_use
  LOAD X, picture_left
  IFEQ X, 0, @end
  LDI Z, 0 ; The end of this one -> before the next one
@keep:
  POINT picture_data + 512 - 30
  LDR O, Z
  LDM X
  POINT picture_data - 30
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, 30, @keep
  CALL picture_read
  IFNZ X, @end
  TEXT picture_data - 30
  LOAD X, picture_left
  IFLT X, 16, @part
  LDI X, 16
  GOTO @part
@end:
  RTS

picture_use:
  LDI M, 0
  LDI N, 0
  JMP

; Shows the picture at Y:Z from pixel row X of the window, until picture_end
picture_show:
  STORE picture_row, X
  CALL picture_open
  IFNZ X, @end
  PUT picture_use + 1, @part >> 8
  PUT picture_use + 3, @part & $FF
  CALL picture_parts
  LDI X, 0
@end:
  RTS
@part:
  STORE box_h, X
  STORE2 picture_place
  LOAD X, picture_row
  LOAD Y, picture_end
  IFLESS X, Y, @visible
  RTS
@visible:
  STORE box_row, X
  SUB Y, X ; Rows that fit
  LOAD X, box_h
  IFLESS X, Y, @fits
  STORE box_h, Y
@fits:
  LOAD Y, picture_row
  ADD X, Y
  STORE picture_row, X
  PUT box_col, 4
  PUT box_w, PICTURE_ROW
  LOAD2 picture_place
  INT DRAW_PICTURE
  RTS

; Prints the picture at Y:Z in the middle of the page
picture_print:
  CALL picture_open
  IFNZ X, @end
  PUT picture_use + 1, @part >> 8
  PUT picture_use + 3, @part & $FF
  GOTO picture_parts
@end:
  RTS
@part:
  STORE picture_row, X
@row:
  CALL print_wait
  CALL @margin
  LDI X, PICTURE_ROW
@byte:
  STORE picture_end, X
  LDR M, Y
  LDR N, Z
  LDM X
  STORE PRINT_DATA, X
  LDI X, 1
  CALL add2
  DEC picture_end
  IFNZ X, @byte
  CALL @margin
  DEC picture_row
  IFNZ X, @row
  RTS
@margin:
  PSH Y
  LDI X, 0
  LDI Y, (48 - PICTURE_ROW) / 2
@next:
  STORE PRINT_DATA, X
  SUI Y, 1
  IFNZ Y, @next
  POP Y
  RTS

picture_left:  .RES 1
picture_count: .RES 1
picture_row:   .RES 1
picture_end:   .RES 1
picture_place: .RES 2
