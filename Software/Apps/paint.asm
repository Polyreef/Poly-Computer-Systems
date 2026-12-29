; Paint - Draws pictures in Desk08
;
; The picture is black and white on both models: 256x160 pixels, 1 bit for each.
; Every tool changes the picture in the memory with put, which remembers the
; changed columns of each row, and flush draws only those on the screen.
;
; undo_picture is the picture before the last change. Only the changed rows are
; copied.
;
; A picture file is the number of columns (32) and rows (160), then the rows, 32
; bytes each: 1 = black, 0 = white.

.INC "../Desk08/desk08.asm"

canvas       = $7000 ; 8 rows on a page. The 2 bytes before it are for the file.
undo_picture = $8400
UNDO_PAGES   = (undo_picture - canvas) >> 8

; Filled bytes, their neighbours are not checked yet: a ring of 256 addresses, and
; the new pixels in them
queue_high = $9800
queue_low  = $9900
queue_bits = $9A00
QUEUE_MAX  = 250 ; A byte can add 4 more

dirty_min = $9B00 ; First and last changed column of each row
dirty_max = $9C00 ; Nothing has changed if the first is NO_COLUMN
swatch    = $9D00 ; Picture of a pattern
pick_memory = $9E00

COLUMNS    = 32
ROWS       = 160
FILE_BYTES = COLUMNS * ROWS + 2
NO_COLUMN  = $FF

DOCUMENT_TYPE = TYPE_PICTURE
DOCUMENT_TYPE_2 = DOCUMENT_TYPE

OP_NOP   = $00 ; For the patches
OP_NOT_X = $2D
OP_NOT_Y = $2E

; Places in the window
CANVAS_COL = 6
CANVAS_ROW = 4
TOOLS_ROW  = 4
INKS_ROW   = 84
SIZE       = 18 ; Rows of a tool or a pattern, with the space after it
SAMPLE_ROW = 142
STATUS_ROW = 166

; The same on the screen, in pixels
SCREEN_X = CANVAS_COL * 8
SCREEN_Y = 12 + TITLE_HEIGHT + CANVAS_ROW

PENCIL = 0
BRUSH  = 1
ERASER = 2
LINE   = 3
FRAME  = 4
FILLED = 5
CIRCLE = 6
FILL   = 7
TOOLS  = 8

INKS  = 6
WHITE = 5

; Fills the byte at Y:Z from the pixels in fill_bits, if that is possible
.MAC FILL_TRY colour
  LDR M, Y
  LDR N, Z
  LDM X
colour:
  NOP ; Patched
  LOAD O, fill_bits
  AND X, O
  LDI O, 0
  IFEQ X, 0, @cannot
  CALL fill_byte
@cannot:
.CAM

; addr = 1 if X < Y, or -1
.MAC PUT_STEP addr
  LDI Z, 1
  POINT @up
  JLR X, Y
  LDI Z, $FF
@up:
  STORE addr, Z
.CAM

  APP 0, TYPE_PICTURE
  .DEF $00, $00, $30
  .DEF $00, $00, $48
  .DEF $00, $00, $90
  .DEF $00, $01, $20
  .DEF $00, $02, $40
  .DEF $00, $04, $80
  .DEF $00, $09, $00
  .DEF $07, $EF, $00
  .DEF $18, $1F, $00
  .DEF $23, $1E, $40
  .DEF $43, $0C, $20
  .DEF $40, $00, $10
  .DEF $4C, $01, $90
  .DEF $4C, $01, $90
  .DEF $40, $00, $10
  .DEF $21, $8C, $20
  .DEF $11, $8C, $40
  .DEF $0C, $01, $80
  .DEF $03, $FE, $00
  .DEF $00, $00, $00
  APP_BEGIN

  LDI X, 0
  STORE tool, X
  STORE ink, X
  STORE xor_mode, X
  STORE dotted, X
  STORE wide, X
  CALL clear_dirty
  CALL start_files

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, @menu
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop
@menu:
  IFEQ Y, 0, file_menu
  IFEQ Z, 0, undo
  IFEQ Z, 1, invert
  GOTO clear

key:
  IFEQ Y, 'u', undo
  IFEQ Y, 'U', undo
  IFEQ Y, KEY_BACKSPACE, undo
  SUI Y, '1' ; 1 - 8: tools
  IFLT Y, TOOLS, @tool
  GOTO loop
@tool:
  LDR X, Y
  CALL select_tool
  GOTO loop

click: ; Column Y, row Z
  IFLT Y, CANVAS_COL, palette
  SUI Y, CANVAS_COL
  IFLT Y, COLUMNS, @column
  GOTO loop
@column:
  SUI Z, CANVAS_ROW
  IFLT Z, ROWS, @start
  GOTO loop
@start:
  LOAD X, click_x + 1 ; The high byte is not needed, 0 - 255 is left
  SUI X, SCREEN_X
  STORE start_x, X
  STORE shown_x, X
  STORE start_y, Z
  STORE shown_y, Z
  CALL begin_change
  LOAD X, tool
  CALL use_ink
  LOAD X, tool
  IFEQ X, FILL, fill
  IFLT X, LINE, freehand
  GOTO shape

; Clicks on the left side: 2 tools or patterns in a row
palette:
  IFEQ Y, 0, loop
  SUI Y, 1
  IFLT Y, 4, @column
  GOTO loop
@column:
  SHR Y
  LDI X, 0
  IFLT Z, TOOLS_ROW, loop
  IFLT Z, INKS_ROW, @tools
  SUI Z, INKS_ROW
  CALL @divide
  IFLT X, INKS, @ink
  GOTO loop
