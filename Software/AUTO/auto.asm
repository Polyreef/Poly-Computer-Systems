; AUTO v5 - Startup program (BIOS) of the Poly P08

.INC "../Common08/common08.asm"

; Prints the lines of a text below each other
.MAC BLOCK column, row, addr
  PUT box_col, column
  PUT box_row, row
  TEXT addr
  CALL print_block
.CAM

.MAC INK value
  LDI X, value
  INT SET_COLOUR
.CAM

; The colours of AUTO, the settings are only for the system
COLOUR_POST  = $07 ; Light grey on black
COLOUR_TITLE = $0F ; White on black
COLOUR_LOGO  = $0E ; Yellow on black
COLOUR_ALERT = $0C ; Bright red on black

LEFT       = 1 ; Column of the text
ROW_PARTS  = 7
ROW_DRIVES = 13
ROW_NOTICE = 17
ROW_BOOT   = 18
ROW_KEYS   = 23

START_DELAY = 60 ; Frames to press F1

; High bytes of the pitch
BEEP_HIGH = $1F ; 992 Hz
BEEP_LOW  = $04 ; 128 Hz

; The end of the first sector of a system disk
BOOT_SECTORS = BOOT_AREA + $1FD
BOOT_SIGN_1  = BOOT_AREA + $1FE
BOOT_SIGN_2  = BOOT_AREA + $1FF

;------------------------------------ Start -----------------------------------

.ORG $0000

start:
  LDI O, 0
  LDI X, $80 ; Only the NMI is enabled
  SIR X
  LDI S, STACK >> 8
  LDI T, STACK & $FF
  LDI X, IVT >> 8
  STR X

  ; A program can also jump here, so the devices are not always in their
  ; original state
  PUT SYS_CTRL, 0
  STORE SYS_TIMER, X
  STORE SYS_BANK, X
  STORE GPU_CTRL, X
  STORE GPU_FONT, X
  STORE GPU_BANK, X
  STORE KEY_CTRL, X
  STORE DISK_CTRL, X
  STORE MOUSE_CTRL, X
  STORE SND_CTRL, X
  STORE SND_PLAY, X
  STORE SND_PLAY + SND_VOICE, X
  STORE SND_PLAY + SND_VOICE * 2, X
  STORE SND_PLAY + SND_VOICE * 3, X
  PUT SND_MAIN, 15
  PUT GPU_MODE, 80

  ; Unused interrupts return immediately. The hardware interrupts (0 - 7)
  ; need RTI, the others RTS.
  LDI Z, 0
@vector:
  LDI X, ignore_irq >> 8
  LDI Y, ignore_irq & $FF
  IFLT Z, 8 * 2, @store
  LDI X, ignore_int >> 8
  LDI Y, ignore_int & $FF
@store:
  LDI M, IVT >> 8
  LDR N, Z
  STM X
  ADI N, 1
  STM Y
  ADI Z, 2
  IFNZ Z, @vector

  HANDLER PUT_CHAR, text_put_char
  HANDLER PRINT, text_print
  HANDLER GET_KEY, text_get_key
  HANDLER CLEAR, text_clear
  HANDLER PRINT_HEX, text_print_hex
  HANDLER SET_COLOUR, text_set_colour
  HANDLER READ_LINE, text_read_line
  HANDLER WAIT_FRAME, text_wait_frame
  HANDLER PRINT_NUMBER, text_print_number
  HANDLER MOVE_CURSOR, text_move_cursor
  HANDLER READ_SECTOR, disk_read
  HANDLER WRITE_SECTOR, disk_write
  HANDLER SET_INVERT, text_set_invert

  PUT invert, 0
  CALL load_settings
  INK COLOUR_POST
  INT CLEAR

  INK COLOUR_LOGO
  BLOCK 56, 1, text_logo
  INK COLOUR_TITLE
  BLOCK LEFT, 1, text_title
  INK COLOUR_POST
  LOAD X, SYS_MODEL
  IFEQ X, 1, @model_1
  BLOCK LEFT, 2, text_model_2
  BLOCK LEFT, ROW_PARTS, text_parts_2
  BLOCK LEFT, 24, text_id_2
  GOTO @model_ok
