; DOS08 - SYS drive:
;
; Copies DOS to a formatted disk: the folder DOS, then the first sectors.

.INC "dos08.asm"

FS_HEADER = $1E0

DOS_PROGRAM 32, 0

  CALL get_drive
  IFEQ X, $FF, end
  STORE target, X
  LOAD Y, dos_system
  POINT @same
  JER X, Y

  CALL open_target
  IFNZ X, say_error
  TEXT name_dos
  CALL copy_folder
  IFNZ X, say_error

  CALL copy_boot
  IFNZ X, say_error
  TEXT text_ready
  GOTO say_line
@same:
  TEXT text_same
  GOTO say_line
end:
  RTS

; For copying.asm
open_source:
  LOAD X, dos_system
  INT FILE_MOUNT
  RTS

COPY_START     = $4000 ; For copying.asm
BUFFER_SECTORS = 32

open_target:
  LOAD X, target
  INT FILE_MOUNT
  RTS

wanted_file: ; Everything
  LDI X, 1
  RTS

show_file:
  SAY text_file
  LOAD2 item
  GOTO say_line

show_progress:
  RTS

text_file: .DEF "  ", 0

.INC "tools.asm"
.INC "copying.asm"
.INC "bootcopy.asm"

name_dos:   .DEF "DOS", 0
text_usage: .DEF "SYS drive:, for example: SYS C:", 0
text_same:  .DEF "DOS was started from this disk, it is already there.", 0
text_ready: .DEF "DOS is on the disk, the computer can start from it.", 0

target: .RES 1 ; Number of the other drive

program_end:
  .RES COPY_START - program_end ; An error here means that the program is too long
