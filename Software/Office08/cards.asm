; Cards - Database of Office08
;
; A card is a page (256 bytes) of the document memory (store.asm): 8 values,
; VALUE bytes each. order contains the page of every card, then the free pages,
; so sorting and deleting do not move the cards. shown contains the places in
; order that are in the list: all of them, or only those that were found.

.INC "office.asm"

DOCUMENT_TYPE   = TYPE_CARDS
DOCUMENT_TYPE_2 = TYPE_TEXT

FILE_VERSION = 1
MAX_CARDS    = 220
MAX_FIELDS   = 8
FIELD_NAME   = 13 ; Bytes of a name, with the 0
VALUE        = 31 ; Bytes of a value, with the 0
TEXT_MAX     = VALUE - 1

ROW_HEIGHT  = 11
HEADER_TOP  = 1
LIST_TOP    = 13
LIST_ROWS   = 13
LIST_FIELDS = 3  ; Columns of the list
LIST_WIDTH  = 13 ; Bytes for each
STATUS_TOP  = 164

CARD_TOP    = 3
CARD_HEIGHT = 20 ; For each value
CARD_COL    = 12 ; Where the values start

NOTHING = $FF

move_from = words
move_to   = words + 2
move_size = words + 4

edit  = bytes      ; The value that is edited
probe = bytes + 32 ; Another one, for comparing

  APP 0, TYPE_CARDS
  .DEF $07, $FF, $FF
  .DEF $04, $00, $01
  .DEF $04, $00, $01
  .DEF $3F, $FF, $F9
  .DEF $20, $00, $09
  .DEF $20, $00, $09
  .DEF $FF, $FF, $C9
  .DEF $80, $00, $49
  .DEF $BD, $FE, $49
  .DEF $80, $00, $49
  .DEF $FF, $FF, $C9
  .DEF $80, $00, $49
  .DEF $B9, $F0, $49
  .DEF $80, $00, $4F
  .DEF $B9, $FE, $48
  .DEF $80, $00, $48
  .DEF $B9, $E0, $78
  .DEF $80, $00, $40
  .DEF $FF, $FF, $C0
  .DEF $00, $00, $00
  APP_BEGIN

  CALL store_start
  IFEQ X, 0, @start
  TEXT text_no_space
  LDI X, 0
  INT ASK
  RTS
@start:
  PUT exporting, 0
  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

menu: ; Y = menu, Z = item
  IFEQ Y, 1, card_menu
  IFEQ Y, 2, find_menu
  IFEQ Y, 3, field_menu
  IFEQ Z, 5, print
  IFEQ Z, 6, @csv
  GOTO file_menu
@csv:
  LDI X, TYPE_TEXT
  GOTO export

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  IFEQ Y, 'N' - $40, new_card
  IFEQ Y, 'F' - $40, find
  LOAD X, open
  IFNZ X, card_key

  LOAD X, cur ; In the list
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  LOAD Z, shown_count
  IFEQ Z, 0, loop
  SUI Z, 1 ; The last one
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end_key
  IFEQ Y, KEY_ENTER, open_card
  IFEQ Y, KEY_DELETE, delete_card
  GOTO loop
@up:
  IFEQ X, 0, loop
  SUI X, 1
  GOTO select_card
@down:
  IFSAME X, Z, loop
  ADI X, 1
  GOTO select_card
@page_up:
  IFLT X, LIST_ROWS, @home
  SUI X, LIST_ROWS
  GOTO select_card
@page_down:
  SUB Z, X
  IFLT Z, LIST_ROWS, @end_key
  ADI X, LIST_ROWS
  GOTO select_card
@home:
  LDI X, 0
  GOTO select_card
@end_key:
  LOAD X, shown_count
  SUI X, 1
  GOTO select_card
@left:
  LOAD X, cur_field
  IFEQ X, 0, loop
  SUI X, 1
  GOTO select_field
@right:
  LOAD X, cur_field
  LOAD Y, fields
  ADI X, 1
  IFLESS X, Y, select_field
  GOTO loop

select_field: ; X = field, the list scrolls to it
  STORE cur_field, X
  LOAD Y, first_field
  IFLESS X, Y, @first
  SUB X, Y
  IFLT X, LIST_FIELDS, @draw
  LOAD X, cur_field
  SUI X, LIST_FIELDS - 1
@first:
  STORE first_field, X
@draw:
  GOTO draw_and_loop

select_card: ; X = place in the list
  LOAD Y, cur
  STORE old_cur, Y
  STORE cur, X
  LOAD Y, top
  STORE old_top, Y
  CALL show_cur
  LOAD X, top
  LOAD Y, old_top
  EOR X, Y
  IFNZ X, draw_and_loop
  INT DRAW_BEGIN ; Only the two rows
  LOAD X, old_cur
  CALL draw_row
  LOAD X, cur
  CALL draw_row
  CALL draw_status
  INT DRAW_END
  GOTO loop

; Scrolls until cur is visible
show_cur:
  LOAD X, cur
  LOAD Y, top
  IFLESS X, Y, @up
  SUB X, Y
  IFLT X, LIST_ROWS, @end
  LOAD X, cur
  SUI X, LIST_ROWS - 4
  LOAD Y, shown_count ; No empty rows at the end
  SUI Y, LIST_ROWS
  IFLESS X, Y, @store
  LDR X, Y
  GOTO @store
