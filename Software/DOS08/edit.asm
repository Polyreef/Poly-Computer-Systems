; DOS08 - EDIT [file]
;
; A text editor for the whole screen. The text itself is in edit08.asm.

.INC "dos08.asm"

buffer   = $4000 ; Until PROGRAM_END
TEXT_MAX = PROGRAM_END - buffer

line     = $3C00 ; For paths.asm
argument = $3C80
path     = $3D00
leaf     = $3D80
part     = $3E00
document = $3E80 ; Path of the text, or empty
new_name = $3F00

COLUMNS = 79
ROWS    = 23 ; Between the title and the last row
BAR     = 80 ; Characters in those

TITLE  = VIDEO
STATUS = VIDEO + 24 * BAR

KEY_SAVE    = KEY_F1 + 1 ; F2
KEY_SAVE_AS = KEY_F1 + 2 ; F3

DOS_PROGRAM 32, 0

  CALL new_text
  LDI X, 0
  STORE modified, X
  STORE message, X
  STORE document, X
  STORE position, X
  TEXT dos_arguments
  STORE2 copy_from
  TEXT line
  CALL copy_text
  CALL get_word
  IFEQ X, 0, @start
  TEXT argument
  STORE2 copy_from
  TEXT document
  CALL copy_text
  CALL load
  LOAD2 message
  IFEQ Y, 0, @start
  LOAD X, opened
  IFEQ X, 0, @start ; A new file
  INT PRINT ; Nothing can be edited
  LDI X, '\n'
  INT PUT_CHAR
  RTS

@start:
  INT CLEAR
  CALL draw_title
  CALL draw_status
  LDI X, 0
  CALL layout_all

loop:
  CALL follow_cursor
  LOAD X, title_modified ; The mark of a changed text
  LOAD Y, modified
  EOR X, Y
  IFEQ X, 0, @title_ok
  CALL draw_title
@title_ok:
  LOAD X, message
  IFEQ X, 0, @no_message
  CALL draw_status
@no_message:
  LOAD X, column
  LOAD Y, row
  ADI Y, 1
  INT MOVE_CURSOR
  INT GET_KEY
  PSH X
  LOAD X, noticed ; A message disappears with the next key
  IFEQ X, 0, @key
  CALL draw_status
@key:
  POP Y
  IFEQ Y, KEY_ESCAPE, quit
  IFEQ Y, KEY_SAVE, @save
  IFEQ Y, KEY_SAVE_AS, @save_as
  CALL edit_key
  GOTO loop
@save:
  CALL save
  GOTO loop
@save_as:
  CALL save_as
  GOTO loop

quit:
  LOAD X, modified
  IFEQ X, 0, @end
  TEXT text_quit
  CALL ask
  IFEQ X, 'N', @end
  IFEQ X, 'Y', @save
  CALL draw_status
  GOTO loop
@save:
  CALL draw_status
  CALL save
  LOAD X, modified
  IFNZ X, loop ; It was not possible, or it was cancelled
@end:
  INT CLEAR
  RTS

;----------------------------------- Drawing ----------------------------------

; Draws the line in line_row, for edit08.asm
draw_line:
  LOAD X, line_row
  TEXT VIDEO + BAR
@multiply:
  IFEQ X, 0, @address
  SUI X, 1
  ADI Z, BAR
  IFLT Z, BAR, @carry
  GOTO @multiply
@carry:
  ADI Y, 1
  GOTO @multiply
@address:
  STORE2 draw_to
  LDI Z, 0
@next:
  LOAD Y, line_length
  POINT @inside
  JLR Z, Y
  LDI X, ' '
  GOTO @character
@inside:
  POINT text_line
  LDR O, Z
  LDM X
  LDI O, 0
  IFLT X, ' ', @unknown
  IFLT X, $7F, @character
@unknown:
  LDI X, '?'
@character:
  LOAD Y, draw_to
  LOAD N, draw_to + 1
  LDR M, Y
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, COLUMNS, @next
  RTS

