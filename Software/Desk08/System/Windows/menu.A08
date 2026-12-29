; Desk08 - Menus
;
; The menus are texts after each other: the title of the first menu, its items,
; an empty text, the title of the second menu... and an empty text at the end.
; An item that is only "-" is a line.

MENU_HEIGHT = 12 ; Of the bar
ITEM_HEIGHT = 10
LINE_HEIGHT = 10

NOTHING = $FF

; Draws the bar with the titles
menu_bar:
  CALL pointer_hide
  BOX 0, 0, 40, MENU_HEIGHT - 1
  LDI X, FILL_WHITE
  CALL draw_fill
  BOX 0, MENU_HEIGHT - 1, 40, 1
  LDI X, FILL_BLACK
  CALL draw_fill
  LDI X, STYLE_NORMAL
  CALL set_style
  LDI X, 0
@next:
  STORE menu_index, X
  CALL menu_seek
  IFEQ X, 0, @end
  PSH Y
  PSH Z
  LOAD X, menu_col
  STORE text_col, X
  PUT text_row, 2
  POP Z
  POP Y
  CALL draw_text
  LOAD X, menu_index
  ADI X, 1
  GOTO @next
@end:
  GOTO pointer_show

; Y:Z = title of menu X, menu_col = its column. X is 0 if there is no such menu.
menu_seek:
  STORE menu_count, X
  PUT menu_col, 1
  LOAD2 menu_texts
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @none
@next:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @none
  LOAD X, menu_count
  IFEQ X, 0, @found
  SUI X, 1
  STORE menu_count, X
  CALL string_end
  LOAD M, menu_col ; Column += length + 2
  ADD X, M
  ADI X, 2
  STORE menu_col, X
@item:
  CALL string_end
  IFNZ X, @item
  GOTO @next
@found:
  LDI X, 1
@none:
  RTS

; X = menu at column mouse_col of the bar, or NOTHING
menu_at:
  LDI X, 0
@next:
  STORE menu_index, X
  CALL menu_seek
  IFEQ X, 0, @none
  CALL string_end
  ADI X, 2
  LOAD Y, mouse_col
  LOAD Z, menu_col
  SUI Z, 1
  POINT @none
  JLR Y, Z
  SUB Y, Z
  POINT @found
  JLR Y, X
  LOAD X, menu_index
  ADI X, 1
  GOTO @next
@found:
  LOAD X, menu_index
  RTS
@none:
  LDI X, NOTHING
  RTS

; Opens menu X
menu_show:
  STORE menu_open, X
  PUT menu_item, NOTHING
  CALL pointer_hide
  LOAD X, menu_open
  CALL menu_seek
  LOAD X, menu_col
  SUI X, 1
  STORE menu_left, X
  STORE menu_title_col, X
  CALL string_end
  STORE2 menu_items
  ADI X, 2
  STORE menu_title_w, X
  CALL menu_title_invert

  ; Its size
  PUT menu_width, 0
  STORE menu_length, X
  LOAD2 menu_items
@item:
  CALL string_end
  IFEQ X, 0, @counted
  PSH Y
  LOAD Y, menu_width
  POINT @narrow
  JLR X, Y
  STORE menu_width, X
@narrow:
  POP Y
  LOAD X, menu_length
  ADI X, 1
  STORE menu_length, X
  GOTO @item
@counted:
  LOAD X, menu_width
  ADI X, 4
  STORE menu_width, X

  ; It must not leave the screen
  LDI Y, 40
  SUB Y, X
  LOAD X, menu_left
  POINT @fits
  JLR X, Y
  STORE menu_left, Y
@fits:

  CALL menu_box
  CALL box_keep
  LDI X, FILL_WHITE
  CALL draw_fill
  CALL draw_frame
  LDI X, STYLE_NORMAL
  CALL set_style
  LDI X, 0
@draw:
  STORE menu_index, X
  LOAD Y, menu_length
  POINT @end
  JER X, Y
  CALL menu_item_box
  LOAD X, box_col
  ADI X, 1
  STORE text_col, X
  LOAD X, box_row
  ADI X, 1
  STORE text_row, X
  LOAD X, menu_index
  CALL menu_item_text
  IFNZ X, @line
  CALL draw_text
