; Calculator - Adds, subtracts, multiplies and divides
;
; A number is 12 decimal digits, one in each byte: 8 before the point and 4 after
; it, then its sign (0 or 1). The processor cannot multiply or divide, so both
; are done with digits, like on paper.

.INC "../Desk08/desk08.asm"

DIGITS  = 12
WHOLE   = 8
SIGN    = DIGITS ; Place of the sign
NUMBER  = DIGITS + 1

COLUMNS    = 4
ROWS       = 5
KEY_WIDTH  = 5
KEY_HEIGHT = 20
WIDE_KEY   = 18 ; =
KEYS_COL   = 1
KEYS_ROW   = 26
SHOWN      = 14 ; Characters on the display

; reg = byte idx at addr
.MAC GET reg, addr, idx
  POINT addr
  LDR O, idx
  LDM reg
  LDI O, 0
.CAM

; byte idx at addr = reg
.MAC SET addr, idx, reg
  POINT addr
  LDR O, idx
  STM reg
  LDI O, 0
.CAM

  APP 0, APP_NO_FILES
  .DEF $1F, $FF, $F8
  .DEF $10, $00, $08
  .DEF $17, $FF, $E8
  .DEF $14, $01, $68
  .DEF $14, $01, $28
  .DEF $17, $FF, $E8
  .DEF $10, $00, $08
  .DEF $17, $77, $68
  .DEF $17, $77, $68
  .DEF $10, $00, $08
  .DEF $17, $77, $68
  .DEF $17, $77, $68
  .DEF $10, $00, $08
  .DEF $17, $77, $68
  .DEF $17, $77, $68
  .DEF $10, $00, $08
  .DEF $17, $F7, $68
  .DEF $17, $F7, $68
  .DEF $10, $00, $08
  .DEF $1F, $FF, $F8
  APP_BEGIN

  CALL clear
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

quit:
  RTS

menu: ; There is only one
  IFEQ Z, 2, quit
  LDI Y, 'C'
  GOTO press

click: ; Column Y, row Z
  IFLT Y, KEYS_COL, loop
  IFLT Z, KEYS_ROW, loop
  SUI Y, KEYS_COL
  SUI Z, KEYS_ROW
  LDI X, 0
@row:
  IFLT Z, KEY_HEIGHT, @column
  SUI Z, KEY_HEIGHT
  ADI X, COLUMNS
  IFLT X, COLUMNS * ROWS, @row
  GOTO loop
@column:
  IFLT Y, KEY_WIDTH, @found
  SUI Y, KEY_WIDTH
  ADI X, 1
  GOTO @column
@found:
  IFLT X, COLUMNS * ROWS, @key
  GOTO loop
@key:
  GET Y, keys, X
  GOTO press

key: ; Y = key
  IFEQ Y, KEY_ESCAPE, @clear
  IFEQ Y, KEY_ENTER, @equals
  IFEQ Y, ',', @point
  IFEQ Y, 'c', @clear
  IFEQ Y, KEY_BACKSPACE, @back
  GOTO press
@clear:
  LDI Y, 'C'
  GOTO press
@equals:
  LDI Y, '='
  GOTO press
@point:
  LDI Y, '.'
  GOTO press
@back:
  LDI Y, CHAR_LEFT

; The key Y of the calculator
press:
  STORE pressed, Y
  LDI X, 0
@find:
  GET Z, keys, X
  POINT @known
  JER Y, Z
  ADI X, 1
  IFLT X, COLUMNS * ROWS, @find
  GOTO loop
@known:
  STORE flashed, X
  INT DRAW_BEGIN
  LOAD X, flashed
  CALL invert_key
  CALL use_key
  CALL show_number
  INT DRAW_END
  LOAD X, ticks
  STORE flash_start, X
@wait: ; The key is inverted for a moment
  LOAD X, ticks
  LOAD Y, flash_start
  SUB X, Y
  IFLT X, 5, @wait
  LOAD X, flashed
  CALL invert_key
  GOTO loop

use_key:
  LOAD Y, pressed
  IFEQ Y, 'C', clear
  LOAD X, error
  IFNZ X, @end ; Only C helps
  IFEQ Y, CHAR_LEFT, back
  IFEQ Y, '.', point
  IFEQ Y, '%', percent
  IFEQ Y, '=', equals
  IFLT Y, '0', operator
  IFLT Y, '9' + 1, digit