@ink:
  CALL select_ink
  GOTO loop
@tools:
  SUI Z, TOOLS_ROW
  CALL @divide
  IFLT X, TOOLS, @tool
  GOTO loop
@tool:
  CALL select_tool
  GOTO loop
@divide: ; X = Z / SIZE * 2 + Y
  IFLT Z, SIZE, @divided
  SUI Z, SIZE
  ADI X, 2
  GOTO @divide
@divided:
  ADD X, Y
  RTS

;------------------------------------ Mouse -----------------------------------

; now_x, now_y = the pixel of the picture under the mouse, or the nearest one.
; held is not 0 if the button is down.
read_mouse:
  LOAD X, mouse_buttons ; Before the position, so the last one is not lost
  LDI Y, BUTTON_LEFT
  AND X, Y
  STORE held, X
  LDI X, $80 ; An interrupt could change the position between the 3 bytes
  SIR X
  LOAD2 mouse_x
  LOAD X, mouse_row
  PSH X
  LDI X, 0
  SIR X
  IFNZ Y, @right_half
  LDI X, 0
  IFLT Z, SCREEN_X, @x
  LDR X, Z
  SUI X, SCREEN_X
  GOTO @x
@right_half:
  LDI X, 255
  IFLT Z, SCREEN_X, @inside
  GOTO @x
@inside:
  LDR X, Z
  SUI X, SCREEN_X ; + 256
@x:
  STORE now_x, X
  POP Z
  LDI X, 0
  IFLT Z, SCREEN_Y, @y
  LDR X, Z
  SUI X, SCREEN_Y
  IFLT X, ROWS, @y
  LDI X, ROWS - 1
@y:
  STORE now_y, X
  RTS

; X is 0 if the mouse is still at shown_x, shown_y
mouse_moved:
  LOAD X, now_x
  LOAD Y, shown_x
  EOR X, Y
  LOAD Y, now_y
  LOAD Z, shown_y
  EOR Y, Z
  IOR X, Y
  RTS

take_mouse:
  LOAD X, now_x
  STORE shown_x, X
  LOAD X, now_y
  STORE shown_y, X
  RTS

;------------------------------------ Tools -----------------------------------

; Pencil, brush and eraser: lines between the positions of the mouse
freehand:
  IFEQ X, PENCIL, @start
  PUT wide, 1
@start:
  LOAD X, start_x
  STORE now_x, X
  LOAD X, start_y
  STORE now_y, X
  PUT held, 1
@draw:
  LOAD X, shown_x
  STORE line_x, X
  LOAD X, shown_y
  STORE line_y, X
  LOAD X, now_x
  STORE to_x, X
  LOAD X, now_y
  STORE to_y, X
  CALL line
  CALL take_mouse
  CALL flush
@wait:
  LOAD X, held
  IFEQ X, 0, @end
  CALL read_mouse
  CALL mouse_moved
  IFNZ X, @draw
  GOTO @wait
@end:
  PUT wide, 0
  GOTO loop

; Line, box and circle: a dotted one follows the mouse until the button is
; released. It inverts the pixels, so drawing it again removes it.
shape:
  LDI X, 1
  STORE xor_mode, X
  STORE dotted, X
  CALL draw_shape
@next:
  CALL flush
@wait:
  CALL read_mouse
  CALL mouse_moved
  IFNZ X, @moved
  LOAD X, held
  IFNZ X, @wait
  CALL draw_shape
  LDI X, 0
  STORE xor_mode, X
  STORE dotted, X
  CALL draw_shape
  CALL flush
  GOTO loop
@moved:
  CALL draw_shape
  CALL take_mouse
  CALL draw_shape
  GOTO @next

; From start_x, start_y to shown_x, shown_y
draw_shape:
  LOAD X, tool
  IFEQ X, CIRCLE, circle
  IFEQ X, LINE, @line
  IFEQ X, FRAME, @frame
  LOAD X, dotted
  IFEQ X, 0, filled_box
@frame:
  CALL @top
  LOAD X, shown_x
  STORE line_x, X
  LOAD X, start_y
  STORE line_y, X
  CALL @to_shown
  LOAD X, start_x
  STORE line_x, X
  LOAD X, shown_y
  STORE line_y, X
  CALL @to_shown
  CALL @from_start
  LOAD X, start_x
  STORE to_x, X
  LOAD X, shown_y
  STORE to_y, X
  GOTO line
@top:
  CALL @from_start
  LOAD X, shown_x
  STORE to_x, X
  LOAD X, start_y
  STORE to_y, X
  GOTO line
@line:
  CALL @from_start
@to_shown:
  LOAD X, shown_x
  STORE to_x, X
  LOAD X, shown_y
  STORE to_y, X
  GOTO line
@from_start:
  LOAD X, start_x
  STORE line_x, X
  LOAD X, start_y
  STORE line_y, X
  RTS

; X = distance of X and Y
distance:
  POINT @less
  JLR X, Y
  SUB X, Y
  RTS
@less:
  SUB Y, X
  LDR X, Y
  RTS

; A line from line_x, line_y to to_x, to_y. One step is one pixel in the longer
; direction.
line:
  LOAD X, line_x
  LOAD Y, to_x
  PUT_STEP step_x
  CALL distance
  STORE minor, X
  LOAD X, line_y
  LOAD Y, to_y
  PUT_STEP step_y
  CALL distance
  LOAD Y, minor
  STORE steep, O
  POINT @flat
  JLR X, Y
  STORE major, X
  PUT steep, 1
  GOTO @start
@flat:
  STORE minor, X
  STORE major, Y
