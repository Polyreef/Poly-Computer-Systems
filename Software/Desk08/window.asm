; Desk08 - Windows and their controls
;
; The system only keeps the addresses of the windows, from the bottom to the
; top. Everything else is in the memory of the program, see WINDOW in
; desk08.asm.

MAX_WINDOWS = 6

; Loads the data of the window at Y:Z to window_col - window_controls, and its
; inside becomes the origin of the drawing services
window_load:
  STORE2 window_address
  LDI X, 0
@byte:
  STORE window_index, X
  LOAD2 window_address
  CALL add
  LDR M, Y
  LDR N, Z
  LDM Y
  POINT window_col
  LDR O, X
  STM Y
  LDI O, 0
  ADI X, 1
  IFLT X, WINDOW_BYTES, @byte
  LOAD X, window_col
  STORE origin_col, X
  LOAD X, window_row
  ADI X, TITLE_HEIGHT
  STORE origin_row, X
  RTS

; Loads window X, 0 is the bottom one
window_number:
  SHL X
  POINT window_list
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  GOTO window_load

; Loads the top window, X is 0 if there is none
window_top:
  LOAD X, window_count
  IFNZ X, @load
  STORE origin_col, X
  STORE origin_row, X
  PUT focus, FOCUS_NONE
  LDI X, 0
  RTS
@load:
  SUI X, 1
  CALL window_number
  LDI X, 1
  RTS

; The box is the whole window
window_box:
  LOAD X, window_col
  STORE box_col, X
  LOAD X, window_row
  STORE box_row, X
  LOAD X, window_w
  STORE box_w, X
  LOAD X, window_h
  STORE box_h, X
  RTS

; Draws the loaded window: X = 1 if it is the top one
window_draw:
  PSH X
  CALL window_box
  LDI X, TITLE_HEIGHT
  LOAD Y, box_row
  ADD Y, X
  STORE box_row, Y
  LOAD Y, box_h
  SUB Y, X
  STORE box_h, Y
  LDI X, FILL_WHITE
  CALL draw_fill
  POP X
  PSH X
  CALL window_title_bar
  CALL window_box
  CALL draw_frame
  POP X

  LDI Y, FOCUS_NONE
  IFEQ X, 0, @focus
  LOAD Y, focus
@focus:
  STORE focus_shown, Y
  CALL controls_draw

  ; The program draws the rest
  LOAD2 window_routine
  LDR X, Y
  IOR X, Z
  IFNZ X, @routine
  RTS
@routine:
  LDI X, STYLE_NORMAL
  PSH Y
  PSH Z
  CALL set_style
  POP N
  POP M
  JMP

; Draws the title of the loaded window: X = 1 if it is the top one
window_title_bar:
  PSH X
  CALL window_box
  PUT box_h, TITLE_HEIGHT
  POP X
  PSH X
  IFNZ X, @top
  LDI X, FILL_BAR
  GOTO @fill
@top:
  LDI X, FILL_BLUE
@fill:
  CALL draw_fill
  CALL draw_frame
  POP X
  IFNZ X, @top_style
  LDI X, STYLE_BAR
  GOTO @style
@top_style:
  LDI X, STYLE_TITLE
@style:
  CALL set_style

  LOAD X, window_row
  ADI X, 2
  STORE text_row, X
  LOAD X, window_col
  ADI X, 1
  STORE text_col, X
  LOAD X, window_flags
  LDI Y, FLAG_CLOSE
  AND X, Y
  IFEQ X, 0, @title
  LDI X, CHAR_CLOSE
  CALL draw_char
  LOAD X, text_col
  ADI X, 1
  STORE text_col, X
@title:
  LOAD2 window_title
  GOTO draw_text

; Opens the window at Y:Z on the top of the others
window_open:
  LOAD X, window_count
  IFLT X, MAX_WINDOWS, @possible
  RTS
@possible:
  PSH Y
  PSH Z
  LDI X, WINDOW_FOCUS
  CALL add
  LDR M, Y
  LDR N, Z
  LDI X, FOCUS_FIRST
  STM X
  CALL pointer_hide
  CALL window_leave_top
  POP Z
  POP Y
  LOAD X, window_count
  CALL window_store
  LOAD X, window_count
  ADI X, 1
  STORE window_count, X
  CALL window_draw_top
  GOTO pointer_show

