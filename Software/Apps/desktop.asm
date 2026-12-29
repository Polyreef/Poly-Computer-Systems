; Desktop - The icons of the installed apps and the drives
;
; This is the part of the system that starts first, and again when an app ends.
; Every app in the folder Apps has an icon.

.INC "../Desk08/desk08.asm"

names  = $7000 ; 32 bytes for each app
icons  = $8000 ; 64 bytes for each app: its header
sector = $9800
MAX_APPS = 64

COLUMNS     = 3
ROWS        = 5
PAGE_APPS   = COLUMNS * ROWS
CELL_WIDTH  = 12
CELL_HEIGHT = 36
FIRST_ROW   = 17
LABEL_MAX   = 11
DRIVE_COL   = 36
DRIVES      = 3
DRIVE_ITEM  = $80 ; Items from this are the drives, others are apps
NONE        = $FF

  APP 0, APP_NO_FILES
  .RES APP_HEADER - APP_ICON
  APP_BEGIN

  ; An app that Files has started is over, so Files comes back
  LOAD X, shell_files
  IFEQ X, 0, @desktop
  TEXT name_files
  CALL run_app
  PUT shell_files, 0
@desktop: ; The same for a program of Studio
  LOAD X, shell_return
  IFEQ X, 0, @no_studio
  PUT shell_return, 0
  TEXT name_studio
  CALL run_app
@no_studio:
  CALL load_apps
  LDI X, NONE
  STORE clicked, X
  LOAD X, shell_page
  LOAD Y, app_count
  POINT @page
  JLR X, Y
  LDI X, 0
  STORE shell_page, X
  STORE shell_selected, X
@page:
  TEXT menus
  INT SET_MENUS
  TEXT draw
  INT SET_DESKTOP

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_DESKTOP, click
  GOTO loop

;----------------------------------- Events -----------------------------------

menu: ; Menu Y, item Z
  IFEQ Y, 1, @drive
  IFEQ Z, 0, about
  IFEQ Z, 1, next_page
  IFEQ Z, 2, refresh
  INT DOS_EXIT
@drive:
  LDR X, Z
  GOTO open_drive

key: ; Y = key
  IFEQ Y, KEY_ENTER, @open
  IFEQ Y, KEY_PAGE_DOWN, next_page
  IFEQ Y, KEY_PAGE_UP, next_page
  LOAD X, shell_selected
  IFLT X, DRIVE_ITEM, @app
  LOAD X, shell_page ; From a drive to the apps
  IFEQ Y, KEY_LEFT, select
@app:
  IFEQ Y, KEY_LEFT, @left
  IFEQ Y, KEY_RIGHT, @right
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFLT Y, 'a', @capital
  SUI Y, 'a' - 'A'
@capital:
  LDR X, Y
  SUI X, 'A'
  IFLT X, DRIVES, open_drive
  GOTO loop
@open:
  LOAD X, shell_selected
  GOTO open_item

@left:
  LOAD Y, shell_page
  POINT loop
  JER X, Y
  SUI X, 1
  GOTO select
@right:
  ADI X, 1
  GOTO @possible
@up:
  IFLT X, DRIVE_ITEM, @up_app
  IFEQ X, DRIVE_ITEM, loop
  SUI X, 1
  GOTO select
@up_app:
  LDR Y, X
  LOAD Z, shell_page
  SUB Y, Z
  IFLT Y, COLUMNS, loop
  SUI X, COLUMNS
  GOTO select
@down:
  IFLT X, DRIVE_ITEM, @down_app
  IFEQ X, DRIVE_ITEM + DRIVES - 1, loop
  ADI X, 1
  GOTO select
@down_app:
  ADI X, COLUMNS
@possible: ; Only if it is an app on this page
  LOAD Y, app_count
  POINT @exists
  JLR X, Y
  GOTO loop
@exists:
  LDR Y, X
  LOAD Z, shell_page
  SUB Y, Z
  IFLT Y, PAGE_APPS, select
  GOTO loop

refresh:
  CALL load_apps
  LDI X, 0
  STORE shell_page, X
  STORE shell_selected, X
