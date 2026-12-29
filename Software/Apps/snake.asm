; Snake - A game for Desk08
;
; It uses POLL_EVENT, so the snake can move while nothing happens. The system
; counts the frames in ticks.

.INC "../Desk08/desk08.asm"

COLUMNS   = 30
ROWS      = 18
BOARD_ROW = 14 ; In the window, the board starts in column 1

SLOWEST = 9 ; Frames for a step
FASTEST = 3
FOOD_FOR_SPEED = 6 ; It gets faster after this many

UP    = 0
RIGHT = 1
DOWN  = 2
LEFT  = 3
NONE  = $FF

EMPTY = 0
BODY  = 1
FOOD  = 2

; The snake is in two rings of 256 bytes, from tail to head
snake_cols = $8000
snake_rows = $8100
board      = $8200 ; 32 bytes for a row

  APP 0, APP_NO_FILES
  .DEF $00, $00, $00
  .DEF $0F, $FC, $00
  .DEF $10, $02, $00
  .DEF $27, $F9, $00
  .DEF $28, $04, $80
  .DEF $27, $FA, $80
  .DEF $10, $04, $80
  .DEF $0F, $FC, $80
  .DEF $00, $02, $40
  .DEF $00, $01, $20
  .DEF $07, $FE, $20
  .DEF $08, $00, $20
  .DEF $13, $FF, $C0
  .DEF $12, $00, $38
  .DEF $12, $00, $44
  .DEF $11, $FF, $96
  .DEF $08, $00, $14
  .DEF $07, $FF, $F8
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  APP_BEGIN

  LDI X, 0
  STORE best, X
  STORE playing, X
  LOAD X, ticks
  STORE seed, X
  CALL clear_board
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN

; Nothing moves until a new game starts
idle:
  INT WAIT_EVENT
  IFEQ X, EVENT_CLOSE, quit
  IFEQ X, EVENT_MENU, @menu
  IFEQ X, EVENT_KEY, @key
  GOTO idle
@menu:
  IFEQ Z, 0, new_game
  GOTO quit
@key:
  IFEQ Y, KEY_ENTER, new_game
  IFEQ Y, KEY_ESCAPE, quit
  GOTO idle

quit:
  RTS

;------------------------------------ Game ------------------------------------

new_game:
  LOAD X, ticks ; The player decides when, so this is random
  LOAD Y, seed
  EOR X, Y
  STORE seed, X
  CALL clear_board
  LDI X, 0
  STORE score, X
  STORE tail, X
  STORE eaten, X
  STORE turned, X
  PUT head, 2
  PUT speed, SLOWEST
  PUT direction, RIGHT
  PUT queued, NONE
  PUT playing, 1
  LDI X, 0 ; 3 cells in the middle
@cell:
  STORE count, X
  LDR Z, X
  LDI Y, ROWS / 2
  POINT snake_rows
  LDR O, Z
  STM Y
  LDI O, 0
  LDR Y, Z
  ADI Y, COLUMNS / 2 - 2
  POINT snake_cols
  LDR O, Z
  STM Y
  LDI O, 0
  LDR X, Y
  LDI Y, ROWS / 2
  STORE cell_col, X
  STORE cell_row, Y
  LDI X, BODY
  CALL set_cell
  LOAD X, count
  ADI X, 1
  IFLT X, 3, @cell
  CALL place_food
  TEXT window
  INT WINDOW_REDRAW
  LOAD X, ticks
  STORE last_step, X

play:
  INT POLL_EVENT
  IFEQ X, EVENT_KEY, @key
  IFEQ X, EVENT_MENU, @menu
  IFEQ X, EVENT_CLOSE, quit
  LOAD X, ticks
  LOAD Y, last_step
  SUB X, Y
  LOAD Y, speed
  POINT play
  JLR X, Y
  LOAD X, ticks
  STORE last_step, X
  CALL step
  LOAD X, playing
  IFNZ X, play
  CALL draw_score
  GOTO idle
@menu:
  IFEQ Z, 0, new_game
  GOTO quit
@key:
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_ESCAPE, @stop
  IFEQ Y, ' ', @pause
  GOTO play
@up:
  LDI X, UP
  GOTO @turn
@right:
  LDI X, RIGHT
  GOTO @turn
@down:
  LDI X, DOWN
  GOTO @turn
@left:
  LDI X, LEFT
@turn: ; Only one turn in a step, the next one has to wait
  LOAD Y, turned
  IFNZ Y, @wait
  CALL turn
  GOTO play
@wait:
  STORE queued, X
  GOTO play
@stop:
  PUT playing, 0
  CALL draw_score
  GOTO idle
@pause:
  TEXT text_pause
  LDI X, 0
  INT ASK
  LOAD X, ticks
  STORE last_step, X
  GOTO play