@model_1:
  BLOCK LEFT, 2, text_model_1
  BLOCK LEFT, ROW_PARTS, text_parts_1
  BLOCK LEFT, 24, text_id_1
@model_ok:
  BLOCK LEFT, ROW_KEYS, text_keys

  CALL test_memory
  LOAD X, fault
  IFEQ X, 0, @memory_ok
  INK COLOUR_ALERT
  BLOCK LEFT, ROW_BOOT, text_fault
  INK COLOUR_POST
  LDI X, BEEP_LOW
  LDI Y, 60
  CALL beep
  INT GET_KEY
  IFEQ X, KEY_F1, setup
@memory_ok:

  LOAD X, fault
  IFNZ X, @no_beep
  LDI X, BEEP_HIGH
  LDI Y, 12
  CALL beep
@no_beep:

  CALL print_drives
  LOAD X, set_saved
  IFNZ X, @settings_ok
  INK COLOUR_LOGO
  BLOCK LEFT, ROW_NOTICE, text_no_settings
  INK COLOUR_POST
@settings_ok:

  ; Wait for F1
  PUT count, START_DELAY
@wait:
  LOAD X, KEY_DATA
  IFEQ X, KEY_F1, setup
  INT WAIT_FRAME
  LOAD X, count
  SUI X, 1
  STORE count, X
  IFNZ X, @wait

;------------------------------------- Boot -----------------------------------

boot:
  ; Remove the messages of the last try
  PUT box_row, ROW_BOOT
@clear:
  LDI X, LEFT
  LOAD Y, box_row
  INT MOVE_CURSOR
  LDI X, ' '
  LDI Y, 60
  CALL repeat
  LOAD X, box_row
  ADI X, 1
  STORE box_row, X
  IFLT X, ROW_BOOT + 5, @clear

  LDI X, LEFT
  LDI Y, ROW_BOOT
  INT MOVE_CURSOR
  LOAD X, set_order
  CALL boot_drive

  ; Then the others
  PUT other, DRIVE_A
@other:
  LOAD Y, set_order
  POINT @skip
  JER X, Y
  CALL boot_drive
@skip:
  LOAD X, other
  ADI X, 1
  STORE other, X
  IFLT X, DRIVE_C + 1, @other

  INK COLOUR_TITLE
  BLOCK LEFT, ROW_BOOT + 3, text_no_system
  INK COLOUR_POST
  INT GET_KEY
  IFEQ X, KEY_F1, setup
  CALL print_drives ; The disks can be different now
  GOTO boot

; Starts the system from drive X, returns if there is none
boot_drive:
  CALL check_drive
  IFEQ X, DRIVE_SYSTEM, @system
  IFEQ X, DRIVE_ERROR, @error
  RTS

@system:
  SAY text_starting
  CALL print_drive_letter

  ; The first sector is already loaded
@next:
  LOAD X, count
  SUI X, 1
  STORE count, X
  IFEQ X, 0, @start
  INT READ_SECTOR
  IFEQ X, 0, @next

@error:
  LDI X, LEFT
  LOAD Y, scr_row
  INT MOVE_CURSOR
  SAY text_disk_error
  CALL print_drive_letter
  LDI X, '\n'
  INT PUT_CHAR
  LDI X, ' '
  INT PUT_CHAR
  RTS

  ; The computer belongs to the system from here. AUTO only starts again if
  ; it returns.
@start:
  CALL set_colour
  INT CLEAR
  LOAD X, IO_DRIVE
  CALL BOOT_AREA
  GOTO start

; A sound with the pitch X * 32 Hz for Y * 10 ms, if it is not turned off
beep:
  LOAD Z, set_sound
  IFNZ Z, @end
  STORE SND_PITCH_H, X
  STORE SND_LENGTH, Y
  PUT SND_PITCH_L, 0
  STORE SND_WAVE, X ; Square
  STORE SND_FADE, X
  STORE SND_SLIDE, X
  PUT SND_VOLUME, 8
  PUT SND_PLAY, 1
@end:
  RTS

print_drive_letter:
  LOAD X, IO_DRIVE
  ADI X, 'A'
  INT PUT_CHAR
  RTS

