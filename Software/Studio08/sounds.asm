; Sounds - Makes sounds for PLAY_SOUND, a part of Studio08
;
; It changes the SOUND lines of a source file. They have to be together, and each
; needs a name: "beep: SOUND 440, WAVE_SQUARE, 10, 1, 8, 0". See splice.asm.

.INC "studio08.asm"

DOCUMENT_TYPE   = TYPE_TEXT
DOCUMENT_TYPE_2 = TYPE_TEXT

MAX_SOUNDS  = 14
SOUND_BYTES = 32
SOUND_NAME  = 18 ; Its place in a record, with the 0 at most 14 bytes
NAME_SIZE   = 14
LIST_COL    = 1
LIST_WIDTH  = 15
LIST_ROW    = 6
ROW_STEP    = 11
FIELD_COL   = 18
FIELD_ROW   = 6
VALUE_COL   = 26
FIELD_STEP  = 15
FIELDS      = 6 ; 2 bytes for each in a record: pitch, wave, volume...
GRAPH_ROW   = 104
GRAPH_COL   = 18
GRAPH_WIDTH = 20
GRAPH_LINES = 48

from  = words
to    = words + 2
value = words + 4

  APP 0, APP_NO_FILES
  .DEF %00000000, %00000000, %00000000
  .DEF %00000000, %00000000, %00000000
  .DEF %00000000, %00001100, %00000000
  .DEF %00000000, %00011100, %00000000
  .DEF %00000000, %00111100, %01000000
  .DEF %00000000, %01111100, %00100000
  .DEF %00111111, %11111101, %00010000
  .DEF %00111111, %11111100, %10010000
  .DEF %00111111, %11111100, %10001000
  .DEF %00111111, %11111100, %01001000
  .DEF %00111111, %11111100, %01001000
  .DEF %00111111, %11111100, %10001000
  .DEF %00111111, %11111100, %10010000
  .DEF %00111111, %11111101, %00010000
  .DEF %00000000, %01111100, %00100000
  .DEF %00000000, %00111100, %01000000
  .DEF %00000000, %00011100, %00000000
  .DEF %00000000, %00001100, %00000000
  .DEF %00000000, %00000000, %00000000
  .DEF %00000000, %00000000, %00000000
  APP_BEGIN

  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CONTROL, control
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

menu: ; Menu Y, item Z
  IFEQ Y, 1, sound_menu
  IFEQ Y, 2, add_sound
  GOTO file_menu

control: ; Button Y
  IFEQ Y, 0, play
  LDI X, $FF
  IFEQ Y, 1, change_field
  LDI X, 1
  GOTO change_field

key: ; Y = key
  IFEQ Y, 'S' - $40, @save
  IFEQ Y, ' ', play
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_PAGE_UP, @sound_up
  IFEQ Y, KEY_PAGE_DOWN, @sound_down
  IFEQ Y, KEY_DELETE, delete_sound
  LDI X, $FF
  IFEQ Y, KEY_LEFT, change_field
  LDI X, 1
  IFEQ Y, KEY_RIGHT, change_field
  GOTO loop
@save:
  LDI Z, 2
  GOTO file_menu
@up:
  LOAD X, field
  IFEQ X, 0, loop
  SUI X, 1
  GOTO select_field
@down:
  LOAD X, field
  IFEQ X, FIELDS - 1, loop
  ADI X, 1
  GOTO select_field
@sound_up:
  LOAD X, chosen
  IFEQ X, 0, loop
  SUI X, 1
  GOTO select_sound
@sound_down:
  LOAD X, chosen
  ADI X, 1
  LOAD Y, sounds
  IFLESS X, Y, select_sound
  GOTO loop

click: ; Column Y, row Z
  IFLT Y, LIST_COL + LIST_WIDTH, @list
  IFLT Y, FIELD_COL, loop
  LDI Y, FIELD_STEP
  LDI X, FIELD_ROW - 3
  CALL row_at
  IFLT X, FIELDS, select_field
  GOTO loop
