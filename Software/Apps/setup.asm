; Setup - Installs Desk08 on the hard drive
;
; The system starts this first if it is on the disk: System/Setup. It copies
; every file in the main folder of its disk and in the folders there, except
; itself, then the boot sectors.

.INC "../Desk08/desk08.asm"

TARGET      = 2 ; The hard drive
MAX_FOLDERS = 16
MAX_ITEMS   = 128
BAR_WIDTH   = 28

folders = $6E00 ; 32 bytes for each, like on the disk
items   = $7000 ; The same, but ITEM_FOLDER is the number of its folder
buffer  = $8000 ; 4K
header  = $8000 ; First sector of the hard drive
boot_sectors = $9000

ITEM_FOLDER = 22 ; 0: main folder

NONE = $FF

; The settings of AUTO, see AUTO.txt
SETUP_SIGN     = $08
SETUP_CHECKSUM = $55
DEFAULT_COLOUR = $1F

.ORG APP_START

  LOAD X, system_drive
  IFEQ X, TARGET, wrong_disk
welcome:
  TEXT window_welcome
  INT WINDOW_OPEN
  CALL wait_button
  PSH X
  TEXT window_welcome
  INT WINDOW_CLOSE
  POP X
  IFEQ X, 0, check
end:
  RTS ; The system starts the desktop
wrong_disk:
  TEXT text_wrong_disk
  LDI X, 0
  INT ASK
  RTS

; X = number of the button that was used, or NONE for Escape
wait_button:
  INT WAIT_EVENT
  IFEQ X, EVENT_CONTROL, @button
  IFEQ X, EVENT_KEY, @key
  GOTO wait_button
@button:
  LDR X, Y
  RTS
@key:
  IFEQ Y, KEY_ESCAPE, @escape
  GOTO wait_button
@escape:
  LDI X, NONE
  RTS

;------------------------------- The hard drive -------------------------------

check:
  LDI X, TARGET
  INT FILE_MOUNT
  IFEQ X, FILE_OK, @has_files
  IFEQ X, FILE_NO_FS, @unknown
  TEXT text_no_drive
  LDI X, 0
  INT ASK
  GOTO welcome

@unknown:
  TEXT text_format
  GOTO @ask
@has_files:
  TEXT window_keep
  INT WINDOW_OPEN
  CALL wait_button
  PSH X
  TEXT window_keep
  INT WINDOW_CLOSE
  POP X
  IFEQ X, 0, @keep
  IFEQ X, 1, @erase
  GOTO welcome
@erase:
  TEXT text_erase
@ask: ; Cancel has the focus, so Enter does not delete everything
  STORE2 warning
  TEXT window_delete
  INT WINDOW_OPEN
  CALL wait_button
  PSH X
  TEXT window_delete
  INT WINDOW_CLOSE
  POP X
  IFEQ X, 1, @confirmed
  GOTO welcome
@confirmed:
  LDI X, 1
  GOTO @start
@keep:
  LDI X, 0
@start:
  STORE formatting, X

;----------------------------------- Copying ----------------------------------

  PUT bar, 0
  STORE bar_rest, X
  STORE current, X ; An empty name
  STORE current + 1, X
  TEXT window_copy
  INT WINDOW_OPEN

  ; The disk is read first, so nothing happens to the hard drive if it is bad
  CALL read_boot
  IFNZ X, failed
  CALL make_list
  IFNZ X, failed

  LOAD X, formatting
  IFEQ X, 0, @formatted
  LDI X, TARGET
  TEXT label
  CALL disk_format
  IFNZ X, failed
@formatted:

  LDI X, TARGET
  INT FILE_MOUNT
  IFNZ X, failed
  INT FILE_SPACE
  IFNZ X, failed
  LOAD X, needed ; Y:Z must be more
  POINT failed_full
  JLR Y, X
  POINT @enough
  JLR X, Y
  LOAD X, needed + 1
  POINT @enough
  JLR X, Z
  GOTO failed_full
@enough:

  LDI X, 0
@next:
  STORE item, X
  LOAD Y, item_count
  POINT @complete
  JER X, Y
  CALL item_address
  STORE2 current
  CALL draw_name
  CALL copy_item
  IFNZ X, failed
  CALL step_bar
  LOAD X, item
  ADI X, 1
  GOTO @next

@complete: ; Only a complete system can be started
  CALL write_boot
  IFNZ X, failed

  TEXT window_copy
  INT WINDOW_CLOSE
  TEXT window_end
  INT WINDOW_OPEN
