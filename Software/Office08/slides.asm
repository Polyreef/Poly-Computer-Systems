; Slides - Presentations of Office08
;
; A slide is 256 bytes of the document memory (store.asm):
;
;   0        Layout
;   1        Effect when it appears
;   2        Title, FIELD bytes with the 0 at the end
;   32       6 lines, FIELD bytes each
;   212      Name of the picture, it is in the folder of the document

.INC "office.asm"

DOCUMENT_TYPE   = TYPE_SLIDES
DOCUMENT_TYPE_2 = TYPE_SLIDES

FILE_VERSION = 1
MAX_SLIDES   = 200

SLIDE_LAYOUT  = 0
SLIDE_EFFECT  = 1
SLIDE_TITLE   = 2
SLIDE_PICTURE = 212
FIELD         = 30
FIELDS        = 7

LAYOUT_TITLE   = 0
LAYOUT_LIST    = 1
LAYOUT_TEXT    = 2
LAYOUT_PICTURE = 3

EFFECT_NONE    = 0
EFFECT_WIPE    = 1
EFFECT_CURTAIN = 2
EFFECT_ZOOM    = 3

LINE_HEIGHT = 18
CANVAS      = 162 ; Rows of a slide in the window
PICTURE_TOP = 28
SHOW_TOP    = 11  ; The slide is lower on the full screen
STATUS_TOP  = 165

move_from = words
move_to   = words + 2
move_size = words + 4

line_text  = bytes      ; The field that is drawn
input_name = bytes + 32 ; Picture

  APP 0, TYPE_SLIDES
  .DEF $FF, $FF, $FF
  .DEF $80, $00, $01
  .DEF $FF, $FF, $FF
  .DEF $40, $00, $02
  .DEF $4F, $FE, $02
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $49, $FF, $02
  .DEF $40, $00, $02
  .DEF $49, $FC, $02
  .DEF $40, $00, $02
  .DEF $49, $FF, $82
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $7F, $FF, $FE
  .DEF $00, $30, $00
  .DEF $00, $78, $00
  .DEF $00, $CC, $00
  .DEF $01, $86, $00
  .DEF $03, $03, $00
  APP_BEGIN

  CALL store_start
  IFEQ X, 0, @start
  TEXT text_no_space
  LDI X, 0
  INT ASK
  RTS
@start:
  LDI X, 0
  STORE showing, X
  STORE printing, X
  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

menu: ; Y = menu, Z = item
  IFEQ Y, 1, slide_menu
  IFEQ Y, 2, layout_menu
  IFEQ Y, 3, show_menu
  IFEQ Z, 5, print
  GOTO file_menu

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  IFLT Y, ' ', @special
  IFLT Y, KEY_DELETE, @letter
@special:
  LOAD Z, cur_at
  IFEQ Y, KEY_ENTER, @down
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end_key
  IFEQ Y, KEY_BACKSPACE, @backspace
  IFEQ Y, KEY_DELETE, @delete
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  IFEQ Y, KEY_F1 + 4, show_start
  GOTO loop
@page_up:
  LOAD X, cur_slide
  IFEQ X, 0, loop
  SUI X, 1
  GOTO go_to_slide
@page_down:
  LOAD X, cur_slide
  LOAD Y, slides
  ADI X, 1
  IFLESS X, Y, go_to_slide
  GOTO loop
@up:
  LOAD X, cur_field
  IFEQ X, 0, loop
  SUI X, 1
  GOTO go_to_field
@down:
  CALL field_count
  LOAD X, cur_field
  ADI X, 1
  IFLESS X, Y, go_to_field
  GOTO loop
@left:
  IFEQ Z, 0, loop
  SUI Z, 1
  GOTO @store
@right:
  CALL length
  LOAD X, cur_at
  IFSAME X, Z, loop
  LDR Z, X
  ADI Z, 1
  GOTO @store
@home:
  LDI Z, 0
  GOTO @store
@end_key:
  CALL length
@store:
  STORE cur_at, Z
  GOTO draw_and_loop

@letter:
  STORE letter, Y
  CALL length
  IFEQ Z, FIELD - 1, loop
  LOAD Y, cur_at
  LOAD X, letter
