; Printing: a page has 544 rows of 384 dots, line_bits is in its middle

PRINT_TOP    = 28 ; Empty rows
PRINT_LIMIT  = 1032 ; Of the 1088 rows of the printer, 2 for each of ours
PRINT_BOTTOM = 1050
PRINT_MARGIN = 5 ; Bytes on both sides

print_start:
  PUT print_page, 0
  PUT PRINT_MODE, 1
  TEXT print_window
  INT WINDOW_OPEN
print_new_page:
  INC print_page
  LDI X, PRINT_TOP
  GOTO print_feed

; Leaves out X rows
print_feed:
  LDR Y, X
  CALL print_wait
  STORE PRINT_FEED, Y
  STORE PRINT_FEED, Y
  RTS

print_wait: ; Y and Z do not change
  LOAD X, PRINT_STATUS
  IFLT X, $80, @end
  GOTO print_wait
@end:
  RTS

; The next X rows have to be on the same page. This can start a new one, so
; line_bits must be empty before it.
print_need:
  SHL X
  PSH X
  CALL print_wait
  LOAD2 PRINT_LINE_H
  POP X
  CALL add2
  IFLT Y, PRINT_LIMIT >> 8, @fits
  IFLT Z, PRINT_LIMIT & $FF, @fits
  CALL print_end_page
  LDI X, 2
  CALL print_command
  GOTO print_new_page
@fits:
  RTS

print_command:
  LDR Y, X
  CALL print_wait
  STORE PRINT_COMMAND, Y
  RTS

; The number of the page
print_end_page:
  CALL print_wait
  LOAD X, PRINT_LINE_H
  LOAD Y, PRINT_LINE_L
  IFLT X, PRINT_BOTTOM >> 8, @feed
  IFLT Y, PRINT_BOTTOM & $FF, @feed
  GOTO @number
@feed:
  PUT PRINT_FEED, 1
  GOTO print_end_page
@number:
  CALL type_clear
  PUT type_style, 0
  PUT type_col, 17
  TEXT print_text_page
  CALL type_text
  LOAD X, print_page
  CALL type_number
  LDI X, FONT_ROWS

; Prints X rows of line_bits
print_line:
  STORE print_rows, X
  TEXT line_bits
  STORE2 print_from
@row:
  CALL print_wait
  CALL @margin
  LOAD2 print_from
  LDI X, LINE_BYTES
  STORE print_left, X
@byte:
  LDR M, Y
  LDR N, Z
  LDM X
  STORE PRINT_DATA, X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  DEC print_left
  IFNZ X, @byte
  STORE2 print_from
  CALL @margin
  DEC print_rows
  IFNZ X, @row
  RTS
@margin:
  LDI X, 0
  LDI Y, PRINT_MARGIN
@next:
  STORE PRINT_DATA, X
  SUI Y, 1
  IFNZ Y, @next
  RTS

; Ends the document
print_end:
  CALL print_end_page
  LDI X, 3
  CALL print_command
  CALL print_wait
  TEXT print_window
  INT WINDOW_CLOSE
  RTS

print_draw:
  WRITE 3, 12, print_text
  RTS

print_window: WINDOW 10, 80, 20, 46, 0, print_text_title, print_draw, 0
print_text_title: .DEF "Printer", 0
print_text:       .DEF "Printing...", 0
print_text_page:  .DEF "Page ", 0

print_page: .RES 1
print_rows: .RES 1
print_left: .RES 1
print_from: .RES 2