@wait:
  CALL wait_button
  IFEQ X, 1, @restart
  IFEQ X, 0, @wait ; The checkbox
  CALL save_order
  TEXT window_end
  INT WINDOW_CLOSE
  RTS
@restart:
  CALL save_order
  LDI X, $80
  SIR X
  GOTO $0000

failed_full:
  LDI X, FILE_FULL
failed:
  STORE result, X
  INT FILE_CLOSE
  TEXT window_copy
  INT WINDOW_CLOSE
  LOAD X, result
  TEXT text_full
  IFEQ X, FILE_FULL, @show
  TEXT text_failed
@show:
  LDI X, 0
  INT ASK
  GOTO welcome

; Y:Z = item X
item_address:
  LDI Y, items >> 8
  GOTO entry_address
folder_address:
  LDI Y, folders >> 8
entry_address: ; Y:0 + X * 32
  LDR Z, X
  SHR X
  SHR X
  SHR X
  ADD Y, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

; Reads the boot sectors to boot_sectors, X is not 0 if there was an error
read_boot:
  LOAD X, system_drive
  STORE IO_DRIVE, X
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, boot_sectors >> 8
  LDI X, 8
@next:
  STORE count, X
  INT READ_SECTOR
  IFNZ X, @error
  LOAD X, count
  SUI X, 1
  IFNZ X, @next
  RTS
@error:
  LDI X, FILE_ERROR
  RTS

; Writes them to the hard drive, but its header stays. The first sector is the
; last one, because it makes the disk a system disk.
write_boot:
  PUT IO_DRIVE, TARGET
  PUT IO_SECTOR_H, 0
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, header >> 8
  INT READ_SECTOR
  IFNZ X, @error
  LDI Z, $E0
@header:
  LDI M, (header >> 8) + 1
  LDR N, Z
  LDM X
  LDI M, (boot_sectors >> 8) + 1
  STM X
  ADI Z, 1
  IFLT Z, $FD, @header

  PUT IO_SECTOR_L, 1
  PUT IO_ADDR_H, (boot_sectors >> 8) + 2
  PUT IO_ADDR_L, 0
  LDI X, 7
@next:
  STORE count, X
  INT WRITE_SECTOR
  IFNZ X, @error
  LOAD X, count
  SUI X, 1
  IFNZ X, @next
  STORE IO_SECTOR_L, X
  STORE IO_ADDR_L, X
  PUT IO_ADDR_H, boot_sectors >> 8
  INT WRITE_SECTOR
  IFNZ X, @error
  RTS
@error:
  LDI X, FILE_ERROR
  RTS

; Finds every file that has to be copied, X = FILE_...
make_list:
  LDI X, 0
  STORE folder_count, X
  STORE item_count, X
  STORE needed, X
  STORE needed + 1, X
  STORE folder, X
@folder:
  LOAD X, system_drive
  CALL select
  IFNZ X, @end
  INT FOLDER_FIRST
@entry:
  IFEQ X, FILE_END, @next_folder
  IFNZ X, @end
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_FOLDER, @is_folder

  TEXT FILE_ENTRY
  STORE2 compare_to
  TEXT name_setup
  CALL same_text
  IFNZ X, @skip
  LOAD X, item_count
  IFEQ X, MAX_ITEMS, @too_many
  CALL item_address
  CALL take_entry
  LOAD X, item_count
  CALL item_address
  LOAD X, folder
  LDR M, Y
  LDR N, Z
  LDI O, ITEM_FOLDER
  STM X
  LDI O, 0
  LOAD X, item_count
  ADI X, 1
  STORE item_count, X

  ; Its size in K + 3, because blocks and folders also need space
  LOAD X, FILE_ENTRY + ENTRY_SIZE + 1
  SHR X
  SHR X
  ADI X, 3
  LOAD Y, FILE_ENTRY + ENTRY_SIZE
  LDR Z, Y
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHR Y
  SHR Y
  ADD Z, X
  POINT @carry_1
  JLR Z, X
@added:
  LOAD X, needed + 1
  ADD Z, X
  STORE needed + 1, Z
  POINT @carry_2
  JLR Z, X
@added_2:
  LOAD X, needed
  ADD X, Y
  STORE needed, X
@skip:
  INT FOLDER_NEXT
  GOTO @entry
