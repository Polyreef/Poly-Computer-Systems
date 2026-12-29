; Desk08 - Prepares the system, runs only once

; Copies the bytes at Y:Z to addr, not more than 255
.MAC COPY_TO addr, count
  PUT copy_to + 1, (addr) >> 8
  PUT copy_to + 3, (addr) & $FF
  LDI X, count
  CALL copy
.CAM

copy: ; From the last one to the first
  SUI X, 1
  LDR M, Y
  LDR N, Z
  LDR O, X
  PSH X
  LDM X
copy_to:
  LDI M, 0 ; Patched
  LDI N, 0
  STM X
  LDI O, 0
  POP X
  IFNZ X, copy
  RTS

kernel_start:
  TEXT moved_from
  COPY_TO moved, MOVED_BYTES
  CALL draw_start
  CALL pointer_start

  ; The services
  LDI Z, 0
@service:
  POINT services
  LDR O, Z
  LDM X
  POINT IVT + DRAW_BEGIN * 2
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, services_end - services, @service
  HANDLER IRQ_FRAME, frame_handler
  HANDLER IRQ_MOUSE, mouse_handler
  HANDLER KEEP_VECTOR, keep_page ; Not a service, the debugger changes it

  PUT modal, 0
  STORE click_new, X
  STORE window_count, X
  STORE menu_texts, X
  STORE menu_texts + 1, X
  STORE desktop_routine, X
  STORE desktop_routine + 1, X
  STORE desktop_state, X
  STORE shell_files, X
  STORE shell_page, X
  STORE shell_selected, X
  LOAD X, dos_arguments ; DESK08 STUDIO: a program of Studio is over
  LDI Y, 1
  IFEQ X, 'S', @studio
  LDI Y, 0
@studio:
  STORE shell_return, Y
  LDI X, 0
  STORE shell_return + 1, X
  PUT mouse_buttons, 0

  BOX 0, MENU_HEIGHT, 40, 200 - MENU_HEIGHT
  LDI X, FILL_DESKTOP
  CALL draw_fill
  PUT pointer_busy, 1 ; Nothing is drawn yet
  CALL menu_bar
  LOAD X, MOUSE_STATUS ; Forgets the old clicks
  LOAD Y, MOUSE_X_H
  LOAD Z, MOUSE_X_L
  STORE2 mouse_x
  CALL mouse_column
  STORE mouse_col, Z
  LOAD X, MOUSE_Y
  STORE mouse_row, X
  CALL pointer_show
  CALL load_settings
  PUT GPU_CTRL, 1
  STORE MOUSE_CTRL, X
  INTERRUPTS_ON
  GOTO desktop

; Uses the settings in the battery-backed memory, or the default ones
load_settings:
  LDI X, $55
  LOAD Y, SETTINGS_SIGN
  ADD X, Y
  IFEQ Y, $D8, @signed
@default:
  LDI X, DEFAULT_COLOUR
  LDI Y, DEFAULT_PATTERN
  LDI Z, DEFAULT_DOUBLE
  GOTO apply_settings
@signed:
  LOAD Y, SETTINGS_COLOUR
  ADD X, Y
  LOAD Y, SETTINGS_PATTERN
  ADD X, Y
  LOAD Y, SETTINGS_DOUBLE
  ADD X, Y
  LOAD Y, SETTINGS_SOUND
  ADD X, Y
  LOAD Y, SETTINGS_CHECK
  EOR X, Y
  IFNZ X, @default
  LOAD X, SETTINGS_COLOUR
  IFEQ X, 0, @default
  IFLT X, 16, @colour_ok
  GOTO @default
@colour_ok:
  LOAD Y, SETTINGS_PATTERN
  IFLT Y, 4, @pattern_ok
  GOTO @default
@pattern_ok:
  LOAD X, SETTINGS_SOUND
  IFEQ X, 0, @sound_ok
  SUI X, 1 ; Volume 0, 5 or 10
  LDR Y, X
  SHL X
  SHL X
  ADD X, Y
  STORE SND_MAIN, X
@sound_ok:
  LOAD X, SETTINGS_COLOUR
  LOAD Z, SETTINGS_DOUBLE
  GOTO apply_settings

;----------------------------------- Drawing ----------------------------------

