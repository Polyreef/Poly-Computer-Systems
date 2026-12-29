; Decimal numbers for the Calculator and Sheet
;
; A number is 12 decimal digits, one in each byte: 8 before the point and 4 after
; it, then its sign (0 or 1). The processor cannot multiply or divide, so both
; are done with digits, like on paper.
;
; The results are in total: add, multiply and divide use total and entry. error
; is 1 if the result is not possible, it is never cleared here.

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

entry: .RES NUMBER ; The second operand
total: .RES NUMBER ; The first operand, then the result
rest:  .RES NUMBER
long:  .RES LONG + 1

error: .RES 1
carry: .RES 1
outer: .RES 1
times: .RES 1
place: .RES 1
