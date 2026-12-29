; The part of the debugger that stays in the memory while the app is running, at
; $4E00 - $51FF. The app and the debugger are never in the memory at the same
; time: this part exchanges them through the file "Debug memory".
;
; The debugger copies it there, and fills in what is at its end.

STUB       = $4E00
BREAK      = $80 ; INT 0, twice: 2 of them are also right if the second is the first
STUB_BLOCKS = 8 + 10 + 2 + 10 + 2 ; 4 sectors each
BLOCK_SCREEN = 0  ; The screen of the app
BLOCK_APP    = 8  ; Its memory, $5200 - $9FFF
BLOCK_SYSTEM = 18 ; The data of the system and the stack, $F200 - $FFFF
BLOCK_OWN    = 20 ; The same for the debugger
BLOCK_OWN_SYSTEM = 30

; Two bytes from the disk to S:T - 2, which is the next place after that
.MAC TWO_BYTES
  LDM X
  LDM Y
  PSH Y
  PSH X
  ADI T, 4
.CAM

; Goes to addr if S is the first page of the sector, for the second one
.MAC NEXT_PAGE addr
  LDR X, S
  ADI X, 1
  LDR S, X
  LOAD Y, stub_page
  SUB X, Y
  IFLT X, 2, addr
.CAM

APP_SECTORS    = (APP_END - APP_START) / 512
SYSTEM_SECTORS = ($10000 - $F200) / 512
STUB_STACK = STUB + $400
