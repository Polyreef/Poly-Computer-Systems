; The formulas of Sheet
;
;   =A1+B2*(3-C3)/2    + - * / ( ) and references, $A$1 does not change if the
;                      cell is copied
;   =A1>=B1            < > = <= >= <>, the result is 1 or 0
;   =SUM(A1:B9, C3)    SUM AVERAGE MIN MAX COUNT: any number of ranges and values
;   =IF(A1>5, 1, 2)    ABS(x) INT(x) ROUND(x, digits)

ERROR_SYNTAX = 1
ERROR_BIG    = 2
ERROR_DIVIDE = 3
ERROR_LOOP   = 4
NOT_READY    = $FF ; It needs a cell that is not calculated yet

NUMBERS = 8 ; Partial results at the same time

; Calculates every formula. They can need each other in any order, so there are
; more rounds, until there is one that does not help: those that are left need
; themselves. If a value changes, cell_changed is called.
calculate:
  LDI X, 0
  STORE formulas, X
  CALL walk_start
@clear:
  CALL walk_next
  IFEQ X, 0, @round
  LOAD X, cell + CELL_KIND
  LDI Y, KIND_FORMULA
  AND X, Y
  IFEQ X, 0, @clear
  STORE cell + CELL_KIND, X
  CALL store_value
  PUT formulas, 1
  GOTO @clear

@round:
  LOAD X, formulas
  IFEQ X, 0, @end
  LDI X, 0
  STORE formulas, X
  STORE progress, X
  CALL walk_start
@next:
  CALL walk_next
  IFEQ X, 0, @round_end
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_FORMULA, @formula
  GOTO @next
@formula:
  COPY2 owner, record
  CALL load_record
  CALL cell_to_formula
  CALL evaluate
  IFEQ X, NOT_READY, @later
  STORE progress, S ; Anything but 0
  CALL @result
  GOTO @next
@later:
  PUT formulas, 1
  GOTO @next
@round_end:
  LOAD X, progress
  IFNZ X, @round

  CALL walk_start ; Only circular ones are left
@circular:
  CALL walk_next
  IFEQ X, 0, @end
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_FORMULA, @loop
  GOTO @circular
@loop:
  COPY2 owner, record
  LDI X, ERROR_LOOP
  CALL @result
  GOTO @circular
@end:
  RTS

@result: ; X = error, total = value
  STORE new_error, X
  IFEQ X, 0, @value
  TEXT total
  CALL set_zero
@value:
  COPY2 record, owner
  LDI X, CELL_TEXT
  CALL load_part
  CALL unpack ; The old one
  LOAD X, cell + CELL_ERROR
  LOAD Y, new_error
  EOR X, Y
  STORE cell + CELL_ERROR, Y
  LDI Z, 0
@compare:
  PSH X
  GET X, total, Z
  GET Y, entry, Z
  EOR Y, X
  POP X
  IOR X, Y
  ADI Z, 1
  IFLT Z, NUMBER, @compare
  PSH X
  CALL pack
  PUT cell + CELL_KIND, KIND_FORMULA + READY
  CALL store_value
  POP X
  IFNZ X, cell_changed
  RTS

; formula = the text of cell
cell_to_formula:
  LDI Z, 0
@next:
  GET X, cell + CELL_TEXT, Z
  SET formula, Z, X
  ADI Z, 1
  IFNZ X, @next
  RTS

; Calculates the text in formula. X = error, total = the result if it is 0
evaluate:
  STORE stack_s, S
  STORE stack_t, T
  LDI X, 0
  STORE numbers_used, X
  STORE error, X
  PUT at, 1
  CALL comparison
  CALL peek
  IFNZ X, bad_formula
  LOAD X, error
  IFEQ X, 0, @end
  LDI X, ERROR_BIG
@end:
  RTS

bad_formula:
  LDI X, ERROR_SYNTAX

; Returns from evaluate with the error X
fail:
  LOAD S, stack_s
  LOAD T, stack_t
  RTS

