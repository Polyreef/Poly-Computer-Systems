; Desk08 - The drawing services: they hide the mouse pointer, and positions are
; relative to the inside of the top window

.MAC WITHOUT_POINTER routine
  PSH X
  PSH Y
  PSH Z
  CALL pointer_hide
  POP Z
  POP Y
  POP X
  CALL routine
  GOTO pointer_show
.CAM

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

; Shows the message at Y:Z in a window. X = 0: only OK, 1: OK and Cancel. X is
; 1 if the answer is OK. The screen under it is drawn again after that.
ask:
  STORE2 ask_text
  STORE ask_type, X

  ; Its size: the longest line and the number of the lines
  PUT ask_width, 20
  PUT ask_height, BUTTON_HEIGHT + TITLE_HEIGHT + 30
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
@wait:
  CALL wait_event
  IFEQ X, EVENT_CONTROL, @button
  IFEQ X, EVENT_KEY, @key
  GOTO @wait
@key:
  IFEQ Y, KEY_ESCAPE, @cancel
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
  GOTO draw_text

ask_window:
  WINDOW 0, 0, 0, 0, 0, ask_title, ask_draw, ask_ok
ask_ok:
  CONTROL CONTROL_BUTTON, 0, 0, 8, ask_text_ok
ask_cancel:
  CONTROL CONTROL_BUTTON, 0, 0, 8, ask_text_cancel
  .DEF CONTROL_END

ask_title:       .DEF "Desk08", 0
ask_text_ok:     .DEF "OK", 0
ask_text_cancel: .DEF "Cancel", 0
