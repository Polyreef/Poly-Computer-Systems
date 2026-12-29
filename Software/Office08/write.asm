; Write - Word processor of Office08
;
; The text is in the document memory (store.asm) in two parts, the free bytes are
; between them. They are moved to the cursor before the text is changed, so
; typing does not move the text.
;
; Codes in the text:
;   $01, $02   Bold or underlined text starts or ends. '\n' also ends them.
;   $80 + ...  At the start of a paragraph: its style, see the names below
; A picture is a paragraph with the name of the file.

.INC "office.asm"

DOCUMENT_TYPE   = TYPE_DOCUMENT
DOCUMENT_TYPE_2 = TYPE_TEXT

CODE_BOLD      = BOLD
CODE_UNDERLINE = UNDERLINE
CODE_STYLE     = $80

ALIGN   = 3 ; 0: left, 1: centre, 2: right
CENTRE  = 1
RIGHT   = 2
; LARGE = 4, the same as in type.asm
LIST    = 8
PICTURE = 16
PAGE    = 32 ; The next page starts here

FIRST = $08 ; In line_state: the start of a paragraph, the others are the style
LAST  = $10 ; There are no more lines

TEXT_TOP    = 15 ; In the window
TEXT_BOTTOM = 175
MAX_LINES   = 15
LINE_ROWS   = 11
LARGE_ROWS  = 20
CLIP_MAX    = 2048

clip = STORE_SIZE - CLIP_MAX ; In the document memory


length    = words     ; Of the text
cursor    = words + 2
gap       = words + 4 ; Number of the free bytes
gap_at    = words + 40 ; Their place
old_length  = words + 42 ; Before a change
change_from = words + 44 ; The first place that changes
change_to   = words + 46 ; The text after this only moves
asked     = words + 48
move_from = words + 6
move_to   = words + 8
move_size = words + 10
place     = words + 14 ; In the text
line_from = words + 16
line_next = words + 18
break_at  = words + 20
top       = words + 22 ; Start of the first visible line
marked    = words + 24 ; The other end of the selection, the first is the cursor
mark_from = words + 26 ; The same in order
mark_to   = words + 28
target    = words + 30
edited    = words + 32
clip_size = words + 34
last_place = words + 36
delta     = words + 38

line_pos_h = bytes      ; For every visible line, and the one after them
line_pos_l = bytes + 16
line_state = bytes + 32
line_style = bytes + 48 ; Of the paragraph
line_y     = bytes + 64
line_left  = bytes + 80 ; Place of the first letter: byte * 8 + bit, / 2
line_dirty = bytes + 96

  APP 0, TYPE_DOCUMENT
  .DEF $7F, $FF, $FE
  .DEF $40, $00, $02
  .DEF $58, $C6, $02
  .DEF $58, $C6, $02
  .DEF $59, $E6, $02
  .DEF $49, $24, $02
  .DEF $4F, $3C, $02
  .DEF $4E, $1C, $02
  .DEF $46, $18, $02
  .DEF $40, $00, $02
  .DEF $5F, $FF, $E2
  .DEF $40, $00, $02
  .DEF $5F, $FF, $FA
  .DEF $40, $00, $02
  .DEF $5F, $FF, $02
  .DEF $40, $00, $02
  .DEF $5F, $FF, $FA
  .DEF $40, $00, $02
  .DEF $7F, $FF, $FE
  .DEF $00, $00, $00
  APP_BEGIN

  CALL store_start
  IFEQ X, 0, @start
  TEXT text_no_space
  LDI X, 0
  INT ASK
  RTS
@start:
  LDI X, 0
  STORE clip_size, X
  STORE clip_size + 1, X
  STORE exporting, X
  CALL start_files

loop:
  LOAD X, next_event ; It came while letters were typed
  IFEQ X, 0, @wait
  LOAD2 next_event + 1
  PSH X
  PUT next_event, 0
  POP X
  GOTO @event
@wait:
  INT WAIT_EVENT
@event:
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

menu: ; Y = menu, Z = item
  IFEQ Y, 1, edit_menu
  IFEQ Y, 2, style_menu
  IFEQ Y, 3, insert_menu
  IFEQ Z, 5, print
  IFEQ Z, 6, @text
  GOTO file_menu
@text:
  LDI X, TYPE_TEXT
  GOTO export

edit_menu:
  IFEQ Z, 0, cut
  IFEQ Z, 1, copy
  IFEQ Z, 2, paste
  IFEQ Z, 4, select_all
  IFEQ Z, 6, find
  GOTO find_next

style_menu:
  LDI X, CODE_BOLD
  IFEQ Z, 0, change_letters
  LDI X, CODE_UNDERLINE
  IFEQ Z, 1, change_letters
  SUI Z, 3
  GET X, menu_styles, Z
  GOTO change_paragraphs
menu_styles: .DEF LARGE, 0, 0, CENTRE, RIGHT, 0, LIST

insert_menu:
  IFEQ Z, 0, insert_picture
  LDI X, CODE_STYLE + PAGE
  GOTO insert_object

;------------------------------------ Keys ------------------------------------

key: ; Y = key
  LOAD X, KEY_LAST
  LDI Z, 1
  AND Z, X
  STORE shift, Z
  IFLT Y, ' ', @special
  IFLT Y, KEY_DELETE, type_key
@special:
  IFEQ Y, KEY_ENTER, enter
  IFEQ Y, KEY_BACKSPACE, backspace
  IFEQ Y, KEY_DELETE, delete
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end_key
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  LDI X, CODE_BOLD ; With Control
  IFEQ Y, 'B' - $40, change_letters
  LDI X, CODE_UNDERLINE
  IFEQ Y, 'U' - $40, change_letters
  IFEQ Y, 'X' - $40, cut
  IFEQ Y, 'C' - $40, copy
  IFEQ Y, 'V' - $40, paste
  IFEQ Y, 'A' - $40, select_all
  IFEQ Y, 'F' - $40, find
  GOTO loop

@left:
  LOADW cursor
  CALL before
  GOTO moved
@right:
  LOADW cursor
  CALL after
  GOTO moved
@home:
  CALL cursor_line
  CALL line_start
  GOTO moved
@end_key:
  CALL cursor_line
  CALL line_end
  GOTO moved
@up:
  CALL cursor_line
  IFEQ X, 0, @above
  SUI X, 1
  CALL find_wanted
  GOTO moved
@above: ; It is not visible yet
  CALL line_start
  CALL before
  GOTO moved
@down:
  CALL cursor_line
  ADI X, 1
  LOAD Y, line_count
  IFLESS X, Y, @below
  GET Y, line_state, X
  IFEQ Y, LAST, @end_key
  CALL line_start
  GOTO moved
@below:
  CALL find_wanted
  GOTO moved
@page_up:
  LOADW top
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, moved
  CALL before
  GOTO moved
@page_down:
  LOAD X, line_count
  GET Y, line_state, X
  LDI Z, LAST
  AND Y, Z
  IFNZ Y, @last
  GET Y, line_y, X ; Is the last one completely visible?
  IFLT Y, TEXT_BOTTOM + 1, @next_page
  IFLT X, 2, @next_page
  SUI X, 1
@next_page:
  CALL line_start
  GOTO moved
@last:
  LOADW length

; The cursor goes to Y:Z, Shift selects the text between
moved:
  STOREW target
  CALL cursor_line
  STORE last_line, X
  COPY between, selecting
  LOAD X, shift
  IFNZ X, @select
  PUT selecting, 0
  GOTO @go
@select:
  LOAD X, selecting
  IFNZ X, @go
  COPY2 marked, cursor
  LDI X, 1
  STORE selecting, X
  STORE between, X
@go:
  LOADW target
  CALL go_to
  CALL skip_style
  CALL find_cursor
  IFNZ X, show_lines
  LOAD X, shift
  IFNZ X, @few
  LOAD X, between ; The end of a selection
  IFNZ X, show_lines
@few:
  CALL draw_between
  CALL draw_bar
  GOTO loop

show_lines:
  CALL draw_lines
  CALL draw_bar
  GOTO loop

; Draws the lines from last_line to the cursor, only those two if between is 0
draw_between:
  INT DRAW_BEGIN
  CALL cursor_line
  LOAD Y, last_line
  IFLESS Y, X, @order
  LSR X, Y
@order: ; From Y to X
  STORE last_line, X
  STORE first_line, Y