@list:
  LDI Y, ROW_STEP
  LDI X, LIST_ROW - 2
  CALL row_at
  LOAD Y, sounds
  IFLESS X, Y, select_sound
  GOTO loop

row_at: ; X = (Z - X) / Y, or $FF
  IFLESS Z, X, @no
  SUB Z, X
  LDI X, 0
@next:
  IFLESS Z, Y, @end
  SUB Z, Y
  ADI X, 1
  GOTO @next
@no:
  LDI X, $FF
@end:
  RTS

select_field:
  STORE field, X
  CALL draw_fields
  GOTO loop

select_sound:
  STORE chosen, X
  CALL draw
play:
  CALL play_now
  GOTO loop

play_now:
  LOAD X, sounds
  IFEQ X, 0, @end
  CALL chosen_place ; 8 bytes, as in the macro SOUND
  STOREW from
  LDR M, Y
  LDR N, Z
  LDM X
  LDI O, 1
  LDM Y
  LDI O, 0
  LDI Z, 3 ; The pitch is Hz * 8
@double:
  SHL X
  IFLT Y, $80, @low
  ADI X, 1
@low:
  SHL Y
  SUI Z, 1
  IFNZ Z, @double
  STORE playing, X
  STORE playing + 1, Y
  LDI Z, 3 ; The low bytes of the others
@field:
  STORE index, Z
  LOADW from
  LOAD X, index
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  LOAD Z, index
  LDR Y, Z
  ADI Y, 1
  SHR Y
  SET playing, Y, X
  ADI Z, 2
  IFLT Z, FIELDS * 2, @field
  PUT playing + 7, 1
  LDI X, 0
  TEXT playing
  INT PLAY_SOUND
@end:
  RTS

;---------------------------------- Changing ----------------------------------

; Adds X ($FF is -1) to the selected value, more with Shift
change_field:
  STORE step, X
  LOAD X, sounds
  IFEQ X, 0, loop
  LOAD X, field
  GET X, field_steps, X
  STORE amount, X
  LOAD X, KEY_MODS
  LDI Y, 1 ; Shift
  AND X, Y
  IFEQ X, 0, @one
  LOAD X, field
  GET X, field_big_steps, X
  STORE amount, X
@one:
  CALL field_place
  STOREW from
  LDR M, Y
  LDR N, Z
  LDM Y
  LDI O, 1
  LDM Z
  LDI O, 0
  LOAD X, step
  IFEQ X, 1, @more
  LOAD X, amount
  CALL sub2
  GOTO @check
@more:
  LOAD X, amount
  CALL add2
@check: ; Between the smallest and the biggest value
  STOREW value
  LOAD X, field
  IFEQ X, FIELDS - 1, @put ; The slide has a sign, everything is possible
  SHL X
  GET Y, field_most, X
  ADI X, 1
  GET Z, field_most, X
  LOAD X, value
  IFLT X, $80, @positive
  GOTO loop
@positive:
  IFLESS2 value, loop
  LOAD X, field
  IFNZ X, @put
  LOADW value ; A pitch of 0 cannot be heard
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, loop
@put:
  LOADW from
  LOAD X, value
  LDR M, Y
  LDR N, Z
  STM X
  LOAD X, value + 1
  LOADW from
  LDR M, Y
  LDR N, Z
  LDI O, 1
  STM X
  LDI O, 0
  PUT modified, 1
  CALL draw_fields
  CALL draw_graph
  GOTO play

sound_menu:
  IFEQ Z, 0, play
  LOAD X, sounds
  IFEQ X, 0, loop
  IFEQ Z, 1, rename
  IFEQ Z, 2, type_value
  GOTO delete_sound