@insert: ; Everything moves after it
  GET Z, line_text, Y
  SET line_text, Y, X
  LDR X, Z
  ADI Y, 1
  IFNZ X, @insert
  SET line_text, Y, X
  CALL measure ; It must fit on the slide
  LOAD X, type_col
  IFLT X, LINE_BYTES - 1, @fits
  GOTO loop
@fits:
  INC cur_at
  GOTO @changed
@backspace:
  IFEQ Z, 0, loop
  SUI Z, 1
  STORE cur_at, Z
@delete:
  CALL length
  LOAD Y, cur_at
  IFSAME Y, Z, loop
@remove:
  LDR Z, Y
  ADI Z, 1
  GET X, line_text, Z
  SET line_text, Y, X
  LDR Y, Z
  IFNZ X, @remove
@changed:
  PUT modified, 1
  CALL store_text
  LOAD X, KEY_STATUS ; The next one is drawn with it
  IFNZ X, loop

draw_and_loop: ; Only the line with the cursor
  INT DRAW_BEGIN
  LOAD X, cur_field
  CALL draw_field
  INT DRAW_END
  GOTO loop

go_to_field: ; X = field
  PSH X
  LOAD X, cur_field
  STORE old_field, X
  POP X
  STORE cur_field, X
  CALL length
  LOAD Y, cur_at
  IFLESS Y, Z, @fits
  STORE cur_at, Z
@fits:
  INT DRAW_BEGIN
  LOAD X, old_field
  CALL draw_field
  LOAD X, cur_field
  CALL draw_field
  INT DRAW_END
  GOTO loop

go_to_slide: ; X = slide
  STORE cur_slide, X
; The slide is another one or it changed
slide_changed:
  LDI X, 0
  STORE cur_field, X
  STORE cur_at, X
  INT DRAW_BEGIN
  CALL draw_canvas
  INT DRAW_END
  GOTO loop

; The mouse: Y = column, Z = row
click:
  STORE click_col, Y
  STORE click_row, Z
  CALL field_count
  STORE fields_here, Y
  LDI X, 0
@field:
  STORE new_field, X
  CALL field_row
  LOAD X, click_row
  IFLESS X, Y, @next
  SUB X, Y
  IFLT X, LINE_HEIGHT + 3, @found
@next:
  LOAD X, new_field
  ADI X, 1
  LOAD Y, fields_here
  IFLESS X, Y, @field
  GOTO loop
@found:
  LOAD X, new_field
  CALL load_field
  CALL place_text
  LDI Z, 0
@letter:
  STORE new_at, Z
  GET X, line_text, Z
  IFEQ X, 0, @here
  CALL type_width
  CALL type_move
  LOAD X, click_col
  SUI X, 1
  LOAD Y, type_col
  IFLESS X, Y, @here
  LOAD Z, new_at
  ADI Z, 1
  GOTO @letter
@here:
  LOAD X, new_field
  LOAD Y, cur_field
  EOR Y, X
  IFEQ Y, 0, @same
  LOAD Y, new_at
  STORE cur_at, Y
  GOTO go_to_field
@same:
  COPY cur_at, new_at
  GOTO draw_and_loop

;----------------------------------- Slides -----------------------------------

slide_menu:
  LOAD X, cur_slide
  IFEQ Z, 0, @new
  IFEQ Z, 1, @copy
  IFEQ Z, 2, @delete
  IFEQ Z, 4, @up
  LOAD Y, slides ; Down: the next one goes up
  ADI X, 1
  IFLESS X, Y, @exchange
  GOTO loop
@up:
  IFEQ X, 0, loop
  CALL @swap
  LOAD X, cur_slide
  SUI X, 1
  GOTO @moved
@exchange:
  CALL @swap
  LOAD X, cur_slide
  ADI X, 1
@moved:
  STORE modified, S ; Not 0
  GOTO go_to_slide

@swap: ; Slides X - 1 and X
  STORE swapped, X
  LDI Z, 0
@byte:
  LOAD Y, swapped
  CALL store_read
  STORE letter, X
  SUI Y, 1
  CALL store_read
  PSH X
  LOAD X, letter
  CALL store_write
  POP X
  ADI Y, 1
  CALL store_write
  ADI Z, 1
  IFNZ Z, @byte
  RTS