redraw:
  TEXT draw
  INT SET_DESKTOP
  GOTO loop

next_page:
  LOAD X, shell_page
  ADI X, PAGE_APPS
  LOAD Y, app_count
  POINT @page
  JLR X, Y
  LDI X, 0
@page:
  STORE shell_page, X
  STORE shell_selected, X
  GOTO redraw

; Another click soon on the same item opens it
click: ; Column Y, row Z of the screen
  STORE click_col, Y
  STORE click_row, Z
  CALL item_at
  IFEQ X, NONE, loop
  STORE item, X
  LOAD X, ticks
  LOAD Y, ticks_high
  LOAD Z, click_time + 1
  STORE click_time + 1, X
  STORE click_length, Y
  POINT @no_borrow
  JLR Z, X
  JER Z, X
  SUI Y, 1
@no_borrow:
  SUB X, Z
  LOAD Z, click_time
  SUB Y, Z
  LOAD Z, click_length
  STORE click_time, Z
  IFNZ Y, @single
  LOAD Y, double_click
  POINT @fast
  JLR X, Y
@single:
  LOAD X, item
  STORE clicked, X
  GOTO select
@fast:
  LOAD X, item
  LOAD Y, clicked
  EOR Y, X
  IFNZ Y, @single
  PUT clicked, NONE
  LOAD X, item

open_item:
  IFLT X, DRIVE_ITEM, open_app
  SUI X, DRIVE_ITEM

; Files opens drive X
open_drive:
  ADI X, 1
  STORE desktop_state, X
  PUT desktop_state + 1, 0
  PUT shell_files, 1
  TEXT name_files
  CALL run_app
  PUT shell_files, 0
  GOTO failed

open_app:
  LOAD Y, app_count
  POINT @exists
  JLR X, Y
  GOTO loop
@exists:
  CALL name_address
  STORE2 text_from
  CALL set_folder
  LOAD2 text_from
  CALL run_app
failed:
  TEXT text_failed
  LDI X, 0
  INT ASK
  GOTO loop

; Starts the app with the name at Y:Z, only returns if it is not possible
run_app:
  STORE2 text_from
  PUT document, 0
  CALL open_apps
  IFNZ X, @end
  LOAD2 text_from
  INT RUN
@end:
  RTS

open_apps:
  INT DOS_HOME
  TEXT name_apps
  INT FOLDER_OPEN
  RTS

; Apps start in the folder Desk08\Documents, or in the main one if it is missing
set_folder:
  LOAD X, dos_home
  ADI X, 1
  STORE desktop_state, X
  PUT desktop_state + 1, 0
  LOAD X, dos_home
  INT FILE_MOUNT
  IFNZ X, @end
  TEXT documents
  INT FOLDER_OPEN
  IFNZ X, @end
  TEXT documents + 7
  INT FOLDER_OPEN
  IFNZ X, @end
  LDI Z, 0
@next:
  POINT documents
  LDR O, Z
  LDM X
  POINT desktop_state + 1
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, documents_end - documents, @next
@end:
  RTS

about:
  LOAD X, SYS_MODEL
  ADI X, '0'
  STORE text_model, X
  TEXT text_40k
  STORE2 text_from
  LOAD X, SYS_MODEL
  IFEQ X, 1, @copy
  TEXT text_168k
  STORE2 text_from
@copy:
  LDI Z, 0
@next:
  LOAD X, text_from
  LOAD N, text_from + 1
  LDR M, X
  LDR O, Z
  LDM X
  POINT text_memory
  STM X
  LDI O, 0
  ADI Z, 1
  IFNZ X, @next
  TEXT text_about
  LDI X, 0
  INT ASK
  GOTO loop

;------------------------------------ Items -----------------------------------

; X = item at click_col, click_row, or NONE
item_at:
  LOAD Z, click_row
  IFLT Z, FIRST_ROW, @none
  SUI Z, FIRST_ROW
  LDI X, 0
@row:
  IFLT Z, CELL_HEIGHT, @found_row
  SUI Z, CELL_HEIGHT
  ADI X, 1
  GOTO @row
@found_row:
  IFLT X, ROWS, @column
