; The assembler of Studio08: PolyASM on the P08. PolyASM.txt describes the
; language, the only difference is that .OPT does nothing here.
;
; The program that includes this has to contain:
;
;   main_name          Name of the file with the source, then 0
;   output_name        Name of the new program
;   project_folder     Selects the folder of the project, X = FILE_...
;   library_folder     Selects the folder with the files of Desk08
;   show_progress      Called after every few lines, X is 1 to stop
;
; assemble returns 0 in X if it worked, 1 if there are errors (see error_list),
; 2 if it was stopped.
;
; The names, the macros and the lines for the debugger are in the document memory
; (store.asm). An entry for a name is never divided between two pages:
;
;   0  Next one in the list, 2 bytes. 0 if this is the last one.
;   2  Value, 3 bytes
;   5  Flags: bit 0 = label, bits 1 - 3 = the run that has defined it
;   6  Length of the name
;   7  The name. A local one starts with the number of its scope: 2 bytes, both
;      with bit 7. An instruction or a macro starts with "!", a directive with ".".
;
; The value of an instruction is 1, opcode, 0. The value of a macro is 2 and the
; place of its lines, the value of a directive is 3 and its number.
;
; A macro starts with the number of its parameters, its flags and its size if
; that is always the same (or 0). A line is: what it is, 2 bytes for that, the
; text, 0. The text contains these codes, + the number of the parameter:
;
;   80  The parameter
;   A0  Its high byte, it was: (name) >> 8
;   C0  Its low byte, it was:  (name) & $FF
;
; assemble_macros.asm and assemble_start.asm belong to this too, a program can load
; them as parts: prepare must be called before assemble.
;
; When a macro is used, a parameter that is a known value stays a value, it does
; not have to be a text. That is a code in the line, then the number of the value:
; 2 = the value, 3 = its high byte, 4 = its low byte. 1 is a local name with its
; scope.

ENTRY_VALUE  = 2
ENTRY_FLAGS  = 5
ENTRY_LENGTH = 6
ENTRY_TEXT   = 7
NAME_MAX     = 40

WORD_INSTRUCTION = 1
WORD_MACRO       = 2
WORD_DIRECTIVE   = 3
LINE_END         = $FE ; End of a macro
LINE_PAGE        = $FF ; It continues in the next page

MACRO_LOCALS  = 1 ; It has names with @
MACRO_TEXTUAL = 2 ; Its parameters must stay texts

MAX_FILES    = 16
MAX_INCLUDES = 6
MAX_MACROS   = 15 ; Inside each other
MAX_PARAMS   = 12
MAX_ERRORS   = 12
ERROR_BYTES  = 32
ERROR_NAME   = 24 ; Characters
FILE_STATE   = 17

state_now = file_data + 34 ; Of the open file, see file08.asm

ERROR_UNKNOWN_NAME  = 1
ERROR_USED_NAME     = 2
ERROR_UNKNOWN_WORD  = 3
ERROR_EXPRESSION    = 4
ERROR_MISSING       = 5
ERROR_REGISTER      = 6
ERROR_NOT_REGISTER  = 7
ERROR_NUMBER        = 8
ERROR_BYTE          = 9
ERROR_ZERO          = 10
ERROR_SHIFT         = 11
ERROR_TOO_MANY      = 12
ERROR_FEW           = 13
ERROR_STRING        = 14
ERROR_ESCAPE        = 15
ERROR_ADDRESS       = 16
ERROR_USED_ADDRESS  = 17
ERROR_KNOWN         = 18
ERROR_DEEP          = 19
ERROR_FILE          = 20
ERROR_MACRO         = 21
ERROR_CAM           = 22
ERROR_LONG          = 23
ERROR_MEMORY        = 24
ERROR_OUTPUT        = 25
ERROR_LABELS        = 26
ERROR_PARAMETER     = 27
ERROR_FILES         = 28

.MAC FAIL error
  LDI X, error
  GOTO fail
.CAM

; reg = character of the line at Z
.MAC CHAR reg
  LDI M, line >> 8
  LDR N, Z
  LDM reg
.CAM

;----------------------------------- Memory -----------------------------------

; There are no menus while a program is made, so the memory for the picture under
; them is free: $4B00 - $51FF
line       = $4B00
heads      = $4C00 ; 2 pages
classes    = $4E00
args       = $4F00
arg_texts  = $5000
includes   = $5100
taken      = args      ; These are only for .MAC
params     = arg_texts

;------------------------------------ Start -----------------------------------

assemble:
  STORE assemble_t, T
  PUT pass, 1
  LDI X, 0
  STORE run_number, X
@again:
  PUT changed, 0
  CALL all_lines
  LOAD X, error_count
  IFNZ X, @failed
  LOAD X, changed
  LOAD Y, unknown_constants ; Only these can need another run
  AND X, Y
  IFEQ X, 0, @known
  LOAD X, run_number
  IFLT X, 6, @again
@known:
  PUT pass, 2
  CALL start_output
  LOAD X, error_count
  IFNZ X, @failed
  CALL all_lines
  LOAD X, error_count
  IFNZ X, @delete
  CALL end_output
  LOAD X, error_count
  IFNZ X, @delete
  LDI X, 0
  RTS
@delete:
  CALL delete_output
@failed:
  LDI X, 1
  RTS

assemble_stop:
  LOAD T, assemble_t
  LOAD X, pass
  IFLT X, 2, @no_output
  CALL delete_output
@no_output:
  LDI X, 2
  RTS

; One run through every line
all_lines:
  STORE run_t, T
  INC run_number
  LDI X, 0
  STORE address, X
  STORE address + 1, X
  STORE moved, X
  STORE moved + 1, X
  STORE macro_depth, X
  STORE include_depth, X
  STORE arg_count, X
  STORE arg_end, X
  STORE unknown_constants, X
  STORE quiet, X
  LDI X, $80 ; Both bytes always have bit 7, they are in the names
  STORE scope_last, X
  STORE scope_last + 1, X
  STORE scope, X
  STORE scope + 1, X
  LDI X, 0
  CALL open_source ; File 0
  IFEQ X, 0, next_line
  PUT name_length, 0
  FAIL ERROR_FILE

next_line:
  LOAD X, macro_depth
  IFNZ X, @macro
  CALL debug_line
  CALL read_line
  IFEQ X, 0, @file_end
  LDI Z, 0
  CALL assemble_line
  GOTO next_line
@macro:
  CALL macro_line
  GOTO next_line
@file_end:
  CALL close_source
  IFNZ X, next_line
  RTS

; Notes error X, then continues with the next line. In quiet mode, it only goes
; back to where that was started.
fail:
  LDI O, 0
  LOAD Y, quiet
  IFEQ Y, 0, @note
  LOAD T, quiet_t
  LDI X, 1
  RTS
