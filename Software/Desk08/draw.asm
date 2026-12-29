; Desk08 - Drawing
;
; The screen is 320x200 on both models. Model 1 has 1 bit for a pixel (40 bytes
; in a row), model 2 has 2 (80 bytes). Everything starts at a multiple of 8
; pixels: a column is 1 or 2 whole bytes, and columns fit into a register.
;
; The code is for model 1. On model 2, draw_start changes some of its
; instructions (see patches), so the inner loops do not have to check the model.
;
; The tricks that make it fast:
; - The stack pointer is used as an address register. Interrupts are turned off
;   until the original one is restored.
; - Loops are unrolled, and they are entered in the middle. A jump needs M and
;   N, so if they already contain the address of the pixels, the target is
;   pushed to the stack, and RTS jumps there.

WINDOW_END = $E0 ; The page after the video window

OP_NOP   = $00 ; For the patches
OP_SHL_X = $35
OP_SHL_Z = $37
OP_SHR_Y = $3E

; After the stack pointer was used for something else
.MAC RESTORE_STACK
  LDI S, STACK >> 8
  LOAD T, draw_stack
  INTERRUPTS_ON
.CAM

; Y:Z = address of the unrolled loop, so that X bytes of it are left
.MAC LOOP_ENTRY end
  TEXT end
  CALL subtract
.CAM

; Y:Z -= X
subtract:
  POINT @borrow
  JLR Z, X
  SUB Z, X
  RTS
@borrow:
  SUB Z, X
  SUI Y, 1
  RTS

; Y:Z += X
add:
  ADD Z, X
  POINT @carry
  JLR Z, X
  RTS
@carry:
  ADI Y, 1
  RTS

;----------------------------------- Address ----------------------------------

; Y:Z, M:N = address of byte Z in row Y, also selects its bank
draw_address:
  LDI M, rows_bank >> 8
  LDR N, Y
  LDM X
  STORE GPU_BANK, X
  LDR N, Y
  LDI M, rows_low >> 8
  LDM X
  LDI M, rows_page >> 8
  LDM Y
  ADD Z, X
  POINT @carry
  JLR Z, X
@done:
  LDR M, Y
  LDR N, Z
  RTS
@carry:
  ADI Y, 1
  IFEQ Y, WINDOW_END, @next_bank
  GOTO @done
@next_bank:
  LOAD X, GPU_BANK
  ADI X, 1
  STM X
  LDI Y, VIDEO >> 8
  GOTO @done

; Z = columns -> bytes
column_bytes:
  NOP ; Patched
  RTS

; The box in bytes: draw_first, draw_count. The other variables for a loop too.
box_bytes:
  LOAD Z, box_col
  CALL column_bytes
  STORE draw_first, Z
  LOAD Z, box_w
  CALL column_bytes
  STORE draw_count, Z
  LOAD X, box_row
  STORE draw_row, X
  LOAD X, box_h
  STORE draw_left, X
  RTS

; Goes to the next row, X is 0 after the last one
next_row:
  LOAD X, draw_row
  ADI X, 1
  STORE draw_row, X
  LOAD X, draw_left
  SUI X, 1
  STORE draw_left, X
  RTS

;------------------------------------- Fill -----------------------------------

; Fills the box with X
draw_fill:
  SHL X
fills_address:
  POINT fills ; Patched
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE fill_even, Y
  STORE fill_odd, Z
  CALL box_bytes
  LOAD X, draw_first
  LOAD Y, draw_count
  ADD X, Y
  SUI X, 1
  STORE fill_last, X
  STORE draw_stack, T
fill_row:
  LOAD Y, draw_row
  LOAD Z, fill_last
  CALL draw_address

  ; A row can be on 2 pages. PSH cannot leave the page, so it takes 2 steps.
  LOAD X, draw_count
  STORE draw_page, Y
  LDR Y, Z
  ADI Y, 1 ; Bytes on the second page, 0 = 256
  STORE fill_rest, O
  IFEQ Y, 0, fill_run
  POINT fill_split
  JLR Y, X
