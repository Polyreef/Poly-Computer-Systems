; DOS08 - FORMAT drive: [label]

.INC "dos08.asm"

DOS_PROGRAM 32, 0

  CALL get_drive
  IFEQ X, $FF, end
  STORE drive, X
  ADI X, 'A'
  STORE text_letter, X

  LOAD X, dos_arguments + 2 ; The label is after a space
  IFEQ X, 0, @label_ok
  LOAD X, dos_arguments + 3
  IFEQ X, 0, @label_ok
  LDI Z, 0
@copy:
  POINT dos_arguments + 3
  LDR O, Z
  LDM X
  POINT label
  STM X
  LDI O, 0
  IFEQ X, 0, @label_ok
  ADI Z, 1
  IFLT Z, FS_LABEL_BYTES, @copy
  TEXT text_label
  GOTO say_line
@label_ok:

  LOAD X, drive
  IFEQ X, DRIVE_C, @warning
  SAY text_insert
  INT GET_KEY
  PSH X
  LDI X, '\n'
  INT PUT_CHAR
  POP X
  IFEQ X, KEY_ESCAPE, end
@warning:
  TEXT text_warning
  CALL ask
  IFEQ X, 0, end

  SAY text_formatting
  LOAD X, drive
  TEXT label
  CALL disk_format
  IFNZ X, @error
  TEXT text_ready
  GOTO say_line
@error:
  PSH X
  LDI X, '\n'
  INT PUT_CHAR
  POP X
  GOTO say_error
end:
  RTS

.INC "tools.asm"
.INC "../Common08/file08.asm"
.INC "../Common08/format08.asm"

text_usage:   .DEF "FORMAT drive: [label], for example: FORMAT B: Games", 0
text_label:   .DEF "The label can be 12 characters long.", 0
text_insert:  .DEF "Insert the disk to be formatted, press a key ", 0
text_warning: .DEF "Everything will be deleted from the disk in drive "
text_letter:  .DEF "A. Continue?", 0
text_formatting: .DEF "Formatting... ", 0
text_ready:   .DEF "Ready", 0

label: .DEF "Disk", 0
  .RES FS_LABEL_BYTES - 5
drive: .RES 1
