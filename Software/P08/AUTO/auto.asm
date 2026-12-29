; AUTO v1 - Startup program of the Poly P08

.INC "../Common08/common08.asm"

; Go to addr if the first word of the line is the text at name
.MAC COMMAND name, addr
  TEXT name
  CALL compare
  IFEQ X, 0, addr
.CAM

COLOUR_TEXT = $1F ; White on blue
COLOUR_LOGO = $1E ; Yellow on blue

;------------------------------------ Start -----------------------------------

.ORG $0000

start:
  LDI O, 0
  LDI S, STACK >> 8
  LDI T, STACK & $FF
  LDI X, IVT >> 8
  STR X

  ; Unused interrupts return immediately. The hardware interrupts (0 - 7)
  ; need RTI, the others RTS.
  LDI Z, 0
@vector:
  LDI X, ignore_irq >> 8
  LDI Y, ignore_irq & $FF
  IFLT Z, 8 * 2, @store
  LDI X, ignore_int >> 8
  LDI Y, ignore_int & $FF
@store:
  LDI M, IVT >> 8
  LDR N, Z
  STM X
  ADI N, 1
  STM Y
  ADI Z, 2
  IFNZ Z, @vector

  HANDLER PUT_CHAR, text_put_char
  HANDLER PRINT, text_print
  HANDLER GET_KEY, text_get_key
  HANDLER CLEAR, text_clear
  HANDLER PRINT_HEX, text_print_hex
  HANDLER SET_COLOUR, text_set_colour
  HANDLER READ_LINE, text_read_line
  HANDLER WAIT_FRAME, text_wait_frame

  PUT view_h, MAIN_RAM >> 8
  PUT view_l, 0

  PUT colour, COLOUR_TEXT
  INT CLEAR
  PUT colour, COLOUR_LOGO
  SAY text_logo
  PUT colour, COLOUR_TEXT
  CALL info
  LOAD X, MAIN_RAM
  IFEQ X, 0, @no_program
  SAY text_loaded
@no_program:
  SAY text_welcome

;----------------------------------- Commands ---------------------------------

prompt:
  SAY text_prompt
  INT READ_LINE
  CALL split_line
  LOAD X, line_data
  IFEQ X, 0, prompt

  COMMAND name_help, do_help
  COMMAND name_clear, do_clear
  COMMAND name_info, do_info
  COMMAND name_colour, do_colour
  COMMAND name_view, do_view
  COMMAND name_set, do_set
  COMMAND name_run, do_run

  SAY text_unknown
  SAY line_data
  LDI X, '\n'
  INT PUT_CHAR
  GOTO prompt

do_help:
  SAY text_help
  GOTO prompt

do_clear:
  INT CLEAR
  GOTO prompt

do_info:
  CALL info
  GOTO prompt

; COLOUR nn
do_colour:
  LOAD X, SYS_MODEL
  IFEQ X, 1, @no_colours
  CALL parse_hex
  IFEQ X, 0, bad_number
  LOAD X, number_h
  IFNZ X, bad_number
  LOAD X, number_l
  LDI Y, $7F ; The highest bit would select the character RAM
  AND X, Y
  INT SET_COLOUR
  INT CLEAR
  GOTO prompt
@no_colours:
  SAY text_no_colours
  GOTO prompt

; VIEW [address]: 8 rows of 16 bytes, continues without an address
do_view:
  CALL parse_hex
  IFNZ X, @address
  LOAD X, digits
  IFNZ X, bad_number
  GOTO @start
@address:
  LOAD X, number_h
  STORE view_h, X
  LOAD X, number_l
  STORE view_l, X
@start:
  PUT rows_left, 8

@row:
  LOAD X, view_h
  INT PRINT_HEX
  LOAD X, view_l
  INT PRINT_HEX
  LDI X, ':'
  INT PUT_CHAR

  PUT count, 0
@byte:
  LDI X, ' '
  INT PUT_CHAR
  CALL @read
  INT PRINT_HEX
  LOAD X, count
  ADI X, 1
  STORE count, X
  IFLT X, 16, @byte

  LDI X, ' '
  INT PUT_CHAR
  LDI X, ' '
  INT PUT_CHAR
  PUT count, 0
