; Help - The documentation of Studio08
;
; Every topic is a text in Desk08\Studio\Topics. The first character of a line is:
;
;   =   A heading, "= NAME - What it does" also belongs to the index
;   >   A link: the name of a topic or a word from the index
;   |   An example, Copy example keeps it for Studio
;
; The file Index has 64 bytes for each word, sorted: the word (28), the topic (28)
; and the number of the line (4), with spaces after them. Manual/make.sh makes it.

.INC "studio08.asm"

ROWS      = 19
NONE      = $FF
SCROLL    = 3  ; Lines for Up and Down
BAR_COL   = 38 ; The arrows for the mouse
PAST      = 8  ; Topics for Back
PAST_SIZE = NAME_BYTES + 2
MAX_LINES = 254

RECORD_TOPIC = 28
RECORD_LINE  = 56

from = words
row_widths = bytes

  APP 0, APP_NO_FILES
  .DEF %00000000, %00000000, %00000000
  .DEF %00000011, %11111111, %11000000
  .DEF %00001100, %00000000, %00110000
  .DEF %00010000, %01111110, %00001000
  .DEF %00100000, %11000011, %00000100
  .DEF %01000001, %10000001, %10000010
  .DEF %01000001, %10000001, %10000010
  .DEF %01000000, %00000001, %10000010
  .DEF %01000000, %00000011, %00000010
  .DEF %01000000, %00001110, %00000010
  .DEF %01000000, %00011000, %00000010
  .DEF %01000000, %00011000, %00000010
  .DEF %01000000, %00011000, %00000010
  .DEF %01000000, %00000000, %00000010
  .DEF %01000000, %00011000, %00000010
  .DEF %00100000, %00011000, %00000100
  .DEF %00010000, %00000000, %00001000
  .DEF %00001100, %00000000, %00110000
  .DEF %00000011, %11111111, %11000000
  .DEF %00000000, %00000000, %00000000
  APP_BEGIN

  CALL glyph_start
  COPY has_tint, tint_on
  LDI X, 0
  STORE past_count, X
  STORE topic, X
  STORE lines, X
  STORE top, X
  STORE searched, X
  PUT chosen, NONE
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN

  LOAD X, shell_return ; Studio gives the word
  IFEQ X, 0, contents
  LOAD X, input_text
  IFEQ X, 0, contents
  CALL lookup
  IFNZ X, go
  CALL nothing_about
contents:
  TEXT name_contents
go_to_name: ; The topic with the name at Y:Z
  STOREW from
  LDI X, 0
@next:
  STORE index, X
  LOADW from
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM Y
  LOAD X, index
  SET found_topic, X, Y
  ADI X, 1
  IFLT X, NAME_BYTES, @next
  PUT found_line, 0

go: ; To found_topic, found_line
  CALL keep_past
  CALL open_topic
  IFEQ X, 0, @opened
  TEXT text_missing
  LDI X, 0
  INT ASK
  LOAD X, topic
  IFEQ X, 0, quit ; There is nothing to show
  GOTO loop
@opened:
  LOAD X, found_line
  CALL set_top
  CALL first_link
  TEXT window
  INT WINDOW_REDRAW

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop
quit:
  RTS

menu: ; Menu Y, item Z
  IFEQ Y, 1, @search
  IFEQ Z, 0, contents
  IFEQ Z, 1, @words
  IFEQ Z, 3, copy_example
  GOTO quit
@words:
  TEXT name_words
  GOTO go_to_name
@search:
  IFEQ Z, 0, find_word
  IFEQ Z, 1, find_text
  IFEQ Z, 2, find_next
  GOTO back

key: ; Y = key
  IFEQ Y, KEY_ESCAPE, quit
  IFEQ Y, KEY_BACKSPACE, back
  IFEQ Y, KEY_ENTER, follow
  IFEQ Y, KEY_RIGHT, next_link
  IFEQ Y, KEY_TAB, next_link
  IFEQ Y, KEY_LEFT, previous_link
  IFEQ Y, KEY_F1, contents
  IFEQ Y, 'F' - $40, find_text
  LOAD X, top
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_HOME, @home
  IFEQ Y, KEY_END, @end
  GOTO loop
