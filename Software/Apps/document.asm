; The folder that is open on the desktop, for programs that use files. A program
; includes this after its own code.

; Selects the folder, X = FILE_...
document_folder:
  LOAD X, desktop_state
  IFNZ X, @known
  LDI X, FILE_NOT_FOUND
  RTS
@known:
  TEXT desktop_state + 1
  STORE2 document_path
  SUI X, 1
  INT FILE_MOUNT
@next:
  IFNZ X, @end
  LOAD2 document_path
  LDR M, Y
  LDR N, Z
  LDM X
  IFEQ X, 0, @end
  INT FOLDER_OPEN
  IFNZ X, @end
  LOAD2 document_path ; The next name is after the 0
@skip:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFNZ X, @skip
  STORE2 document_path
  GOTO @next
@end:
  RTS

document_path: .RES 2