@up:
  IFLT X, 4, @first
  SUI X, 3
  GOTO @store
@first:
  LDI X, 0
@store:
  STORE top, X
@end:
  RTS

open_card:
  PUT open, 1
  PUT cur_field, 0
  CALL field_to_edit
draw_and_loop:
  INT DRAW_BEGIN
  CALL draw
  INT DRAW_END
  GOTO loop

;------------------------------------ Card ------------------------------------

card_key:
  LOAD Z, edit_at
  IFLT Y, ' ', @special
  IFLT Y, KEY_DELETE, @letter
@special:
  IFEQ Y, KEY_ESCAPE, close_card
  IFEQ Y, KEY_ENTER, @down
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end_key
  IFEQ Y, KEY_BACKSPACE, @backspace
  IFEQ Y, KEY_DELETE, @delete
  LOAD X, cur
  IFEQ Y, KEY_PAGE_UP, @previous
  IFEQ Y, KEY_PAGE_DOWN, @next
  GOTO loop
@previous:
  IFEQ X, 0, loop
  SUI X, 1
  GOTO @other_card
@next:
  LOAD Y, shown_count
  ADI X, 1
  IFLESS X, Y, @other_card
  GOTO loop
@other_card:
  STORE cur, X
  CALL field_to_edit
  GOTO draw_and_loop
@up:
  LOAD X, cur_field
  IFEQ X, 0, loop
  SUI X, 1
  GOTO go_to_field
@down:
  LOAD X, cur_field
  LOAD Y, fields
  ADI X, 1
  IFLESS X, Y, go_to_field
  GOTO loop
@left:
  IFEQ Z, 0, loop
  SUI Z, 1
  GOTO @store
@right:
  LOAD X, edit_length
  IFSAME X, Z, loop
  ADI Z, 1
  GOTO @store
@home:
  LDI Z, 0
  GOTO @store
@end_key:
  LOAD Z, edit_length
@store:
  STORE edit_at, Z
  GOTO draw_value_and_loop
@letter:
  LOAD Z, edit_length
  IFEQ Z, TEXT_MAX, loop
  LDR X, Y
  LOAD Y, edit_at
@insert: ; Everything moves after it
  GET Z, edit, Y
  SET edit, Y, X
  LDR X, Z
  ADI Y, 1
  IFNZ X, @insert
  SET edit, Y, X
  INC edit_length
  INC edit_at
  GOTO @changed
@backspace:
  IFEQ Z, 0, loop
  SUI Z, 1
  STORE edit_at, Z
@delete:
  LOAD X, edit_length
  IFSAME X, Z, loop
  SUI X, 1
  STORE edit_length, X
@remove:
  LDR Y, Z
  ADI Z, 1
  GET X, edit, Z
  SET edit, Y, X
  IFNZ X, @remove
@changed:
  PUT modified, 1
  LOAD X, cur
  CALL page_of
  LOAD X, cur_field
  CALL put_value
  LOAD X, KEY_STATUS ; The next one is drawn with it
  IFNZ X, loop

draw_value_and_loop:
  INT DRAW_BEGIN
  LOAD X, cur_field
  CALL draw_card_field
  INT DRAW_END
  GOTO loop

go_to_field: ; X = field
  LOAD Y, cur_field
  STORE cur_field, X
  PSH Y
  CALL field_to_edit
  INT DRAW_BEGIN
  POP X
  CALL draw_card_field
  LOAD X, cur_field
  CALL draw_card_field
  INT DRAW_END
  GOTO loop

close_card:
  PUT open, 0
  CALL show_cur
  LOAD X, cur_field
  GOTO select_field

; edit = the value of the current field, the cursor is at its end
field_to_edit:
  LOAD X, cur
  CALL page_of
  LOAD X, cur_field
  CALL get_value
  LOAD X, edit_length
  STORE edit_at, X
  RTS

; The same after edit was used for other values
edit_again:
  LOAD X, open
  IFEQ X, 0, @end
  LOAD X, edit_at
  PSH X
  CALL field_to_edit
  POP X
  STORE edit_at, X
@end:
  RTS

;------------------------------------ Mouse -----------------------------------

click: ; Y = column, Z = row
  LOAD X, open
  IFNZ X, @card
  LDI X, 0 ; Field of the column
  SUI Y, 1
@field:
  IFLT Y, LIST_WIDTH, @field_found
  SUI Y, LIST_WIDTH
  ADI X, 1
  GOTO @field
@field_found:
  LOAD Y, first_field
  ADD X, Y
  LOAD Y, fields
  IFLT Z, LIST_TOP, @header
  SUI Z, LIST_TOP
  LOAD X, top
@row:
  IFLT Z, ROW_HEIGHT, @row_found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  GOTO @row
@row_found:
  LOAD Y, shown_count
  IFLESS X, Y, @on_card
  GOTO loop
@on_card:
  LOAD Y, cur
  IFSAME X, Y, open_card ; Again
  GOTO select_card
@header:
  IFLESS X, Y, select_field
  GOTO loop

@card:
  LDI X, 0
  IFLT Z, CARD_TOP, loop
  SUI Z, CARD_TOP
@value:
  IFLT Z, CARD_HEIGHT, @value_found
  SUI Z, CARD_HEIGHT
  ADI X, 1
  GOTO @value