type_value: ; A pitch is far with the arrows
  PUT input_text, 0
  LOAD X, field
  SHL X
  GET Y, field_names, X
  ADI X, 1
  GET Z, field_names, X
  INT INPUT
  IFEQ X, 0, loop
  CALL input_to_line
  CALL line_number
  IFEQ X, 0, loop
  CALL field_place
  STOREW from
  COPY2 value, number
  LOAD X, field
  IFEQ X, FIELDS - 1, @put
  SHL X
  GET Y, field_most, X
  ADI X, 1
  GET Z, field_most, X
  IFLESS2 value, @wrong
@put:
  LOADW from
  LOAD X, value
  LDR M, Y
  LDR N, Z
  STM X
  LOAD X, value + 1
  LOADW from
  LDR M, Y
  LDR N, Z
  LDI O, 1
  STM X
  LDI O, 0
  PUT modified, 1
  CALL draw
  GOTO play
@wrong:
  TEXT text_wrong
  LDI X, 0
  INT ASK
  GOTO loop

input_to_line: ; The parts of splice.asm can read it then
  LDI Z, 0
@copy:
  GET X, input_text, Z
  SET text_line, Z, X
  ADI Z, 1
  IFNZ X, @copy
  STORE line_place, X
  RTS

rename:
  LDI Z, 0
@copy:
  STORE index, Z
  CALL name_place
  LOAD X, index
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  LOAD Z, index
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_SIZE, @copy
  TEXT text_name
  INT INPUT
  IFEQ X, 0, loop
  CALL input_to_line
  GET X, text_line, X
  IFLT X, 'A', loop ; A name starts with a letter
  PUT name_max, NAME_SIZE
  CALL name_place
  CALL line_name
  GOTO new_sounds

delete_sound:
  LOAD X, sounds
  IFEQ X, 0, loop
  LOAD X, chosen ; The ones after it move
@next:
  STORE index, X
  CALL sound_place
  STOREW to
  LDI X, SOUND_BYTES
  CALL add2
  STOREW from
  CALL copy_sound
  LOAD X, index
  ADI X, 1
  IFLT X, MAX_SOUNDS - 1, @next
  DEC sounds
  LOAD Y, chosen
  IFLESS Y, X, new_sounds
  IFEQ X, 0, new_sounds
  SUI X, 1
  STORE chosen, X
new_sounds:
  PUT modified, 1
  GOTO redraw

copy_sound: ; from -> to
  LDI X, SOUND_BYTES
@byte:
  STORE count, X
  LOADW from
  LDR M, Y
  LDR N, Z
  LDM X
  LOADW to
  LDR M, Y
  LDR N, Z
  STM X
  INC2 from
  INC2 to
  LOAD X, count
  SUI X, 1
  IFNZ X, @byte
  RTS

add_sound: ; Example Z
  LOAD X, sounds
  IFEQ X, MAX_SOUNDS, @full
  STORE chosen, X
  LDR X, Z
  TEXT examples
  CALL record_from
  STOREW from
  CALL chosen_place
  STOREW to
  CALL copy_sound
  INC sounds
  CALL free_name
  PUT modified, 1
  CALL draw_all
  GOTO play
@full:
  TEXT text_full
  LDI X, 0
  INT ASK
  GOTO loop

draw_all:
  TEXT window
  INT WINDOW_REDRAW
  RTS

; Two sounds cannot have the same name: the new one gets another letter at its end
free_name:
  LDI X, 0
@other:
  STORE index, X
  LOAD Y, chosen
  IFSAME X, Y, @free
  LDI Z, 0
@compare:
  STORE count, Z
  LOAD X, index
  CALL sound_name
  CALL @byte
  PSH X
  CALL name_place
  CALL @byte
  POP Y
  EOR Y, X
  IFNZ Y, @different
  LOAD Z, count
  IFEQ X, 0, @same
  ADI Z, 1
  GOTO @compare
@same: ; Z = the place of the 0
  IFLT Z, NAME_SIZE - 1, @longer
  LDI Z, NAME_SIZE - 2