@next:
  LOAD X, first_line
  CALL draw_line
  LOAD X, first_line
  LOAD Y, last_line
  IFLESS X, Y, @more
  INT DRAW_END
  RTS
@more:
  LOAD Z, between
  IFNZ Z, @one
  STORE first_line, Y
  GOTO @next
@one:
  ADI X, 1
  STORE first_line, X
  GOTO @next

; Writes the letter Y
type_key:
  STORE letter, Y
  CALL replace_selection
  CALL leave_object
  LOADW cursor
  CALL start_edit
  LOAD X, letter
@insert:
  CALL insert
  LOAD X, KEY_STATUS ; The next letters are drawn at the same time
  IFEQ X, 0, end_edit
  INT POLL_EVENT
  IFEQ X, 0, end_edit
  IFEQ X, EVENT_KEY, @key
@later:
  STORE next_event, X
  STORE2 next_event + 1
  GOTO end_edit
@key:
  IFLT Y, ' ', @later
  IFLT Y, KEY_DELETE, @letter
  GOTO @later
@letter:
  LDR X, Y
  GOTO @insert

enter:
  CALL replace_selection
  CALL leave_object
  LOADW cursor
  CALL start_edit
  LOADW cursor
  CALL letters_at
  STORE old_style, X
  LOADW cursor
  CALL paragraph_style
  PSH X
  LDI X, '\n'
  CALL insert
  PUT new_style, 0
  POP X
  LDI Y, ALIGN + LIST ; A title is only one paragraph
  AND X, Y
  IFEQ X, 0, @normal
  ADI X, CODE_STYLE
  CALL insert
@normal:
  CALL change_end
  GOTO end_edit

backspace:
  LOAD X, selecting
  IFNZ X, @selection
  LOADW cursor
  CALL object_here
  IFNZ X, delete_object
  LOADW cursor
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, loop
  STOREW mark_to
  CALL previous ; The style of the paragraph is the first that disappears
  CALL text_at
  IFLT X, CODE_STYLE, @letter
  STOREW mark_from
  GOTO @delete
@letter:
  LOADW cursor
  CALL before_visible
  STOREW mark_from
@delete:
  CALL delete_marked
  GOTO end_edit
@selection:
  CALL replace_selection
  GOTO end_edit

delete:
  LOAD X, selecting
  IFNZ X, @selection
  LOADW cursor
  CALL object_here
  IFNZ X, delete_object
  LOADW cursor
  STOREW mark_from
  IFLESS2 length, @more
  GOTO loop
@more:
  CALL after
  STOREW mark_to
  CALL delete_marked
  GOTO end_edit
@selection:
  CALL replace_selection
  GOTO end_edit

delete_object: ; With the end of its paragraph
  LOADW cursor
  CALL paragraph_start
  STOREW mark_from
  LOADW cursor
  CALL paragraph_end
  STOREW mark_to
  IFLESS2 length, @with_end
  GOTO @delete
@with_end:
  INC2 mark_to
@delete:
  CALL delete_marked
  CALL skip_style
  GOTO end_edit

;------------------------------------ Text ------------------------------------

; X = the byte at Y:Z of the text, 0 at its end
text_at:
  IFLESS2 gap_at, @before
  IFLESS2 length, @after
  LDI X, 0
  RTS
@before:
  GOTO store_read
@after:
  PSH Y
  PSH Z
  LOAD X, gap
  ADD Y, X
  LOAD X, gap + 1
  CALL add2
  CALL store_read
  POP Z
  POP Y
  RTS

; The same, then the next place
text_next:
  CALL text_at
next_place:
  ADI Z, 1
  IFNZ Z, @end
  ADI Y, 1
@end:
  RTS

previous:
  IFNZ Z, @same_page
  SUI Y, 1
@same_page:
  SUI Z, 1
  RTS

; Moves the cursor to Y:Z
go_to:
  STOREW cursor
  RTS

; Moves the free bytes to the cursor. X does not change.
move_gap:
  PSH X
  LOADW cursor
  IFLESS2 gap_at, @back
  LOAD X, gap_at ; cursor - gap_at bytes
  SUB Y, X
  LOAD X, gap_at + 1
  CALL sub2
  STOREW move_size
  LOADW gap_at
  STOREW move_to
  CALL @after_gap
  STOREW move_from
  GOTO @move
@back:
  STOREW move_from
  CALL @after_gap
  STOREW move_to
  LOADW gap_at
  LOAD X, cursor
  SUB Y, X
  LOAD X, cursor + 1
  CALL sub2
  STOREW move_size
@move:
  CALL store_move
  COPY2 gap_at, cursor
  POP X
  RTS
@after_gap: ; Y:Z += gap
  LOAD X, gap
  ADD Y, X
  LOAD X, gap + 1
  GOTO add2

; Writes the byte X at the cursor
insert:
  CALL move_gap
  PSH X
  LOAD X, gap
  IFNZ X, @fits
  LOAD X, gap + 1
  IFLT X, 16, @full
@fits:
  POP X
  LOADW cursor
  CALL store_put
  STOREW cursor
  STOREW gap_at
  INC2 length
  DEC2 gap
  PUT modified, 1
  RTS
@full:
  POP X
  PUT2 message, text_full
  RTS

; Removes the byte after the cursor, X = that byte
remove:
  CALL move_gap
  LOADW cursor
  CALL text_at
  PSH X
  INC2 gap
  DEC2 length
  PUT modified, 1
  POP X
  RTS

; Y:Z = the visible letter or the end of a line before Y:Z
before:
  LDR X, Y
  IOR X, Z
  IFNZ X, before_visible
  RTS
before_visible:
  CALL previous
  CALL text_at
  IFEQ X, '\n', @end
  IFLT X, ' ', @code
  IFLT X, CODE_STYLE, @end
@code:
  GOTO before
@end:
  RTS

; Y:Z = after the next visible letter
after:
  IFLESS2 length, @more
  RTS
@more:
  CALL text_next
  IFEQ X, '\n', @line
  IFLT X, ' ', after
  IFLT X, CODE_STYLE, @end
  GOTO after
@line: ; Also after the style of the paragraph
  CALL text_at
  IFLT X, CODE_STYLE, @end
  GOTO next_place
@end:
  RTS

; The cursor cannot be before the style of a paragraph
skip_style:
  LOADW cursor
  CALL text_at
  IFLT X, CODE_STYLE, @end
  CALL next_place
  GOTO go_to
@end:
  RTS

; Y:Z = the start of the paragraph of Y:Z
paragraph_start:
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  CALL previous
  CALL text_at
  IFEQ X, '\n', @found
  GOTO paragraph_start
@found:
  GOTO next_place
@end:
  RTS

paragraph_end:
  CALL text_at
  IFEQ X, 0, @end
  IFEQ X, '\n', @end
  CALL next_place
  GOTO paragraph_end
@end:
  RTS

; X = style of the paragraph of Y:Z
paragraph_style:
  CALL paragraph_start
  CALL text_at
  IFLT X, CODE_STYLE, @normal
  SUI X, CODE_STYLE
  RTS
@normal:
  LDI X, 0
  RTS

; X is not 0 if Y:Z is in a picture or a page break
object_here:
  CALL paragraph_style
  LDI Y, PICTURE + PAGE
  AND X, Y
  RTS

; A new paragraph after the picture, if the cursor is in one
leave_object:
  LOADW cursor
  CALL object_here
  IFEQ X, 0, @end
  LOADW cursor
  CALL paragraph_end
  CALL go_to
  LDI X, '\n'
  CALL insert
@end:
  RTS

; X = style of the letters at Y:Z: bold, underlined
letters_at:
  STOREW last_place
  CALL paragraph_start
  PUT found_style, 0
@next:
  IFLESS2 last_place, @more
  LOAD X, found_style
  RTS
@more:
  CALL text_next
  IFEQ X, 0, @next
  IFLT X, UNDERLINE + 1, @code
  GOTO @next
@code:
  PSH Y
  LOAD Y, found_style
  EOR X, Y
  STORE found_style, X
  POP Y
  GOTO @next

;---------------------------------- Selection ---------------------------------

; mark_from and mark_to = the selection in order
order_marks:
  LOADW marked
  IFLESS2 cursor, @marked_first
  STOREW mark_to
  COPY2 mark_from, cursor
  RTS
@marked_first:
  STOREW mark_from
  COPY2 mark_to, cursor
  RTS