@down:
  ADI X, SCROLL
  GOTO scroll
@up:
  LDI Z, SCROLL
  GOTO @before
@page_down:
  ADI X, ROWS - 1
  GOTO scroll
@page_up:
  LDI Z, ROWS - 1
@before:
  IFLESS X, Z, @home
  SUB X, Z
  GOTO scroll
@home:
  LDI X, 0
  GOTO scroll
@end:
  LOAD X, lines

scroll: ; To line X, it can be too much
  LOAD Y, top
  PSH Y
  CALL set_top
  POP Y
  LOAD X, top
  IFSAME X, Y, loop
  CALL first_link
show_loop:
  CALL show
  GOTO loop

; top = X, but the end of the text is at the bottom of the window. No line is
; over 254, so X does not start again from 0.
set_top:
  LDI Y, 0
  LOAD Z, lines
  IFLT Z, ROWS, @limit
  LDR Y, Z
  SUI Y, ROWS
@limit:
  IFLESS X, Y, @ready
  LDR X, Y
@ready:
  STORE top, X
  RTS

click: ; Column Y, row Z
  IFEQ Y, BAR_COL, @bar
  IFLT Z, FIRST_ROW, loop
  SUI Z, FIRST_ROW
  LOAD X, top
@row:
  IFLT Z, ROW_HEIGHT, @found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  GOTO @row
@found:
  LOAD Y, lines
  IFLESS X, Y, @line
  GOTO loop
@line:
  STORE new_line_number, X
  CALL line_type
  IFEQ X, '>', @link
  GOTO loop
@link:
  COPY chosen, new_line_number
  CALL show
  GOTO follow
@bar: ; The upper half goes up
  LDI Y, KEY_PAGE_UP
  IFLT Z, 88, key
  LDI Y, KEY_PAGE_DOWN
  GOTO key

;------------------------------------ Links -----------------------------------

; chosen = the first link in the window, or NONE
first_link:
  LOAD X, top
@next:
  LOAD Y, lines
  IFLESS X, Y, @there
@none:
  LDI X, NONE
  GOTO @set
@there:
  LOAD Y, top
  LDR Z, X
  SUB Z, Y
  IFLT Z, ROWS, @visible
  GOTO @none
@visible:
  STORE new_line_number, X
  CALL line_type
  LDR Y, X
  LOAD X, new_line_number
  IFEQ Y, '>', @set
  ADI X, 1
  GOTO @next
@set:
  STORE chosen, X
  RTS

next_link:
  LOAD X, chosen
  IFLT X, NONE, @after
  LOAD X, top
  SUI X, 1
@after:
  ADI X, 1
  LOAD Y, lines
  IFLESS X, Y, @there
  GOTO loop
@there:
  STORE new_line_number, X
  CALL line_type
  LDR Y, X
  LOAD X, new_line_number
  IFEQ Y, '>', choose
  GOTO @after

previous_link:
  LOAD X, chosen
  IFLT X, NONE, @before
  LOAD X, top
@before:
  IFEQ X, 0, loop
  SUI X, 1
  STORE new_line_number, X
  CALL line_type
  LDR Y, X
  LOAD X, new_line_number
  IFEQ Y, '>', choose
  GOTO @before

choose: ; The link in line X, it has to be in the window
  STORE chosen, X
  LOAD Y, top
  IFLESS X, Y, @scroll
  SUB X, Y
  IFLT X, ROWS, show_loop
  LOAD X, chosen
  SUI X, ROWS - 1
@scroll:
  CALL set_top
  GOTO show_loop

follow:
  LOAD X, chosen
  IFEQ X, NONE, loop
  CALL line_start
  LDI X, 2 ; After "> "
  CALL add2
  STOREW from
  LDI Z, 0