@drawn:
  LOAD X, menu_index
  ADI X, 1
  GOTO @draw
@line:
  LOAD X, box_row
  ADI X, 4
  STORE box_row, X
  PUT box_h, 1
  LDI X, FILL_BLACK
  CALL draw_fill
  GOTO @drawn
@end:
  GOTO pointer_show

menu_title_invert:
  LOAD X, menu_title_col
  STORE box_col, X
  LOAD X, menu_title_w
  STORE box_w, X
  PUT box_row, 0
  PUT box_h, MENU_HEIGHT - 1
  GOTO draw_invert

; The box of the open menu
menu_box:
  LOAD X, menu_left
  STORE box_col, X
  LOAD X, menu_width
  STORE box_w, X
  PUT box_row, MENU_HEIGHT - 1
  LOAD Y, menu_length
  SHL Y
  LDR X, Y
  SHL X
  SHL X
  ADD X, Y
  ADI X, 2
  STORE box_h, X
  RTS

; The box of item X
menu_item_box:
  SHL X
  LDR Y, X
  SHL X
  SHL X
  ADD X, Y
  ADI X, MENU_HEIGHT
  STORE box_row, X
  PUT box_h, ITEM_HEIGHT
  LOAD X, menu_left
  ADI X, 1
  STORE box_col, X
  LOAD X, menu_width
  SUI X, 2
  STORE box_w, X
  RTS

; Y:Z = text of item X, X is not 0 if it is a line
menu_item_text:
  STORE menu_count, X
  LOAD2 menu_items
@next:
  LOAD X, menu_count
  IFEQ X, 0, @found
  SUI X, 1
  STORE menu_count, X
  CALL string_end
  GOTO @next
@found:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, '-', @maybe
  LDI X, 0
  RTS
@maybe:
  PSH Y
  PSH Z
  CALL string_end
  POP Z
  POP Y
  IFEQ X, 1, @line
  LDI X, 0
@line:
  RTS

menu_hide:
  CALL pointer_hide
  PUT keep_full, 0
  CALL menu_box
  CALL box_restore
  LOAD X, keep_full
  POINT @restored
  JER O, X
  CALL menu_box ; There was no place for all of it
  CALL window_box_repair
@restored:
  CALL menu_title_invert
  GOTO pointer_show

; X = item under the mouse, or NOTHING
menu_item_at:
  LOAD X, mouse_col
  LOAD Y, menu_left
  POINT @none
  JLR X, Y
  SUB X, Y
  LOAD Y, menu_width
  POINT @column
  JLR X, Y
  GOTO @none
@column:
  LOAD Y, mouse_row
  IFLT Y, MENU_HEIGHT, @none
  SUI Y, MENU_HEIGHT
  LDI X, 0
@divide:
  IFLT Y, ITEM_HEIGHT, @divided
  SUI Y, ITEM_HEIGHT
  ADI X, 1
  GOTO @divide
@divided:
  LOAD Y, menu_length
  POINT @item
  JLR X, Y
@none:
  LDI X, NOTHING
  RTS
@item:
  PSH X
  CALL menu_item_text
  LDR Y, X
  POP X
  IFNZ Y, @none
  RTS

; Item X will be the inverted one
menu_select:
  LOAD Y, menu_item
  POINT @same
  JER X, Y
  STORE menu_item, X
  PSH X
  PSH Y
  CALL pointer_hide
  POP X
  CALL @invert
  POP X
  CALL @invert
  GOTO pointer_show
@invert:
  IFEQ X, NOTHING, @same
  CALL menu_item_box
  GOTO draw_invert
@same:
  RTS

; Lets the user choose from the menus, menu X is the first that is opened.
; menu_held is 1 if the button is down. X = EVENT_MENU, Y = menu and Z = item,
; or X = 0.
menu_run:
  CALL menu_show
  PUT menu_last_col, NOTHING
  LOAD X, menu_held
  IFNZ X, @loop
  LOAD X, mouse_col ; Opened by a key: the pointer only counts when it moves
  STORE menu_last_col, X
  LOAD X, mouse_row
  STORE menu_last_row, X