@note:
  PSH X
  LOAD X, error_count
  CALL error_place
  STORE2 error_at
  LOAD X, error_count
  ADI X, 1
  STORE error_count, X
  POP X
  CALL error_put
  LOAD X, file_now
  CALL error_put
  LOAD X, line_number
  CALL error_put
  LOAD X, line_number + 1
  CALL error_put
  LDI Z, 0
@name:
  LOAD X, name_length
  POINT @end
  JER X, Z
  GET X, name_text, Z
  IFLT X, $80, @character
  GOTO @skip ; The scope of a local name
@character:
  CALL error_put
@skip:
  ADI Z, 1
  IFLT Z, ERROR_NAME, @name
@end:
  LDI X, 0
  CALL error_put
  LOAD T, run_t
  LOAD X, macro_depth
  IFEQ X, 0, @own_scope ; Back to the scope of the file
  COPY scope, macro_scope
  COPY scope + 1, macro_scope + 16
@own_scope:
  LDI X, 0
  STORE macro_depth, X
  STORE arg_count, X
  STORE arg_end, X
  LOAD X, error_count
  IFEQ X, MAX_ERRORS, @enough
  LOAD X, fatal
  IFEQ X, 0, next_line
@enough:
  RTS

error_put:
  PSH Z
  LOAD2 error_at
  LDR M, Y
  LDR N, Z
  STM X
  ADI Z, 1
  STORE error_at + 1, Z
  POP Z
  RTS

; Y:Z = error X in the list
error_place:
  LDR Y, X
  SHR Y
  SHR Y
  SHR Y
  ADI Y, error_list >> 8
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

;------------------------------------ Lines -----------------------------------

; Assembles the line from Z. In a file, a global label starts a new scope.
assemble_line:
  PUT labelled, 0
@start:
  CALL skip_spaces
  IFEQ X, 0, @end
  IFEQ X, '.', @word
  CALL read_name
  LOAD X, name_length
  IFEQ X, 0, @what
  CALL skip_spaces
  IFEQ X, ':', @label
  IFEQ X, '=', @constant
  LOAD Z, name_start
@word:
  CALL read_word
  CALL skip_spaces
  CALL find_name
  IFEQ X, 0, @what
  LOAD X, value
  IFEQ X, WORD_MACRO, use_macro
  IFEQ X, WORD_DIRECTIVE, @directive
  LOAD X, value + 1
  GOTO instruction
@directive:
  LOAD X, value + 1
  GOTO directive
@what:
  FAIL ERROR_UNKNOWN_WORD
@end:
  RTS

@label:
  LOAD X, labelled
  IFNZ X, @two
  PUT labelled, 1
  ADI Z, 1
  PSH Z
  LOAD X, macro_depth
  IFNZ X, @same_scope
  LOAD X, name_text
  IFLT X, $80, @global
  GOTO @same_scope
@global:
  CALL new_scope
@same_scope:
  LOAD2 address
  LOAD X, moved + 1
  CALL add2
  LOAD X, moved
  ADD Y, X
  PUT value, 0
  STORE2 value + 1
  LDI X, 1
  CALL define
  INC2 events
  POP Z
  GOTO @start
@two:
  FAIL ERROR_LABELS

@constant:
  ADI Z, 1
  LDI Y, 0 ; The name is kept while the expression uses it
@keep:
  GET X, name_text, Y
  SET kept_name, Y, X
  ADI Y, 1
  LOAD X, name_length
  IFLESS Y, X, @keep
  LOAD X, name_length
  PSH X
  LOAD X, name_hash
  PSH X
  CALL expression_end
  POP X
  STORE name_hash, X
  POP X
  STORE name_length, X
  LDI Y, 0
@back:
  GET X, kept_name, Y
  SET name_text, Y, X
  ADI Y, 1
  LOAD X, name_length
  IFLESS Y, X, @back
  LOAD X, unknown
  IFNZ X, @unknown
  LOAD X, name_text ; A local one needs its scope in every run
  IFLT X, $80, @not_local
  INC2 events
@not_local:
  LDI X, 0
  GOTO define
@unknown:
  PUT unknown_constants, 1
  PUT changed, 1
  INC2 events
  RTS

; Z = place of the next character that is not a space, X = that
skip_spaces:
  CHAR X
  IFEQ X, ' ', @more
  RTS
@more:
  ADI Z, 1
  GOTO skip_spaces

; Nothing can be in the rest of the line
line_end:
  CALL skip_spaces
  IFNZ X, @more
  RTS
@more:
  LDR Y, X
  PUT name_length, 0
  IFEQ Y, ',', @many
  FAIL ERROR_EXPRESSION
@many:
  FAIL ERROR_TOO_MANY

comma:
  CALL skip_spaces
  IFEQ X, ',', @found
  LDR Y, X
  PUT name_length, 0
  IFEQ Y, 0, @few
  FAIL ERROR_EXPRESSION
@few:
  FAIL ERROR_FEW
@found:
  ADI Z, 1
  RTS

; Reads the name at Z, with the scope of a local one. Its length is 0 if there is
; no name.
read_name:
  STORE name_start, Z
  LDI Y, 0
  STORE name_hash, Y
  STORE name_length, Y
  CHAR X
  IFEQ X, '@', @local
  IFEQ X, 1, @scope
  LDI M, classes >> 8
  LDR N, X
  LDM X
  IFEQ X, 1, @next
  RTS
@scope:
  ADI Z, 1
  CHAR X
  CALL name_put
  ADI Z, 1
  CHAR X
  CALL name_put
  ADI Z, 1
  GOTO @next
@local:
  LOAD X, scope
  CALL name_put
  LOAD X, scope + 1
  CALL name_put
@next:
  CHAR X
  LDI M, classes >> 8
  LDR N, X
  LDM X
  SUI X, 1
  IFLT X, 2, @character
  STORE name_length, Y
  RTS
@character:
  CHAR X
  CALL name_put
  ADI Z, 1
  GOTO @next

; Adds X to the name, Y = its length
name_put:
  IFEQ Y, NAME_MAX, @long
  SET name_text, Y, X
  ADI Y, 1
  LOAD M, name_hash ; * 3, + X
  LDR N, M
  SHL N
  ADD N, M
  ADD X, N
  STORE name_hash, X
  RTS
@long:
  STORE name_length, Y
  FAIL ERROR_LONG

; Reads the word at Z: an instruction, a macro or a directive. The size of the
; letters does not matter.
read_word:
  STORE name_start, Z
  LDI Y, 0
  STORE name_hash, Y
  CHAR X
  IFEQ X, '.', @directive
  LDI X, '!'
  CALL name_put
  GOTO @next
@directive:
  CALL name_put
  ADI Z, 1
@next:
  CHAR X
  LDI M, classes >> 8
  LDR N, X
  LDM X
  SUI X, 1
  IFLT X, 2, @character
  STORE name_length, Y
  RTS
