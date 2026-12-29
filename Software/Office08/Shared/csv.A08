; Reading CSV texts: values with , or ; or Tab between them
;
; The app has edit (TEXT_MAX letters and the 0), edit_length and quoted.

; edit = the next value of a CSV text, X = the character after it, 0 at the end
csv_value:
  LDI X, 0
  STORE edit_length, X
  STORE quoted, X
@next:
  CALL read_byte
  IFEQ Y, 0, @character
  LDI X, 0
  GOTO @end
@character:
  IFEQ X, '"', @quote
  LOAD Y, quoted
  IFEQ Y, 1, @store
  IFEQ X, ',', @end
  IFEQ X, ';', @end
  IFEQ X, KEY_TAB, @end
  IFEQ X, '\n', @end
@store:
  IFLT X, ' ', @next
  IFLT X, $7F, @known
  LDI X, '?'
@known:
  LOAD Y, edit_length
  IFEQ Y, TEXT_MAX, @next
  SET edit, Y, X
  ADI Y, 1
  STORE edit_length, Y
  GOTO @next
@quote: ; "" in a quoted value is one
  LOAD Y, quoted
  ADI Y, 1
  IFEQ Y, 3, @double
  STORE quoted, Y
  GOTO @next
@double:
  PUT quoted, 1
  LDI X, '"'
  GOTO @known
@end:
  PSH X
  LOAD Y, edit_length
  LDI X, 0
  SET edit, Y, X
  POP X
  RTS

; Writes the text in edit between quotes
write_quoted:
  LDI X, '"'
  CALL write_byte
  LDI Z, 0
@letter:
  GET X, edit, Z
  IFEQ X, 0, @end
  CALL write_byte
  IFEQ X, '"', @twice
@letter_end:
  ADI Z, 1
  GOTO @letter
@twice:
  CALL write_byte
  GOTO @letter_end
@end:
  LDI X, '"'
  GOTO write_byte
