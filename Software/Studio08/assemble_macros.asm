; The part of the assembler that makes and uses macros, and includes files

;----------------------------------- Macros -----------------------------------

; The parameters of the macros that are being used, all of them are in the page
; args. A value has 1 at ARG_KNOWN, a text has its place in arg_texts there.
MAX_ARGS   = 42
ARG_HIGH   = 0
ARG_MIDDLE = MAX_ARGS
ARG_LOW    = MAX_ARGS * 2
ARG_KNOWN  = MAX_ARGS * 3
ARG_TEXT   = MAX_ARGS * 4

; Starts the macro at value + 1, its parameters are at Z
use_macro:
  PSH Z
  LOAD2 value + 1
  CALL store_at
  LDM X
  LDI O, 1
  LDM Y
  LDI O, 2
  LDM Z
  LDI O, 0
  STORE macro_params, X
  STORE macro_flags, Y
  LOAD X, pass
  IFEQ X, 2, @use
  IFEQ Z, 0, @use
  LDR X, Z ; Only its size matters
  POP Z
  GOTO add_address
@use:
  POP Z
  LOAD X, macro_depth
  IFLT X, MAX_MACROS, @possible
  PUT name_length, 0
  FAIL ERROR_DEEP
@possible:
  LOAD Y, value + 1
  SET macro_place, X, Y
  LOAD Y, value + 2
  ADI Y, 3
  SET macro_place + 16, X, Y
  LOAD Y, arg_count
  SET macro_args, X, Y
  STORE first_arg, Y
  LOAD Y, arg_end
  SET macro_texts, X, Y
  LOAD Y, scope
  SET macro_scope, X, Y
  LOAD Y, scope + 1
  SET macro_scope + 16, X, Y

  PUT name_length, 0
  CALL skip_spaces
  IFEQ X, 0, @counted
@arg:
  CALL take_arg
  INC arg_count
  CALL skip_spaces
  IFEQ X, 0, @counted
  CALL comma
  GOTO @arg
@counted:
  LOAD X, arg_count
  LOAD Y, first_arg
  SUB X, Y
  LOAD Y, macro_params
  IFLESS X, Y, @few
  IFLESS Y, X, @many
  INC macro_depth
  LOAD X, macro_flags
  LDI Y, MACRO_LOCALS
  AND X, Y
  IFNZ X, new_scope
  RTS
@few:
  FAIL ERROR_FEW
@many:
  FAIL ERROR_TOO_MANY

new_scope:
  LOAD X, scope_last + 1
  ADI X, 1
  IFNZ X, @same
  INC scope_last
  LDI X, $80
@same:
  STORE scope_last + 1, X
  STORE scope + 1, X
  LOAD X, scope_last
  STORE scope, X
  RTS

; The parameter at Z will be number arg_count
take_arg:
  LOAD X, arg_count
  IFLT X, MAX_ARGS, @fits
  FAIL ERROR_DEEP
@fits:
  STORE arg_start, Z
  LOAD X, macro_flags
  LDI Y, MACRO_TEXTUAL
  AND X, Y
  IFNZ X, @as_text
  CHAR X ; A register
  CALL register_number
  IFEQ X, 8, @try
  ADI Z, 1
  CHAR X
  SUI Z, 1
  IFEQ X, 0, @as_text
  IFEQ X, ',', @as_text
@try:
  LDR X, T ; The place of the address that CALL puts on the stack
  SUI X, 2
  STORE quiet_t, X
  PUT unknown, 0
  PUT quiet, 1
  CALL @value
  LDR Y, X
  PUT quiet, 0
  IFNZ Y, @as_text
  LOAD X, unknown
  IFNZ X, @as_text
  LOAD Y, arg_count
  LDI M, args >> 8
  LDR N, Y
  LDI X, 1
  ADI N, ARG_KNOWN
  STM X
  LOAD X, value
  LDI M, args >> 8
  LDR N, Y
  STM X
  LOAD X, value + 1
  LDI M, args >> 8
  LDR N, Y
  ADI N, ARG_MIDDLE
  STM X
  LOAD X, value + 2
  LDI M, args >> 8
  LDR N, Y
  ADI N, ARG_LOW
  STM X
  RTS
@value: ; X is 0 if the whole parameter is one value
  CALL parse_value
  CALL skip_spaces
  IFEQ X, 0, @whole
  IFEQ X, ',', @whole
  LDI X, 1
  RTS