@end:
  RTS

clear:
  LDI X, 0
  STORE error, X
  STORE pending, X
  STORE places, X
  PUT fresh, 1
  TEXT entry
  CALL set_zero
  TEXT total

; The number at Y:Z = 0
set_zero:
  LDI X, 0
@next:
  PSH X
  LDR M, Y
  LDR N, Z
  LDR O, X
  LDI X, 0
  STM X
  LDI O, 0
  POP X
  ADI X, 1
  IFLT X, NUMBER, @next
  RTS

;------------------------------------ Typing ----------------------------------

; places = 0: before the point, or 1 + the number of digits after it

; The first key of a new number
start_entry:
  LOAD X, fresh
  IFEQ X, 0, @end
  LDI X, 0
  STORE fresh, X
  STORE places, X
  TEXT entry
  CALL set_zero
@end:
  RTS

digit:
  CALL start_entry
  LOAD Y, pressed
  SUI Y, '0'
  LOAD X, places
  IFNZ X, @after
  LOAD X, entry
  IFNZ X, @end ; It is full
  LDI Z, 0
@move:
  LDR X, Z
  ADI X, 1
  GET X, entry, X
  SET entry, Z, X
  ADI Z, 1
  IFLT Z, WHOLE - 1, @move
  STORE entry + WHOLE - 1, Y
  RTS
@after:
  IFEQ X, DIGITS - WHOLE + 1, @end
  ADI X, WHOLE - 1
  SET entry, X, Y
  LOAD X, places
  ADI X, 1
  STORE places, X
@end:
  RTS

point:
  CALL start_entry
  LOAD X, places
  IFNZ X, @end
  PUT places, 1
@end:
  RTS

; Takes back the last digit
back:
  LOAD X, fresh
  IFNZ X, @end ; A result cannot be changed
  LOAD X, places
  IFEQ X, 0, @whole
  SUI X, 1
  STORE places, X
  IFEQ X, 0, @end
  ADI X, WHOLE - 1
  LDI Y, 0
  SET entry, X, Y
@end:
  RTS
@whole:
  LDI Z, WHOLE - 1
@move:
  LDR X, Z
  SUI X, 1
  GET X, entry, X
  SET entry, Z, X
  SUI Z, 1
  IFNZ Z, @move
  PUT entry, 0
  RTS

;---------------------------------- Operators ---------------------------------

operator: ; pressed = + - * /
  LOAD X, fresh
  LOAD Y, pending
  IFEQ X, 0, @calculate
  IFNZ Y, @store ; Another one instead of the last
@calculate:
  CALL calculate
@store:
  LOAD X, pressed
  STORE pending, X
  RTS

equals:
  CALL calculate
  PUT pending, 0
  RTS

; entry / 100, so 200 * 5 % = 10
percent:
  LDI Z, DIGITS - 1
@move:
  LDR X, Z
  SUI X, 2
  GET X, entry, X
  SET entry, Z, X
  SUI Z, 1
  IFLT Z, 2, @moved
  GOTO @move
@moved:
  LDI X, 0
  STORE entry, X
  STORE entry + 1, X
  PUT fresh, 0
  PUT places, DIGITS - WHOLE + 1
  RTS

; entry and total = total (pending) entry
calculate:
  LOAD X, pending
  IFEQ X, 0, @copy
  IFEQ X, '+', @add
  IFEQ X, '-', @subtract
  IFEQ X, '*', @multiply
  CALL divide
  GOTO @done
@multiply:
  CALL multiply
  GOTO @done
@subtract: ; The sign is changed
  LOAD X, entry + SIGN
  LDI Y, 1
  EOR X, Y
  STORE entry + SIGN, X
@add:
  CALL add
@done:
  LDI Z, 0
@result:
  GET X, total, Z
  SET entry, Z, X
  ADI Z, 1
  IFLT Z, NUMBER, @result
  GOTO @end
@copy:
  LDI Z, 0
@first:
  GET X, entry, Z
  SET total, Z, X
  ADI Z, 1
  IFLT Z, NUMBER, @first
@end:
  PUT fresh, 1
  PUT places, 0
  RTS

