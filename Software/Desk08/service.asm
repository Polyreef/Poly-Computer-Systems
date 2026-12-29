; Desk08 - The drawing services: they hide the mouse pointer, and positions are
; relative to the inside of the top window

.MAC WITHOUT_POINTER routine
  POINT routine
  PSH M
  PSH N
  GOTO without_pointer
.CAM

; Black in the box becomes blue (X = $55) or grey ($AA), only for model 2
tint_part:
  LOAD Y, draw_n
tint_bits:
  LDI Z, 0 ; Patched
@next:
  SUI Y, 1
  LOAD X, draw_page
  LOAD N, draw_low
  LDR M, X
  LDR O, Y
  LDM X
  IOR X, Z
  STM X
  LDI O, 0
  IFNZ Y, @next
  RTS

service_tint:
  STORE tint_bits + 1, X
  CALL box_origin
  TEXT tint_part
  POINT each_part
  PSH M
  PSH N ; Continues in without_pointer

; Calls the routine on the stack with the same X, Y and Z
without_pointer:
  PSH X
  PSH Y
  PSH Z
  CALL pointer_hide
  POP Z
  POP Y
  POP X
  POP N
  POP M
  JSR
  GOTO pointer_show

service_fill:
  WITHOUT_POINTER @draw
@draw:
  PSH X
  CALL box_origin
  POP X
  GOTO draw_fill

service_frame:
  CALL box_origin
  WITHOUT_POINTER draw_frame

service_invert:
  CALL box_origin
  WITHOUT_POINTER draw_invert

service_text:
  WITHOUT_POINTER draw_text

service_char:
  WITHOUT_POINTER draw_char

service_number:
  WITHOUT_POINTER draw_number

service_cursor:
  LOAD Z, origin_col
  ADD X, Z
  STORE text_col, X
  STORE text_left, X
  LOAD Z, origin_row
  ADD Y, Z
  STORE text_row, Y
  RTS

box_origin:
  LOAD X, box_col
  LOAD Y, origin_col
  ADD X, Y
  STORE box_col, X
  LOAD X, box_row
  LOAD Y, origin_row
  ADD X, Y
  STORE box_row, X
  RTS

set_menus:
  STORE2 menu_texts
  GOTO menu_bar

; Y:Z = routine that draws on the desktop, or 0. The screen is drawn again.
set_desktop:
  STORE2 desktop_routine
desktop_redraw:
  CALL pointer_hide
  BOX 0, MENU_HEIGHT, 40, 200 - MENU_HEIGHT
  CALL window_box_repair
  GOTO pointer_show

; X = colour of the desktop and the titles (model 2), Y = pattern of the desktop
; (model 1), Z = frames for a double click. The screen is drawn again.
apply_settings:
  STORE double_click, Z
  STORE GPU_PAL4A, X ; Colour 0 is always black
  SHL Y
  POINT patterns
  LDR O, Y
  LDM X
  ADI O, 1
  LDM Y
  LDI O, 0
  STORE fills + FILL_DESKTOP * 2, X
  STORE fills + FILL_DESKTOP * 2 + 1, Y
  GOTO desktop_redraw

; Starts the sound at Y:Z on voice X. The last one of its 8 bytes is for SND_PLAY.
play_sound:
  SHL X
  SHL X
  SHL X
  SHL X
  ADI X, SND_PITCH_H & $FF
  STORE @to + 1, X
  LDI X, 0
@next:
  LDR M, Y
  LDR N, Z
  LDR O, X
  PSH Y
  LDM Y
  LDI M, SND_PITCH_H >> 8
@to:
  LDI N, 0 ; Patched
  STM Y
  POP Y
  LDI O, 0
  ADI X, 1
  IFLT X, 8, @next
  RTS

service_top:
  CALL window_top
  LOAD2 window_address
  RTS

; Draws the picture at Y:Z in the box: 1 = black, 0 = white
service_picture:
  STORE2 picture_from
  CALL box_origin
  WITHOUT_POINTER draw_picture

; The addresses are written into the loops, so they only have to be found once
; for a row
draw_picture:
  LOAD Z, box_col
  CALL column_bytes
  LOAD Y, box_row
  CALL draw_address
  IFEQ Y, WINDOW_END - 1, picture_slow ; The row can continue in the next bank
  LOAD X, SYS_MODEL
  IFEQ X, 2, picture_colour

  STORE picture_to + 1, Y
  STORE picture_to + 3, Z
  LOAD2 picture_from
  STORE picture_next + 1, Y
  STORE picture_next + 3, Z
  LOAD X, box_w
  STORE picture_end + 1, X
  LDI Z, 0