@value_found:
  LOAD Y, fields
  IFLESS X, Y, go_to_field
  GOTO loop

;------------------------------------ Cards -----------------------------------

card_menu:
  IFEQ Z, 0, new_card
  IFEQ Z, 4, @switch
  LOAD X, shown_count
  IFEQ X, 0, loop
  IFEQ Z, 1, copy_card
  GOTO delete_card
@switch:
  LOAD X, open
  IFNZ X, close_card
  LOAD X, shown_count
  IFEQ X, 0, loop
  GOTO open_card

new_card:
  CALL add_card
  IFEQ X, 0, loop
  GOTO open_card

copy_card:
  LOAD X, cur
  CALL page_of
  STORE copied_page, Y
  CALL add_card
  IFEQ X, 0, loop
  LDI Z, 0
@next:
  LOAD Y, copied_page
  CALL store_read
  LOAD Y, new_page
  CALL store_write
  ADI Z, 1
  IFNZ Z, @next
  GOTO open_card

; Adds an empty card at the end, cur = its place. X is 0 if there are too many.
add_card:
  LOAD X, cards
  IFLT X, MAX_CARDS, @fits
  TEXT text_many
  LDI X, 0
  INT ASK
  LDI X, 0
  RTS
@fits:
  CALL show_all
  LOAD X, cards
  STORE cur, X
  SET shown, X, X
  GET Y, order, X
  STORE new_page, Y
  ADI X, 1
  STORE cards, X
  STORE shown_count, X
  LDI X, 0
  LDI Z, 0
@clear:
  CALL store_write
  ADI Z, 1
  IFNZ Z, @clear
  PUT modified, 1
  RTS

delete_card:
  TEXT text_delete
  LDI X, 1
  INT ASK
  IFEQ X, 0, loop
  LOAD X, cur
  GET X, shown, X
  GET Y, order, X
  PSH Y
  LOAD Y, cards
  SUI Y, 1
  STORE cards, Y
@next: ; The others move over it, its page is free
  IFSAME X, Y, @last
  LDR Z, X
  ADI Z, 1
  GET Z, order, Z
  SET order, X, Z
  ADI X, 1
  GOTO @next
@last:
  POP Y
  SET order, X, Y
  LDI X, 0
  STORE open, X
  PUT modified, 1
  CALL filter
  GOTO draw_and_loop

; Y = page of the card at place X of the list
page_of:
  GET X, shown, X
  GET Y, order, X
  RTS

; Z = place of value X in the page
value_at:
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SUB Z, X
  RTS

; edit = value X of the card in page Y, and edit_length
get_value:
  CALL value_at
  LDI X, 0
@next:
  STORE edit_length, X
  CALL store_next
  PSH Y
  LOAD Y, edit_length
  SET edit, Y, X
  POP Y
  IFEQ X, 0, @end
  LOAD X, edit_length
  ADI X, 1
  IFLT X, TEXT_MAX + 1, @next
@end:
  RTS

; The same in the other direction
put_value:
  CALL value_at
  LDI X, 0
@next:
  STORE part, X
  GET X, edit, X
  CALL store_put
  IFEQ X, 0, @end
  LOAD X, part
  ADI X, 1
  GOTO @next
@end:
  RTS

;------------------------------------- Find -----------------------------------

find_menu:
  IFEQ Z, 0, find
  CALL show_all
  GOTO draw_and_loop

find:
  LDI Z, 0
@old:
  GET X, needle, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @old
  TEXT text_find
  INT INPUT
  IFEQ X, 0, loop
  LDI Z, 0
@new:
  GET X, input_text, Z
  CALL capital
  SET needle, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @new
  LDI X, 0
  STORE open, X
  STORE cur, X
  CALL filter
  GOTO draw_and_loop

; All cards are in the list, the current one stays the same
show_all:
  LOAD X, cur
  GET X, shown, X
  PSH X
  PUT needle, 0
  CALL filter
  POP X
  LOAD Y, shown_count
  IFLESS X, Y, @store
  LDI X, 0
@store:
  STORE cur, X
  GOTO show_cur

; shown = the cards that contain needle
filter:
  LDI X, 0
  STORE shown_count, X
@card:
  STORE card, X
  LOAD Y, cards
  IFSAME X, Y, @end
  LOAD X, needle
  IFEQ X, 0, @found
  LDI X, 0
@field:
  STORE field, X
  LOAD Y, fields
  IFSAME X, Y, @next
  LOAD X, card
  GET Y, order, X
  LOAD X, field
  CALL get_value
  CALL has_needle
  IFNZ X, @found
  LOAD X, field
  ADI X, 1
  GOTO @field
@found:
  LOAD X, shown_count
  LOAD Y, card
  SET shown, X, Y
  ADI X, 1
  STORE shown_count, X
@next:
  LOAD X, card
  ADI X, 1
  GOTO @card
@end:
  LOAD X, cur ; It must be in the list
  LOAD Y, shown_count
  IFLESS X, Y, @cur_fits
  LDR X, Y
  IFEQ X, 0, @cur_fits
  SUI X, 1
@cur_fits:
  STORE cur, X
  PUT top, 0
  GOTO show_cur

; X is not 0 if edit contains needle
has_needle:
  LDI Y, 0
@from:
  LDI Z, 0
  PSH Y
