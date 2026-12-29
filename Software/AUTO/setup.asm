; AUTO - Settings and the setup screen

; The setup memory: signature, first drive, memory test, colour, checksum,
; startup sound
SETUP_SIGN   = SETUP
SETUP_ORDER  = SETUP + 1
SETUP_TEST   = SETUP + 2
SETUP_COLOUR = SETUP + 3
SETUP_CHECK  = SETUP + 4
SETUP_SOUND  = SETUP + 5 ; Old versions left it 0, the same as On

SIGN = $08

COLOUR_SETUP  = $1F ; White on blue
COLOUR_BAR    = $70 ; Black on light grey
COLOUR_HEAD   = $1E ; Yellow on blue
COLOUR_HELP   = $1B ; Bright cyan on blue
COLOUR_DIALOG = $4F ; White on red

ITEM_COLUMN  = 3
VALUE_COLUMN = 22
SPLIT_COLUMN = 48 ; Between the settings and the help
HELP_COLUMN  = SPLIT_COLUMN + 3

;----------------------------------- Settings ---------------------------------

default_settings:
  PUT set_order, 0
  STORE set_test, X
  STORE set_sound, X
  STORE set_saved, X
  PUT set_text, $F
  PUT set_back, $1
  RTS

; Loads them from the setup memory, or the default ones if it is not valid
load_settings:
  CALL default_settings
  CALL checksum
  LOAD Y, SETUP_CHECK
  POINT @same
  JER X, Y
  RTS
@same:
  LOAD X, SETUP_SIGN
  IFEQ X, SIGN, @sign_ok
  RTS
@sign_ok:
  LOAD X, SETUP_ORDER
  IFLT X, DRIVE_C + 1, @order_ok
  RTS
@order_ok:
  LOAD X, SETUP_TEST
  IFLT X, 2, @test_ok
  RTS
@test_ok:
  LOAD X, SETUP_SOUND
  IFLT X, 2, @sound_ok
  RTS
@sound_ok:
  LOAD X, SETUP_COLOUR
  IFLT X, $80, @colour_ok
  RTS
@colour_ok:
  LDI Y, $0F
  AND X, Y
  STORE set_text, X
  LOAD X, SETUP_COLOUR
  SHR X
  SHR X
  SHR X
  SHR X
  STORE set_back, X
  LOAD X, SETUP_ORDER
  STORE set_order, X
  LOAD X, SETUP_TEST
  STORE set_test, X
  LOAD X, SETUP_SOUND
  STORE set_sound, X
  PUT set_saved, 1
  RTS

save_settings:
  PUT SETUP_SIGN, SIGN
  LOAD X, set_order
  STORE SETUP_ORDER, X
  LOAD X, set_test
  STORE SETUP_TEST, X
  LOAD X, set_sound
  STORE SETUP_SOUND, X
  CALL get_colour
  STORE SETUP_COLOUR, X
  CALL checksum
  STORE SETUP_CHECK, X
  RTS

; X = checksum of the setup memory, never correct if every byte is 0
checksum:
  LDI X, $55
  LOAD Y, SETUP_SIGN
  ADD X, Y
  LOAD Y, SETUP_ORDER
  ADD X, Y
  LOAD Y, SETUP_TEST
  ADD X, Y
  LOAD Y, SETUP_COLOUR
  ADD X, Y
  LOAD Y, SETUP_SOUND
  ADD X, Y
  RTS

; X = background * 16 + text
get_colour:
  LOAD X, set_back
  CALL shift_left
  LOAD Y, set_text
  IOR X, Y
  RTS

set_colour:
  CALL get_colour
  INT SET_COLOUR
  RTS

shift_left:
  SHL X
  SHL X
  SHL X
  SHL X
  RTS

;--------------------------------- Setup screen -------------------------------

setup:
  PUT item, 0

  ; The colours can only be set if the model has them
  PUT item_count, 3
  LOAD X, SYS_MODEL
  IFEQ X, 1, setup_screen
  PUT item_count, 5

setup_screen:
  INK COLOUR_SETUP
  INT CLEAR

  CALL bar_colour
  LDI X, 0
  LDI Y, 0
  INT MOVE_CURSOR
  LDI X, ' '
  LDI Y, 80
  CALL repeat
  BLOCK 1, 0, text_setup_title
  LDI X, 0
  LDI Y, 23
  INT MOVE_CURSOR
  LDI X, ' '
  LDI Y, 80
  CALL repeat
  BLOCK 1, 23, text_setup_keys
  CALL normal_colour

  PUT box_col, 0
  PUT box_row, 1
  PUT box_width, 78
  PUT box_height, 20
  CALL draw_frame

  ; The line between the settings and the help
  LDI X, SPLIT_COLUMN
  LDI Y, 1
  INT MOVE_CURSOR
  LDI X, $16 ; Top
  INT PUT_CHAR
  PUT box_row, 2
