; For apps of Studio08 that change only a part of a source file: a picture, a
; window, a list of sounds. The other lines stay the same.
;
; The app includes this, filemenu.asm, filedata.asm, stream.asm and words.asm. It
; has to contain these:
;
;   clear_block  Makes the document empty
;   find_block   The next line is in text_line: X is not 0 if the part starts here
;   in_block     The same: X is not 0 if the line still belongs to it
;   end_block    After the last line of the file
;   write_block  Writes the new lines with write_text, write_byte...
;   write_header The first lines of a new file
;   source       512 bytes at the start of a page, and after that:
;   text_line    256 bytes for a line, a 0 is after it

new_file:
  LDI X, 0
  STORE has_source, X
  STORE block_found, X
  STORE state_swap, X
  GOTO clear_block

; Reads the file, and finds the part
load_data:
  CALL clear_block
  CALL source_start
  LDI X, 0
  STORE block_found, X ; 1: this is the part, 2: it was before this
  PUT2 line_at, 0
  PUT2 block_start, 0
  PUT2 block_count, 0
@next:
  CALL source_line
  IFNZ X, @line
  LOAD X, source_error
  IFNZ X, @problem
  LOAD X, block_found
  IFNZ X, @found
  LOAD2 line_at ; A new part will be at the end
  STORE2 block_start
@found:
  CALL end_block
  INT FILE_CLOSE
  PUT has_source, 1
  GOTO swap_state
@problem:
  IFEQ X, $FF, @long
  GOTO set_message
@long:
  TEXT text_long
  STORE2 message
  RTS

@line:
  LOAD X, block_found
  IFEQ X, 0, @search
  IFEQ X, 2, @count
  CALL in_block
  IFNZ X, @inside
  PUT block_found, 2
  GOTO @count
@search:
  CALL find_block
  IFEQ X, 0, @count
  PUT block_found, 1
  LOAD2 line_at
  STORE2 block_start
@inside:
  INC2 block_count
@count:
  INC2 line_at
  GOTO @next

swap_state: ; Exchanges the folder of the source and the open one
  LDI Z, 0
@byte:
  GET X, desktop_state, Z
  GET Y, source_state, Z
  SET source_state, Z, X
  LOAD X, state_swap
  IFEQ X, 0, @keep
  SET desktop_state, Z, Y
@keep:
  ADI Z, 1
  IFLT Z, DESKTOP_STATE_BYTES, @byte
  RTS

; Writes the source with the new part, X = FILE_...
write_data:
  CALL write_start
  PUT2 new_lines, 0
  LOAD X, has_source
  IFNZ X, @copy
  CALL write_header
  LOAD2 new_lines
  STORE2 block_start
  CALL write_part_lines
  GOTO @end

@copy:
  INT FILE_SWAP ; The old one
  PUT state_swap, 1
  CALL swap_state
  CALL document_folder
  IFNZ X, @not_open
  TEXT name
  INT FILE_OPEN
@not_open:
  PSH X
  CALL swap_state
  PUT state_swap, 0
  POP X
  STORE source_error, X
  IFNZ X, @source_problem
  CALL source_start
  PUT2 line_at, 0
@next:
  LOAD2 line_at
  LOAD X, block_start
  EOR Y, X
  LOAD X, block_start + 1
  EOR Z, X
  IOR Y, Z
  IFNZ Y, @line
  INT FILE_SWAP
  CALL write_part_lines
  INT FILE_SWAP
  LOAD2 block_count ; The old lines are skipped
@skip:
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @line
  LDI X, 1
  CALL sub2
  PSH Y
  PSH Z
  CALL source_line
  POP Z
  POP Y
  IFNZ X, @skip
@line:
  CALL source_line
  IFEQ X, 0, @source_end
  INT FILE_SWAP
  TEXT text_line
  CALL write_text
  CALL new_line
  INT FILE_SWAP
  INC2 line_at
  GOTO @next
@source_end:
  LOAD X, source_error
@source_problem:
  PSH X
  INT FILE_CLOSE
  INT FILE_SWAP
  POP X
  STORE file_error, X ; write_end does nothing then

@end:
  CALL write_end
  IFNZ X, @failed
  LOAD2 part_lines
  STORE2 block_count
  PUT has_source, 1
  CALL swap_state
  LDI X, FILE_OK
@failed:
  RTS

write_part_lines:
  PUT2 new_lines, 0
  CALL write_block
  LOAD2 new_lines
  STORE2 part_lines
  RTS

;------------------------------- Reading lines --------------------------------