@letter:
  GET X, needle, Z
  IFEQ X, 0, @yes
  STORE part, X
  GET X, edit, Y
  IFEQ X, 0, @no
  CALL capital
  PSH Y
  LOAD Y, part
  EOR X, Y
  POP Y
  IFNZ X, @different
  ADI Y, 1
  ADI Z, 1
  GOTO @letter
@different:
  POP Y
  ADI Y, 1
  GOTO @from
@yes:
  LDI X, 1
@no:
  POP Y
  RTS

capital:
  IFLT X, 'a', @end
  IFLT X, 'z' + 1, @small
@end:
  RTS
@small:
  SUI X, 'a' - 'A'
  RTS

;------------------------------------- Sort -----------------------------------

; Sorts all cards by the current field. Every card gets to its place between
; those before it, the ones with the same value keep their order.
sort:
  LOAD X, cards
  IFLT X, 2, loop
  LOAD X, cur ; It stays selected
  CALL page_of
  STORE copied_page, Y
  PUT needle, 0
  LDI X, 1
@card:
  STORE card, X
  GET Y, order, X
  LOAD X, cur_field
  CALL get_value
  LDI X, 0
  STORE low, X
  COPY high, card
@half: ; Between low and high
  LOAD X, low
  LOAD Y, high
  IFSAME X, Y, @place
  LSR Y, X ; (Y - X) / 2 + X
  SUB X, Y
  SHR X
  ADD X, Y
  STORE middle, X
  GET Y, order, X
  CALL get_probe
  CALL is_before
  IFNZ X, @before
  LOAD X, middle
  ADI X, 1
  STORE low, X
  GOTO @half
@before:
  COPY high, middle
  GOTO @half
@place:
  LOAD Y, card
  GET Z, order, Y
  STORE new_page, Z
@move:
  LOAD X, low
  IFSAME X, Y, @put
  LDR X, Y
  SUI X, 1
  GET Z, order, X
  SET order, Y, Z
  LDR Y, X
  GOTO @move
@put:
  LOAD Z, new_page
  SET order, Y, Z
  LOAD X, card
  ADI X, 1
  LOAD Y, cards
  IFLESS X, Y, @card
  PUT modified, 1
  CALL filter
  LDI X, 0
  LOAD Y, copied_page
@find:
  GET Z, order, X
  IFSAME Z, Y, @found
  ADI X, 1
  GOTO @find
@found:
  STORE cur, X
  PUT open, 0
  CALL show_cur
  GOTO draw_and_loop

; probe = the current field of the card in page Y
get_probe:
  LOAD X, cur_field
  CALL value_at
  LDI X, 0
@next:
  STORE part, X
  CALL store_next
  PSH Y
  LOAD Y, part
  SET probe, Y, X
  POP Y
  IFEQ X, 0, @end
  LOAD X, part
  ADI X, 1
  IFLT X, VALUE, @next
@end:
  RTS

; X is not 0 if edit is before probe. Empty ones are at the end, and 9 is before
; 10.
is_before:
  LOAD X, edit
  IFEQ X, 0, @no
  LOAD X, probe
  IFEQ X, 0, @yes
  LDI Z, 0
@digits: ; Which number is longer?
  GET X, probe, Z
  CALL is_digit
  STORE part, X
  GET X, edit, Z
  CALL is_digit
  LOAD Y, part
  EOR Y, X
  IFNZ Y, @lengths
  ADI Z, 1
  IFNZ X, @digits
  GOTO @letters
@lengths:
  IFEQ Z, 0, @letters ; One of them is not a number
  IFNZ X, @no ; edit is longer
  GOTO @yes
@letters:
  LDI Z, 0
@letter:
  GET X, probe, Z
  CALL capital
  STORE part, X
  GET X, edit, Z
  CALL capital
  LOAD Y, part
  IFLESS X, Y, @yes
  IFLESS Y, X, @no
  ADI Z, 1
  IFNZ X, @letter
@no:
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS

is_digit: ; X = 1 if it is a digit
  IFLT X, '0', @no
  IFLT X, '9' + 1, @yes
@no:
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS

;------------------------------------ Fields ----------------------------------

field_menu:
  IFEQ Z, 0, sort
  IFEQ Z, 2, @add
  IFEQ Z, 3, @rename
  LOAD X, fields
  IFEQ X, 1, loop ; The last one stays
  TEXT text_delete_field
  LDI X, 1
  INT ASK
  IFEQ X, 0, loop
  LOAD X, cur_field
@next:
  STORE field, X
  LOAD Y, fields
  SUI Y, 1
  IFSAME X, Y, @last
  ADI X, 1
  CALL name_to_probe
  LOAD X, field
  CALL probe_to_name
  LDI X, 0
@card: ; The next value moves here
  STORE card, X
  LOAD Y, cards
  IFSAME X, Y, @cards_end
  GET Y, order, X
  LOAD X, field
  ADI X, 1
  PSH Y
  CALL get_value
  POP Y
  LOAD X, field
  CALL put_value
  LOAD X, card
  ADI X, 1
  GOTO @card
@cards_end:
  LOAD X, field
  ADI X, 1
  GOTO @next
@last:
  STORE fields, Y
  CALL clear_field ; It can be added again later
  GOTO @changed