; window_list + X * 2 = Y:Z
window_store:
  SHL X
  POINT window_list
  LDR O, X
  STM Y
  ADI O, 1
  STM Z
  LDI O, 0
  RTS

; The top window will be under another one
window_leave_top:
  CALL window_top
  IFEQ X, 0, @none
  LDI X, 0
  CALL window_title_bar
  LDI X, FOCUS_NONE
  STORE focus_shown, X
  CALL controls_draw
@none:
  RTS

; Draws the top window. The same control has the focus as before, or the first
; button if the window is new.
window_draw_top:
  CALL window_top
  IFEQ X, 0, @none
  LOAD X, window_focus
  STORE focus, X
  IFEQ X, FOCUS_FIRST, @new
@draw:
  LDI X, 1
  GOTO window_draw
@new:
  CALL focus_first
  GOTO @draw
@none:
  RTS

; Finds the window at Y:Z, X = its number or window_count
window_find:
  STORE2 window_address
  LDI X, 0
@next:
  STORE window_index, X
  LOAD Y, window_count
  POINT @end
  JER X, Y
  SHL X
  POINT window_list
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  LOAD X, window_address
  EOR X, Y
  IFNZ X, @different
  LOAD X, window_address + 1
  EOR X, Z
  IFNZ X, @different
  LOAD X, window_index
@end:
  RTS
@different:
  LOAD X, window_index
  ADI X, 1
  GOTO @next

; Closes the window at Y:Z
window_close:
  CALL window_find
  LOAD Y, window_count
  POINT @found
  JLR X, Y
  RTS
@found:
  PSH X
  CALL pointer_hide
  POP X
  PSH X
  CALL window_number
  CALL window_box
  POP X
  CALL window_remove
  CALL window_box_repair
  GOTO pointer_show

; Takes window X out of the list
window_remove:
  ADI X, 1
  LOAD Y, window_count
  POINT @last
  JER X, Y
  PSH X
  SHL X
  POINT window_list
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  SUI X, 2
  SHR X
  CALL window_store
  POP X
  GOTO window_remove
@last:
  SUI X, 1
  STORE window_count, X
  RTS

; Brings window X to the top
window_raise:
  STORE window_index, X
  ADI X, 1
  LOAD Y, window_count
  POINT @already
  JER X, Y
  CALL pointer_hide
  LOAD X, window_index
  PSH X
  CALL window_leave_top
  POP X
  PSH X
  CALL window_number
  POP X
  CALL window_remove
  LOAD X, window_count
  LOAD2 window_address
  CALL window_store
  LOAD X, window_count
  ADI X, 1
  STORE window_count, X
  CALL window_draw_top
  GOTO pointer_show
@already:
  RTS

; Draws the desktop in the box, then every window that has lost something. The
; top one is always drawn.
window_box_repair:
  LOAD X, box_col
  STORE repair_col, X
  LOAD X, box_row
  STORE repair_row, X
  LOAD X, box_w
  STORE repair_w, X
  LOAD X, box_h
  STORE repair_h, X
  LDI X, FILL_DESKTOP
  CALL draw_fill

  ; The program can draw on the desktop. X is not 0 if it was also outside the
  ; box, then every window is drawn again.
  LDI X, 0
  STORE origin_col, X
  STORE origin_row, X
  LOAD2 desktop_routine
  IOR X, Y
  IOR X, Z
  IFEQ X, 0, @no_routine
  LDR M, Y
  LDR N, Z
  JSR
@no_routine:
  STORE repair_all, X
  LDI X, 0
@next:
  STORE repair_index, X
  ADI X, 1
  LOAD Y, window_count
  POINT @not_top
  JLR X, Y
  GOTO window_draw_top
@not_top:
  SUI X, 1
  CALL window_number
  LOAD X, repair_all
  IFNZ X, @draw

  ; Does it overlap the box?
  LOAD X, repair_col
  LOAD Y, window_col
  LOAD Z, window_w
  ADD Z, Y
  POINT @overlap_1 ; repair_col < end of the window
  JLR X, Z
  GOTO @skip
