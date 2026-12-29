; The cells of Sheet, in the document memory (store.asm)
;
;   0       Index: 2 bytes for each cell of 250 rows and 26 columns: the address of
;           its record, or 0 if it is empty
;   HEAP    The records, one after the other
;
; Record: size, row, column, kind, error, 6 bytes: 12 digits of the value, sign,
; then the text as it was typed. A deleted record has row DEAD.

ROWS    = 250
COLUMNS = 26
HEAP    = $3300

CELL_SIZE  = 0
CELL_ROW   = 1
CELL_COL   = 2
CELL_KIND  = 3 ; A formula has READY too if its value is calculated
CELL_ERROR = 4
CELL_VALUE = 5
CELL_SIGN  = 11
CELL_TEXT  = 12

KIND_TEXT    = 0
KIND_NUMBER  = 1
KIND_FORMULA = 2
READY        = $80
DEAD         = $FF

TEXT_MAX = 60 ; Letters in a cell

; All cells are empty
cells_start:
  LDI Y, 0
  LDI Z, 0
@next:
  LDI X, 0
  CALL store_put
  IFLT Y, HEAP >> 8, @next
  STOREW heap_end
  RTS

; Y:Z = place of the cell at_row, at_col in the index: row * 52 + column * 2
index_at:
  LDI Y, 0
  LOAD Z, at_row
  CALL double
  LOAD X, at_row
  CALL add2
  CALL double
  CALL double
  LOAD X, at_row
  CALL add2
  CALL double
  CALL double
  LOAD X, at_col
  SHL X
  GOTO add2

; Y:Z *= 2
double:
  SHL Y
  IFLT Z, $80, @low
  ADI Y, 1
@low:
  SHL Z
  RTS

; record = the record of the cell at_row, at_col, X is 0 if it is empty
find_cell:
  CALL index_at
  CALL store_next
  PSH X
  CALL store_read
  LDR Z, X
  POP Y
  STOREW record
  LDR X, Y
  RTS

; Copies the record of the cell to cell, X is 0 if it is empty
load_cell:
  CALL find_cell
  IFNZ X, load_record
  RTS
load_record:
  LOADW record
  CALL store_read
  GOTO load_part

; The same without its text
load_value:
  CALL find_cell
  IFNZ X, @load
  RTS
@load:
  LDI X, CELL_TEXT
load_part: ; X bytes
  STORE part_size, X
  LOADW record
  LDI X, 0
  STORE part, X
@next:
  CALL store_next
  PSH Y
  LOAD Y, part
  SET cell, Y, X
  ADI Y, 1
  STORE part, Y
  LOAD X, part_size
  EOR X, Y
  POP Y
  IFNZ X, @next
  LOAD Y, part ; The end of the text
  SET cell, Y, X
  LDI X, 1
  RTS

; Deletes the cell at_row, at_col
free_cell:
  CALL find_cell
  IFNZ X, @used
  RTS
@used:
  LOADW record
  CALL store_step
  LDI X, DEAD
  CALL store_write
  CALL index_at
  LDI X, 0
  CALL store_put
  GOTO store_write

; The content of the cell at_row, at_col = the text in edit
put_cell:
  CALL free_cell
  LOAD X, edit
  IFNZ X, @used
  RTS
@used:
  CALL edit_to_formula
  CALL read_value
  STORE cell + CELL_KIND, X
  CALL pack
  LDI X, 0
  STORE cell + CELL_ERROR, X
  LOAD X, at_row
  STORE cell + CELL_ROW, X
  LOAD X, at_col
  STORE cell + CELL_COL, X
  LDI Z, 0
@text:
  GET X, edit, Z
  SET cell + CELL_TEXT, Z, X
  ADI Z, 1
  IFNZ X, @text
  ADI Z, CELL_TEXT - 1
  STORE cell + CELL_SIZE, Z
  CALL has_space
  IFNZ X, @write
  CALL compact
  CALL has_space
  IFNZ X, @write
  PUT2 message, text_full
  RTS
@write:
  LOADW heap_end
  STOREW record
  LDI X, 0
@next:
  STORE part, X
  GET X, cell, X
  CALL store_put
  LOAD X, part
  ADI X, 1
  PSH Y
  LOAD Y, cell + CELL_SIZE
  POINT @more
  JLR X, Y
  POP Y
  STOREW heap_end
  CALL index_at
  LOAD X, record
  CALL store_put
  LOAD X, record + 1
  GOTO store_write
@more:
  POP Y
  GOTO @next

; X is not 0 if there are 256 bytes for a new record
has_space:
  LOAD Y, heap_end
  LDI X, 0
  IFLT Y, (STORE_SIZE >> 8) - 1, @yes
  RTS
@yes:
  LDI X, 1
  RTS

; Moves the records together, so there are no deleted ones
compact:
  LOAD X, at_row
  PSH X
  LOAD X, at_col
  PSH X
  PUT2 compact_to, HEAP
  CALL walk_start