@carry_1:
  ADI Y, 1
  GOTO @added
@carry_2:
  ADI Y, 1
  GOTO @added_2

@is_folder: ; Only the ones in the main folder
  LOAD X, folder
  IFNZ X, @skip
  LOAD X, folder_count
  IFEQ X, MAX_FOLDERS, @too_many
  CALL folder_address
  CALL take_entry
  LOAD X, folder_count
  ADI X, 1
  STORE folder_count, X
  GOTO @skip

@next_folder:
  LOAD X, folder
  LOAD Y, folder_count
  POINT @complete
  JER X, Y
  ADI X, 1
  STORE folder, X
  GOTO @folder
@complete:
  LDI X, 0
@end:
  RTS
@too_many:
  LDI X, FILE_DENIED
  RTS

; Copies the entry that was found to Y:Z
take_entry:
  STORE2 copy_to
  LDI Z, 0
@next:
  POINT FILE_ENTRY
  LDR O, Z
  LDM X
  PSH X
  LDI O, 0
  LOAD X, copy_to
  LOAD Y, copy_to + 1
  LDR M, X
  LDR N, Y
  LDR O, Z
  POP X
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, ENTRY_BYTES, @next
  RTS

; X is not 0 if the text at Y:Z is the same as the one at compare_to
same_text:
  LDR M, Y
  LDR N, Z
  LDM X
  STORE compared, X
  PSH Y
  PSH Z
  LOAD2 compare_to
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  STORE2 compare_to
  POP Z
  POP Y
  ADI Z, 1
  IFNZ Z, @same_page_2
  ADI Y, 1
@same_page_2:
  PSH Y
  LOAD Y, compared
  EOR Y, X
  STORE compared, Y
  POP Y
  PSH X
  LOAD X, compared
  IFNZ X, @different
  POP X
  IFNZ X, same_text
  LDI X, 1
  RTS
@different:
  POP X
  LDI X, 0
  RTS

; Selects the folder with the number in folder on drive X, X = FILE_...
select:
  STORE drive, X
  INT FILE_MOUNT
  IFNZ X, @end
  LOAD X, folder
  IFEQ X, 0, @end
  SUI X, 1
  CALL folder_address
  INT FOLDER_OPEN
  IFEQ X, FILE_NOT_FOUND, @missing
@end:
  RTS
@missing: ; It is created on the hard drive
  LOAD X, drive
  IFEQ X, TARGET, @create
  LDI X, FILE_NOT_FOUND
  RTS
@create:
  LOAD X, folder
  SUI X, 1
  CALL folder_address
  INT FOLDER_CREATE
  IFNZ X, @end
  LOAD X, folder
  SUI X, 1
  CALL folder_address
  INT FOLDER_OPEN
  RTS

; Copies the file at current, X = FILE_... It has another name until it is
; complete, so the old one is not lost if something goes wrong.
copy_item:
  LOAD2 current
  LDR M, Y
  LDR N, Z
  LDI O, ITEM_FOLDER
  LDM X
  LDI O, 0
  STORE folder, X
  LOAD X, system_drive
  CALL select
  IFNZ X, @end
  LOAD2 current
  INT FILE_OPEN
  IFNZ X, @end
  LOAD X, FILE_SIZE
  STORE left, X
  LOAD X, FILE_SIZE + 1
  STORE left + 1, X
  LOAD X, FILE_SIZE + 2
  STORE left + 2, X
  INT FILE_SWAP
  LDI X, TARGET
  CALL select
  IFNZ X, @end
  TEXT name_new
  INT FILE_DELETE ; From an installation that was not finished
  IFEQ X, FILE_OK, @no_old
  IFEQ X, FILE_NOT_FOUND, @no_old
@end:
  RTS
@no_old:
  LOAD2 current
  LDR M, Y
  LDR N, Z
  LDI O, ENTRY_TYPE
  LDM X
  LDI O, 0
  TEXT name_new
  INT FILE_CREATE
  IFNZ X, @end

@part:
  LOAD X, left
  LOAD Y, left + 1
  LOAD Z, left + 2
  IOR X, Y
  IOR X, Z
  IFEQ X, 0, @complete
  INT FILE_SWAP
  CALL @buffer
  LDI X, 8
  INT FILE_READ
  STORE result, X
  INT FILE_SWAP
  LOAD X, result
  IFNZ X, @failed

  ; 4K, or the rest
  LOAD X, left
  LOAD Y, left + 1
  LOAD Z, left + 2
  IFNZ X, @whole
  IFLT Y, $10, @last