@new:
  CALL make_space
  IFEQ X, 0, loop
  LOAD Y, cur_slide
  ADI Y, 1
  CALL empty_slide
  GOTO @go_there
@copy:
  CALL make_space
  IFEQ X, 0, loop
  LOAD Y, cur_slide
  STORE move_from, Y
  ADI Y, 1
  STORE move_to, Y
  PUT2 move_size, 256
  LDI X, 0
  STORE move_from + 1, X
  STORE move_to + 1, X
  CALL store_move
@go_there:
  LOAD X, cur_slide
  ADI X, 1
  GOTO @moved

@delete:
  LOAD Y, slides
  IFEQ Y, 1, @only
  STORE move_to, X
  ADI X, 1
  STORE move_from, X
  SUB Y, X
  STORE move_size, Y
  LDI X, 0
  STORE move_from + 1, X
  STORE move_to + 1, X
  STORE move_size + 1, X
  IFEQ Y, 0, @last
  CALL store_move
@last:
  DEC slides
  LOAD Y, cur_slide
  IFLESS Y, X, @same
  SUI X, 1
  GOTO @moved
@same:
  LDR X, Y
  GOTO @moved
@only:
  LDI Y, 0
  CALL empty_slide
  LDI X, 0
  GOTO @moved

; Moves the slides after the current one, X is 0 if there are too many
make_space:
  LOAD X, slides
  IFLT X, MAX_SLIDES, @fits
  TEXT text_many
  LDI X, 0
  INT ASK
  LDI X, 0
  RTS
@fits:
  LOAD Y, cur_slide
  ADI Y, 1
  STORE move_from, Y
  SUB X, Y
  STORE move_size, X
  ADI Y, 1
  STORE move_to, Y
  LDI Y, 0
  STORE move_from + 1, Y
  STORE move_to + 1, Y
  STORE move_size + 1, Y
  IFEQ X, 0, @end
  CALL store_move
@end:
  INC slides
  RTS

; Slide Y is an empty list
empty_slide:
  LDI Z, 0
@next:
  LDI X, 0
  CALL store_write
  ADI Z, 1
  IFNZ Z, @next
  LDI X, LAYOUT_LIST
  GOTO store_write

layout_menu: ; Z = layout
  IFEQ Z, LAYOUT_PICTURE, @picture
@store:
  LOAD Y, cur_slide
  LDR X, Z
  LDI Z, SLIDE_LAYOUT
  CALL store_write
  STORE modified, S ; Not 0
  GOTO slide_changed
@picture:
  PUT pick_type + 5, TYPE_PICTURE
  PUT pick_type_2 + 5, TYPE_PICTURE
  LDI X, 0
  CALL pick
  PSH X
  PUT pick_type + 5, DOCUMENT_TYPE
  PUT pick_type_2 + 5, DOCUMENT_TYPE_2
  CALL pick_restore
  POP X
  IFEQ X, 0, loop
  TEXT input_text
  CALL picture_open
  IFEQ X, 0, @found
  TEXT text_folder
  LDI X, 0
  INT ASK
  GOTO loop
@found:
  INT FILE_CLOSE
  LDI Z, 0
@name:
  GET X, input_text, Z
  PSH Z
  LOAD Y, cur_slide
  ADI Z, SLIDE_PICTURE
  CALL store_write
  POP Z
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  LDI Z, LAYOUT_PICTURE
  GOTO @store

;----------------------------------- Fields -----------------------------------

; Y = number of lines on the current slide with its title
field_count:
  LOAD Y, cur_slide
  LDI Z, SLIDE_LAYOUT
  CALL store_read
  GET Y, layout_fields, X
  RTS

layout_fields: .DEF 3, FIELDS, FIELDS, 1

; Y:Z = place of field X in the memory
field_at:
  LDI Z, SLIDE_TITLE
@next:
  IFEQ X, 0, @end
  ADI Z, FIELD
  SUI X, 1
  GOTO @next
@end:
  LOAD Y, cur_slide
  RTS

; text = field X
load_field:
  STORE field, X
  CALL field_at
  LDI X, 0