@longer:
  STORE count, Z
  CALL name_place
  LOAD X, count
  CALL add2
  INC letter
  LDR M, Y
  LDR N, Z
  STM X
  LDI O, 1
  LDI X, 0
  STM X
  LDI O, 0
  GOTO free_name
@different:
  LOAD X, index
  ADI X, 1
  GOTO @other
@free:
  RTS
@byte: ; X = byte count of the name at Y:Z
  LOAD X, count
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  RTS

;----------------------------------- Records ----------------------------------

chosen_place:
  LOAD X, chosen
sound_place: ; Y:Z = record X
  TEXT records
record_from: ; Y:Z += X * 32
  PSH X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  CALL add2
  POP X
  SHR X
  SHR X
  SHR X
  ADD Y, X
  RTS

name_place: ; Of the selected sound
  LOAD X, chosen
sound_name:
  CALL sound_place
  LDI X, SOUND_NAME
  GOTO add2

field_place: ; Of the selected sound and value
  CALL chosen_place
  LOAD X, field
  SHL X
  GOTO add2

;----------------------------------- Drawing ----------------------------------

draw:
  BOX LIST_COL, LIST_ROW - 2, LIST_WIDTH, MAX_SOUNDS * ROW_STEP
  LDI X, FILL_WHITE
  INT DRAW_FILL
  BOX LIST_COL + LIST_WIDTH, 2, 1, 172
  LDI X, FILL_GREY
  INT DRAW_FILL
  LDI X, 0
@sound:
  LOAD Y, sounds
  IFSAME X, Y, @listed
  STORE index, X
  CALL list_row
  LDR Y, X
  LDI X, LIST_COL + 1
  INT SET_CURSOR
  LOAD X, index
  CALL sound_name
  INT DRAW_TEXT
  LOAD X, index
  LOAD Y, chosen
  IFSAME X, Y, @chosen
@next:
  LOAD X, index
  ADI X, 1
  GOTO @sound
@chosen:
  CALL list_row
  SUI X, 2
  STORE box_row, X
  PUT box_col, LIST_COL
  PUT box_w, LIST_WIDTH
  PUT box_h, ROW_STEP
  INT DRAW_INVERT
  GOTO @next
@listed:
  IFNZ X, @fields
  WRITE LIST_COL + 1, LIST_ROW, text_none
@fields:
  CALL draw_fields

draw_graph: ; How loud it is, a column is 40 ms
  BOX GRAPH_COL, GRAPH_ROW, GRAPH_WIDTH, GRAPH_LINES
  LDI X, FILL_WHITE
  INT DRAW_FILL
  BOX GRAPH_COL, GRAPH_ROW + GRAPH_LINES, GRAPH_WIDTH, 1
  LDI X, FILL_BLACK
  INT DRAW_FILL
  LOAD X, sounds
  IFEQ X, 0, @end
  CALL chosen_place
  STOREW from
  LDI X, 5
  CALL @value
  STORE level, X
  LDI X, 7
  CALL @value
  STORE fade, X
  LDI X, 9
  CALL @value
  STORE length, X
  LDI X, 0
  STORE fade_count, X
  STORE time, X
  STORE index, X
@column:
  LOAD X, level
  IFEQ X, 0, @end
  LDR Y, X
  SHL X
  ADD X, Y
  STORE box_h, X
  LDI Y, GRAPH_ROW + GRAPH_LINES
  SUB Y, X
  STORE box_row, Y
  LOAD X, index
  ADI X, GRAPH_COL
  STORE box_col, X
  PUT box_w, 1
  LDI X, FILL_BLUE
  INT DRAW_FILL
  LDI Z, 4
@step:
  INC time
  LOAD Y, length
  IFEQ Y, 0, @sounds
  IFSAME X, Y, @end
@sounds:
  LOAD Y, fade
  IFEQ Y, 0, @stays
  INC fade_count
  IFLESS X, Y, @stays
  PUT fade_count, 0
  LOAD X, level
  IFEQ X, 0, @end
  DEC level