@add:
  LOAD X, fields
  IFEQ X, MAX_FIELDS, @full
  PUT input_text, 0
  CALL @ask
  LOAD X, fields
  STORE cur_field, X
  CALL probe_to_name
  LOAD X, fields
  CALL clear_field
  INC fields
  GOTO @changed
@full:
  TEXT text_fields
  LDI X, 0
  INT ASK
  GOTO loop

@rename:
  LOAD X, cur_field
  CALL name_to_probe
  LDI Z, 0
@old:
  GET X, probe, Z
  SET input_text, Z, X
  ADI Z, 1
  IFNZ X, @old
  CALL @ask
  LOAD X, cur_field
  CALL probe_to_name
@changed:
  PUT modified, 1
  LDI X, 0
  STORE open, X
  LOAD X, cur_field
  LOAD Y, fields
  IFLESS X, Y, @fits
  LDR X, Y
  SUI X, 1
@fits:
  LDI Y, 0
  STORE first_field, Y
  GOTO select_field

@ask: ; probe = the name that the user types
  TEXT text_name
  INT INPUT
  IFEQ X, 0, @no
  LOAD X, input_text
  IFEQ X, 0, @no
  LDI Z, 0
@copy:
  GET X, input_text, Z
  SET probe, Z, X
  ADI Z, 1
  IFLT Z, FIELD_NAME, @copy
  RTS
@no:
  POP X ; Does not return
  POP X
  GOTO loop

; Value X of every card is empty
clear_field:
  STORE field, X
  PUT edit, 0
  LDI X, 0
@card:
  STORE card, X
  LOAD Y, cards
  IFSAME X, Y, @end
  GET Y, order, X
  LOAD X, field
  CALL put_value
  LOAD X, card
  ADI X, 1
  GOTO @card
@end:
  RTS

; Y = place of name X
name_at:
  LDI Y, 0
@next:
  IFEQ X, 0, @end
  ADI Y, FIELD_NAME
  SUI X, 1
  GOTO @next
@end:
  RTS

; probe = name X
name_to_probe:
  CALL name_at
  LDI Z, 0
@next:
  GET X, names, Y
  SET probe, Z, X
  ADI Y, 1
  ADI Z, 1
  IFLT Z, FIELD_NAME, @next
  RTS

; Name X = probe
probe_to_name:
  CALL name_at
  LDI Z, 0
@next:
  GET X, probe, Z
  IFLT Z, FIELD_NAME - 1, @store
  LDI X, 0
@store:
  SET names, Y, X
  ADI Y, 1
  ADI Z, 1
  IFLT Z, FIELD_NAME, @next
  RTS

;----------------------------------- Drawing ----------------------------------

draw: ; The system also calls it
  LOAD X, open
  LOAD Y, drawn_open
  IFSAME X, Y, @same
  STORE drawn_open, X
  BOX 1, 0, LINE_BYTES, STATUS_TOP
  LDI X, FILL_WHITE
  INT DRAW_FILL
@same:
  LOAD X, open
  IFNZ X, draw_card

  CALL type_clear ; The names of the fields
  PUT type_style, BOLD
  LDI X, 0
@name:
  STORE column, X
  LOAD Y, first_field
  ADD X, Y
  LOAD Y, fields
  IFLESS X, Y, @has_name
  GOTO @names_end
@has_name:
  CALL name_to_probe
  CALL go_to_column
  TEXT probe
  CALL type_text
  LOAD X, column
  ADI X, 1
  IFLT X, LIST_FIELDS, @name
@names_end:
  LDI Z, 0 ; A line under them
  LDI X, $FF
@line:
  SET line_bits + (ROW_HEIGHT - 1) * LINE_BYTES, Z, X
  ADI Z, 1
  IFLT Z, LINE_BYTES, @line
  LOAD X, cur_field ; The current one is inverted
  LOAD Y, first_field
  SUB X, Y
  STORE column, X
  CALL go_to_column
  PUT type_height, ROW_HEIGHT
  LOAD Y, type_col
  ADI Y, LIST_WIDTH
  IFLT Y, LINE_BYTES, @invert
  LDI Y, LINE_BYTES
@invert:
  LDI Z, 0
  CALL type_invert
  LDI X, ROW_HEIGHT
  LDI Y, HEADER_TOP
  CALL type_show

  LOAD X, top
@row:
  PSH X
  CALL draw_row
  POP X
  ADI X, 1
  LOAD Y, top
  ADI Y, LIST_ROWS
  IFSAME X, Y, @end
  GOTO @row
@end:

; The line at the bottom
draw_status:
  CALL type_clear
  PUT type_style, 0
  LOAD X, shown_count
  IFEQ X, 0, @none
  TEXT text_card
  CALL type_text
  LOAD X, cur
  ADI X, 1
  CALL type_number
  TEXT text_of
  CALL type_text
  LOAD X, shown_count
  CALL type_number
  GOTO @found
@none:
  TEXT text_none
  CALL type_text
@found:
  LOAD X, needle
  IFEQ X, 0, @show
  PUT type_col, 18
  PUT type_bit, 0
  TEXT text_found
  CALL type_text
  TEXT needle
  CALL type_text
@show:
  LDI X, FONT_ROWS
  LDI Y, STATUS_TOP
  GOTO type_show

; type_col = start of the column
go_to_column:
  LOAD X, column
  LDI Y, 0
