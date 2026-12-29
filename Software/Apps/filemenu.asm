; The File menu of a program that has one document: New, Open..., Save,
; Save as..., a line, Quit. A program includes this after its own code, and it
; has to contain these:
;
;   loop          Waits for the next event
;   new_file      Makes the document empty
;   load_data     Reads the document from the open file, its type is not checked
;                 yet. If there is a problem, it goes to set_message with
;                 FILE_... in X, or stores the address of a text in message.
;   write_data    Writes the document to the open file, X = FILE_...
;   window, menus
;   text_new      The title without a name
;   text_save_as, text_discard
;   pick_memory   424 free bytes
;   name_temporary  A new file has this name until it is complete
;   DOCUMENT_TYPE   TYPE_...
;
; It must set modified to 1 if the document is changed.

; Opens the window, with the file that was selected on the desktop
start_files:
  CALL new_document
  TEXT document
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @open
  CALL set_name
  CALL load
@open:
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN
  LOAD X, message
  IFNZ X, show_message
  RTS

quit:
  CALL can_discard
  IFEQ X, 0, loop
  RTS

; Item Z of the menu
file_menu:
  IFEQ Z, 0, @new
  IFEQ Z, 1, @open
  IFEQ Z, 2, @save
  IFEQ Z, 3, @save_as
  GOTO quit
@new:
  CALL can_discard
  IFEQ X, 0, loop
  CALL new_document
  GOTO redraw
@open:
  CALL can_discard
  IFEQ X, 0, loop
  LDI X, 0
  CALL pick
  IFEQ X, 0, loop
  CALL new_document
  TEXT input_text
  CALL set_name
  CALL load
  TEXT window
  INT WINDOW_REDRAW
  GOTO @message
@save:
  LOAD X, name
  IFEQ X, 0, @save_as
  CALL save
  GOTO @saved
@save_as:
  LDI X, 1
  CALL pick
  IFEQ X, 0, loop
  CALL name_to_input
  TEXT text_save_as
  INT INPUT
  IFEQ X, 0, @other_folder
  CALL name_is_free
  IFEQ X, 0, @other_folder
  CALL save_as
  LOAD X, message
  IFEQ X, 0, redraw
  CALL pick_restore
  GOTO @message
@other_folder: ; The document stays in the old one
  CALL pick_restore
  GOTO loop
@saved:
  LOAD X, message
  IFEQ X, 0, redraw
@message:
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop

redraw:
  TEXT window
  INT WINDOW_REDRAW
  GOTO loop

; Empty, without a name
new_document:
  LDI X, 0
  STORE modified, X
  STORE message, X
  TEXT no_name
  CALL set_name
  GOTO new_file

; X is not 0 if the document is saved, or it can be lost
can_discard:
  LOAD X, modified
  IFNZ X, @ask
  LDI X, 1
  RTS
@ask:
  TEXT text_discard
  LDI X, 1
  INT ASK
  RTS

; The name of the document = Y:Z, it is also the title
set_name:
  STORE2 name_from
  LDI Z, 0
@next:
  LOAD X, name_from
  LOAD Y, name_from + 1
  LDR M, X
  LDR N, Y
  LDR O, Z
  LDM X
  POINT name
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @next
  TEXT name
  LOAD X, name
  IFNZ X, @title
  TEXT text_new
@title:
  STORE2 window + WINDOW_TITLE
  RTS

name_to_input:
  LDI Z, 0
@next:
  POINT name
  LDR O, Z
  LDM X
  POINT input_text
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @next
  RTS

show_message:
  LOAD2 message
  LDI X, 0
  STORE message, X
  INT ASK
  RTS

; The message for the error X
set_message:
  TEXT message_error
  IFEQ X, FILE_NOT_FOUND, @not_found
  IFEQ X, FILE_FULL, @full
  IFEQ X, FILE_BAD_NAME, @bad_name
  IFEQ X, FILE_DENIED, @folder
  GOTO @set
@folder:
  TEXT message_folder
  GOTO @set
@not_found:
  TEXT message_not_found
  GOTO @set
@full:
  TEXT message_full
  GOTO @set
@bad_name:
  TEXT message_bad_name
@set:
  STORE2 message
  RTS

; Loads the file with the name in name. If there is a problem, message is not 0,
; and the document is a new one. It must not keep the name, or Save would
; replace a file that could not be opened.
load:
  CALL @try
  LOAD2 message
  IFNZ Y, @failed
  RTS
@failed:
  PSH Y
  PSH Z
  CALL new_document
  POP Z
  POP Y
  STORE2 message
  RTS
@try:
  CALL document_folder
  IFNZ X, set_message
  TEXT name
  INT FILE_OPEN
  IFNZ X, set_message
  GOTO load_data

; X is 0 if the user does not want to replace the file with the name in
; input_text
name_is_free:
  LDI Z, 0 ; The same as now
@same:
  POINT name
  LDR O, Z
  LDM X
  POINT input_text
  LDM Y
  LDI O, 0
  EOR Y, X
  IFNZ Y, @different
  IFEQ X, 0, @free
  ADI Z, 1
  GOTO @same
@different:
  CALL document_folder
  IFNZ X, @free ; Saving will show the message
  TEXT input_text
  INT FILE_OPEN
  IFNZ X, @free
  INT FILE_CLOSE
  TEXT text_replace
  LDI X, 1
  INT ASK
  RTS
@free:
  LDI X, 1
  RTS

save_as: ; The name only changes if it worked
  TEXT input_text
  STORE2 new_name
  CALL write_file
  LOAD X, message
  IFNZ X, @end
  TEXT input_text
  CALL set_name
@end:
  RTS

save:
  TEXT name
  STORE2 new_name

; Writes the document to the file new_name. It has another name until it is
; complete, so the old one is not lost if there is a problem.
write_file:
  PUT message, 0
  CALL document_folder
  IFNZ X, set_message
  LOAD2 new_name ; FILE_DELETE would also delete an empty folder
  INT FILE_OPEN
  IFEQ X, FILE_DENIED, set_message
  TEXT name_temporary
  INT FILE_DELETE
  LDI X, DOCUMENT_TYPE
  TEXT name_temporary
  INT FILE_CREATE
  IFNZ X, set_message
  CALL write_data
  STORE result, X
  INT FILE_CLOSE
  LOAD Y, result
  IOR X, Y
  IFNZ X, @failed

  LOAD2 new_name
  INT FILE_DELETE
  IFEQ X, FILE_NOT_FOUND, @rename
  IFNZ X, @failed
@rename:
  LOAD2 new_name
  STORE2 FILE_NEW
  TEXT name_temporary
  INT FILE_RENAME
  IFNZ X, @failed
  STORE modified, X
  RTS
@failed:
  CALL set_message
  TEXT name_temporary
  INT FILE_DELETE
  RTS

.INC "document.asm"
.INC "pick.asm"

text_replace: .DEF "This name is already used.\nReplace the old file?", 0

message_error:     .DEF "The disk cannot be used.", 0
message_not_found: .DEF "There is no such file in\nthe folder.", 0
message_full:      .DEF "The disk is full.", 0
message_folder:    .DEF "This is a folder.", 0
message_bad_name:  .DEF "This name cannot be used.", 0

no_name: .DEF 0
  .RES NAME_BYTES - 1

name:      .RES NAME_BYTES
name_from: .RES 2
new_name:  .RES 2
message:   .RES 2 ; Address, or 0
modified:  .RES 1
result:    .RES 1