; Deletes the selected text if there is one
replace_selection:
  LOAD X, selecting
  IFEQ X, 0, @end
  PUT selecting, 0
  CALL order_marks
  CALL delete_marked
  CALL skip_style
@end:
  RTS

; Deletes the text between mark_from and mark_to, the letters after it keep their
; style. The lines are not drawn.
delete_marked:
  LOADW mark_from
  CALL start_edit
  CALL change_start
@next:
  CALL marked_left
  IFEQ X, 0, change_end
  CALL take_letter
  GOTO @next

; The marked text is taken from the right side of the cursor byte by byte, and
; what is needed is written again on the left side. old_style is the style that
; it had, new_style is what was written.
change_start:
  LOADW mark_to ; mark_to = the number of the bytes
  LOAD X, mark_from
  SUB Y, X
  LOAD X, mark_from + 1
  CALL sub2
  STOREW mark_to
  LOADW mark_from
  CALL go_to
  LOADW cursor
  CALL letters_at
  STORE old_style, X
  STORE new_style, X
  RTS

; X is 0 if there is no more marked text
marked_left:
  LOAD X, mark_to
  LOAD Y, mark_to + 1
  IOR X, Y
  RTS

; X = the next marked byte, 1 or 2 only changes old_style
take_letter:
  DEC2 mark_to
  CALL remove
  IFLT X, UNDERLINE + 1, @code
  IFEQ X, '\n', @line
  RTS
@code:
  LOAD Y, old_style
  EOR Y, X
  STORE old_style, Y
  RTS
@line:
  LDI Y, 0
  STORE old_style, Y
  RTS

; The letters after this have to be the same as they were
change_end:
  LOAD X, old_style

; The style of the next letters will be X
write_style:
  LOAD Y, new_style
  STORE new_style, X
  EOR X, Y
  IFEQ X, 3, @both
  IFEQ X, 0, @end
  GOTO insert
@both:
  LDI X, CODE_BOLD
  CALL insert
  LDI X, CODE_UNDERLINE
  GOTO insert
@end:
  RTS

; X = CODE_BOLD or CODE_UNDERLINE: changes the selected letters, or the next ones
change_letters:
  STORE changed, X
  LOAD X, selecting
  IFNZ X, @selection
  LOADW cursor
  CALL object_here
  IFNZ X, loop
  LOADW cursor
  CALL start_edit
  LOADW cursor
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @insert
  CALL previous
  CALL text_at ; Twice is nothing
  LOAD Y, changed
  IFSAME X, Y, @take_back
@insert:
  LOAD X, changed
  CALL insert
  GOTO end_edit
@take_back:
  LOADW cursor
  CALL previous
  CALL go_to
  CALL remove
  GOTO end_edit

@selection: ; The opposite of its first letter
  CALL order_marks
  LOADW mark_from
  CALL start_edit
  CALL change_start
  LOADW cursor
@first:
  CALL text_next
  IFEQ X, 0, @known
  IFLT X, UNDERLINE + 1, @code
  GOTO @known
@code:
  PSH Y
  LOAD Y, old_style
  EOR X, Y
  STORE old_style, X
  POP Y
  GOTO @first
@known:
  LOAD X, old_style
  LOAD Y, changed
  AND X, Y
  EOR X, Y
  STORE wanted_style, X
  COPY old_style, new_style
@next:
  CALL marked_left
  IFEQ X, 0, @done
  CALL take_letter
  IFLT X, UNDERLINE + 1, @next
  STORE letter, X
  IFEQ X, '\n', @line
  IFLT X, CODE_STYLE, @letter
  GOTO @write
@line: ; It also ends the style
  PUT new_style, 0
  GOTO @write
@letter:
  LOAD X, changed
  NOT X
  LOAD Y, old_style
  AND X, Y
  LOAD Y, wanted_style
  IOR X, Y
  CALL write_style
@write:
  LOAD X, letter
  CALL insert
  GOTO @next
@done:
  CALL change_end
  COPY2 marked, mark_from
  GOTO end_edit

; Changes the style of the selected paragraphs, or that of the cursor. X = LARGE
; or LIST: turns it on or off, an alignment: selects it.
change_paragraphs:
  STORE changed, X
  LOAD X, selecting
  IFNZ X, @selection
  COPY2 marked, cursor
@selection:
  CALL order_marks
  PUT selecting, 0
  COPY2 edited, cursor
  LOADW mark_from
  CALL paragraph_start
  CALL start_edit
  LOADW mark_to
@paragraph: ; From the last one, so the places before it do not change
  CALL paragraph_start
  STOREW place
  CALL go_to
  CALL @change
  LOADW mark_from
  IFLESS2 place, @more
  LOADW edited
  CALL go_to
  CALL skip_style
  CALL text_growth
  LOAD X, mark_to
  ADD Y, X
  LOAD X, mark_to + 1
  CALL add2
  STOREW change_to
  GOTO end_edit
@more:
  LOADW place
  CALL previous
  GOTO @paragraph

@change:
  LOADW cursor
  CALL text_at
  LDI Z, 0
  IFLT X, CODE_STYLE, @old
  LDR Z, X
  SUI Z, CODE_STYLE
@old:
  STORE old_style, Z
  LDI X, PICTURE + PAGE
  AND X, Z
  IFEQ X, 0, @text
  RTS
@text:
  LOAD X, changed
  IFLT X, LARGE, @align
  EOR X, Z
  GOTO @new
@align:
  LDI Y, LARGE + LIST
  AND Z, Y
  IOR X, Z
@new: ; X = new style
  STORE new_style, X
  LOAD X, old_style
  IFEQ X, 0, @no_old
  CALL remove
  LOADW place
  IFLESS2 edited, @removed
  GOTO @no_old
@removed:
  DEC2 edited
@no_old:
  LOAD X, new_style
  IFNZ X, @write
  RTS
@write:
  ADI X, CODE_STYLE
  CALL insert
  LOADW edited
  IFLESS2 place, @before
  INC2 edited
@before:
  RTS

select_all:
  LDI X, 0
  STORE marked, X
  STORE marked + 1, X
  PUT selecting, 1
  LOADW length
  CALL go_to
  CALL find_cursor
  GOTO show_lines

;---------------------------------- Clipboard ---------------------------------

copy:
  PUT cutting, 0
  GOTO copy_marked
cut:
  PUT cutting, 1
copy_marked:
  LOAD X, selecting
  IFEQ X, 0, loop
  CALL order_marks
  LOADW mark_to
  LOAD X, mark_from
  SUB Y, X
  LOAD X, mark_from + 1
  CALL sub2
  IFLT Y, (CLIP_MAX - 2) >> 8, @fits
  IFEQ Y, (CLIP_MAX - 2) >> 8, @maybe
@long:
  TEXT text_long
  LDI X, 0
  INT ASK
  GOTO loop
@maybe:
  IFLT Z, (CLIP_MAX - 2) & $FF, @fits
  GOTO @long
@fits:
  LDI X, 0
  STORE clip_size, X
  STORE clip_size + 1, X
  LOADW mark_from ; It starts with the style of the letters
  CALL letters_at
  PSH X
  LDI Y, CODE_BOLD
  AND X, Y
  IFEQ X, 0, @thin
  CALL clip_add
@thin:
  POP X
  LDI Y, CODE_UNDERLINE
  AND X, Y
  IFEQ X, 0, @text
  CALL clip_add
@text:
  LOADW mark_from
@next:
  STOREW place
  IFLESS2 mark_to, @more
  LOAD X, cutting
  IFEQ X, 0, loop
  CALL replace_selection
  GOTO end_edit
@more:
  CALL text_at
  CALL clip_add
  LOADW place
  CALL next_place
  GOTO @next

clip_add:
  PSH X
  LOADW clip_size
  ADI Y, clip >> 8
  POP X
  CALL store_write
  INC2 clip_size
  RTS

paste:
  LOAD X, clip_size
  LOAD Y, clip_size + 1
  IOR X, Y
  IFEQ X, 0, loop
  CALL replace_selection
  CALL leave_object
  LOADW cursor
  CALL start_edit
  LOADW cursor
  STOREW mark_from
  STOREW mark_to
  CALL change_start
  CALL write_plain
  LDI Y, 0
  LDI Z, 0
@next:
  STOREW place
  IFLESS2 clip_size, @more
  CALL change_end
  CALL skip_style
  GOTO end_edit