@start:
  LOAD X, major
  STORE steps, X
  SHR X
  STORE line_error, X
@next:
  CALL spot
  LOAD X, steps
  IFNZ X, @step
  RTS
@step:
  SUI X, 1
  STORE steps, X
  LOAD X, line_error
  LOAD Y, minor
  ADD X, Y
  POINT @both
  JLR X, Y ; More than 255
  LOAD Y, major
  POINT @one
  JLR X, Y
@both:
  LOAD Y, major
  SUB X, Y
  STORE line_error, X
  CALL @move_x
  CALL @move_y
  GOTO @next
@one:
  STORE line_error, X
  LOAD X, steep
  IFNZ X, @one_y
  CALL @move_x
  GOTO @next
@one_y:
  CALL @move_y
  GOTO @next
@move_x:
  LOAD X, step_x
  LOAD Y, line_x
  ADD Y, X
  STM Y
  RTS
@move_y:
  LOAD X, step_y
  LOAD Y, line_y
  ADD Y, X
  STM Y
  RTS

; Draws at line_x, line_y: every 4th pixel, the pixel, or the brush
spot:
  LOAD X, dotted
  IFEQ X, 0, @all
  LOAD X, steps
  LDI Y, 3
  AND X, Y
  IFEQ X, 0, @pixel
  RTS
@all:
  LOAD X, wide
  IFNZ X, brush
@pixel:
  LOAD Z, line_x
  LOAD Y, line_y

; Pixel Z in row Y
plot:
  LDI X, 7
  AND X, Z
  POINT pixel_bits
  LDR O, X
  LDM X
  LDI O, 0
  SHR Z
  SHR Z
  SHR Z
  GOTO put

; 4x4 pixels, the position is the second one in both directions
brush:
  LOAD X, line_x
  IFEQ X, 0, @left
  SUI X, 1
@left:
  LDI Y, 7
  AND Y, X
  SHR X
  SHR X
  SHR X
  STORE brush_col, X
  POINT brush_bits_1
  LDR O, Y
  LDM X
  LDI O, 0
  STORE brush_1, X
  POINT brush_bits_2
  LDR O, Y
  LDM X
  LDI O, 0
  STORE brush_2, X
  LOAD Y, line_y
  SUI Y, 1
  LDI X, 4
@row:
  STORE brush_left, X
  STORE brush_row, Y
  IFLT Y, ROWS, @inside
  GOTO @next ; Above or below the picture
@inside:
  LOAD X, brush_1
  LOAD Z, brush_col
  CALL put
  LOAD X, brush_2
  IFEQ X, 0, @next
  LOAD Z, brush_col
  ADI Z, 1
  LOAD Y, brush_row
  IFLT Z, COLUMNS, @second
  GOTO @next
@second:
  CALL put
@next:
  LOAD Y, brush_row
  ADI Y, 1
  LOAD X, brush_left
  SUI X, 1
  IFNZ X, @row
  RTS

filled_box:
  LOAD X, start_x
  LOAD Y, shown_x
  POINT @x
  JLR X, Y
  LSR X, Y
@x:
  STORE box_left, X
  STORE box_right, Y
  LOAD X, start_y
  LOAD Y, shown_y
  POINT @y
  JLR X, Y
  LSR X, Y
@y:
  STORE box_y, X
  STORE box_last, Y

  ; The bits in the first and the last column
  LOAD X, box_left
  LDI Y, 7
  AND Y, X
  SHR X
  SHR X
  SHR X
  STORE box_left, X
  POINT left_bits
  LDR O, Y
  LDM X
  LDI O, 0
  STORE box_first_bits, X
  LOAD X, box_right
  LDI Y, 7
  AND Y, X
  SHR X
  SHR X
  SHR X
  STORE box_right, X
  POINT right_bits
  LDR O, Y
  LDM X
  LDI O, 0
  STORE box_last_bits, X
@row:
  LOAD Z, box_left
  LOAD X, box_first_bits
@column:
  STORE box_x, Z
  LOAD Y, box_right
  POINT @not_last
  JLR Z, Y
  LOAD Y, box_last_bits
  AND X, Y
@not_last:
  LOAD Y, box_y
  CALL put
  LOAD Z, box_x
  LOAD Y, box_right
  POINT @row_end
  JER Z, Y
  ADI Z, 1
  LDI X, $FF
  GOTO @column
@row_end:
  LOAD X, box_y
  LOAD Y, box_last
  POINT @end
  JER X, Y
  ADI X, 1
  STORE box_y, X
  GOTO @row
@end:
  RTS

; The centre is start_x, start_y. The radius is the larger distance.
circle:
  LOAD X, start_x
  LOAD Y, shown_x
  CALL distance
  STORE circle_x, X
  LOAD X, start_y
  LOAD Y, shown_y
  CALL distance
  LOAD Y, circle_x
  POINT @radius
  JLR X, Y
  STORE circle_x, X
@radius:
  LOAD X, circle_x
  SHR X
  SHR X
  SHR X
  SHR X
  STORE line_error, X
  PUT circle_y, 0
@next: ; An eighth of the circle, until the two are the same
  LOAD X, dotted
  IFEQ X, 0, @draw
  LOAD X, circle_y
  LDI Y, 3
  AND X, Y
  IFNZ X, @step
@draw:
  LOAD X, circle_x
  LOAD Y, circle_y
  CALL circle_points
  LOAD X, circle_y
  LOAD Y, circle_x
  POINT @step ; The same points
  JER X, Y
  CALL circle_points
@step:
  LOAD Y, circle_y
  ADI Y, 1
  STM Y
  LOAD X, line_error
  ADD X, Y
  LOAD Z, circle_x
  POINT @closer
  JLR X, Y ; More than 255
  POINT @same
  JLR X, Z