@next:
  IFEQ X, 0, @end
  ADI Y, LIST_WIDTH
  SUI X, 1
  GOTO @next
@end:
  STORE type_col, Y
  PUT type_bit, 0
  RTS

; Draws the card at place X of the list
draw_row:
  STORE row, X
  CALL type_clear
  PUT type_style, 0
  LOAD X, row
  LOAD Y, shown_count
  IFLESS X, Y, @card
  GOTO @show
@card:
  LDI X, 0
@field:
  STORE column, X
  LOAD Y, first_field
  ADD X, Y
  LOAD Y, fields
  IFLESS X, Y, @value
  GOTO @fields_end
@value:
  STORE field, X
  LOAD X, row
  CALL page_of
  LOAD X, field
  CALL get_value
  CALL go_to_column
  LOAD Y, type_col
  ADI Y, LIST_WIDTH - 2 ; The next letter has to start before it
  STORE limit, Y
  CALL draw_edit
  LOAD X, column
  ADI X, 1
  IFLT X, LIST_FIELDS, @field
@fields_end:
  LOAD X, row
  LOAD Y, cur
  EOR X, Y
  IFNZ X, @show
  STORE type_col, X
  STORE type_bit, X
  PUT type_height, ROW_HEIGHT
  LDI Y, LINE_BYTES
  LDI Z, 0
  CALL type_invert
@show:
  LOAD X, row
  LOAD Y, top
  SUB X, Y
  LDI Y, LIST_TOP
@place:
  IFEQ X, 0, @found
  ADI Y, ROW_HEIGHT
  SUI X, 1
  GOTO @place
@found:
  LDI X, ROW_HEIGHT
  GOTO type_show

; Draws the letters of edit that start before limit
draw_edit:
  LDI Z, 0
@next:
  GET X, edit, Z
  IFEQ X, 0, @end
  PSH X
  LOAD X, type_col
  LOAD Y, limit
  IFLESS X, Y, @fits
  POP X
@end:
  RTS
@fits:
  POP X
  PSH Z
  CALL type_char
  POP Z
  ADI Z, 1
  GOTO @next

draw_card:
  LDI X, 0
@next:
  PSH X
  CALL draw_card_field
  POP X
  ADI X, 1
  IFLT X, MAX_FIELDS, @next
  CALL edit_again
  GOTO draw_status

; Draws field X of the card, with its name
draw_card_field:
  STORE field, X
  CALL render_card_field
  LOAD X, field ; The cursor
  LOAD Y, cur_field
  EOR X, Y
  IFNZ X, @show
  STORE type_bit, X
  PUT type_col, CARD_COL
  LDI Z, 0
@measure:
  LOAD X, edit_at
  IFSAME X, Z, @cursor
  GET X, edit, Z
  PSH Z
  CALL type_width
  CALL type_move
  POP Z
  ADI Z, 1
  GOTO @measure
@cursor:
  LDI X, FONT_ROWS + 1
  TEXT cursor_glyph
  CALL type_blit
@show:
  LOAD X, field
  LDI Y, CARD_TOP
@place:
  IFEQ X, 0, @found
  ADI Y, CARD_HEIGHT
  SUI X, 1
  GOTO @place
@found:
  LDI X, CARD_HEIGHT - 2 ; line_bits has 18 rows
  GOTO type_show

; line_bits = field of the current card, or nothing if there are not so many
render_card_field:
  CALL type_clear
  LOAD X, field
  LOAD Y, fields
  IFLESS X, Y, @visible
  RTS
@visible:
  CALL name_to_probe
  PUT type_style, BOLD
  TEXT probe
  CALL type_text
  LOAD X, cur
  CALL page_of
  LOAD X, field
  CALL get_value
  PUT type_style, 0
  PUT type_col, CARD_COL
  PUT type_bit, 0
  PUT limit, LINE_BYTES
  CALL draw_edit
  LOAD X, printing
  IFNZ X, @end
  LDI Z, CARD_COL ; Dots under it
  LDI X, $55
@dots:
  SET line_bits + ROW_HEIGHT * LINE_BYTES, Z, X
  ADI Z, 1
  IFLT Z, LINE_BYTES, @dots
@end:
  RTS

cursor_glyph: .DEF $80, $80, $80, $80, $80, $80, $80, $80, $80, $80

;------------------------------------ Print -----------------------------------

; The cards in the list, only the values that are not empty
print:
  LOAD X, cur
  PSH X
  PUT printing, 1
  CALL print_start
  LDI X, 0
@card:
  STORE cur, X
  LOAD Y, shown_count
  IFSAME X, Y, @end
  CALL type_clear
  LOAD Y, fields
  LDI X, 8
@height:
  ADI X, ROW_HEIGHT
  SUI Y, 1
  IFNZ Y, @height
  CALL print_need
  LDI X, 0
@field:
  STORE field, X
  CALL render_card_field
  LOAD X, edit
  IFEQ X, 0, @empty
  LDI X, ROW_HEIGHT
  CALL print_line
@empty:
  LOAD X, field
  ADI X, 1
  LOAD Y, fields
  IFLESS X, Y, @field
  LDI X, 8
  CALL print_feed
  LOAD X, cur
  ADI X, 1
  GOTO @card
@end:
  PUT printing, 0
  POP X
  STORE cur, X
  CALL edit_again
  CALL print_end
  GOTO loop