@more:
  ADI Y, clip >> 8
  CALL store_read
  IFLT X, CODE_STYLE, @not_style
  STORE letter, X ; Only at the start of a paragraph
  LOADW cursor
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @style
  CALL previous
  CALL text_at
  IFEQ X, '\n', @style
  GOTO @skip
@style:
  LOAD X, letter
  CALL insert
  GOTO @skip
@not_style:
  IFLT X, UNDERLINE + 1, @code
  IFEQ X, '\n', @line
  CALL insert
  GOTO @skip
@line:
  CALL insert
  PUT new_style, 0
  GOTO @skip
@code:
  LOAD Y, new_style
  EOR X, Y
  CALL write_style
@skip:
  LOADW place
  CALL next_place
  GOTO @next

write_plain:
  LDI X, 0
  GOTO write_style

;------------------------------------ Insert ----------------------------------

insert_picture:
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
  LDI X, CODE_STYLE + PICTURE

; A paragraph with the style X, input_text is the name of the picture
insert_object:
  STORE letter, X
  CALL replace_selection
  LOADW cursor
  CALL paragraph_end
  CALL go_to
  LOADW cursor
  CALL start_edit
  LOADW cursor ; An empty paragraph is replaced
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @here
  CALL previous
  CALL text_at
  IFEQ X, '\n', @here
  LDI X, '\n'
  CALL insert
@here:
  LOAD X, letter
  CALL insert
  LOAD X, letter
  IFEQ X, CODE_STYLE + PAGE, @end
  LDI Z, 0
@name:
  GET X, input_text, Z
  IFEQ X, 0, @end
  PSH Z
  CALL insert
  POP Z
  ADI Z, 1
  GOTO @name
@end:
  LDI X, '\n'
  CALL insert

  GOTO end_edit

problem:
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop

;------------------------------------- Find -----------------------------------

find:
  LDI Z, 0
@copy:
  GET X, find_text, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @copy
  TEXT text_find
  INT INPUT
  IFEQ X, 0, loop
  LDI Z, 0
@keep:
  GET X, input_text, Z
  SET find_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @keep
find_next:
  LOAD X, find_text
  IFEQ X, 0, find
  LOADW cursor
@next:
  STOREW place
  CALL found_here
  IFNZ X, @found
  LOADW place
  CALL after
  IFLESS2 length, @next
  LDI Y, 0 ; Then from the beginning, until the cursor
  LDI Z, 0
@start:
  STOREW place
  CALL found_here
  IFNZ X, @found
  LOADW place
  CALL after
  IFLESS2 cursor, @start
  TEXT text_nothing
  LDI X, 0
  INT ASK
  GOTO loop
@found: ; It is selected, and the cursor is after it
  COPY2 marked, place
  PUT selecting, 1
  LOADW last_place
  CALL go_to
  CALL find_cursor
  GOTO show_lines

; X is not 0 if find_text is at Y:Z, last_place = its end
found_here:
  LDI X, 0
@next:
  STORE find_index, X
  GET X, find_text, X
  IFEQ X, 0, @yes
  CALL @capital
  STORE letter, X
@skip:
  CALL text_next
  IFEQ X, 0, @no
  IFLT X, UNDERLINE + 1, @skip
  IFLT X, CODE_STYLE, @compare
  GOTO @skip
@compare:
  CALL @capital
  PSH Y
  LOAD Y, letter
  EOR X, Y
  POP Y
  IFNZ X, @no
  STOREW last_place
  LOAD X, find_index
  ADI X, 1
  GOTO @next
@yes:
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS
@capital:
  IFLT X, 'a', @end
  IFLT X, 'z' + 1, @small
@end:
  RTS
@small:
  SUI X, 'a' - 'A'
  RTS

;------------------------------------ Mouse -----------------------------------

click: ; Column Y, row Z
  IFLT Z, TEXT_TOP - 2, bar_click
  LOAD X, KEY_MODS
  LDI Y, 1
  AND X, Y
  STORE shift, X
  CALL mouse_place
  LOAD X, shift
  IFNZ X, moved
  CALL moved_by_mouse
  COPY2 marked, cursor

@drag: ; Selects until the button is released
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  IFEQ X, 0, @released
  LDI X, $80
  SIR X
  LOAD2 mouse_x
  STORE2 click_x
  LOAD Z, mouse_row
  LDI X, 0
  SIR X
  SUI Z, 24 ; The inside of the window
  IFLT Z, TEXT_TOP, @drag
  IFLT Z, TEXT_BOTTOM, @inside
  GOTO @drag
@inside:
  CALL mouse_place
  STOREW target
  LOAD X, cursor
  EOR X, Y
  IFNZ X, @moved
  LOAD X, cursor + 1
  EOR X, Z
  IFEQ X, 0, @drag
@moved:
  PUT selecting, 1
  STORE between, X
  CALL cursor_line
  STORE last_line, X
  LOADW target
  CALL go_to
  CALL skip_style
  CALL draw_between
  GOTO @drag
@released:
  CALL draw_bar
  GOTO loop

; Like moved, but for the drag
moved_by_mouse:
  STOREW target
  CALL cursor_line
  STORE last_line, X
  COPY between, selecting
  PUT selecting, 0
  LOADW target
  CALL go_to
  CALL skip_style
  LOAD X, between
  IFNZ X, draw_lines
  GOTO draw_between

; Y:Z = place in the text at click_x and row Z
mouse_place:
  LDI X, 0
@find:
  ADI X, 1
  LOAD Y, line_count
  IFLESS X, Y, @compare
  GOTO @found
@compare:
  GET Y, line_y, X
  IFLESS Z, Y, @found
  GOTO @find
@found:
  SUI X, 1
  PSH X
  LOAD2 click_x ; Pixels -> byte and bit
  LDI X, 7
  AND X, Z
  STORE wanted_bit, X
  SHR Z
  SHR Z
  SHR Z
  IFEQ Y, 0, @left
  ADI Z, 32
@left:
  IFEQ Z, 0, @edge
  SUI Z, 1
@edge:
  STORE wanted_col, Z
  POP X
  GOTO find_x

bar_click:
  LDI X, 0
@next:
  GET Z, bar_ends, X
  IFLESS Y, Z, @found
  ADI X, 1
  IFLT X, BUTTONS, @next
  GOTO loop
@found:
  LDR Y, X
  GET X, bar_codes, Y
  IFLT Y, 2, change_letters
  GOTO change_paragraphs

;------------------------------------ Lines -----------------------------------

; Lays out the line at line_from: state and style belong to it. line_next,
; next_state and next_style are the next one, height = its rows, left_col and
; left_bit = place of its first letter.
lay_line:
  LOAD X, state
  LDI Y, FIRST
  AND X, Y
  LOADW line_from
  IFEQ X, 0, @inside
  STORE style, O
  CALL text_at
  IFLT X, CODE_STYLE, @inside
  SUI X, CODE_STYLE
  STORE style, X
  CALL next_place
@inside:
  STOREW place
  LOAD X, style
  LDI Y, PICTURE + PAGE
  AND X, Y
  IFNZ X, @object
  LDI X, 0
  STORE type_col, X
  STORE type_bit, X
  STORE has_break, X
  STORE width_col, X
  STORE width_bit, X
  LOAD X, style
  LDI Y, LIST
  AND X, Y
  IFEQ X, 0, @no_list
  PUT type_col, 2
@no_list:
  CALL set_letters
  LDI X, LINE_ROWS
  IFEQ Y, 0, @height
  LDI X, LARGE_ROWS
@height:
  STORE height, X

@next:
  LOADW place
  CALL text_next
  STOREW line_next
  IFEQ X, 0, @text_end
  IFLT X, UNDERLINE + 1, @code
  IFEQ X, '\n', @line_end
  IFEQ X, ' ', @space
  STORE letter, X
  CALL type_width
  CALL type_move
  IFLT X, LINE_BYTES, @fits
  LOAD X, has_break
  IFNZ X, @at_break
  LOADW place ; A long word is divided before this letter
  STOREW line_next
  LOAD X, type_style
  GOTO @wrapped
@fits:
  COPY2 place, line_next
  GOTO @next
@code:
  LOAD Y, type_style
  EOR X, Y
  STORE type_style, X
  COPY2 place, line_next
  GOTO @next
