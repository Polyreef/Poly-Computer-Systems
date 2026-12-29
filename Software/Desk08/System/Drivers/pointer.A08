; Desk08 - Mouse pointer
;
; The frame interrupt moves it, so it also works while a program is busy. It is
; hidden while something is drawn.
;
; This has to be fast, because programs stand still until it is done. The stack
; pointer goes through the shape and the pixels under the pointer, and the
; positions are written into the instructions.

POINTER_ROWS = 12

OP_LDM_X = $6D ; For the patches
OP_STM_X = $65
OP_PSH_X = $75
OP_POP_X = $7D
OP_POP_Z = $7F
OP_ADI_O = $8A
OP_SUI_O = $92
OP_AND_X = $D5
OP_IOR_X = $DD

; Y = bytes in a row of the shape
pointer_bytes:
  LDI Y, 2 ; Patched
  RTS

; Y = positions inside a byte
pointer_positions:
  LDI Y, 8
pointer_shift_1:
  NOP ; Patched
  RTS

; Hides the pointer. It can be used more than once, the same number of
; pointer_show calls bring it back.
pointer_hide:
  LOAD X, pointer_busy
  ADI X, 1
  STM X
  IFEQ X, 1, pointer_erase
  RTS

pointer_show:
  LOAD X, pointer_busy
  IFEQ X, 1, @show
  SUI X, 1
  STORE pointer_busy, X
  RTS
@show:
  CALL pointer_take
  CALL pointer_draw
  PUT pointer_busy, 0
  RTS

; Moves the pointer to the mouse, called for every frame
pointer_move:
  LOAD X, GPU_BANK
  PSH X
  CALL pointer_erase
  CALL pointer_take
  CALL pointer_draw
  POP X
  STORE GPU_BANK, X
  RTS

pointer_take:
  LOAD X, mouse_x
  STORE pointer_x, X
  LOAD X, mouse_x + 1
  STORE pointer_x + 1, X
  LOAD X, mouse_row
  STORE pointer_y, X
  RTS

; M:N = first byte of row Y on the screen, O is the column
.MAC POINTER_ROW
  LDI M, rows_bank >> 8
  LDR N, Y
  LDM X
  STORE GPU_BANK, X
  LDI M, rows_page >> 8
  LDR N, Y
  LDM X
  LDI M, rows_low >> 8
  LDM N
  LDR M, X
.CAM

; Draws the pointer and keeps the pixels under it
pointer_draw:
  ; pointer_byte = first byte, X = position in it
  LOAD X, pointer_x + 1
  LDR Z, X
  CALL pointer_positions
  SUI Y, 1
  AND X, Y
  SHR Z
  SHR Z
  IFEQ Y, 3, @byte
  SHR Z
@byte:
  STORE pointer_byte, Z
  LOAD Y, pointer_x
  IFEQ Y, 0, @left_half
  LDI Y, 32
  LOAD Z, SYS_MODEL
  IFEQ Z, 1, @add
  LDI Y, 64
@add:
  LOAD Z, pointer_byte
  ADD Z, Y
  STORE pointer_byte, Z
@left_half:

  PSH X

  ; The columns. The ones after the right side are not written.
  LOAD Z, pointer_byte
  STORE pointer_draw_column + 1, Z
  STORE pointer_erase_column + 1, Z
  CALL pointer_bytes
  LDR X, Y
  ADD X, Z
  SUI X, 1
  STORE pointer_keep_column + 1, X
  CALL pointer_width
  LOAD Z, pointer_byte
  SUB Y, Z
  LDI X, OP_STM_X
  IFLT Y, 2, @hidden_2
  GOTO @part_2
@hidden_2:
  LDI X, OP_NOP
@part_2:
  STORE pointer_draw_2, X
  STORE pointer_erase_2, X
  PSH Y
  CALL pointer_bytes
  LDR X, Y
  POP Y
  IFEQ X, 2, @clipped
  LDI X, OP_STM_X
  IFLT Y, 3, @hidden_3
  GOTO @part_3
@hidden_3:
  LDI X, OP_NOP
@part_3:
  STORE pointer_draw_3, X
  STORE pointer_erase_3, X
@clipped:

  ; The rows
  LOAD X, pointer_y
  STORE pointer_keep_first + 1, X
  ADI X, POINTER_ROWS
  IFLT X, 200, @bottom
  LDI X, 200
@bottom:
  STORE pointer_end, X
  STORE pointer_draw_end + 1, X
  STORE pointer_erase_end + 1, X
  CALL pointer_find_split
  CALL pointer_split_begin

  POP X
  CALL pointer_shape
  STORE2 pointer_from
  INTERRUPTS_OFF
  STORE pointer_stack, T
  LOAD Y, pointer_end
  LDI S, pointer_under_end >> 8
  LDI T, pointer_under_end & $FF
pointer_keep_row: ; From the last row to the first
  SUI Y, 1
  POINTER_ROW
pointer_keep_column:
  LDI O, 0
pointer_keep_3: ; Patched on model 2
  NOP
  NOP
  NOP
  NOP
  LDM X
  PSH X
  SUI O, 1
  LDM X
  PSH X
  LDI O, 0