@whole:
  LDI X, 0
  RTS

@as_text:
  LOAD Y, arg_count
  LDI M, args >> 8
  LDR N, Y
  ADI N, ARG_KNOWN
  LDI X, 0
  STM X
  LOAD X, arg_end
  LDI M, args >> 8
  LDR N, Y
  ADI N, ARG_TEXT
  STM X
  LOAD Z, arg_start
  CALL skip_value
  STORE arg_stop, Z
  LOAD Z, arg_start
  LOAD Y, arg_end
@character:
  LOAD X, arg_stop
  EOR X, Z
  IFEQ X, 0, @end
  CHAR X
  IFEQ X, '@', @local
  IFEQ X, 1, @has_scope
  IFEQ X, $27, @quoted
  IFEQ X, '"', @quoted
@put:
  CALL arg_put
  ADI Z, 1
  GOTO @character
@has_scope: ; It comes from another macro
  CALL arg_put
  ADI Z, 1
  CHAR X
  CALL arg_put
  ADI Z, 1
  CHAR X
  CALL arg_put
  ADI Z, 1
  CHAR X
  GOTO @name
@local: ; It belongs to this scope, not to the one of the macro
  LDI X, 1
  CALL arg_put
  LOAD X, scope
  CALL arg_put
  LOAD X, scope + 1
  CALL arg_put
  LDI X, '@'
@name:
  CALL arg_put
  ADI Z, 1
  CHAR X
  LDI M, classes >> 8
  LDR N, X
  LDM X
  SUI X, 1
  IFLT X, 2, @letter
  GOTO @character
@letter:
  CHAR X
  GOTO @name
@quoted:
  STORE arg_first, Z
  CALL skip_quoted
  LDR X, Z
  LOAD Z, arg_first
@quoted_next:
  PSH X
  CHAR X
  CALL arg_put
  POP X
  ADI Z, 1
  IFLESS Z, X, @quoted_next
  GOTO @character
@end:
  LDI X, 0
  CALL arg_put
  STORE arg_end, Y
  RTS

arg_put: ; X = next character of the text, Y = its place
  SET arg_texts, Y, X
  ADI Y, 1
  IFEQ Y, 0, @full
  RTS
@full:
  FAIL ERROR_DEEP

; Assembles the next line of the macro that is being used
macro_line:
  LOAD X, macro_depth
  SUI X, 1
  GET Y, macro_place, X
  GET Z, macro_place + 16, X
  GET X, macro_args, X
  STORE first_arg, X
@again:
  CALL store_at
  LDM X
  IFEQ X, LINE_PAGE, @page
  IFEQ X, LINE_END, @macro_end
  CALL store_at
  LDI O, 1
  LDM X
  LDI O, 2
  LDM O
  PSH O
  LDI O, 0
  STORE value + 1, X
  POP X
  STORE value + 2, X
  CALL store_at
  LDM X
  STORE value, X
  STORE2 line_from
  CALL store_at
  LDR X, M
  LDR Y, N
  ADI Y, 3
  STORE @from + 1, X
  STORE @from + 3, Y
  LDI Z, 0
  LDI Y, 0
@from:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  LDI O, 0
  ADI Z, 1
  IFLT X, $80, @plain
  GOTO @param
@plain:
  LDI M, line >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  IFNZ X, @from
  LOAD X, line_from + 1 ; The next line
  ADD X, Z
  ADI X, 3
  PSH X
  LOAD X, macro_depth
  SUI X, 1
  POP Y
  SET macro_place + 16, X, Y ; There is always something after it in the page
  LOAD Z, line_from
  SET macro_place, X, Z

  LDI Z, 0
  LOAD X, value
  IFEQ X, 0, assemble_line
  IFEQ X, WORD_MACRO, use_macro
  PSH X
  LOAD X, value + 1
  POP Y
  IFEQ Y, WORD_DIRECTIVE, directive
  GOTO instruction
@page:
  ADI Y, 1
  LDI Z, 0
  GOTO @again

@macro_end:
  LOAD X, macro_depth
  SUI X, 1
  STORE macro_depth, X
  GET Y, macro_args, X
  STORE arg_count, Y
  GET Y, macro_texts, X
  STORE arg_end, Y
  GET Y, macro_scope, X
  STORE scope, Y
  GET Y, macro_scope + 16, X
  STORE scope + 1, Y
  RTS