@space: ; The line can end here
  COPY width_col, type_col
  COPY width_bit, type_bit
  LDI X, ' '
  CALL type_width
  CALL type_move
  COPY2 place, line_next
  COPY2 break_at, line_next
  PUT has_break, 1
  COPY break_style, type_style
  GOTO @next
@at_break:
  COPY2 line_next, break_at
  LOAD X, break_style
@wrapped:
  LDI Y, BOLD + UNDERLINE
  AND X, Y
  STORE next_state, X
  LOAD X, has_break
  IFNZ X, @align
  PUT width_col, LINE_BYTES
  GOTO @align
@object:
  LDI X, LINE_ROWS
  STORE height, X
  LOAD X, style
  LDI Y, PICTURE
  AND X, Y
  IFEQ X, 0, @object_end
  PUT height, PICTURE_ROWS + 2
@object_end:
  LOADW place
  CALL paragraph_end
  STOREW place
  CALL text_next
  STOREW line_next
  IFEQ X, 0, @text_end
@line_end:
  PUT next_state, FIRST
  GOTO @width
@text_end:
  COPY2 line_next, place
  PUT next_state, LAST
@width:
  COPY width_col, type_col
  COPY width_bit, type_bit

@align:
  COPY next_style, style
  LDI Y, ALIGN
  AND X, Y
  LDI Z, 0
  STORE left_col, Z
  STORE left_bit, Z
  IFEQ X, 0, @done
  STORE changed_align, X
  LDI Y, LINE_BYTES ; The rest of the line
  LOAD X, width_col
  SUB Y, X
  LDI Z, 0
  LOAD X, width_bit
  IFEQ X, 0, @whole
  LDI Z, 8
  SUB Z, X
  SUI Y, 1
@whole:
  IFLT Y, LINE_BYTES + 1, @positive
  GOTO @done
@positive:
  LOAD X, changed_align
  IFEQ X, RIGHT, @store
  SHR Z ; The half of it
  LDI X, 1
  AND X, Y
  SHR Y
  IFEQ X, 0, @store
  ADI Z, 4
@store:
  STORE left_col, Y
  STORE left_bit, Z
@done:
  RTS

; type_style = the style of the first letter, Y = LARGE or 0
set_letters:
  LOAD X, state
  LDI Y, BOLD + UNDERLINE
  AND X, Y
  LOAD Y, style
  LDI Z, LARGE
  AND Y, Z
  IOR X, Y
  STORE type_style, X
  RTS

; Goes to the next line
next_line:
  COPY2 line_from, line_next
  COPY state, next_state
  COPY style, next_style
  RTS

; Entry X = the line at line_from
store_line:
  LDR Z, X
  LOAD X, line_from
  SET line_pos_h, Z, X
  LOAD X, line_from + 1
  SET line_pos_l, Z, X
  LOAD X, state
  SET line_state, Z, X
  LOAD X, style
  SET line_style, Z, X
  LOAD X, line_now_y
  SET line_y, Z, X
  RTS

load_line:
  LDR Z, X
  GET X, line_pos_h, Z
  STORE line_from, X
  GET X, line_pos_l, Z
  STORE line_from + 1, X
  GET X, line_state, Z
  STORE state, X
  GET X, line_style, Z
  STORE style, X
  GET X, line_y, Z
  STORE line_now_y, X
  RTS

; Y:Z = start of line X. X does not change.
line_start:
  GET Y, line_pos_h, X
  GET Z, line_pos_l, X
  RTS

; Y:Z = its end: before the next one, but after the last letter if the text ends
line_end:
  ADI X, 1
  CALL line_start
  GET X, line_state, X
  IFEQ X, LAST, @end
  CALL previous
@end:
  RTS

; Lays out every visible line from top
lay_screen:
  LDI X, 0
  CALL load_line
  PUT line_now_y, TEXT_TOP
  LDI X, 0

; The same from line X, which is loaded. Only lines that are different are laid
; out: delta = how much longer the text got.
lay_from:
  STORE lay_index, X
@next:
  LOAD X, lay_index
  CALL store_line
  LDI X, 1
  SET line_dirty, Z, X
  LOAD X, line_now_y ; At least the first row of a line has to be visible
  IFLT X, TEXT_BOTTOM - LINE_ROWS + 2, @fits
  GOTO @full
@fits:
  LOAD X, lay_index
  IFEQ X, MAX_LINES, @full
  CALL lay_line
  LOAD X, partial
  IFEQ X, 0, @dirty
  LOADW change_from ; A line before the change can stay the same
  IFLESS2 line_next, @dirty
  LOAD X, lay_index
  ADI X, 1
  CALL line_start
  LOAD X, line_next
  EOR Y, X
  LOAD X, line_next + 1
  EOR Z, X
  IOR Y, Z
  IFNZ Y, @dirty
  LOAD Z, lay_index
  SET line_dirty, Z, Y
@dirty:
  LOAD Z, lay_index
  LOAD X, style ; It is known now
  SET line_style, Z, X
  LOAD X, left_col
  SHL X
  SHL X
  LOAD Y, left_bit
  SHR Y
  ADD X, Y
  SET line_left, Z, X
  LOAD X, line_now_y
  LOAD Y, height
  ADD X, Y
  IFLESS X, Y, @past ; A picture can end under row 255
  GOTO @y
@past:
  LDI X, $FF
@y:
  STORE line_now_y, X
  CALL next_line
  INC lay_index
  LOAD X, state
  IFNZ X, @not_same
  GOTO @compare
@not_same:
  IFEQ X, LAST, @last
@compare:
  LOAD X, partial
  IFEQ X, 0, @next
  CALL same_line
  IFEQ X, 0, @next

  ; The others only moved in the memory
  LOAD Z, lay_index
@move:
  GET X, line_pos_l, Z
  LOAD Y, delta + 1
  ADD X, Y
  SET line_pos_l, Z, X
  LDR Y, X
  GET X, line_pos_h, Z
  PSH Z
  LOAD Z, delta + 1
  POINT @carry
  JLR Y, Z
  GOTO @no_carry
@carry:
  ADI X, 1
@no_carry:
  LOAD Y, delta
  ADD X, Y
  POP Z
  SET line_pos_h, Z, X
  LOAD X, line_count
  IFSAME Z, X, @end
  ADI Z, 1
  GOTO @move
@end:
  RTS

@last:
  LOAD X, lay_index
  CALL store_line
@full:
  COPY line_count, lay_index
  PUT blank, 1
  RTS

; X is not 0 if the line that starts now is the same as before the change
same_line:
  LOADW line_from
  IFLESS2 change_to, @no
  LOAD Z, lay_index
  LOAD X, line_count
  IFLESS X, Z, @no
  GET X, line_pos_l, Z
  LOAD Y, delta + 1
  ADD X, Y
  LDI Y, 0
  PSH X
  PSH Z
  LOAD Z, delta + 1
  IFLESS X, Z, @carry
  GOTO @no_carry
@carry:
  LDI Y, 1
@no_carry:
  POP Z
  POP X
  PSH Y
  LOAD Y, line_from + 1
  EOR X, Y
  POP Y
  IFNZ X, @no
  GET X, line_pos_h, Z
  ADD X, Y
  LOAD Y, delta
  ADD X, Y
  LOAD Y, line_from
  EOR X, Y
  IFNZ X, @no
  GET X, line_state, Z
  LOAD Y, state
  EOR X, Y
  IFNZ X, @no
  LDI X, FIRST ; The style of the next paragraph is not known yet
  AND X, Y
  IFNZ X, @y
  GET X, line_style, Z
  LOAD Y, style
  EOR X, Y
  IFNZ X, @no
@y:
  GET X, line_y, Z
  LOAD Y, line_now_y
  EOR X, Y
  IFNZ X, @no
  LDI X, 1
  RTS
@no:
  LDI X, 0
  RTS

; Before a change, Y:Z = the first place that changes. If there are more changes
; at once, only the first call counts, so it has to be the first place too.
start_edit:
  LOAD X, editing
  IFNZ X, @end
  PUT editing, 1
  STOREW change_from
  COPY2 old_length, length
  LDI X, 0
  STORE change_to, X
  STORE change_to + 1, X
  LOADW change_from
  IFLESS2 top, @above
  CALL line_of
  IFEQ X, 0, @first ; A word can go back to the line before it
  SUI X, 1
@first:
  STORE edit_line, X