@none:
  LDI X, NONE
  RTS
@column:
  LOAD Y, click_col
  IFLT Y, DRIVE_COL, @apps
  IFLT X, DRIVES, @drive
  GOTO @none
@drive:
  ADI X, DRIVE_ITEM
  RTS
@apps:
  LDR Z, X
  SHL X
  ADD X, Z ; * COLUMNS
@next:
  IFLT Y, CELL_WIDTH, @found
  SUI Y, CELL_WIDTH
  ADI X, 1
  GOTO @next
@found:
  LOAD Y, shell_page
  ADD X, Y
  LOAD Y, app_count
  POINT @end
  JLR X, Y
  GOTO @none
@end:
  RTS

; Selects item X, only the labels are drawn again
select:
  LOAD Y, shell_selected
  STORE shell_selected, X
  LDR X, Y
  CALL draw_label
  LOAD X, shell_selected
  CALL draw_label
  GOTO loop

; item_col, item_row = place of the icon of item X
item_place:
  IFLT X, DRIVE_ITEM, @app
  SUI X, DRIVE_ITEM
  LDI Y, DRIVE_COL
  STORE item_col, Y
  GOTO @rows
@app:
  LOAD Y, shell_page
  SUB X, Y
  LDI Y, 0
@divide:
  IFLT X, COLUMNS, @divided
  SUI X, COLUMNS
  ADI Y, 1
  GOTO @divide
@divided: ; Row Y, column X * CELL_WIDTH
  SHL X
  SHL X
  LDR Z, X
  SHL X
  ADD X, Z
  ADI X, 4
  STORE item_col, X
  LDR X, Y
@rows:
  LDI Y, FIRST_ROW
@multiply:
  IFEQ X, 0, @end
  ADI Y, CELL_HEIGHT
  SUI X, 1
  GOTO @multiply
@end:
  STORE item_row, Y
  RTS

; Y:Z = name of app X
name_address:
  LDR Y, X
  SHR Y
  SHR Y
  SHR Y
  ADI Y, names >> 8
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

; Y:Z = header of app X
icon_address:
  LDR Y, X
  SHR Y
  SHR Y
  ADI Y, icons >> 8
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  RTS

;----------------------------------- Drawing ----------------------------------

; The system calls this when the box on the desktop has to be drawn. X is 1 if
; something was drawn.
draw:
  LOAD X, box_col
  STORE clip_col, X
  LOAD Y, box_w
  ADD X, Y
  STORE clip_right, X
  LOAD X, box_row
  STORE clip_row, X
  LOAD Y, box_h
  ADD X, Y
  STORE clip_bottom, X
  PUT drawn, 0
  LOAD X, shell_page
@app:
  STORE item, X
  LOAD Y, app_count
  POINT @exists
  JLR X, Y
  GOTO @drives
@exists:
  LOAD Y, shell_page
  SUB X, Y
  IFLT X, PAGE_APPS, @on_page
  GOTO @drives
@on_page:
  CALL draw_item
  LOAD X, item
  ADI X, 1
  GOTO @app
@drives:
  LDI X, DRIVE_ITEM
@drive:
  STORE item, X
  CALL draw_item
  LOAD X, item
  ADI X, 1
  IFLT X, DRIVE_ITEM + DRIVES, @drive
  LOAD X, drawn
  RTS

; Draws the item in item, if a part of it is in the box
draw_item:
  LOAD X, item
  CALL item_place
  LOAD X, item_row
  LOAD Y, clip_bottom
  POINT @below
  JLR X, Y
@end:
  RTS
@below:
  ADI X, CELL_HEIGHT
  LOAD Y, clip_row
  POINT @right
  JLR Y, X
  RTS
@right: ; The label is wider than the icon, 4 columns on both sides
  LOAD X, item_col
  ADI X, 7
  LOAD Y, clip_col
  POINT @left
  JLR Y, X
  RTS
@left:
  SUI X, 11
  LOAD Y, clip_right
  POINT @draw
  JLR X, Y
  RTS