@closer:
  IFEQ Z, 0, @end ; The radius is 0
  SUB X, Z
  STORE line_error, X
  SUI Z, 1
  STORE circle_x, Z
  GOTO @check
@same:
  STORE line_error, X
@check:
  LOAD X, circle_x
  LOAD Y, circle_y
  POINT @end
  JLR X, Y
  GOTO @next
@end:
  RTS

; 4 points: X from the centre horizontally, Y vertically, both directions. The
; same point is not drawn twice, because it could be inverted.
circle_points:
  STORE point_x, X
  STORE point_y, Y
  LOAD Z, start_y
  ADD Z, Y
  POINT @above
  JLR Z, Y
  CALL @row
@above:
  LOAD Y, point_y
  IFEQ Y, 0, @end
  LOAD Z, start_y
  POINT @end
  JLR Z, Y
  SUB Z, Y
@row:
  IFLT Z, ROWS, @visible
  RTS
@visible:
  STORE point_row, Z
  LOAD Y, point_x
  LOAD Z, start_x
  ADD Z, Y
  POINT @left
  JLR Z, Y
  LOAD Y, point_row
  CALL plot
@left:
  LOAD Y, point_x
  IFEQ Y, 0, @end
  LOAD Z, start_x
  POINT @end
  JLR Z, Y
  SUB Z, Y
  LOAD Y, point_row
  GOTO plot
@end:
  RTS

;------------------------------------ Fill ------------------------------------

; Fills the area around start_x, start_y that has the same colour. It inverts
; the area first, 8 pixels at once, then the difference from undo_picture gets
; the pattern. So a pattern cannot stop it.
fill:
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  WRITE 1, STATUS_ROW, text_filling
  LDI X, 0
  STORE queue_first, X
  STORE queue_last, X
  STORE queue_full, X

  LOAD X, start_x
  LDI Y, 7
  AND Y, X
  SHR X
  SHR X
  SHR X
  LDR Z, X
  POINT pixel_bits
  LDR O, Y
  LDM X
  LDI O, 0
  STORE fill_bits, X
  LOAD Y, start_y
  CALL canvas_address
  LDM X
  PSH Y
  LOAD Y, fill_bits
  AND X, Y
  LDI Y, OP_NOP
  IFNZ X, @black
  LDI Y, OP_NOT_X
@black: ; After these, 1 is a pixel that can be filled
  STORE fill_colour_2, Y
  STORE fill_colour_3, Y
  STORE fill_colour_4, Y
  STORE fill_colour_5, Y
  IFEQ Y, OP_NOP, @black_y
  LDI Y, OP_NOT_Y
@black_y:
  STORE fill_colour_1, Y
  POP Y
  LOAD X, fill_bits
  CALL fill_byte

; This runs for every byte of the area, so it uses addresses instead of rows and
; columns
fill_next:
  LOAD X, queue_first
  LOAD Y, queue_last
  SUB Y, X ; Bytes in the queue
  IFEQ Y, 0, fill_empty
  PSH Y
  LDR Z, X
  ADI Z, 1
  STORE queue_first, Z
  LDR N, X
  LDI M, queue_bits >> 8
  LDM X
  LDI M, queue_high >> 8
  LDM Y
  LDI M, queue_low >> 8
  LDM Z
  STORE fill_bits, X
  STORE2 fill_high
  POP X
  IFLT X, QUEUE_MAX, @neighbours
  PUT queue_full, 1
  GOTO fill_next
@neighbours:
  CALL fill_neighbours
  GOTO fill_next

; Inverts the pixels X in the byte at Y:Z, and the ones next to them until they
; reach the other colour, then adds them to the queue
fill_byte:
  LDR M, Y
  LDR N, Z
  PSH Y
  PSH Z
  LDM Y
fill_colour_1:
  NOP ; Patched
  IFEQ Y, $FF, @whole
@spread: ; X grows in both directions
  LDR Z, X
  SHL Z
  IOR Z, X
  PSH X
  SHR X
  IOR Z, X
  POP X
  AND Z, Y
  POINT @found
  JER X, Z
  LDR X, Z
  GOTO @spread
@whole:
  LDR X, Y
@found:
  POP Z
  POP Y
  LDR M, Y
  LDR N, Z
  PSH Y
  LDM Y
  EOR Y, X
  STM Y
  POP Y
  PSH X
  LOAD X, queue_last
  ADI X, 1
  STM X
  SUI X, 1
  LDR N, X
  LDI M, queue_high >> 8
  STM Y
  LDI M, queue_low >> 8
  STM Z
  POP X
  LDI M, queue_bits >> 8
  STM X
  RTS

; Some bytes did not fit into the queue: their neighbours are searched again
fill_empty:
  LOAD X, queue_full
  IFEQ X, 0, fill_pattern
  PUT queue_full, 0
  LDI Y, canvas >> 8
  LDI Z, 0
@byte:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI M, UNDO_PAGES
  LDM O
  EOR X, O
  LDI O, 0
  IFNZ X, @filled
@next:
  ADI Z, 1
  IFNZ Z, @byte
  ADI Y, 1
  IFLT Y, undo_picture >> 8, @byte
  GOTO fill_next
@filled:
  STORE fill_bits, X
  STORE2 fill_high
  CALL fill_neighbours
  LOAD X, queue_last
  LOAD Y, queue_first
  SUB X, Y
  LOAD2 fill_high
  IFLT X, QUEUE_MAX, @next
  PUT queue_full, 1 ; Continues after these
  GOTO fill_next