@overlap_1:
  LOAD Z, repair_w
  ADD X, Z
  POINT @overlap_2
  JLR Y, X
  GOTO @skip
@overlap_2:
  LOAD X, repair_row
  LOAD Y, window_row
  LOAD Z, window_h
  ADD Z, Y
  POINT @overlap_3
  JLR X, Z
  GOTO @skip
@overlap_3:
  LOAD Z, repair_h
  ADD X, Z
  POINT @draw
  JLR Y, X
  GOTO @skip
@draw: ; The windows above it have to be drawn too
  PUT repair_all, 1
  LDI X, 0
  CALL window_draw
@skip:
  LOAD X, repair_index
  ADI X, 1
  GOTO @next

; Draws the window at Y:Z again. The ones above it are drawn too.
window_redraw:
  CALL window_find
  LOAD Y, window_count
  POINT @found
  JLR X, Y
  RTS
@found:
  PSH X
  CALL pointer_hide
  POP X
@next:
  STORE repair_index, X
  CALL window_number
  LOAD X, repair_index
  ADI X, 1
  LOAD Y, window_count
  POINT @top
  JER X, Y
  LDI X, 0
  CALL window_draw
  LOAD X, repair_index
  ADI X, 1
  GOTO @next
@top:
  LDI X, 1
  CALL window_draw
  GOTO pointer_show

;----------------------------------- Moving -----------------------------------

; Moves the top window while the button is held down. It started at click_col,
; click_row, and the window is loaded.
window_drag:
  LOAD X, window_col
  STORE drag_col, X
  LOAD X, window_row
  STORE drag_row, X
  CALL drag_outline
@loop:
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  STORE drag_button, X

  PUT limit_min, 0
  LDI X, 40
  LOAD Y, window_w
  SUB X, Y
  STORE limit_max, X
  LOAD X, window_col
  LOAD Y, mouse_col
  LOAD Z, click_col
  CALL move_limited
  STORE drag_new_col, X
  PUT limit_min, MENU_HEIGHT
  LDI X, 200
  LOAD Y, window_h
  SUB X, Y
  STORE limit_max, X
  LOAD X, window_row
  LOAD Y, mouse_row
  LOAD Z, click_row
  CALL move_limited
  STORE drag_new_row, X

  LOAD Y, drag_row
  EOR X, Y
  LOAD Y, drag_new_col
  LOAD Z, drag_col
  EOR Y, Z
  IOR X, Y
  IFEQ X, 0, @same_place
  CALL drag_outline ; Removes it
  LOAD X, drag_new_col
  STORE drag_col, X
  LOAD X, drag_new_row
  STORE drag_row, X
  CALL drag_outline
@same_place:
  LOAD X, drag_button
  IFNZ X, @loop

  CALL drag_outline
  LOAD X, drag_col
  LOAD Y, window_col
  EOR X, Y
  LOAD Y, drag_row
  LOAD Z, window_row
  EOR Y, Z
  IOR X, Y
  IFNZ X, @moved
  RTS
@moved:
  CALL pointer_hide
  CALL window_box
  LOAD2 window_address
  LDR M, Y
  LDR N, Z
  PSH M
  PSH N
  LOAD X, drag_row
  LOAD Y, drag_col
  POP N
  POP M
  STM Y
  LDI O, WINDOW_ROW
  STM X
  LDI O, 0
  CALL window_box_repair
  GOTO pointer_show

; X += Y - Z, but it stays between limit_min and limit_max
move_limited:
  POINT @back
  JLR Y, Z
  SUB Y, Z
  LOAD Z, limit_max
  SUB Z, X
  POINT @max
  JLR Z, Y
  ADD X, Y
  RTS
@max:
  LOAD X, limit_max
  RTS
@back:
  SUB Z, Y
  PSH X
  LOAD Y, limit_min
  SUB X, Y
  LDR Y, X
  POP X
  POINT @min
  JLR Y, Z
  SUB X, Z
  RTS
@min:
  LOAD X, limit_min
  RTS