@next:
  STORE part, X
  CALL store_next
  PSH Y
  LOAD Y, part
  SET line_text, Y, X
  POP Y
  LOAD X, part
  ADI X, 1
  IFLT X, FIELD, @next
  RTS

; The field with the cursor = text
store_text:
  LOAD X, cur_field
  CALL field_at
  LDI X, 0
@next:
  STORE part, X
  GET X, line_text, X
  CALL store_put
  LOAD X, part
  ADI X, 1
  IFLT X, FIELD, @next
  RTS

; Z = length of the field with the cursor, it is also in text
length:
  LOAD X, cur_field
  CALL load_field
  LDI Z, 0
@next:
  GET X, line_text, Z
  IFEQ X, 0, @end
  ADI Z, 1
  GOTO @next
@end:
  RTS

; Y = first row of field X
field_row:
  STORE field, X
  LOAD Y, cur_slide
  LDI Z, SLIDE_LAYOUT
  CALL store_read
  STORE layout, X
  LOAD Y, field
  IFEQ X, LAYOUT_TITLE, @title
  LDI X, 5
  IFEQ Y, 0, @end
  LDI X, 11
@next: ; 21 rows for each
  ADI X, 21
  SUI Y, 1
  IFNZ Y, @next
@end:
  LDR Y, X
  RTS
@title:
  GET X, title_rows, Y
  GOTO @end

title_rows: .DEF 48, 84, 106

; type_col and type_bit = the end of text if it starts at the left side
measure:
  CALL text_style
  CALL @left
  LDI Z, 0
@next:
  GET X, line_text, Z
  IFEQ X, 0, @end
  PSH Z
  CALL type_width
  CALL type_move
  POP Z
  ADI Z, 1
  GOTO @next
@left:
  LDI X, 0
  STORE type_bit, X
  STORE type_col, X
  LOAD X, layout ; A list is after its points
  IFEQ X, LAYOUT_LIST, @list
@end:
  RTS
@list:
  LOAD X, field
  IFEQ X, 0, @end
  PUT type_col, 3
  RTS

text_style:
  LDI X, LARGE
  LOAD Y, field
  IFNZ Y, @store
  LDI X, LARGE + BOLD
@store:
  STORE type_style, X
  RTS

; type_col and type_bit = where text starts, field and layout are known
place_text:
  CALL measure
  LOAD X, layout
  IFEQ X, LAYOUT_TITLE, @centre
  IFEQ X, LAYOUT_PICTURE, @centre
  LDI X, 0
  STORE type_bit, X
  STORE type_col, X
  LOAD X, layout
  IFEQ X, LAYOUT_LIST, @list
  RTS
@list:
  LOAD X, field
  IFEQ X, 0, @end
  PUT type_col, 3
@end:
  RTS
@centre: ; 152 - half of the width
  LOAD X, type_col
  SHL X
  SHL X
  LOAD Y, type_bit
  SHR Y
  ADD X, Y
  LDI Y, LINE_BYTES * 4
  SUB Y, X
  LDI X, 0
  STORE type_col, X
  STORE type_bit, X
  LDR X, Y
  GOTO type_move

;----------------------------------- Drawing ----------------------------------

; Draws the current slide in the window, the system also calls it
draw_canvas:
  BOX 1, 0, LINE_BYTES, CANVAS
  CALL paper
  INT DRAW_FILL
  CALL draw_slide
  BOX 1, CANVAS, LINE_BYTES, 1
  LDI X, FILL_BLACK
  INT DRAW_FILL

  CALL type_clear ; What it is
  PUT type_style, 0
  TEXT text_slide
  CALL type_text
  LOAD X, cur_slide
  ADI X, 1
  CALL type_number
  TEXT text_of
  CALL type_text
  LOAD X, slides
  CALL type_number
  PUT type_col, 14
  PUT type_bit, 0
  LOAD X, layout
  SHL X
  GET Y, layout_names, X
  ADI X, 1
  GET Z, layout_names, X
  CALL type_text
  PUT type_col, 22
  PUT type_bit, 0
  LOAD Y, cur_slide
  LDI Z, SLIDE_EFFECT
  CALL store_read
  SHL X
  GET Y, effect_names, X
  ADI X, 1
  GET Z, effect_names, X
  CALL type_text
  LDI X, FONT_ROWS
  LDI Y, STATUS_TOP
  GOTO type_show