@character:
  CALL @read
  IFLT X, ' ', @dot
  IFLT X, $7F, @print
@dot:
  LDI X, '.'
@print:
  INT PUT_CHAR
  LOAD X, count
  ADI X, 1
  STORE count, X
  IFLT X, 16, @character
  LDI X, '\n'
  INT PUT_CHAR

  LOAD X, view_l
  ADI X, 16
  STORE view_l, X
  IFLT X, 16, @next_page
  GOTO @same_page
@next_page:
  LOAD X, view_h
  ADI X, 1
  STORE view_h, X
@same_page:
  LOAD X, rows_left
  SUI X, 1
  STORE rows_left, X
  IFNZ X, @row
  GOTO prompt

; X = byte number count of the row
@read:
  LOAD Y, view_h
  LOAD Z, view_l
  LOAD X, count
  LDR M, Y
  LDR N, Z
  LDR O, X
  LDM X
  LDI O, 0
  RTS

; SET address value
do_set:
  CALL parse_hex
  IFEQ X, 0, bad_number
  LOAD X, number_h
  PSH X
  LOAD X, number_l
  PSH X
  CALL parse_hex
  POP Z
  POP Y
  IFEQ X, 0, bad_number
  LOAD X, number_h
  IFNZ X, bad_number
  LOAD X, number_l
  LDR M, Y
  LDR N, Z
  STM X
  GOTO prompt

bad_number:
  SAY text_bad_number
  GOTO prompt

; The program can return with RTS
do_run:
  LOAD X, MAIN_RAM
  IFEQ X, 0, @no_program
  CALL MAIN_RAM

  ; Undo everything that would disturb AUTO
  LDI O, 0
  LDI X, $80
  SIR X
  PUT SYS_CTRL, 0
  STORE SYS_TIMER, X
  STORE GPU_CTRL, X
  STORE GPU_FONT, X
  STORE GPU_BANK, X
  STORE KEY_CTRL, X
  LOAD X, GPU_MODE
  IFEQ X, 80, prompt
  PUT GPU_MODE, 80
  INT CLEAR
  GOTO prompt
@no_program:
  SAY text_no_program
  GOTO prompt

;----------------------------------- Routines ---------------------------------

ignore_irq:
  RTI

ignore_int:
  RTS

; Prints the model and its parts
info:
  LOAD X, SYS_MODEL
  IFEQ X, 1, @model_1
  SAY text_model_2
  RTS
@model_1:
  SAY text_model_1
  RTS

; Makes the line uppercase, and ends the first word with 0
split_line:
  PUT argument, 0
  LDI Z, 0
@next:
  LDI M, line_data >> 8
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  IFEQ X, ' ', @space
  IFLT X, 'a', @keep
  IFLT X, 'z' + 1, @lowercase
  GOTO @keep
@lowercase:
  SUI X, 'a' - 'A'
  LDI M, line_data >> 8
  LDR N, Z
  STM X
@keep:
  ADI Z, 1
  GOTO @next
@space:
  LOAD X, argument
  IFNZ X, @keep
  LDI M, line_data >> 8
  LDR N, Z
  STM O
  LDR X, Z
  ADI X, 1
  STORE argument, X
  GOTO @keep
@end:
  LOAD X, argument
  IFNZ X, @done
  STORE argument, Z
@done:
  RTS

; Compares the text at Y:Z with the first word, X is 0 if they are the same.
; The index stays on the stack, because the jumps need O to be 0.
compare:
  LDI X, 0
  PSH X
@next:
  POP O
  LDR M, Y
  LDR N, Z
  LDM X
  POINT line_data
  LDM N
  EOR N, X
  ADI O, 1
  PSH O
  LDI O, 0
  PSH X
  LDR X, N
  IFEQ X, 0, @same
  POP X
  POP X
  LDI X, 1
  RTS
@same:
  POP X
  IFNZ X, @next
  POP X
  LDI X, 0
  RTS

; Reads the next hexadecimal number of the line. X is 1 if it is valid.
parse_hex:
  PUT digits, 0
  STORE number_h, X
  STORE number_l, X