; Fills the pixels next to fill_bits in the byte at fill_high, fill_low
fill_neighbours:
  LOAD2 fill_high
  SUI Z, COLUMNS ; Above
  IFLT Z, 256 - COLUMNS, @above
  SUI Y, 1
  IFLT Y, canvas >> 8, fill_below
@above:
  FILL_TRY fill_colour_2
fill_below:
  LOAD2 fill_high
  ADI Z, COLUMNS
  IFLT Z, COLUMNS, @next_page
@check:
  IFLT Y, undo_picture >> 8, @inside
  GOTO fill_left
@next_page:
  ADI Y, 1
  GOTO @check
@inside:
  FILL_TRY fill_colour_3

fill_left:
  LOAD2 fill_high
  LDR X, Z ; The first column?
  SHL X
  SHL X
  SHL X
  IFEQ X, 0, fill_right
  LOAD X, fill_bits
  IFLT X, $80, fill_right
  PSH X
  PUT fill_bits, $01
  SUI Z, 1
  FILL_TRY fill_colour_4
  POP X
  STORE fill_bits, X
fill_right:
  LOAD2 fill_high
  LOAD X, fill_bits
  LDI O, $01
  AND X, O
  LDI O, 0
  IFEQ X, 0, fill_end
  ADI Z, 1
  LDR X, Z ; Was it the last column?
  SHL X
  SHL X
  SHL X
  IFEQ X, 0, fill_end
  PUT fill_bits, $80
  FILL_TRY fill_colour_5
fill_end:
  RTS

; The inverted pixels get the pattern
fill_pattern:
  PUT fill_row, 0
@row:
  LOAD X, fill_row
  LDI Y, 3
  AND X, Y
  POINT pattern
  LDR O, X
  LDM X
  LDI O, 0
  STORE fill_bits, X
  LOAD Y, fill_row
  LDI Z, 0
  CALL canvas_address
@byte:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI M, UNDO_PAGES
  PSH Y
  LDM Y
  EOR X, Y
  STORE fill_old, Y
  POP Y
  IFEQ X, 0, @next
  PSH Y
  PSH Z
  LOAD Y, fill_old
  LOAD Z, fill_bits
  EOR Z, Y
  AND X, Z
  EOR X, Y
  POP Z
  POP Y
  LDR M, Y
  LDR N, Z
  STM X
  PSH Y
  LOAD Y, fill_row
  CALL mark_row
  POP Y
@next:
  ADI Z, 1
  LDR X, Z ; Until the end of the row: every 32 bytes
  SHL X
  SHL X
  SHL X
  IFNZ X, @byte
  LOAD X, fill_row
  ADI X, 1
  STM X
  IFLT X, ROWS, @row
  CALL draw_changed
  CALL draw_status
  GOTO loop

;----------------------------------- Picture ----------------------------------

; Y:Z, M:N = address of column Z in row Y
canvas_address:
  LDR X, Y
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  ADD Z, X
  SHR Y
  SHR Y
  SHR Y
  ADI Y, canvas >> 8
  LDR M, Y
  LDR N, Z
  RTS

; The pixels X in row Y, column Z get the pattern, or they are inverted
put:
  STORE put_bits, X
  STORE put_row, Y

  ; The changed part of the row
  POINT dirty_min
  LDR O, Y
  LDM X
  LDI O, 0
  POINT @min
  JLR X, Z
  POINT dirty_min
  LDR O, Y
  STM Z
  LDI O, 0
@min:
  POINT dirty_max
  LDR O, Y
  LDM X
  LDI O, 0
  POINT @max
  JLR Z, X
  POINT dirty_max
  LDR O, Y
  STM Z
  LDI O, 0
@max:

  CALL canvas_address
  STORE put_address + 1, Y
  STORE put_address + 3, Z
  LOAD X, xor_mode
  IFEQ X, 0, put_pattern
  LOAD X, put_bits
  LDR M, Y
  LDR N, Z
  LDM Y
  EOR Y, X
  STM Y
  RTS
put_pattern:
  LOAD X, put_row
  LDI Y, 3
  AND X, Y
  POINT pattern
  LDR O, X
  LDM Y
  LDI O, 0
  LOAD X, put_bits
  NOT X
put_address:
  LDI M, 0 ; Patched
  LDI N, 0
  LDM Z
  EOR Z, Y
  AND Z, X
  EOR Z, Y
  STM Z
  RTS

; pattern = the 4 rows of the selected pattern, or white for tool X = ERASER
use_ink:
  IFEQ X, ERASER, @white
  LOAD X, ink
  GOTO @copy
@white:
  LDI X, WHITE
@copy:
  SHL X
  SHL X
  LDI Z, 0
@next:
  POINT patterns
  LDR O, X
  LDM Y
  POINT pattern
  LDR O, Z
  STM Y
  LDI O, 0
  ADI X, 1
  ADI Z, 1
  IFLT Z, 4, @next
  RTS

clear_dirty:
  LDI Z, 0
@next:
  POINT dirty_min
  LDR O, Z
  LDI X, NO_COLUMN
  STM X
  LDI M, dirty_max >> 8
  LDI X, 0
  STM X
  LDI O, 0
  ADI Z, 1
  IFNZ Z, @next
  RTS

; Shows what put has changed
flush:
  INT DRAW_BEGIN
  LDI Y, 0
@next:
  POINT dirty_min
  LDR O, Y
  LDM X
  LDI O, 0
  IFLT X, COLUMNS, @draw
@drawn:
  ADI Y, 1
  IFLT Y, ROWS, @next
  INT DRAW_END
  RTS