; X = colour of the slides
paper:
  LDI X, FILL_WHITE
  LOAD Y, dark
  IFEQ Y, 0, @end
  LDI X, FILL_BLACK
@end:
  RTS

; Draws the lines and the picture of the slide
draw_slide:
  CALL field_count
  LDI X, 0
@next:
  PSH X
  PSH Y
  CALL draw_field
  POP Y
  POP X
  ADI X, 1
  IFLESS X, Y, @next
  LOAD X, layout
  IFEQ X, LAYOUT_PICTURE, @picture
  RTS
@picture:
  CALL picture_name
  LOAD X, showing
  IFNZ X, @full
  PUT picture_end, CANVAS
  LDI X, PICTURE_TOP
  GOTO @show
@full:
  PUT picture_end, 200
  LDI X, PICTURE_TOP + SHOW_TOP
@show:
  CALL picture_show
  IFNZ X, @missing
  INT FILE_CLOSE
  RTS
@missing:
  LOAD X, showing
  IFNZ X, @end
  CALL type_clear
  PUT type_style, 0
  PUT type_col, 13
  TEXT text_missing
  CALL type_text
  CALL invert_dark
  LDI X, FONT_ROWS
  LDI Y, 80
  GOTO type_show
@end:
  RTS

; Y:Z = name of the picture of the slide
picture_name:
  LOAD Y, cur_slide
  LDI Z, SLIDE_PICTURE
  LDI X, 0
@next:
  STORE part, X
  CALL store_next
  PSH Y
  LOAD Y, part
  SET input_name, Y, X
  POP Y
  LOAD X, part
  ADI X, 1
  IFLT X, NAME_BYTES, @next
  TEXT input_name
  RTS

; Draws field X
draw_field:
  CALL render_field
  CALL invert_dark
  LOAD X, field
  CALL field_row
  LOAD X, showing
  IFEQ X, 0, @show
  ADI Y, SHOW_TOP
@show:
  LDI X, LINE_HEIGHT
  GOTO type_show

invert_dark:
  LOAD X, dark
  IFNZ X, @dark
  RTS
@dark:
  LDI X, 0
  STORE type_col, X
  STORE type_bit, X
  PUT type_height, LINE_HEIGHT
  LDI Y, LINE_BYTES
  LDI Z, 0
  GOTO type_invert

; Draws field X in line_bits
render_field:
  CALL load_field
  CALL type_clear
  LOAD X, field
  CALL field_row ; -> layout
  LOAD X, line_text
  IFEQ X, 0, @empty
  CALL place_text
  LOAD X, layout
  IFEQ X, LAYOUT_LIST, @point
@text:
  TEXT line_text
  CALL type_text
  GOTO @cursor
@point:
  LOAD X, field
  IFEQ X, 0, @text
  PUT type_col, 1
  LDI X, 14
  TEXT point_glyph
  CALL type_blit
  PUT type_col, 3
  GOTO @text
@empty: ; What this is for, in small letters
  LOAD X, showing
  LOAD Y, printing
  IOR X, Y
  IFEQ X, 0, @hint
  RTS
@hint:
  CALL place_text
  PUT type_style, 0
  LOAD X, field
  TEXT text_hint_title
  IFEQ X, 0, @hint_text
  TEXT text_hint_line
@hint_text:
  LOAD X, type_col
  PSH X
  PUT type_bit, 4
  CALL type_text
  POP X
  STORE type_col, X
@cursor:
  LOAD X, showing
  LOAD Y, printing
  IOR X, Y
  IFNZ X, @end
  LOAD X, field
  LOAD Y, cur_field
  IFSAME X, Y, @here
@end:
  RTS
@here:
  CALL place_text
  LDI Z, 0
@next:
  LOAD X, cur_at
  IFSAME X, Z, @draw
  GET X, line_text, Z
  PSH Z
  CALL type_width
  CALL type_move
  POP Z
  ADI Z, 1
  GOTO @next
@draw:
  LOAD X, type_col
  IFLT X, LINE_BYTES, @fits
  RTS