; Turns to direction X, but not back
turn:
  LOAD Y, direction
  EOR Y, X
  IFEQ Y, 2, @end
  IFEQ Y, 0, @end
  STORE direction, X
  PUT turned, 1
@end:
  RTS

; Moves the snake by one cell
step:
  LOAD Z, head
  POINT snake_cols
  LDR O, Z
  LDM X
  POINT snake_rows
  LDM Y
  LDI O, 0
  STORE old_col, X
  STORE old_row, Y
  LOAD Z, direction
  IFEQ Z, UP, @up
  IFEQ Z, RIGHT, @right
  IFEQ Z, DOWN, @down
  SUI X, 1 ; A step out of the board is $FF or the size of the board
  GOTO @moved
@up:
  SUI Y, 1
  GOTO @moved
@right:
  ADI X, 1
  GOTO @moved
@down:
  ADI Y, 1
@moved:
  STORE new_col, X
  STORE new_row, Y
  IFLT X, COLUMNS, @col_ok
  GOTO game_over
@col_ok:
  IFLT Y, ROWS, @row_ok
  GOTO game_over
@row_ok:

  CALL new_cell
  STORE found, X
  IFEQ X, FOOD, @grow

  ; The tail moves first, so the head can go to its place
  LOAD Z, tail
  POINT snake_cols
  LDR O, Z
  LDM X
  POINT snake_rows
  LDM Y
  LDI O, 0
  STORE cell_col, X
  STORE cell_row, Y
  LDI X, EMPTY
  CALL set_cell
  CALL draw_cell
  LOAD X, tail
  ADI X, 1
  STORE tail, X
  CALL new_cell
  IFEQ X, BODY, game_over
@grow:

  LOAD X, old_col ; The old head is now a part of the body
  STORE cell_col, X
  LOAD X, old_row
  STORE cell_row, X
  CALL draw_body
  LOAD Z, head
  ADI Z, 1
  STORE head, Z
  LOAD X, new_col
  LOAD Y, new_row
  POINT snake_cols
  LDR O, Z
  STM X
  POINT snake_rows
  STM Y
  LDI O, 0
  STORE cell_col, X
  STORE cell_row, Y
  LDI X, BODY
  CALL set_cell
  CALL draw_head

  PUT turned, 0
  LOAD X, queued
  IFEQ X, NONE, @no_turn
  LDI Y, NONE
  STORE queued, Y
  CALL turn
@no_turn:

  LOAD X, found
  IFEQ X, FOOD, @eat
  RTS
@eat:
  LOAD X, score
  ADI X, 1
  STORE score, X
  LOAD Y, best
  POINT @no_record
  JLR X, Y
  STORE best, X
@no_record:
  IFEQ X, 250, game_over ; The rings are full
  LOAD X, eaten
  ADI X, 1
  STORE eaten, X
  PSH X
  TEXT sound_eat
  LDI X, 0
  INT PLAY_SOUND
  POP X
  IFLT X, FOOD_FOR_SPEED, @same_speed
  PUT eaten, 0
  LOAD X, speed
  IFEQ X, FASTEST, @same_speed
  SUI X, 1
  STORE speed, X
  TEXT sound_faster
  LDI X, 1
  INT PLAY_SOUND
@same_speed:
  CALL place_food
  CALL draw_cell
  GOTO draw_score

game_over:
  PUT playing, 0
  TEXT sound_crash
  LDI X, 0
  INT PLAY_SOUND
  TEXT sound_fall
  LDI X, 1
  INT PLAY_SOUND
  RTS

; Puts the food in a random empty cell, which is cell_col, cell_row after that
place_food:
  CALL random
  IFLT X, COLUMNS, @col_ok
  GOTO place_food
@col_ok:
  STORE cell_col, X
@row:
  CALL random
  IFLT X, ROWS, @row_ok
  GOTO @row
@row_ok:
  STORE cell_row, X
  CALL cell_address
  LDR M, Y
  LDR N, Z
  LDM X
  IFNZ X, place_food
  LDI X, FOOD
  GOTO set_cell

; X = random number, 0 - 31
random:
  LOAD X, seed
  LDR Y, X
  SHL X
  SHL X
  ADD X, Y ; * 5 + 113 goes through all the 256 numbers
  ADI X, 113
  STORE seed, X
  LOAD Y, ticks
  EOR X, Y
  SHR X
  SHR X
  SHR X
  RTS

;------------------------------------ Board -----------------------------------

clear_board:
  LDI Z, 0
  LDI X, EMPTY
@next:
  POINT board
  LDR O, Z
  STM X
  ADI M, 1
  STM X
  ADI M, 1
  STM X
  LDI O, 0
  ADI Z, 1
  IFNZ Z, @next
  RTS

; Y:Z = address of cell_col, cell_row
cell_address:
  LOAD Y, cell_row
  LDR Z, Y
  SHR Y
  SHR Y
  SHR Y
  ADI Y, board >> 8
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  LOAD X, cell_col
  ADD Z, X
  RTS