@param: ; X = code + number of the parameter
  STORE param_code, X
  PSH Z
  LDI Z, $1F
  AND X, Z
  LOAD Z, first_arg
  ADD X, Z
  STORE param_arg, X
  LDI M, args >> 8
  LDR N, X
  ADI N, ARG_KNOWN
  LDM Z
  IFEQ Z, 0, @insert
  LOAD Z, param_code ; 80, A0, C0 -> 2, 3, 4
  SHR Z
  SHR Z
  SHR Z
  SHR Z
  SHR Z
  SUI Z, 2
  LDI M, line >> 8
  LDR N, Y
  STM Z
  ADI X, $80
  ADI N, 1
  STM X
  ADI Y, 2
  POP Z
  GOTO @from
@insert:
  LOAD X, param_code
  IFLT X, $A0, @text
  LDI X, '('
  CALL @put
@text:
  LOAD X, param_arg
  LDI M, args >> 8
  LDR N, X
  ADI N, ARG_TEXT
  LDM Z
@text_next:
  LDI M, arg_texts >> 8
  LDR N, Z
  LDM X
  IFEQ X, 0, @text_end
  CALL @put
  ADI Z, 1
  GOTO @text_next
@text_end:
  LOAD X, param_code
  IFLT X, $A0, @done
  IFLT X, $C0, @high
  LDI X, ')'
  CALL @put
  LDI X, '&'
  CALL @put
  LDI X, '2'
  CALL @put
  LDI X, '5'
  CALL @put
  LDI X, '5'
  CALL @put
@done:
  POP Z
  GOTO @from
@high:
  LDI X, ')'
  CALL @put
  LDI X, '>'
  CALL @put
  LDI X, '8'
  CALL @put
  GOTO @done
@put:
  LDI M, line >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  IFEQ Y, $F0, @long
  RTS
@long:
  PUT name_length, 0
  FAIL ERROR_LONG

; .MAC: the rest of the line is its name and parameters. It is only read in the
; first run.
directive_macro:
  LOAD X, run_number
  IFEQ X, 1, @define
@skip:
  CALL read_line
  IFEQ X, 0, @no_end
  CALL is_macro_end
  IFEQ X, 0, @skip
  RTS
@no_end:
  PUT name_length, 0
  FAIL ERROR_CAM

@define:
  CALL skip_spaces
  CALL read_word
  LOAD X, name_length
  IFLT X, 2, @no_name
  CALL find_name
  IFEQ X, 0, @new
  FAIL ERROR_USED_NAME
@no_name:
  FAIL ERROR_PARAMETER
@new:
  LDI Y, 0
@keep:
  GET X, name_text, Y
  SET kept_name, Y, X
  ADI Y, 1
  LOAD X, name_length
  IFLESS Y, X, @keep
  LOAD X, name_length
  STORE kept_length, X
  LOAD X, name_hash
  STORE kept_hash, X
  LDI X, 0
  STORE macro_flags, X
  STORE macro_size, X
  STORE macro_params, X
  PUT macro_fixed, 1
  CALL skip_spaces
  IFEQ X, 0, @params_done
@param:
  CALL skip_spaces
  CALL raw_name
  LOAD X, name_length
  IFEQ X, 0, @no_name
  IFLT X, PARAM_BYTES, @short
  GOTO @no_name
@short:
  LOAD X, name_text
  IFEQ X, '@', @no_name
  LOAD X, macro_params
  IFEQ X, MAX_PARAMS, @no_name
  CALL param_place ; Y = its place in the page params
  PSH Z
  LDI Z, 0
@param_letter:
  GET X, name_text, Z
  SET params, Y, X
  ADI Y, 1
  ADI Z, 1
  LOAD X, name_length
  IFLESS Z, X, @param_letter
  LDI X, 0
  SET params, Y, X
  POP Z
  INC macro_params
  CALL skip_spaces
  IFEQ X, 0, @params_done
  CALL comma
  GOTO @param

@params_done:
  LDI X, 4 ; Its first 3 bytes, and there must be something after them
  CALL allocate
  STORE2 macro_start
  ADI Z, 3
  STORE heap + 1, Z
@line:
  CALL read_line
  IFEQ X, 0, @no_end
  CALL is_macro_end
  IFNZ X, @finish
  LDI Z, 0
  CALL skip_spaces
  IFEQ X, 0, @line
  CALL macro_take_line
  GOTO @line

