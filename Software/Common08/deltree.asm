; Common08 - Deletes a folder with everything in it
;
; The program contains these:
;
;   open_base      Selects the folder that contains it, X = FILE_...
;   show_deleted   Called before each file, tree_name = its name

TREE_BYTES = 168 ; The names of the folders with 0 after each, then 0

; Deletes the folder with the name at Y:Z, X = FILE_...
delete_tree:
  LDI X, 0
  STORE tree_path, X
  CALL tree_add
@again: ; The place in a folder is not known after something was deleted in it
  CALL tree_select
  IFNZ X, @end
  INT FOLDER_FIRST
@entry:
  IFEQ X, FILE_END, @empty
  IFNZ X, @end
  LOAD X, FILE_ENTRY ; ".."
  IFEQ X, '.', @maybe_back
@use:
  LDI Z, 0
@name:
  POINT FILE_ENTRY
  LDR O, Z
  LDM X
  POINT tree_name
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, @folder
  CALL show_deleted
  TEXT tree_name
  INT FILE_DELETE
  IFEQ X, 0, @again
@end:
  RTS
@maybe_back:
  LOAD X, FILE_ENTRY + 1
  LOAD Y, FILE_ENTRY + 2
  IFEQ X, '.', @dots
  GOTO @use
@dots:
  IFNZ Y, @use
  INT FOLDER_NEXT
  GOTO @entry
@folder:
  TEXT tree_name
  CALL tree_add
  IFEQ X, 0, @again
  RTS

@empty: ; Deletes it from the folder above
  LDI Z, 0
@last:
  STORE tree_last, Z
@skip:
  CALL tree_get
  ADI Z, 1
  IFNZ X, @skip
  CALL tree_get
  IFNZ X, @last
  LOAD Z, tree_last
  LDI Y, 0
@copy:
  CALL tree_get
  POINT tree_name
  LDR O, Y
  STM X
  LDI O, 0
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @copy
  LOAD Z, tree_last
  POINT tree_path
  LDR O, Z
  STM X
  LDI O, 0
  CALL tree_select
  IFNZ X, @end
  TEXT tree_name
  INT FILE_DELETE
  IFNZ X, @end
  LOAD X, tree_path
  IFNZ X, @again
  RTS

; X = byte Z of the path
tree_get:
  POINT tree_path
  LDR O, Z
  LDM X
  LDI O, 0
  RTS

; Adds the name at Y:Z to the path, X = FILE_...
tree_add:
  STORE2 tree_from
  LDI Z, 0
@find:
  CALL tree_get
  IFEQ X, 0, @end
@skip:
  CALL tree_get
  ADI Z, 1
  IFNZ X, @skip
  GOTO @find
@end:
  IFLT Z, TREE_BYTES - NAME_BYTES - 1, @fits
  LDI X, FILE_DENIED
  RTS
@fits:
  LDI Y, 0
@copy:
  PSH Y
  LOAD X, tree_from
  LOAD N, tree_from + 1
  LDR M, X
  LDR O, Y
  LDM X
  POINT tree_path
  LDR O, Z
  STM X
  LDI O, 0
  POP Y
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @copy
  POINT tree_path
  LDR O, Z
  STM X
  LDI O, 0
  RTS

; Selects the folder of the path, X = FILE_...
tree_select:
  CALL open_base
  IFNZ X, @end
  LDI Z, 0
@next:
  STORE tree_place, Z
  CALL tree_get
  IFEQ X, 0, @end
  TEXT tree_path
  LOAD X, tree_place
  ADD Z, X
  POINT @carry
  JLR Z, X
@open:
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD Z, tree_place
@skip:
  CALL tree_get
  ADI Z, 1
  IFNZ X, @skip
  GOTO @next
@end:
  RTS
@carry:
  ADI Y, 1
  GOTO @open

tree_from:  .RES 2
tree_last:  .RES 1
tree_place: .RES 1
tree_name:  .RES NAME_BYTES
tree_path:  .RES TREE_BYTES