draw_start:
  LOAD X, SYS_MODEL
  IFEQ X, 2, @model_2
  TEXT char_fast_mono
  COPY_TO char_fast, char_fast_mono_end - char_fast_mono
  GOTO @patched
@model_2:
  TEXT colour_tables
  COPY_TO model_tables, model_tables_end - model_tables
  TEXT patches ; Address and new value, 0 at the end
@patch:
  LDR M, Y
  LDR N, Z
  LDI O, 2
  LDM X
  PSH X
  LDI O, 1
  LDM X
  PSH X
  LDI O, 0
  LDM X
  IFEQ X, 0, @end
  POP N
  LDR M, X
  POP X
  STM X
  LDI X, 3
  CALL add
  GOTO @patch
@end:
  POP X
  POP X
@patched:

  ; The address of every row
  LDI Y, 0
  LDI Z, 0
  STORE draw_row, Y
rows_next:
  LOAD X, draw_row
  LDR N, X
  LDI M, rows_low >> 8
  STM Z
  LDR X, Y
  SHR X
  SHR X
  SHR X
  SHR X
  LDI M, rows_bank >> 8
  STM X
  LDI X, $0F
  AND X, Y
  ADI X, VIDEO >> 8
  LDI M, rows_page >> 8
  STM X
row_bytes:
  LDI X, 40 ; Patched
  CALL add
  LOAD X, draw_row
  ADI X, 1
  STORE draw_row, X
  IFLT X, 200, rows_next

  LOAD X, SYS_MODEL
  IFEQ X, 1, @monochrome
  CALL expand_font
  PUT GPU_PAL4A, $01 ; Black, blue
  PUT GPU_PAL4B, $7F ; Light grey, white
  PUT GPU_MODE, 124
  RTS
@monochrome:
  PUT GPU_MODE, 120
  RTS

; The font of model 2 is in High RAM, with 2 bits for a pixel
expand_font:
  PUT SYS_BANK, 0
  TEXT font
  PUT font_to, (FONT_COLOUR >> 8) + 1 ; Character $10
  PUT font_to + 1, 0
@byte:
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  SHR X
  SHR X
  SHR X
  SHR X
  CALL @half
  POP X
  PSH Y
  LDI Y, $0F
  AND X, Y
  POP Y
  CALL @half
  LDI X, 1
  CALL add
  IFEQ Y, font_end >> 8, @last_page
  GOTO @byte
@last_page:
  IFLT Z, font_end & $FF, @byte
  RTS

@half: ; Writes the 4 pixels in X
  PSH Y
  POINT pixel_pairs
  LDR O, X
  LDM X
  LDI O, 0
  LOAD Y, font_to
  LOAD N, font_to + 1
  LDR M, Y
  STM X
  LOAD X, font_to + 1
  ADI X, 1
  STORE font_to + 1, X
  IFNZ X, @same_page
  ADI Y, 1
  STORE font_to, Y
@same_page:
  POP Y
  RTS

.MAC PATCH addr, value
  WORD addr
  .DEF value
.CAM

; The changes for model 2
patches:
  PATCH row_bytes + 1, 80
  PATCH column_bytes, OP_SHL_Z
  PATCH left_masks + 1, $C0
  PATCH right_masks + 1, $03
  PATCH side_limit + 1, 4
  PATCH side_loop + 7, 80
  PATCH side_loop + 15, 80
  PATCH side_loop + 23, 80
  PATCH side_loop + 31, 80
  PATCH side_loop + 39, 80
  PATCH side_loop + 47, 80
  PATCH side_loop + 55, 80
  PATCH keep_page + 1, $BF
  PATCH keep_last_page + 5, HIGH_RAM >> 8
  PATCH char_shift_1, OP_NOP
  PATCH char_font + 1, FONT_COLOUR >> 8
  PATCH char_shift_2, OP_SHL_X
  PATCH char_limit + 5, $DD
  PATCH char_slow_and + 1, 1
  PATCH char_slow_shift, OP_SHR_Y
  PATCH char_slow_end + 5, 16
  PATCH pointer_bytes + 1, 3
  PATCH pointer_shift_1, OP_SHR_Y
  PATCH pointer_width + 1, 80
  PATCH pointer_shape_page + 1, 3
  PATCH pointer_shape_size + 1, POINTER_ROWS * 6
  PATCH pointer_keep_3, OP_LDM_X
  PATCH pointer_keep_3 + 1, OP_PSH_X
  PATCH pointer_keep_3 + 2, OP_SUI_O
  PATCH pointer_keep_3 + 3, 1
  PATCH pointer_third, OP_ADI_O
  PATCH pointer_third + 1, 1
  PATCH pointer_third + 2, OP_LDM_X
  PATCH pointer_third + 3, OP_POP_Z
  PATCH pointer_third + 4, OP_AND_X
  PATCH pointer_third + 5, 7 ; Z
  PATCH pointer_third + 6, OP_POP_Z
  PATCH pointer_third + 7, OP_IOR_X
  PATCH pointer_third + 8, 7
  PATCH pointer_erase_third, OP_ADI_O
  PATCH pointer_erase_third + 1, 1
  PATCH pointer_erase_third + 2, OP_POP_X
  .DEF 0, 0, 0

