; Settings - Changes the look and the sound of Desk08
;
; The changes are visible at once, but they are only kept in the battery-backed
; memory if the user saves them. Every other setting belongs to AUTO.
;
; Starting with the computer is not in that memory: it is a line in the batch
; file Startup of DOS.

.INC "../Desk08/desk08.asm"

COLOURS  = 7
PATTERNS = 4
SPEEDS   = 3
VOLUMES  = 4

startup_buffer = $7000
startup_drive  = dos_system

  APP 0, APP_NO_FILES
  .DEF $00, $3C, $00
  .DEF $00, $24, $00
  .DEF $0C, $66, $30
  .DEF $13, $81, $C8
  .DEF $10, $00, $08
  .DEF $08, $7E, $10
  .DEF $08, $81, $10
  .DEF $11, $00, $88
  .DEF $71, $00, $8E
  .DEF $41, $00, $82
  .DEF $41, $00, $82
  .DEF $71, $00, $8E
  .DEF $11, $00, $88
  .DEF $08, $81, $10
  .DEF $08, $7E, $10
  .DEF $10, $00, $08
  .DEF $13, $81, $C8
  .DEF $0C, $66, $30
  .DEF $00, $24, $00
  .DEF $00, $3C, $00
  APP_BEGIN

  ; The settings that are used now
  LDI X, 0
  STORE colour, X
  STORE pattern, X
  STORE sound, X
  PUT speed, 1
  LOAD X, SETTINGS_SIGN
  IFEQ X, $D8, @saved
  GOTO @start
@saved:
  LDI Z, 0
@find_colour:
  POINT colours
  LDR O, Z
  LDM X
  LDI O, 0
  LOAD Y, SETTINGS_COLOUR
  POINT @colour
  JER X, Y
  ADI Z, 1
  IFLT Z, COLOURS, @find_colour
  LDI Z, 0
@colour:
  STORE colour, Z
  LOAD X, SETTINGS_PATTERN
  IFLT X, PATTERNS, @pattern
  LDI X, 0
@pattern:
  STORE pattern, X
  LDI Z, 0
@find_speed:
  POINT speeds
  LDR O, Z
  LDM X
  LDI O, 0
  LOAD Y, SETTINGS_DOUBLE
  POINT @speed
  JER X, Y
  ADI Z, 1
  IFLT Z, SPEEDS, @find_speed
  LDI Z, 1
@speed:
  STORE speed, Z
  LOAD X, SETTINGS_SOUND
  IFLT X, VOLUMES, @volume
  LDI X, 0
@volume:
  STORE sound, X
@start:
  CALL startup_read
  LOAD X, startup_found
  STORE start, X
  STORE old_start, X

  ; To return to these with Cancel
  LOAD X, colour
  STORE old_colour, X
  LOAD X, pattern
  STORE old_pattern, X
  LOAD X, speed
  STORE old_speed, X
  LOAD X, sound
  STORE old_sound, X

  LOAD X, SYS_MODEL
  IFEQ X, 1, @model_1
  GOTO @open
@model_1: ; It has patterns instead of colours
  PUT look_label, text_pattern >> 8
  PUT look_label + 1, text_pattern & $FF
@open:
  CALL set_texts
  TEXT window
  INT WINDOW_OPEN

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_CONTROL, @control
  IFEQ X, EVENT_CLOSE, cancel
  IFEQ X, EVENT_KEY, @key
  GOTO loop
@key:
  IFEQ Y, KEY_ESCAPE, cancel
  GOTO loop
@control:
  IFEQ Y, 1, @look
  IFEQ Y, 3, @speed
  IFEQ Y, 5, @sound
  IFEQ Y, 7, @with
  IFEQ Y, 8, save
  GOTO cancel

@with:
  LOAD X, start
  LDI Y, 1
  EOR X, Y
  STORE start, X
  CALL set_texts
  TEXT window
  INT WINDOW_REDRAW
  GOTO loop

@sound:
  LOAD X, sound
  ADI X, 1
  IFLT X, VOLUMES, @sound_ok
  LDI X, 0
@sound_ok:
  STORE sound, X
  CALL set_texts
  CALL apply
  TEXT sound_test ; It is only audible if the sound is on
  LDI X, 0
  INT PLAY_SOUND
  GOTO loop

@look:
  LOAD X, SYS_MODEL
  IFEQ X, 1, @next_pattern
  LOAD X, colour
  ADI X, 1
  IFLT X, COLOURS, @colour_ok
  LDI X, 0
@colour_ok:
  STORE colour, X
  GOTO @changed
@next_pattern:
  LOAD X, pattern
  ADI X, 1
  IFLT X, PATTERNS, @pattern_ok
  LDI X, 0
@pattern_ok:
  STORE pattern, X
  GOTO @changed
@speed:
  LOAD X, speed
  ADI X, 1
  IFLT X, SPEEDS, @speed_ok
  LDI X, 0
@speed_ok:
  STORE speed, X
@changed:
  CALL set_texts
  CALL apply
  GOTO loop

cancel:
  LOAD X, old_colour
  STORE colour, X
  LOAD X, old_pattern
  STORE pattern, X
  LOAD X, old_speed
  STORE speed, X
  LOAD X, old_sound
  STORE sound, X
  GOTO apply ; Its RTS ends the program