; Inverts the edges of the window at drag_col, drag_row
drag_outline:
  CALL pointer_hide
  CALL window_box
  LOAD X, drag_col
  STORE box_col, X
  LOAD X, drag_row
  STORE box_row, X
  LDI Z, 1
  CALL set_sides
  CALL draw_sides
  PUT box_h, 1
  CALL draw_invert
  LOAD X, drag_row
  LOAD Y, window_h
  ADD X, Y
  SUI X, 1
  STORE box_row, X
  CALL draw_invert
  GOTO pointer_show

;---------------------------------- Controls ----------------------------------

; Loads control X of the loaded window to control_type - control_text, its
; position will be on the screen. X = its type, 0 after the last one.
control_load:
  STORE control_index, X
  LOAD2 window_controls
  LDR X, Y
  IOR X, Z
  IFNZ X, @exists
  STORE control_type, X
  RTS
@exists:
  LOAD X, control_index
  SHL X
  CALL add
  SHL X
  CALL add
  STORE2 control_address
  LDI X, 0
@byte:
  PSH X
  LOAD2 control_address
  CALL add
  LDR M, Y
  LDR N, Z
  LDM Y
  POP X
  POINT control_type
  LDR O, X
  STM Y
  LDI O, 0
  ADI X, 1
  IFLT X, CONTROL_BYTES, @byte
  LOAD X, control_col
  LOAD Y, origin_col
  ADD X, Y
  STORE control_col, X
  LOAD X, control_row
  LOAD Y, origin_row
  ADD X, Y
  STORE control_row, X
  LOAD X, control_type
  RTS

controls_draw:
  LDI X, 0
@next:
  CALL control_load
  IFEQ X, 0, @end
  CALL control_draw
  LOAD X, control_index
  ADI X, 1
  GOTO @next
@end:
  RTS

; The style of a button or checkbox that has the focus is different
control_style:
  LOAD X, control_index
  LOAD Y, focus_shown
  POINT @focus
  JER X, Y
  LDI X, STYLE_NORMAL
  GOTO set_style
@focus:
  LDI X, STYLE_TITLE
  GOTO set_style

control_draw:
  LOAD X, control_col
  STORE text_col, X
  STORE text_left, X
  LOAD X, control_row
  STORE text_row, X
  LOAD X, control_type
  IFEQ X, CONTROL_BUTTON, @button
  IFEQ X, CONTROL_CHECKBOX, @checkbox
  LDI X, STYLE_NORMAL
  CALL set_style
@text:
  LOAD2 control_text
  GOTO draw_text

@checkbox:
  LDI X, STYLE_NORMAL
  CALL set_style
  LOAD X, control_w
  ADI X, CHAR_UNCHECKED ; CHAR_CHECKED is the next one
  CALL draw_char
  LOAD X, text_col
  ADI X, 1
  STORE text_col, X
  CALL control_style
  GOTO @text

@button:
  CALL control_box
  LDI X, FILL_WHITE
  LOAD Y, control_index
  LOAD Z, focus_shown
  POINT @focus
  JER Y, Z
  GOTO @fill
@focus:
  LDI X, FILL_BLUE
@fill:
  CALL draw_fill
  CALL draw_frame
  CALL control_style

  ; The text is in the middle
  LOAD2 control_text
  CALL string_end
  LOAD Y, control_w
  SUB Y, X
  SHR Y
  LOAD X, control_col
  ADD X, Y
  STORE text_col, X
  LOAD X, control_row
  ADI X, 3
  STORE text_row, X
  GOTO @text

control_box:
  LOAD X, control_col
  STORE box_col, X
  LOAD X, control_row
  STORE box_row, X
  LOAD X, control_w
  STORE box_w, X
  PUT box_h, BUTTON_HEIGHT
  RTS

; Y:Z = the address after the text at Y:Z, X = its length
string_end:
  PUT string_length, 0
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFEQ X, 0, @end
  LOAD X, string_length
  ADI X, 1
  STORE string_length, X
  GOTO @next
@end:
  LOAD X, string_length
  RTS

; Is Y, Z on the loaded control? X is not 0 if it is. Only for buttons and
; checkboxes.
control_hit:
  STORE hit_col, Y
  STORE hit_row, Z
  LOAD X, control_type
  IFEQ X, CONTROL_LABEL, @no
  CALL control_box
  LOAD X, control_type
  IFEQ X, CONTROL_BUTTON, @check
  LOAD2 control_text
  CALL string_end
  ADI X, 2
  STORE box_w, X
  LOAD X, box_row
  SUI X, 2
  STORE box_row, X