;----------------------------------- Pointer ----------------------------------

; Makes the shapes for every position inside a byte: 8 on model 1, 4 on model 2.
; For each byte: the pixels that stay, then the white ones.
pointer_start:
  LDI X, 0
  STORE pointer_busy, X
  STORE pointer_shift, X
@shape:
  LOAD X, pointer_shift
  CALL pointer_shape
  STORE2 pointer_to
  PUT pointer_line, 0
@line:
  PUT pointer_invert, $FF
  TEXT pointer_solid
  CALL @part
  PUT pointer_invert, 0
  CALL pointer_bytes ; Back to the second byte of the row
  LDR X, Y
  SHL X
  SUI X, 1
  LOAD2 pointer_to
  CALL subtract
  STORE2 pointer_to
  TEXT pointer_white
  CALL @part
  LDI X, 1
  LOAD2 pointer_to
  CALL subtract
  STORE2 pointer_to
  LOAD X, pointer_line
  ADI X, 1
  STORE pointer_line, X
  IFLT X, POINTER_ROWS, @line
  LOAD X, pointer_shift
  ADI X, 1
  STORE pointer_shift, X
  CALL pointer_positions
  LOAD X, pointer_shift
  POINT @shape
  JLR X, Y
  RTS

; One row of the shape at Y:Z, moved to the right by pointer_shift pixels
@part:
  LOAD X, pointer_line
  CALL add
  LDR M, Y
  LDR N, Z
  LDM X
  STORE pointer_pixels, X
  PUT pointer_pixels + 1, 0
  STORE pointer_pixels + 2, X
  LOAD X, SYS_MODEL
  IFEQ X, 1, @wide_enough

  ; 2 bits for a pixel
  LOAD X, pointer_pixels
  LDI Y, $0F
  AND X, Y
  POINT pixel_pairs
  LDR O, X
  LDM X
  LDI O, 0
  STORE pointer_pixels + 1, X
  LOAD X, pointer_pixels
  SHR X
  SHR X
  SHR X
  SHR X
  POINT pixel_pairs
  LDR O, X
  LDM X
  LDI O, 0
  STORE pointer_pixels, X
@wide_enough:

  LOAD X, pointer_shift
@shift:
  IFEQ X, 0, @store
  PSH X
  CALL shift_pixels
  LOAD X, SYS_MODEL
  IFEQ X, 1, @shifted
  CALL shift_pixels
@shifted:
  POP X
  SUI X, 1
  GOTO @shift

@store:
  CALL pointer_bytes
  LDI Z, 0
@byte:
  POINT pointer_pixels
  LDR O, Z
  LDM X
  LDI O, 0
  PSH Y
  PSH Z
  LOAD Y, pointer_invert
  EOR X, Y
  LOAD2 pointer_to
  LDR M, Y
  LDR N, Z
  STM X
  LDI X, 2
  CALL add
  STORE2 pointer_to
  POP Z
  POP Y
  ADI Z, 1
  POINT @byte
  JLR Z, Y
  RTS