@draw:
  PUT drawn, 1
  LOAD X, item_col
  STORE box_col, X
  LOAD X, item_row
  STORE box_row, X
  PUT box_w, 3
  PUT box_h, ICON_HEIGHT
  LOAD X, item
  IFEQ X, DRIVE_ITEM + DRIVE_C, @hard
  IFLT X, DRIVE_ITEM, @app
  TEXT picture_floppy
  GOTO @picture
@hard:
  TEXT picture_hard
  GOTO @picture
@app:
  CALL icon_address
  ADI Z, APP_ICON
@picture:
  INT DRAW_PICTURE
  LOAD X, item

; Draws the name of item X under its icon
draw_label:
  STORE item, X
  IFLT X, DRIVE_ITEM, @app
  ADI X, 'A' - DRIVE_ITEM
  STORE drive_name + 1, X
  TEXT drive_name
  GOTO @name
@app:
  LOAD Y, app_count
  POINT @exists
  JLR X, Y
  RTS
@exists:
  CALL name_address
@name:
  STORE2 text_from
  LDI Z, 0 ; LABEL_MAX characters at most
@copy:
  LOAD X, text_from
  LOAD N, text_from + 1
  LDR M, X
  LDR O, Z
  LDM X
  POINT label
  STM X
  LDI O, 0
  IFEQ X, 0, @length
  ADI Z, 1
  IFLT Z, LABEL_MAX, @copy
  PUT label + LABEL_MAX, 0
@length:
  STORE label_length, Z
  LOAD X, item
  CALL item_place
  LOAD X, item
  LOAD Y, shell_selected
  EOR X, Y
  IFEQ X, 0, @selected
  LDI X, STYLE_NORMAL
  GOTO @style
@selected:
  LDI X, STYLE_INVERSE
@style:
  INT SET_STYLE
  LOAD X, item_col ; In the middle
  ADI X, 2
  LOAD Y, label_length
  ADI Y, 1
  SHR Y
  SUB X, Y
  LOAD Y, item_row
  ADI Y, ICON_HEIGHT + 3
  INT SET_CURSOR
  TEXT label
  INT DRAW_TEXT
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  RTS

;------------------------------------ Apps ------------------------------------

; Files is always the first one, a newer version can be anywhere in the folder
files_first:
  LDI X, 0
@next:
  STORE item, X
  LOAD Y, app_count
  POINT @compare
  JLR X, Y
  RTS
@compare:
  CALL name_address
  STORE2 text_from
  LDI Z, 0
@letter:
  CALL @load
  POINT name_files
  LDR O, Z
  LDM Y
  LDI O, 0
  EOR Y, X
  IFNZ Y, @other
  ADI Z, 1
  IFNZ X, @letter
@move: ; It changes places with the one before it until it is the first
  LOAD X, item
  IFEQ X, 0, @end
  CALL name_address
  STORE2 text_from
  LOAD X, item
  SUI X, 1
  STORE item, X
  CALL name_address
  STORE2 name_before
  LDI Z, 0
@exchange:
  CALL @load
  PSH X
  LOAD X, name_before
  LOAD N, name_before + 1
  LDR M, X
  LDR O, Z
  LDM Y
  POP X
  STM X
  LDI O, 0
  LOAD X, text_from
  LOAD N, text_from + 1
  LDR M, X
  LDR O, Z
  STM Y
  LDI O, 0
  ADI Z, 1
  IFLT Z, ENTRY_BYTES, @exchange
  GOTO @move
@end:
  RTS
@other:
  LOAD X, item
  ADI X, 1
  GOTO @next
@load: ; X = byte Z of the name
  LOAD X, text_from
  LOAD N, text_from + 1
  LDR M, X
  LDR O, Z
  LDM X
  LDI O, 0
  RTS

; Reads the names and the headers of the apps
load_apps:
  PUT app_count, 0
  CALL open_apps
  IFNZ X, @end
  INT FOLDER_FIRST
@next:
  IFNZ X, @headers
  LOAD X, FILE_ENTRY + ENTRY_TYPE
  IFEQ X, TYPE_PROGRAM, @add
@skip:
  INT FOLDER_NEXT
  GOTO @next
