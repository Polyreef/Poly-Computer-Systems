; The part of the assembler that is only used before it starts

prepare:
  LDI X, 0
  STORE error_count, X
  STORE fatal, X
  STORE quiet, X
  STORE folder_now, X
  STORE events, X
  STORE events + 1, X
  STORE run_number, X
  STORE emitted, X
  STORE new_label, X
  LDR Z, X
@clear:
  LDI M, heads >> 8
  LDR N, Z
  STM X
  ADI M, 1
  STM X
  LDI M, classes >> 8
  STM X
  ADI Z, 1
  IFNZ Z, @clear
  PUT heap, 1
  PUT heap + 1, 0

  LDI X, 'a' ; What each character can be
  LDI Y, 26
  LDI Z, 1
  CALL @range
  LDI X, 'A'
  LDI Y, 26
  CALL @range
  LDI X, '_'
  LDI Y, 1
  CALL @range
  LDI X, '@'
  LDI Y, 1
  CALL @range
  LDI X, '0'
  LDI Y, 10
  LDI Z, 2
  CALL @range
  LDI Y, 0
@operator:
  GET X, operator_list, Y
  IFEQ X, 0, @words
  ADI Y, 1
  GET Z, operator_list, Y
  ADI Y, 1
  LDI M, classes >> 8
  LDR N, X
  STM Z
  GOTO @operator
@range:
  LDI M, classes >> 8
  LDR N, X
  STM Z
  ADI X, 1
  SUI Y, 1
  IFNZ Y, @range
  RTS

@words: ; The instructions and the directives, 3 letters each
  LDI X, 0
@word:
  STORE word_index, X
  LDR Y, X
  SHL Y
  ADD Y, X
  LDI Z, 0
  STORE name_hash, Z
@letter:
  GET X, word_list, Y
  LDI M, line >> 8
  LDR N, Z
  ADI N, 1
  STM X
  ADI Y, 1
  ADI Z, 1
  IFLT Z, 3, @letter
  LDI M, line >> 8
  LDI N, 4
  LDI X, 0
  STM X
  LDI Z, 1
  LOAD X, word_index
  IFLT X, 32, @read
  LDI M, line >> 8
  LDI N, 0
  LDI X, '.'
  STM X
  LDI Z, 0
@read:
  CALL read_word
  LDI X, WORD_INSTRUCTION
  LOAD Y, word_index
  IFLT Y, 32, @kind
  LDI X, WORD_DIRECTIVE
  SUI Y, 32
@kind:
  STORE new_value, X
  STORE new_value + 1, Y
  CALL new_entry
  LOAD X, word_index
  ADI X, 1
  IFLT X, 40, @word

  PUT file_count, 1 ; File 0 is the program itself
  LDI Z, 0
@name:
  GET X, main_name, Z
  LDI M, files >> 8
  LDR N, Z
  STM X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  LDI X, 0
  STORE files + FILE_LIBRARY, X
  STORE files + FILE_PURE, X
  RTS

operator_list: ; Character, $10 + how tight it is
  .DEF '|', $11, '^', $12, '&', $13, '<', $14, '>', $14, '+', $15, '-', $15
  .DEF '*', $16, '/', $16, '%', $16, 0

word_list:
  .DEF "NOPJMPJSRRTSRTINOTSHLSHRSIRGIRSTRGTRSTMLDMPSHPOP"
  .DEF "INTADISUIJEIJLILDILDRLSRADDSUBANDIOREORJERJLRUNI"
  .DEF "ORGDEFRESRUNINCOPTMACCAM"