@finish:
  LOAD2 heap
  LDI X, LINE_END
  CALL store_put
  STORE heap + 1, Z
  STORE heap, Y
  LOAD2 macro_start
  LOAD X, macro_params
  CALL store_put
  LOAD X, macro_flags
  CALL store_put
  LOAD X, macro_fixed
  IFEQ X, 0, @size
  LOAD X, macro_size
@size:
  CALL store_put
  LDI Y, 0
@back:
  GET X, kept_name, Y
  SET name_text, Y, X
  ADI Y, 1
  LOAD X, kept_length
  IFLESS Y, X, @back
  COPY name_length, kept_length
  COPY name_hash, kept_hash
  PUT new_value, WORD_MACRO
  COPY new_value + 1, macro_start
  COPY new_value + 2, macro_start + 1
  PUT new_label, 0
  GOTO new_entry

; X is not 0 if the line is .CAM
is_macro_end:
  LDI Z, 0
  CALL skip_spaces
  IFEQ X, '.', @maybe
@no:
  LDI X, 0
  RTS
@maybe:
  ADI Z, 1
  CHAR X
  CALL capital
  IFEQ X, 'M', @other
  IFEQ X, 'C', @1
  GOTO @no
@1:
  ADI Z, 1
  CHAR X
  CALL capital
  IFEQ X, 'A', @2
  GOTO @no
@2:
  ADI Z, 1
  CHAR X
  CALL capital
  IFEQ X, 'M', @yes
  GOTO @no
@yes:
  LDI X, 1
  RTS
@other:
  ADI Z, 1
  CHAR X
  CALL capital
  IFEQ X, 'A', @error
  GOTO @no
@error:
  PUT name_length, 0
  FAIL ERROR_MACRO

; Reads the letters of the name at Z, without a scope
raw_name:
  LDI Y, 0
  STORE name_hash, Y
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

param_place: ; Y = X * PARAM_BYTES
  LDR Y, X
  SHL Y
  SHL Y
  ADD Y, X
  SHL Y
  SHL Y
  RTS

; X = number of the parameter with the name in name_text, or $FF
find_param:
  PSH Z
  LDI X, 0
@next:
  STORE param_arg, X
  LOAD Y, macro_params
  IFSAME X, Y, @none
  CALL param_place
  LDI Z, 0
@letter:
  LOAD X, name_length
  IFSAME X, Z, @end
  GET X, params, Y
  GET M, name_text, Z
  EOR X, M
  IFNZ X, @different
  ADI Y, 1
  ADI Z, 1
  GOTO @letter
@end:
  GET X, params, Y
  IFNZ X, @different
  LOAD X, param_arg
  POP Z
  RTS
@different:
  LOAD X, param_arg
  ADI X, 1
  GOTO @next
@none:
  LDI X, $FF
  POP Z
  RTS

; Adds the line to the macro, its first character is at Z
macro_take_line:
  LDI Y, 0
  STORE take_type, Y
  STORE take_1, Y
  STORE take_2, Y
  STORE take_operand, Y
  STORE take_length, Y
  CHAR X
  IFEQ X, '.', @word
  STORE take_start, Z
  CALL raw_name
  LOAD X, name_length
  IFEQ X, 0, @as_text
  CALL skip_spaces
  IFEQ X, ':', @label
  IFEQ X, '=', @label
  CALL find_param
  IFLT X, MAX_PARAMS, @as_text
  LOAD Z, take_start
@word:
  STORE take_start, Z
  CALL read_word
  CALL find_name
  IFEQ X, 0, @as_text
  COPY take_type, value
  COPY take_1, value + 1
  COPY take_2, value + 2
  LOAD X, value
  IFEQ X, WORD_INSTRUCTION, @instruction
  IFEQ X, WORD_MACRO, @macro
  PUT macro_fixed, 0
  GOTO @copy
@instruction:
  LDI Y, 1
  LOAD X, value + 1
  IFLT X, 16, @add
  LDI Y, 2
  GOTO @add
@macro:
  PSH Z
  LOAD2 value + 1
  ADI Z, 2
  CALL store_read
  LDR Y, X
  POP Z
  IFNZ Y, @add
  PUT macro_fixed, 0