; The results of check_drive, in the order of drive_names
DRIVE_EMPTY  = 0
DRIVE_DATA   = 1
DRIVE_SYSTEM = 2
DRIVE_ERROR  = 3

; Loads the first sector from drive X. X = result, count = sectors to load
check_drive:
  STORE IO_DRIVE, X
  STORE DISK_DRIVE, X
  LOAD X, DISK_STATUS
  LDI Y, DISK_INSERTED
  AND X, Y
  IFNZ X, @inserted
  LDI X, DRIVE_EMPTY
  RTS

@inserted:
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, BOOT_AREA >> 8
  INT READ_SECTOR
  IFEQ X, 0, @loaded
  LDI X, DRIVE_ERROR
  RTS

@loaded:
  LOAD X, BOOT_SIGN_1
  IFEQ X, $50, @sign_1
  GOTO @data
@sign_1:
  LOAD X, BOOT_SIGN_2
  IFEQ X, $08, @sign_2
  GOTO @data
@sign_2:
  LOAD X, BOOT_SECTORS
  STORE count, X
  IFEQ X, 0, @data
  IFLT X, 9, @system
@data:
  LDI X, DRIVE_DATA
  RTS
@system:
  LDI X, DRIVE_SYSTEM
  RTS

;--------------------------------- Start screen -------------------------------

ignore_irq:
  RTI

ignore_int:
  RTS

print_drives:
  BLOCK LEFT, ROW_DRIVES, text_drive_a
  LDI X, 0
  CALL @drive
  BLOCK LEFT, ROW_DRIVES + 1, text_drive_b
  LDI X, 1
  CALL @drive
  BLOCK LEFT, ROW_DRIVES + 2, text_drive_c
  LDI X, DRIVE_C
  CALL check_drive
  TEXT hard_names
  GOTO print_name
@drive:
  CALL check_drive
  TEXT drive_names
  GOTO print_name

;--------------------------------- Memory test --------------------------------

; Writes the inverse of the byte at M:N, reads it back, then restores it.
; Every wrong bit is added to Z.
.MAC TEST_BYTE
  LDM X
  NOT X
  STM X
  LDM Y
  EOR Y, X
  IOR Z, Y
  NOT X
  STM X
  ADI N, 1
.CAM

test_memory:
  PUT fault, 0
  STORE tested, X
  BLOCK LEFT, ROW_PARTS + 3, text_main_ram
  LDI X, MAIN_RAM >> 8
@main:
  STORE page, X
  CALL test_1k
  LOAD X, page
  IFLT X, HIGH_RAM >> 8, @main
  CALL print_result

  BLOCK LEFT, ROW_PARTS + 4, text_high_ram
  LOAD X, SYS_BANKS
  IFNZ X, @has_banks
  SAY text_none
  RTS
@has_banks:
  PUT tested, 0
@bank:
  STORE SYS_BANK, X
  PUT page, HIGH_RAM >> 8
@high:
  CALL test_1k
  LOAD X, page
  IFLT X, (HIGH_RAM >> 8) + 32, @high
  LOAD X, SYS_BANK
  ADI X, 1
  LOAD Y, SYS_BANKS
  POINT @bank
  JLR X, Y
  PUT SYS_BANK, 0

print_result:
  LOAD X, fault
  IFNZ X, @fault
  SAY text_ok
  RTS
@fault:
  SAY text_error
  RTS

; Tests 1K from page, moves page to the end of it, and prints the size so far
test_1k:
  PUT pages_left, 4
@page:
  LDI Z, 0
  LDI Y, 0
@bytes:
  LOAD X, page
  LDR M, X
  LDR N, Y
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  TEST_BYTE
  LDR Y, N
  LOAD X, set_test
  IFEQ X, 0, @page_done ; The quick test only checks 16 bytes of the page
  IFNZ Y, @bytes
@page_done:
  LOAD X, fault
  IOR X, Z
  STORE fault, X
  LOAD X, page
  ADI X, 1
  STORE page, X
  LOAD X, pages_left
  SUI X, 1
  STORE pages_left, X
  IFNZ X, @page

  LOAD X, tested
  IFEQ X, 0, @first
  SAY text_erase
