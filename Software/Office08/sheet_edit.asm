; Part 2 of Sheet: the mouse, and the commands that change more cells

edit_menu:
  IFEQ Z, 0, cut
  IFEQ Z, 1, copy
  IFEQ Z, 2, paste
  IFEQ Z, 3, clear
  IFEQ Z, 5, insert_row
  GOTO delete_row

column_menu:
  LOAD Y, cur_col
  IFLT Z, 3, @width
  SUI Z, 3 ; -
  LDI X, ALL_DIGITS
  IFEQ Z, 0, @digits
  LDI X, 0
  IFEQ Z, 1, @digits
  LDI X, 2
@digits:
  SET col_digits, Y, X
  GOTO @changed
@width:
  GET X, col_widths, Y
  IFEQ Z, 1, @narrower
  IFEQ X, MAX_WIDTH, loop
  ADI X, 1
  GOTO @store
@narrower:
  IFEQ X, MIN_WIDTH, loop
  SUI X, 1
@store:
  SET col_widths, Y, X
@changed:
  PUT modified, 1
  CALL lay_columns
  CALL show_cursor
  CALL mark_all
  GOTO update

; Calls the routine Y:Z for every cell of the selection, with at_row and at_col
for_selection:
  STORE @call + 1, Y
  STORE @call + 3, Z
  CALL order_selection
  COPY at_row, row_1
@row:
  COPY at_col, col_1
@call:
  LDI M, 0 ; Patched
  LDI N, 0
  JSR
  LOAD X, at_col
  LOAD Y, col_2
  ADI X, 1
  STORE at_col, X
  IFLESS Y, X, @next_row
  GOTO @call
@next_row:
  LOAD X, at_row
  LOAD Y, row_2
  ADI X, 1
  STORE at_row, X
  IFLESS Y, X, @end
  GOTO @row
@end:
  RTS

clear:
  TEXT free_cell
  CALL for_selection
  CALL mark_selection
  CALL changed
  GOTO update

; The cells are only copied when they are pasted
cut:
  PUT copied, 2
  GOTO remember
copy:
  PUT copied, 1
remember:
  CALL order_selection
  COPY from_row, row_1
  COPY from_col, col_1
  COPY from_row_2, row_2
  COPY from_col_2, col_2
  GOTO loop

paste:
  LOAD X, copied
  IFEQ X, 0, loop
  CALL order_selection
  CALL mark_selection
  LOAD X, from_row_2 ; Size of what was copied
  LOAD Y, from_row
  SUB X, Y
  STORE height, X
  LOAD X, from_col_2
  LOAD Y, from_col
  SUB X, Y
  STORE width, X
  LOAD X, copied
  IFEQ X, 2, @once
  LOAD X, row_2 ; A bigger selection is filled with it
  LOAD Y, row_1
  SUB X, Y
  LOAD Y, height
  IFLESS X, Y, @rows
  STORE height, X
@rows:
  LOAD X, col_2
  LOAD Y, col_1
  SUB X, Y
  LOAD Y, width
  IFLESS X, Y, @once
  STORE width, X
@once: ; From the end if the cells move down or right, they can overlap
  LOAD X, row_1
  LOAD Y, from_row
  LDI Z, 0
  IFLESS Y, X, @back
  IFLESS X, Y, @direction
  LOAD X, col_1
  LOAD Y, from_col
  IFLESS Y, X, @back
  GOTO @direction
@back:
  LDI Z, 1
@direction:
  STORE backwards, Z
  LDI X, 0
@row:
  STORE row_step, X
  LDI X, 0
@column:
  STORE col_step, X
  CALL paste_cell
  LOAD X, col_step
  LOAD Y, width
  ADI X, 1
  IFLESS Y, X, @next_row
  GOTO @column
@next_row:
  LOAD X, row_step
  LOAD Y, height
  ADI X, 1
  IFLESS Y, X, @end
  GOTO @row
@end:
  LOAD X, row_1 ; The new cells are selected
  STORE anchor_row, X
  LOAD Y, height
  ADD X, Y
  IFLT X, ROWS, @row_fits
  LDI X, ROWS - 1
@row_fits:
  STORE cur_row, X
  LOAD X, col_1
  STORE anchor_col, X
  LOAD Y, width
  ADD X, Y
  IFLT X, COLUMNS, @col_fits
  LDI X, COLUMNS - 1
@col_fits:
  STORE cur_col, X
  LOAD X, copied
  IFEQ X, 1, @done
  PUT copied, 0 ; Everything can be different now
  CALL mark_all
@done:
  CALL mark_selection
  CALL changed
  CALL show_cursor
  GOTO update

