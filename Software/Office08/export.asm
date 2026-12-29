; Writes the document as another type of file, for example as a plain text. The
; document keeps its own name and folder. write_data has to check exporting.

; X = type
export:
  STORE exporting, X
  LDI X, 1
  CALL pick
  IFEQ X, 0, @end
  PUT input_text, 0 ; The same name would replace the document
  TEXT text_save_as
  INT INPUT
  IFEQ X, 0, @restore
  CALL name_is_free
  IFEQ X, 0, @restore
  COPY document_type + 1, exporting
  LOAD X, modified
  PSH X
  TEXT input_text
  STORE2 new_name
  CALL write_file
  POP X
  STORE modified, X
  PUT document_type + 1, DOCUMENT_TYPE
@restore:
  CALL pick_restore
@end:
  PUT exporting, 0
  LOAD X, message
  IFEQ X, 0, loop
  CALL show_message
  GOTO loop
