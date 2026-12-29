; Mouse - Draws with the mouse, without Desk08
;
; Left button: draw, right button: erase, Space: clear the screen,
; Escape: restart the computer

.INC "../Common08/common08.asm"

WIDTH_BYTES = 40
HEIGHT      = 200

; The video RAM address of every row, made when the program starts
rows_l = MAIN_RAM
rows_h = MAIN_RAM + $100

.ORG BOOT_AREA

  PUT GPU_PAL2, $0F ; White on black, the G020 ignores it
  CALL make_rows
  CALL clear_screen
  PUT GPU_MODE, 120
  PUT painting, 0
  CALL read_mouse
  CALL move_pen
  CALL draw_pointer

main:
  INT WAIT_FRAME
  LOAD X, KEY_DATA
  IFEQ X, KEY_ESCAPE, quit
  IFEQ X, ' ', @clear
  LOAD X, MOUSE_STATUS
  IFEQ X, 0, main

  ; Y = the buttons that are down, or were clicked quickly
  SHR X
  LOAD Y, MOUSE_BUTTONS
  IOR Y, X
  STORE buttons, Y
  CALL read_mouse
  CALL draw_pointer ; Removes it

  LOAD X, buttons
  IFNZ X, @paint
  STORE painting, X
  CALL move_pen
  GOTO @done

@paint:
  ; A new line starts at the mouse, not at the end of the last one
  LOAD X, painting
  IFNZ X, @line
  CALL move_pen
  PUT painting, 1
@line:
  CALL draw_line

@done:
  CALL draw_pointer
  GOTO main

@clear:
  CALL clear_screen
  CALL draw_pointer
  GOTO main

quit:
  RTS

read_mouse:
  LOAD X, MOUSE_X_H
  STORE mouse_h, X
  LOAD X, MOUSE_X_L
  STORE mouse_l, X
  LOAD X, MOUSE_Y
  STORE mouse_row, X
  RTS

; Moves the pen to the mouse without drawing
move_pen:
  LOAD X, mouse_h
  STORE pen_h, X
  LOAD X, mouse_l
  STORE pen_l, X
  LOAD X, mouse_row
  STORE pen_row, X
  RTS

; Row 0 is at 0, every other one is 40 bytes after the one above it
make_rows:
  LDI X, 0 ; Low byte
  LDI Y, 0 ; High byte
  LDI Z, 0 ; Row
@next:
  LDI M, rows_l >> 8
  LDR N, Z
  STM X
  LDI M, rows_h >> 8
  STM Y
  ADI X, WIDTH_BYTES
  IFLT X, WIDTH_BYTES, @carry
  GOTO @same_page
@carry:
  ADI Y, 1
@same_page:
  ADI Z, 1
  IFLT Z, HEIGHT, @next
  RTS

SYSTEM_DISK 3

.ORG BOOT_AREA + $200

clear_screen:
  PUT GPU_BANK, 0
  CALL @bank
  PUT GPU_BANK, 1
@bank:
  TEXT VIDEO
@byte:
  LDR M, Y
  LDR N, Z
  STM O
  ADI Z, 1
  IFNZ Z, @byte
  ADI Y, 1
  IFLT Y, (VIDEO >> 8) + 16, @byte
  RTS

; Draws from the pen to the mouse, and moves the pen there
draw_line:
  CALL draw_pixel
  PUT moved, 0

  ; Up or down
  LOAD X, pen_row
  LOAD Y, mouse_row
  POINT @row_done
  JER X, Y
  PUT moved, 1
  LOAD X, pen_row
  POINT @down
  JLR X, Y
  SUI X, 2
@down:
  ADI X, 1
  STORE pen_row, X
@row_done:

  ; Left or right, X is 9 bits
  LOAD X, pen_h
  LOAD Y, mouse_h
  POINT @same_half
  JER X, Y
  POINT @right
  JLR X, Y
  GOTO @left
@same_half:
  LOAD X, pen_l
  LOAD Y, mouse_l
  POINT @column_done
  JER X, Y
  POINT @right
  JLR X, Y

@left:
  PUT moved, 1
  LOAD X, pen_l
  IFNZ X, @no_borrow
  PUT pen_h, 0