; Copies the cell with the numbers row_step and col_step
paste_cell:
  LOAD X, row_step
  LOAD Y, height
  CALL @step
  STORE to_row, X
  LOAD Y, from_row
  LOAD Z, from_row_2
  CALL @source
  STORE at_row, X
  LOAD X, col_step
  LOAD Y, width
  CALL @step
  STORE to_col, X
  LOAD Y, from_col
  LOAD Z, from_col_2
  CALL @source
  STORE at_col, X
  CALL load_cell
  IFNZ X, @loaded
  STORE cell + CELL_TEXT, X
@loaded:
  LOAD X, copied
  IFEQ X, 1, @keep
  CALL free_cell
@keep:
  LOAD X, to_row ; Outside?
  LOAD Y, row_1
  ADD X, Y
  IFLESS X, Y, @end
  IFLT X, ROWS, @row_fits
@end:
  RTS
@row_fits:
  LOAD Y, at_row
  STORE at_row, X
  SUB X, Y
  STORE shift_rows, X
  LOAD X, to_col
  LOAD Y, col_1
  ADD X, Y
  IFLT X, COLUMNS, @fits
  RTS
@fits:
  LOAD Y, at_col
  STORE at_col, X
  SUB X, Y
  STORE shift_cols, X
  LDI X, 0
  STORE shift_from, X
  STORE shift_all, X
  LOAD X, copied
  IFEQ X, 1, @adjust
  LDI X, 0 ; A formula that was moved stays the same
  STORE shift_rows, X
  STORE shift_cols, X
@adjust:
  CALL adjust
  GOTO put_cell
@step: ; X = Y - X if it goes backwards
  LOAD Z, backwards
  IFEQ Z, 0, @forwards
  SUB Y, X
  LDR X, Y
@forwards:
  RTS
@source: ; X = Y + X % (Z - Y + 1)
  SUB Z, Y
  ADI Z, 1
@again:
  IFLESS X, Z, @inside
  SUB X, Z
  GOTO @again
@inside:
  ADD X, Y
  RTS

; edit = the text of cell. The references of a formula move by shift_rows and
; shift_cols if their row is not less than shift_from, those with $ only if
; shift_all is not 0.
adjust:
  CALL cell_to_formula
  LDI X, 0
  STORE at, X
  STORE edit_at, X
  STORE edit_length, X
  STORE edit, X
  LOAD X, formula
  STORE adjusting, X
@next:
  LOAD X, adjusting
  IFEQ X, '=', @formula
@character:
  LOAD Y, at
  GET X, formula, Y
  IFNZ X, @copy
  RTS
@copy:
  PSH X
  CALL edit_insert
  CALL next_char
  POP X
  CALL @is_letter ; The rest of a name is not a reference
  IFEQ X, 0, @next
  LOAD X, adjusting
  IFEQ X, '=', @name
  GOTO @next
@name:
  CALL capital
  CALL @is_letter
  IFNZ X, @character
  GOTO @next
@is_letter:
  LDR Y, X
  LDI X, $DF
  AND Y, X
  LDI X, 0
  IFLT Y, 'A', @no_letter
  IFLT Y, 'Z' + 1, @letter
@no_letter:
  RTS
@letter:
  LDI X, 1
  RTS

@formula:
  CALL read_reference
  IFEQ X, 0, @character
  LOAD X, ref_fixed
  LDI Y, 1
  AND Y, X
  IFEQ Y, 0, @column
  LDI X, '$'
  CALL edit_insert
  LOAD X, shift_all
  IFEQ X, 0, @same_column
@column:
  LOAD X, ref_col
  LOAD Y, shift_cols
  ADD X, Y
  STORE ref_col, X
  IFLT X, COLUMNS, @same_column
  LDI X, '?' ; Outside of the sheet, this makes it an error
  CALL edit_insert
  GOTO @row
@same_column:
  LOAD X, ref_col
  ADI X, 'A'
  CALL edit_insert
@row:
  LOAD X, ref_fixed
  IFLT X, 2, @move_row
  LDI X, '$'
  CALL edit_insert
  LOAD X, shift_all
  IFEQ X, 0, @same_row
@move_row:
  LOAD X, ref_row
  LOAD Y, shift_from
  IFLESS X, Y, @same_row
  LOAD Y, shift_rows
  ADD X, Y
  STORE ref_row, X
  IFLT X, ROWS, @same_row
  LDI X, '?'
  CALL edit_insert
  GOTO @next
@same_row:
  LOAD X, ref_row
  ADI X, 1
  CALL insert_number
  GOTO @next