@split:
  LDI X, SPLIT_COLUMN
  LOAD Y, box_row
  INT MOVE_CURSOR
  LDI X, $11 ; Vertical
  INT PUT_CHAR
  LOAD X, box_row
  ADI X, 1
  STORE box_row, X
  IFLT X, 22, @split
  LDI X, SPLIT_COLUMN
  LDI Y, 22
  INT MOVE_CURSOR
  LDI X, $17 ; Bottom
  INT PUT_CHAR

  INK COLOUR_HEAD
  BLOCK ITEM_COLUMN, 3, text_head_startup
  BLOCK HELP_COLUMN, 3, text_head_help
  BLOCK ITEM_COLUMN, 16, text_head_computer
  LOAD X, item_count
  IFEQ X, 3, @no_colours
  BLOCK ITEM_COLUMN, 9, text_head_colours
@no_colours:

  INK COLOUR_SETUP
  LOAD X, SYS_MODEL
  IFEQ X, 1, @model_1
  BLOCK ITEM_COLUMN, 18, text_info_2
  GOTO setup_items
@model_1:
  BLOCK ITEM_COLUMN, 18, text_info_1

setup_items:
  PUT row_item, 0
@next:
  CALL print_item
  LOAD X, row_item
  ADI X, 1
  STORE row_item, X
  LOAD Y, item_count
  POINT @next
  JLR X, Y

  LOAD X, item_count
  IFEQ X, 3, @no_sample
  BLOCK ITEM_COLUMN, 14, text_sample_name
  CALL set_colour
  BLOCK VALUE_COLUMN, 14, text_sample
@no_sample:

  ; The help of the selected setting
  INK COLOUR_HELP
  BLOCK HELP_COLUMN, 5, text_no_help
  PUT box_row, 5
  LOAD X, item
  SHL X
  POINT item_help
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  CALL print_block
  INK COLOUR_SETUP

setup_key:
  LOAD X, KEY_DATA
  IFEQ X, 0, setup_key
  IFEQ X, KEY_UP, @up
  IFEQ X, KEY_DOWN, @down
  IFEQ X, KEY_LEFT, @left
  IFEQ X, '-', @left
  IFEQ X, KEY_RIGHT, @right
  IFEQ X, '+', @right
  IFEQ X, KEY_ENTER, @right
  IFEQ X, KEY_F9, @default
  IFEQ X, KEY_F10, @save
  IFEQ X, KEY_ESCAPE, @exit
  GOTO setup_key

@save:
  TEXT text_ask_save
  CALL ask
  IFEQ X, 0, setup_screen
  CALL save_settings
  GOTO start

@exit:
  TEXT text_ask_exit
  CALL ask
  IFEQ X, 0, setup_screen
  GOTO start

@default:
  TEXT text_ask_default
  CALL ask
  IFEQ X, 0, setup_screen
  CALL default_settings
  GOTO setup_screen

@up:
  LOAD X, item
  IFNZ X, @not_first
  LOAD X, item_count
@not_first:
  SUI X, 1
  STORE item, X
  GOTO setup_items

@down:
  LOAD X, item
  ADI X, 1
  LOAD Y, item_count
  POINT @not_last
  JLR X, Y
  LDI X, 0
@not_last:
  STORE item, X
  GOTO setup_items

@left:
  PUT direction, -1
  GOTO @change
@right:
  PUT direction, 1
@change:
  LOAD X, item
  CALL get_value
  LOAD Y, direction
  ADD X, Y

  ; Continue at the other end
  LOAD Y, item
  POINT item_limits
  LDR O, Y
  LDM Y
  LDI O, 0
  IFEQ X, -1, @below
  POINT @in_range
  JLR X, Y
  LDI X, 0
  GOTO @in_range
@below:
  LDR X, Y
  SUI X, 1
@in_range:
  LOAD Y, item
  POINT set_values
  LDR O, Y
  STM X
  LDI O, 0
  IFLT Y, 3, setup_items

  ; The text would be invisible if the colours were the same
  LOAD X, set_text
  LOAD Y, set_back
  POINT @change
  JER X, Y
  GOTO setup_items

; X = value of setting X
get_value:
  POINT set_values
  LDR O, X
  LDM X
  LDI O, 0
  RTS

; Prints the row of setting row_item
print_item:
  LOAD X, row_item
  POINT item_rows
  LDR O, X
  LDM Y
  LDI O, 0
  STORE box_row, Y
  LDI X, ITEM_COLUMN
  INT MOVE_CURSOR
  TEXT item_names
  LOAD X, row_item
  CALL print_name

  ; The value of the selected one is inverted
  LOAD X, row_item
  LOAD Y, item
  POINT @selected
  JER X, Y
  GOTO @value
@selected:
  LDI X, $80
  INT SET_INVERT
@value:
  LDI X, VALUE_COLUMN
  LOAD Y, box_row
  INT MOVE_CURSOR
  LDI X, '['
  INT PUT_CHAR
  LOAD X, row_item
  CALL get_value
  LOAD Y, row_item
  IFEQ Y, 0, @order
  IFEQ Y, 1, @test
  IFEQ Y, 2, @sound
  TEXT colour_names
  GOTO @name
@order:
  TEXT order_names
  GOTO @name
@test:
  TEXT test_names
  GOTO @name
@sound:
  TEXT sound_names