@space:
  CALL @read
  IFEQ X, ' ', @space
@digit:
  IFEQ X, 0, @end
  IFEQ X, ' ', @end
  IFLT X, '0', @invalid
  IFLT X, '9' + 1, @decimal
  IFLT X, 'A', @invalid
  IFLT X, 'F' + 1, @letter
@invalid:
  PUT digits, 1
  LDI X, 0
  RTS
@letter:
  SUI X, 'A' - '9' - 1
@decimal:
  SUI X, '0'
  PSH X
  LOAD X, digits
  ADI X, 1
  STORE digits, X
  POP X
  LOAD Y, digits
  IFEQ Y, 5, @invalid

  ; Number = number * 16 + X
  LOAD Y, number_h
  SHL Y
  SHL Y
  SHL Y
  SHL Y
  LOAD Z, number_l
  SHR Z
  SHR Z
  SHR Z
  SHR Z
  IOR Y, Z
  STORE number_h, Y
  LOAD Z, number_l
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  IOR Z, X
  STORE number_l, Z
  CALL @read
  GOTO @digit
@end:
  LOAD X, digits
  IFEQ X, 0, @done
  LDI X, 1
@done:
  RTS

; X = next character, stays at the end of the line
@read:
  LOAD Z, argument
  LDI M, line_data >> 8
  LDR N, Z
  LDM X
  IFEQ X, 0, @read_done
  ADI Z, 1
  STORE argument, Z
@read_done:
  RTS

.INC "../Common08/text08.asm"

;------------------------------------- Text -----------------------------------

name_help:   .DEF "HELP", 0
name_clear:  .DEF "CLEAR", 0
name_info:   .DEF "INFO", 0
name_colour: .DEF "COLOUR", 0
name_view:   .DEF "VIEW", 0
name_set:    .DEF "SET", 0
name_run:    .DEF "RUN", 0

text_logo:
  .DEF "\n"
  .DEF "    ____   ___   ___\n"
  .DEF "   |  _ \\ / _ \\ ( _ )\n"
  .DEF "   | |_) | | | |/ _ \\\n"
  .DEF "   |  __/| |_| | (_) |\n"
  .DEF "   |_|    \\___/ \\___/   PERSONAL COMPUTER\n"
  .DEF "\n", 0

text_model_1:
  .DEF "   Poly P08 Model 1 - AUTO v1\n"
  .DEF "   C080 CPU, G020 graphics, 40K RAM\n\n", 0
text_model_2:
  .DEF "   Poly P08 Model 2 - AUTO v1\n"
  .DEF "   C080 CPU, G160 graphics, 168K RAM\n\n", 0

text_loaded:
  .DEF "   A program is loaded, type RUN to start it.\n", 0
text_welcome:
  .DEF "   Type HELP for the list of commands.\n\n", 0

text_prompt:
  .DEF "> ", 0

text_help:
  .DEF "   HELP                 This list\n"
  .DEF "   CLEAR                Clear the screen\n"
  .DEF "   INFO                 Show the parts of the computer\n"
  .DEF "   COLOUR 1F            Set the background (1) and the text (F) colour\n"
  .DEF "   VIEW 2000            Show the memory, VIEW alone continues\n"
  .DEF "   SET 2000 FF          Change a byte of the memory\n"
  .DEF "   RUN                  Start the program at 2000\n"
  .DEF "   All numbers are hexadecimal.\n", 0

text_unknown:    .DEF "Unknown command: ", 0
text_bad_number: .DEF "Invalid number\n", 0
text_no_program: .DEF "There is no program at 2000\n", 0
text_no_colours: .DEF "This model has no colours\n", 0

;------------------------------------- Data -----------------------------------

.ORG WORK_RAM

text_data: .RES 10

argument:  .RES 1 ; Where the next argument starts in the line
number_h:  .RES 1
number_l:  .RES 1
digits:    .RES 1
view_h:    .RES 1
view_l:    .RES 1
rows_left: .RES 1
count:     .RES 1

.ORG WORK_RAM + $100

line_data: .RES 256
