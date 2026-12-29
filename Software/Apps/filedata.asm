; The data of filemenu.asm. It is in another file, because in Office08 the file
; menu is only loaded when it is needed, but these have to stay.

; Shows the text at message
show_message:
  LOAD2 message
  LDI X, 0
  STORE message, X
  INT ASK
  RTS

name:      .RES NAME_BYTES
new_name:  .RES 2
message:   .RES 2 ; Address, or 0
modified:  .RES 1
result:    .RES 1

.INC "document.asm"