save:
  CALL get_values
  STORE SETTINGS_COLOUR, X
  STORE SETTINGS_PATTERN, Y
  STORE SETTINGS_DOUBLE, Z
  ADD X, Y
  ADD X, Z
  LOAD Y, sound
  STORE SETTINGS_SOUND, Y
  ADD X, Y
  ADI X, $55 + $D8 & $FF
  STORE SETTINGS_CHECK, X
  PUT SETTINGS_SIGN, $D8
  LOAD X, start ; Nothing is written to the disk if it has not changed
  LOAD Y, old_start
  EOR X, Y
  IFNZ X, @start
  RTS
@start:
  LOAD X, start
  CALL startup_write
  IFNZ X, @failed
  RTS
@failed:
  TEXT text_failed
  LDI X, 0
  INT ASK
  RTS

apply:
  CALL get_values
  INT SET_SETTINGS
  LOAD X, sound
  POINT volumes
  LDR O, X
  LDM Y
  LDI O, 0
  STORE SND_MAIN, Y
  RTS

; X = colour, Y = pattern, Z = frames for a double click
get_values:
  LOAD Y, speed
  POINT speeds
  LDR O, Y
  LDM Z
  LDI O, 0
  LOAD Y, colour
  POINT colours
  LDR O, Y
  LDM X
  LDI O, 0
  LOAD Y, pattern
  RTS

; The texts of the buttons are the values
set_texts:
  LOAD X, SYS_MODEL
  IFEQ X, 1, @model_1
  LOAD X, colour
  SHL X
  POINT colour_names
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  GOTO @look
@model_1:
  LOAD X, pattern
  SHL X
  POINT pattern_names
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
@look:
  STORE2 look_value
  LOAD X, speed
  SHL X
  POINT speed_names
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE2 speed_value
  LOAD X, sound
  SHL X
  POINT volume_names
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE2 sound_value
  TEXT name_no
  LOAD X, start
  IFEQ X, 0, @no
  TEXT name_yes
@no:
  STORE2 start_value
  RTS

colours: .DEF 1, 2, 3, 4, 5, 6, 8
speeds:  .DEF 45, 30, 18
volumes: .DEF 15, 0, 5, 10

colour_names:
  WORD name_blue
  WORD name_green
  WORD name_cyan
  WORD name_red
  WORD name_magenta
  WORD name_brown
  WORD name_grey
pattern_names:
  WORD name_dots
  WORD name_light
  WORD name_dark
  WORD name_black
volume_names:
  WORD name_high
  WORD name_off
  WORD name_low
  WORD name_medium
speed_names:
  WORD name_slow
  WORD name_normal
  WORD name_fast

name_blue:    .DEF "Blue", 0
name_green:   .DEF "Green", 0
name_cyan:    .DEF "Cyan", 0
name_red:     .DEF "Red", 0
name_magenta: .DEF "Magenta", 0
name_brown:   .DEF "Brown", 0
name_grey:    .DEF "Grey", 0
name_dots:    .DEF "Dots", 0
name_light:   .DEF "Light", 0
name_dark:    .DEF "Dark", 0
name_black:   .DEF "Black", 0
name_slow:    .DEF "Slow", 0
name_normal:  .DEF "Normal", 0
name_fast:    .DEF "Fast", 0
name_high:    .DEF "High", 0
name_low:     .DEF "Low", 0
name_medium:  .DEF "Medium", 0
name_yes:     .DEF "Yes", 0
name_no:      .DEF "No", 0
name_off:     .DEF "Off", 0

sound_test: SOUND 800, WAVE_PULSE_4, 8, 0, 10, 0

window:
  WINDOW 4, 30, 30, 140, FLAG_CLOSE, title, 0, controls
controls:
  .DEF CONTROL_LABEL, 2, 11, 0
look_label:
  WORD text_colour
  .DEF CONTROL_BUTTON, 18, 8, 10
look_value:
  .RES 2
  CONTROL CONTROL_LABEL, 2, 33, 0, text_speed
  .DEF CONTROL_BUTTON, 18, 30, 10
speed_value:
  .RES 2
  CONTROL CONTROL_LABEL, 2, 55, 0, text_sound
  .DEF CONTROL_BUTTON, 18, 52, 10
sound_value:
  .RES 2
  CONTROL CONTROL_LABEL, 2, 77, 0, text_start
  .DEF CONTROL_BUTTON, 18, 74, 10
start_value:
  .RES 2
  CONTROL CONTROL_BUTTON, 6, 106, 8, text_save
  CONTROL CONTROL_BUTTON, 16, 106, 9, text_cancel
  .DEF CONTROL_END

title:        .DEF "Settings", 0
text_colour:  .DEF "Colour", 0
text_pattern: .DEF "Desktop", 0
text_speed:   .DEF "Double click", 0
text_sound:   .DEF "Sound", 0
text_start:   .DEF "Start with P08", 0
text_failed:  .DEF "Startup cannot be changed,\nis the disk of DOS there?", 0
text_save:    .DEF "Save", 0
text_cancel:  .DEF "Cancel", 0

colour:      .RES 1 ; Places in the lists
pattern:     .RES 1
speed:       .RES 1
old_colour:  .RES 1
old_pattern: .RES 1
old_speed:   .RES 1
sound:       .RES 1 ; See SETTINGS_SOUND
old_sound:   .RES 1
start:       .RES 1 ; 1 if Desk08 starts with the computer
old_start:   .RES 1

.INC "../Desk08/startup.asm"