@character:
  CHAR X
  CALL capital
  CALL name_put
  ADI Z, 1
  GOTO @next

capital:
  IFLT X, 'a', @end
  IFLT X, 'z' + 1, @small
@end:
  RTS
@small:
  SUI X, 'a' - 'A'
  RTS

; X = number of the register with the name X, 8 if there is none
register_number:
  CALL capital
  IFLT X, 'M', @none
  IFLT X, 'P', @mno
  IFLT X, 'S', @none
  IFLT X, 'U', @st
  IFLT X, 'X', @none
  IFLT X, 'Z' + 1, @xyz
@none:
  LDI X, 8
  RTS
@mno:
  SUI X, 'M'
  RTS
@st:
  SUI X, 'S' - 3
  RTS
@xyz:
  SUI X, 'X' - 5
  RTS

;------------------------------------ Names -----------------------------------

; Looks for the name in name_text. X is 1 if it is there, then entry is its place
; and value its value. Z does not change.
find_name:
  PSH Z
  LOAD X, name_hash
  LDI M, heads >> 8
  LDR N, X
  LDM Y
  ADI M, 1
  LDM Z
@entry:
  IFEQ Y, 0, @none
  STORE2 entry
  CALL store_at
  LDR X, M
  LDR Y, N
  LDI O, ENTRY_LENGTH
  LDM Z
  LDI O, 0
  STORE @at + 1, X
  STORE @at + 3, Y
  LOAD X, name_length
  EOR X, Z
  IFNZ X, @different
  LDR X, Z
@compare: ; From the last letter: many names have the same start
  SUI X, 1
  POINT name_text
  LDR O, X
  LDM Y
@at:
  LDI M, 0 ; Patched
  LDI N, 0
  ADI O, ENTRY_TEXT
  LDM Z
  LDI O, 0
  EOR Z, Y
  IFNZ Z, @different
  IFNZ X, @compare
  CALL @address
  LDI O, ENTRY_VALUE
  LDM X
  ADI O, 1
  LDM Y
  ADI O, 1
  LDM Z
  PSH Z
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE entry_flags, Z
  STORE value, X
  STORE value + 1, Y
  POP Z
  STORE value + 2, Z
  POP Z
  LDI X, 1
  RTS
@different:
  CALL @address
  LDM Y
  LDI O, 1
  LDM Z
  LDI O, 0
  GOTO @entry
@address:
  LOAD X, @at + 1
  LOAD N, @at + 3
  LDR M, X
  RTS
@none:
  LDI X, 0
  POP Z
  RTS

; The name in name_text gets the value, X = 1 for a label
define:
  STORE new_label, X
  COPY new_value, value
  COPY new_value + 1, value + 1
  COPY new_value + 2, value + 2
  LOAD X, name_length
  IFEQ X, 1, @short
@possible:
  CALL find_name
  IFNZ X, @known
  PUT changed, 1
  GOTO new_entry
@short:
  LOAD X, name_text
  CALL register_number
  IFEQ X, 8, @possible
  FAIL ERROR_REGISTER
@known:
  LOAD X, entry_flags
  LDI Y, $0E
  AND X, Y
  LOAD Y, run_number
  SHL Y
  EOR X, Y
  IFNZ X, @first
  FAIL ERROR_USED_NAME
@first:
  LOAD X, value
  LOAD Y, new_value
  EOR X, Y
  IFNZ X, @change
  LOAD X, value + 1
  LOAD Y, new_value + 1
  EOR X, Y
  IFNZ X, @change
  LOAD X, value + 2
  LOAD Y, new_value + 2
  EOR X, Y
  IFNZ X, @change
@write:
  LOAD2 entry
  ADI Z, ENTRY_VALUE
  LOAD X, new_value
  CALL store_put
  LOAD X, new_value + 1
  CALL store_put
  LOAD X, new_value + 2
  CALL store_put
  CALL new_flags
  GOTO store_write
@change:
  PUT changed, 1
  GOTO @write

new_flags: ; X = flags of the name
  PSH Y
  LOAD X, run_number
  SHL X
  LOAD Y, new_label
  IOR X, Y
  POP Y
  RTS

; Makes an entry for the name with new_value
new_entry:
  LOAD X, name_length
  ADI X, ENTRY_TEXT
  CALL allocate
  STORE2 entry
  LOAD X, name_hash
  LDI M, heads >> 8
  LDR N, X
  LDM X
  STM Y
  PSH X
  ADI M, 1
  LDM X
  STM Z
  POP M ; The one that was the first
  PSH X
  LDR X, M
  CALL store_put
  POP X
  CALL store_put
  LOAD X, new_value
  CALL store_put
  LOAD X, new_value + 1
  CALL store_put
  LOAD X, new_value + 2
  CALL store_put
  CALL new_flags
  CALL store_put
  LOAD X, name_length
  CALL store_put
  PUT name_place, 0
@letter:
  LOAD X, name_place
  GET X, name_text, X
  CALL store_put
  INC name_place
  LOAD Y, name_length
  EOR X, Y
  IFEQ X, 0, @end
  LOAD2 entry
  LOAD X, name_place
  ADI X, ENTRY_TEXT
  ADD Z, X
  GOTO @letter
@end:
  RTS

; Y:Z = X free bytes in the document memory, they are in one page
allocate:
  LOAD2 heap
  ADD X, Z
  IFLESS X, Z, @page
  STORE heap + 1, X
  RTS
@page: ; X bytes in the next one
  SUB X, Z
  LDI Z, 0
  ADI Y, 1
  IFLT Y, STORE_SIZE >> 8, @fits
  PUT fatal, 1
  FAIL ERROR_MEMORY
@fits:
  STORE heap, Y
  STORE heap + 1, X
  RTS

;--------------------------------- Expressions --------------------------------

; The expression at Z, it has to be the rest of the line
expression_end:
  CALL expression
  GOTO line_end

; value = the expression at Z. unknown is not 0 if it contains a name that has no
; value yet.
expression:
  PUT unknown, 0
  LDI X, 1
expression_from: ; X = the loosest operator that belongs to it
  PSH X
  CALL parse_value
@operator:
  CALL skip_spaces
  IFEQ X, 0, @end
  IFEQ X, ',', @end
  IFEQ X, ')', @end
  LDI M, classes >> 8
  LDR N, X
  LDM Y
  IFLT Y, $10, @end
  SUI Y, $10
  POP X
  PSH X
  IFLESS Y, X, @end
  CHAR X
  PSH X
  ADI Z, 1
  IFEQ X, '<', @double
  IFEQ X, '>', @double
