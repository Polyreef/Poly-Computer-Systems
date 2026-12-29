; DOS08 - Questions and messages for FORMAT, SYS and INSTALL

; X = number of the drive in the arguments, or $FF after a message
get_drive:
  LOAD X, dos_arguments + 1
  IFEQ X, ':', @letter
@wrong:
  TEXT text_usage
  CALL say_line
  LDI X, $FF
  RTS
@letter:
  LOAD X, dos_arguments
  IFLT X, 'a', @capital
  SUI X, 'a' - 'A'
@capital:
  SUI X, 'A'
  IFLT X, 3, @end
  GOTO @wrong
@end:
  RTS

; Asks a question, X is not 0 if the answer is yes
ask:
  INT PRINT
  SAY text_yes_no
@wait:
  INT GET_KEY
  IFEQ X, 'y', @yes
  IFEQ X, 'Y', @yes
  IFEQ X, 'n', @no
  IFEQ X, 'N', @no
  IFEQ X, KEY_ESCAPE, @no
  GOTO @wait
@yes:
  TEXT text_yes
  CALL say_line
  LDI X, 1
  RTS
@no:
  TEXT text_no
  CALL say_line
  LDI X, 0
  RTS

say_line:
  INT PRINT
  LDI X, '\n'
  INT PUT_CHAR
  RTS

; Prints the message of error X (FILE_...)
say_error:
  IFEQ X, FILE_ERROR, @disk
  IFEQ X, FILE_FULL, @full
  IFEQ X, FILE_NO_FS, @no_fs
  TEXT text_files
  GOTO say_line
@disk:
  TEXT text_disk
  GOTO say_line
@full:
  TEXT text_full
  GOTO say_line
@no_fs:
  TEXT text_no_fs
  GOTO say_line

text_yes_no: .DEF " (Y/N) ", 0
text_yes:    .DEF "Yes", 0
text_no:     .DEF "No", 0
text_files:  .DEF "The files cannot be used.", 0
text_disk:   .DEF "The disk cannot be used. Is there a disk in the drive?", 0
text_full:   .DEF "The disk is full.", 0
text_no_fs:  .DEF "The disk is not formatted, see FORMAT.", 0