@next:
  STORE index, Z
  LOADW from
  LOAD X, index
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  LOAD Z, index
  IFEQ X, '\n', @end
  SET link_text, Z, X
  ADI Z, 1
  IFLT Z, RECORD_TOPIC, @next
@end:
  LDI X, 0
  SET link_text, Z, X
  TEXT link_text
  CALL lookup_this
  IFNZ X, go
  CALL nothing_about
  GOTO loop

;----------------------------------- History ----------------------------------

; Keeps the topic and its place for Back, the oldest one is lost if there are too
; many
keep_past:
  LOAD X, topic
  IFEQ X, 0, @end
  LOAD X, past_count
  IFLT X, PAST, @free
  LDI Z, 0
@move:
  GET X, past + PAST_SIZE, Z
  SET past, Z, X
  ADI Z, 1
  IFLT Z, PAST_SIZE * (PAST - 1), @move
  DEC past_count
@free:
  CALL past_place
  LDI Y, 0
@name:
  GET X, topic, Y
  SET past, Z, X
  ADI Y, 1
  ADI Z, 1
  IFLT Y, NAME_BYTES, @name
  LOAD X, top
  SET past, Z, X
  ADI Z, 1
  LOAD X, chosen
  SET past, Z, X
  INC past_count
@end:
  RTS

past_place: ; Z = place of past_count
  LOAD X, past_count
  LDI Z, 0
@next:
  IFEQ X, 0, @end
  ADI Z, PAST_SIZE
  SUI X, 1
  GOTO @next
@end:
  RTS

back:
  LOAD X, past_count
  IFEQ X, 0, loop
  DEC past_count
  CALL past_place
  LDI Y, 0
@name:
  GET X, past, Z
  SET found_topic, Y, X
  ADI Y, 1
  ADI Z, 1
  IFLT Y, NAME_BYTES, @name
  GET X, past, Z
  STORE found_line, X
  ADI Z, 1
  GET X, past, Z
  STORE new_line_number, X
  CALL open_topic
  IFNZ X, loop
  LOAD X, found_line
  CALL set_top
  COPY chosen, new_line_number
  TEXT window
  INT WINDOW_REDRAW
  GOTO loop

;------------------------------------ Search ----------------------------------

find_word:
  PUT input_text, 0
  TEXT text_word
  INT INPUT
  IFEQ X, 0, loop
  LOAD X, input_text
  IFEQ X, 0, loop
  CALL lookup
  IFNZ X, go
  CALL nothing_about
  GOTO loop

nothing_about:
  TEXT text_nothing
  LDI X, 0
  INT ASK
  RTS

find_text:
  LDI Z, 0
@copy:
  GET X, searched, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @copy
  TEXT text_text
  INT INPUT
  IFEQ X, 0, loop
  LDI Z, 0
@keep:
  GET X, input_text, Z
  SET searched, Z, X
  ADI Z, 1
  IFLT Z, INPUT_LENGTH + 1, @keep
  LOAD X, top
  GOTO search
find_next:
  LOAD X, top
  ADI X, 1

; The first line from X that contains searched, then from the start
search:
  STORE new_line_number, X
  LOAD X, searched
  IFEQ X, 0, find_text
  LOAD X, lines
  STORE left_lines, X
@line:
  LOAD X, left_lines
  IFEQ X, 0, @nothing
  SUI X, 1
  STORE left_lines, X
  LOAD X, new_line_number
  LOAD Y, lines
  IFLESS X, Y, @inside
  LDI X, 0
  STORE new_line_number, X
@inside:
  CALL line_start
  STOREW from
@place: ; Is it at from?
  LDI X, 0
@letter:
  STORE index, X
  LOADW from
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  CALL capital
  LDR Y, X
  LOAD Z, index
  GET X, searched, Z
  IFEQ X, 0, @found
  CALL capital
  IFSAME X, Y, @same
  IFEQ Z, 0, @first
@no:
  INC2 from
  GOTO @place
@first:
  IFEQ Y, '\n', @line_end
  GOTO @no