@add:
  LOAD X, macro_size
  ADD X, Y
  STORE macro_size, X
  IFLESS X, Y, @too_long
  GOTO @copy
@too_long:
  PUT macro_fixed, 0
  GOTO @copy
@label:
  CALL find_param
  IFLT X, MAX_PARAMS, @textual
  GOTO @as_text
@textual:
  CALL set_textual
@as_text:
  PUT macro_fixed, 0
  LOAD Z, take_start

@copy:
  CHAR X
  IFEQ X, 0, @end
  IFEQ X, ' ', @space
  IFEQ X, $27, @quoted
  IFEQ X, '"', @quoted
  LDI M, classes >> 8
  LDR N, X
  LDM X
  SUI X, 1
  IFLT X, 2, @name
  CHAR X
  IFEQ X, ',', @comma
@put:
  CALL take_put
  ADI Z, 1
  GOTO @copy
@space: ; Only the lines without a known word need them
  LOAD Y, take_type
  IFEQ Y, 0, @put
  ADI Z, 1
  GOTO @copy
@comma:
  CALL take_operand_end
  LDI X, ','
  CALL take_put
  COPY take_operand, take_length
  ADI Z, 1
  GOTO @copy
@quoted:
  STORE arg_first, Z
  CALL skip_quoted
  LDR X, Z
  LOAD Z, arg_first
@quoted_next:
  PSH X
  CHAR X
  CALL take_put
  POP X
  ADI Z, 1
  IFLESS Z, X, @quoted_next
  GOTO @copy
@name:
  CALL raw_name
  LOAD X, name_text
  IFEQ X, '@', @local
@param:
  CALL find_param
  IFLT X, MAX_PARAMS, @is_param
  LDI Y, 0
@name_letter:
  PSH Y
  GET X, name_text, Y
  CALL take_put
  POP Y
  ADI Y, 1
  LOAD X, name_length
  IFLESS Y, X, @name_letter
  GOTO @copy
@is_param:
  ADI X, $80
  CALL take_put
  GOTO @copy
@local:
  LOAD X, macro_flags
  LDI Y, MACRO_LOCALS
  IOR X, Y
  STORE macro_flags, X
  GOTO @param

@end:
  CALL take_operand_end
  LDI X, 0
  CALL take_put
  LOAD2 heap ; Is there space for it in this page, and for 1 byte after it?
  LOAD X, take_length
  ADI X, 4
  ADD X, Z
  IFLESS X, Z, @page
@store:
  LOAD X, take_type
  CALL store_put
  LOAD X, take_1
  CALL store_put
  LOAD X, take_2
  CALL store_put
  LDI X, 0
@byte:
  STORE take_place, X
  LDI M, taken >> 8
  LDR N, X
  LDM X
  CALL store_put
  INC take_place
  LOAD M, take_length
  EOR X, M
  IFEQ X, 0, @stored
  LOAD X, take_place
  GOTO @byte
@stored:
  STORE2 heap
  RTS
@page:
  LDI X, LINE_PAGE
  CALL store_write
  ADI Y, 1
  LDI Z, 0
  IFLT Y, STORE_SIZE >> 8, @store
  PUT fatal, 1
  FAIL ERROR_MEMORY

set_textual:
  LOAD X, macro_flags
  LDI Y, MACRO_TEXTUAL
  IOR X, Y
  STORE macro_flags, X
  RTS

take_put: ; X = next character of the line, Z does not change
  LOAD Y, take_length
  LDI M, taken >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  STORE take_length, Y
  IFEQ Y, $F0, @long
  RTS
@long:
  PUT name_length, 0
  FAIL ERROR_LONG

; (name) >> 8 and (name) & $FF are only one code
take_operand_end:
  LOAD X, take_type
  IFEQ X, 0, @end
  PSH Z
  LOAD Y, take_operand
  LOAD Z, take_length
  SUB Z, Y
  IFEQ Z, 6, @high
  IFEQ Z, 7, @low
@no:
  POP Z
@end:
  RTS
@high: ; ( name ) > > 8
  LDI Z, high_form & $FF
  GOTO @compare
@low:
  LDI Z, low_form & $FF
@compare:
  LDI M, taken >> 8
  LDR N, Y
  LDM X
  PSH Y
  LDI M, high_form >> 8
  LDR N, Z
  LDM Y
  IFEQ Y, 0, @yes
  IFEQ Y, 1, @param
  EOR X, Y
  POP Y
  IFNZ X, @no
  GOTO @step