@right:
  LOAD X, value
  PSH X
  LOAD X, value + 1
  PSH X
  LOAD X, value + 2
  PSH X
  LDR X, Y
  ADI X, 1
  CALL expression_from
  POP X
  STORE left + 2, X
  POP X
  STORE left + 1, X
  POP X
  STORE left, X
  POP X
  PSH Z
  CALL calculate
  POP Z
  GOTO @operator
@double: ; << is the same as <
  PSH Y
  CHAR Y
  EOR X, Y
  POP Y
  IFNZ X, @right
  ADI Z, 1
  GOTO @right
@end:
  POP X
  RTS

parse_value:
  CALL skip_spaces
  IFLT X, 5, @code
  LDI M, classes >> 8
  LDR N, X
  LDM Y
  IFEQ Y, 1, @name
  IFEQ Y, 2, @decimal
  ADI Z, 1
  IFEQ X, '(', @group
  IFEQ X, '-', @minus
  IFEQ X, '~', @not
  IFEQ X, '$', @hexadecimal
  IFEQ X, '%', @binary
  IFEQ X, $27, @character
  PUT name_length, 0
  FAIL ERROR_EXPRESSION

@code:
  IFEQ X, 0, @missing
  IFEQ X, 1, @name
  PSH X
  ADI Z, 1
  CHAR Y ; Number of the parameter + $80
  ADI Z, 1
  POP X
  SUI Y, $80
  IFEQ X, 2, @all
  IFEQ X, 3, @high
  ADI Y, ARG_LOW
  LDI M, args >> 8
  LDR N, Y
  LDM X
  STORE value + 2, X
  LDI X, 0
  STORE value + 1, X
  STORE value, X
  RTS
@high:
  ADI Y, ARG_MIDDLE
  LDI M, args >> 8
  LDR N, Y
  LDM X
  STORE value + 2, X
  LDI M, args >> 8
  LDR N, Y
  SUI N, ARG_MIDDLE - ARG_HIGH
  LDM X
  STORE value + 1, X
  LDI Y, 0
  IFLT X, $80, @positive
  LDI Y, $FF
@positive:
  STORE value, Y
  RTS
@all:
  ADI Y, ARG_HIGH
  LDI M, args >> 8
  LDR N, Y
  LDM X
  ADI N, ARG_MIDDLE - ARG_HIGH
  LDM Y
  ADI N, ARG_LOW - ARG_MIDDLE
  LDM M
  PSH M
  STORE value, X
  STORE value + 1, Y
  POP X
  STORE value + 2, X
  RTS

@missing:
  PUT name_length, 0
  FAIL ERROR_MISSING

@group:
  LDI X, 1
  CALL expression_from
  CALL skip_spaces
  IFEQ X, ')', @closed
  PUT name_length, 0
  FAIL ERROR_EXPRESSION
@closed:
  ADI Z, 1
  RTS

@minus:
  CALL parse_value
  GOTO negate

@not:
  CALL parse_value
  GOTO invert

@name:
  CALL read_name
  LOAD X, name_length
  IFEQ X, 1, @maybe_register
@look:
  CALL find_name
  IFNZ X, @known
  PUT unknown, 1
  LDI X, 0
  STORE value, X
  STORE value + 1, X
  STORE value + 2, X
  LOAD X, pass
  IFEQ X, 2, @unknown
@known:
  RTS
@unknown:
  FAIL ERROR_UNKNOWN_NAME
@maybe_register:
  LOAD X, name_text
  CALL register_number
  IFEQ X, 8, @look
  FAIL ERROR_REGISTER

@decimal:
  CALL no_value
@next_decimal:
  SUI X, '0'
  PSH X
  LOAD X, value
  LOAD Y, value + 1
  IOR Y, X
  IFNZ Y, @long
  LOAD Y, value + 2
  IFLT Y, 25, @short ; The result fits in a byte
@long:
  LOAD X, value
  IFLT X, 12, @possible
  GOTO @bad_number
@possible:
  COPY left, value
  COPY left + 1, value + 1
  COPY left + 2, value + 2
  CALL double_value
  CALL double_value
  PSH Z
  CALL add_values
  POP Z
  CALL double_value
  POP X
  STORE left + 2, X
  LDI X, 0
  STORE left + 1, X
  STORE left, X
  PSH Z
  CALL add_values
  POP Z
  GOTO @decimal_done
@short:
  LDR X, Y
  SHL Y
  SHL Y
  ADD Y, X
  SHL Y
  POP X
  ADD Y, X
  STORE value + 2, Y
@decimal_done:
  ADI Z, 1
  CHAR X
  LDI M, classes >> 8
  LDR N, X
  LDM Y
  IFEQ Y, 2, @next_decimal
  IFEQ Y, 1, @bad_number
  RTS
@bad_number:
  PUT name_length, 0
  FAIL ERROR_NUMBER

@hexadecimal:
  CALL no_value
  CALL digit
  IFLT X, 16, @next_hexadecimal
  GOTO @bad_number
@next_hexadecimal:
  PSH X
  LOAD Y, value ; * 16
  IFLT Y, 16, @fits
  GOTO @bad_number
@fits:
  LOAD X, value + 1
  CALL @nibbles
  STORE value, Y
  LOAD Y, value + 1
  LOAD X, value + 2
  CALL @nibbles
  STORE value + 1, Y
  LOAD Y, value + 2
  SHL Y
  SHL Y
  SHL Y
  SHL Y
  POP X
  ADD Y, X
  STORE value + 2, Y
  ADI Z, 1
  CALL digit
  IFLT X, 16, @next_hexadecimal
@number_end:
  CHAR X
  LDI M, classes >> 8
  LDR N, X
  LDM Y
  SUI Y, 1
  IFLT Y, 2, @bad_number
  RTS
@nibbles: ; Y = Y * 16 + X / 16
  SHL Y
  SHL Y
  SHL Y
  SHL Y
  SHR X
  SHR X
  SHR X
  SHR X
  ADD Y, X
  RTS

@binary:
  CALL no_value
  IFEQ X, '0', @next_binary
  IFEQ X, '1', @next_binary
  GOTO @bad_number
@next_binary:
  LDI Y, 1
  AND X, Y
  PSH X
  CALL double_value
  POP X
  LOAD Y, value + 2
  ADD Y, X
  STM Y
  ADI Z, 1
  CHAR X
  IFEQ X, '0', @next_binary
  IFEQ X, '1', @next_binary
  GOTO @number_end

@character:
  CALL escape
  PSH X
  CALL no_value
  POP Y
  STORE value + 2, Y
  IFEQ X, $27, @character_end
  FAIL ERROR_STRING
@character_end:
  ADI Z, 1
  RTS

; value = 0, X = character at Z
no_value:
  LDI X, 0
  STORE value, X
  STORE value + 1, X
  STORE value + 2, X
  CHAR X
  RTS

