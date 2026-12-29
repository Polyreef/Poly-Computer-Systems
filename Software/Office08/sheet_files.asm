; Part 0 of Sheet: files

;------------------------------------ Files -----------------------------------

new_file:
  CALL cells_start
  LDI Z, 0
@column:
  LDI X, DEFAULT_WIDTH
  SET col_widths, Z, X
  LDI X, ALL_DIGITS
  SET col_digits, Z, X
  ADI Z, 1
  IFLT Z, COLUMNS, @column
  LDI X, 0
  STORE cur_row, X
  STORE cur_col, X
  STORE anchor_row, X
  STORE anchor_col, X
  STORE view_row, X
  STORE view_col, X
  STORE copied, X
  STORE editing, X
  STORE printing, X
  GOTO lay_columns

; A sheet is: version, widths and digits of the columns, then for each cell: row,
; column, length and text
load_data:
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  STORE loaded_type, X
  CALL read_start
  LOAD X, loaded_type
  IFEQ X, TYPE_TEXT, @csv
  IFEQ X, TYPE_SHEET, @sheet
@wrong:
  PUT2 message, text_wrong
  RTS
@sheet:
  CALL read_byte
  IFEQ X, FILE_VERSION, @known
  GOTO @wrong
@known:
  LDI Z, 0
@columns:
  PSH Z
  CALL read_byte
  POP Z
  SET col_widths, Z, X ; Then col_digits
  ADI Z, 1
  IFLT Z, COLUMNS * 2, @columns
@cell:
  CALL read_byte
  IFNZ Y, @end
  IFLT X, ROWS, @row
  GOTO @wrong
@row:
  STORE at_row, X
  CALL read_byte
  IFLT X, COLUMNS, @column
  GOTO @wrong
@column:
  STORE at_col, X
  CALL read_byte
  IFLT X, TEXT_MAX + 1, @length
  GOTO @wrong
@length:
  STORE edit_length, X
  LDI Z, 0
@text:
  LOAD X, edit_length
  IFSAME X, Z, @text_end
  PSH Z
  CALL read_byte
  POP Z
  SET edit, Z, X
  ADI Z, 1
  GOTO @text
@text_end:
  LDI X, 0
  SET edit, Z, X
  CALL put_cell
  LOAD X, message
  IFEQ X, 0, @cell
  RTS

@csv: ; Values with , or ; or Tab between them
  LDI X, 0
  STORE at_row, X
@csv_row:
  PUT at_col, 0
@csv_cell:
  CALL csv_value
  LOAD Y, at_col
  IFLT Y, COLUMNS, @put
  GOTO @csv_next
@put:
  PSH X
  CALL put_cell
  POP X
@csv_next: ; X = the character after it
  IFEQ X, 0, @csv_end
  IFEQ X, '\n', @new_row
  INC at_col
  GOTO @csv_cell
@new_row:
  INC at_row
  LOAD Y, message
  IFNZ Y, @csv_end
  IFLT X, ROWS, @csv_row
@csv_end:
  TEXT no_name ; The text stays, this is a new sheet
  CALL set_name
  PUT modified, 1
@end:
  LOAD X, file_error
  IFNZ X, set_message
  CALL lay_columns
  GOTO calculate

write_sheet:
  CALL write_start
  LOAD X, exporting
  IFNZ X, @csv
  LDI X, FILE_VERSION
  CALL write_byte
  LDI Z, 0
@columns:
  GET X, col_widths, Z
  CALL write_byte
  ADI Z, 1
  IFLT Z, COLUMNS * 2, @columns
  CALL walk_start
@next:
  CALL walk_next
  IFEQ X, 0, write_end
  CALL load_record
  LOAD X, cell + CELL_ROW
  CALL write_byte
  LOAD X, cell + CELL_COL
  CALL write_byte
  LOAD X, cell + CELL_SIZE
  SUI X, CELL_TEXT
  CALL write_byte
  LDI Z, 0
@text:
  GET X, cell + CELL_TEXT, Z
  IFEQ X, 0, @next
  CALL write_byte
  ADI Z, 1
  GOTO @text

@csv: ; The values
  CALL used_cells
  LDI X, 0
@row:
  STORE at_row, X
  LDI X, 0
@column:
  STORE at_col, X
  CALL load_cell
  IFEQ X, 0, @after
  LOAD X, cell + CELL_KIND
  IFEQ X, KIND_TEXT, @label
  CALL value_text
  LDI Z, 0
@value:
  GET X, shown, Z
  IFEQ X, 0, @after
  CALL write_byte
  ADI Z, 1
  GOTO @value
@label:
  LDI X, '"'
  CALL write_byte
  LDI Z, 0
@letter:
  GET X, cell + CELL_TEXT, Z
  IFEQ X, 0, @label_end
  CALL write_byte
  IFEQ X, '"', @twice
@letter_end:
  ADI Z, 1
  GOTO @letter
@twice:
  CALL write_byte
  GOTO @letter_end
@label_end:
  LDI X, '"'
  CALL write_byte
@after:
  LOAD X, at_col
  LOAD Y, last_col
  IFSAME X, Y, @row_end
  LDI X, ','
  CALL write_byte
  LOAD X, at_col
  ADI X, 1
  GOTO @column
@row_end:
  LDI X, '\n'
  CALL write_byte
  LOAD X, at_row
  LOAD Y, last_row
  ADI X, 1
  IFLESS Y, X, write_end
  GOTO @row

.INC "csv.asm"
.INC "export.asm"
.INC "../Apps/filemenu.asm"

text_save_as:  .DEF "Save it with this name:", 0
text_discard:  .DEF "The sheet is not saved.\nContinue without saving it?", 0
text_wrong:    .DEF "This file is not a sheet.", 0
name_temporary: .DEF "Sheet new file", 0

files_end:
  .RES PART_AREA + PART_SIZE - files_end ; An error here means that it is too long