@stays:
  SUI Z, 1
  IFNZ Z, @step
  LOAD X, index
  ADI X, 1
  STORE index, X
  IFLT X, GRAPH_WIDTH, @column
@end:
  RTS
@value: ; X = low byte X of the record
  LOADW from
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  RTS

list_row: ; X = pixel row of sound index
  LOAD X, index
  LDR Y, X
  SHL X
  SHL X
  SHL X
  ADD X, Y
  ADD X, Y
  ADD X, Y
  ADI X, LIST_ROW
  RTS

draw_fields:
  INT DRAW_BEGIN
  LDI X, 0
@field:
  STORE index, X
  CALL field_row
  LDR Y, X
  LDI X, FIELD_COL
  INT SET_CURSOR
  LOAD X, index
  SHL X
  GET Y, field_names, X
  ADI X, 1
  GET Z, field_names, X
  INT DRAW_TEXT
  CALL value_box
  LDI X, FILL_WHITE
  INT DRAW_FILL
  CALL field_row
  LDR Y, X
  LDI X, VALUE_COL
  INT SET_CURSOR
  LOAD X, sounds
  IFEQ X, 0, @spaces
  CALL chosen_place
  LOAD X, index
  SHL X
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM Y
  LDI O, 1
  LDM Z
  LDI O, 0
  LOAD X, index
  IFEQ X, 1, @wave
  IFEQ X, FIELDS - 1, @slide
  IFLT X, 3, @number
  IFEQ Z, 0, @off
@number:
  INT DRAW_NUMBER
  LOAD X, index
  SHL X
  GET Y, field_units, X
  ADI X, 1
  GET Z, field_units, X
  INT DRAW_TEXT
@spaces:
  LOAD X, index
  LOAD Y, field
  IFSAME X, Y, @chosen
@next:
  LOAD X, index
  ADI X, 1
  IFLT X, FIELDS, @field
  INT DRAW_END
  RTS
@slide:
  LDI Y, 0
  IFLT Z, $80, @number
  LDI X, '-'
  PSH Z
  INT DRAW_CHAR
  POP Z
  LDI Y, 0
  LDR X, Y
  SUB X, Z
  LDR Z, X
  GOTO @number
@wave:
  SHL Z
  GET Y, wave_names, Z
  ADI Z, 1
  GET Z, wave_names, Z
  INT DRAW_TEXT
  GOTO @spaces
@chosen:
  CALL value_box
  INT DRAW_INVERT
  GOTO @next
@off:
  TEXT text_off
  INT DRAW_TEXT
  GOTO @spaces

value_box:
  CALL field_row
  SUI X, 2
  STORE box_row, X
  PUT box_col, VALUE_COL - 1
  PUT box_w, 14
  PUT box_h, 12
  RTS

field_row: ; X = pixel row of value index
  LOAD X, index
  LDR Y, X
  SHL X
  SHL X
  SHL X
  SHL X
  SUB X, Y
  ADI X, FIELD_ROW
  RTS

;------------------------------------ Files -----------------------------------

clear_block:
  LDI X, 0
  STORE sounds, X
  STORE chosen, X
  STORE field, X
  PUT letter, '1'
  RTS

find_block:
in_block: ; name: SOUND 880, WAVE_SQUARE, 10, 1, 8, 0
  LOAD X, sounds
  IFEQ X, MAX_SOUNDS, @no
  PUT line_place, 0
  STORE field_at, X
  GET X, text_line, X
  IFLT X, 'A', @no
  PUT name_max, NAME_SIZE
  LOAD X, sounds
  CALL sound_name
  CALL line_name
  TEXT text_colon
  CALL line_is
  IFEQ X, 0, @no
  TEXT text_macro
  CALL line_is
  IFEQ X, 0, @no
@field:
  LOAD X, field_at
  IFEQ X, 1, @wave
  CALL line_number
  IFEQ X, 0, @no