; X = value of the hexadecimal digit at Z, or $FF if it is none
digit:
  CHAR X
  IFLT X, '0', @end
  IFLT X, '9' + 1, @decimal
  CALL capital
  IFLT X, 'A', @end
  IFLT X, 'F' + 1, @letter
@end:
  LDI X, $FF
  RTS
@decimal:
  SUI X, '0'
  RTS
@letter:
  SUI X, 'A' - 10
  RTS

; X = character at Z in a string, Z is after it
escape:
  CHAR X
  ADI Z, 1
  IFEQ X, '\\', @code
  IFEQ X, 0, @bad
  RTS
@code:
  CHAR X
  ADI Z, 1
  IFEQ X, 'n', @line
  IFEQ X, 't', @tab
  IFEQ X, '0', @zero
  IFEQ X, '\\', @end
  IFEQ X, '"', @end
  IFEQ X, $27, @end
  PUT name_length, 0
  FAIL ERROR_ESCAPE
@bad:
  PUT name_length, 0
  FAIL ERROR_STRING
@line:
  LDI X, '\n'
  RTS
@tab:
  LDI X, '\t'
  RTS
@zero:
  LDI X, 0
@end:
  RTS

;--------------------------------- Calculating --------------------------------

negate:
  CALL invert
  INC value + 2
  IFNZ X, @end
  INC value + 1
  IFNZ X, @end
  INC value
@end:
  RTS

invert:
  LOAD X, value
  NOT X
  STM X
  LOAD X, value + 1
  NOT X
  STM X
  LOAD X, value + 2
  NOT X
  STM X
  RTS

; value *= 2, X and Y change
double_value:
  LOAD X, value + 2
  LDR Y, X
  SHL X
  STM X
  CALL @bit
  LOAD X, value + 1
  PSH X
  SHL X
  ADD X, Y
  STM X
  POP Y
  CALL @bit
  LOAD X, value
  SHL X
  ADD X, Y
  STM X
  RTS
@bit: ; Y = its highest bit
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  SHR Y
  RTS

; value += left
add_values:
  LOAD X, value + 2
  LOAD Y, left + 2
  ADD X, Y
  STORE value + 2, X
  LDI Z, 0
  IFLESS X, Y, @carry
@middle:
  LOAD X, value + 1
  LOAD Y, left + 1
  ADD X, Y
  IFLESS X, Y, @full
  ADD X, Z
  IFEQ X, 0, @high ; The carry stays the same: 255 + 1, or 0 + 0
  LDI Z, 0
@high:
  STORE value + 1, X
  LOAD X, value
  LOAD Y, left
  ADD X, Y
  ADD X, Z
  STORE value, X
  RTS
@carry:
  LDI Z, 1
  GOTO @middle
@full:
  ADD X, Z
  LDI Z, 1
  GOTO @high

; value = left (operator X) value
calculate:
  IFEQ X, '+', add_values
  IFEQ X, '-', @subtract
  IFEQ X, '>', @right
  IFEQ X, '&', @and
  IFEQ X, '<', @left
  IFEQ X, '*', multiply
  IFEQ X, '/', divide
  IFEQ X, '%', @rest
  IFEQ X, '|', @or
  LDI Z, 0
@eor_next:
  GET X, value, Z
  GET Y, left, Z
  EOR X, Y
  SET value, Z, X
  ADI Z, 1
  IFLT Z, 3, @eor_next
  RTS
@or:
  LDI Z, 0
@or_next:
  GET X, value, Z
  GET Y, left, Z
  IOR X, Y
  SET value, Z, X
  ADI Z, 1
  IFLT Z, 3, @or_next
  RTS
@and:
  LDI Z, 0
@and_next:
  GET X, value, Z
  GET Y, left, Z
  AND X, Y
  SET value, Z, X
  ADI Z, 1
  IFLT Z, 3, @and_next
  RTS
@subtract:
  CALL negate
  GOTO add_values
@rest:
  CALL divide
  COPY value, rest
  COPY value + 1, rest + 1
  COPY value + 2, rest + 2
  RTS

@left:
  CALL @count
@left_next:
  IFEQ X, 0, @end
  PSH X
  CALL double_value
  POP X
  SUI X, 1
  GOTO @left_next
@right:
  CALL @count
@right_byte:
  IFLT X, 8, @right_next
  PSH X
  COPY value + 2, value + 1
  COPY value + 1, value
  LDI Y, 0
  IFLT X, $80, @sign
  LDI Y, $FF
@sign:
  STORE value, Y
  POP X
  SUI X, 8
  GOTO @right_byte
@right_next:
  IFEQ X, 0, @end
  PSH X
  LOAD X, value + 2
  SHR X
  LOAD Y, value + 1
  CALL @low_bit
  STORE value + 2, X
  LOAD X, value + 1
  SHR X
  LOAD Y, value
  CALL @low_bit
  STORE value + 1, X
  LOAD X, value
  LDI Y, $80
  AND Y, X
  SHR X
  IOR X, Y
  STORE value, X
  POP X
  SUI X, 1
  GOTO @right_next
@low_bit: ; The lowest bit of Y is the highest one of X
  LDI Z, 1
  AND Y, Z
  IFEQ Y, 0, @end
  ADI X, $80
@end:
  RTS

@count: ; X = how many bits, value = left
  LOAD2 value
  IOR Y, Z
  IFNZ Y, @bad
  LOAD X, value + 2
  IFLT X, 17, @possible
@bad:
  PUT name_length, 0
  FAIL ERROR_SHIFT
@possible:
  PSH X
  COPY value, left
  COPY value + 1, left + 1
  COPY value + 2, left + 2
  POP X
  RTS

; The signs of multiply and divide: both numbers are positive after this. The
; sign of the result is in result_sign, the one of the rest in rest_sign.
signs:
  LOAD X, left
  LDI Y, $80
  AND X, Y
  STORE rest_sign, X
  STORE result_sign, X
  LOAD X, value
  AND X, Y
  IFEQ X, 0, @first
  LOAD Y, result_sign
  EOR X, Y
  STORE result_sign, X
  CALL negate
@first:
  LOAD X, rest_sign
  IFEQ X, 0, @end
  CALL swap_values
  CALL negate
  GOTO swap_values
@end:
  RTS

swap_values:
  LDI Z, 0
@next:
  GET X, value, Z
  GET Y, left, Z
  SET value, Z, Y
  SET left, Z, X
  ADI Z, 1
  IFLT Z, 3, @next
  RTS

multiply:
  CALL signs
  COPY factor, value
  COPY factor + 1, value + 1
  COPY factor + 2, value + 2
  LDI X, 0
  STORE value, X
  STORE value + 1, X
  STORE value + 2, X
  LDI X, 24
@bit: ; value = value * 2 + left if the next bit of factor is 1
  PSH X
  CALL double_value
  LOAD X, factor
  PSH X
  CALL shift_factor
  POP X
  IFLT X, $80, @zero
  CALL add_values