source_start:
  LOAD2 FILE_SIZE + 1
  STORE2 source_left
  LDI X, 0
  STORE source_error, X
  PUT source_page, (source >> 8) + 2 ; It is empty
  PUT source_low, 0
  RTS

; The next line -> text_line, X is 0 at the end, or if there is a problem
source_line:
  LDI Y, 0
  LOAD X, source_page
  IFEQ X, (source >> 8) + 2, @load
@again:
  STORE @read + 1, X
  LOAD Z, source_low
@read:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  ADI Z, 1
  IFLT X, '\n' + 1, @special
@put:
  LDI M, text_line >> 8
  LDR N, Y
  STM X
  ADI Y, 1
  IFEQ Y, 255, @long
@byte:
  IFNZ Z, @read
  INC @read + 1
  IFLT X, (source >> 8) + 2, @read
@load:
  CALL source_load
  IFNZ X, @end ; The last line has no '\n'
  LDI X, source >> 8
  GOTO @again
@special:
  IFEQ X, '\n', @done
  IFEQ X, 0, @last
  GOTO @put
@last:
  STORE source_low, Z
  LDI X, (source >> 8) + 2
  STORE source_page, X
@end:
  LDR X, Y
  IFNZ X, @finish
  RTS
@done:
  STORE source_low, Z
  LOAD X, @read + 1
  IFNZ Z, @same_page
  ADI X, 1
@same_page:
  STORE source_page, X
@finish:
  LDI X, 0
  SET text_line, Y, X
  STORE line_length, Y
  LDI X, 1
  RTS
@long:
  PUT source_error, $FF
  LDI X, 0
  RTS

; The next 512 bytes, a 0 is after the last one. X is not 0 at the end.
source_load:
  PSH Y
  PUT source_low, 0
  LOAD2 source_left
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  PUT IO_ADDR_H, source >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  STORE source_error, X
  IFNZ X, @end
  LOAD2 source_left
  IFLT Y, 2, @part
  SUI Y, 2
  STORE2 source_left
  GOTO @ready
@part:
  ADI Y, source >> 8
  LDR M, Y
  LDR N, Z
  LDI X, 0
  STM X
  PUT2 source_left, 0
@ready:
  LDI X, 0
  POP Y
  RTS
@end:
  LDI X, 1
  POP Y
  RTS

;--------------------------------- Writing lines -------------------------------

write_text: ; Y:Z
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  CALL write_byte
  ADI Z, 1
  IFNZ Z, write_text
  ADI Y, 1
  GOTO write_text
@end:
  RTS

new_line:
  LDI X, '\n'
  CALL write_byte
  INC2 new_lines
  RTS

write_comma:
  LDI X, ','
  CALL write_byte
  LDI X, ' '
  GOTO write_byte

write_string: ; Y:Z in quotes
  LDI X, '"'
  CALL write_byte
  CALL write_text
  LDI X, '"'
  GOTO write_byte

write_small: ; X, a number up to 255
  LDI Y, 0
  LDR Z, X
write_number: ; Y:Z
  STORE2 number
  PUT digit_written, 0
  LDI X, 0
@power: ; 10000, 1000, 100, 10, 1
  STORE digit_index, X
  GET Y, digit_powers, X
  ADI X, 1
  GET Z, digit_powers, X
  STORE2 digit_power
  PUT digit, '0'
@subtract:
  LOAD2 number
  LOAD X, digit_power
  IFLESS Y, X, @done
  IFLESS X, Y, @fits
  LOAD X, digit_power + 1
  IFLESS Z, X, @done
@fits:
  LOAD X, digit_power + 1
  CALL sub2
  LOAD X, digit_power
  SUB Y, X
  STORE2 number
  INC digit
  GOTO @subtract
@done:
  LOAD X, digit_index
  IFEQ X, 8, @write ; The last one is always there
  LOAD Y, digit_written
  LOAD X, digit
  SUI X, '0'
  IOR X, Y
  IFEQ X, 0, @next
@write:
  LOAD X, digit
  STORE digit_written, X
  CALL write_byte
@next:
  LOAD X, digit_index
  ADI X, 2
  IFLT X, 10, @power
  RTS

digit_powers: .DEF 10000 >> 8, 10000 & $FF, 1000 >> 8, 1000 & $FF, 0, 100, 0, 10, 0, 1

;----------------------------- Understanding a line ----------------------------

; line_place is the next letter in text_line. X = that letter without spaces before
; it, 0 at the end.
line_char:
  LOAD Z, line_place