; Inserts the number X
insert_number:
  LDI Y, 100
  LDI Z, 0
  CALL @digit
  LDI Y, 10
  CALL @digit
  ADI X, '0'
  GOTO edit_insert
@digit: ; Z is not 0 if there was a digit
  PSH Z
  LDI Z, '0'
@subtract:
  IFLESS X, Y, @found
  SUB X, Y
  ADI Z, 1
  GOTO @subtract
@found:
  POP Y
  IFNZ Y, @insert
  IFEQ Z, '0', @zero
@insert:
  PSH X
  LDR X, Z
  CALL edit_insert
  POP X
  LDI Z, 1
  RTS
@zero:
  LDI Z, 0
  RTS

ROW_BYTES = COLUMNS * 2

insert_row:
  PUT at_row, ROWS - 1 ; The last one disappears
  CALL free_row
  LOAD X, cur_row
  CALL row_place
  STOREW move_from
  LDI X, ROW_BYTES
  CALL add2
  STOREW move_to
  LDI Y, 1
  CALL shift_records
  LDI X, 1
  LOAD Y, cur_row
  GOTO shift_formulas

delete_row:
  COPY at_row, cur_row
  CALL free_row
  LOAD X, cur_row
  CALL row_place
  STOREW move_to
  LDI X, ROW_BYTES
  CALL add2
  STOREW move_from
  LDI Y, $FF
  CALL shift_records
  LDI X, $FF
  LOAD Y, cur_row
  ADI Y, 1

; After that: the references to row Y and those after it move by X
shift_formulas:
  STORE shift_rows, X
  STORE shift_from, Y
  PUT shift_cols, 0
  PUT shift_all, 1
  CALL used_cells
  LDI X, 0
@row:
  STORE at_row, X
  LDI X, 0
@column:
  STORE at_col, X
  CALL load_cell
  IFEQ X, 0, @next
  LOAD X, cell + CELL_KIND
  LDI Y, KIND_FORMULA
  AND X, Y
  IFEQ X, 0, @next
  CALL adjust
  CALL put_cell
@next:
  LOAD X, at_col
  LOAD Y, last_col
  ADI X, 1
  IFLESS Y, X, @next_row
  GOTO @column
@next_row:
  LOAD X, at_row
  LOAD Y, last_row
  ADI X, 1
  IFLESS Y, X, @end
  GOTO @row
@end:
  PUT copied, 0
  CALL mark_all
  CALL changed
  GOTO update

; Y:Z = place of row X in the index
row_place:
  STORE at_row, X
  PUT at_col, 0
  GOTO index_at

; Deletes the cells in at_row
free_row:
  LDI X, 0
@next:
  STORE at_col, X
  CALL free_cell
  LOAD X, at_col
  ADI X, 1
  IFLT X, COLUMNS, @next
  RTS

; Moves the rest of the index, then the records after the cursor belong to
; another row: + Y
shift_records:
  STORE shift_rows, Y
  LDI X, ROWS - 1 ; The rows after the cursor
  LOAD Y, cur_row
  SUB X, Y
  CALL row_place ; Their size
  STOREW move_size
  CALL store_move
  LOAD X, shift_rows ; The new or the last row is empty
  LDI Y, ROWS - 1
  IFEQ X, $FF, @empty
  LOAD Y, cur_row
@empty:
  LDR X, Y
  CALL row_place
  LDI X, ROW_BYTES
@clear:
  PSH X
  LDI X, 0
  CALL store_put
  POP X
  SUI X, 1
  IFNZ X, @clear

  CALL walk_start
@next:
  CALL walk_next
  IFEQ X, 0, @end
  LOAD X, cell + CELL_ROW
  LOAD Y, cur_row
  IFLESS X, Y, @next
  LOAD Y, shift_rows
  ADD X, Y
  PSH X
  LOADW record
  CALL store_step
  POP X
  CALL store_write
  GOTO @next
@end:
  RTS

;------------------------------------ Mouse -----------------------------------

click: ; Column Y, row Z
  IFLT Z, HEADER_TOP - 1, @edit
  IFLT Z, GRID_TOP, loop
  CALL find_mouse
  IFEQ X, 0, loop
  LOAD X, editing
  IFEQ X, 0, @select
  CALL needs_reference
  IFNZ X, @reference
  LOAD X, new_row
  PSH X
  LOAD X, new_col
  PSH X
  CALL finish_edit
  POP X
  STORE new_col, X
  POP X
  STORE new_row, X