@zero:
  POP X
  SUI X, 1
  IFNZ X, @bit
  LOAD X, result_sign
  IFNZ X, negate
  RTS

shift_factor: ; factor *= 2
  LOAD X, factor + 2
  LDR Z, X
  SHL X
  STM X
  LOAD Y, factor + 1
  LDR X, Y
  SHL Y
  IFLT Z, $80, @low
  ADI Y, 1
@low:
  STORE factor + 1, Y
  LOAD Y, factor
  SHL Y
  IFLT X, $80, @middle
  ADI Y, 1
@middle:
  STORE factor, Y
  RTS

; value = left / value, rest = the rest
divide:
  LOAD2 value
  IOR Y, Z
  LOAD X, value + 2
  IOR X, Y
  IFNZ X, @possible
  LOAD X, unknown
  IFNZ X, @end ; It will be known later
  PUT name_length, 0
  FAIL ERROR_ZERO
@end:
  RTS
@possible:
  CALL signs
  LDI X, 0
  STORE rest, X
  STORE rest + 1, X
  STORE rest + 2, X
  COPY factor, left
  COPY factor + 1, left + 1
  COPY factor + 2, left + 2
  LDI X, 24
@bit: ; factor moves into rest, the bits of the result come into factor
  PSH X
  LOAD X, rest
  SHL X
  LOAD Y, rest + 1
  IFLT Y, $80, @1
  ADI X, 1
@1:
  STORE rest, X
  SHL Y
  LOAD X, rest + 2
  IFLT X, $80, @2
  ADI Y, 1
@2:
  STORE rest + 1, Y
  SHL X
  LOAD Y, factor
  IFLT Y, $80, @3
  ADI X, 1
@3:
  STORE rest + 2, X
  CALL shift_factor
  LDI Z, 0 ; rest < value?
@compare:
  GET X, rest, Z
  GET Y, value, Z
  IFLESS X, Y, @smaller
  IFLESS Y, X, @subtract
  ADI Z, 1
  IFLT Z, 3, @compare
@subtract:
  INC factor + 2
  LOAD X, rest + 2
  LOAD Y, value + 2
  LDI Z, 0
  IFLESS X, Y, @borrow
@middle:
  SUB X, Y
  STORE rest + 2, X
  LOAD X, rest + 1
  LOAD Y, value + 1
  PSH Z
  LDI Z, 0
  IFLESS X, Y, @borrow_2
@high:
  SUB X, Y
  POP Y
  IFLESS X, Y, @borrow_3
@higher:
  SUB X, Y
  STORE rest + 1, X
  LOAD X, rest
  LOAD Y, value
  SUB X, Y
  SUB X, Z
  STORE rest, X
@smaller:
  POP X
  SUI X, 1
  IFNZ X, @bit
  LOAD X, rest_sign
  IFEQ X, 0, @rest_done
  COPY value, rest
  COPY value + 1, rest + 1
  COPY value + 2, rest + 2
  CALL negate
  COPY rest, value
  COPY rest + 1, value + 1
  COPY rest + 2, value + 2
@rest_done:
  COPY value, factor
  COPY value + 1, factor + 1
  COPY value + 2, factor + 2
  LOAD X, result_sign
  IFNZ X, negate
  RTS
@borrow:
  LDI Z, 1
  GOTO @middle
@borrow_2:
  LDI Z, 1
  GOTO @high
@borrow_3:
  LDI Z, 1
  GOTO @higher

;-------------------------------- Instructions --------------------------------

; Assembles the instruction with the opcode X, its operands are at Z. Before the
; last pass, only its length matters.
instruction:
  LOAD Y, pass
  IFEQ Y, 2, @assemble
  IFLT X, 16, @one
  LDI X, 2
  GOTO add_address
@one:
  LDI X, 1
  GOTO add_address
@assemble:
  LDR Y, X
  SHL Y
  SHL Y
  SHL Y
  IFLT X, 5, @plain
  IFLT X, 16, @register
  IFEQ X, 16, @value
  PSH X
  PSH Y
  CALL parse_register
  POP Y
  ADD Y, X
  POP X
  PSH Y
  IFLT X, $16, @register_value
  CALL comma
  CALL parse_register
  GOTO @two
@register_value:
  CALL comma
  CALL expression
  CALL to_byte
@two: ; X = second byte
  PSH X
  CALL line_end
  POP X
  POP Y
  PSH X
  LDR X, Y
  CALL emit
  POP X
  GOTO emit
@value:
  PSH Y
  CALL expression
  CALL to_byte
  GOTO @two
@register:
  PSH Y
  CALL parse_register
  POP Y
  ADD Y, X
@plain:
  PSH Y
  CALL line_end
  POP X
  GOTO emit

; X = the register at Z
parse_register:
  PUT name_length, 0
  CALL skip_spaces
  LDR Y, X
  IFEQ X, 0, @few
  ADI Z, 1
  CHAR X ; The name ends here
  LDI M, classes >> 8
  LDR N, X
  LDM X
  SUI X, 1
  IFLT X, 2, @bad
  LDR X, Y
  CALL register_number
  IFEQ X, 8, @bad
  RTS
@bad:
  FAIL ERROR_NOT_REGISTER
@few:
  FAIL ERROR_FEW

; X = value, it has to be from -128 to 255
to_byte:
  LOAD X, value
  LOAD Y, value + 1
  IFEQ X, 0, @positive
  IFEQ X, $FF, @negative
@bad:
  PUT name_length, 0
  FAIL ERROR_BYTE
@positive:
  IFNZ Y, @bad
  LOAD X, value + 2
  RTS
@negative:
  IFLT Y, $FF, @bad
  LOAD X, value + 2
  IFLT X, $80, @bad
  RTS

; address += X, Z does not change
add_address:
  PSH Z
  LOAD2 address
  CALL add2
  STORE2 address
  IFNZ Y, @end
  IFLESS Z, X, @over
@end:
  POP Z
  RTS
@over: ; 10000 is the end, only more is wrong
  IFEQ Z, 0, @end
  PUT name_length, 0
  FAIL ERROR_ADDRESS

; The next byte of the program is X, Z does not change
emit:
  LOAD Y, pass
  IFEQ Y, 2, @write
  LDI X, 1
  GOTO add_address
@write:
  PSH Z
  PSH X
  LOAD2 address
  LOAD X, output_started
  IFEQ X, 0, @first
@again:
  LOAD X, output_address
  EOR X, Y
  IFNZ X, @gap
  LOAD X, output_address + 1
  EOR X, Z
  IFNZ X, @gap
@fits:
  POP X
  CALL output_byte
  LOAD X, emitted
  IFNZ X, @marked
  PUT emitted, 1 ; The first byte of the line
  COPY line_address, address
  COPY line_address + 1, address + 1