@whole:
  IFLT Y, $10, @borrow
  GOTO @no_borrow
@borrow:
  SUI X, 1
@no_borrow:
  SUI Y, $10
  STORE left, X
  STORE left + 1, Y
  LDI Y, $10
  LDI Z, 0
  GOTO @write
@last:
  PUT left + 1, 0
  STORE left + 2, X
@write:
  PSH Y
  PSH Z
  CALL @buffer
  POP Z
  POP Y
  INT FILE_WRITE
  IFEQ X, 0, @part
@failed:
  PSH X
  INT FILE_CLOSE
  TEXT name_new
  INT FILE_DELETE
  POP X
  RTS

@complete:
  INT FILE_CLOSE
  IFNZ X, @end
  LOAD2 current
  INT FILE_DELETE
  IFEQ X, FILE_OK, @rename
  IFEQ X, FILE_NOT_FOUND, @rename
  RTS
@rename:
  LOAD2 current
  STORE2 FILE_NEW
  TEXT name_new
  INT FILE_RENAME
  RTS
@buffer:
  PUT IO_ADDR_H, buffer >> 8
  PUT IO_ADDR_L, 0
  RTS

; Saves the first drive in the settings of AUTO if the checkbox is checked
save_order:
  LOAD X, end_controls + 3
  IFNZ X, @save
  RTS
@save: ; The others stay the same if they are valid
  CALL checksum
  LOAD Y, SETUP + 4
  EOR X, Y
  IFNZ X, @default
  LOAD X, SETUP
  IFEQ X, SETUP_SIGN, @valid
@default:
  PUT SETUP, SETUP_SIGN
  PUT SETUP + 2, 0
  PUT SETUP + 3, DEFAULT_COLOUR
@valid:
  PUT SETUP + 1, TARGET
  CALL checksum
  STORE SETUP + 4, X
  RTS

checksum:
  LDI X, SETUP_CHECKSUM
  LOAD Y, SETUP
  ADD X, Y
  LOAD Y, SETUP + 1
  ADD X, Y
  LOAD Y, SETUP + 2
  ADD X, Y
  LOAD Y, SETUP + 3
  ADD X, Y
  RTS

;----------------------------------- Drawing ----------------------------------

draw_welcome:
  BOX 2, 7, 3, 20
  TEXT picture_hard
  INT DRAW_PICTURE
  WRITE 7, 8, text_title
  WRITE 2, 36, text_welcome
  RTS

draw_keep:
  WRITE 2, 6, text_keep
  RTS

draw_delete:
  LDI X, 2
  LDI Y, 8
  INT SET_CURSOR
  LOAD2 warning
  INT DRAW_TEXT
  RTS

draw_end:
  WRITE 2, 6, text_end
  RTS

draw_copy:
  WRITE 2, 6, text_copy
  BOX 2, 32, BAR_WIDTH + 2, 12
  INT DRAW_FRAME
  CALL draw_name
; The bar is between columns 3 and BAR_WIDTH + 3
draw_bar:
  LOAD X, bar
  IFNZ X, @some
  RTS
@some:
  STORE box_w, X
  PUT box_col, 3
  PUT box_row, 34
  PUT box_h, 8
  LDI X, FILL_BLUE
  INT DRAW_FILL
  RTS

; Draws the name of the file that is being copied
draw_name:
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  BOX 2, 18, 20, 9
  LDI X, FILL_WHITE
  INT DRAW_FILL
  LDI X, 2
  LDI Y, 18
  INT SET_CURSOR
  LOAD2 current
  IFEQ Y, 0, @end
  INT DRAW_TEXT
@end:
  RTS

; One more file is ready
step_bar:
  LOAD X, bar_rest
  ADI X, BAR_WIDTH
  LOAD Y, item_count
@next:
  POINT @end
  JLR X, Y
  SUB X, Y
  STORE bar_rest, X
  LOAD X, bar
  ADI X, 1
  STORE bar, X
  LOAD X, bar_rest
  GOTO @next
@end:
  STORE bar_rest, X
  GOTO draw_bar

;------------------------------------ Texts -----------------------------------

window_welcome:
  WINDOW 2, 40, 36, 122, 0, title, draw_welcome, welcome_controls
