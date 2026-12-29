; AUTO - Drawing routines of the start and the setup screen

; Prints the text at Y:Z, every line starts in column box_col
print_block:
  PSH Y
  PSH Z
@line:
  LOAD X, box_col
  LOAD Y, box_row
  INT MOVE_CURSOR
@next:
  POP Z
  POP Y
  LDR M, Y
  LDR N, Z
  LDM X
  IFNZ X, @not_end
  RTS
@not_end:
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  PSH Y
  PSH Z
  IFEQ X, '\n', @new_line
  INT PUT_CHAR
  GOTO @next
@new_line:
  LOAD X, box_row
  ADI X, 1
  STORE box_row, X
  GOTO @line

; Prints name X of the list at Y:Z, every name takes 16 bytes
print_name:
  CALL shift_left
  ADD Z, X
  POINT @carry
  JLR Z, X
  GOTO @print
@carry:
  ADI Y, 1
@print:
  INT PRINT
  RTS

; Prints X Y times
repeat:
  STORE repeated, X
  STORE repeats, Y
@next:
  LOAD X, repeated
  INT PUT_CHAR
  LOAD X, repeats
  SUI X, 1
  STORE repeats, X
  IFNZ X, @next
  RTS

; Draws an empty box, box_width and box_height are its inner size
draw_frame:
  LDI Y, $14 ; Top left
  LDI Z, $10 ; Horizontal
  LDI X, $12 ; Top right
  CALL @row
@side:
  LDI Y, $11 ; Vertical
  LDI Z, ' '
  LDI X, $11
  CALL @row
  LOAD X, box_height
  SUI X, 1
  STORE box_height, X
  IFNZ X, @side
  LDI Y, $15 ; Bottom left
  LDI Z, $10
  LDI X, $13 ; Bottom right

; Prints Y, box_width times Z, then X, and moves box_row to the next row
@row:
  PSH X
  PSH Z
  PSH Y
  LOAD X, box_col
  LOAD Y, box_row
  INT MOVE_CURSOR
  POP X
  INT PUT_CHAR
  POP X
  LOAD Y, box_width
  CALL repeat
  POP X
  INT PUT_CHAR
  LOAD X, box_row
  ADI X, 1
  STORE box_row, X
  RTS