;------------------------------------ Files -----------------------------------

new_file:
  LDI X, 0
  STORE cards, X
  STORE cur, X
  STORE cur_field, X
  STORE first_field, X
  STORE open, X
  STORE needle, X
  STORE printing, X
  STORE drawn_open, X
@page:
  LDR Y, X
  ADI Y, 1
  SET order, X, Y
  LDR X, Y
  IFLT X, MAX_CARDS, @page
  LDI Z, 0
@name:
  GET X, first_names, Z
  SET names, Z, X
  ADI Z, 1
  IFLT Z, MAX_FIELDS * FIELD_NAME, @name
  PUT fields, 4
  GOTO filter

first_names:
  .DEF "Name", 0
  .RES FIELD_NAME - 5
  .DEF "Phone", 0
  .RES FIELD_NAME - 6
  .DEF "Address", 0
  .RES FIELD_NAME - 8
  .DEF "Notes", 0
  .RES FIELD_NAME * 5 - 6

; A file is: version, number of fields, number of cards, the names of the
; fields, the values of every card. The texts have a 0 at their end.
load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  STORE loaded_type, X
  CALL read_start
  LOAD X, loaded_type
  IFEQ X, TYPE_TEXT, @csv
  IFEQ X, TYPE_CARDS, @cards
@wrong:
  PUT2 message, text_wrong
  RTS
@cards:
  CALL read_byte
  IFEQ X, FILE_VERSION, @known
  GOTO @wrong
@known:
  CALL read_byte
  IFEQ X, 0, @wrong
  IFLT X, MAX_FIELDS + 1, @fields
  GOTO @wrong
@fields:
  STORE fields, X
  CALL read_byte
  IFLT X, MAX_CARDS + 1, @count
  GOTO @wrong
@count:
  STORE cards, X
  LDI X, 0
@name:
  STORE field, X
  CALL read_text
  CALL edit_to_name
  LOAD X, field
  ADI X, 1
  LOAD Y, fields
  IFLESS X, Y, @name
  LDI X, 0
@card:
  STORE card, X
  LOAD Y, cards
  IFSAME X, Y, @end
  LDI X, 0
@value:
  STORE field, X
  CALL read_text
  IFNZ Y, @wrong ; It is too short
  LOAD X, card
  GET Y, order, X
  LOAD X, field
  CALL put_value
  LOAD X, field
  ADI X, 1
  LOAD Y, fields
  IFLESS X, Y, @value
  LOAD X, card
  ADI X, 1
  GOTO @card

@csv: ; The first line contains the names
  LDI X, 0
  STORE fields, X
@csv_name:
  STORE field, X
  CALL csv_value
  PSH X
  LOAD X, field
  IFLT X, MAX_FIELDS, @csv_has_name
  GOTO @csv_named
@csv_has_name:
  CALL edit_to_name
  INC fields
@csv_named:
  POP X
  IFEQ X, 0, @csv_end
  IFEQ X, '\n', @csv_cards
  LOAD X, field
  ADI X, 1
  GOTO @csv_name
@csv_cards:
  LDI X, 0
@csv_card:
  STORE card, X
  IFEQ X, MAX_CARDS, @csv_full
  LDI X, 0
@csv_field:
  STORE field, X
  CALL csv_value
  PSH X
  LOAD X, field
  LDR Y, X
  LOAD Z, edit
  IOR Y, Z
  POP X
  PSH X
  IOR Y, X
  IFEQ Y, 0, @csv_last ; Nothing after the last line
  LOAD X, field
  IFNZ X, @csv_store
  CALL empty_card
@csv_store:
  LOAD X, field
  LOAD Y, fields
  IFLESS X, Y, @csv_put
  GOTO @csv_next
@csv_put:
  LOAD X, card
  GET Y, order, X
  LOAD X, field
  CALL put_value
@csv_next:
  POP X
  IFEQ X, 0, @csv_end
  IFEQ X, '\n', @csv_line
  LOAD X, field
  ADI X, 1
  GOTO @csv_field
@csv_line:
  LOAD X, card
  ADI X, 1
  GOTO @csv_card
@csv_full:
  PUT2 message, text_many
  GOTO @csv_end
@csv_last:
  POP X
@csv_end:
  TEXT no_name ; The text stays, this is a new file
  CALL set_name
  PUT modified, 1
@end:
  LOAD X, file_error
  IFNZ X, set_message
  GOTO filter

empty_card: ; Card number card, it is also counted
  LOAD X, card
  GET Y, order, X
  ADI X, 1
  STORE cards, X
  LDI X, 0
  LDI Z, 0
@next:
  CALL store_write
  ADI Z, 1
  IFNZ Z, @next
  RTS

; edit = text until the next 0 of the file, Y is not 0 after its end
read_text:
  LDI X, 0
@next:
  STORE edit_length, X
  CALL read_byte
  IFNZ Y, @end
  LOAD Y, edit_length
  SET edit, Y, X
  IFEQ X, 0, @done
  LDR X, Y
  ADI X, 1
  IFLT X, TEXT_MAX + 1, @next
  LDI Y, 1 ; It is too long
@end:
  PUT edit, 0
  RTS
@done:
  LDI Y, 0
  RTS

; The name of field = edit
edit_to_name:
  LDI Z, 0