@line_end:
  INC new_line_number
  GOTO @line
@same:
  LDR X, Z
  ADI X, 1
  GOTO @letter
@found:
  LOAD X, new_line_number
  STORE top, X ; It is the first line, even at the end
  CALL first_link
  GOTO show_loop
@nothing:
  TEXT text_not_here
  LDI X, 0
  INT ASK
  GOTO loop

capital: ; X, no other register changes except M and N
  IFLT X, 'a', @end
  IFLT X, 'z' + 1, @small
@end:
  RTS
@small:
  SUI X, 32
  RTS

; Looks for input_text in the index: found_topic, found_line. X is 0 if there is
; no word that starts with it.
lookup:
  TEXT input_text
lookup_this: ; The text at Y:Z
  STORE @wanted + 1, Y
  STORE @wanted + 3, Z
  PUT match, 0
  CALL help_folder
  IFNZ X, @end
  TEXT name_index
  INT FILE_OPEN
  IFNZ X, @end
@sector:
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  LDI Y, line_bits >> 8
  LDI Z, 0
@record: ; It does not go over the end of a page
  STORE @letter + 1, Y
  STORE @letter + 3, Z
  LDI Z, 0
@next:
@wanted:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  LDI O, 0
  IFEQ X, 0, @matched
  CALL capital
  LDR Y, X
  CALL @letter
  CALL capital
  IFSAME X, Y, @same
@different:
  LOAD Y, @letter + 1
  LOAD Z, @letter + 3
  ADI Z, 64
  IFNZ Z, @record
  ADI Y, 1
  IFEQ Y, (line_bits >> 8) + 2, @sector
  GOTO @record
@same:
  ADI Z, 1
  IFLT Z, RECORD_TOPIC, @next
  GOTO @different
@letter:
  LDI M, 0 ; Patched
  LDI N, 0
  ADD N, Z
  LDM X
  RTS
@matched: ; 2: the same word, 1: only its start
  LDI Y, 1
  CALL @letter
  IFEQ X, ' ', @space
  GOTO @level
@space:
  ADI Z, 1
  CALL @letter
  IFEQ X, ' ', @exact
  GOTO @level
@exact:
  LDI Y, 2
@level:
  LOAD X, match
  IFLESS X, Y, @better
  GOTO @different
@better:
  STORE match, Y
  LDI Z, RECORD_TOPIC
  LDI Y, 0
@topic:
  CALL @letter
  SET found_topic, Y, X
  ADI Z, 1
  ADI Y, 1
  IFLT Y, NAME_BYTES, @topic
@trim: ; The spaces after it
  SUI Y, 1
  LDI X, 0
  SET found_topic, Y, X
  LDR Z, Y
  SUI Z, 1
  GET X, found_topic, Z
  IFEQ X, ' ', @trim
  LDI Z, RECORD_LINE
  LDI Y, 0
@digit:
  CALL @letter
  SUI X, '0'
  IFLT X, 10, @add
  STORE found_line, Y
  LOAD X, match
  IFLT X, 2, @different
@end:
  LOAD X, match
  RTS
@add:
  SHL Y ; * 10
  PSH Y
  SHL Y
  SHL Y
  ADD Y, X
  POP X
  ADD Y, X
  ADI Z, 1
  GOTO @digit

;------------------------------------ Topics ----------------------------------

studio_folder: ; X = FILE_...
  INT DOS_HOME
  TEXT name_studio
  INT FOLDER_OPEN
  RTS

help_folder:
  CALL studio_folder
  IFNZ X, @end
  TEXT name_topics
  INT FOLDER_OPEN
@end:
  RTS

; Loads found_topic, X is not 0 if it is not possible
open_topic:
  CALL help_folder
  IFNZ X, @end
  TEXT found_topic
  INT FILE_OPEN
  IFNZ X, @end
  LOAD X, FILE_SIZE
  IFNZ X, @end
  LOAD X, FILE_SIZE + 1
  IFLT X, TEXT_PAGES - 1, @fits
  LDI X, FILE_DENIED