@name:
  CALL print_name
  LDI X, ']'
  INT PUT_CHAR
  LDI X, 0
  INT SET_INVERT
  RTS

; Asks the question at Y:Z in a box, X is 1 if the answer is yes
ask:
  PSH Y
  PSH Z
  INK COLOUR_DIALOG
  LOAD X, SYS_MODEL
  IFEQ X, 1, @monochrome
  GOTO @draw
@monochrome:
  LDI X, $80
  INT SET_INVERT
@draw:
  PUT box_col, 20
  PUT box_row, 9
  PUT box_width, 38
  PUT box_height, 3
  CALL draw_frame
  PUT box_col, 23
  PUT box_row, 11
  POP Z
  POP Y
  CALL print_block
  CALL normal_colour
@key:
  LOAD X, KEY_DATA
  IFEQ X, 'y', @yes
  IFEQ X, 'Y', @yes
  IFEQ X, KEY_ENTER, @yes
  IFEQ X, 'n', @no
  IFEQ X, 'N', @no
  IFEQ X, KEY_ESCAPE, @no
  GOTO @key
@yes:
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS

; The title and the key bar: grey, or inverted if there are no colours
bar_colour:
  INK COLOUR_BAR
  LOAD X, SYS_MODEL
  IFEQ X, 1, @monochrome
  RTS
@monochrome:
  LDI X, $80
  INT SET_INVERT
  RTS

normal_colour:
  LDI X, 0
  INT SET_INVERT
  INK COLOUR_SETUP
  RTS

item_limits: .DEF 3, 2, 2, 16, 8
item_rows:   .DEF 5, 6, 7, 11, 12

item_help:
  .DEF help_order >> 8, help_order & $FF
  .DEF help_test >> 8, help_test & $FF
  .DEF help_sound >> 8, help_sound & $FF
  .DEF help_text >> 8, help_text & $FF
  .DEF help_back >> 8, help_back & $FF

item_names:
  .DEF "First drive    ", 0
  .DEF "Memory test    ", 0
  .DEF "Startup sound  ", 0
  .DEF "Text           ", 0
  .DEF "Background     ", 0

order_names:
  .DEF "Drive A        ", 0
  .DEF "Drive B        ", 0
  .DEF "Hard drive C   ", 0

test_names:
  .DEF "Quick          ", 0
  .DEF "Full           ", 0

sound_names:
  .DEF "On             ", 0
  .DEF "Off            ", 0

colour_names:
  .DEF "Black          ", 0
  .DEF "Blue           ", 0
  .DEF "Green          ", 0
  .DEF "Cyan           ", 0
  .DEF "Red            ", 0
  .DEF "Magenta        ", 0
  .DEF "Yellow         ", 0
  .DEF "Light grey     ", 0
  .DEF "Dark grey      ", 0
  .DEF "Bright blue    ", 0
  .DEF "Bright green   ", 0
  .DEF "Bright cyan    ", 0
  .DEF "Bright red     ", 0
  .DEF "Bright magenta ", 0
  .DEF "Bright yellow  ", 0
  .DEF "White          ", 0

text_setup_title:
  .DEF "AUTO SETUP                                                          Poly P08", 0
text_setup_keys:
  .DEF "Up/Down: Select   Left/Right: Change   F9: Defaults   F10: Save   Esc: Exit", 0

text_head_startup:  .DEF "STARTUP", 0
text_head_colours:  .DEF "SYSTEM COLOURS", 0
text_head_computer: .DEF "COMPUTER", 0
text_head_help:     .DEF "HELP", 0

text_info_1:
  .DEF "Model 1, AUTO v5\n"
  .DEF "C080 at 1 MHz, G020 graphics\n"
  .DEF "32K Main RAM, no High RAM", 0
text_info_2:
  .DEF "Model 2, AUTO v5\n"
  .DEF "C080 at 1 MHz, G160 graphics\n"
  .DEF "32K Main RAM, 128K High RAM", 0

text_sample_name: .DEF "Sample", 0
text_sample:      .DEF " 0123 Sample ABC ", 0

text_no_help:
  .DEF "                          \n"
  .DEF "                          \n"
  .DEF "                          \n"
  .DEF "                          \n"
  .DEF "                          ", 0
help_order:
  .DEF "The drive that is checked\n"
  .DEF "first for a system disk.\n"
  .DEF "The others are checked if\n"
  .DEF "there is none.", 0
help_test:
  .DEF "Quick: Checks a part of\n"
  .DEF "       every 256 bytes.\n\n"
  .DEF "Full:  Checks every byte,\n"
  .DEF "       but it is slower.", 0
help_sound:
  .DEF "A short beep when the\n"
  .DEF "computer starts, a long\n"
  .DEF "one for a memory error.", 0
help_text:
  .DEF "The text colour when the\n"
  .DEF "system starts.", 0
help_back:
  .DEF "The background colour when\n"
  .DEF "the system starts.", 0

text_ask_save:    .DEF "Save and restart? (Y/N)", 0
text_ask_exit:    .DEF "Exit without saving? (Y/N)", 0
text_ask_default: .DEF "Load default settings? (Y/N)", 0