@marked:
  INC2 address
  POP Z
  RTS
@first:
  STORE2 output_address
  STORE2 output_first
  PUT output_started, 1
  GOTO @fits
@gap:
  LOAD X, output_address
  IFLESS Y, X, @used
  IFLESS X, Y, @fill
  LOAD X, output_address + 1
  IFLESS Z, X, @used
@fill:
  LDI X, 0
  CALL output_byte
  LOAD2 address
  GOTO @again
@used:
  PUT name_length, 0
  FAIL ERROR_USED_ADDRESS

;---------------------------------- Directives --------------------------------

directive: ; X = its number
  LOAD Y, macro_depth
  IFEQ Y, 0, @possible
  IFLT X, 4, @possible
  PUT name_length, 0
  FAIL ERROR_MACRO
@possible:
  IFEQ X, 0, @origin
  IFEQ X, 1, directive_def
  IFEQ X, 2, @reserve
  IFEQ X, 3, @runs
  IFEQ X, 4, directive_include
  IFEQ X, 5, line_end ; .OPT
  IFEQ X, 6, directive_macro
  PUT name_length, 0
  FAIL ERROR_CAM

@number: ; Y:Z = the value, it must be known
  CALL expression_end
  INC2 events
  PUT name_length, 0
  LOAD X, unknown
  IFNZ X, @unknown
  LOAD X, value
  IFNZ X, @wrong
  LOAD2 value + 1
  RTS
@unknown:
  FAIL ERROR_KNOWN
@wrong:
  FAIL ERROR_ADDRESS

@origin:
  CALL @number
  STORE2 address
  PUT2 moved, 0
  RTS
@reserve:
  CALL @number
  LOAD X, address + 1
  CALL add2
  LOAD X, address
  ADD Y, X
  IFLESS Y, X, @wrap
  STORE2 address
  RTS
@wrap:
  LDR X, Y
  IOR X, Z
  IFNZ X, @wrong
  STORE2 address
  RTS
@runs:
  CALL @number
  LOAD X, address + 1
  CALL sub2
  LOAD X, address
  SUB Y, X
  STORE2 moved
  RTS

directive_def:
  CALL skip_spaces
  IFEQ X, '"', @string
  IFEQ X, 0, @few
  LOAD X, pass
  IFLT X, 2, @skip
  CALL expression
  CALL to_byte
@one:
  CALL emit
@next:
  CALL skip_spaces
  IFEQ X, 0, @end
  CALL comma
  GOTO directive_def
@end:
  RTS
@few:
  PUT name_length, 0
  FAIL ERROR_MISSING
@skip:
  CALL skip_value
  GOTO @one
@string:
  ADI Z, 1
@character:
  CHAR X
  IFEQ X, '"', @string_end
  CALL escape
  CALL emit
  GOTO @character
@string_end:
  ADI Z, 1
  GOTO @next

; Goes to the comma after the value at Z, or to the end
skip_value:
  LDI Y, 0 ; Open brackets
@next:
  CHAR X
  IFEQ X, 0, @end
  IFEQ X, '(', @open
  IFEQ X, ')', @close
  IFEQ X, $27, @quote
  IFEQ X, '"', @quote
  IFEQ X, ',', @comma
@step:
  ADI Z, 1
  GOTO @next
@comma:
  IFNZ Y, @step
@end:
  RTS
@open:
  ADI Y, 1
  GOTO @step
@close:
  SUI Y, 1
  GOTO @step
@quote:
  CALL skip_quoted
  GOTO @next

; Z = after the string or character that starts at Z
skip_quoted:
  CHAR X
  PSH Y
  LDR Y, X
@next:
  ADI Z, 1
  CHAR X
  IFEQ X, 0, @end
  IFEQ X, '\\', @code
  EOR X, Y
  IFNZ X, @next
  ADI Z, 1
@end:
  POP Y
  RTS
@code:
  ADI Z, 1
  CHAR X
  IFNZ X, @next
  GOTO @end

place_of_file: ; Z = place of file X, files_page = its page
  LDR Z, X
  SHR X
  SHR X
  SHR X
  ADI X, files >> 8
  STORE files_page, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

;---------------------------------- Reading -----------------------------------

; Reads the next line of the file to line, without its comment. X is 0 at the end
; of the file.
read_line:
  LOAD X, source_high
  LOAD Z, source_low
  LDR M, X
  LDR N, Z
  LDM Y
  IFNZ Y, @more
  LDI X, 0
  RTS
@more:
  STORE @next + 1, X
  INC2 line_number
  LDI Y, 0
@next:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  IFLT X, ' ', @control
  IFEQ X, ';', @comment
  IFEQ X, $27, @quoted
  IFEQ X, '"', @quoted
@put:
  LDI M, line >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  IFEQ Y, $F0, @long
  ADI Z, 1
  IFNZ Z, @next
  CALL @page
  GOTO @next

@control:
  IFEQ X, 0, @end
  IFEQ X, '\n', @line_end
  LDI X, ' '
  GOTO @put

@comment: ; Until the end of the line
  LOAD X, @next + 1
  STORE @skip + 1, X
@skip:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  IFLT X, ' ', @maybe
@skipped:
  ADI Z, 1
  IFNZ Z, @skip
  CALL @page
  GOTO @comment
@maybe:
  IFEQ X, '\n', @line_end
  IFEQ X, 0, @end
  GOTO @skipped

@line_end:
  ADI Z, 1
  IFNZ Z, @end
  CALL @page
@end:
  STORE source_low, Z
  LOAD X, @next + 1
  STORE source_high, X
  LDI M, line >> 8
  LDR N, Y
  LDI X, 0
  STM X
  LOAD X, line_number + 1
  LDI Y, 31
  AND X, Y
  IFNZ X, @done
  CALL show_progress
  IFNZ X, assemble_stop
@done:
  LDI X, 1
  RTS

@page: ; The next half of the sector, or the next sector. Y does not change.
  LOAD X, @next + 1
  IFEQ X, source >> 8, @second
  PSH Y
  CALL load_source
  POP Y
  LDI Z, 0
  LDI X, source >> 8
  STORE @next + 1, X
  RTS
@second:
  ADI X, 1
  STORE @next + 1, X
  RTS

@long:
  PUT name_length, 0
  LOAD X, @next + 1 ; The rest is the next line
  STORE source_high, X
  STORE source_low, Z
  FAIL ERROR_LONG

@quoted: ; A ; in it is not a comment
  STORE read_quote, X
@quoted_put:
  LDI M, line >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  IFEQ Y, $F0, @long
  ADI Z, 1
  IFNZ Z, @quoted_next
  CALL @page
