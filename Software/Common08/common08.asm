; Common08 - Shared library for the Poly P08
;
; Names and macros, this file does not add any bytes to the program.
; The macros use M and N, and need O to be 0.

;---------------------------------- Memory ------------------------------------

MAIN_RAM  = $2000
HIGH_RAM  = $A000
VIDEO     = $D000
BOOT_AREA = $E000 ; AUTO loads the start of the disk here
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
KEY_MODS   = $C203 ; Held down now, bit 0: Shift, 1: Control, 2: Alt
KEY_LAST   = $C204 ; When the last key was pressed

; The sound chip, see A040.txt. The registers are for voice 0, add SND_VOICE for
; each of the next ones: SND_PLAY + SND_VOICE * 2 is voice 2.
SND_ID      = $C300
SND_MAIN    = $C301 ; Volume of everything, 0 - 15
SND_CTRL    = $C302
SND_STATUS  = $C303
SND_PLAYING = $C304
SND_VOICE   = $10
SND_PITCH_H = $C310
SND_PITCH_L = $C311
SND_WAVE    = $C312
SND_VOLUME  = $C313
SND_FADE    = $C314
SND_LENGTH  = $C315
SND_SLIDE   = $C316
SND_PLAY    = $C317

WAVE_SQUARE   = 0
WAVE_PULSE_4  = 1
WAVE_PULSE_8  = 2
WAVE_TRIANGLE = 3
WAVE_SAW      = 4
WAVE_NOISE    = 5

DISK_DRIVE    = $C400
DISK_SECTOR_H = $C401
DISK_SECTOR_L = $C402
DISK_COMMAND  = $C403
DISK_STATUS   = $C404
DISK_DATA     = $C405
DISK_CTRL     = $C406
DISK_SIZE_H   = $C407 ; Number of sectors, 0 if there is no disk
DISK_SIZE_L   = $C408

SETUP      = $C500 ; Battery-backed, the first 16 bytes belong to AUTO

MOUSE_X_H     = $C600 ; Read this first, it also stores the other two
MOUSE_X_L     = $C601
MOUSE_Y       = $C602
MOUSE_BUTTONS = $C603
MOUSE_CTRL    = $C604
MOUSE_STATUS  = $C605

PRINT_STATUS  = $C700 ; Bit 7: busy
PRINT_DATA    = $C701 ; Next byte of the row, the last one prints it
PRINT_COMMAND = $C702 ; 1: print the row, 2: eject the page, 3: end
PRINT_MODE    = $C703 ; 0: 768 dots in a row, 1: 384 bigger ones
PRINT_FEED    = $C704 ; Leaves out this many of the 1088 rows
PRINT_LINE_H  = $C705
PRINT_LINE_L  = $C706

IRQ_FRAME    = 1
IRQ_KEYBOARD = 2
IRQ_TIMER    = 3
IRQ_SOUND    = 4
IRQ_DISK     = 5
IRQ_MOUSE    = 6

DRIVE_A = 0
DRIVE_B = 1
DRIVE_C = 2 ; The hard drive

BUTTON_LEFT  = $01
BUTTON_RIGHT = $02

KEY_BACKSPACE = $08
KEY_TAB       = $09
KEY_ENTER     = $0A
KEY_ESCAPE    = $1B
KEY_DELETE    = $7F
KEY_UP        = $80
KEY_DOWN      = $81
KEY_LEFT      = $82
KEY_RIGHT     = $83
KEY_HOME      = $84
KEY_END       = $85
KEY_PAGE_UP   = $86
KEY_PAGE_DOWN = $87
KEY_F1        = $91
KEY_F9        = $99
KEY_F10       = $9A

;----------------------------------- Files ------------------------------------

; The entries of a folder, see FS08.txt and File08.txt
ENTRY_NAME  = 0  ; 20 characters at most, then at least one 0
ENTRY_TYPE  = 21
ENTRY_FIRST = 22 ; First block, 0 if the file is empty
ENTRY_SIZE  = 24 ; 3 bytes
ENTRY_BYTES = 32

NAME_BYTES  = 21

TYPE_DATA    = 0
TYPE_FOLDER  = 1
TYPE_PROGRAM = 2
TYPE_TEXT    = 3
TYPE_PICTURE = 4
TYPE_DOCUMENT = 5 ; Office08
TYPE_SHEET   = 6
TYPE_SLIDES  = 7
TYPE_CARDS   = 8

; The results of the file routines
FILE_OK        = 0
FILE_ERROR     = 1 ; The disk cannot be read or written
FILE_NOT_FOUND = 2
FILE_EXISTS    = 3 ; The name is already used in the folder
FILE_FULL      = 4 ; No free space on the disk
FILE_NO_FS     = 5 ; Not an FS08 disk
FILE_BAD_NAME  = 6 ; Empty, too long, or has a wrong character
FILE_DENIED    = 7 ; Not possible with this file or folder
FILE_NOT_EMPTY = 8 ; Only empty folders can be deleted
FILE_END       = 9 ; No more entries or bytes

;------------------------------- AUTO services --------------------------------

; Use them with INT. They need O to be 0, and can change M, N, X, Y and Z.

PUT_CHAR     = $08 ; Prints the character in X ('\n' starts a new line)
PRINT        = $09 ; Prints the text at Y:Z, it must end with 0
GET_KEY      = $0A ; Waits for a key, returns it in X
CLEAR        = $0B ; Clears the screen
PRINT_HEX    = $0C ; Prints X as 2 hexadecimal digits
SET_COLOUR   = $0D ; Sets the text colour to X (background * 16 + text)
READ_LINE    = $0E ; Reads a line, returns its address in Y:Z, length in X
WAIT_FRAME   = $0F ; Waits for the end of the frame (60 times a second)
PRINT_NUMBER = $10 ; Prints X as a decimal number
MOVE_CURSOR  = $11 ; Moves the cursor to column X, row Y
READ_SECTOR  = $12 ; Reads a sector, X is 0 if it worked
WRITE_SECTOR = $13 ; Writes a sector, X is 0 if it worked
SET_INVERT   = $14 ; X = $80: PUT_CHAR and PRINT invert the text, 0: normal

; The sector for READ_SECTOR and WRITE_SECTOR. If they work, they move to the
; next sector and to the address after the data.
IO_DRIVE    = $F000 ; 0: A, 1: B, 2: C (hard drive)
IO_SECTOR_H = $F001
IO_SECTOR_L = $F002
IO_ADDR_H   = $F003
IO_ADDR_L   = $F004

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

; Y:Z = 2 bytes at addr
.MAC LOAD2 addr
  LOAD Y, addr
  LOAD Z, (addr) + 1
.CAM

; 2 bytes at addr = Y:Z
.MAC STORE2 addr
  STORE addr, Y
  STORE (addr) + 1, Z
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

; The end of the first sector of a system disk. AUTO loads this many sectors
; (1 - 8) to BOOT_AREA, and starts them.
.MAC SYSTEM_DISK sectors
  .ORG BOOT_AREA + $1FD
  .DEF sectors, $50, $08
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