@end:
  RTS
@above:
  PUT editing, 2 ; There is no line at top any more
  RTS

; Y:Z = how much longer the text got
text_growth:
  LOADW length
  LOAD X, old_length
  SUB Y, X
  LOAD X, old_length + 1
  GOTO sub2

; After the change: only the lines that changed are drawn
end_edit:
  LOAD Y, editing
  PUT editing, 0
  IFEQ Y, 2, @scroll
  LOADW cursor
  IFLESS2 top, @scroll
  LOADW change_to
  IOR Y, Z
  IFNZ Y, @known
  COPY2 change_to, cursor
@known:
  CALL text_growth
  STOREW delta
  LDI Z, 0
  LDI X, 0
@clean:
  SET line_dirty, Z, X
  ADI Z, 1
  IFLT Z, MAX_LINES + 1, @clean
  STORE blank, X
  LOAD X, edit_line
  CALL load_line
  PUT partial, 1
  LOAD X, edit_line
  CALL lay_from
  PUT partial, 0
  CALL find_cursor
  IFNZ X, @all
  LDI X, 0
@next:
  STORE first_line, X
  GET Y, line_dirty, X
  IFEQ Y, 0, @skip
  CALL draw_line
@skip:
  LOAD X, first_line
  ADI X, 1
  LOAD Y, line_count
  IFLESS X, Y, @next
  LOAD X, blank
  IFEQ X, 0, @bar
  CALL draw_blank
@bar:
  CALL draw_bar
  GOTO problem
@scroll:
  CALL scroll_to_cursor
@all:
  CALL draw_lines
  GOTO @bar

; X = line of the cursor or of the place Y:Z, or line_count if it is not visible
cursor_line:
  LOADW cursor
line_of:
  STOREW asked
  LDI X, 0
@next:
  PSH X
  ADI X, 1
  CALL line_start
  GET X, line_state, X
  IFEQ X, LAST, @found
  LOAD X, asked
  IFLESS X, Y, @found
  IFSAME X, Y, @low
@more:
  POP X
  ADI X, 1
  LOAD Y, line_count
  IFLESS X, Y, @next
  RTS
@low:
  LOAD X, asked + 1
  IFLESS X, Z, @found
  GOTO @more
@found:
  POP X
  RTS

; Scrolls if the cursor is not on the screen, X is not 0 then: everything has to
; be drawn
find_cursor:
  LOADW cursor
  IFLESS2 top, scroll_to_cursor
  CALL cursor_line
  LOAD Y, line_count
  IFSAME X, Y, scroll_to_cursor
  ADI X, 1 ; Is its last row on the screen?
  GET Y, line_y, X
  IFLT Y, TEXT_BOTTOM + 1, @visible
  IFLT X, 2, @visible
  GOTO scroll_to_cursor
@visible:
  LDI X, 0
  RTS

; Scrolls until the cursor is visible, X is not 0
scroll_to_cursor: ; From a paragraph before it
  LOADW cursor
  STOREW place
  LDI X, $FE
  ADD Y, X ; 512 bytes before it
  LOAD X, cursor
  IFLESS X, Y, @start
  LOADW place
  SUI Y, 2
  CALL paragraph_start
  GOTO @from
@start:
  LDI Y, 0
  LDI Z, 0
@from:
  STOREW line_from
  PUT state, FIRST
  PUT style, 0
  LDI X, 0
@line: ; The last 8 lines are kept in the entries 0 - 7
  STORE lay_index, X
  LDI Y, 7
  AND X, Y
  CALL store_line
  CALL lay_line
  LOAD X, height
  LOAD Y, lay_index
  LDI Z, 7
  AND Y, Z
  SET line_dirty, Y, X
  LOAD X, next_state
  IFEQ X, LAST, @found
  LOADW cursor
  IFLESS2 line_next, @found
  CALL next_line
  LOAD X, lay_index
  ADI X, 1
  IFLT X, 240, @line
  LDI X, 232
  GOTO @line
@found: ; Lines above it, until about the half of the screen
  LDI Z, 0
  LOAD X, lay_index
@above:
  LDR Y, X
  PSH X
  LDI X, 7
  AND Y, X
  GET Y, line_dirty, Y
  ADD Z, Y
  POP X
  IFLT Z, 90, @more
  LOAD Y, lay_index ; Too much, except for the line itself
  IFSAME X, Y, @top
  ADI X, 1
  GOTO @top
@more:
  IFEQ X, 0, @top
  LOAD Y, lay_index
  SUB Y, X
  IFEQ Y, 7, @top
  SUI X, 1
  GOTO @above
@top:
  LDI Y, 7
  AND X, Y
  CALL load_line
  LDI X, 0
  CALL store_line
  COPY2 top, line_from
  CALL lay_screen
  LDI X, 1
  RTS

; Y:Z = place in line X that is the closest to wanted_col and wanted_bit
find_wanted:
  PSH X
  COPY wanted_col, cursor_col
  COPY wanted_bit, cursor_bit
  POP X
find_x:
  CALL render_start
@next:
  LOADW place
  IFLESS2 line_next, @more
  LOAD X, line_ended ; Before the space or the end of the line
  IFNZ X, @end
  GOTO previous
@more:
  CALL text_next
  IFEQ X, '\n', @end_line
  STOREW place
  IFLT X, UNDERLINE + 1, @code
  CALL type_width
  PSH X ; The middle of the letter counts
  SHR X
  CALL type_move
  LOAD Y, wanted_col
  IFLESS Y, X, @found
  IFSAME X, Y, @bit
  GOTO @right
@bit:
  LOAD X, type_bit
  LOAD Y, wanted_bit
  IFLESS Y, X, @found
@right:
  POP X
  LDR Y, X
  SHR Y
  SUB X, Y
  CALL type_move
  GOTO @next
@code:
  LOAD Y, type_style
  EOR X, Y
  STORE type_style, X
  GOTO @next
@found:
  POP X
  LOADW place
  GOTO previous
@end_line:
  LOADW place
@end:
  RTS

; Prepares line X for drawing or measuring
render_start:
  STORE rendered, X
  CALL load_line
  LOAD X, rendered
  GET X, line_left, X
  LDR Y, X
  SHR X
  SHR X
  STORE type_col, X
  LDI X, 3
  AND X, Y
  SHL X
  STORE type_bit, X
  LOAD X, rendered
  ADI X, 1
  CALL line_start
  STOREW line_next
  GET X, line_state, X
  LDI Y, FIRST + LAST
  AND X, Y
  STORE line_ended, X

; The same after lay_line
render_text:
  LOADW line_from
  STOREW place
  LOAD X, state
  LDI Y, FIRST
  AND X, Y
  IFEQ X, 0, @no_style
  LOADW place
  CALL text_at
  IFLT X, CODE_STYLE, @no_style
  INC2 place
@no_style:
  LOAD X, style
  LDI Y, LIST
  AND X, Y
  IFEQ X, 0, @no_list
  LOAD X, type_col
  ADI X, 2
  STORE type_col, X
@no_list:
  GOTO set_letters

;----------------------------------- Drawing ----------------------------------

draw_lines:
  INT DRAW_BEGIN
  LDI X, 0
@next:
  STORE first_line, X
  CALL draw_line
  LOAD X, first_line
  ADI X, 1
  LOAD Y, line_count
  IFLESS X, Y, @next
  CALL draw_blank
  INT DRAW_END
  RTS

draw_blank: ; Under the last line
  LOAD X, line_count
  GET X, line_y, X
  IFLT X, TEXT_BOTTOM, @fill
  RTS
@fill:
  STORE box_row, X
  LDI Y, TEXT_BOTTOM
  SUB Y, X
  STORE box_h, Y
  PUT box_col, 1
  PUT box_w, LINE_BYTES
  LDI X, FILL_WHITE
  INT DRAW_FILL
  RTS

draw_line: ; X = number
  PSH X
  CALL type_clear
  POP X
  CALL render_start
  LOAD X, style
  LDI Y, PICTURE + PAGE
  AND X, Y
  IFNZ X, draw_object
  LDI X, LINE_ROWS
  LOAD Y, type_style
  IFLT Y, LARGE, @height
  LDI X, LARGE_ROWS
@height:
  STORE height, X
  LDI X, 1
  STORE with_cursor, X
  CALL render_line
  LOAD Y, line_now_y
  LDI X, TEXT_BOTTOM
  SUB X, Y
  LOAD Y, height
  IFLESS X, Y, @cut
  LDR X, Y