@select:
  CALL mark_selection
  LOAD X, new_row
  STORE cur_row, X
  LOAD Y, new_col
  STORE cur_col, Y
  LOAD Z, KEY_MODS
  LDI M, 1
  AND Z, M
  IFNZ Z, @shift
  STORE anchor_row, X
  STORE anchor_col, Y
@shift:
  CALL mark_selection
  INT DRAW_BEGIN
  CALL draw_marked
  CALL draw_edit
  INT DRAW_END
@drag:
  CALL drag_cell
  IFEQ X, 0, loop
  CALL mark_selection
  COPY cur_row, new_row
  COPY cur_col, new_col
  CALL mark_selection
  INT DRAW_BEGIN
  CALL draw_marked
  CALL draw_edit
  INT DRAW_END
  GOTO @drag

@edit:
  LOAD X, editing
  IFNZ X, loop
  CALL cell_to_edit
  PUT editing, 2
  CALL draw_edit
  GOTO loop

@reference: ; The cell gets into the formula, or a range
  COPY to_row, new_row
  COPY to_col, new_col
  CALL @insert
  CALL draw_edit
@wait:
  CALL drag_cell
  IFNZ X, @wait
  LOAD X, new_row
  LOAD Y, to_row
  EOR X, Y
  LOAD Y, new_col
  LOAD Z, to_col
  EOR Y, Z
  IOR X, Y
  IFEQ X, 0, loop
  LDI X, ':'
  CALL edit_insert
  CALL @insert
  CALL draw_edit
  GOTO loop
@insert:
  LOAD X, new_col
  ADI X, 'A'
  CALL edit_insert
  LOAD X, new_row
  ADI X, 1
  GOTO insert_number

; X is not 0 if the edited text is a formula, and something is needed at the
; cursor
needs_reference:
  LOAD X, edit
  IFEQ X, '=', @formula
@no:
  LDI X, 0
  RTS
@formula:
  LOAD Y, edit_at
  IFEQ Y, 0, @no
@space:
  SUI Y, 1
  GET X, edit, Y
  IFEQ X, ' ', @space
  LDI Z, 0
@next:
  GET Y, @before, Z
  IFEQ Y, 0, @no
  IFSAME X, Y, @yes
  ADI Z, 1
  GOTO @next
@yes:
  LDI X, 1
  RTS
@before: .DEF "=+-*/(,;<>:", 0

; Waits until the mouse is on another cell: new_row and new_col. X is 0 if the
; button is released.
drag_cell:
  LOAD X, mouse_buttons
  LDI Y, BUTTON_LEFT
  AND X, Y
  IFNZ X, @held
  RTS
@held:
  LDI X, $80
  SIR X
  LOAD2 mouse_x
  STORE2 click_x
  LOAD Z, mouse_row
  LDI X, 0
  SIR X
  SUI Z, 24 ; The inside of the window
  IFLT Z, GRID_TOP, drag_cell
  IFLT Z, 180, @inside
  GOTO drag_cell
@inside:
  LOAD X, new_row
  PSH X
  LOAD X, new_col
  PSH X
  CALL find_mouse
  POP Y
  POP Z
  IFEQ X, 0, @again
  LOAD X, new_col
  EOR X, Y
  LOAD Y, new_row
  EOR Y, Z
  IOR X, Y
  IFNZ X, @end
  GOTO drag_cell
@again:
  STORE new_col, Y
  STORE new_row, Z
  GOTO drag_cell
@end:
  RTS

; new_row and new_col = the cell at click_x and row Z, X is 0 if there is none
find_mouse:
  SUI Z, GRID_TOP
  LOAD X, view_row
@row:
  IFLT Z, ROW_HEIGHT, @row_found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  GOTO @row
@row_found:
  IFLT X, ROWS, @valid
@none:
  LDI X, 0
  RTS
@valid:
  LOAD Y, view_row
  LDR Z, X
  SUB Z, Y
  IFLT Z, GRID_ROWS, @visible
  GOTO @none
@visible:
  STORE new_row, X
  LOAD2 click_x ; Pixels -> column of 8 pixels in the window
  SHR Z
  SHR Z
  SHR Z
  IFEQ Y, 0, @left
  ADI Z, 32
@left:
  IFLT Z, GRID_LEFT + 1, @none
  SUI Z, 1
  LOAD X, view_col
@column:
  GET Y, col_ends, X
  IFLESS Z, Y, @found
  LOAD Y, view_end
  ADI X, 1
  IFLESS X, Y, @column
  GOTO @none
@found:
  STORE new_col, X
  LDI X, 1
  RTS

edit_part_end:
  .RES PART_AREA + PART_SIZE - edit_part_end ; An error here means that it is too long