@param:
  POP Y
  IFLT X, $80, @no
  STORE param_code, X
@step:
  ADI Y, 1
  ADI Z, 1
  GOTO @compare
@yes:
  POP Y
  LDI X, $20
  IFLT Z, low_form & $FF, @add
  LDI X, $40
@add:
  LOAD Y, param_code
  ADD X, Y
  LOAD Y, take_operand
  LDI M, taken >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  STORE take_length, Y
  GOTO @no

;---------------------------------- Including ---------------------------------

; A file has 32 bytes in the page files: its name, 1 at FILE_LIBRARY if it belongs
; to Desk08, 1 at FILE_PURE if it contains nothing but values and macros. It is
; only read once then.
FILE_LIBRARY = 21
FILE_PURE    = 22

directive_include:
  CALL skip_spaces
  IFEQ X, '"', @name
@bad:
  PUT name_length, 0
  FAIL ERROR_STRING
@name:
  ADI Z, 1
@part:
  LDI Y, 0 ; Only what is after the last / matters
@next:
  CHAR X
  ADI Z, 1
  IFEQ X, 0, @bad
  IFEQ X, '"', @end
  IFEQ X, '/', @part
  IFEQ X, '\\', @part
  IFEQ Y, NAME_BYTES - 1, @bad
  SET name_text, Y, X
  ADI Y, 1
  GOTO @next
@end:
  STORE name_length, Y
  IFEQ Y, 0, @bad
  LDI X, 0
@fill:
  SET name_text, Y, X
  ADI Y, 1
  IFLT Y, NAME_BYTES, @fill
  CALL skip_spaces
  IFNZ X, @bad

  LDI X, 0 ; Is it a known one?
@file:
  LOAD Y, file_count
  IFSAME X, Y, @new
  STORE file_wanted, X
  CALL place_of_file
  LDI X, 0
@compare:
  STORE file_index, X
  GET Y, name_text, X
  PSH Y
  LOAD X, file_index
  ADD X, Z
  LOAD M, files_page
  LDR N, X
  LDM X
  POP Y
  EOR X, Y
  IFNZ X, @different
  IFEQ Y, 0, @known
  LOAD X, file_index
  ADI X, 1
  GOTO @compare
@different:
  LOAD X, file_wanted
  ADI X, 1
  GOTO @file

@known:
  LOAD X, file_wanted
  CALL place_of_file
  LOAD M, files_page
  LDR N, Z
  ADI N, FILE_PURE
  LDM X
  IFEQ X, 0, @open
  RTS

@new:
  IFEQ X, MAX_FILES, @many
  STORE file_wanted, X
  CALL place_of_file
  LDI X, 0
@store:
  STORE file_index, X
  GET Y, name_text, X
  PSH Y
  LOAD X, file_index
  ADD X, Z
  LOAD M, files_page
  LDR N, X
  POP Y
  STM Y
  LOAD X, file_index
  ADI X, 1
  IFLT X, NAME_BYTES, @store
  LOAD M, files_page
  LDR N, Z
  ADI N, FILE_LIBRARY
  LDI X, 0
  STM X
  ADI N, 1
  STM X
  INC file_count
@open:
  LOAD X, include_depth
  IFEQ X, MAX_INCLUDES, @deep
  CALL include_place ; Keeps where this file is
  LDI Y, 0
@keep:
  GET X, source_state, Y
  LDI M, includes >> 8
  LDR N, Z
  STM X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, SOURCE_BYTES, @keep
  LOAD X, file_wanted
  CALL open_source
  IFNZ X, @not_found
  INC include_depth
  GOTO new_scope
@many:
  FAIL ERROR_FILES
@deep:
  FAIL ERROR_DEEP
@not_found: ; The old one continues
  CALL reopen_source
  FAIL ERROR_FILE

include_place: ; Z = place for include number X, 32 bytes for each
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

; Opens file X from its start. X is not 0 if it is not there.
open_source:
  STORE file_now, X
  CALL place_of_file
  STORE file_offset, Z
  LOAD M, files_page
  LDR N, Z
  ADI N, FILE_LIBRARY
  LDM X
  IFNZ X, @library
  LDI X, 1
  CALL select_folder
  IFNZ X, @library
  CALL @open
  IFEQ X, 0, @opened