welcome_controls:
  CONTROL CONTROL_BUTTON, 5, 90, 11, button_install
  CONTROL CONTROL_BUTTON, 18, 90, 14, button_try
  .DEF CONTROL_END

window_keep:
  WINDOW 2, 50, 36, 104, 0, title, draw_keep, keep_controls
keep_controls:
  CONTROL CONTROL_BUTTON, 2, 50, 17, button_keep
  CONTROL CONTROL_BUTTON, 2, 70, 17, button_erase
  CONTROL CONTROL_BUTTON, 23, 70, 10, button_cancel
  .DEF CONTROL_END

window_delete:
  WINDOW 3, 55, 34, 78, 0, title, draw_delete, delete_controls
delete_controls:
  CONTROL CONTROL_BUTTON, 18, 46, 10, button_cancel
  CONTROL CONTROL_BUTTON, 4, 46, 12, button_delete
  .DEF CONTROL_END

window_copy:
  WINDOW 3, 70, 34, 64, 0, title, draw_copy, 0

window_end:
  WINDOW 2, 50, 36, 96, 0, title, draw_end, end_controls
end_controls:
  CONTROL CONTROL_CHECKBOX, 2, 42, 1, text_order
  CONTROL CONTROL_BUTTON, 6, 62, 11, button_restart
  CONTROL CONTROL_BUTTON, 19, 62, 11, button_desktop
  .DEF CONTROL_END

title: .DEF "Desk08 Setup", 0

text_title: .DEF "Welcome to Desk08,\nthe system of the Poly P08.", 0
text_welcome:
  .DEF "Setup can install Desk08 on the\n"
  .DEF "hard drive. Then the computer\n"
  .DEF "starts without this disk.\n"
  .DEF "You can also try it first.", 0
text_keep:
  .DEF "There are files on the hard\n"
  .DEF "drive. You can keep them, only\n"
  .DEF "the files of Desk08 will be\n"
  .DEF "replaced.", 0
text_copy: .DEF "Copying to the hard drive:", 0
text_end:
  .DEF "Desk08 is on the hard drive.\n"
  .DEF "The disk is not needed to start\n"
  .DEF "the computer any more.", 0
text_order: .DEF "Hard drive is the first drive", 0

button_install: .DEF "Install", 0
button_try:     .DEF "Try it first", 0
button_keep:    .DEF "Keep my files", 0
button_erase:   .DEF "Erase all...", 0
button_cancel:  .DEF "Cancel", 0
button_delete:  .DEF "Delete all", 0
button_restart: .DEF "Restart", 0
button_desktop: .DEF "Desktop", 0

text_format:
  .DEF "The hard drive has to be\n"
  .DEF "prepared. Everything on it\n"
  .DEF "will be deleted!", 0
text_erase:
  .DEF "Do you really want to delete\n"
  .DEF "everything on the hard drive?", 0
text_no_drive: .DEF "There is no hard drive,\nor it does not work.", 0
text_full: .DEF "There is not enough space\non the hard drive.", 0
text_failed:
  .DEF "The installation is not\n"
  .DEF "complete: a disk cannot be\n"
  .DEF "read or written.", 0
text_wrong_disk:
  .DEF "Start the computer from the\n"
  .DEF "disk of Desk08 to install it.", 0

label:      .DEF "Hard drive", 0
name_setup: .DEF "Setup", 0
name_new:   .DEF "Desk08 new file", 0

picture_hard:
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $0F, $FF, $F0
  .DEF $10, $00, $08
  .DEF $20, $00, $04
  .DEF $40, $00, $02
  .DEF $FF, $FF, $FF
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $9F, $FF, $81
  .DEF $80, $00, $19
  .DEF $9F, $FF, $99
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $FF, $FF, $FF
  .DEF $60, $00, $06
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00

.INC "../Common08/file08.asm"
.INC "../Common08/format08.asm"

;------------------------------------ Data ------------------------------------

formatting:   .RES 1
warning:      .RES 2 ; Text of window_delete
result:       .RES 1
count:        .RES 1
drive:        .RES 1
folder:       .RES 1 ; 0: main folder
folder_count: .RES 1
item:         .RES 1
item_count:   .RES 1
needed:       .RES 2 ; K
current:      .RES 2 ; The file that is being copied, or 0
left:         .RES 3
copy_to:      .RES 2
compare_to:   .RES 2
compared:     .RES 1
bar:          .RES 1
bar_rest:     .RES 1
program_end: ; Must be before folders