@cut:
  LOAD Y, line_now_y
  GOTO type_show

; Draws the letters until line_next, with the bullet, the cursor and the
; selection if with_cursor is 1
render_line:
  LOAD X, style
  LDI Y, LIST
  AND X, Y
  IFEQ X, 0, @start
  LOAD X, state
  LDI Y, FIRST
  AND X, Y
  IFEQ X, 0, @start
  LOAD X, type_col
  SUI X, 1
  STORE type_col, X
  LDI X, FONT_ROWS
  TEXT bullet
  CALL type_blit
  INC type_col
@start:
  LDI X, 0
  STORE mark_state, X
  STORE cursor_here, X
  LOAD X, with_cursor
  IFEQ X, 0, @next
  LOAD X, selecting
  IFEQ X, 0, @next
  CALL order_marks
@next:
  LOAD X, with_cursor
  IFEQ X, 0, @letter
  LOADW place ; Is the cursor here?
  LOAD X, cursor
  EOR X, Y
  IFNZ X, @not_cursor
  LOAD X, cursor + 1
  EOR X, Z
  IFNZ X, @not_cursor
  COPY cursor_col, type_col
  COPY cursor_bit, type_bit
  LOAD X, line_ended ; It can also be the start of the next line
  IFEQ X, LAST, @cursor
  LOADW place
  IFLESS2 line_next, @cursor
  GOTO @not_cursor
@cursor:
  PUT cursor_here, 1
@not_cursor:
  LOAD X, selecting
  IFEQ X, 0, @letter
  LOADW place
  LOAD X, mark_state
  IFNZ X, @letter
  IFLESS2 mark_from, @letter
  IFLESS2 mark_to, @mark_start
  GOTO @letter
@mark_start:
  PUT mark_state, 1
  CALL pixel_before
  STORE mark_col, Y
  STORE mark_bit, Z
@letter:
  LOAD X, mark_state
  IFEQ X, 1, @maybe_end
@write:
  LOADW place
  IFLESS2 line_next, @more
  LOAD X, mark_state
  IFNZ X, @mark
@bar:
  LOAD X, cursor_here
  IFEQ X, 0, @done
  PUT cursor_here, 0
  COPY type_col, cursor_col
  COPY type_bit, cursor_bit
  LOAD X, type_col
  IFLT X, LINE_BYTES, @bar_fits
  PUT type_col, LINE_BYTES - 1
  PUT type_bit, 7
@bar_fits:
  LOAD X, height
  SUI X, 2
  TEXT cursor_glyph
  GOTO type_blit
@done:
  RTS
@more:
  CALL text_next
  STOREW place
  IFEQ X, 0, @next
  IFLT X, UNDERLINE + 1, @code
  IFEQ X, '\n', @next
  IFLT X, CODE_STYLE, @visible
  GOTO @next
@visible:
  CALL type_char
  GOTO @next
@code:
  LOAD Y, type_style
  EOR X, Y
  STORE type_style, X
  GOTO @next
@maybe_end:
  LOADW place
  IFLESS2 mark_to, @write
  CALL invert_mark
  PUT mark_state, 2
  GOTO @write
@mark:
  IFEQ X, 2, @bar
  CALL invert_mark
  GOTO @bar

; Y and Z = byte and bit of the pixel before the next letter
pixel_before:
  LOAD Y, type_col
  LOAD Z, type_bit
  IFNZ Z, @bit
  IFEQ Y, 0, @end
  SUI Y, 1
  LDI Z, 8
@bit:
  SUI Z, 1
@end:
  RTS

; Inverts from mark_col and mark_bit to the place of the next letter
invert_mark:
  LOAD X, type_col
  PSH X
  LOAD X, type_bit
  PSH X
  CALL pixel_before
  PSH Y
  PSH Z
  COPY type_col, mark_col
  COPY type_bit, mark_bit
  LOAD X, height
  SUI X, 1
  STORE type_height, X
  POP Z
  POP Y
  CALL type_invert
  POP X
  STORE type_bit, X
  POP X
  STORE type_col, X
  RTS

bullet:       .DEF 0, 0, 0, $60, $F0, $F0, $60, 0, 0
cursor_glyph: .DEF $80, $80, $80, $80, $80, $80, $80, $80, $80
              .DEF $80, $80, $80, $80, $80, $80, $80, $80, $80

draw_object:
  PUT box_col, 1 ; Its background
  PUT box_w, LINE_BYTES
  COPY box_row, line_now_y
  LDI Y, LINE_ROWS
  LOAD X, style
  LDI Z, PICTURE
  AND Z, X
  IFEQ Z, 0, @rows
  LDI Y, PICTURE_ROWS + 2
@rows:
  LOAD X, line_now_y
  LDI Z, TEXT_BOTTOM
  SUB Z, X
  IFLESS Y, Z, @fits
  LDR Y, Z
@fits:
  STORE box_h, Y
  STORE height, Y
  LDI X, FILL_WHITE
  INT DRAW_FILL
  LOAD X, style
  LDI Y, PICTURE
  AND X, Y
  IFEQ X, 0, @page
  CALL picture_name
  PUT picture_end, TEXT_BOTTOM
  LOAD X, line_now_y
  ADI X, 1
  TEXT found_name
  CALL picture_show
  IFEQ X, 0, @cursor
  CALL type_clear ; It is not there: only its name
  PUT type_style, 0
  PUT type_col, 12
  TEXT text_missing
  CALL type_text
  TEXT found_name
  CALL type_text
  GOTO @text
@page:
  PUT type_style, 0
  PUT type_col, 14
  TEXT text_page
  CALL type_text
@text:
  LDI X, LINE_ROWS
  LOAD Y, line_now_y
  CALL type_show
@cursor: ; It is in a frame if the cursor is there
  LOADW cursor
  IFLESS2 line_from, @end
  IFLESS2 line_next, @frame
  LOAD X, line_ended
  IFEQ X, LAST, @frame
@end:
  RTS
@frame:
  PUT cursor_col, 0
  PUT cursor_bit, 0
  PUT box_col, 1
  PUT box_w, LINE_BYTES
  COPY box_row, line_now_y
  COPY box_h, height
  INT DRAW_FRAME
  RTS

; found_name = the text of the paragraph at place
picture_name:
  LDI Z, 0
@next:
  STORE name_index, Z
  LOADW place
  CALL text_next
  STOREW place
  LOAD Z, name_index
  IFEQ X, '\n', @end
  IFEQ X, 0, @end
  SET found_name, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES - 1, @next
@end:
  LDI X, 0
  SET found_name, Z, X
  RTS

; The system draws the window
draw:
  CALL draw_lines
  BOX 1, 13, 38, 1
  LDI X, FILL_BLACK
  INT DRAW_FILL
  PUT shown_bar, $FF

; The buttons, those are inverted that belong to the cursor
draw_bar:
  LOADW cursor
  CALL letters_at
  SHL X
  SHL X
  SHL X
  SHL X
  STORE bar_state, X
  LOADW cursor
  CALL paragraph_style
  LDI Y, ALIGN + LARGE + LIST
  AND X, Y
  LOAD Y, bar_state
  IOR X, Y
  LOAD Y, shown_bar
  IFSAME X, Y, @end
  STORE shown_bar, X
  LDI X, 0
@next:
  STORE bar_index, X
  LDR Y, X
  GET Z, bar_masks, Y
  LOAD X, shown_bar
  AND X, Z
  GET Z, bar_values, Y
  EOR X, Z
  LDI Y, STYLE_INVERSE
  IFEQ X, 0, @style
  LDI Y, STYLE_NORMAL
@style:
  LDR X, Y
  INT SET_STYLE
  LOAD X, bar_index
  GET X, bar_starts, X
  LDI Y, 3
  INT SET_CURSOR
  LOAD X, bar_index
  SHL X
  GET Y, bar_texts, X
  ADI X, 1
  GET Z, bar_texts, X
  INT DRAW_TEXT
  LOAD X, bar_index
  ADI X, 1
  IFLT X, BUTTONS, @next
  LDI X, STYLE_NORMAL
  INT SET_STYLE
@end:
  RTS