; X = next character that is not a space
peek:
  LOAD Y, at
  GET X, formula, Y
  IFEQ X, ' ', @space
  RTS
@space:
  INC at
  GOTO peek

next_char:
  INC at
  RTS

; The next character must be X
expect:
  PSH X
  CALL peek
  POP Y
  IFEQ X, ';', @comma
@compare:
  EOR X, Y
  IFNZ X, bad_formula
  GOTO next_char
@comma:
  LDI X, ','
  GOTO @compare

; total = a sum, or 1 or 0 if it is compared with another one
comparison:
  CALL sum
  CALL peek
  LDI Z, 1 ; Bit 0: less, 1: the same, 2: more
  IFEQ X, '<', @operator
  LDI Z, 2
  IFEQ X, '=', @operator
  LDI Z, 4
  IFEQ X, '>', @operator
  RTS
@operator:
  STORE operator, Z
  CALL next_char
  CALL peek
  LDI Z, 2
  IFEQ X, '=', @second
  LDI Z, 4
  IFEQ X, '>', @second
  GOTO @right
@second:
  LOAD X, operator
  IOR X, Z
  STORE operator, X
  CALL next_char
@right:
  LOAD X, operator
  PSH X
  CALL push_total
  CALL sum
  CALL total_to_entry
  CALL pop_total
  CALL compare_numbers
  POP Y
  AND X, Y
  PSH X
  TEXT total
  CALL set_zero
  POP X
  IFEQ X, 0, @end
  PUT total + WHOLE - 1, 1
@end:
  RTS

sum:
  CALL product
@next:
  CALL peek
  IFEQ X, '+', @add
  IFEQ X, '-', @add
  RTS
@add:
  PSH X
  CALL next_char
  CALL push_total
  CALL product
  CALL total_to_entry
  CALL pop_total
  POP X
  IFEQ X, '+', @plus
  LOAD X, entry + SIGN
  LDI Y, 1
  EOR X, Y
  STORE entry + SIGN, X
@plus:
  CALL add_entry
  GOTO @next

add_entry:
  LOAD X, error ; add would clear it
  IFNZ X, too_big_to_add
  CALL add
  GOTO no_minus_zero

too_big_to_add:
  LDI X, ERROR_BIG
  GOTO fail

product:
  CALL factor
@next:
  CALL peek
  IFEQ X, '*', @multiply
  IFEQ X, '/', @multiply
  RTS
@multiply:
  PSH X
  CALL next_char
  CALL push_total
  CALL factor
  CALL total_to_entry
  CALL pop_total
  POP X
  IFEQ X, '/', @divide
  CALL multiply
  GOTO @next
@divide:
  CALL divide_entry
  GOTO @next

divide_entry:
  LDI Z, 0
@zero:
  GET X, entry, Z
  IFNZ X, divide
  ADI Z, 1
  IFLT Z, DIGITS, @zero
  LDI X, ERROR_DIVIDE
  GOTO fail

factor:
  CALL peek
  IFEQ X, '-', @minus
  IFEQ X, '(', @parentheses
  IFEQ X, '.', @number
  IFLT X, '0', @other
  IFLT X, '9' + 1, @number
@other:
  CALL read_reference
  IFEQ X, 0, function
  COPY at_row, ref_row
  COPY at_col, ref_col
  CALL cell_value
  GOTO entry_to_total
@number:
  CALL scan_number
  IFEQ X, 0, bad_formula
  RTS
@minus:
  CALL next_char
  CALL factor
  LOAD X, total + SIGN
  LDI Y, 1
  EOR X, Y
  STORE total + SIGN, X
  GOTO no_minus_zero
@parentheses:
  CALL next_char
  CALL comparison
  LDI X, ')'
  GOTO expect

; entry = value of the cell at_row, at_col. X is 0 if it is not a number.
cell_value:
  CALL load_value
  IFEQ X, 0, @zero
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_TEXT, @zero
  IFEQ X, KIND_FORMULA, @not_ready
  LOAD X, cell + CELL_ERROR
  IFNZ X, fail
  CALL unpack
  LDI X, 1
  RTS