@check:
  LOAD X, hit_col
  LOAD Y, box_col
  POINT @no
  JLR X, Y
  SUB X, Y
  LOAD Y, box_w
  POINT @column
  JLR X, Y
@no:
  LDI X, 0
  RTS
@column:
  LOAD X, hit_row
  LOAD Y, box_row
  POINT @no
  JLR X, Y
  SUB X, Y
  LOAD Y, box_h
  POINT @yes
  JLR X, Y
  GOTO @no
@yes:
  LDI X, 1
  RTS

; X = control at click_col, click_row, or FOCUS_NONE
control_find:
  LDI X, 0
@next:
  CALL control_load
  IFEQ X, 0, @none
  LOAD Y, click_col
  LOAD Z, click_row
  CALL control_hit
  IFNZ X, @found
  LOAD X, control_index
  ADI X, 1
  GOTO @next
@found:
  LOAD X, control_index
  RTS
@none:
  LDI X, FOCUS_NONE
  RTS

; Inverts the loaded control
control_invert:
  CALL pointer_hide
  LOAD Y, control_col
  LOAD Z, control_row
  CALL control_hit ; Sets the box
  CALL draw_invert
  GOTO pointer_show

; The button is held down on the loaded control. X is not 0 if it was released
; there.
control_press:
  PUT press_inside, 0
@loop:
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  STORE press_button, X
  LOAD Y, mouse_col
  LOAD Z, mouse_row
  CALL control_hit
  LOAD Y, press_inside
  POINT @same
  JER X, Y
  STORE press_inside, X
  CALL control_invert
@same:
  LOAD X, press_button
  IFNZ X, @loop
  LOAD X, press_inside
  IFEQ X, 0, @outside
  CALL control_invert
  GOTO control_use
@outside:
  RTS

; Uses the loaded control, X is not 0
control_use:
  LOAD X, control_type
  IFEQ X, CONTROL_CHECKBOX, @checkbox
  RTS
@checkbox: ; Also changes it in the memory of the program
  LOAD X, control_w
  LDI Y, 1
  EOR X, Y
  STORE control_w, X
  LOAD2 control_address
  LDR M, Y
  LDR N, Z
  LDI O, 3
  STM X
  LDI O, 0
  CALL pointer_hide
  CALL control_draw
  CALL pointer_show
  LDI X, 1
  RTS

;------------------------------------ Focus -----------------------------------

FOCUS_NONE  = $FF
FOCUS_FIRST = $FE ; Not chosen yet

; The first button of the loaded window
focus_first:
  LDI X, 0
@next:
  CALL control_load
  IFEQ X, 0, @none
  IFEQ X, CONTROL_BUTTON, @found
  LOAD X, control_index
  ADI X, 1
  GOTO @next
@none:
  LDI X, FOCUS_NONE
  STORE focus, X
  RTS
@found:
  LOAD X, control_index
  STORE focus, X
  RTS

; The next button or checkbox
focus_next:
  PUT focus_tries, 2
  LOAD X, focus
  ADI X, 1
@next:
  CALL control_load
  IFEQ X, 0, @again
  IFEQ X, CONTROL_LABEL, @skip
  LOAD X, control_index
  GOTO focus_set
@skip:
  LOAD X, control_index
  ADI X, 1
  GOTO @next
@again:
  LOAD X, focus_tries
  SUI X, 1
  STORE focus_tries, X
  IFEQ X, 0, @none
  LDI X, 0
  GOTO @next
@none:
  RTS

; Control X gets the focus
focus_set:
  LOAD Y, focus
  POINT @same
  JER X, Y
  STORE focus, X
  STORE focus_shown, X
  PSH Y
  LOAD2 window_address ; The window remembers it
  LDI X, WINDOW_FOCUS
  CALL add
  LOAD X, focus
  LDR M, Y
  LDR N, Z
  STM X
  CALL pointer_hide
  LOAD X, focus
  CALL control_load
  CALL control_draw
  POP X
  IFEQ X, FOCUS_NONE, @no_old
  CALL control_load
  CALL control_draw
@no_old:
  CALL pointer_show
@same:
  RTS