@end:
  RTS
@fits:
  PUT IO_ADDR_H, text >> 8
  PUT IO_ADDR_L, 0
  LDI X, TEXT_PAGES / 2
  INT FILE_READ
  IFNZ X, @end
  LDI Z, 0
@name:
  GET X, found_topic, Z
  SET topic, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name

  ; Where the lines start. There is a 0 after the last one.
  LOAD2 FILE_SIZE + 1
  ADI Y, text >> 8
  LDR M, Y
  LDR N, Z
  LDI X, '\n'
  STM X
  LDI O, 1
  LDI X, 0
  STM X
  LDI O, 0
  TEXT text
@line: ; Line X starts at Y:Z
  STORE lines, X
  IFEQ X, MAX_LINES, @ready
  SET starts_high, X, Y
  SET starts_low, X, Z
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @ready
@letter:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFEQ X, '\n', @line_end
  GOTO @letter
@line_end:
  INC lines
  GOTO @line
@ready:
  LDI X, 0
  RTS

line_start: ; Y:Z = line X
  GET Y, starts_high, X
  GET Z, starts_low, X
  RTS

line_type: ; X = first character of line X
  CALL line_start
  LDR M, Y
  LDR N, Z
  LDM X
  RTS

; The next example from the top of the window -> the file Clipboard
copy_example:
  LOAD X, top
@find:
  LOAD Y, lines
  IFLESS X, Y, @there
  TEXT text_no_example
  GOTO @message
@there:
  STORE new_line_number, X
  CALL line_type
  LDR Y, X
  LOAD X, new_line_number
  IFEQ Y, '|', @found
  ADI X, 1
  GOTO @find
@found:
  CALL studio_folder
  IFNZ X, @problem
  TEXT name_clipboard
  INT FILE_DELETE
  LDI X, TYPE_TEXT
  TEXT name_clipboard
  INT FILE_CREATE
  IFNZ X, @problem
  CALL write_start
@line:
  LOAD X, new_line_number
  LOAD Y, lines
  IFLESS X, Y, @inside
  GOTO @end
@inside:
  CALL line_type
  IFEQ X, '|', @copy
@end:
  CALL write_end
  PSH X
  INT FILE_CLOSE
  POP Y
  IOR X, Y
  IFNZ X, @problem
  TEXT text_copied
  GOTO @message
@problem:
  TEXT text_disk
@message:
  LDI X, 0
  INT ASK
  GOTO loop
@copy:
  LOAD X, new_line_number
  CALL line_start
@letter:
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  LDR M, Y
  LDR N, Z
  LDM X
  CALL write_byte
  IFEQ X, '\n', @copied
  GOTO @letter
@copied:
  INC new_line_number
  GOTO @line

;----------------------------------- Drawing ----------------------------------

draw: ; The window is white now
  LDI Z, 0
  LDI X, 0
@clear:
  SET row_widths, Z, X
  ADI Z, 1
  IFLT Z, ROWS, @clear
  LDI X, BAR_COL
  LDI Y, 2
  INT SET_CURSOR
  LDI X, CHAR_UP
  INT DRAW_CHAR
  LDI X, BAR_COL
  LDI Y, 164
  INT SET_CURSOR
  LDI X, CHAR_DOWN
  INT DRAW_CHAR

show:
  INT DRAW_BEGIN
  LDI X, 0
  STORE with_cursor, X
  STORE left, X
@row:
  STORE row, X
  CALL draw_row
  LOAD X, row
  ADI X, 1
  IFLT X, ROWS, @row
  INT DRAW_END
  RTS

draw_row:
  PUT tint_on, 0
  LOAD Y, top
  LOAD X, row
  ADD X, Y
  STORE drawn_line, X
  LDI Z, 0
  LOAD Y, lines
  IFLESS X, Y, @there
  STORE kind, Z
  GOTO @end
