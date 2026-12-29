; Test program of file08.asm: does what test_file.c asks for

.INC "../common08.asm"

.ORG MAIN_RAM

  LDI X, 0
  SIR X ; The timer interrupt is used to test the disk routines
wait:
  LOAD X, command
  IFEQ X, 0, wait
  SHL X
  POINT routines - 2
  LDR O, X
  LDM Y
  ADI O, 1
  LDM Z
  LDI O, 0
  STORE @call + 1, Y
  STORE @call + 3, Z
  LOAD X, value_x
  LOAD Y, value_y
  LOAD Z, value_z
@call: ; The address is written here
  LDI M, 0
  LDI N, 0
  JSR
  STORE value_x, X
  STORE value_y, Y
  STORE value_z, Z
  STORE left_o, O
  PUT command, 0
  GOTO wait

.MAC ADDRESS addr
  .DEF (addr) >> 8, (addr) & $FF
.CAM

routines:
  ADDRESS file_mount
  ADDRESS folder_root
  ADDRESS folder_open
  ADDRESS folder_first
  ADDRESS folder_next
  ADDRESS folder_create
  ADDRESS file_open
  ADDRESS file_create
  ADDRESS file_read
  ADDRESS file_write
  ADDRESS file_close
  ADDRESS file_swap
  ADDRESS file_delete
  ADDRESS file_rename
  ADDRESS file_space
  ADDRESS disk_format
  ADDRESS read_sector
  ADDRESS write_sector

read_sector:
  INT READ_SECTOR
  RTS
write_sector:
  INT WRITE_SECTOR
  RTS

.INC "../file08.asm"
.INC "../format08.asm"

program_end: .DEF 0

.ORG $9000
command: .RES 1
value_x: .RES 1
value_y: .RES 1
value_z: .RES 1
left_o:  .RES 1

.ORG $9010
file_data: .RES FILE_DATA_SIZE

.ORG $9100
file_table: .RES 512
file_buffer: .RES 512