; The title: name of the text, and * if it is not saved
draw_title:
  TEXT TITLE
  CALL bar_start
  TEXT text_title
  CALL bar_text
  LOAD X, document
  IFEQ X, 0, @no_name
  TEXT document
  GOTO @name
@no_name:
  TEXT text_new
@name:
  CALL bar_text
  LOAD X, modified
  STORE title_modified, X
  IFEQ X, 0, bar_end
  TEXT text_modified
  CALL bar_text
  GOTO bar_end

; The last row: the message if there is one, or the keys
draw_status:
  TEXT STATUS
  CALL bar_start
  LOAD2 message
  STORE noticed, Y ; The high byte of an address is never 0
  LDI X, 0
  STORE message, X
  IFNZ Y, @draw
  TEXT text_keys
@draw:
  CALL bar_text

; Fills the rest of the bar
bar_end:
  LOAD Z, bar_column
@next:
  IFEQ Z, BAR, @end
  LDI X, ' ' + $80
  CALL bar_put
  GOTO @next
@end:
  RTS

; Starts an inverted row at Y:Z, a row is never on 2 pages
bar_start:
  STORE2 bar_to
  PUT bar_column, 0
  RTS

; Adds the text at Y:Z to the bar
bar_text:
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  PSH Y
  PSH Z
  ADI X, $80
  CALL bar_put
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, bar_text
  ADI Y, 1
  GOTO bar_text
@end:
  RTS

; X = character, Z = the next column
bar_put:
  LOAD Z, bar_column
  IFEQ Z, BAR, @end
  LOAD Y, bar_to
  LOAD N, bar_to + 1
  LDR M, Y
  LDR O, Z
  STM X
  LDI O, 0
  ADI Z, 1
  STORE bar_column, Z
@end:
  RTS

; Shows the question at Y:Z in the last row. X = 'Y', 'N' or KEY_ESCAPE
ask:
  PSH Y
  PSH Z
  TEXT STATUS
  CALL bar_start
  POP Z
  POP Y
  CALL bar_text
  LOAD X, bar_column
  PSH X
  CALL bar_end
  POP X
  LDI Y, 24
  INT MOVE_CURSOR
@wait:
  INT GET_KEY
  CALL capital
  IFEQ X, 'Y', @end
  IFEQ X, 'N', @end
  IFEQ X, KEY_ESCAPE, @end
  GOTO @wait
@end:
  RTS

;------------------------------------ Files -----------------------------------

; Loads the text with the path in argument. If there is no such file, it will be
; a new one. If it cannot be loaded, opened is 1 and message is not 0.
load:
  PUT opened, 1
  CALL resolve
  IFNZ X, set_message
  CALL open_leaf
  IFEQ X, FILE_NOT_FOUND, @new
  IFNZ X, set_message
  GOTO load_data
@new:
  PUT opened, 0
  TEXT text_new_file
  STORE2 message
  RTS

save:
  LOAD X, document
  IFEQ X, 0, save_as
  TEXT document
  STORE2 copy_from
  TEXT new_name
  CALL copy_text
  LDI X, 0
  GOTO write_file

save_as:
  LDI Z, 0 ; The question is in the first row
@clear:
  LDI M, TITLE >> 8
  LDR N, Z
  LDI X, ' '
  STM X
  ADI Z, 1
  IFLT Z, BAR, @clear
  LDI X, 0
  LDI Y, 0
  INT MOVE_CURSOR
  SAY text_save_as
  INT READ_LINE
  IFEQ X, 0, draw_title
  STORE2 copy_from
  TEXT new_name
  CALL copy_text
  LDI X, 1
  CALL write_file
  GOTO draw_title