@there:
  CALL line_start
  STOREW from
  LDR M, Y
  LDR N, Z
  LDM X
  STORE kind, X
  LDI Y, 1 ; The mark is not shown
  IFEQ X, '|', @example
  LDI Y, 2
  IFEQ X, '=', @skip
  LDI Y, 0
  GOTO @skip
@example:
  COPY tint_on, has_tint
@skip:
  STORE index, Y
  LDI Z, 0
@letter:
  STORE length, Z
  LOADW from
  LOAD X, index
  CALL add2
  LDR M, Y
  LDR N, Z
  LDM X
  LOAD Z, length
  IFEQ X, '\n', @end
  SET line_text, Z, X
  INC index
  ADI Z, 1
  IFLT Z, COLUMNS, @letter
@end:
  STORE shown_length, Z
  LDI X, line_text >> 8
  CALL draw_line
  LOAD X, kind
  IFEQ X, '=', @heading
  IFEQ X, '>', @link
  RTS
@heading: ; With a line under it
  CALL @box
  LOAD X, box_row
  ADI X, ROW_HEIGHT - 1
  STORE box_row, X
  PUT box_h, 1
  LDI X, FILL_BLUE
  INT DRAW_FILL
  RTS
@link:
  LOAD X, has_tint
  IFEQ X, 0, @done
  CALL is_marked
  IFNZ X, @done
  CALL @box
  LDI X, TINT_WORD
  INT DRAW_TINT
@done:
  RTS
@box:
  PUT box_col, FIRST_COL
  COPY box_row, line_row
  LOAD X, row
  GET X, row_widths, X
  STORE box_w, X
  PUT box_h, ROW_HEIGHT
  RTS

is_marked: ; X is not 0 if row is the chosen link
  LOAD X, drawn_line
  LOAD Y, chosen
  IFSAME X, Y, @yes
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS

.INC "code.asm"
.INC "../Office08/stream.asm"
.INC "../Office08/words.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, topic, draw, 0

menus:
  .DEF "Help", 0, "Contents     F1", 0, "All words", 0, "-", 0
  .DEF "Copy example", 0, "-", 0, "Quit        Esc", 0, 0
  .DEF "Search", 0, "Word...", 0, "In this topic...", 0, "Next", 0, "-", 0
  .DEF "Back", 0, 0
  .DEF 0

name_studio:    .DEF "Studio", 0
name_topics:    .DEF "Topics", 0
name_index:     .DEF "Index", 0
name_clipboard: .DEF "Clipboard", 0
name_contents:  .DEF "Contents", 0
  .RES NAME_BYTES - 9
name_words:     .DEF "Words", 0
  .RES NAME_BYTES - 6

text_word:       .DEF "Word:", 0
text_text:       .DEF "Text in this topic:", 0
text_nothing:    .DEF "There is no help for this\nword.", 0
text_not_here:   .DEF "It is not in this topic.", 0
text_missing:    .DEF "The help files are not on\nthe disk.", 0
text_no_example: .DEF "There are no more examples\nin this topic.", 0
text_copied:     .DEF "Copied. Use Paste lines in\nStudio.", 0
text_disk:       .DEF "It cannot be copied, the\ndisk may be full.", 0

;------------------------------------ Data ------------------------------------

has_tint:   .RES 1
top:        .RES 1
lines:      .RES 1
chosen:     .RES 1 ; Line of a link, or NONE
drawn_line: .RES 1
kind:       .RES 1
length:     .RES 1
index:      .RES 1
left_lines: .RES 1
match:      .RES 1
found_line: .RES 1
past_count: .RES 1
new_line_number: .RES 1

topic:       .RES NAME_BYTES
found_topic: .RES NAME_BYTES
searched:    .RES INPUT_LENGTH + 1
link_text:   .RES RECORD_TOPIC + 1
past:        .RES PAST_SIZE * PAST

.INC "code_start.asm"

pages:
  .ORG ((pages + $FF) >> 8) * $100
starts_high: .RES 256
starts_low:  .RES 256
line_text:   .RES 256
text:
TEXT_PAGES = (line_bits - text) >> 9 << 1