BUTTONS = 7
bar_codes:  .DEF CODE_BOLD, CODE_UNDERLINE, LARGE, 0, CENTRE, RIGHT, LIST
bar_masks:  .DEF $10, $20, LARGE, ALIGN, ALIGN, ALIGN, LIST
bar_values: .DEF $10, $20, LARGE, 0, CENTRE, RIGHT, LIST
bar_starts: .DEF 1, 3, 5, 12, 17, 24, 31
bar_ends:   .DEF 3, 5, 11, 16, 23, 30, 36
bar_texts:
  WORD text_b
  WORD text_u
  WORD text_large
  WORD text_left
  WORD text_centre
  WORD text_right
  WORD text_list

;------------------------------------ Files -----------------------------------

new_file:
  LDI X, 0
  STORE length, X
  STORE length + 1, X
  STORE cursor, X
  STORE cursor + 1, X
  STORE gap_at, X
  STORE gap_at + 1, X
  PUT2 gap, clip

; The cursor is at the start, and everything is laid out
text_ready:
  LDI X, 0
  STORE top, X
  STORE top + 1, X
  STORE line_from, X
  STORE line_from + 1, X
  STORE selecting, X
  STORE partial, X
  STORE editing, X
  STORE style, X
  PUT state, FIRST
  LDI X, 0
  CALL store_line
  CALL skip_style
  GOTO lay_screen

load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  STORE loaded_type, X
  IFEQ X, TYPE_DOCUMENT, @known
  IFEQ X, TYPE_TEXT, @known
  PUT2 message, text_wrong
  RTS
@known:
  CALL read_start
  LOAD2 file_left
  LDI X, 64
  CALL add2
  IFLT Y, 1, @maybe ; It was more than 65535
  IFLT Y, clip >> 8, @fits
@long:
  PUT2 message, text_too_long
  RTS
@maybe:
  LOAD X, file_left
  IFNZ X, @long
@fits:
  LDI Y, 0
  LDI Z, 0
@next:
  STOREW cursor
  CALL read_byte
  IFNZ Y, @end
  LOAD Y, loaded_type
  IFEQ Y, TYPE_DOCUMENT, @write
  IFEQ X, '\n', @write ; Another text can have anything in it
  IFEQ X, KEY_TAB, @space
  IFLT X, ' ', @skip
  IFLT X, $7F, @write
  LDI X, '?'
  GOTO @write
@space:
  LDI X, ' '
@write:
  LOADW cursor
  CALL store_put
  GOTO @next
@skip:
  LOADW cursor
  GOTO @next
@end:
  COPY2 length, cursor
  COPY2 gap_at, cursor
  LDI Y, clip >> 8 ; The rest is free
  LDI Z, clip & $FF
  LOAD X, length
  SUB Y, X
  LOAD X, length + 1
  CALL sub2
  STOREW gap
  LOAD X, file_error
  IFNZ X, set_message
  LDI Y, 0
  LDI Z, 0
  CALL go_to
  CALL text_ready
  LOAD X, loaded_type
  IFEQ X, TYPE_DOCUMENT, @done
  TEXT no_name ; The text stays, this is a new document
  CALL set_name
  PUT modified, 1
@done:
  RTS

write_data:
  CALL write_start
  LDI Y, 0
  LDI Z, 0
@next:
  IFLESS2 length, @more
  GOTO write_end
@more:
  CALL text_next
  PSH Y
  LOAD Y, exporting
  IFEQ Y, 0, @write
  IFLT X, UNDERLINE + 1, @skip
  IFLT X, CODE_STYLE, @write
@skip:
  POP Y
  GOTO @next
@write:
  POP Y
  CALL write_byte
  GOTO @next

;------------------------------------ Print -----------------------------------

print:
  CALL print_start
  LDI X, 0
  STORE line_from, X
  STORE line_from + 1, X
  STORE style, X
  STORE with_cursor, X
  PUT state, FIRST
@line:
  CALL lay_line
  LOAD X, style
  LDI Y, PAGE
  AND Y, X
  IFNZ Y, @page
  LDI Y, PICTURE
  AND Y, X
  IFNZ Y, @picture
  LOAD X, height
  CALL print_need
  CALL type_clear
  COPY type_col, left_col
  COPY type_bit, left_bit
  CALL render_text
  CALL render_line
  LOAD X, height
  CALL print_line
@next:
  LOAD X, next_state
  IFEQ X, LAST, @end
  CALL next_line
  GOTO @line
@page:
  CALL print_end_page
  LDI X, 2
  CALL print_command
  CALL print_new_page
  GOTO @next
@picture:
  LOAD X, height
  CALL print_need
  CALL render_text
  CALL picture_name
  LDI X, 1
  CALL print_feed
  TEXT found_name
  CALL picture_print
  LDI X, 3
  CALL print_feed
  GOTO @next
@end:
  CALL print_end ; Everything is drawn again
  GOTO loop

.INC "store.asm"
.INC "type.asm"
.INC "print.asm"
.INC "picture.asm"
.INC "export.asm"
.INC "../Apps/filemenu.asm"
.INC "../Apps/filedata.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Print", 0, "Save as text", 0, "-", 0, "Quit", 0, 0
  .DEF "Edit", 0, "Cut", 0, "Copy", 0, "Paste", 0, "-", 0, "Select all", 0
  .DEF "-", 0, "Find...", 0, "Find next", 0, 0
  .DEF "Style", 0, "Bold", 0, "Underline", 0, "-", 0, "Large", 0, "-", 0
  .DEF "Left", 0, "Centre", 0, "Right", 0, "-", 0, "List", 0, 0
  .DEF "Insert", 0, "Picture...", 0, "Page break", 0, 0
  .DEF 0

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

text_b:      .DEF "B", 0
text_u:      .DEF "U", 0
text_large:  .DEF "Large", 0
text_left:   .DEF "Left", 0
text_centre: .DEF "Centre", 0
text_right:  .DEF "Right", 0
text_list:   .DEF "List", 0

text_new:      .DEF "New document", 0
text_save_as:  .DEF "Save it with this name:", 0
text_discard:  .DEF "The document is not saved.\nContinue without saving it?", 0
text_find:     .DEF "Find this text:", 0
text_nothing:  .DEF "It is not in the text.", 0
text_full:     .DEF "The document is full.", 0
text_too_long: .DEF "This file is too long.", 0
text_wrong:    .DEF "This file is not a text.", 0
text_no_space: .DEF "There is no space for the swap\nfile on drive C.", 0
text_long:     .DEF "This is too long to copy.", 0
text_folder:   .DEF "A picture of Paint has to be\nin the folder of the\ndocument.", 0
text_missing:  .DEF "Picture is missing: ", 0
text_page:     .DEF "- - - Page break - - -", 0
name_temporary: .DEF "Write new file", 0

find_text:  .DEF 0
            .RES NAME_BYTES - 1

;------------------------------------ Data ------------------------------------

found_name: .RES NAME_BYTES

shift:         .RES 1
selecting:     .RES 1
between:       .RES 1
letter:        .RES 1
first_line:    .RES 1
last_line:     .RES 1
line_count:    .RES 1
edit_line:     .RES 1
editing:       .RES 1
next_event:    .RES 3
partial:       .RES 1
blank:         .RES 1
lay_index:     .RES 1
state:         .RES 1
style:         .RES 1
line_now_y:    .RES 1
height:        .RES 1
next_state:    .RES 1
next_style:    .RES 1
left_col:      .RES 1
left_bit:      .RES 1
width_col:     .RES 1
width_bit:     .RES 1
has_break:     .RES 1
break_style:   .RES 1
changed_align: .RES 1
found_style:   .RES 1
old_style:     .RES 1
new_style:     .RES 1
wanted_style:  .RES 1
changed:       .RES 1
cutting:       .RES 1
find_index:    .RES 1
wanted_col:    .RES 1
wanted_bit:    .RES 1
cursor_col:    .RES 1
cursor_bit:    .RES 1
cursor_here:   .RES 1
with_cursor:   .RES 1
mark_state:    .RES 1
mark_col:      .RES 1
mark_bit:      .RES 1
rendered:      .RES 1
line_ended:    .RES 1
name_index:    .RES 1
bar_state:     .RES 1
shown_bar:     .RES 1
bar_index:     .RES 1
loaded_type:   .RES 1
exporting:     .RES 1 ; Type of the file, or 0

program_end:
  .RES STORE_LIMIT - program_end ; An error here means that it is too long
  .ORG program_end

.INC "store_start.asm"
