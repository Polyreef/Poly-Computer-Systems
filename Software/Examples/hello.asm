; Hello - The simplest system disk for the Poly P08
;
; AUTO loads this to BOOT_AREA and starts it. When it returns, the computer
; starts again.

.INC "../Common08/common08.asm"

.ORG BOOT_AREA

  SAY hello
  INT READ_LINE
  PSH Y
  PSH Z
  SAY nice
  POP Z
  POP Y
  INT PRINT
  SAY bye
  INT GET_KEY
  RTS

hello: .DEF "Hello! What is your name? ", 0
nice:  .DEF "Nice to meet you, ", 0
bye:   .DEF "!\n\nPress any key to restart. ", 0

SYSTEM_DISK 1