@store:
  LOAD X, sounds
  CALL sound_place
  LOAD X, field_at
  SHL X
  CALL add2
  LDR M, Y
  LDR N, Z
  STOREW from
  LOAD X, number
  CALL @put
  LOAD X, number + 1
  CALL @put
  INC field_at
  IFLT X, FIELDS, @field
  INC sounds
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS
@put:
  LOADW from
  LDR M, Y
  LDR N, Z
  STM X
  INC2 from
  RTS

@wave: ; The name of the wave
  LDI X, 0
@next_wave:
  STORE index, X
  SHL X
  GET Y, wave_words, X
  ADI X, 1
  GET Z, wave_words, X
  CALL line_is
  IFNZ X, @found
  LOAD X, index
  ADI X, 1
  IFLT X, 6, @next_wave
  GOTO @no
@found:
  CALL line_comma
  COPY number + 1, index
  PUT number, 0
  GOTO @store

end_block:
  RTS

write_header:
  TEXT text_header
  CALL write_text
  GOTO new_line

write_block:
  LDI X, 0
@sound:
  STORE index, X
  LOAD Y, sounds
  IFLESS X, Y, @write
  RTS
@write:
  CALL sound_name
  CALL write_text
  TEXT text_macro_start
  CALL write_text
  PUT field_at, 0
@field:
  LOAD X, index
  CALL sound_place
  LOAD X, field_at
  SHL X
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM Y
  LDI O, 1
  LDM Z
  LDI O, 0
  LOAD X, field_at
  IFEQ X, 1, @wave
  IFEQ X, FIELDS - 1, @slide
@number:
  CALL write_number
@next:
  INC field_at
  IFEQ X, FIELDS, @line_end
  CALL write_comma
  GOTO @field
@line_end:
  CALL new_line
  LOAD X, index
  ADI X, 1
  GOTO @sound
@wave:
  SHL Z
  GET Y, wave_words, Z
  ADI Z, 1
  GET Z, wave_words, Z
  CALL write_text
  GOTO @next
@slide:
  LDI Y, 0
  IFLT Z, $80, @number
  LDI X, '-'
  CALL write_byte
  LDR X, Y
  SUB X, Z
  LDR Z, X
  GOTO @number

.INC "splice.asm"
.INC "../Apps/filemenu.asm"
.INC "../Apps/filedata.asm"
.INC "../Office08/stream.asm"
.INC "../Office08/words.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, controls
controls:
  CONTROL CONTROL_BUTTON, 18, 160, 8, text_play
  CONTROL CONTROL_BUTTON, 27, 160, 5, text_less
  CONTROL CONTROL_BUTTON, 33, 160, 5, text_more
  .DEF CONTROL_END

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save  ^S", 0, "Save as...", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF "Sound", 0, "Play  Space", 0, "Name...", 0, "Value...", 0, "Delete", 0, 0
  .DEF "Add", 0, "Beep", 0, "Coin", 0, "Jump", 0, "Laser", 0, "Explosion", 0
  .DEF "Bell", 0, "Engine", 0, "Error", 0, 0
  .DEF 0

text_new:     .DEF "Sounds", 0
text_play:    .DEF "Play", 0
text_less:    .DEF "-", 0
text_more:    .DEF "+", 0
text_none:    .DEF "No sounds", 0
text_off:     .DEF "Off", 0
text_name:    .DEF "Name:", 0
text_wrong:   .DEF "This value is too big.", 0
text_full:    .DEF "There are too many sounds,\nuse another file.", 0
text_save_as: .DEF "Save as:", 0
text_discard: .DEF "The changes are not saved.\nContinue without them?", 0
name_temporary: .DEF "Studio new file", 0

text_header: .DEF "; Sounds for PLAY_SOUND", 0
text_colon:  .DEF ":", 0
text_macro:  .DEF "SOUND ", 0
text_macro_start: .DEF ": SOUND ", 0

field_names:
  WORD field_pitch
  WORD field_wave
  WORD field_volume
  WORD field_fade
  WORD field_length
  WORD field_slide