@zero:
  TEXT entry
  CALL set_zero
  LDI X, 0
  RTS
@not_ready:
  LDI X, NOT_READY
  GOTO fail

; A reference at at: ref_row, ref_col, ref_fixed (bit 0: $ before the column, 1:
; before the row), and at moves after it. X is 0 if it is something else.
read_reference:
  LOAD X, at
  PSH X
  PUT ref_fixed, 0
  CALL @dollar
  IFEQ X, 0, @letter
  INC ref_fixed
@letter:
  CALL capital
  IFLT X, 'A', @no
  IFLT X, 'Z' + 1, @column
  GOTO @no
@column:
  SUI X, 'A'
  STORE ref_col, X
  CALL next_char
  CALL @dollar
  IFEQ X, 0, @row
  LOAD X, ref_fixed
  ADI X, 2
  STORE ref_fixed, X
@row:
  LDI Z, 0
@digit: ; Z = row
  LOAD Y, at
  GET X, formula, Y
  IFLT X, '0', @end
  IFLT X, '9' + 1, @is_digit
@end:
  IFEQ Z, 0, @no
  IFLT Z, ROWS + 1, @yes
@no:
  POP X
  STORE at, X
  LDI X, 0
  RTS
@is_digit:
  SUI X, '0'
  IFLT Z, 26, @times
  GOTO @no
@times:
  SHL Z ; * 10
  LDR Y, Z
  SHL Z
  SHL Z
  ADD Z, Y
  ADD Z, X
  CALL next_char
  GOTO @digit
@yes:
  SUI Z, 1
  STORE ref_row, Z
  POP X
  LDI X, 1
  RTS
@dollar: ; X is not 0 if there was one
  LOAD Y, at
  GET X, formula, Y
  IFEQ X, '$', @skip
  LDI X, 0
  RTS
@skip:
  CALL next_char
  LDI X, 1
  RTS

; X = the character at at, as a capital
capital:
  LOAD Y, at
  GET X, formula, Y
  IFLT X, 'a', @end
  IFLT X, 'z' + 1, @small
@end:
  RTS
@small:
  SUI X, 'a' - 'A'
  RTS

;---------------------------------- Functions ---------------------------------

FUNCTION_SUM     = 0
FUNCTION_AVERAGE = 1
FUNCTION_MIN     = 2
FUNCTION_MAX     = 3
FUNCTION_COUNT   = 4
FUNCTION_ABS     = 5
FUNCTION_INT     = 6
FUNCTION_ROUND   = 7
FUNCTION_IF      = 8

function_names:
  .DEF "SUM", 0, "AVERAGE", 0, "MIN", 0, "MAX", 0, "COUNT", 0
  .DEF "ABS", 0, "INT", 0, "ROUND", 0, "IF", 0, 0

function:
  LOAD X, at
  STORE function_start, X
  LDI Z, 0 ; Place in the names
  STORE function_kind, Z
@name:
  GET X, function_names, Z
  IFEQ X, 0, bad_formula
@letter:
  GET X, function_names, Z
  IFEQ X, 0, @name_end
  STORE digit, X
  CALL capital
  LOAD Y, digit
  EOR X, Y
  IFNZ X, @different
  CALL next_char
  ADI Z, 1
  GOTO @letter
@different: ; The next name
  GET X, function_names, Z
  ADI Z, 1
  IFNZ X, @different
@next_name:
  COPY at, function_start
  INC function_kind
  GOTO @name
@name_end:
  ADI Z, 1
  LOAD Y, at
  GET X, formula, Y
  IFEQ X, '(', @found
  GOTO @next_name