@no_borrow:
  LOAD X, pen_l
  SUI X, 1
  STORE pen_l, X
  GOTO @column_done

@right:
  PUT moved, 1
  LOAD X, pen_l
  ADI X, 1
  STORE pen_l, X
  IFNZ X, @column_done
  PUT pen_h, 1
@column_done:

  LOAD X, moved
  IFNZ X, draw_line
  RTS

draw_pixel:
  LOAD Y, pen_h
  LOAD X, pen_l
  CALL split_column
  POINT pixels
  LDR O, X
  LDM X
  LDI O, 0
  PSH X
  LOAD Y, pen_row
  CALL find_byte
  POP X
  LDM Y
  IOR Y, X
  STM Y
  LOAD Z, buttons
  IFLT Z, BUTTON_RIGHT, @done

  ; Erase: it is lit now, so inverting it turns it off
  LOAD Z, byte_h
  LOAD N, byte_l
  LDR M, Z
  EOR Y, X
  STM Y
@done:
  RTS

; Inverts the pixels of the pointer at the pen, so the second call removes it
draw_pointer:
  LOAD Y, pen_h
  LOAD X, pen_l
  CALL split_column
  STORE shift, X
  STORE column, Z
  PUT line, 0
@line:
  ; Not below the screen
  LOAD Y, line
  LOAD X, pen_row
  ADD Y, X
  IFLT Y, HEIGHT, @visible
  RTS
@visible:

  ; The shape is shifted right, what falls out goes into the next byte
  LOAD Z, line
  POINT shape
  LDR O, Z
  LDM X
  LDI O, 0
  STORE right, X
  LOAD Z, shift
@shift_right:
  IFEQ Z, 0, @shifted
  SHR X
  SUI Z, 1
  GOTO @shift_right
@shifted:
  PSH X
  LOAD Z, column
  CALL find_byte
  POP X
  LDM Y
  EOR Y, X
  STM Y

  LOAD Z, shift
  IFEQ Z, 0, @next
  LOAD X, right
@shift_left:
  SHL X
  ADI Z, 1
  IFLT Z, 8, @shift_left
  LOAD Z, column
  ADI Z, 1
  IFEQ Z, WIDTH_BYTES, @next
  PSH X
  LOAD Y, line
  LOAD X, pen_row
  ADD Y, X
  CALL find_byte
  POP X
  LDM Y
  EOR Y, X
  STM Y

@next:
  LOAD X, line
  ADI X, 1
  STORE line, X
  IFLT X, 8, @line
  RTS

; Column Y:X of the screen -> Z = its byte, X = its bit from the left
split_column:
  LDR Z, X
  SHR Z
  SHR Z
  SHR Z
  IFEQ Y, 0, @left_half
  ADI Z, 32
@left_half:
  LDI Y, 7
  AND X, Y
  RTS

; M:N = address of byte Z in row Y, also selects its bank. Uses X, Y and Z.
find_byte:
  LDI M, rows_l >> 8
  LDR N, Y
  LDM X
  LDI M, rows_h >> 8
  LDM Y
  ADD X, Z
  POINT @carry
  JLR X, Z
  GOTO @no_carry
@carry:
  ADI Y, 1
@no_carry:
  STORE byte_l, X
  LDR X, Y
  SHR X
  SHR X
  SHR X
  SHR X
  STORE GPU_BANK, X
  LDI X, $0F
  AND Y, X
  ADI Y, VIDEO >> 8
  STORE byte_h, Y
  LOAD N, byte_l
  LDR M, Y
  RTS

pixels: .DEF $80, $40, $20, $10, $08, $04, $02, $01
shape:  .DEF $80, $C0, $E0, $F0, $F8, $E0, $90, $10

mouse_h:   .RES 1
mouse_l:   .RES 1
mouse_row: .RES 1
pen_h:     .RES 1
pen_l:     .RES 1
pen_row:   .RES 1
buttons:   .RES 1
painting:  .RES 1
moved:     .RES 1
byte_h:    .RES 1
byte_l:    .RES 1
shift:     .RES 1
column:    .RES 1
line:      .RES 1
right:     .RES 1