field_pitch:  .DEF "Pitch", 0
field_wave:   .DEF "Wave", 0
field_volume: .DEF "Volume", 0
field_fade:   .DEF "Fade", 0
field_length: .DEF "Length", 0
field_slide:  .DEF "Slide", 0

field_units:
  WORD unit_hz
  WORD unit_none
  WORD unit_none
  WORD unit_time
  WORD unit_time
  WORD unit_hz
unit_hz:   .DEF " Hz", 0
unit_time: .DEF "0 ms", 0
unit_none: .DEF 0

field_steps:     .DEF 10, 1, 1, 1, 1, 1
field_big_steps: .DEF 200, 1, 4, 10, 10, 10
field_most: ; The biggest value + 1
  WORD 8000
  WORD 6
  WORD 16
  WORD 256
  WORD 256
  WORD 256

wave_names:
  WORD wave_0
  WORD wave_1
  WORD wave_2
  WORD wave_3
  WORD wave_4
  WORD wave_5
wave_0: .DEF "Square", 0
wave_1: .DEF "Pulse 1/4", 0
wave_2: .DEF "Pulse 1/8", 0
wave_3: .DEF "Triangle", 0
wave_4: .DEF "Saw", 0
wave_5: .DEF "Noise", 0
wave_words:
  WORD word_0
  WORD word_1
  WORD word_2
  WORD word_3
  WORD word_4
  WORD word_5
word_0: .DEF "WAVE_SQUARE", 0
word_1: .DEF "WAVE_PULSE_4", 0
word_2: .DEF "WAVE_PULSE_8", 0
word_3: .DEF "WAVE_TRIANGLE", 0
word_4: .DEF "WAVE_SAW", 0
word_5: .DEF "WAVE_NOISE", 0

; Records with 32 bytes: 6 values with 2 bytes, the name is at 18
.MAC EXAMPLE pitch, wave, volume, fade, length, slide
  WORD pitch
  WORD wave
  WORD volume
  WORD fade
  WORD length
  WORD (slide) & $FF
  .RES 6
.CAM
examples:
  EXAMPLE 880, WAVE_SQUARE, 10, 1, 10, 0
  .DEF "beep", 0
  .RES 9
  EXAMPLE 990, WAVE_PULSE_4, 10, 3, 30, 12
  .DEF "coin", 0
  .RES 9
  EXAMPLE 300, WAVE_PULSE_4, 9, 0, 14, 30
  .DEF "jump", 0
  .RES 9
  EXAMPLE 2000, WAVE_SAW, 8, 0, 20, -80
  .DEF "laser", 0
  .RES 8
  EXAMPLE 150, WAVE_NOISE, 15, 6, 0, 0
  .DEF "explosion", 0
  .RES 4
  EXAMPLE 1200, WAVE_TRIANGLE, 13, 5, 0, 0
  .DEF "bell", 0
  .RES 9
  EXAMPLE 60, WAVE_SAW, 8, 0, 80, 1
  .DEF "engine", 0
  .RES 7
  EXAMPLE 160, WAVE_SQUARE, 11, 0, 25, -2
  .DEF "error", 0
  .RES 8

;------------------------------------ Data ------------------------------------

sounds:  .RES 1
chosen:  .RES 1
field:   .RES 1
field_at: .RES 1
index:   .RES 1
count:   .RES 1
letter:  .RES 1
step:    .RES 1
amount:  .RES 1
level:   .RES 1
fade:    .RES 1
length:  .RES 1
fade_count: .RES 1
time:    .RES 1
playing: .RES 8
records: .RES MAX_SOUNDS * SOUND_BYTES
  .RES SOUND_BYTES ; delete_sound reads one more

pages:
  .ORG ((pages + $FF) >> 8) * $100
source:    .RES 512
text_line: .RES 256
memory_end:
  .RES line_bits - memory_end ; An error here means that it is too long