@found:
  CALL next_char
  LOAD X, function_kind
  IFLT X, FUNCTION_ABS, many_values
  IFEQ X, FUNCTION_IF, @if
  PSH X
  CALL comparison
  POP X
  IFEQ X, FUNCTION_ABS, @abs
  IFEQ X, FUNCTION_INT, @int
  CALL push_total
  LDI X, ','
  CALL expect
  CALL comparison
  LOAD X, total + WHOLE - 1
  PSH X
  CALL pop_total
  POP X
  CALL round_to
  GOTO @end
@abs:
  PUT total + SIGN, 0
  GOTO @end
@int:
  LDI Z, WHOLE
  LDI X, 0
@clear:
  SET total, Z, X
  ADI Z, 1
  IFLT Z, DIGITS, @clear
  CALL no_minus_zero
@end:
  LDI X, ')'
  GOTO expect

@if: ; Only one of the two values is calculated, so the other can be an error
  CALL comparison
  LDI X, ','
  CALL expect
  LDI Z, 0
@zero:
  GET X, total, Z
  IFNZ X, @true
  ADI Z, 1
  IFLT Z, DIGITS, @zero
  CALL skip_value
  LDI X, ','
  CALL expect
  CALL comparison
  GOTO @end
@true:
  CALL comparison
  LDI X, ','
  CALL expect
  CALL skip_value
  GOTO @end

; Moves to the next , or )
skip_value:
  LDI Z, 0 ; Parentheses
@next:
  CALL peek
  IFEQ X, 0, bad_formula
  IFEQ X, '(', @open
  IFEQ X, ')', @close
  IFNZ Z, @skip
  IFEQ X, ',', @end
  IFEQ X, ';', @end
@skip:
  CALL next_char
  GOTO @next
@open:
  ADI Z, 1
  GOTO @skip
@close:
  IFEQ Z, 0, @end
  SUI Z, 1
  GOTO @skip
@end:
  RTS

; SUM, AVERAGE, MIN, MAX and COUNT. The result so far is in total.
many_values:
  LDI X, 0
  STORE count, X
  STORE count + 1, X
  TEXT total
  CALL set_zero
@value:
  CALL peek
  LOAD X, at
  PSH X
  CALL read_reference
  IFEQ X, 0, @single
  CALL peek
  IFEQ X, ':', @range
@single:
  POP X
  STORE at, X
  LOAD X, function_kind
  PSH X
  LOADW count
  PSH Y
  PSH Z
  CALL push_total
  CALL comparison
  CALL total_to_entry
  CALL pop_total
  POP Z
  POP Y
  STOREW count
  POP X
  STORE function_kind, X
  CALL @take
@next:
  CALL peek
  CALL next_char
  IFEQ X, 0, bad_formula
  LOAD Y, at
  SUI Y, 1
  GET X, formula, Y
  IFEQ X, ',', @value
  IFEQ X, ';', @value
  IFEQ X, ')', @end
  GOTO bad_formula

@range:
  POP X
  CALL next_char
  COPY range_row, ref_row
  COPY range_col, ref_col
  CALL peek
  CALL read_reference
  IFEQ X, 0, bad_formula
  LOAD X, range_row
  LOAD Y, ref_row
  IFLESS X, Y, @rows
  STORE range_row, Y
  STORE ref_row, X
@rows:
  LOAD X, range_col
  LOAD Y, ref_col
  IFLESS X, Y, @columns
  STORE range_col, Y
  STORE ref_col, X
@columns:
  COPY at_row, range_row
@row:
  COPY at_col, range_col
@cell:
  CALL cell_value
  IFEQ X, 0, @empty
  CALL @take
@empty:
  LOAD X, at_col
  LOAD Y, ref_col
  ADI X, 1
  STORE at_col, X
  SUI X, 1
  IFLESS X, Y, @cell
  LOAD X, at_row
  LOAD Y, ref_row
  ADI X, 1
  STORE at_row, X
  SUI X, 1
  IFLESS X, Y, @row
  GOTO @next

@take: ; entry is the next value
  INC2 count
  LOAD X, function_kind
  IFLT X, FUNCTION_MIN, add_entry
  IFEQ X, FUNCTION_COUNT, @end_take
  LOADW count
  IFNZ Y, @compare
  IFEQ Z, 1, entry_to_total