fill_run: ; X bytes that end before draw_page:Y
  STORE fill_top, Y
  LOOP_ENTRY fill_end
  PSH Y
  PSH Z
  INTERRUPTS_OFF
  LOAD X, draw_row
  LDI Y, 1
  AND X, Y
  POINT fill_even ; fill_odd is after it
  LDR O, X
  LDM X
  LDI O, 0
  POP Z
  POP Y
  LOAD T, fill_top
  LOAD S, draw_page
  LDR M, Y
  LDR N, Z
  JMP
fill_split:
  SUB X, Y
  STORE fill_rest, X
  LDR X, Y
  GOTO fill_run

.MAC PUSH_8
  PSH X
  PSH X
  PSH X
  PSH X
  PSH X
  PSH X
  PSH X
  PSH X
.CAM

  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
  PUSH_8
fill_end:
  RESTORE_STACK
  LOAD X, fill_rest
  IFNZ X, @rest
  CALL next_row
  IFNZ X, fill_row
  RTS

@rest: ; The end of the page before it, it can be in the bank before too
  STORE fill_rest, O
  LOAD Y, draw_page
  IFEQ Y, VIDEO >> 8, @bank
@page:
  SUI Y, 1
  STORE draw_page, Y
  LDI Y, 0
  GOTO fill_run
@bank:
  LOAD Y, GPU_BANK
  SUI Y, 1
  STM Y
  LDI Y, WINDOW_END
  GOTO @page

;------------------------------------ Lines -----------------------------------

; A black frame around the box
draw_frame:
  LOAD X, box_h
  STORE frame_h, X
  LOAD X, box_row
  STORE frame_row, X
  PUT box_h, 1
  LDI X, FILL_BLACK
  CALL draw_fill
  LOAD X, frame_row
  LOAD Y, frame_h
  ADD X, Y
  SUI X, 1
  STORE box_row, X
  LDI X, FILL_BLACK
  CALL draw_fill
  LOAD X, frame_row
  STORE box_row, X
  LOAD X, frame_h
  STORE box_h, X
  LDI Z, 0
  CALL set_sides

; Changes the pixels at the left and the right side of the box
draw_sides:
  LOAD Z, box_col
  CALL column_bytes
  STORE side_byte, Z
  CALL left_masks
  CALL draw_side
  LOAD Z, box_col
  LOAD X, box_w
  ADD Z, X
  CALL column_bytes
  SUI Z, 1
  STORE side_byte, Z
  CALL right_masks
  GOTO draw_side

; Z = 0: the sides will be black, 1: inverted
set_sides:
  STORE side_invert, Z
  RTS

left_masks:
  LDI X, $80 ; Patched
  GOTO side_masks
right_masks:
  LDI X, $01 ; Patched
; Y = bits that are kept, Z = bits that are inverted
side_masks:
  LDR Z, X
  LDR Y, X
  NOT Y
  LOAD X, side_invert
  IFNZ X, @invert
  LDI Z, 0
  RTS
@invert:
  LDI Y, $FF
  RTS

; Changes byte side_byte in every row of the box to (old & Y) ^ Z
draw_side:
  STORE side_and, Y
  STORE side_xor, Z
  LOAD X, box_row
  STORE draw_row, X
  LOAD X, box_h
  STORE draw_left, X
side_rows:
  LOAD Y, draw_row
  LOAD Z, side_byte
  CALL draw_address
  STORE draw_page, Y
  STORE draw_low, Z

  ; The next rows can be reached with O, but not in another bank
  LDI X, 1
  IFEQ Y, WINDOW_END - 1, side_count
  LOAD X, draw_left
side_limit:
  LDI Y, 7 ; Patched
  POINT side_count
  JLR X, Y
  LDR X, Y
side_count:
  LOAD Y, draw_row
  ADD Y, X
  STORE draw_row, Y
  LOAD Y, draw_left
  SUB Y, X
  STORE draw_left, Y
  SHL X
  SHL X
  SHL X
  LOOP_ENTRY side_end
  PSH Y
  PSH Z
  LOAD Y, side_and
  LOAD Z, side_xor
  LOAD X, draw_page
  LOAD N, draw_low
  LDR M, X
  RTS