; Writes the text to the path in new_name. If X is not 0, it asks before
; replacing a file. The file has another name until it is complete, so the old
; one is not lost if there is a problem.
write_file:
  STORE asking, X
  TEXT new_name
  STORE2 copy_from
  TEXT argument
  CALL copy_text
  CALL resolve
  IFNZ X, set_message
  CALL open_leaf
  IFEQ X, FILE_NOT_FOUND, @write
  IFNZ X, set_message ; A folder has this name
  INT FILE_CLOSE
  LOAD X, asking
  IFEQ X, 0, @write
  TEXT text_replace
  CALL ask
  PSH X
  CALL draw_status
  POP X
  IFEQ X, 'Y', @write
  RTS

@write:
  TEXT name_temporary
  INT FILE_DELETE
  LDI X, TYPE_TEXT
  TEXT name_temporary
  INT FILE_CREATE
  IFNZ X, set_message
  CALL write_data
  STORE result, X
  INT FILE_CLOSE
  LOAD Y, result
  IOR X, Y
  IFNZ X, @failed
  TEXT leaf
  INT FILE_DELETE
  IFEQ X, FILE_NOT_FOUND, @rename
  IFNZ X, @failed
@rename:
  TEXT leaf
  STORE2 FILE_NEW
  TEXT name_temporary
  INT FILE_RENAME
  IFNZ X, @failed
  STORE modified, X
  TEXT new_name
  STORE2 copy_from
  TEXT document
  CALL copy_text
  TEXT text_saved
  STORE2 message
  RTS
@failed:
  CALL set_message
  TEXT name_temporary
  INT FILE_DELETE
  RTS

; The message for the error X
set_message:
  TEXT message_error
  IFEQ X, FILE_NOT_FOUND, @not_found
  IFEQ X, FILE_FULL, @full
  IFEQ X, FILE_NO_FS, @no_fs
  IFEQ X, FILE_BAD_NAME, @bad_name
  IFEQ X, FILE_DENIED, @folder
  IFEQ X, ERROR_DRIVE, @drive
  GOTO @set
@not_found: ; Only a folder can be missing here
  TEXT message_not_found
  GOTO @set
@full:
  TEXT message_full
  GOTO @set
@no_fs:
  TEXT message_no_fs
  GOTO @set
@bad_name:
  TEXT message_bad_name
  GOTO @set
@folder:
  TEXT message_folder
  GOTO @set
@drive:
  TEXT message_drive
@set:
  STORE2 message
  RTS

.INC "paths.asm"
.INC "../Common08/edit08.asm"

;------------------------------------ Texts -----------------------------------

text_title:    .DEF " Edit: ", 0
text_new:      .DEF "New text", 0
text_modified: .DEF " *", 0
text_keys:     .DEF " F2 Save   F3 Save as   Esc Quit", 0
text_save_as:  .DEF "Save as: ", 0
text_quit:     .DEF " Save the text? (Y/N, Esc: continue) ", 0
text_replace:  .DEF " This file already exists. Replace it? (Y/N) ", 0
text_saved:    .DEF " Saved", 0
text_new_file: .DEF " New file", 0
text_full:     .DEF " The text is too long.", 0

message_error:     .DEF " The disk cannot be used. Is there a disk in the drive?", 0
message_not_found: .DEF " There is no such folder.", 0
message_full:      .DEF " The disk is full.", 0
message_no_fs:     .DEF " The disk is not formatted, see FORMAT.", 0
message_bad_name:  .DEF " This name cannot be used.", 0
message_folder:    .DEF " This is a folder.", 0
message_drive:     .DEF " There is no such drive.", 0
message_not_text:  .DEF " This file is not a text.", 0
message_too_big:   .DEF " This file is too big, the limit is 24K.", 0

name_temporary: .DEF "Edit new file", 0

;------------------------------------ Data ------------------------------------

message:  .RES 2 ; Address, or 0
noticed:  .RES 1 ; Not 0 if a message is in the last row
modified: .RES 1
title_modified: .RES 1 ; The same, as it is in the title
opened:   .RES 1
asking:   .RES 1
result:   .RES 1

draw_to:    .RES 2
bar_to:     .RES 2
bar_column: .RES 1
program_end: ; Must be before line