;--------------------------------- Arithmetic ---------------------------------

; total += entry
add:
  LOAD X, total + SIGN
  LOAD Y, entry + SIGN
  EOR X, Y
  IFNZ X, @different
  LDI Z, DIGITS - 1
  LDI X, 0
@digit:
  STORE carry, X
  GET X, total, Z
  GET Y, entry, Z
  ADD X, Y
  LOAD Y, carry
  ADD X, Y
  LDI Y, 0
  IFLT X, 10, @store
  SUI X, 10
  LDI Y, 1
@store:
  SET total, Z, X
  LDR X, Y
  IFEQ Z, 0, @last
  SUI Z, 1
  GOTO @digit
@last:
  STORE error, X
  RTS

@different: ; The smaller one is subtracted from the other
  LDI Z, 0
@compare:
  GET X, total, Z
  GET Y, entry, Z
  POINT @entry_bigger
  JLR X, Y
  POINT @total_bigger
  JLR Y, X
  ADI Z, 1
  IFLT Z, DIGITS, @compare
  TEXT total ; They are the same
  GOTO set_zero
@total_bigger:
  LDI Z, DIGITS - 1
  LDI X, 0
@minus:
  STORE carry, X
  GET X, total, Z
  GET Y, entry, Z
  CALL borrow
  SET total, Z, X
  LOAD X, carry
  IFEQ Z, 0, @end
  SUI Z, 1
  GOTO @minus
@entry_bigger:
  LOAD X, entry + SIGN
  STORE total + SIGN, X
  LDI Z, DIGITS - 1
  LDI X, 0
@reverse:
  STORE carry, X
  GET X, entry, Z
  GET Y, total, Z
  CALL borrow
  SET total, Z, X
  LOAD X, carry
  IFEQ Z, 0, @end
  SUI Z, 1
  GOTO @reverse
@end:
  RTS

; X = X - Y - carry, carry is 1 if it was less than 0. Z stays.
borrow:
  PSH Z
  LOAD Z, carry
  ADD Y, Z
  LDI Z, 0
  POINT @less
  JLR X, Y
@subtract:
  STORE carry, Z
  POP Z
  SUB X, Y
  RTS
@less:
  ADI X, 10
  LDI Z, 1
  GOTO @subtract

; The sign of a product or a quotient
new_sign:
  LOAD X, total + SIGN
  LOAD Y, entry + SIGN
  EOR X, Y
  STORE total + SIGN, X
  RTS

clear_long:
  LDI X, 0
  LDI Z, 0
@next:
  SET long, Z, X
  ADI Z, 1
  IFLT Z, LONG, @next
  RTS

; total *= entry. The result in long has 8 digits after the point.
LONG = DIGITS * 2
multiply:
  CALL new_sign
  CALL clear_long
  LDI X, 0
@digit: ; Of total, entry is added that many times
  STORE outer, X
  GET X, total, X
@times:
  STORE times, X
  IFEQ X, 0, @next
  LDI Z, DIGITS - 1
  LDI X, 0
@add:
  STORE carry, X
  GET X, entry, Z
  LOAD Y, carry
  ADD X, Y
  STORE place, Z
  LOAD Y, outer
  ADD Z, Y
  ADI Z, 1
  GET Y, long, Z
  ADD X, Y
  LDI Y, 0
  IFLT X, 10, @store
  SUI X, 10
  LDI Y, 1
@store:
  SET long, Z, X
  LDR X, Y
  LOAD Z, place
  IFEQ Z, 0, @carry
  SUI Z, 1
  GOTO @add
@carry: ; Before the first digit
  LOAD Z, outer
@more:
  IFEQ X, 0, @added
  GET X, long, Z
  ADI X, 1
  LDI Y, 0
  IFLT X, 10, @more_store
  SUI X, 10
  LDI Y, 1
@more_store:
  SET long, Z, X
  LDR X, Y
  SUI Z, 1
  GOTO @more
@added:
  LOAD X, times
  SUI X, 1
  GOTO @times
@next:
  LOAD X, outer
  ADI X, 1
  IFLT X, DIGITS, @digit
  LDI Z, LONG - DIGITS - 4 ; 4 digits are too many at the end

; total = the 12 digits from place Z of long, rounded. The ones before them have
; to be 0.
take_result:
  STORE outer, Z