.MAC SIDE_ROW
  LDM X
  AND X, Y
  EOR X, Z
  STM X
  ADI O, 40 ; Patched
.CAM

side_loop:
  SIDE_ROW
  SIDE_ROW
  SIDE_ROW
  SIDE_ROW
  SIDE_ROW
  SIDE_ROW
  SIDE_ROW
side_end:
  LDI O, 0
  LOAD X, draw_left
  IFNZ X, side_rows
  RTS

;------------------------------ Invert, keep, restore -------------------------

; Calls the routine at Y:Z for every part of the box: draw_page:draw_low =
; address, draw_n = bytes (1 - 16). A part is always in one bank.
each_part:
  STORE part_call + 1, Y
  STORE part_call + 3, Z
  CALL box_bytes
@row:
  LOAD X, draw_first
  STORE part_byte, X
  LOAD X, draw_count
  STORE part_left, X
@part:
  LOAD Y, draw_row
  LOAD Z, part_byte
  CALL draw_address
  STORE draw_page, Y
  STORE draw_low, Z
  LOAD X, part_left
  IFLT X, 17, @fits
  LDI X, 16
@fits:
  IFEQ Y, WINDOW_END - 1, @last_page
@bank_ok:
  STORE draw_n, X
  LOAD Y, part_byte
  ADD Y, X
  STORE part_byte, Y
  LOAD Y, part_left
  SUB Y, X
  STORE part_left, Y
  GOTO @call
@last_page:
  LDI Y, 0
  SUB Y, Z ; Bytes until the end, 0 = 256
  IFEQ Y, 0, @bank_ok
  POINT @bank_ok
  JLR X, Y
  LDR X, Y
  GOTO @bank_ok

@call:
  CALL part_call
  LOAD X, part_left
  IFNZ X, @part
  CALL next_row
  IFNZ X, @row
  RTS

part_call: ; The address is written here
  LDI M, 0
  LDI N, 0
  JMP

; Inverts the box
draw_invert:
  TEXT invert_part
  GOTO each_part

.MAC INVERT_BYTE
  LDM X
  NOT X
  STM X
  SUI O, 1
.CAM

invert_part:
  LOAD X, draw_n
  LDR Y, X
  SHL X
  SHL X
  ADD X, Y ; 5 bytes for each
  LOOP_ENTRY invert_end
  PSH Y
  PSH Z
  LOAD Y, draw_n
  SUI Y, 1
  LOAD X, draw_page
  LOAD N, draw_low
  LDR M, X
  LDR O, Y
  RTS
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
  INVERT_BYTE
invert_end:
  LDI O, 0
  RTS

; Keeps the picture under the box, there is place for 96 parts. Every part is
; stored from its end with the stack pointer, then the address of the loop that
; can restore it. So restoring is only an RTS from there.
box_keep:
  CALL keep_start
  TEXT keep_part
  CALL each_part
  GOTO keep_stop

; Draws it again, the box must be the same
box_restore:
  CALL keep_start
  TEXT restore_part
  CALL each_part

keep_stop:
  LOAD X, kept_bank
  STORE SYS_BANK, X
  RTS

keep_start:
  LOAD X, SYS_BANK
  STORE kept_bank, X
  PUT SYS_BANK, KEEP_BANK ; Model 1 does not have it
  PUT keep_t, 0
keep_page:
  PUT keep_s, (APP_START >> 8) - 1 ; Patched
  RTS

; Goes to the next page if the part does not fit on this one. One byte of a page
; always stays free, because keep_t = 0 means that it is empty.
keep_place:
  LOAD X, keep_t
  SUI X, 1 ; 0 = 256
  LOAD Y, draw_n
  ADI Y, 2
  POINT @next_page
  JLR X, Y
  RTS
@next_page:
  LOAD X, keep_s
keep_last_page:
  IFEQ X, KEEP_START >> 8, @full
  SUI X, 1
  STORE keep_s, X
  PUT keep_t, 0
  RTS
@full: ; The box is too big: this part is not kept, and not restored later
  POP X
  POP X
  RTS

.MAC KEEP_BYTE
  LDM X
  PSH X
  SUI O, 1
.CAM