@library:
  LOAD X, files_page
  LOAD N, file_offset
  LDR M, X
  ADI N, FILE_LIBRARY
  LDI X, 1
  STM X
  LDI X, 2
  CALL select_folder
  IFNZ X, @end
  CALL @open
  IFNZ X, @end
@opened:
  LDI X, 0
  STORE line_number, X
  STORE line_number + 1, X
  STORE source_low, X
  COPY old_address, address
  COPY old_address + 1, address + 1
  COPY old_events, events
  COPY old_events + 1, events + 1
  CALL load_source
  LDI X, 0
@end:
  RTS
@open:
  LOAD Y, files_page
  LOAD Z, file_offset
  INT FILE_OPEN
  RTS

; Selects the folder of the project (X = 1) or the one of Desk08 (2)
select_folder:
  LOAD Y, folder_now
  EOR Y, X
  IFEQ Y, 0, @selected
  STORE folder_now, X
  IFEQ X, 1, project_folder
  GOTO library_folder
@selected:
  LDI X, 0
  RTS

; Reads the next sector of the file. A 0 is after its last character.
load_source:
  LDI Z, 0
@keep: ; The place of this sector, to be able to come back
  GET X, state_now, Z
  SET source_state, Z, X
  ADI Z, 1
  IFLT Z, FILE_STATE, @keep
  PUT IO_ADDR_H, source >> 8
  STORE source_high, X
  PUT IO_ADDR_L, 0
  LOAD X, state_now + 9 ; How many bytes are left
  LOAD Y, state_now + 10
  LOAD Z, state_now + 11
  IFNZ X, @full
  IFLT Y, 2, @last
@full:
  LDI X, 1
  INT FILE_READ
  IFNZ X, @problem
  RTS
@last:
  PSH Y
  PSH Z
  LDI X, 1
  INT FILE_READ
  POP Z
  POP Y
  ADI Y, source >> 8
  LDR M, Y
  LDR N, Z
  LDI Y, 0
  STM Y
  IFEQ X, FILE_END, @read
  IFNZ X, @problem
@read:
  RTS
@problem:
  PUT fatal, 1
  PUT name_length, 0
  FAIL ERROR_FILE

; Goes back to the file that included this one, X is 0 if there is none
close_source:
  LOAD X, run_number
  IFLT X, 2, @first_run
@back:
  LOAD X, include_depth
  IFNZ X, @possible
  RTS
@possible:
  SUI X, 1
  STORE include_depth, X
  CALL reopen_source
  LDI X, 1
  RTS

@first_run: ; Did it only have values and macros?
  LOAD X, address
  LOAD Y, old_address
  EOR X, Y
  IFNZ X, @back
  LOAD X, address + 1
  LOAD Y, old_address + 1
  EOR X, Y
  IFNZ X, @back
  LOAD X, events
  LOAD Y, old_events
  EOR X, Y
  IFNZ X, @back
  LOAD X, events + 1
  LOAD Y, old_events + 1
  EOR X, Y
  IFNZ X, @back
  LOAD X, file_now
  IFEQ X, 0, @back
  CALL place_of_file
  LOAD M, files_page
  LDR N, Z
  ADI N, FILE_PURE
  LDI X, 1
  STM X
  LOAD X, scope ; The other runs will not have its scope either
  LOAD Y, scope + 1
  SUI Y, 1
  IFLT Y, $80, @borrow
  GOTO @before
@borrow:
  LDI Y, $FF
  SUI X, 1
@before:
  STORE scope_last, X
  STORE scope_last + 1, Y
  GOTO @back

; Continues the file of include_depth
reopen_source:
  LOAD X, include_depth
  CALL include_place
  LDI Y, 0
@next:
  LDI M, includes >> 8
  LDR N, Z
  LDM X
  SET source_state, Y, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, SOURCE_BYTES, @next
  LDI Z, 0
@state:
  GET X, source_state, Z
  SET state_now, Z, X
  ADI Z, 1
  IFLT Z, FILE_STATE, @state
  LOAD X, source_high ; load_source changes it
  PSH X
  CALL load_source
  POP X
  STORE source_high, X
  RTS

forms: ; They must be in one page
.ORG ((forms + 15) / 16) * 16
high_form: .DEF "(", 1, ")>>8", 0
low_form:  .DEF "(", 1, ")&$FF", 0