pointer_keep_first:
  LDI X, 0
  POINT pointer_keep_row
  JLR X, Y

  STORE pointer_kept, T
  LOAD S, pointer_from
  LOAD T, pointer_from + 1
  LOAD Y, pointer_y
pointer_draw_row:
  POINTER_ROW
pointer_draw_column:
  LDI O, 0
  LDM X
  POP Z
  AND X, Z
  POP Z
  IOR X, Z
  STM X
  ADI O, 1
  LDM X
  POP Z
  AND X, Z
  POP Z
  IOR X, Z
pointer_draw_2:
  STM X
pointer_third: ; Patched on model 2
  .DEF OP_NOP, OP_NOP, OP_NOP, OP_NOP, OP_NOP, OP_NOP, OP_NOP, OP_NOP, OP_NOP
pointer_draw_3:
  NOP
  LDI O, 0
  ADI Y, 1
  POINT pointer_draw_row
pointer_draw_end:
  JLI Y, 0
  GOTO pointer_done

; Brings back the pixels under the pointer
pointer_erase:
  CALL pointer_split_begin
  INTERRUPTS_OFF
  STORE pointer_stack, T
  LOAD Y, pointer_y
  LDI S, pointer_under >> 8
  LOAD T, pointer_kept
pointer_erase_row:
  POINTER_ROW
pointer_erase_column:
  LDI O, 0
  POP X
  STM X
  ADI O, 1
  POP X
pointer_erase_2:
  STM X
pointer_erase_third: ; Patched on model 2
  NOP
  NOP
  NOP
pointer_erase_3:
  NOP
  LDI O, 0
  ADI Y, 1
  POINT pointer_erase_row
pointer_erase_end:
  JLI Y, 0

pointer_done:
  LDI S, STACK >> 8
  LOAD T, pointer_stack
  INTERRUPTS_ON
  GOTO pointer_split_end

; Y:Z = shape for position X. A shape is always on one page.
pointer_shape:
  LDI Y, pointer_shapes >> 8
pointer_shape_page:
  LDI Z, 5 ; Patched: this many fit on a page
  POINT @page
  JLR X, Z
  SUB X, Z
  ADI Y, 1
@page:
  LDI Z, 0
pointer_shape_next:
  IFEQ X, 0, pointer_shape_end
  SUI X, 1
pointer_shape_size:
  ADI Z, POINTER_ROWS * 4 ; Patched
  GOTO pointer_shape_next
pointer_shape_end:
  RTS

; A row of the screen can continue in the next bank, always the rows 51, 102 or
; 153. If the pointer is there, pointer_split is this row, and the pointer is
; drawn into the memory instead of it: only the page in the table changes. The
; bytes are copied from the screen before that, and back at the end.
pointer_find_split:
  LDI Y, 51
@next:
  LOAD X, pointer_y
  POINT @no
  JLR Y, X
  LOAD X, pointer_end
  POINT @found
  JLR Y, X
@no:
  ADI Y, 51
  IFLT Y, 200, @next
  LDI Y, 0
@found:
  STORE pointer_split, Y
  RTS

pointer_split_begin:
  LOAD Y, pointer_split
  IFNZ Y, @split
  RTS
@split:
  LDI X, 0
  CALL pointer_split_copy
  LOAD Y, pointer_split
  LDI M, rows_page >> 8
  LDR N, Y
  LDM X
  LDI Z, pointer_split_page
  STM Z
  STORE pointer_page, X
  RTS

pointer_split_end:
  LOAD Y, pointer_split
  IFNZ Y, @split
  RTS
@split:
  LOAD X, pointer_page
  LDI M, rows_page >> 8
  LDR N, Y
  STM X
  LDI X, 1

; X = 0: from the screen, 1: to the screen
pointer_split_copy:
  STORE pointer_direction, X
  PUT pointer_part, 0
@part:
  LOAD Z, pointer_byte
  ADD Z, X
  CALL pointer_width
  POINT @inside
  JLR Z, Y
  RTS
@inside:
  PSH Z
  LOAD Y, pointer_split
  CALL draw_address
  POP X ; Z = low byte in the memory, X = its page
  PSH Y
  PSH Z
  LOAD Y, pointer_split
  LDI M, rows_low >> 8
  LDR N, Y
  LDM Z
  ADD Z, X
  LDI Y, pointer_split_page
  POINT @carry
  JLR Z, X
  GOTO @address
@carry:
  ADI Y, 1
@address:
  LOAD X, pointer_direction
  IFNZ X, @to_screen
  POP N
  POP M
  LDM X
  LDR M, Y
  LDR N, Z
  STM X
  GOTO @stored
@to_screen:
  LDR M, Y
  LDR N, Z
  LDM X
  POP N
  POP M
  STM X
@stored:
  LOAD X, pointer_part
  ADI X, 1
  STORE pointer_part, X
  CALL pointer_bytes
  POINT @part
  JLR X, Y
  RTS

; Y = bytes in a row of the screen
pointer_width:
  LDI Y, 40 ; Patched
  RTS