@compare:
  CALL compare_numbers
  LOAD Y, function_kind
  IFEQ Y, FUNCTION_MAX, @max
  IFEQ X, 4, entry_to_total
@end_take:
  RTS
@max:
  IFEQ X, 1, entry_to_total
  RTS

@end:
  LOAD X, function_kind
  IFEQ X, FUNCTION_COUNT, @count
  IFEQ X, FUNCTION_AVERAGE, @average
  RTS
@count:
  CALL count_to_entry
  GOTO entry_to_total
@average:
  CALL count_to_entry
  GOTO divide_entry

; entry = count, 9999 at most
count_to_entry:
  TEXT entry
  CALL set_zero
  LDI X, 0
@next: ; X = digit
  STORE part, X
  SHL X
  GET Y, @powers, X
  ADI X, 1
  GET Z, @powers, X
  STOREW power
@subtract:
  LOADW count
  IFLESS2 power, @smaller
  LOAD X, power
  SUB Y, X
  LOAD X, power + 1
  CALL sub2
  STOREW count
  LOAD Z, part
  GET X, entry + WHOLE - 4, Z
  ADI X, 1
  SET entry + WHOLE - 4, Z, X
  GOTO @subtract
@smaller:
  LOAD X, part
  ADI X, 1
  IFLT X, 4, @next
  RTS
@powers:
  .DEF 1000 >> 8, 1000 & $FF, 0, 100, 0, 10, 0, 1

; Rounds total to X digits after the point
round_to:
  IFLT X, DIGITS - WHOLE, @round
  RTS
@round:
  ADI X, WHOLE
  LDR Z, X
  STORE place, X
  GET X, total, Z
  PSH X
  LDI X, 0
@clear:
  SET total, Z, X
  ADI Z, 1
  IFLT Z, DIGITS, @clear
  POP X
  IFLT X, 5, no_minus_zero
  LOAD Z, place
@more:
  IFEQ Z, 0, too_big
  SUI Z, 1
  GET X, total, Z
  ADI X, 1
  IFLT X, 10, @last
  LDI X, 0
  SET total, Z, X
  GOTO @more
@last:
  SET total, Z, X
  RTS

; X = 1 if total < entry, 2 if they are the same, 4 if total > entry
compare_numbers:
  LOAD X, total + SIGN
  LOAD Y, entry + SIGN
  IFLESS X, Y, @more
  IFLESS Y, X, @less
  LDI Z, 0
@next:
  PSH X ; The sign of both
  GET X, total, Z
  GET Y, entry, Z
  IFLESS X, Y, @smaller
  IFLESS Y, X, @bigger
  POP X
  ADI Z, 1
  IFLT Z, DIGITS, @next
  LDI X, 2
  RTS
@smaller:
  POP X
  IFNZ X, @more
@less:
  LDI X, 1
  RTS
@bigger:
  POP X
  IFNZ X, @less
@more:
  LDI X, 4
  RTS

;------------------------------- Partial results ------------------------------

push_total:
  LOAD Z, numbers_used
  IFEQ Z, NUMBERS * NUMBER, bad_formula
  LDI Y, 0
@next:
  GET X, total, Y
  SET numbers, Z, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, NUMBER, @next
  STORE numbers_used, Z
  RTS

pop_total:
  LOAD Z, numbers_used
  SUI Z, NUMBER
  STORE numbers_used, Z
  LDI Y, 0
@next:
  GET X, numbers, Z
  SET total, Y, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, NUMBER, @next
  RTS

total_to_entry:
  LDI Z, 0
@next:
  GET X, total, Z
  SET entry, Z, X
  ADI Z, 1
  IFLT Z, NUMBER, @next
  RTS

entry_to_total:
  LDI Z, 0
@next:
  GET X, entry, Z
  SET total, Z, X
  ADI Z, 1
  IFLT Z, NUMBER, @next
  RTS