@loop:
  LOAD X, KEY_DATA
  IFNZ X, @key
  LOAD X, click_new
  IFNZ X, @press
  LOAD X, mouse_buttons ; Before the position, so the last one is not lost
  LDI Y, BUTTON_LEFT
  AND X, Y
  STORE menu_button, X
  LOAD X, mouse_col
  LOAD Y, menu_last_col
  EOR Y, X
  STORE menu_last_col, X
  LOAD X, mouse_row
  LOAD Z, menu_last_row
  EOR Z, X
  STORE menu_last_row, X
  IOR Y, Z
  IFNZ Y, @moved
@checked:
  LOAD X, menu_held
  IFEQ X, 0, @loop
  LOAD X, menu_button
  IFNZ X, @loop

  ; The button was released
  STORE menu_held, X
  LOAD X, menu_item
  IFEQ X, NOTHING, @no_item
  GOTO @choose
@no_item:
  LOAD X, mouse_row
  IFLT X, MENU_HEIGHT, @loop
  GOTO @cancel

@moved:
  LOAD X, mouse_row
  IFLT X, MENU_HEIGHT, @bar
  CALL menu_item_at
  CALL menu_select
  GOTO @checked
@bar:
  LDI X, NOTHING
  CALL menu_select
  CALL menu_at
  IFEQ X, NOTHING, @checked
  LOAD Y, menu_open
  POINT @checked
  JER X, Y
  CALL menu_change
  GOTO @checked

@press:
  PUT click_new, 0
  PUT menu_held, 1
  LOAD X, click_row
  IFLT X, MENU_HEIGHT, @press_bar
  LOAD X, menu_item
  IFEQ X, NOTHING, @cancel
  GOTO @loop
@press_bar: ; The title of the open menu closes it
  CALL menu_at
  LOAD Y, menu_open
  POINT @cancel
  JER X, Y
  GOTO @loop

@choose:
  CALL menu_hide
  LDI X, EVENT_MENU
  LOAD Y, menu_open
  LOAD Z, menu_item
  RTS
@cancel:
  CALL menu_hide
  LDI X, 0
  RTS

@key:
  IFEQ X, KEY_ESCAPE, @cancel
  IFEQ X, KEY_F10, @cancel
  IFEQ X, KEY_ENTER, @enter
  IFEQ X, KEY_DOWN, @down
  IFEQ X, KEY_UP, @up
  IFEQ X, KEY_RIGHT, @right
  IFEQ X, KEY_LEFT, @left
  GOTO @loop
@enter:
  LOAD X, menu_item
  IFEQ X, NOTHING, @loop
  GOTO @choose

@down:
  LOAD X, menu_item
@down_next:
  ADI X, 1
  LOAD Y, menu_length
  POINT @down_ok
  JLR X, Y
  LDI X, 0
@down_ok:
  PSH X
  CALL menu_item_text
  LDR Y, X
  POP X
  IFNZ Y, @down_next
  CALL menu_select
  GOTO @loop

@up:
  LOAD X, menu_item
  IFEQ X, NOTHING, @up_last
@up_next:
  IFNZ X, @up_ok
@up_last:
  LOAD X, menu_length
@up_ok:
  SUI X, 1
  PSH X
  CALL menu_item_text
  LDR Y, X
  POP X
  IFNZ Y, @up_next
  CALL menu_select
  GOTO @loop

@right:
  LOAD X, menu_open
  ADI X, 1
  PSH X
  CALL menu_seek
  LDR Y, X
  POP X
  IFNZ Y, @change
  LDI X, 0
@change:
  CALL menu_change
  LDI X, 0
  CALL menu_select
  GOTO @loop
@left:
  LOAD X, menu_open
  IFNZ X, @not_first
  ; The last one
@count:
  ADI X, 1
  PSH X
  CALL menu_seek
  LDR Y, X
  POP X
  IFNZ Y, @count
@not_first:
  SUI X, 1
  GOTO @change

menu_change:
  PSH X
  CALL menu_hide
  POP X
  GOTO menu_show