; The cell = X
set_cell:
  PSH X
  CALL cell_address
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  RTS

; X = the cell in front of the head
new_cell:
  LOAD X, new_col
  STORE cell_col, X
  LOAD X, new_row
  STORE cell_row, X
  CALL cell_address
  LDR M, Y
  LDR N, Z
  LDM X
  RTS

;----------------------------------- Drawing ----------------------------------

draw:
  BOX 0, BOARD_ROW - 2, COLUMNS + 2, ROWS * 8 + 4
  INT DRAW_FRAME
  CALL draw_score
  PUT cell_row, 0
@row:
  PUT cell_col, 0
@cell:
  CALL cell_address
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, EMPTY, @next
  CALL draw_cell
@next:
  LOAD X, cell_col
  ADI X, 1
  STORE cell_col, X
  IFLT X, COLUMNS, @cell
  LOAD X, cell_row
  ADI X, 1
  STORE cell_row, X
  IFLT X, ROWS, @row
  LOAD X, playing
  IFNZ X, @head
  RTS
@head:
  LOAD Z, head
  POINT snake_cols
  LDR O, Z
  LDM X
  POINT snake_rows
  LDM Y
  LDI O, 0
  STORE cell_col, X
  STORE cell_row, Y
  GOTO draw_head

; The box is the cell
cell_box:
  LOAD X, cell_col
  ADI X, 1
  STORE box_col, X
  LOAD X, cell_row
  SHL X
  SHL X
  SHL X
  ADI X, BOARD_ROW
  STORE box_row, X
  PUT box_w, 1
  PUT box_h, 8
  RTS

draw_cell:
  CALL cell_address
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, BODY, draw_body
  IFEQ X, FOOD, @food
  CALL cell_box
  LDI X, FILL_WHITE
  INT DRAW_FILL
  RTS
@food:
  CALL cell_box
  TEXT picture_food
  INT DRAW_PICTURE
  RTS

draw_body:
  CALL cell_box
  LDI X, FILL_BLUE
  INT DRAW_FILL
  RTS

draw_head:
  CALL cell_box
  TEXT picture_head
  INT DRAW_PICTURE
  RTS

draw_score:
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  WRITE 1, 2, text_score
  LDI Y, 0
  LOAD Z, score
  INT DRAW_NUMBER
  LDI X, ' ' ; The last number can be longer
  INT DRAW_CHAR
  LDI X, ' '
  INT DRAW_CHAR
  WRITE 12, 2, text_best
  LDI Y, 0
  LOAD Z, best
  INT DRAW_NUMBER
  LOAD X, playing
  IFNZ X, @playing
  WRITE 21, 2, text_start
  RTS
@playing:
  WRITE 21, 2, text_playing
  RTS

menus:
  .DEF "Game", 0, "New game", 0, "Quit", 0, 0
  .DEF 0

window:
  WINDOW 4, 24, 32, 172, FLAG_CLOSE, title, draw, 0

title:        .DEF "Snake", 0
text_score:   .DEF "Score ", 0
text_best:    .DEF "Best ", 0
text_start:   .DEF "Enter: new", 0
text_playing: .DEF "          ", 0
text_pause:   .DEF "The game is paused.", 0

sound_eat:    SOUND 500, WAVE_PULSE_4, 8, 0, 8, 60
sound_faster: SOUND 250, WAVE_TRIANGLE, 12, 0, 30, 25
sound_crash:  SOUND 200, WAVE_NOISE, 12, 3, 0, 0
sound_fall:   SOUND 400, WAVE_SAW, 8, 0, 45, -8

picture_food:
  .DEF %00001100
  .DEF %00010000
  .DEF %00111100
  .DEF %01111110
  .DEF %01111110
  .DEF %01111110
  .DEF %00111100
  .DEF %00000000
picture_head:
  .DEF %01111110
  .DEF %11111111
  .DEF %11011011
  .DEF %11111111
  .DEF %11111111
  .DEF %11011011
  .DEF %11100111
  .DEF %01111110

;------------------------------------ Data ------------------------------------

playing:   .RES 1
score:     .RES 1
best:      .RES 1
eaten:     .RES 1 ; Since the last change of the speed
speed:     .RES 1
last_step: .RES 1
seed:      .RES 1

head:      .RES 1 ; Place in the rings
tail:      .RES 1
direction: .RES 1
turned:    .RES 1 ; 1 if it has turned since the last step
queued:    .RES 1 ; The next turn, or NONE

old_col:   .RES 1
old_row:   .RES 1
new_col:   .RES 1
new_row:   .RES 1
found:     .RES 1 ; What was in the new cell
cell_col:  .RES 1
cell_row:  .RES 1
count:     .RES 1
program_end: ; Must be before the rings