@quoted_next:
  LOAD M, @next + 1
  LDR N, Z
  LDM X
  IFLT X, ' ', @next
  IFEQ X, '\\', @code
  PSH X
  LOAD N, read_quote
  EOR X, N
  IFEQ X, 0, @quote_end
  POP X
  GOTO @quoted_put
@quote_end:
  POP X
  GOTO @put
@code: ; The next character does not end it
  LDI M, line >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  ADI Z, 1
  IFNZ Z, @code_next
  CALL @page
@code_next:
  LOAD M, @next + 1
  LDR N, Z
  LDM X
  IFLT X, ' ', @next
  GOTO @quoted_put

;------------------------------------ Output ----------------------------------

; The new program has another name until it is complete
start_output:
  LDI X, 0
  STORE output_started, X
  STORE output_size, X
  STORE output_size + 1, X
  STORE output_place, X
  STORE output_place + 1, X
  STORE debug_count, X
  STORE debug_page, X
  LDI X, 1
  CALL select_folder
  TEXT output_temporary
  INT FILE_DELETE
  LDI X, TYPE_PROGRAM
  TEXT output_temporary
  INT FILE_CREATE
  IFNZ X, output_error
  INT FILE_SWAP
  RTS

output_byte: ; The next byte of the file is X
  LOAD2 output_place
  ADI Y, line_bits >> 8
  LDR M, Y
  LDR N, Z
  STM X
  INC2 output_address
  INC2 output_size
  LOAD2 output_place
  ADI Z, 1
  STORE output_place + 1, Z
  IFNZ Z, @end
  ADI Y, 1
  STORE output_place, Y
  IFEQ Y, 2, output_write
@end:
  RTS

output_write:
  INT FILE_SWAP
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LOAD2 output_place
  INT FILE_WRITE
  PSH X
  INT FILE_SWAP
  PUT2 output_place, 0
  POP X
  IFNZ X, output_error
  RTS

output_error:
  PUT fatal, 1
  PUT name_length, 0
  FAIL ERROR_OUTPUT

end_output:
  LOAD X, run_t ; An error comes back here
  STORE run_t, T
  LOAD2 output_place
  IOR Y, Z
  IFEQ Y, 0, @written
  CALL output_write
@written:
  INT FILE_SWAP
  INT FILE_CLOSE
  IFNZ X, output_error
  PUT folder_now, 0
  LDI X, 1
  CALL select_folder
  TEXT output_name
  INT FILE_DELETE
  TEXT output_name
  STORE2 FILE_NEW
  TEXT output_temporary
  INT FILE_RENAME
  IFNZ X, output_error
  RTS

delete_output:
  INT FILE_SWAP
  INT FILE_CLOSE
  PUT folder_now, 0
  LDI X, 1
  CALL select_folder
  TEXT output_temporary
  INT FILE_DELETE
  RTS

output_temporary: .DEF "Studio new program", 0

; For the debugger: if the last line of a file made something, its address is kept:
; address, line (2 bytes both), file. 51 of them are in a page.
debug_line:
  LOAD X, emitted
  IFEQ X, 0, @end
  PUT emitted, 0
  LOAD X, debug_page
  IFEQ X, 0, @page
  LOAD X, debug_low
  IFEQ X, 255, @page
@store:
  LOAD Y, debug_page
  LOAD Z, debug_low
  LOAD X, line_address
  CALL store_put
  LOAD X, line_address + 1
  CALL store_put
  LOAD X, line_number
  CALL store_put
  LOAD X, line_number + 1
  CALL store_put
  LOAD X, file_now
  CALL store_write
  ADI Z, 1
  STORE debug_low, Z
@end:
  RTS
@page:
  LOAD X, debug_count
  IFEQ X, MAX_DEBUG, @end
  LDI X, 255
  CALL allocate
  IFEQ Z, 0, @found
  GOTO @end
@found:
  STORE debug_page, Y
  LOAD X, debug_count
  SET debug_pages, X, Y
  INC debug_count
  PUT debug_low, 0
  GOTO @store

;------------------------------------ Data ------------------------------------

PARAM_BYTES = 20
MAX_DEBUG   = 64

assemble_t: .RES 1
run_t:      .RES 1
pass:       .RES 1 ; 1: finding the values, 2: writing the program
run_number: .RES 1
changed:    .RES 1
unknown_constants: .RES 1
events:     .RES 2 ; Counts the labels, and what changes the address

address: .RES 2
moved:   .RES 2 ; .RUN: a label has the address + this

error_count: .RES 1
error_at:    .RES 2
fatal:       .RES 1
quiet:       .RES 1
quiet_t:     .RES 1

name_start:  .RES 1
name_length: .RES 1
name_hash:   .RES 1
name_place:  .RES 1
name_text:   .RES NAME_MAX + 1
kept_name:   .RES NAME_MAX + 1
kept_length: .RES 1
kept_hash:   .RES 1

value:     .RES 3
left:      .RES 3
factor:    .RES 3
rest:      .RES 3
new_value: .RES 3
new_label: .RES 1
unknown:   .RES 1
result_sign: .RES 1
rest_sign:   .RES 1

heap:        .RES 2
entry:       .RES 2
entry_flags: .RES 1
labelled:    .RES 1

scope_last: .RES 2 ; A scope is a number for the local names after a label

macro_depth:  .RES 1
macro_params: .RES 1
macro_flags:  .RES 1
macro_size:   .RES 1
macro_fixed:  .RES 1
macro_start:  .RES 2
macro_place:  .RES 32
macro_args:   .RES 16
macro_texts:  .RES 16
macro_scope:  .RES 32

arg_count: .RES 1
arg_end:   .RES 1
arg_start: .RES 1
arg_stop:  .RES 1
arg_first: .RES 1
first_arg: .RES 1
line_from: .RES 2

param_code: .RES 1
param_arg:  .RES 1

take_type:    .RES 1
take_1:       .RES 1
take_2:       .RES 1
take_start:   .RES 1
take_operand: .RES 1
take_length:  .RES 1
take_place:   .RES 1

file_count:  .RES 1
file_wanted: .RES 1
file_index:  .RES 1
file_offset: .RES 1
files_page:  .RES 1
folder_now:  .RES 1
include_depth: .RES 1
word_index:  .RES 1

source_state: .RES FILE_STATE ; These are kept while another file is included
source_low:   .RES 1
source_high:  .RES 1
line_number:  .RES 2
file_now:     .RES 1
old_address:  .RES 2
old_events:   .RES 2
scope:        .RES 2
source_end:
SOURCE_BYTES = source_end - source_state

read_quote: .RES 1

line_address: .RES 2
emitted:      .RES 1
debug_page:   .RES 1
debug_low:    .RES 1
debug_count:  .RES 1
debug_pages:  .RES MAX_DEBUG

output_started: .RES 1
output_address: .RES 2
output_first:   .RES 2
output_size:    .RES 2
output_place:   .RES 2