@zero:
  SUI Z, 1
  GET X, long, Z
  IFNZ X, too_big
  IFNZ Z, @zero
  LDI Y, 0
@copy:
  LOAD Z, outer
  ADD Z, Y
  GET X, long, Z
  SET total, Y, X
  ADI Y, 1
  IFLT Y, DIGITS, @copy
  ADI Z, 1
  GET X, long, Z
  IFLT X, 5, no_minus_zero
  LDI Z, DIGITS - 1
@round:
  GET X, total, Z
  ADI X, 1
  IFLT X, 10, @last
  LDI X, 0
  SET total, Z, X
  IFEQ Z, 0, too_big
  SUI Z, 1
  GOTO @round
@last:
  SET total, Z, X

no_minus_zero:
  LDI Z, 0
@next:
  GET X, total, Z
  IFNZ X, @end
  ADI Z, 1
  IFLT Z, DIGITS, @next
  PUT total + SIGN, 0
@end:
  RTS

too_big:
  PUT error, 1
  RTS

; total /= entry: 4 more digits after the point, and one for rounding
QUOTIENT = DIGITS + 5
divide:
  CALL new_sign
  CALL clear_long
  LDI Z, 0
@zero:
  GET X, entry, Z
  IFNZ X, @possible
  ADI Z, 1
  IFLT Z, DIGITS, @zero
  GOTO too_big
@possible:
  LDI Z, 0
  LDI X, 0
@clear:
  SET rest, Z, X
  ADI Z, 1
  IFLT Z, NUMBER, @clear
  LDI X, 0
@digit: ; rest = rest * 10 + the next digit
  STORE outer, X
  LDI Z, 0
@move:
  LDR X, Z
  ADI X, 1
  GET X, rest, X
  SET rest, Z, X
  ADI Z, 1
  IFLT Z, DIGITS, @move
  LOAD Y, outer
  LDI X, 0
  IFLT Y, DIGITS, @inside
  GOTO @last
@inside:
  GET X, total, Y
@last:
  STORE rest + DIGITS, X
  PUT times, 0

@again: ; How many times is entry in it?
  LOAD X, rest
  IFNZ X, @fits
  LDI Z, 0
@compare:
  LDR X, Z
  ADI X, 1
  GET X, rest, X
  GET Y, entry, Z
  POINT @smaller
  JLR X, Y
  POINT @fits
  JLR Y, X
  ADI Z, 1
  IFLT Z, DIGITS, @compare
@fits:
  LDI Z, DIGITS - 1
  LDI X, 0
@minus:
  STORE carry, X
  LDR X, Z
  ADI X, 1
  GET X, rest, X
  GET Y, entry, Z
  CALL borrow
  STORE place, Z
  ADI Z, 1
  SET rest, Z, X
  LOAD Z, place
  LOAD X, carry
  IFEQ Z, 0, @borrowed
  SUI Z, 1
  GOTO @minus
@borrowed:
  LOAD Y, rest
  SUB Y, X
  STORE rest, Y
  LOAD X, times
  ADI X, 1
  STORE times, X
  GOTO @again
@smaller:
  LOAD X, outer
  LOAD Y, times
  SET long, X, Y
  ADI X, 1
  IFLT X, QUOTIENT, @digit
  LDI Z, QUOTIENT - DIGITS - 1
  GOTO take_result

;----------------------------------- Drawing ----------------------------------

draw:
  BOX 1, 5, 20, 16
  LDI X, FILL_BLACK
  INT DRAW_FRAME
  CALL show_number
  LDI X, 0
@next:
  STORE drawn, X
  CALL key_box
  INT DRAW_FRAME
  LOAD X, drawn
  CALL key_box
  LOAD X, box_col
  ADI X, 2
  LOAD Y, box_row
  ADI Y, 5
  INT SET_CURSOR
  LOAD X, drawn
  GET X, keys, X
  INT DRAW_CHAR
  LOAD X, drawn
  ADI X, 1
  IFLT X, WIDE_KEY + 1, @next
  RTS

; Sets the box to key X, without the space after it
key_box:
  LDI Y, KEY_WIDTH
  IFLT X, WIDE_KEY, @width
  LDI Y, KEY_WIDTH * 2
@width:
  STORE box_w, Y
  LDI Y, KEYS_ROW
