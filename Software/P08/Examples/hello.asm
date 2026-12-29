; Hello - The simplest program for the Poly P08

.INC "../Common08/common08.asm"

.ORG MAIN_RAM

  SAY hello
  INT READ_LINE
  PSH Y
  PSH Z
  SAY nice
  POP Z
  POP Y
  INT PRINT
  SAY bye
  RTS

hello: .DEF "Hello! What is your name? ", 0
nice:  .DEF "Nice to meet you, ", 0
bye:   .DEF "!\n", 0