@fits:
  LDI X, LINE_HEIGHT
  TEXT cursor_glyph
  GOTO type_blit

point_glyph:  .DEF 0, 0, 0, 0, 0, 0, $3C, $7E, $7E, $7E, $7E, $3C, 0, 0
cursor_glyph: .DEF $C0, $C0, $C0, $C0, $C0, $C0, $C0, $C0, $C0
              .DEF $C0, $C0, $C0, $C0, $C0, $C0, $C0, $C0, $C0

;------------------------------------ Show ------------------------------------

show_menu:
  IFEQ Z, 0, show_start
  IFEQ Z, 1, show
  IFEQ Z, 8, @dark
  SUI Z, 3 ; EFFECT_...
  LDR X, Z
  LOAD Y, cur_slide
  LDI Z, SLIDE_EFFECT
  CALL store_write
  GOTO @changed
@dark:
  LOAD X, dark
  LDI Y, 1
  EOR X, Y
  STORE dark, X
@changed:
  STORE modified, S ; Not 0
  GOTO slide_changed

show_start:
  PUT cur_slide, 0

; Shows the slides on the whole screen from this one
show:
  PUT showing, 1
  LDI Y, 0
  LDI Z, 0
  INT SET_MENUS
  TEXT window
  INT WINDOW_CLOSE
  INT DRAW_BEGIN ; Without the pointer until the end
@slide:
  CALL show_effect
  CALL draw_slide
@event:
  INT WAIT_EVENT
  IFEQ X, EVENT_DESKTOP, @next
  IFEQ X, EVENT_KEY, @key
  GOTO @event
@key:
  IFEQ Y, KEY_ESCAPE, @end
  IFEQ Y, KEY_LEFT, @previous
  IFEQ Y, KEY_UP, @previous
  IFEQ Y, KEY_BACKSPACE, @previous
  IFEQ Y, KEY_PAGE_UP, @previous
  IFEQ Y, KEY_HOME, @first
  IFEQ Y, KEY_RIGHT, @next
  IFEQ Y, KEY_DOWN, @next
  IFEQ Y, KEY_ENTER, @next
  IFEQ Y, KEY_PAGE_DOWN, @next
  IFEQ Y, ' ', @next
  GOTO @event
@first:
  LDI X, 0
  GOTO @go
@previous:
  LOAD X, cur_slide
  IFEQ X, 0, @event
  SUI X, 1
  GOTO @go
@next:
  LOAD X, cur_slide
  LOAD Y, slides
  ADI X, 1
  IFLESS X, Y, @go
@end:
  LDI X, 0
  STORE showing, X
  STORE cur_field, X
  STORE cur_at, X
  INT DRAW_END
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN
  GOTO loop
@go:
  STORE cur_slide, X
  GOTO @slide

; Covers the old slide
show_effect:
  LOAD Y, cur_slide
  LDI Z, SLIDE_EFFECT
  CALL store_read
  IFEQ X, EFFECT_WIPE, @wipe
  IFEQ X, EFFECT_CURTAIN, @curtain
  IFEQ X, EFFECT_ZOOM, @zoom
  BOX 0, 0, 40, 200
  GOTO @fill
@wipe:
  LDI Z, 0
@column:
  PSH Z
  STORE box_col, Z
  PUT box_row, 0
  PUT box_w, 1
  PUT box_h, 200
  CALL @fill_wait
  POP Z
  ADI Z, 1
  IFLT Z, 40, @column
  RTS
@curtain:
  LDI Z, 0
@row:
  PSH Z
  STORE box_row, Z
  PUT box_col, 0
  PUT box_w, 40
  PUT box_h, 8
  CALL @fill_wait
  POP Z
  ADI Z, 8
  IFLT Z, 200, @row
  RTS
@zoom: ; From the edges to the middle: 20 rings of 1 column and 5 rows
  LDI Z, 0
  LDI Y, 0
@ring:
  PSH Z
  PSH Y
  CALL @wide
  LDI X, 195
  SUB X, Y
  LDR Y, X
  CALL @wide
  POP Y
  POP Z
  PSH Z
  PSH Y
  CALL @high
  LDI X, 39
  SUB X, Z
  LDR Z, X
  CALL @high
  CALL @wait
  POP Y
  POP Z
  ADI Y, 5
  ADI Z, 1
  IFLT Z, 20, @ring
  RTS