@draw:
  STORE flush_row, Y
  LDR Z, X
  ADI Z, CANVAS_COL
  STORE box_col, Z
  POINT dirty_max
  LDR O, Y
  LDM Z
  LDI O, 0
  SUB Z, X
  ADI Z, 1
  STORE box_w, Z
  POINT dirty_min ; Nothing has changed now
  LDR O, Y
  LDI Z, NO_COLUMN
  STM Z
  LDI M, dirty_max >> 8
  LDI Z, 0
  STM Z
  LDI O, 0
  CALL mark_row
  LDR Z, X
  CALL canvas_address
  LOAD X, flush_row
  ADI X, CANVAS_ROW
  STORE box_row, X
  PUT box_h, 1
  INT DRAW_PICTURE
  LOAD Y, flush_row
  GOTO @drawn

; Row Y is different from undo_picture. Only changes M and N.
mark_row:
  PSH Z
  LOAD Z, changed_first
  POINT @first
  JLR Z, Y
  STORE changed_first, Y
@first:
  LOAD Z, changed_last
  POINT @last
  JLR Y, Z
  STORE changed_last, Y
@last:
  POP Z
  RTS

mark_all:
  PUT changed_first, 0
  PUT changed_last, ROWS - 1
  RTS

; Used before every change
begin_change:
  PUT modified, 1

; undo_picture = the picture now
keep_picture:
  LOAD Y, changed_first
@row:
  LOAD X, changed_last
  POINT @end
  JLR X, Y
  PSH Y
  LDI Z, 0
  CALL canvas_address
@byte:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI M, UNDO_PAGES
  STM X
  ADI Z, 1
  LDR X, Z ; Until the end of the row
  SHL X
  SHL X
  SHL X
  IFNZ X, @byte
  POP Y
  ADI Y, 1
  GOTO @row
@end:
  PUT changed_first, $FF
  PUT changed_last, 0
  RTS

; Swaps the changed rows, so the second one brings back the change
undo:
  LOAD Y, changed_first
@row:
  LOAD X, changed_last
  POINT @end
  JLR X, Y
  PSH Y
  LDI Z, 0
  CALL canvas_address
@byte:
  LDR M, Y
  LDR N, Z
  PSH Y
  LDM X
  ADI M, UNDO_PAGES
  LDM Y
  STM X
  SUI M, UNDO_PAGES
  STM Y
  POP Y
  ADI Z, 1
  LDR X, Z
  SHL X
  SHL X
  SHL X
  IFNZ X, @byte
  PUT modified, 1
  POP Y
  ADI Y, 1
  GOTO @row
@end:
  CALL draw_changed
  GOTO loop

invert:
  CALL begin_change
  LDI X, $FF
  LDI Y, canvas >> 8
  LDI Z, 0
@next:
  LDR M, Y
  LDR N, Z
  PSH Y
  LDM Y
  EOR Y, X
  STM Y
  POP Y
  ADI Z, 1
  IFNZ Z, @next
  ADI Y, 1
  IFLT Y, undo_picture >> 8, @next
all_changed:
  CALL mark_all
  CALL draw_changed
  GOTO loop

clear:
  CALL begin_change
  CALL clear_canvas
  GOTO all_changed

clear_canvas:
  LDI Y, canvas >> 8
  LDI Z, 0
  LDI X, 0
@next:
  LDR M, Y
  LDR N, Z
  STM X
  ADI Z, 1
  IFNZ Z, @next
  ADI Y, 1
  IFLT Y, undo_picture >> 8, @next
  RTS

;----------------------------------- Drawing ----------------------------------

; Draws the rows from changed_first to changed_last
draw_changed:
  LOAD Y, changed_first
  LOAD X, changed_last
  POINT @end
  JLR X, Y
  SUB X, Y
  ADI X, 1
  STORE box_h, X
  LDR X, Y
  ADI X, CANVAS_ROW
  STORE box_row, X
  PUT box_col, CANVAS_COL
  PUT box_w, COLUMNS
  LDI Z, 0
  CALL canvas_address
  INT DRAW_PICTURE
@end:
  RTS

; The system draws the window
draw:
  BOX CANVAS_COL - 1, CANVAS_ROW - 1, COLUMNS + 2, ROWS + 2
  LDI X, FILL_GREY
  INT DRAW_FILL
  BOX CANVAS_COL - 1, CANVAS_ROW - 1, COLUMNS + 2, ROWS + 2
  INT DRAW_FRAME
  LDI X, 0
@tool:
  STORE draw_index, X
  LDI Y, TOOLS_ROW
  CALL place
  LOAD X, draw_index
  SHL X
  SHL X
  SHL X
  SHL X
  SHL X
  TEXT tool_icons
  ADD Z, X
  POINT @same_page
  JER Z, X
  JLR X, Z
  ADI Y, 1
@same_page:
  INT DRAW_PICTURE
  LOAD X, draw_index
  ADI X, 1
  IFLT X, TOOLS, @tool
  LOAD X, tool
  CALL invert_tool
  LDI X, 0
@ink:
  STORE draw_index, X
  LDI Y, INKS_ROW
  CALL place
  LOAD X, draw_index
  CALL draw_swatch
  LOAD X, draw_index
  LDI Y, INKS_ROW
  CALL place
  INT DRAW_FRAME
  LOAD X, draw_index
  ADI X, 1
  IFLT X, INKS, @ink
  CALL draw_sample
  CALL draw_status
  BOX CANVAS_COL, CANVAS_ROW, COLUMNS, ROWS
  TEXT canvas
  INT DRAW_PICTURE
  RTS