@next:
  GET X, text_line, Z
  IFEQ X, ' ', @space
  STORE line_place, Z
  RTS
@space:
  ADI Z, 1
  GOTO @next

; X is not 0 if the text at Y:Z is there, then line_place is after it
line_is:
  STORE2 compared
  CALL line_char
  LDI Z, 0
@next:
  LOAD X, compared
  LOAD N, compared + 1
  LDR M, X
  LDR O, Z
  LDM Y
  LDI O, 0
  IFEQ Y, 0, @same
  LOAD X, line_place
  ADD X, Z
  GET X, text_line, X
  ADI Z, 1
  IFSAME X, Y, @next
  LDI X, 0
  RTS
@same:
  LOAD X, line_place
  ADD X, Z
  STORE line_place, X
  LDI X, 1
  RTS

line_comma: ; After a value
  CALL line_char
  IFEQ X, ',', @skip
  RTS
@skip:
  INC line_place
  RTS

; number = the decimal number there, and the comma after it is skipped. X is 0 if
; there is none. A negative one is the same as in a byte.
line_number:
  PUT2 number, 0
  PUT digit_written, 0
  STORE negative, X
  CALL line_char
  IFEQ X, '-', @minus
@digit:
  LOAD Z, line_place
  GET X, text_line, Z
  SUI X, '0'
  IFLT X, 10, @more
  LOAD X, negative
  IFEQ X, 0, @end
  LOAD Z, number + 1
  LDI X, 0
  SUB X, Z
  STORE number + 1, X
@end:
  CALL line_comma
  LOAD X, digit_written
  RTS
@minus:
  PUT negative, 1
  INC line_place
  GOTO @digit
@more:
  STORE digit, X
  LOAD2 number ; * 10
  LDI X, 9
@times:
  STORE digit_index, X
  LOAD X, number + 1
  CALL add2
  LOAD X, number
  ADD Y, X
  LOAD X, digit_index
  SUI X, 1
  IFNZ X, @times
  LOAD X, digit
  CALL add2
  STORE2 number
  INC line_place
  PUT digit_written, 1
  GOTO @digit

; Copies the letters of a name there to Y:Z, at most name_max with the 0
line_name:
  STORE2 copied_to
  CALL line_char
  LDI Y, 0
@next:
  LOAD Z, line_place
  GET X, text_line, Z
  IFLT X, '0', @end
  IFLT X, '9' + 1, @letter
  IFLT X, 'A', @end
  IFLT X, 'z' + 1, @letter
@end:
  LDI X, 0
  GOTO copy_put
@letter:
  CALL copy_letter
  GOTO @next

; The same for a text in quotes, X is 0 if there is none
line_string:
  STORE2 copied_to
  CALL line_char
  LDI Y, 0
  IFEQ X, '"', @start
  CALL copy_put ; X does not matter
  LDI X, 0
  RTS
@start:
  INC line_place
@next:
  LOAD Z, line_place
  GET X, text_line, Z
  IFEQ X, 0, @end
  IFEQ X, '"', @quote
  CALL copy_letter
  GOTO @next
@quote:
  INC line_place
@end:
  LDI X, 0
  CALL copy_put
  CALL line_comma
  LDI X, 1
  RTS

copy_letter: ; X, only if there is place for it. Y = place in the copy
  LOAD Z, name_max
  SUI Z, 1
  IFLESS Y, Z, @fits
  GOTO @skip
@fits:
  CALL copy_put
  ADI Y, 1
@skip:
  INC line_place
  RTS

copy_put:
  PSH X
  LOAD X, copied_to
  LOAD N, copied_to + 1
  LDR M, X
  LDR O, Y
  POP X
  STM X
  LDI O, 0
  RTS

text_long: .DEF "A line of this file is too\nlong.", 0

;------------------------------------ Data ------------------------------------

has_source:  .RES 1 ; 1 if the file on the disk contains the other lines
block_found: .RES 1
block_start: .RES 2 ; Its first line
block_count: .RES 2 ; How many lines it has
line_at:     .RES 2
new_lines:   .RES 2
part_lines:  .RES 2
line_length: .RES 1
line_place:  .RES 1
source_left: .RES 2
source_page: .RES 1
source_low:  .RES 1
source_error: .RES 1
source_state: .RES DESKTOP_STATE_BYTES
state_swap:  .RES 1
number:      .RES 2
digit:       .RES 1
digit_index: .RES 1
digit_power: .RES 2
digit_written: .RES 1
negative:    .RES 1
compared:    .RES 2
copied_to:   .RES 2
name_max:    .RES 1