@next:
  GET X, edit, Z
  SET probe, Z, X
  ADI Z, 1
  IFLT Z, FIELD_NAME, @next
  LOAD X, field
  GOTO probe_to_name

write_data:
  CALL write_start
  LOAD X, exporting
  IFNZ X, write_csv
  LDI X, FILE_VERSION
  CALL write_byte
  LOAD X, fields
  CALL write_byte
  LOAD X, cards
  CALL write_byte
  LDI X, 0
@name:
  STORE field, X
  CALL name_to_edit
  CALL write_edit
  LOAD X, field
  ADI X, 1
  LOAD Y, fields
  IFLESS X, Y, @name
  LDI X, 0
@card:
  STORE card, X
  LOAD Y, cards
  IFSAME X, Y, write_done
  LDI X, 0
@value:
  STORE field, X
  LOAD X, card
  GET Y, order, X
  LOAD X, field
  CALL get_value
  CALL write_edit
  LOAD X, field
  ADI X, 1
  LOAD Y, fields
  IFLESS X, Y, @value
  LOAD X, card
  ADI X, 1
  GOTO @card

write_done:
  CALL edit_again
  GOTO write_end

write_edit:
  LDI Z, 0
@next:
  GET X, edit, Z
  CALL write_byte
  ADI Z, 1
  IFNZ X, @next
  RTS

name_to_edit: ; Name X
  CALL name_to_probe
  LDI Z, 0
@next:
  GET X, probe, Z
  SET edit, Z, X
  ADI Z, 1
  IFLT Z, FIELD_NAME, @next
  RTS

write_csv: ; The names, then the cards of the list
  LDI X, NOTHING
@line:
  STORE card, X
  LDI X, 0
@field:
  STORE field, X
  LOAD Y, card
  IFEQ Y, NOTHING, @name
  LDR X, Y
  CALL page_of
  LOAD X, field
  CALL get_value
  GOTO @write
@name:
  CALL name_to_edit
@write:
  CALL write_quoted
  LOAD X, field
  ADI X, 1
  LOAD Y, fields
  IFSAME X, Y, @line_end
  PSH X
  LDI X, ','
  CALL write_byte
  POP X
  GOTO @field
@line_end:
  LDI X, '\n'
  CALL write_byte
  LOAD X, card
  ADI X, 1 ; NOTHING + 1 = 0
  LOAD Y, shown_count
  IFLESS X, Y, @line
  GOTO write_done

.INC "store.asm"
.INC "type.asm"
.INC "print.asm"
.INC "csv.asm"
.INC "export.asm"
.INC "../Apps/filemenu.asm"
.INC "../Apps/filedata.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Print", 0, "Save as CSV", 0, "-", 0, "Quit", 0, 0
  .DEF "Card", 0, "New card", 0, "Copy card", 0, "Delete card", 0, "-", 0
  .DEF "Card/list", 0, 0
  .DEF "Find", 0, "Find...", 0, "Show all", 0, 0
  .DEF "Field", 0, "Sort by it", 0, "-", 0, "New...", 0, "Rename...", 0
  .DEF "Delete", 0, 0
  .DEF 0

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

text_new:       .DEF "New cards", 0
text_card:      .DEF "Card ", 0
text_of:        .DEF " of ", 0
text_none:      .DEF "No cards", 0
text_found:     .DEF "Found: ", 0
text_find:      .DEF "Show the cards that contain:", 0
text_name:      .DEF "Name of the field:", 0
text_delete:    .DEF "Delete this card?", 0
text_delete_field: .DEF "Delete the selected field\nfrom every card?", 0
text_fields:    .DEF "There can be 8 fields.", 0
text_many:      .DEF "There can be 220 cards.", 0
text_save_as:   .DEF "Save them with this name:", 0
text_discard:   .DEF "The cards are not saved.\nContinue without saving them?", 0
text_wrong:     .DEF "These are not cards.", 0
text_no_space:  .DEF "There is no space for the swap\nfile on drive C.", 0
name_temporary: .DEF "Cards new file", 0

;---------------------------------- Variables ---------------------------------

order:  .RES MAX_CARDS
shown:  .RES MAX_CARDS
names:  .RES MAX_FIELDS * FIELD_NAME
needle: .RES NAME_BYTES ; Capitals, or empty

cards:       .RES 1
fields:      .RES 1
shown_count: .RES 1
cur:         .RES 1 ; Place of the current card in the list
top:         .RES 1 ; The first one in the window
cur_field:   .RES 1
first_field: .RES 1
open:        .RES 1 ; 1 if the card is in the window, not the list
drawn_open:  .RES 1 ; open when the window was drawn
edit_at:     .RES 1
edit_length: .RES 1
quoted:      .RES 1
old_cur:     .RES 1
old_top:     .RES 1
card:        .RES 1
field:       .RES 1
column:      .RES 1
row:         .RES 1
limit:       .RES 1
part:        .RES 1
low:         .RES 1
high:        .RES 1
middle:      .RES 1
new_page:    .RES 1
copied_page: .RES 1
printing:    .RES 1
loaded_type: .RES 1
exporting:   .RES 1 ; Type of the file, or 0

program_end:
  .RES STORE_LIMIT - program_end ; An error here means that it is too long

  .ORG program_end
.INC "store_start.asm"
