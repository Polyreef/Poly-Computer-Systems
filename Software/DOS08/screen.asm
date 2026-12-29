; DOS08 - The screens of the setup programs of DOS and Desk08
;
; Full screen, in text mode: a title, a text, options that can be selected, the
; keys in the last row, and a progress bar.
;
; The program contains these:
;
;   text_title     Title of every screen
;   OPTION_ROW     First row of the options

STATUS     = VIDEO + 24 * 80
FULL       = ' ' + $80 ; Characters of the progress bar
EMPTY      = $0F
BAR_LEFT   = 14
BAR_WIDTH  = 50 ; A column is 2 %
BAR_ROW    = 12
FILE_ROW   = 9
OPTION_COL = 6
MAX_OPTIONS = 5

;----------------------------------- Screen -----------------------------------

; Clears the screen, then prints the title and the text at Y:Z
screen:
  PSH Y
  PSH Z
  INT CLEAR
  SAY text_title
  PUT column, 0
@line:
  LDI X, $10 ; ─
  INT PUT_CHAR
  LOAD X, column
  ADI X, 1
  STORE column, X
  IFLT X, 80, @line
  POP Z
  POP Y
  INT PRINT
  RTS

; Shows the text at Y:Z in the last row, inverted. PUT_CHAR would scroll at its
; end.
status:
  LDI X, 0
@next:
  STORE column, X
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @fill
  CALL @put
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  LOAD X, column
  ADI X, 1
  GOTO @next
@fill:
  LDI X, ' '
  CALL @put
  LOAD X, column
  ADI X, 1
  STORE column, X
  IFLT X, 80, @fill
  RTS
@put:
  ADI X, $80
  PSH Y
  LOAD Y, column
  POINT STATUS
  LDR O, Y
  STM X
  LDI O, 0
  POP Y
  RTS

; X = the next key, without a cursor
get_key:
  LOAD X, KEY_STATUS
  IFEQ X, 0, get_key
  LOAD X, KEY_DATA
  RTS

; The user selects one of the option_count texts at options. X = its number or
; KEY_ESCAPE. If option_checks is not 0, every option has a check box that Space
; changes: option_marks.
select_option:
  PUT selected, 0
@draw:
  LDI X, 0
@next:
  CALL @option
  LOAD X, option
  ADI X, 1
  LOAD Y, option_count
  POINT @next
  JLR X, Y
@key:
  CALL get_key
  IFEQ X, KEY_UP, @up
  IFEQ X, KEY_DOWN, @down
  IFEQ X, ' ', @space
  IFEQ X, KEY_ESCAPE, @end
  IFEQ X, KEY_ENTER, @enter
  GOTO @key
@up:
  LOAD X, selected
  IFNZ X, @above
  LOAD X, option_count
@above:
  SUI X, 1
  GOTO @select
@down:
  LOAD X, selected
  ADI X, 1
  LOAD Y, option_count
  POINT @select
  JLR X, Y
  LDI X, 0
@select:
  STORE selected, X
  GOTO @draw
@space:
  LOAD X, option_checks
  IFEQ X, 0, @key
  LOAD X, selected
  POINT option_marks
  LDR O, X
  LDM X
  LDI Y, 1
  EOR X, Y
  STM X
  LDI O, 0
  GOTO @draw
@enter:
  LOAD X, selected
@end:
  RTS

@option: ; Draws option X
  STORE option, X
  LDR Y, X
  SHL Y
  ADI Y, OPTION_ROW
  LDI X, OPTION_COL
  INT MOVE_CURSOR
  LOAD X, option_checks
  IFEQ X, 0, @text
  LDI X, '['
  INT PUT_CHAR
  LOAD X, option
  POINT option_marks
  LDR O, X
  LDM X
  LDI O, 0
  IFEQ X, 0, @no_mark
  LDI X, 'X' - ' '
@no_mark:
  ADI X, ' '
  INT PUT_CHAR
  LDI X, ']'
  INT PUT_CHAR
  LDI X, ' '
  INT PUT_CHAR
@text:
  LOAD X, option
  LOAD Y, selected
  EOR X, Y
  IFNZ X, @print
  LDI X, $80
  INT SET_INVERT
@print:
  LOAD X, option
  SHL X
  POINT options
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  INT PRINT
  LDI X, 0
  INT SET_INVERT
  RTS

;---------------------------------- Progress ----------------------------------

; total = steps of the installation, the bar is empty
start_bar:
  LDI X, 0
  STORE bar, X
  STORE bar_rest, X
  GOTO draw_bar

; For copying.asm: 1K was copied, the bar gets BAR_WIDTH / total longer
show_progress:
  LOAD X, bar_rest
  ADI X, BAR_WIDTH
@column:
  LOAD Y, total
  POINT @store
  JLR X, Y
  SUB X, Y
  PSH X
  LOAD X, bar
  ADI X, 1
  STORE bar, X
  POP X
  GOTO @column
@store:
  STORE bar_rest, X

draw_bar:
  LDI X, BAR_LEFT
  LDI Y, BAR_ROW
  INT MOVE_CURSOR
  LDI X, 0
@next:
  STORE column, X
  LOAD Y, bar
  POINT @full
  JLR X, Y
  LDI X, EMPTY
  GOTO @put
@full:
  LDI X, FULL
@put:
  INT PUT_CHAR
  LOAD X, column
  ADI X, 1
  IFLT X, BAR_WIDTH, @next
  LDI X, ' '
  INT PUT_CHAR
  LOAD X, bar
  SHL X
  INT PRINT_NUMBER
  LDI X, '%'
  INT PUT_CHAR
  RTS

show_file: ; Shows its name
  TEXT text_file
  CALL show_text
  LOAD2 item
  INT PRINT
  RTS

; Shows the text at Y:Z above the bar
show_text:
  PSH Y
  PSH Z
  LDI X, BAR_LEFT
  LDI Y, FILE_ROW
  INT MOVE_CURSOR
  SAY text_spaces
  LDI X, BAR_LEFT
  LDI Y, FILE_ROW
  INT MOVE_CURSOR
  POP Z
  POP Y
  INT PRINT
  RTS

text_file:   .DEF "Copying ", 0
text_spaces: .DEF "                                        ", 0

options:       .RES MAX_OPTIONS * 2 ; Addresses of the texts
option_marks:  .RES MAX_OPTIONS     ; 1 = checked
option_count:  .RES 1
option_checks: .RES 1
selected:      .RES 1
option:        .RES 1
column:        .RES 1
total:         .RES 1 ; 205 at most, because of bar_rest
bar:           .RES 1
bar_rest:      .RES 1