@row:
  IFLT X, COLUMNS, @column
  SUI X, COLUMNS
  ADI Y, KEY_HEIGHT
  GOTO @row
@column:
  STORE box_row, Y
  LDR Y, X
  SHL X
  SHL X
  ADD X, Y ; * KEY_WIDTH
  ADI X, KEYS_COL
  STORE box_col, X
  PUT box_h, KEY_HEIGHT - 2
  RTS

invert_key:
  CALL key_box
  INT DRAW_INVERT
  RTS

; Draws the entry on the display, on the right side
show_number:
  LDI Z, 0
  LDI X, ' '
@clear:
  SET shown, Z, X
  ADI Z, 1
  IFLT Z, SHOWN, @clear
  LOAD X, error
  IFNZ X, @error

  ; Without the zeros that are not needed: the first and the last digit
  LDI Z, 0
@first:
  IFEQ Z, WHOLE - 1, @first_found
  GET X, entry, Z
  IFNZ X, @first_found
  ADI Z, 1
  GOTO @first
@first_found:
  STORE first, Z
  LDI Z, DIGITS - 1
  LOAD X, fresh
  IFNZ X, @last
  LOAD Z, places ; While the number is typed, as it was typed
  ADI Z, WHOLE - 2
  IFLT Z, WHOLE, @typed
  GOTO @last_found
@typed:
  LDI Z, WHOLE - 1
  GOTO @last_found
@last:
  IFLT Z, WHOLE, @last_found
  GET X, entry, Z
  IFNZ X, @last_found
  SUI Z, 1
  GOTO @last
@last_found:

  ; From the right
  LDI Y, SHOWN - 1
  LOAD X, fresh
  IFNZ X, @digit
  LOAD X, places
  IFEQ X, 1, @only_point
  GOTO @digit
@only_point:
  LDI X, '.' ; It was typed, but there is nothing after it yet
  SET shown, Y, X
  SUI Y, 1
@digit:
  GET X, entry, Z
  ADI X, '0'
  SET shown, Y, X
  SUI Y, 1
  IFEQ Z, WHOLE, @point
@after_point:
  LOAD X, first
  POINT @sign
  JER X, Z
  SUI Z, 1
  GOTO @digit
@point:
  LDI X, '.'
  SET shown, Y, X
  SUI Y, 1
  GOTO @after_point
@sign:
  LOAD X, entry + SIGN
  IFEQ X, 0, @print
  LDI X, '-'
  SET shown, Y, X
@print:
  LDI X, 2
  LDI Y, 9
  INT SET_CURSOR
  LOAD X, pending
  IFNZ X, @operator
  LDI X, ' '
@operator:
  INT DRAW_CHAR
  LDI X, 6
  LDI Y, 9
  INT SET_CURSOR
  TEXT shown
  INT DRAW_TEXT
  RTS
@error:
  LDI Z, 0
@letter:
  GET X, text_error, Z
  SET shown, Z, X
  ADI Z, 1
  IFLT Z, SHOWN, @letter
  GOTO @print

;------------------------------------ Texts -----------------------------------

keys:
  .DEF "C", CHAR_LEFT, "%/"
  .DEF "789*"
  .DEF "456-"
  .DEF "123+"
  .DEF "0.==" ; One wide key

text_error: .DEF "Not possible  "

menus:
  .DEF "Calculator", 0, "Clear", 0, "-", 0, "Quit", 0, 0
  .DEF 0

window:
  WINDOW 9, 26, 22, 142, FLAG_CLOSE, title, draw, 0

title: .DEF "Calculator", 0

;------------------------------------ Data ------------------------------------

shown: .RES SHOWN
  .DEF 0 ; Its end
entry: .RES NUMBER ; On the display
total: .RES NUMBER ; The first operand, then the result
rest:  .RES NUMBER
long:  .RES LONG + 1

pending:     .RES 1 ; Operator, or 0
fresh:       .RES 1 ; 1: the next digit starts a new number
places:      .RES 1
error:       .RES 1
pressed:     .RES 1
flashed:     .RES 1
flash_start: .RES 1
carry:       .RES 1
outer:       .RES 1
times:       .RES 1
place:       .RES 1
first:       .RES 1
drawn:       .RES 1