picture_next:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  NOT X
picture_to:
  LDI M, 0 ; Patched
  LDI N, 0
  STM X
  LDI O, 0
  ADI Z, 1
  POINT picture_next
picture_end:
  JLI Z, 0 ; Patched

picture_row: ; The next row
  LOAD2 picture_from
  LOAD X, box_w
  CALL add
  STORE2 picture_from
  LOAD X, box_row
  ADI X, 1
  STM X
  LOAD X, box_h
  SUI X, 1
  STM X
  IFNZ X, draw_picture
  RTS

picture_colour: ; 2 bytes for each
  STORE picture_to_1 + 1, Y
  STORE picture_to_1 + 3, Z
  STORE picture_to_2 + 1, Y
  STORE picture_to_2 + 3, Z
  LOAD2 picture_from
  STORE picture_next_2 + 1, Y
  STORE picture_next_2 + 3, Z
  LOAD X, box_w
  STORE picture_end_2 + 1, X
  LDI Z, 0
picture_next_2:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  NOT X
  LDI Y, $0F
  AND Y, X
  SHR X
  SHR X
  SHR X
  SHR X
  POINT pixel_pairs
  LDR O, X
  LDM X
  LDR O, Y
  LDM Y
  LDR O, Z
  ADD O, Z
picture_to_1:
  LDI M, 0 ; Patched
  LDI N, 0
  STM X
  ADI O, 1
picture_to_2:
  LDI M, 0 ; Patched
  LDI N, 0
  STM Y
  LDI O, 0
  ADI Z, 1
  POINT picture_next_2
picture_end_2:
  JLI Z, 0 ; Patched
  GOTO picture_row

picture_slow: ; An address for every byte
  PUT picture_col, 0
@byte:
  LOAD2 picture_from
  LOAD X, picture_col
  CALL add
  LDR M, Y
  LDR N, Z
  LDM X
  NOT X
  STORE picture_byte, X
  LOAD X, SYS_MODEL
  IFEQ X, 1, @model_1
  LOAD X, picture_byte
  SHR X
  SHR X
  SHR X
  SHR X
  LDI Z, 0
  CALL @pixels
  LOAD X, picture_byte
  LDI Y, $0F
  AND X, Y
  LDI Z, 1
  CALL @pixels
  GOTO @drawn
@model_1:
  LOAD X, picture_byte
  LDI Z, 0
  CALL @put
@drawn:
  LOAD X, picture_col
  ADI X, 1
  STORE picture_col, X
  LOAD Y, box_w
  POINT @byte
  JLR X, Y
  GOTO picture_row

@pixels: ; 4 pixels with 2 bits
  POINT pixel_pairs
  LDR O, X
  LDM X
  LDI O, 0
@put: ; X = byte Z of the column
  PSH X
  PSH Z
  LOAD Z, box_col
  LOAD X, picture_col
  ADD Z, X
  CALL column_bytes
  POP X
  ADD Z, X
  LOAD Y, box_row
  CALL draw_address
  POP X
  STM X
  RTS

; 4 pixels with 2 bits
pixel_pairs:
  .DEF $00, $03, $0C, $0F, $30, $33, $3C, $3F
  .DEF $C0, $C3, $CC, $CF, $F0, $F3, $FC, $FF

; The user writes a text, see ASK
input:
  LDI X, 2
  GOTO ask

; Shows the message at Y:Z in a window. X = 0: only OK, 1: OK and Cancel. X is
; 1 if the answer is OK. The screen under it is drawn again after that.
ask:
  STORE2 ask_text
  STORE ask_type, X
  PUT ask_width, 20
  PUT ask_height, BUTTON_HEIGHT + TITLE_HEIGHT + 30
  LOAD X, ask_type
  IFLT X, 2, @no_input
  PUT ask_width, INPUT_LENGTH + 3
  PUT ask_height, BUTTON_HEIGHT * 2 + TITLE_HEIGHT + 34
@no_input:

  ; Its size: the longest line and the number of the lines
  LDI X, 0