@first:
  LOAD X, tested
  ADI X, 1
  STORE tested, X
  CALL text_print_padded
  LDI X, 'K'
  INT PUT_CHAR
  RTS

.INC "screen.asm"
.INC "setup.asm"
.INC "../Common08/text08.asm"
.INC "../Common08/disk08.asm"

;------------------------------------- Text -----------------------------------

text_logo:
  .DEF " ____   ___   ___\n"
  .DEF "|  _ \\ / _ \\ ( _ )\n"
  .DEF "| |_) | | | |/ _ \\\n"
  .DEF "|  __/| |_| | (_) |\n"
  .DEF "|_|    \\___/ \\___/", 0

text_title:
  .DEF "AUTO v5, Basic Input/Output System", 0
text_model_1:
  .DEF "Poly P08 Model 1", 0
text_model_2:
  .DEF "Poly P08 Model 2", 0

text_parts_1:
  .DEF "Processor   : C080 at 1 MHz\n"
  .DEF "Graphics    : G020, monochrome\n"
  .DEF "Sound       : A040, 4 voices", 0
text_parts_2:
  .DEF "Processor   : C080 at 1 MHz\n"
  .DEF "Graphics    : G160, 16 colours\n"
  .DEF "Sound       : A040, 4 voices", 0

text_main_ram: .DEF "Main RAM    : ", 0
text_high_ram: .DEF "High RAM    : ", 0
text_erase:    .DEF 8, 8, 8, 8, 0 ; Backspaces
text_ok:       .DEF " OK", 0
text_error:    .DEF " ERROR", 0
text_none:     .DEF "None", 0

text_drive_a:  .DEF "Drive A     : ", 0
text_drive_b:  .DEF "Drive B     : ", 0
text_drive_c:  .DEF "Drive C     : ", 0

drive_names:
  .DEF "Empty          ", 0
  .DEF "Data disk      ", 0
  .DEF "System disk    ", 0
  .DEF "Disk error     ", 0

hard_names:
  .DEF "None           ", 0
  .DEF "10M, no system ", 0
  .DEF "10M, system    ", 0
  .DEF "Disk error     ", 0

text_no_settings:
  .DEF "Setup memory is empty or damaged, using default settings", 0
text_fault:
  .DEF "MEMORY ERROR. Press any key to continue ", 0
text_keys:
  .DEF "Press F1 to enter SETUP", 0
text_id_1:
  .DEF "AUTO5-P08-1-C080-G020-A040", 0
text_id_2:
  .DEF "AUTO5-P08-2-C080-G160-A040", 0
text_starting:
  .DEF "Starting from drive ", 0
text_disk_error:
  .DEF "Cannot read the disk in drive ", 0
text_no_system:
  .DEF "NO SYSTEM DISK\n"
  .DEF "Insert a system disk and press any key ", 0

;------------------------------------- Data -----------------------------------

.ORG WORK_RAM + $10 ; After the IO addresses

text_data:  .RES TEXT_DATA_SIZE
disk_count: .RES DISK_COUNT_SIZE

count:      .RES 1
other:      .RES 1 ; Drive that is tried after the first one
fault:      .RES 1 ; Not 0 if the memory test found an error
tested:     .RES 1 ; Tested memory in K
page:       .RES 1
pages_left: .RES 1

set_values: ; In the order of the setup screen
set_order:  .RES 1 ; First drive
set_test:   .RES 1 ; 0: Quick, 1: Full
set_sound:  .RES 1 ; 0: On, 1: Off
set_text:   .RES 1 ; Text colour
set_back:   .RES 1 ; Background colour
set_saved:  .RES 1 ; 1 if they come from the setup memory

item:       .RES 1 ; Selected setting
item_count: .RES 1
row_item:   .RES 1 ; Setting that is being printed
direction:  .RES 1

box_col:    .RES 1
box_row:    .RES 1
box_width:  .RES 1 ; Without the frame
box_height: .RES 1
repeated:   .RES 1
repeats:    .RES 1

.ORG WORK_RAM + $100

line_data: .RES 256
