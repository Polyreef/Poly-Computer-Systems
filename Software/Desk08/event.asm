; Desk08 - Interrupts and events

; Every frame: reads the mouse and moves the pointer
frame_handler:
  SAVE
  LOAD X, ticks
  ADI X, 1
  STM X
  IFNZ X, @same_high
  LOAD X, ticks_high
  ADI X, 1
  STM X
@same_high:

  ; X_H must be the first
  LOAD Y, MOUSE_X_H
  LOAD Z, MOUSE_X_L
  STORE2 mouse_x
  CALL mouse_column
  STORE mouse_col, Z
  LOAD X, MOUSE_Y
  STORE mouse_row, X
  LOAD X, MOUSE_BUTTONS
  STORE mouse_buttons, X

  LOAD X, pointer_busy
  IFNZ X, @done
  LOAD X, mouse_x
  LOAD Y, pointer_x
  EOR X, Y
  LOAD Y, mouse_x + 1
  LOAD Z, pointer_x + 1
  EOR Y, Z
  IOR X, Y
  LOAD Y, mouse_row
  LOAD Z, pointer_y
  EOR Y, Z
  IOR X, Y
  IFEQ X, 0, @done
  CALL pointer_move
@done:
  RESTORE
  RTI

; Keeps the position of a click, even if the program notices it later
mouse_handler:
  SAVE
  INTERRUPTS_OFF
  LOAD X, MOUSE_BUTTONS
  STORE mouse_buttons, X
  LOAD X, MOUSE_STATUS
  LDI Y, BUTTON_LEFT < 1
  AND X, Y
  IFEQ X, 0, @done
  LOAD Y, MOUSE_X_H
  LOAD Z, MOUSE_X_L
  STORE2 click_x
  CALL mouse_column
  STORE click_col, Z
  STORE mouse_col, Z
  LOAD X, MOUSE_Y
  STORE click_row, X
  STORE mouse_row, X
  PUT click_new, 1
@done:
  INTERRUPTS_ON
  RESTORE
  RTI

; Z = column of the pixel Y:Z
mouse_column:
  SHR Z
  SHR Z
  SHR Z
  IFEQ Y, 0, @left_half
  ADI Z, 32
@left_half:
  RTS

; Waits for an event. Clicks on the menus, titles and controls are handled here.
wait_event:
  LDI X, 0
  GOTO start_waiting

; The same, but X is 0 if there is nothing
poll_event:
  LDI X, 1
start_waiting:
  STORE polling, X
wait_again:
  CALL window_top
@loop:
  LOAD X, click_new
  IFNZ X, @click
  LOAD X, KEY_DATA
  IFNZ X, @pressed
  LOAD X, polling
  IFEQ X, 0, @loop
  LDI X, 0
  RTS

@pressed:
  IFEQ X, KEY_F10, @menu_key
  IFEQ X, KEY_TAB, @tab
  IFEQ X, KEY_F1 + 5, @next_window
  IFEQ X, KEY_ENTER, @enter
@key:
  LDR Y, X
  LDI X, EVENT_KEY
  RTS

@menu_key:
  LOAD X, modal
  IFNZ X, @loop
  CALL menu_seek ; X is 0
  IFEQ X, 0, @loop
  PUT menu_held, 0
  CALL menu_run
  GOTO @menu_end

@tab:
  CALL focus_next
  GOTO @loop

@next_window: ; The bottom one comes to the top
  LOAD X, modal
  IFNZ X, @loop
  LOAD X, window_count
  IFLT X, 2, @loop
  LDI X, 0
  CALL window_raise
  GOTO wait_again

@enter:
  LOAD X, focus
  IFEQ X, FOCUS_NONE, @enter_key
  CALL control_load
  CALL control_invert
  LOAD X, ticks
  STORE flash_start, X
@flash: ; A frame can be missed, so it does not wait for an exact number
  LOAD X, ticks
  LOAD Y, flash_start
  SUB X, Y
  IFLT X, 6, @flash
  CALL control_invert
  CALL control_use
  GOTO @control
@enter_key:
  LDI X, KEY_ENTER
  GOTO @key

@click:
  PUT click_new, 0
  LOAD X, click_row
  IFLT X, MENU_HEIGHT, @menu_click

  ; The window under it, from the top one
  LOAD X, window_count
@find:
  IFEQ X, 0, @desktop
  SUI X, 1
  STORE window_index, X
  PSH X
  CALL window_number
  CALL window_hit
  LDR Y, X
  POP X
  IFNZ Y, @window
  LOAD Y, modal
  IFNZ Y, wait_again ; Only the top window can be used
  GOTO @find
@desktop:
  CALL window_top
  LDI X, EVENT_DESKTOP
  LOAD Y, click_col
  LOAD Z, click_row
  RTS

@window:
  LDR Y, X
  ADI Y, 1
  LOAD Z, window_count
  POINT @top
  JER Y, Z
  CALL window_raise
  GOTO wait_again
@top:
  LOAD Y, click_row
  LOAD X, origin_row
  POINT @title
  JLR Y, X
  CALL control_find
  IFEQ X, FOCUS_NONE, @inside
  CALL focus_set
  LOAD X, focus
  CALL control_load
  CALL control_press
  IFEQ X, 0, wait_again
@control:
  LDI X, EVENT_CONTROL
  LOAD Y, focus
  RTS
@inside:
  LOAD Y, click_col
  LOAD X, origin_col
  SUB Y, X
  LOAD Z, click_row
  LOAD X, origin_row
  SUB Z, X
  LDI X, EVENT_CLICK
  RTS

@title:
  LOAD X, window_flags
  LDI Y, FLAG_CLOSE
  AND X, Y
  IFEQ X, 0, @drag
  LOAD X, click_col
  LOAD Y, window_col
  SUB X, Y
  IFLT X, 2, @close
@drag:
  CALL window_drag
  GOTO wait_again
@close:
  LDI X, EVENT_CLOSE
  RTS

@menu_click:
  LOAD X, modal
  IFNZ X, @loop
  LOAD X, click_col ; menu_at uses mouse_col
  STORE mouse_col, X
  CALL menu_at
  IFEQ X, NOTHING, @loop
  PSH X
  PUT menu_held, 1
  POP X
  CALL menu_run
@menu_end:
  IFEQ X, 0, wait_again
  PSH X
  PSH Y
  PSH Z
  CALL window_top
  POP Z
  POP Y
  POP X
  RTS

; X is not 0 if the click is on the loaded window
window_hit:
  LOAD X, click_col
  LOAD Y, window_col
  POINT @no
  JLR X, Y
  SUB X, Y
  LOAD Y, window_w
  POINT @column
  JLR X, Y
@no:
  LDI X, 0
  RTS
@column:
  LOAD X, click_row
  LOAD Y, window_row
  POINT @no
  JLR X, Y
  SUB X, Y
  LOAD Y, window_h
  POINT @yes
  JLR X, Y
  GOTO @no
@yes:
  LDI X, 1
  RTS