; The box of number X, the first ones are in row Y
place:
  LDI Z, 1
  AND Z, X
  SHL Z
  ADI Z, 1
  STORE box_col, Z
  SHR X
@next:
  IFEQ X, 0, @found
  SUI X, 1
  ADI Y, SIZE
  GOTO @next
@found:
  STORE box_row, Y
  PUT box_w, 2
  PUT box_h, 16
  RTS

invert_tool:
  LDI Y, TOOLS_ROW
  CALL place
  INT DRAW_INVERT
  RTS

select_tool:
  PSH X
  INT DRAW_BEGIN
  LOAD X, tool
  CALL invert_tool
  POP X
  STORE tool, X
  CALL invert_tool
  CALL draw_status
  INT DRAW_END
  RTS

select_ink:
  STORE ink, X

; The selected pattern
draw_sample:
  BOX 1, SAMPLE_ROW, 4, 20
  LOAD X, ink
  CALL draw_swatch
  BOX 1, SAMPLE_ROW, 4, 20
  INT DRAW_FRAME
  RTS

; Fills the box with pattern X, 80 bytes at most
draw_swatch:
  SHL X
  SHL X
  STORE swatch_pattern, X
  LDI Y, 0 ; Row
  LDI Z, 0 ; Byte
@row:
  LDI X, 3
  AND X, Y
  PSH Y
  LOAD Y, swatch_pattern
  ADD X, Y
  POINT patterns
  LDR O, X
  LDM X
  LDI O, 0
  LOAD Y, box_w
@byte:
  POINT swatch
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  SUI Y, 1
  IFNZ Y, @byte
  POP Y
  ADI Y, 1
  LOAD X, box_h
  POINT @row
  JLR Y, X
  TEXT swatch
  INT DRAW_PICTURE
  RTS

; The name of the tool
draw_status:
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  LDI X, 1
  LDI Y, STATUS_ROW
  INT SET_CURSOR
  TEXT tool_names
  LOAD X, tool
@next:
  IFEQ X, 0, @found
  SUI X, 1
  ADI Z, NAME_LENGTH
  IFLT Z, NAME_LENGTH, @carry
  GOTO @next
@carry:
  ADI Y, 1
  GOTO @next
@found:
  INT DRAW_TEXT
  RTS

;------------------------------------ Files -----------------------------------

new_file:
  CALL clear_canvas
  CALL mark_all
  GOTO keep_picture

load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_PICTURE, @picture
  GOTO @wrong
@picture:
  LOAD X, FILE_SIZE
  LOAD2 FILE_SIZE + 1
  IFNZ X, @wrong
  IFEQ Y, FILE_BYTES >> 8, @high
  GOTO @wrong
@high:
  IFEQ Z, FILE_BYTES & $FF, @size
  GOTO @wrong
@size:
  PUT IO_ADDR_H, (canvas - 2) >> 8
  PUT IO_ADDR_L, (canvas - 2) & $FF
  LDI X, FILE_BYTES / 512 + 1 ; The end of the last one is in undo_picture
  INT FILE_READ
  IFNZ X, set_message
  LOAD2 canvas - 2
  IFEQ Y, COLUMNS, @columns
  GOTO @wrong
@columns:
  IFEQ Z, ROWS, @good
@wrong:
  TEXT message_wrong
  STORE2 message
  RTS
@good:
  CALL mark_all
  GOTO keep_picture

write_data:
  PUT canvas - 2, COLUMNS
  PUT canvas - 1, ROWS
  PUT IO_ADDR_H, (canvas - 2) >> 8
  PUT IO_ADDR_L, (canvas - 2) & $FF
  TEXT FILE_BYTES
  INT FILE_WRITE
  RTS

.INC "filemenu.asm"
.INC "filedata.asm"

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "File", 0, "New", 0, "Open...", 0, "Save", 0, "Save as...", 0, "-", 0
  .DEF "Quit", 0, 0
  .DEF "Edit", 0, "Undo", 0, "Invert", 0, "Clear", 0, 0
  .DEF 0

window:
  WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_new, draw, 0

text_new:     .DEF "New picture", 0
text_save_as: .DEF "Save it with this name:", 0
text_discard: .DEF "The picture is not saved.\nContinue without saving it?", 0

message_wrong: .DEF "This file is not a picture\nof Paint.", 0

name_temporary: .DEF "Paint new file", 0

NAME_LENGTH = 13 ; All of them, with the 0
tool_names:
  .DEF "1 Pencil    ", 0
  .DEF "2 Brush     ", 0
  .DEF "3 Eraser    ", 0
  .DEF "4 Line      ", 0
  .DEF "5 Box       ", 0
  .DEF "6 Filled box", 0
  .DEF "7 Circle    ", 0
  .DEF "8 Fill      ", 0
text_filling: .DEF "Filling...  ", 0

;----------------------------------- Pictures ---------------------------------

patterns: ; 4 rows each
  .DEF $FF, $FF, $FF, $FF
  .DEF $DD, $77, $DD, $77
  .DEF $AA, $55, $AA, $55
  .DEF $88, $22, $88, $22
  .DEF $88, $44, $22, $11
  .DEF $00, $00, $00, $00

pixel_bits:   .DEF $80, $40, $20, $10, $08, $04, $02, $01
left_bits:    .DEF $FF, $7F, $3F, $1F, $0F, $07, $03, $01 ; From this pixel
right_bits:   .DEF $80, $C0, $E0, $F0, $F8, $FC, $FE, $FF ; Until this one
brush_bits_1: .DEF $F0, $78, $3C, $1E, $0F, $07, $03, $01 ; 4 pixels in 2 bytes
brush_bits_2: .DEF $00, $00, $00, $00, $00, $80, $C0, $E0

tool_icons:
  ; Pencil
  .DEF %00000000, %00000000
  .DEF %00000000, %00011000
  .DEF %00000000, %00100100
  .DEF %00000000, %01000010
  .DEF %00000000, %10100100
  .DEF %00000001, %00011000
  .DEF %00000010, %00001000
  .DEF %00000100, %00010000
  .DEF %00001000, %00100000
  .DEF %00010000, %01000000
  .DEF %00110000, %10000000
  .DEF %00101001, %00000000
  .DEF %00100110, %00000000
  .DEF %00111100, %00000000
  .DEF %00110000, %00000000
  .DEF %00000000, %00000000
  ; Brush
  .DEF %00000000, %00000000
  .DEF %00000000, %00001100
  .DEF %00000000, %00011110
  .DEF %00000000, %00111100
  .DEF %00000000, %01111000
  .DEF %00000000, %11110000
  .DEF %00000001, %11100000
  .DEF %00000010, %11000000
  .DEF %00000100, %01000000
  .DEF %00001110, %01000000
  .DEF %00011111, %10000000
  .DEF %00111111, %00000000
  .DEF %00111110, %00000000
  .DEF %01111000, %00000000
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  ; Eraser
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  .DEF %00000001, %11111110
  .DEF %00000010, %00000110
  .DEF %00000100, %00001010
  .DEF %00001000, %00010010
  .DEF %00010000, %00100100
  .DEF %00111111, %11001000
  .DEF %00100000, %01010000
  .DEF %00100000, %01100000
  .DEF %00111111, %11000000
  .DEF %00000000, %00000000
  .DEF %01111111, %11111110
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  ; Line
  .DEF %00000000, %00000000
  .DEF %01100000, %00000000
  .DEF %01110000, %00000000
  .DEF %00111000, %00000000
  .DEF %00011100, %00000000
  .DEF %00001110, %00000000
  .DEF %00000111, %00000000
  .DEF %00000011, %10000000
  .DEF %00000001, %11000000
  .DEF %00000000, %11100000
  .DEF %00000000, %01110000
  .DEF %00000000, %00111000
  .DEF %00000000, %00011100
  .DEF %00000000, %00001110
  .DEF %00000000, %00000110
  .DEF %00000000, %00000000
  ; Box
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01100000, %00000110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  ; Filled
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %01111111, %11111110
  .DEF %00000000, %00000000
  .DEF %00000000, %00000000
  ; Circle
  .DEF %00000000, %00000000
  .DEF %00000111, %11100000
  .DEF %00011100, %00111000
  .DEF %00110000, %00001100
  .DEF %00100000, %00000100
  .DEF %01100000, %00000110
  .DEF %01000000, %00000010
  .DEF %01000000, %00000010
  .DEF %01000000, %00000010
  .DEF %01000000, %00000010
  .DEF %01100000, %00000110
  .DEF %00100000, %00000100
  .DEF %00110000, %00001100
  .DEF %00011100, %00111000
  .DEF %00000111, %11100000
  .DEF %00000000, %00000000
  ; Fill
  .DEF %00000000, %00000000
  .DEF %00000011, %00000000
  .DEF %00000100, %10000000
  .DEF %00000100, %10000000
  .DEF %00000111, %10000000
  .DEF %00001010, %01000000
  .DEF %00010010, %00100000
  .DEF %00100010, %00011100
  .DEF %01000000, %00011110
  .DEF %01100000, %00101110
  .DEF %01110000, %01000110
  .DEF %00111000, %10000110
  .DEF %00011101, %00000110
  .DEF %00001110, %00000100
  .DEF %00000100, %00000000
  .DEF %00000000, %00000000

program_end:
  .RES canvas - 2 - program_end ; An error here means that the program is too long

;------------------------------------ Data ------------------------------------

.ORG pick_memory + $1B0
tool: .RES 1
ink: .RES 1
xor_mode: .RES 1 ; put inverts the pixels
dotted: .RES 1 ; Only every 4th pixel
wide: .RES 1 ; Lines are drawn with the brush
start_x: .RES 1 ; Where the button was pressed
start_y: .RES 1
shown_x: .RES 1 ; The last position of the mouse that was used
shown_y: .RES 1
now_x: .RES 1 ; See read_mouse
now_y: .RES 1
held: .RES 1
line_x: .RES 1
line_y: .RES 1
to_x: .RES 1
to_y: .RES 1
step_x: .RES 1
step_y: .RES 1
minor: .RES 1
major: .RES 1
steep: .RES 1
steps: .RES 1
line_error: .RES 1
brush_col: .RES 1
brush_row: .RES 1
brush_left: .RES 1
brush_1: .RES 1
brush_2: .RES 1
box_left: .RES 1
box_right: .RES 1
box_y: .RES 1
box_last: .RES 1
box_first_bits: .RES 1
box_last_bits: .RES 1
box_x: .RES 1
circle_x: .RES 1
circle_y: .RES 1
point_x: .RES 1
point_y: .RES 1
point_row: .RES 1
queue_first: .RES 1
queue_last: .RES 1
queue_full: .RES 1
fill_bits: .RES 1
fill_high: .RES 1 ; Address of the byte
fill_low: .RES 1
fill_row: .RES 1
fill_old: .RES 1
put_bits: .RES 1
put_row: .RES 1
flush_row: .RES 1
changed_first: .RES 1 ; Rows that are different from undo_picture
changed_last: .RES 1
draw_index: .RES 1
swatch_pattern: .RES 1
pattern: .RES 4