@wide: ; The whole row Y
  STORE box_row, Y
  PUT box_col, 0
  PUT box_w, 40
  PUT box_h, 5
  GOTO @fill_keep
@high: ; The whole column Z
  STORE box_col, Z
  PUT box_row, 0
  PUT box_w, 1
  PUT box_h, 200
@fill_keep:
  PSH Y
  PSH Z
  CALL @fill
  POP Z
  POP Y
  RTS
@fill_wait:
  CALL @fill
@wait: ; Until the next frame
  LOAD X, ticks
@same:
  LOAD Y, ticks
  EOR Y, X
  IFEQ Y, 0, @same
  RTS
@fill:
  CALL paper
  INT DRAW_FILL
  RTS

;------------------------------------ Print -----------------------------------

PRINT_MIDDLE = 540 ; Row of the printer where the second slide starts

print: ; Two slides on a page
  PUT printing, 1
  LOAD X, cur_slide
  PSH X
  CALL print_start
  LDI X, 0
@slide:
  STORE cur_slide, X
  CALL field_count
  LDI X, 0
@field:
  PSH X
  PSH Y
  CALL render_field
  LDI X, LINE_HEIGHT
  CALL print_line
  LDI X, 3
  CALL print_feed
  POP Y
  POP X
  ADI X, 1
  IFLESS X, Y, @field
  LOAD X, layout
  IFEQ X, LAYOUT_PICTURE, @picture
  GOTO @printed
@picture:
  CALL picture_name
  CALL picture_print
  IFNZ X, @printed
  INT FILE_CLOSE
@printed:
  LOAD X, cur_slide
  LOAD Y, slides
  ADI X, 1
  IFLESS X, Y, @more
  POP X
  STORE cur_slide, X
  PUT printing, 0
  CALL print_end
  GOTO loop
@more:
  PSH X
  LDI Y, 1
  AND X, Y
  IFNZ X, @middle
  CALL print_end_page
  LDI X, 2
  CALL print_command
  CALL print_new_page
  POP X
  GOTO @slide
@middle:
  CALL print_wait
  LOAD Y, PRINT_LINE_H
  LOAD Z, PRINT_LINE_L
  IFLT Y, PRINT_MIDDLE >> 8, @feed
  IFLT Z, PRINT_MIDDLE & $FF, @feed
  CALL type_clear ; A line between them
  LDI Z, 0
  LDI X, $FF
@line:
  SET line_bits, Z, X
  ADI Z, 1
  IFLT Z, LINE_BYTES, @line
  LDI X, 1
  CALL print_line
  LDI X, 12
  CALL print_feed
  POP X
  GOTO @slide
@feed:
  PUT PRINT_FEED, 1
  GOTO @middle

;------------------------------------ Files -----------------------------------

new_file: ; One slide for the title
  LDI X, 0
  STORE dark, X
  STORE cur_slide, X
  STORE cur_field, X
  STORE cur_at, X
  PUT slides, 1
  LDI Y, 0
  CALL empty_slide
  LDI X, LAYOUT_TITLE
  GOTO store_write

; A presentation is: version, number of slides, 1 if it is dark, the slides
load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_SLIDES, @known
@wrong:
  PUT2 message, text_wrong
  RTS
@known:
  CALL read_start
  CALL read_byte
  IFEQ X, FILE_VERSION, @version
  GOTO @wrong
@version:
  CALL read_byte
  IFEQ X, 0, @wrong
  IFLT X, MAX_SLIDES + 1, @count
  GOTO @wrong
@count:
  STORE slides, X
  CALL read_byte
  STORE dark, X
  LDI Y, 0
@slide:
  LDI Z, 0
@byte:
  PSH Y
  PSH Z
  CALL read_byte
  STORE part, Y ; Not 0 after the end of the file
  POP Z
  POP Y
  CALL store_write
  ADI Z, 1
  IFNZ Z, @byte
  LOAD X, part
  IFNZ X, @end
  LDI Z, SLIDE_LAYOUT
  CALL @check
  LDI Z, SLIDE_EFFECT
  CALL @check
  LDI X, 0 ; Every text has an end
  LDI Z, SLIDE_TITLE + FIELD - 1