; The 3 bytes of pointer_pixels >> 1
shift_pixels:
  LOAD Y, pointer_pixels + 1
  LOAD Z, pointer_pixels + 2
  SHR Z
  LDR X, Y
  CALL top_bit
  IOR Z, X
  STORE pointer_pixels + 2, Z
  SHR Y
  LOAD X, pointer_pixels
  CALL top_bit
  IOR Y, X
  STORE pointer_pixels + 1, Y
  LOAD X, pointer_pixels
  SHR X
  STORE pointer_pixels, X
  RTS

; X = its lowest bit as the highest one
top_bit:
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  RTS

pointer_solid:
  .DEF %10000000
  .DEF %11000000
  .DEF %11100000
  .DEF %11110000
  .DEF %11111000
  .DEF %11111100
  .DEF %11111110
  .DEF %11111111
  .DEF %11111100
  .DEF %11111110
  .DEF %00011110
  .DEF %00001100
pointer_white:
  .DEF %00000000
  .DEF %00000000
  .DEF %01000000
  .DEF %01100000
  .DEF %01110000
  .DEF %01111000
  .DEF %01111100
  .DEF %01110000
  .DEF %01011000
  .DEF %00001100
  .DEF %00001100
  .DEF %00000000


;----------------------------------- Copied -----------------------------------

; The text routine for model 1, it is copied to char_fast
char_fast_mono:
  CHAR_START
  CHAR_BYTE 0
  CHAR_BYTE 40
  CHAR_BYTE 80
  CHAR_BYTE 120
  CHAR_BYTE 160
  CHAR_BYTE 200
  CHAR_BYTE 240
  ADI M, 1
  CHAR_BYTE 280 - 256
  LDI O, 0
  GOTO char_done
char_fast_mono_end:

; The tables for model 2, in the order of model_tables
colour_tables:
  .DEF $00, $00
  .DEF $55, $55
  .DEF $AA, $AA
  .DEF $FF, $FF
  .DEF $55, $55
  .DEF $AA, $AA

  .DEF $FF, $FF
  .DEF $FF, $00
  .DEF $AA, $55
  .DEF $AA, $AA

  .DEF $55, $55, $55, $55, $55, $55, $55, $55

; These are copied to the unused memory after the variables, so they are not in
; the way of the code
moved_from:
name_system_from:  .DEF "System", 0
name_desktop_from: .DEF "Desktop", 0
text_no_program_from:
  .DEF "This cannot run in Desk08,\n"
  .DEF "or it needs a model 2.", 0
ask_sound_from: SOUND 660, WAVE_TRIANGLE, 12, 2, 0, 0
ask_window_from:
  WINDOW 0, 0, 0, 0, 0, ask_title, ask_draw, ask_ok
ask_ok_from:
  CONTROL CONTROL_BUTTON, 0, 0, 8, ask_text_ok
ask_cancel_from:
  CONTROL CONTROL_BUTTON, 0, 0, 8, ask_text_cancel
  .DEF CONTROL_END
ask_title_from:       .DEF "Desk08", 0
ask_text_ok_from:     .DEF "OK", 0
ask_text_cancel_from: .DEF "Cancel", 0
.ORG moved_from + MOVED_BYTES ; An error here means that MOVED_BYTES is too small

; Their final addresses
name_system = moved + name_system_from - moved_from
name_desktop = moved + name_desktop_from - moved_from
text_no_program = moved + text_no_program_from - moved_from
ask_sound = moved + ask_sound_from - moved_from
ask_window = moved + ask_window_from - moved_from
ask_ok = moved + ask_ok_from - moved_from
ask_cancel = moved + ask_cancel_from - moved_from
ask_title = moved + ask_title_from - moved_from
ask_text_ok = moved + ask_text_ok_from - moved_from
ask_text_cancel = moved + ask_text_cancel_from - moved_from

services:
  WORD pointer_hide
  WORD pointer_show
  WORD service_fill
  WORD service_frame
  WORD service_invert
  WORD service_cursor
  WORD set_style
  WORD service_text
  WORD service_char
  WORD service_number
  WORD service_picture
  WORD service_tint
  .RES 4 * 2
  WORD wait_event
  WORD window_open
  WORD window_close
  WORD window_redraw
  WORD set_menus
  WORD ask
  WORD run
  WORD input
  WORD set_desktop
  WORD service_top
  WORD poll_event
  WORD apply_settings
  WORD play_sound
services_end:
