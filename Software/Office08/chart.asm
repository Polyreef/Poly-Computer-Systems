; Part 3 of Sheet: charts. They have 256x160 pixels, like the pictures of Paint.
;
; The last selected column contains the values, the first one their names. If the
; first value is a text, it is the title. The chart is drawn in line_bits, 16
; rows at a time, so it is the same for the window and for a file.

CHART_BARS  = 0
CHART_LINES = 1
CHART_PIE   = 2

CHART_LEFT  = 3   ; First byte in a row of line_bits
CHART_WIDTH = 32
BAND        = 16
BASELINE    = 125
MAX_VALUES  = 12
MAX_SLICES  = 9
LABEL       = 9   ; Letters, with the 0

PIE_X      = 70
PIE_Y      = 82
PIE_RADIUS = 56

; X = pattern, x_1 - x_2 and y_1 - y_2 are both included
.MAC AREA pattern
  LDI X, pattern
  CALL fill_area
.CAM

chart: ; Z = CHART_...
  STORE chart_kind, Z
  CALL read_values
  IFNZ X, @show
  TEXT text_no_values
  LDI X, 0
  INT ASK
  GOTO loop
@show:
  TEXT chart_window
  INT WINDOW_OPEN
@event:
  INT WAIT_EVENT
  IFEQ X, EVENT_CLOSE, @close
  IFEQ X, EVENT_CONTROL, @control
  IFEQ X, EVENT_KEY, @key
  GOTO @event
@key:
  IFEQ Y, KEY_ESCAPE, @close
  GOTO @event
@control:
  IFEQ Y, 0, @save
@close:
  TEXT chart_window
  INT WINDOW_CLOSE
  GOTO loop
@save:
  TEXT chart_window
  INT WINDOW_CLOSE
  GOTO save_chart

chart_draw:
  LDI X, 0
@next:
  STORE band, X
  CALL draw_band
  LOAD Y, band
  LDI X, BAND
  CALL type_show
  LOAD X, band
  ADI X, BAND
  IFLT X, PICTURE_ROWS, @next
  RTS

; write_data for a picture. X = FILE_...
write_picture:
  CALL read_values
  PUT carry_1, CHART_WIDTH ; The size of the picture is first
  PUT carry_2, PICTURE_ROWS
  LDI X, 0
@next:
  STORE band, X
  CALL draw_band
  CALL @pack
  LDI Y, 512 >> 8
  LDI Z, 512 & $FF
  CALL @write
  IFNZ X, @end
  LOAD X, band
  ADI X, BAND
  IFLT X, PICTURE_ROWS, @next
  COPY line_bits, carry_1
  COPY line_bits + 1, carry_2
  LDI Y, 0
  LDI Z, 2
@write:
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  INT FILE_WRITE
@end:
  RTS

@pack: ; 32 bytes of each row, after the 2 bytes that are left from the last ones
  TEXT line_bits + CHART_LEFT
  STORE2 pack_from
  TEXT line_bits + 2
  STORE2 pack_to
  LDI Z, BAND
@row:
  LDI Y, CHART_WIDTH
@byte:
  LOAD X, pack_from
  LOAD N, pack_from + 1
  LDR M, X
  LDM X
  PSH X
  INC2 pack_from
  LOAD X, pack_to
  LOAD N, pack_to + 1
  LDR M, X
  POP X
  STM X
  INC2 pack_to
  SUI Y, 1
  IFNZ Y, @byte
  LOAD X, pack_from + 1
  ADI X, LINE_BYTES - CHART_WIDTH
  STORE pack_from + 1, X
  IFLT X, LINE_BYTES - CHART_WIDTH, @page
@same_page:
  SUI Z, 1
  IFNZ Z, @row
  COPY line_bits, carry_1
  COPY line_bits + 1, carry_2
  COPY carry_1, line_bits + 512
  COPY carry_2, line_bits + 513
  RTS
@page:
  INC pack_from
  GOTO @same_page

;----------------------------------- Values -----------------------------------

; Reads the selected cells, X is 0 if there is nothing to draw
read_values:
  CALL order_selection
  LDI X, 0
  STORE chart_title, X
  STORE value_count, X
  TEXT sum_of_values
  CALL set_zero
  TEXT biggest
  CALL set_zero
  COPY at_row, row_1
  COPY at_col, col_2
  CALL load_cell
  IFEQ X, 0, @first
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_TEXT, @title
  GOTO @first
@title:
  INC row_1
  LDI Z, 0
@letter:
  GET X, cell + CELL_TEXT, Z
  SET chart_title, Z, X
  ADI Z, 1
  IFNZ X, @letter

@first:
  LOAD X, row_1
@next:
  STORE at_row, X
  LOAD Y, row_2
  IFLESS Y, X, @done
  LOAD X, value_count
  LDI Y, MAX_VALUES
  LOAD Z, chart_kind
  IFLT Z, CHART_PIE, @limit
  LDI Y, MAX_SLICES
@limit:
  IFSAME X, Y, @none
  CALL read_one ; -> entry
  TEXT sum_of_values
  CALL number_to_total
  CALL add
  TEXT sum_of_values
  CALL total_to_number
  TEXT biggest
  CALL number_to_total
  CALL compare_numbers
  IFEQ X, 1, @bigger
  GOTO @named
@bigger:
  CALL entry_to_total
  TEXT biggest
  CALL total_to_number
@named:
  CALL @names
  INC value_count
  LOAD X, at_row
  ADI X, 1
  GOTO @next
@done:
  LDI Z, 0
@zero:
  GET X, biggest, Z
  IFNZ X, @sizes
  ADI Z, 1
  IFLT Z, DIGITS, @zero
@none:
  LDI X, 0
  RTS

@sizes: ; value / biggest * 100, or value / sum * 255 for a pie
  LDI X, 0
  STORE value, X
  STORE angle, X
  STORE error, X
@size:
  LOAD X, row_1
  LOAD Y, value
  ADD X, Y
  STORE at_row, X
  COPY at_col, col_2
  CALL read_one
  CALL entry_to_total
  LOAD X, chart_kind
  IFEQ X, CHART_PIE, @slice
  TEXT biggest
  CALL number_to_entry
  CALL divide
  TEXT number_100
  CALL @scale
  GOTO @store
@slice:
  TEXT sum_of_values
  CALL number_to_entry
  CALL divide
  TEXT number_255
  CALL @scale
  LOAD Y, angle
  ADD X, Y
  STORE angle, X
@store:
  LOAD Y, value
  SET sizes, Y, X
  ADI Y, 1
  STORE value, Y
  LOAD X, value_count
  IFLESS Y, X, @size
  LDI X, 1
  RTS
@scale: ; X = total * the number at Y:Z, rounded
  CALL number_to_entry
  CALL multiply
  LDI X, 0
  CALL round_to
  LDI Y, WHOLE - 3
  LDI X, 0
@digit:
  SHL X
  LDR Z, X
  SHL X
  SHL X
  ADD X, Z
  GET Z, total, Y
  ADD X, Z
  ADI Y, 1
  IFLT Y, WHOLE, @digit
  RTS

@names: ; The name and the value, 8 letters of them
  LOAD X, value_count
  CALL label_place
  LDI X, names & $FF
  CALL add2
  ADI Y, names >> 8
  PSH Y
  PSH Z
  CALL value_text
  LOAD X, value_count
  CALL label_place
  LDI X, values & $FF
  CALL add2
  ADI Y, values >> 8
  CALL copy_label
  LOAD X, col_1
  LOAD Y, col_2
  IFSAME X, Y, @no_name
  STORE at_col, X
  CALL load_cell
  IFEQ X, 0, @no_name
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_TEXT, @text_name
  CALL value_text
  GOTO @copy_name
@text_name:
  LDI Z, 0
@text:
  GET X, cell + CELL_TEXT, Z
  SET shown, Z, X
  ADI Z, 1
  IFLT Z, LABEL, @text
  GOTO @copy_name
@no_name:
  PUT shown, 0
@copy_name:
  POP Z
  POP Y
  GOTO copy_label

; Y:Z = X * LABEL
label_place:
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  ADD Z, X
  LDI Y, 0
  RTS

; Copies shown to Y:Z, LABEL - 1 letters at most
copy_label:
  STORE @to + 1, Y
  STORE @to + 3, Z
  LDI Z, 0
@next:
  GET X, shown, Z
  IFLT Z, LABEL - 1, @to
  LDI X, 0
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFNZ X, @next
  RTS

; entry = the value of the cell, 0 if there is none or it is negative
read_one:
  COPY at_col, col_2
  TEXT entry
  CALL set_zero
  CALL load_cell
  IFEQ X, 0, @empty
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_TEXT, @empty
  LOAD X, cell + CELL_ERROR
  IFNZ X, @end
  LOAD X, cell + CELL_SIGN
  IFNZ X, @end
  GOTO unpack
@empty: ; For its label
  TEXT total
  CALL set_zero
  CALL pack
  LDI X, 0
  STORE cell + CELL_ERROR, X
  COPY cell + CELL_COL, col_2
@end:
  RTS

; Copies a number between total or entry and Y:Z
number_to_total:
  CALL number_from
  TEXT total
  GOTO copy_number
number_to_entry:
  CALL number_from
  TEXT entry
  GOTO copy_number
total_to_number:
  PSH Y
  PSH Z
  TEXT total
  CALL number_from
  POP Z
  POP Y
copy_number:
  STORE copy_to + 1, Y
  STORE copy_to + 3, Z
  LDI Z, 0
copy_from:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
copy_to:
  LDI M, 0
  LDI N, 0
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NUMBER, copy_from
  RTS
number_from:
  STORE copy_from + 1, Y
  STORE copy_from + 3, Z
  RTS

number_100: .DEF 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0
number_255: .DEF 0, 0, 0, 0, 0, 2, 5, 5, 0, 0, 0, 0, 0

;----------------------------------- Drawing ----------------------------------

; Draws the rows band - band + 15 in line_bits
draw_band:
  CALL type_clear
  PUT type_style, BOLD
  LOAD X, band
  IFNZ X, @no_title
  LDI X, 8
  LDI Y, 250
  TEXT chart_title
  CALL draw_label_at_8
  LDI Y, (line_bits + FONT_ROWS * LINE_BYTES) >> 8 ; It moves 2 rows down
  LDI Z, (line_bits + FONT_ROWS * LINE_BYTES) & $FF
@down:
  LDR M, Y
  LDR N, Z
  LDM X
  LDI O, LINE_BYTES * 2
  STM X
  LDI O, 0
  LDI X, 0
  STM X
  SUI Z, 1
  IFLT Z, $FF, @down
  SUI Y, 1
  IFEQ Y, line_bits >> 8, @down
@no_title:
  PUT type_style, 0
  LOAD X, chart_kind
  IFEQ X, CHART_PIE, draw_pie

  LDI X, 8 ; The axes
  STORE x_1, X
  STORE x_2, X
  PUT y_1, 20
  PUT y_2, BASELINE
  AREA SOLID
  PUT x_2, 250
  PUT y_1, BASELINE
  AREA SOLID
  LDI X, 25 ; Dotted lines at 100, 75, 50 and 25 %
@level:
  STORE y_1, X
  STORE y_2, X
  PSH X
  AREA DOTS
  POP X
  ADI X, 25
  IFLT X, BASELINE, @level

  LOAD Y, value_count ; Width of a value: 240 / count
  LDI X, 240
  LDI Z, 0
@divide:
  IFLESS X, Y, @divided
  SUB X, Y
  ADI Z, 1
  GOTO @divide
@divided:
  IFLT Z, 60, @store_step
  LDI Z, 60
@store_step:
  STORE value_step, Z
  LDI X, 10
  STORE value_x, X
  LDI X, 0
@value:
  STORE value, X
  LOAD X, chart_kind
  IFEQ X, CHART_LINES, @line
  CALL draw_bar
  GOTO @labels
@line:
  CALL draw_point
@labels:
  LOAD X, band ; Under it: the name and the value
  TEXT names
  IFEQ X, 128, @label
  TEXT values
  IFEQ X, 144, @label
  GOTO @next
@label:
  PSH Y
  PSH Z
  LOAD X, value
  CALL label_place
  POP X
  CALL add2
  POP X
  ADD Y, X
  CALL draw_label_here
@next:
  LOAD X, value_x
  LOAD Y, value_step
  ADD X, Y
  STORE value_x, X
  LOAD X, value
  ADI X, 1
  LOAD Y, value_count
  IFLESS X, Y, @value
  RTS

draw_bar:
  LOAD X, value
  GET X, sizes, X
  IFNZ X, @visible
  RTS
@visible:
  LDI Y, BASELINE
  SUB Y, X
  STORE y_1, Y
  PUT y_2, BASELINE
  LOAD X, value_x
  ADI X, 2
  STORE x_1, X
  LOAD X, value_x
  LOAD Y, value_step
  ADD X, Y
  SUI X, 3
  STORE x_2, X
  AREA STRIPES
  LOAD X, x_1 ; Its edges
  LOAD Y, x_2
  PSH Y
  STORE x_2, X
  AREA SOLID
  POP X
  STORE x_2, X
  LOAD Y, x_1
  PSH Y
  STORE x_1, X
  AREA SOLID
  POP X
  STORE x_1, X
  COPY y_2, y_1
  AREA SOLID
  RTS

; A point, and the line from the one before it
draw_point:
  LOAD X, value_x
  LOAD Y, value_step
  SHR Y
  ADD X, Y
  STORE point_x, X
  LOAD Y, value
  GET Y, sizes, Y
  LDI Z, BASELINE - 1
  SUB Z, Y
  STORE point_y, Z
  SUI X, 2
  STORE x_1, X
  ADI X, 4
  STORE x_2, X
  LDR X, Z
  SUI X, 2
  STORE y_1, X
  ADI X, 4
  STORE y_2, X
  AREA SOLID
  LOAD X, value
  IFEQ X, 0, @end

  COPY line_x, last_x
  COPY line_y, last_y
  LDI X, 1 ; Down or up?
  LOAD Y, point_y
  LOAD Z, last_y
  IFLESS Z, Y, @down
  LDI X, $FF
  LSR Y, Z
@down:
  STORE line_way, X
  SUB Y, Z
  STORE line_dy, Y
  LOAD X, value_step
  SHR X
  STORE line_rest, X
@step: ; One more column: how many rows is it?
  LOAD X, line_y
  STORE y_1, X
  LOAD X, line_rest
  LOAD Y, line_dy
@rows:
  IFLESS X, Y, @row
  SUB X, Y
  STORE line_rest, X
  LOAD X, line_y
  LOAD Y, y_1
  IFLESS Y, X, @order
  LSR X, Y
@order:
  STORE y_1, Y
  ADI X, 1
  STORE y_2, X
  LOAD X, line_x
  STORE x_1, X
  STORE x_2, X
  AREA SOLID
  INC line_x
  LOAD Y, point_x
  IFLESS X, Y, @step
@end:
  COPY last_x, point_x
  COPY last_y, point_y
  RTS
@row:
  PSH X
  LOAD X, line_y
  LOAD Z, line_way
  ADD X, Z
  STORE line_y, X
  POP X
  LOAD Z, value_step
  ADD X, Z
  GOTO @rows

; Draws the text at Y:Z at value_x, until the next value
draw_label_here:
  PSH Y
  LOAD X, value_x
  LOAD Y, value_step
  ADD X, Y
  STORE label_end, X
  POP Y
  LOAD X, value_x
  ADI X, 3
  GOTO draw_label_at

draw_label_at_8:
  STORE label_end, Y
  TEXT chart_title

; Draws the text at Y:Z from pixel X, until label_end
draw_label_at:
  PSH X
  PSH Y
  LDI Y, 7
  AND Y, X
  STORE type_bit, Y
  SHR X
  SHR X
  SHR X
  ADI X, CHART_LEFT
  STORE type_col, X
  POP Y
  POP X
@next: ; X = pixel
  STORE label_x, X
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  STORE letter, X
  PSH Y
  PSH Z
  CALL type_width
  LOAD Y, label_x
  ADD X, Y
  IFLESS X, Y, @full
  LOAD Y, label_end
  IFLESS Y, X, @full
  PSH X
  LOAD X, letter
  CALL type_char
  POP X
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, @next
  ADI Y, 1
  GOTO @next
@full:
  POP Z
  POP Y
@end:
  RTS

;------------------------------------- Pie ------------------------------------

draw_pie:
  LOAD X, band ; A line for each slice on the right
  SHR X
  SHR X
  SHR X
  SHR X
  IFEQ X, 0, @circle
  SUI X, 1
  LOAD Y, value_count
  IFLESS X, Y, @name
  GOTO @circle
@name:
  STORE value, X
  LOAD X, band
  STORE y_1, X
  ADI X, 8
  STORE y_2, X
  PUT x_1, 144
  PUT x_2, 156
  LOAD X, value
  CALL fill_area
  LDI X, 0 ; Its frame
  CALL @frame
  LOAD X, value
  CALL label_place
  LDI X, names & $FF
  CALL add2
  ADI Y, names >> 8
  PUT label_end, 215
  LDI X, 163
  CALL draw_label_at
  LOAD X, value
  CALL label_place
  LDI X, values & $FF
  CALL add2
  ADI Y, values >> 8
  PUT label_end, 254
  LDI X, 218
  CALL draw_label_at

@circle:
  LOAD X, band
@row:
  STORE y_1, X
  STORE y_2, X
  LDI Y, PIE_Y ; Rows from the centre
  LDI Z, 0
  IFLESS X, Y, @above
  LSR X, Y
  LDI Z, 1
@above:
  STORE pie_lower, Z
  SUB Y, X
  STORE pie_row, Y
  IFLT Y, PIE_RADIUS + 1, @inside
  GOTO @next_row
@inside:
  GET X, half_widths, Y
  STORE pie_half, X
  CALL pie_line
@next_row:
  LOAD X, y_1
  ADI X, 1
  LDI Y, BAND - 1
  AND Y, X
  IFNZ Y, @row
  RTS

@frame:
  LOAD X, y_1
  LOAD Y, y_2
  PSH Y
  STORE y_2, X
  AREA SOLID
  POP Y
  LOAD X, y_1
  PSH X
  STORE y_1, Y
  STORE y_2, Y
  AREA SOLID
  POP X
  STORE y_1, X
  LOAD X, x_1
  LOAD Y, x_2
  PSH Y
  STORE x_2, X
  AREA SOLID
  POP Y
  STORE x_1, Y
  STORE x_2, Y
  AREA SOLID
  RTS

; One row of the circle: the slices on both sides
pie_line:
  LDI X, 0
  STORE value, X
  STORE slice_from, X
@slice:
  LOAD X, value
  GET Y, sizes, X
  ADI X, 1
  LOAD Z, value_count
  IFSAME X, Z, @last
  GOTO @to
@last:
  LDI Y, 0 ; 256
@to:
  STORE slice_to, Y
  LOAD X, pie_lower
  IFNZ X, @lower
  LDI X, 0 ; On the right, 0 is the angle at the top
  CALL @side
  LDI X, 192
  CALL @side
  GOTO @next
@lower:
  LDI X, 64
  CALL @side
  LDI X, 128
  CALL @side
@next:
  COPY slice_from, slice_to
  LOAD X, value
  ADI X, 1
  STORE value, X
  LOAD Y, value_count
  IFLESS X, Y, @slice

  LOAD Y, pie_row ; The edge, it is longer where the circle is flat
  ADI Y, 1
  GET X, half_widths, Y
  LDI Y, PIE_X
  ADD Y, X
  STORE x_1, Y
  LOAD Z, pie_half
  LDI Y, PIE_X
  ADD Y, Z
  STORE x_2, Y
  PSH X
  AREA SOLID
  POP X
  LDI Y, PIE_X
  SUB Y, X
  STORE x_2, Y
  LOAD Z, pie_half
  LDI Y, PIE_X
  SUB Y, Z
  STORE x_1, Y
  AREA SOLID
  RTS

@side: ; The part of the slice in the 64 angles from X
  STORE quarter, X
  LOAD Y, slice_from ; Angles in this quarter, 0 - 64
  SUB Y, X
  LOAD Z, slice_from
  IFLESS Z, X, @from_start
  IFLT Y, 64, @from
  RTS
@from_start:
  LDI Y, 0
@from:
  STORE angle, Y
  LOAD Y, slice_to
  IFEQ Y, 0, @to_end
  IFLESS X, Y, @some
  RTS
@some:
  SUB Y, X
  IFLT Y, 65, @both
@to_end:
  LDI Y, 64
@both: ; From angle to Y. Two of the quarters are the other way round.
  LOAD Z, angle
  IFEQ X, 64, @mirror
  IFEQ X, 192, @mirror
  GOTO @widths
@mirror:
  LDI X, 64
  SUB X, Y
  LDR Y, X
  LDI X, 64
  SUB X, Z
  LDR Z, X
  LSR Y, Z
@widths: ; Z = closer to the vertical line, Y = the other one
  PSH Y
  LDR X, Z
  CALL pie_distance
  STORE near, X
  POP X
  CALL pie_distance
  STORE far, X
  LOAD Y, near
  LOAD X, quarter
  IFLT X, 65, @right
  LDI X, PIE_X ; On the left
  SUB X, Y
  STORE x_2, X
  LOAD Y, far
  LDI X, PIE_X
  SUB X, Y
  STORE x_1, X
  GOTO @fill
@right:
  LDI X, PIE_X
  ADD X, Y
  STORE x_1, X
  LOAD Y, far
  LDI X, PIE_X
  ADD X, Y
  STORE x_2, X
@fill:
  LOAD X, value
  CALL fill_area
  LOAD Z, slice_from ; A line where the slice starts
  LOAD Y, quarter
  IFLESS Z, Y, @no_edge
  LOAD X, x_1
  IFEQ Y, 0, @edge
  IFEQ Y, 192, @edge
  LOAD X, x_2
@edge:
  STORE x_1, X
  STORE x_2, X
  AREA SOLID
@no_edge:
  RTS

; X = pixels from the vertical line at angle X (0 - 64), in this row
pie_distance:
  IFEQ X, 64, @all
  SHL X
  GET Y, tangents, X
  ADI X, 1
  GET Z, tangents, X
  STORE2 tangent
  LOAD X, pie_row
  SHL X
  SHL X
  STORE pie_bits, X ; 6 bits
  LDI Y, 0
  LDI Z, 0
  LDI X, 6
@bit:
  PSH X
  IFLT Y, $40, @small
  POP X
@all:
  LOAD X, pie_half
  RTS
@small:
  CALL double
  LOAD X, pie_bits
  IFLT X, $80, @zero
  LOAD X, tangent
  ADD Y, X
  LOAD X, tangent + 1
  CALL add2
@zero:
  LOAD X, pie_bits
  SHL X
  STORE pie_bits, X
  POP X
  SUI X, 1
  IFNZ X, @bit
  LOAD X, pie_half
  IFLESS X, Y, @all
  LDR X, Y
  RTS

;------------------------------------ Areas -----------------------------------

SOLID   = 0 ; The slices use all of them in this order
STRIPES = 3
DOTS    = 7

patterns: ; 4 rows for each
  .DEF $FF, $FF, $FF, $FF
  .DEF $00, $00, $00, $00
  .DEF $55, $AA, $55, $AA
  .DEF $11, $22, $44, $88
  .DEF $11, $00, $44, $00
  .DEF $FF, $00, $00, $00
  .DEF $BB, $EE, $BB, $EE
  .DEF $88, $88, $88, $88
  .DEF $FF, $11, $11, $11

left_masks:  .DEF $FF, $7F, $3F, $1F, $0F, $07, $03, $01
right_masks: .DEF $80, $C0, $E0, $F0, $F8, $FC, $FE, $FF

; Fills x_1 - x_2, y_1 - y_2 with pattern X, only the rows in this band
fill_area:
  SHL X
  SHL X
  STORE pattern, X
  LDI X, 7
  LOAD Y, x_1
  AND X, Y
  GET X, left_masks, X
  STORE left_mask, X
  LDI X, 7
  LOAD Y, x_2
  AND X, Y
  GET X, right_masks, X
  STORE right_mask, X
  LOAD X, y_1
  LOAD Y, band
  IFLESS Y, X, @start
  LDR X, Y
@start:
  STORE fill_y, X
  LDI Z, CHART_LEFT ; Address of its row
  STORE fill_low, Z
  LDI Z, line_bits >> 8
  STORE fill_high, Z
  SUB X, Y
  IFLT X, BAND, @address
  RTS
@address:
  IFEQ X, 0, @row
  PSH X
  CALL @next_row
  POP X
  SUI X, 1
  GOTO @address
@row:
  LOAD X, fill_y
  LOAD Y, y_2
  IFLESS Y, X, @end
  LOAD Y, band
  SUB X, Y
  IFLT X, BAND, @visible
@end:
  RTS
@visible:
  LOAD X, fill_y
  LDI Y, 3
  AND X, Y
  LOAD Y, pattern
  ADD X, Y
  GET X, patterns, X
  STORE fill_bits, X
  LOAD Z, x_1
  SHR Z
  SHR Z
  SHR Z
  LOAD Y, left_mask
@byte: ; Z = byte, Y = mask
  LOAD X, x_2
  SHR X
  SHR X
  SHR X
  EOR X, Z
  IFNZ X, @not_last
  LOAD X, right_mask
  AND Y, X
@not_last:
  LOAD X, fill_bits
  AND Y, X
  LOAD X, fill_high
  LOAD N, fill_low
  LDR M, X
  LDR O, Z
  LDM X
  IOR X, Y
  STM X
  LDI O, 0
  LDI Y, $FF
  LOAD X, x_2
  SHR X
  SHR X
  SHR X
  IFSAME X, Z, @filled
  ADI Z, 1
  GOTO @byte
@filled:
  INC fill_y
  CALL @next_row
  GOTO @row
@next_row:
  LOAD X, fill_low
  ADI X, LINE_BYTES
  STORE fill_low, X
  IFLT X, LINE_BYTES, @page
  RTS
@page:
  INC fill_high
  RTS

half_widths: ; Of the circle, for each row from its centre
  .DEF $38, $38, $38, $38, $38, $38, $38, $38, $37, $37, $37, $37
  .DEF $37, $36, $36, $36, $36, $35, $35, $35, $34, $34, $34, $33
  .DEF $33, $32, $32, $31, $31, $30, $2F, $2F, $2E, $2D, $2D, $2C
  .DEF $2B, $2A, $29, $28, $27, $26, $25, $24, $23, $22, $20, $1F
  .DEF $1D, $1C, $1A, $18, $16, $13, $10, $0C, $07, $00
tangents: ; Of the angles, 64 are a quarter of the circle. * 256
  .DEF $00, $00, $00, $06, $00, $0D, $00, $13, $00, $19, $00, $20
  .DEF $00, $26, $00, $2C, $00, $33, $00, $39, $00, $40, $00, $47
  .DEF $00, $4E, $00, $55, $00, $5C, $00, $63, $00, $6A, $00, $71
  .DEF $00, $79, $00, $81, $00, $89, $00, $91, $00, $99, $00, $A2
  .DEF $00, $AB, $00, $B4, $00, $BE, $00, $C8, $00, $D2, $00, $DD
  .DEF $00, $E8, $00, $F4, $01, $00, $01, $0D, $01, $1A, $01, $29
  .DEF $01, $38, $01, $48, $01, $59, $01, $6B, $01, $7F, $01, $94
  .DEF $01, $AB, $01, $C4, $01, $DF, $01, $FD, $02, $1D, $02, $42
  .DEF $02, $6A, $02, $98, $02, $CB, $03, $07, $03, $4C, $03, $9D
  .DEF $03, $FE, $04, $74, $05, $07, $05, $C3, $06, $BE, $08, $1C
  .DEF $0A, $27, $0D, $8F, $14, $5B, $28, $BC
chart_window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, text_chart, chart_draw, chart_controls
chart_controls:
  CONTROL CONTROL_BUTTON, 1, 161, 18, text_save_picture
  CONTROL CONTROL_BUTTON, 21, 161, 10, text_close
  .DEF CONTROL_END

text_chart:        .DEF "Chart", 0
text_save_picture: .DEF "Save picture...", 0
text_close:        .DEF "Close", 0
text_no_values: .DEF "Select 12 numbers at most, 9 for\na pie. Their names can be in\nanother column on their left.", 0

chart_title: .RES TEXT_MAX + 4
names:  .RES MAX_VALUES * LABEL
values: .RES MAX_VALUES * LABEL
sizes:  .RES MAX_VALUES ; Height of a bar, or the angle where a slice ends
biggest:       .RES NUMBER
sum_of_values: .RES NUMBER

pack_from: .RES 2
pack_to:   .RES 2
tangent:   .RES 2
band:        .RES 1
carry_1:     .RES 1
carry_2:     .RES 1
value_count: .RES 1
value:       .RES 1
value_x:     .RES 1
value_step:  .RES 1
angle:       .RES 1
x_1:         .RES 1
x_2:         .RES 1
y_1:         .RES 1
y_2:         .RES 1
pattern:     .RES 1
left_mask:   .RES 1
right_mask:  .RES 1
fill_y:      .RES 1
fill_low:    .RES 1
fill_high:   .RES 1
fill_bits:   .RES 1
point_x:     .RES 1
point_y:     .RES 1
last_x:      .RES 1
last_y:      .RES 1
line_x:      .RES 1
line_y:      .RES 1
line_dy:     .RES 1
line_way:    .RES 1
line_rest:   .RES 1
label_end:   .RES 1
label_x:     .RES 1
pie_lower:   .RES 1
pie_row:     .RES 1
pie_half:    .RES 1
pie_bits:    .RES 1
slice_from:  .RES 1
slice_to:    .RES 1
quarter:     .RES 1
near:        .RES 1
far:         .RES 1

chart_end:
  .RES PART_AREA + PART_SIZE - chart_end ; An error here means that it is too long
