; DOS08 - Names and macros for DOS and its programs
;
; This file does not add any bytes to the program. See DOS08.txt.

.INC "../Common08/common08.asm"

PROGRAM     = $2000 ; Programs are loaded here
PROGRAM_END = $A000
DOS_HEADER  = 8     ; Bytes before the first instruction

;---------------------------------- Services ----------------------------------

DOS_EXIT  = $18 ; Ends the program, RTS does the same
DOS_START = $19 ; Loads the open file instead of this program, and starts it
DOS_HOME  = $1A ; Selects the folder that contains this program

; Files, see File08.txt
FILE_MOUNT    = $20
FOLDER_ROOT   = $21
FOLDER_OPEN   = $22
FOLDER_FIRST  = $23
FOLDER_NEXT   = $24
FOLDER_CREATE = $25
FILE_OPEN     = $26
FILE_CREATE   = $27
FILE_READ     = $28
FILE_WRITE    = $29
FILE_CLOSE    = $2A
FILE_SWAP     = $2B
FILE_DELETE   = $2C
FILE_RENAME   = $2D
FILE_SPACE    = $2E

;----------------------------------- Memory -----------------------------------

; $E000 - $EFFF belongs to DOS, $F000 - $F1FF to AUTO
file_table  = $F200
file_buffer = $F400
file_data   = $F600

FILE_NEW   = file_data     ; Address of the new name for FILE_RENAME
FILE_ENTRY = file_data + 2 ; The last entry that was found
FILE_SIZE  = file_data + 38

; What DOS remembers while a program is running. It is at the place of the code
; that starts DOS, until the end of the first sector.
DOS_STATE  = $E0C0
dos_first  = DOS_STATE      ; Not 0 until the command line has started once
dos_system = DOS_STATE + 1  ; Drive of DOS
dos_vector = DOS_STATE + 2  ; 2 bytes: the handler of the unused interrupts
dos_drive  = DOS_STATE + 4  ; Current drive
dos_batch  = DOS_STATE + 5  ; Batch file: its drive + 1, or 0
dos_line   = DOS_STATE + 6  ; 2 bytes: place of its next line
dos_paths  = DOS_STATE + 8  ; Current folder of each drive: "Folder\Folder", 0
dos_arguments = dos_paths + PATH_BYTES * 3 ; What was written after the name
dos_batch_path = dos_arguments + LINE_BYTES ; Its folder and name

PATH_BYTES  = 57
LINE_BYTES  = 61
BATCH_BYTES = 78 ; PATH_BYTES + NAME_BYTES
DOS_STATE_END = dos_batch_path + BATCH_BYTES

dos_home = $EFFD ; 3 bytes: drive and folder of the program, see DOS_HOME

;----------------------------------- Macros -----------------------------------

; The start of every program: the memory it needs in K. The main memory is 32K
; on every computer, the high memory is 0 or 128K.
.MAC DOS_PROGRAM main, high
  .ORG PROGRAM
  .DEF "P8", main, high, 0, 0, 0, 0
.CAM

.MAC WORD addr
  .DEF (addr) >> 8, (addr) & $FF
.CAM
