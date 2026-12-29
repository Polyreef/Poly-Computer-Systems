; Common08 - Shared library for the Poly P08
;
; Names and macros, this file does not add any bytes to the program.
; The macros use M and N, and need O to be 0.

;---------------------------------- Memory ------------------------------------

MAIN_RAM  = $2000 ; Programs start here
HIGH_RAM  = $A000
VIDEO     = $D000
BOOT_AREA = $E000
WORK_RAM  = $F000 ; $F000 - $F1FF is used by AUTO
IVT       = $FE00
STACK     = $FF00

;---------------------------------- Devices -----------------------------------

SYS_MODEL  = $C000
SYS_BANKS  = $C001
SYS_BANK   = $C002
SYS_TIMER  = $C003
SYS_CTRL   = $C004
SYS_STATUS = $C005

GPU_ID     = $C100
GPU_MODE   = $C101
GPU_BANK   = $C102
GPU_FONT   = $C103
GPU_SCROLL = $C104
GPU_CTRL   = $C105
GPU_STATUS = $C106
GPU_PAL2   = $C107 ; Model 2 only
GPU_PAL4A  = $C108 ; Model 2 only
GPU_PAL4B  = $C109 ; Model 2 only

KEY_DATA   = $C200
KEY_STATUS = $C201
KEY_CTRL   = $C202
KEY_MODS   = $C203

IRQ_FRAME    = 1
IRQ_KEYBOARD = 2
IRQ_TIMER    = 3

KEY_BACKSPACE = $08
KEY_TAB       = $09
KEY_ENTER     = $0A
KEY_ESCAPE    = $1B
KEY_DELETE    = $7F
KEY_UP        = $80
KEY_DOWN      = $81
KEY_LEFT      = $82
KEY_RIGHT     = $83

;------------------------------- AUTO services --------------------------------

; Use them with INT. They need O to be 0, and can change M, N, X, Y and Z.

PUT_CHAR   = $08 ; Prints the character in X ('\n' starts a new line)
PRINT      = $09 ; Prints the text at Y:Z, it must end with 0
GET_KEY    = $0A ; Waits for a key, returns it in X
CLEAR      = $0B ; Clears the screen
PRINT_HEX  = $0C ; Prints X as 2 hexadecimal digits
SET_COLOUR = $0D ; Sets the text colour to X (background * 16 + text)
READ_LINE  = $0E ; Reads a line, returns its address in Y:Z, length in X
WAIT_FRAME = $0F ; Waits for the end of the frame (60 times a second)

;----------------------------------- Macros -----------------------------------

; M:N = addr
.MAC POINT addr
  LDI M, (addr) >> 8
  LDI N, (addr) & $FF
.CAM

; Y:Z = addr
.MAC TEXT addr
  LDI Y, (addr) >> 8
  LDI Z, (addr) & $FF
.CAM

.MAC GOTO addr
  POINT addr
  JMP
.CAM

.MAC CALL addr
  POINT addr
  JSR
.CAM

; Go to addr if reg == value
.MAC IFEQ reg, value, addr
  POINT addr
  JEI reg, value
.CAM

; Go to addr if reg < value
.MAC IFLT reg, value, addr
  POINT addr
  JLI reg, value
.CAM

; Go to addr if reg != 0
.MAC IFNZ reg, addr
  POINT addr
  JLR O, reg
.CAM

; reg = value at addr
.MAC LOAD reg, addr
  POINT addr
  LDM reg
.CAM

; Value at addr = reg
.MAC STORE addr, reg
  POINT addr
  STM reg
.CAM

; Value at addr = value, uses X
.MAC PUT addr, value
  LDI X, value
  STORE addr, X
.CAM

; Prints the text at addr
.MAC SAY addr
  TEXT addr
  INT PRINT
.CAM

; The handler of an interrupt, uses X
.MAC HANDLER number, addr
  PUT IVT + (number) * 2, (addr) >> 8
  PUT IVT + (number) * 2 + 1, (addr) & $FF
.CAM

; The start and the end of an interrupt handler
.MAC SAVE
  PSH M
  PSH N
  PSH O
  PSH X
  PSH Y
  PSH Z
  LDI O, 0
.CAM

.MAC RESTORE
  POP Z
  POP Y
  POP X
  POP O
  POP N
  POP M
.CAM
