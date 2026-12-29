; Studio08 - Names that its apps share
;
; This file does not add any bytes to the program.

.INC "../Office08/office.asm"

; These stay when another app starts. The folder of the project is the one that is
; open in Files.
studio_job   = shell_return + 1 ; What the next app has to do: JOB_...
studio_line  = shell_return + 2 ; 2 bytes, for JOB_ERROR
studio_drive = shell_return + 4 ; Drive of the program that is running

JOB_NONE  = 0 ; Studio opens the same file as the last time
JOB_BUILD = 1 ; Builder: only build the file in document
JOB_RUN   = 2 ; Builder: build it, then start it
JOB_DEBUG = 3 ; Builder: build it, then start it in the debugger
JOB_ERROR = 4 ; Studio: go to studio_line in the file in document