@next:
  CALL walk_next
  IFEQ X, 0, @end
  LOADW compact_to
  STOREW move_to
  COPY2 move_from, record
  LOAD X, cell + CELL_SIZE
  STORE move_size + 1, X
  PUT move_size, 0
  CALL store_move
  COPY at_row, cell + CELL_ROW
  COPY at_col, cell + CELL_COL
  CALL index_at
  LOAD X, compact_to
  CALL store_put
  LOAD X, compact_to + 1
  CALL store_write
  LOADW compact_to
  LOAD X, cell + CELL_SIZE
  CALL add2
  STOREW compact_to
  GOTO @next
@end:
  LOADW compact_to
  STOREW heap_end
  POP X
  STORE at_col, X
  POP X
  STORE at_row, X
  RTS

; Visits every record: walk_next = the next one in record and cell, without its
; text. X is 0 at the end.
walk_start:
  PUT2 walk, HEAP
  RTS
walk_next:
  LOADW walk
  IFLESS2 heap_end, @more
  LDI X, 0
  RTS
@more:
  STOREW record
  LDI X, CELL_TEXT
  CALL load_part
  LOADW walk
  LOAD X, cell + CELL_SIZE
  CALL add2
  STOREW walk
  LOAD X, cell + CELL_ROW
  IFEQ X, DEAD, walk_next
  LDI X, 1
  RTS

; Writes the kind, the error and the value of cell to its record
store_value:
  LOADW record
  LDI X, CELL_KIND
  CALL add2
  LDI X, CELL_KIND
@next:
  STORE part, X
  GET X, cell, X
  CALL store_put
  LOAD X, part
  ADI X, 1
  IFLT X, CELL_TEXT, @next
  RTS

; total -> the value of cell
pack:
  LDI Z, 0
  LDI Y, 0
@next:
  GET X, total, Z
  SHL X
  SHL X
  SHL X
  SHL X
  PSH Y
  ADI Z, 1
  GET Y, total, Z
  ADD X, Y
  POP Y
  SET cell + CELL_VALUE, Y, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, DIGITS / 2, @next
  COPY cell + CELL_SIGN, total + SIGN
  RTS

; The value of cell -> entry
unpack:
  LDI Z, 0
  LDI Y, 0
@next:
  GET X, cell + CELL_VALUE, Y
  PSH X
  SHR X
  SHR X
  SHR X
  SHR X
  SET entry, Z, X
  ADI Z, 1
  POP X
  PSH Y
  LDI Y, $0F
  AND X, Y
  POP Y
  SET entry, Z, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, DIGITS / 2, @next
  COPY entry + SIGN, cell + CELL_SIGN
  RTS

; formula = edit
edit_to_formula:
  LDI Z, 0
@next:
  GET X, edit, Z
  SET formula, Z, X
  ADI Z, 1
  IFNZ X, @next
  RTS

; X = kind of the text in formula, total = its value
read_value:
  LDI X, 0
  STORE at, X
  LDI Y, 0
  LOAD X, formula
  IFEQ X, '=', @formula
  IFEQ X, '-', @minus
@number:
  PSH Y
  CALL scan_number
  POP Y
  IFEQ X, 0, @text
  STORE total + SIGN, Y
  LOAD X, at
  GET X, formula, X
  IFNZ X, @text
  CALL no_minus_zero
  LDI X, KIND_NUMBER
  RTS
@minus:
  INC at
  LDI Y, 1
  GOTO @number
@text:
  TEXT total
  CALL set_zero
  LDI X, KIND_TEXT
  RTS
@formula:
  TEXT total
  CALL set_zero
  LDI X, KIND_FORMULA
  RTS

; total = the number at at, which moves after it. X is 0 if it is not a number,
; or it is too long.
scan_number:
  TEXT total
  CALL set_zero
  LDI Z, 0 ; Number of digits
@whole:
  CALL @digit
  IFEQ X, 0, @point
  LOAD X, total
  IFNZ X, @no
  PSH Z
  LDI Z, 0
@shift:
  LDR Y, Z
  ADI Y, 1
  GET X, total, Y
  SET total, Z, X
  LDR Z, Y
  IFLT Z, WHOLE - 1, @shift
  LOAD X, digit
  STORE total + WHOLE - 1, X
  POP Z
  ADI Z, 1
  GOTO @whole
@point:
  IFEQ Y, '.', @part
  GOTO @end
@part:
  INC at
  LDI Y, WHOLE
@next_part:
  PSH Y
  CALL @digit
  POP Y
  IFEQ X, 0, @end
  ADI Z, 1
  LOAD X, digit
  IFLT Y, DIGITS, @store
  GOTO @next_part ; Too small for us
@store:
  SET total, Y, X
  ADI Y, 1
  GOTO @next_part
@end:
  LDR X, Z ; There has to be a digit
  RTS
@no:
  LDI X, 0
  RTS

@digit: ; digit = the next one, X is 0 if it is another character: Y
  LOAD Y, at
  GET Y, formula, Y
  LDI X, 0
  IFLT Y, '0', @other
  IFLT Y, '9' + 1, @is_digit
@other:
  RTS
@is_digit:
  SUI Y, '0'
  STORE digit, Y
  INC at
  LDI X, 1
  RTS
