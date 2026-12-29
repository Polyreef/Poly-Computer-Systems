; The open file as single bytes, through line_bits. These cannot be used while
; something is drawn. It uses words.asm.

read_start:
  PUT2 file_place, 512
  LOAD2 FILE_SIZE + 1
  STORE2 file_left
  LOAD X, FILE_SIZE
  IFEQ X, 0, @end
  PUT2 file_left, $FFFF ; Too long for every app
@end:
  RTS

; X = next byte. Y is not 0 at the end or if there is a problem, then
; file_error = FILE_...
read_byte:
  LOAD2 file_left
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  LDI X, 1
  CALL sub2
  STORE2 file_left
  LOAD Y, file_place
  IFLT Y, 2, @ready
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  STORE file_error, X
  IFNZ X, @stop
  PUT2 file_place, 0
@ready:
  LOAD2 file_place
  ADI Y, line_bits >> 8
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  INC2 file_place
  POP X
  LDI Y, 0
  RTS
@end:
  PUT file_error, 0
@stop:
  LDI Y, 1
  RTS

write_start:
  LDI X, 0
  STORE file_error, X
  STORE file_place, X
  STORE file_place + 1, X
  RTS

; Adds the byte X to the new file. No register changes.
write_byte:
  PSH Y
  PSH Z
  PSH X
  LOAD2 file_place
  ADI Y, line_bits >> 8
  POP X
  PSH X
  LDR M, Y
  LDR N, Z
  STM X
  INC2 file_place
  LOAD X, file_place
  IFLT X, 2, @end
  CALL write_part
@end:
  POP X
  POP Z
  POP Y
  RTS

; The end of the file, X = FILE_...
write_end:
  LOAD X, file_place
  LOAD Y, file_place + 1
  IOR X, Y
  IFEQ X, 0, @end
  CALL write_part
@end:
  LOAD X, file_error
  RTS

write_part:
  LOAD X, file_error
  IFNZ X, @end ; The rest cannot help
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LOAD2 file_place
  INT FILE_WRITE
  STORE file_error, X
@end:
  PUT2 file_place, 0
  RTS

file_place: .RES 2
file_left:  .RES 2
file_error: .RES 1
