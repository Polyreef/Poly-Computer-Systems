; Part 1 of Sheet: printing

;------------------------------------ Print -----------------------------------

; The used cells, the columns that do not fit are on the next pages
print:
  LOAD X, view_col
  PSH X
  CALL print_start
  CALL used_cells
  PUT printing, 1
  LDI X, 0
@part:
  STORE view_col, X
  LDI Z, 0 ; As many columns as possible
@columns:
  SET col_starts, X, Z
  GET Y, col_widths, X
  ADD Z, Y
  SET col_ends, X, Z
  IFLT Z, LINE_BYTES + 1, @column_fits
  GOTO @found
@column_fits:
  LOAD Y, last_col
  ADI X, 1
  IFLESS Y, X, @found
  GOTO @columns
@found:
  STORE view_end, X
  LDI X, 0
@row:
  STORE draw_row, X
  LDI X, ROW_HEIGHT
  CALL print_need
  CALL render_row
  LDI X, ROW_HEIGHT
  CALL print_line
  LOAD X, draw_row
  LOAD Y, last_row
  ADI X, 1
  IFLESS Y, X, @part_end
  GOTO @row
@part_end:
  LOAD X, view_end
  LOAD Y, last_col
  IFLESS Y, X, @end
  CALL print_end_page
  LDI X, 2
  CALL print_command
  CALL print_new_page
  LOAD X, view_end
  GOTO @part
@end:
  PUT printing, 0
  POP X
  STORE view_col, X
  CALL lay_columns
  CALL print_end
  GOTO loop

.INC "print.asm"

print_part_end:
  .RES PART_AREA + PART_SIZE - print_part_end ; An error here means that it is too long