@field:
  CALL store_write
  ADI Z, FIELD
  IFLT Z, SLIDE_PICTURE, @field
  LDI Z, SLIDE_PICTURE + NAME_BYTES - 1
  CALL store_write
  ADI Y, 1
  LOAD X, slides
  IFLESS Y, X, @slide
@end:
  LOAD X, file_error
  IFNZ X, set_message
  LOAD X, part
  IFNZ X, @wrong
  RTS
@check: ; It must be 0 - 3
  CALL store_read
  LDI M, 3
  AND X, M
  GOTO store_write

write_data:
  CALL write_start
  LDI X, FILE_VERSION
  CALL write_byte
  LOAD X, slides
  CALL write_byte
  LOAD X, dark
  CALL write_byte
  LDI Y, 0
@slide:
  LDI Z, 0
@byte:
  PSH Y
  CALL store_read
  CALL write_byte
  POP Y
  ADI Z, 1
  IFNZ Z, @byte
  ADI Y, 1
  LOAD X, slides
  IFLESS Y, X, @slide
  GOTO write_end

.INC "store.asm"
.INC "type.asm"
.INC "picture.asm"
.INC "print.asm"
.INC "../Apps/filemenu.asm"
.INC "../Apps/filedata.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Print", 0, "-", 0, "Quit", 0, 0
  .DEF "Slide", 0, "New slide", 0, "Copy slide", 0, "Delete slide", 0, "-", 0
  .DEF "Move up", 0, "Move down", 0, 0
  .DEF "Layout", 0, "Title", 0, "List", 0, "Text", 0, "Picture...", 0, 0
  .DEF "Show", 0, "From start", 0, "From here", 0, "-", 0, "No effect", 0
  .DEF "Wipe", 0, "Curtain", 0, "Zoom", 0, "-", 0, "Dark/light", 0, 0
  .DEF 0

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw_canvas, 0

layout_names:
  WORD name_title
  WORD name_list
  WORD name_text
  WORD name_picture
effect_names:
  WORD name_none
  WORD name_wipe
  WORD name_curtain
  WORD name_zoom

name_title:   .DEF "Title", 0
name_list:    .DEF "List", 0
name_text:    .DEF "Text", 0
name_picture: .DEF "Picture", 0
name_none:    .DEF "No effect", 0
name_wipe:    .DEF "Wipe", 0
name_curtain: .DEF "Curtain", 0
name_zoom:    .DEF "Zoom", 0

text_new:        .DEF "New slides", 0
text_slide:      .DEF "Slide ", 0
text_of:         .DEF " of ", 0
text_hint_title: .DEF "Title", 0
text_hint_line:  .DEF "Text", 0
text_missing:    .DEF "The picture is missing", 0
text_save_as:    .DEF "Save them with this name:", 0
text_discard:    .DEF "The slides are not saved.\nContinue without saving them?", 0
text_wrong:      .DEF "These are not slides.", 0
text_many:       .DEF "There can be 200 slides.", 0
text_folder:     .DEF "The picture has to be in the\nfolder of the slides.", 0
text_no_space:   .DEF "There is no space for the swap\nfile on drive C.", 0
name_temporary:  .DEF "Slides new file", 0

;---------------------------------- Variables ---------------------------------

slides:      .RES 1
dark:        .RES 1
cur_slide:   .RES 1
cur_field:   .RES 1
cur_at:      .RES 1 ; Place of the cursor in the field
old_field:   .RES 1
new_field:   .RES 1
new_at:      .RES 1
fields_here: .RES 1
field:       .RES 1 ; The one in text
layout:      .RES 1 ; Of the current slide
showing:     .RES 1 ; 1 on the whole screen
printing:    .RES 1
part:        .RES 1
letter:      .RES 1
swapped:     .RES 1
click_col:   .RES 1
click_row:   .RES 1

program_end:
  .RES STORE_LIMIT - program_end ; An error here means that it is too long

  .ORG program_end
.INC "store_start.asm"