@next:
  STORE string_length, X
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  LDI X, 1
  CALL add
  POP X
  IFEQ X, 0, @line
  IFEQ X, '\n', @line
  LOAD X, string_length
  ADI X, 1
  GOTO @next
@line:
  PSH X
  PSH Y
  LOAD X, string_length
  LOAD Y, ask_width
  POINT @shorter
  JLR X, Y
  STORE ask_width, X
@shorter:
  POP Y
  POP X
  IFEQ X, 0, @end
  LOAD X, ask_height
  ADI X, LINE_HEIGHT
  STORE ask_height, X
  LDI X, 0
  GOTO @next
@end:

  ; In the middle of the screen
  LOAD X, ask_width
  ADI X, 4
  STORE ask_window + WINDOW_WIDTH, X
  LDI Y, 40
  SUB Y, X
  SHR Y
  STORE ask_window + WINDOW_COL, Y
  LOAD X, ask_height
  STORE ask_window + WINDOW_HEIGHT, X
  LDI Y, 200
  SUB Y, X
  SHR Y
  STORE ask_window + WINDOW_ROW, Y
  SUI X, BUTTON_HEIGHT + TITLE_HEIGHT + 6
  STORE ask_ok + 2, X
  STORE ask_cancel + 2, X

  ; The buttons are in the middle too
  LOAD Y, ask_window + WINDOW_WIDTH
  SHR Y
  LOAD X, ask_type
  IFEQ X, 0, @one
  STORE ask_cancel, X ; CONTROL_LABEL, it is changed below
  PUT ask_cancel, CONTROL_BUTTON
  LDR X, Y
  ADI X, 1
  STORE ask_cancel + 1, X
  SUI Y, 9
  GOTO @buttons
@one:
  STORE ask_cancel, X ; CONTROL_END
  SUI Y, 4
@buttons:
  STORE ask_ok + 1, Y

  LOAD X, modal
  PSH X
  PUT modal, 1
  TEXT ask_window
  CALL window_open
  LOAD X, ask_type
  IFEQ X, 2, @wait
  TEXT ask_sound
  LDI X, 3
  CALL play_sound
@wait:
  CALL wait_event
  IFEQ X, EVENT_CONTROL, @button
  IFEQ X, EVENT_KEY, @key
  GOTO @wait
@key:
  IFEQ Y, KEY_ESCAPE, @cancel
  LOAD X, ask_type
  IFLT X, 2, @wait
  CALL input_key
  GOTO @wait
@button:
  IFEQ Y, 0, @ok
@cancel:
  LDI X, 0
  GOTO @close
@ok:
  LDI X, 1
@close:
  POP Y
  STORE modal, Y
  PSH X
  TEXT ask_window
  CALL window_close
  POP X
  RTS

ask_draw:
  LDI X, 2
  LDI Y, 10
  CALL service_cursor
  LOAD2 ask_text
  CALL draw_text
  LOAD X, ask_type
  IFLT X, 2, input_end

; Draws the input_text in its frame
input_draw:
  CALL pointer_hide
  LOAD X, origin_col
  ADI X, 2
  STORE box_col, X
  ADI X, 1
  STORE text_col, X
  LOAD X, origin_row
  LOAD Y, ask_ok + 2
  ADD X, Y
  SUI X, 19
  STORE box_row, X
  ADI X, 3
  STORE text_row, X
  PUT box_w, INPUT_LENGTH + 3
  PUT box_h, BUTTON_HEIGHT
  LDI X, FILL_WHITE
  CALL draw_fill
  CALL draw_frame
  TEXT input_text
  CALL draw_text
  LDI X, '_'
  CALL draw_char
  CALL pointer_show
input_end:
  RTS

; Key Y was pressed while the text is edited
input_key:
  PSH Y
  TEXT input_text
  CALL string_end
  POP Y
  IFEQ Y, KEY_BACKSPACE, @delete
  IFLT Y, ' ', input_end
  IFLT Y, $7F, @add
  RTS
@add:
  IFEQ X, INPUT_LENGTH, input_end
  POINT input_text
  LDR O, X
  STM Y
  ADI O, 1
  LDI X, 0
  STM X
  LDI O, 0
  GOTO input_draw
@delete:
  IFEQ X, 0, input_end
  SUI X, 1
  POINT input_text
  LDR O, X
  LDI X, 0
  STM X
  LDI O, 0
  GOTO input_draw