.MAC RESTORE_BYTE
  POP X
  STM X
  ADI O, 1
.CAM

keep_part:
  CALL keep_place
  LOAD X, draw_n
  SHL X
  SHL X
  LOOP_ENTRY restore_end
  STORE keep_entry, Y
  STORE keep_entry + 1, Z
  LOAD X, draw_n
  SHL X
  SHL X
  LOOP_ENTRY keep_end
  STORE draw_stack, T
  INTERRUPTS_OFF
  LOAD S, keep_s
  LOAD T, keep_t
  PSH Y
  PSH Z
  LOAD Y, draw_n
  SUI Y, 1
  LOAD X, draw_page
  LOAD N, draw_low
  LDR M, X
  LDR O, Y
  RTS
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
  KEEP_BYTE
keep_end:
  LDI O, 0
  LOAD X, keep_entry
  PSH X
  LOAD X, keep_entry + 1
  PSH X
  STORE keep_t, T
  RESTORE_STACK
  RTS

restore_part:
  CALL keep_place
  LOAD X, keep_t
  LOAD Y, draw_n
  ADI Y, 2
  SUB X, Y
  STORE keep_t, X
  STORE draw_stack, T
  INTERRUPTS_OFF
  LOAD S, keep_s
  LOAD T, keep_t
  LOAD X, draw_page
  LOAD N, draw_low
  LDR M, X
  RTS
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
  RESTORE_BYTE
restore_end:
  LDI O, 0
  RESTORE_STACK
  RTS

;------------------------------------- Text -----------------------------------

; X = style of the text
set_style:
  SHL X
styles_address:
  POINT styles ; Patched
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE text_and, Y
  STORE text_xor, Z
  RTS

; Draws the text at Y:Z from text_col, text_row. '\n' starts a new line below
; text_left.
draw_text:
  LOAD X, SYS_BANK
  PSH X
  PUT SYS_BANK, 0
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  PSH Y
  PSH Z
  IFEQ X, '\n', @new_line
  CALL char
@drawn:
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, @next
  ADI Y, 1
  GOTO @next
@new_line:
  LOAD X, text_left
  STORE text_col, X
  LOAD X, text_row
  ADI X, LINE_HEIGHT
  STORE text_row, X
  GOTO @drawn
@end:
  POP X
  STORE SYS_BANK, X
  RTS

; Draws character X, and moves to the next column
draw_char:
  LOAD Y, SYS_BANK
  PSH Y
  LDI Y, 0
  STORE SYS_BANK, Y
  CALL char
  POP X
  STORE SYS_BANK, X
  RTS

; The same, but bank 0 must be selected
char:
  LDI Y, $7F
  AND X, Y

  ; The address of its pixels: 8 or 16 bytes for each character
  LDR Y, X
  SHR Y
  SHR Y
  SHR Y
  SHR Y
char_shift_1:
  SHR Y ; Patched
char_font:
  ADI Y, (font >> 8) ; Patched
  SHL X
  SHL X
  SHL X
char_shift_2:
  NOP ; Patched
  STORE char_s, Y
  STORE char_t, X

  LOAD Z, text_col
  LDR X, Z
  ADI X, 1
  STM X
  CALL column_bytes
  STORE char_byte, Z
  LOAD Y, text_row
  CALL draw_address
  STORE draw_page, Y
  STORE draw_low, Z
char_limit: ; The last rows of a bank need another way
  IFLT Y, $DE, char_fast ; Patched

; An address for every byte
  PUT char_count, 0
char_next:
  LOAD Y, char_count
char_slow_and:
  LDI X, 0 ; Patched
  LDR Z, Y
  AND Z, X
char_slow_shift:
  NOP ; Patched
  LOAD X, text_row
  ADD Y, X
  LOAD X, char_byte
  ADD Z, X
  CALL draw_address
  PSH Y
  PSH Z
  LOAD Y, char_count
  LOAD X, char_t
  ADD Y, X
  LOAD X, char_s
  LDR M, X
  LDR N, Y
  LDM X
  LOAD Y, text_and
  AND X, Y
  LOAD Y, text_xor
  EOR X, Y
  POP N
  POP M
  STM X
  LOAD X, char_count
  ADI X, 1
  STORE char_count, X
char_slow_end:
  IFLT X, 8, char_next ; Patched
  RTS

; S:T = pixels of the character, M:N = its place
.MAC CHAR_START
  STORE draw_stack, T
  INTERRUPTS_OFF
  LOAD S, char_s
  LOAD T, char_t
  LOAD Y, text_and
  LOAD Z, text_xor
  LOAD X, draw_page
  LOAD N, draw_low
  LDR M, X
.CAM

.MAC CHAR_BYTE offset
  LDI O, offset
  POP X
  AND X, Y
  EOR X, Z
  STM X
.CAM

char_fast:
  CHAR_START
  CHAR_BYTE 0
  CHAR_BYTE 40
  CHAR_BYTE 80
  CHAR_BYTE 120
  CHAR_BYTE 160
  CHAR_BYTE 200
  CHAR_BYTE 240
  ADI M, 1
  CHAR_BYTE 280 - 256
char_done:
  LDI O, 0
  RESTORE_STACK
  RTS

char_fast_colour:
  CHAR_START
  CHAR_BYTE 0
  CHAR_BYTE 1
  CHAR_BYTE 80
  CHAR_BYTE 81
  CHAR_BYTE 160
  CHAR_BYTE 161
  CHAR_BYTE 240
  CHAR_BYTE 241
  ADI M, 1
  CHAR_BYTE 320 - 256
  CHAR_BYTE 321 - 256
  CHAR_BYTE 400 - 256
  CHAR_BYTE 401 - 256
  CHAR_BYTE 480 - 256
  CHAR_BYTE 481 - 256
  ADI M, 1
  CHAR_BYTE 560 - 512
  CHAR_BYTE 561 - 512
  LDI O, 0
  GOTO char_done

; Draws the number Y:Z
draw_number:
  STORE number, Y
  STORE number + 1, Z
  PUT number_place, 0
  STORE number_started, X
@place:
  PUT number_digit, 0
@subtract:
  LOAD X, number_place
  POINT number_places
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0

  ; Y:Z = place, is it larger than the rest?
  LOAD X, number
  POINT @digit
  JLR X, Y
  POINT @same_high
  JER X, Y
  GOTO @fits
@same_high:
  LOAD X, number + 1
  POINT @digit
  JLR X, Z
@fits:
  LOAD X, number + 1
  POINT @no_borrow
  JLR Z, X
  JER Z, X
  ADI Y, 1
@no_borrow:
  SUB X, Z
  STORE number + 1, X
  LOAD X, number
  SUB X, Y
  STORE number, X
  LOAD X, number_digit
  ADI X, 1
  STORE number_digit, X
  STORE number_started, X
  GOTO @subtract

@digit: ; The zeros at the start are left out, except for the last one
  LOAD X, number_started
  IFNZ X, @draw
  LOAD X, number_place
  IFLT X, 8, @next
@draw:
  LOAD X, number_digit
  ADI X, '0'
  CALL draw_char
@next:
  LOAD X, number_place
  ADI X, 2
  STORE number_place, X
  IFLT X, 10, @place
  RTS

number_places:
  WORD 10000
  WORD 1000
  WORD 100
  WORD 10
  WORD 1

;------------------------------------- Data -----------------------------------

; For even and odd rows
fills:
  .DEF $00, $00 ; Black
  .DEF $00, $00 ; Blue
  .DEF $AA, $55 ; Grey
  .DEF $FF, $FF ; White
  .DEF $AA, $55 ; Desktop
  .DEF $FF, $FF ; Bar
fills_colour:
  .DEF $00, $00
  .DEF $55, $55
  .DEF $AA, $AA
  .DEF $FF, $FF
  .DEF $55, $55
  .DEF $AA, $AA

; Paper ^ ink, paper
styles:
  .DEF $FF, $FF ; Normal
  .DEF $FF, $00 ; Inverse
  .DEF $FF, $00 ; Title
  .DEF $FF, $FF ; Bar
styles_colour:
  .DEF $FF, $FF
  .DEF $FF, $00
  .DEF $AA, $55
  .DEF $AA, $AA