@add:
  LOAD X, app_count
  IFEQ X, MAX_APPS, @headers
  CALL name_address
  STORE2 text_from
  LDI Z, 0
@copy:
  POINT FILE_ENTRY
  LDR O, Z
  LDM Y
  LDI O, 0
  LOAD X, text_from
  LOAD N, text_from + 1
  LDR M, X
  LDR O, Z
  STM Y
  LDI O, 0
  ADI Z, 1
  IFLT Z, ENTRY_BYTES, @copy
  LOAD X, app_count
  ADI X, 1
  STORE app_count, X
  GOTO @skip

@headers:
  CALL files_first
  LDI X, 0
@app:
  STORE item, X
  LOAD Y, app_count
  POINT @read
  JLR X, Y
@end:
  RTS
@read:
  CALL name_address
  INT FILE_OPEN
  IFNZ X, @unknown
  PUT IO_ADDR_H, sector >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @unknown
  LOAD2 sector
  IFEQ Y, 'D', @maybe
@unknown: ; An empty icon
  TEXT picture_unknown - APP_ICON
  GOTO @store
@maybe:
  IFEQ Z, '8', @known
  GOTO @unknown
@known:
  TEXT sector
@store:
  STORE2 text_from
  LOAD X, item
  CALL icon_address
  STORE @to + 1, Y
  STORE @to + 3, Z
  LDI Z, 0
@byte:
  LOAD X, text_from
  LOAD N, text_from + 1
  LDR M, X
  LDR O, Z
  LDM X
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, APP_HEADER, @byte
  LOAD X, item
  ADI X, 1
  GOTO @app

;------------------------------------ Texts -----------------------------------

menus:
  .DEF "Desk08", 0, "About...", 0, "Next page", 0, "Refresh", 0
  .DEF "Quit to DOS", 0, 0
  .DEF "Drives", 0, "Drive A", 0, "Drive B", 0, "Drive C", 0, 0
  .DEF 0

text_about: .DEF "Desk08 version 1\nPoly P08 Model "
text_model: .RES 1
  .DEF "\nMemory: "
text_memory: .RES 6
text_40k:  .DEF "40K", 0
text_168k: .DEF "168K", 0
text_failed: .DEF "The app cannot be started.\nIt can be too big, or its\ndisk is not in the drive.", 0

name_studio: .DEF "Studio", 0
name_files: .DEF "Files", 0
name_apps:  .DEF "Apps", 0
documents:  .DEF "Desk08", 0, "Documents", 0, 0
documents_end:
drive_name: .DEF " A ", 0

picture_floppy:
  .DEF $00, $00, $00
  .DEF $3F, $FF, $FC
  .DEF $42, $00, $1A
  .DEF $42, $00, $1A
  .DEF $42, $00, $1A
  .DEF $42, $00, $1A
  .DEF $43, $FF, $F2
  .DEF $40, $00, $02
  .DEF $40, $00, $02
  .DEF $47, $FF, $E2
  .DEF $44, $00, $22
  .DEF $45, $FF, $A2
  .DEF $44, $00, $22
  .DEF $45, $FF, $A2
  .DEF $44, $00, $22
  .DEF $45, $F8, $22
  .DEF $44, $00, $22
  .DEF $7F, $FF, $FE
  .DEF $00, $00, $00
  .DEF $00, $00, $00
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
picture_unknown:
  .DEF $FF, $FF, $FF
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $FF, $FF, $FF
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $80, $00, $01
  .DEF $FF, $FF, $FF
  .DEF $00, $00, $00

;------------------------------------ Data ------------------------------------

app_count:    .RES 1
item:         .RES 1
item_col:     .RES 1
item_row:     .RES 1
clip_col:     .RES 1
clip_right:   .RES 1
clip_row:     .RES 1
clip_bottom:  .RES 1
drawn:        .RES 1
label:        .RES LABEL_MAX + 1
label_length: .RES 1
text_from:    .RES 2
name_before:  .RES 2
clicked:      .RES 1
click_col:    .RES 1
click_row:    .RES 1
click_time:   .RES 2
click_length: .RES 1
program_end:
  .RES names - program_end ; An error here means that the program is too long
