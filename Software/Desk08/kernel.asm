; Desk08 - The system: drawing, windows, menus and events
;
; This is a program for DOS08, it loads it to $2000. See Desk08.txt for the
; memory map.

.INC "desk08.asm"

FONT_COLOUR = HIGH_RAM ; Bank 0, model 2 only
KEEP_BANK   = 1        ; What is under a menu, model 2 only
KEEP_START  = $4B00    ; The same on model 1, until APP_START
FONT_START  = $4780    ; Has to be in the middle of a page
MOVED_BYTES = 126

.MAC INTERRUPTS_OFF
  LDI X, $80
  SIR X
.CAM

.MAC INTERRUPTS_ON
  LDI X, 0
  SIR X
.CAM

.ORG MAIN_RAM

; The header of DOS programs: 32K main memory, 0K high memory
  .DEF "P8", 32, 0, 0, 0, 0, 0

kernel:
  LDI O, 0
  LDI X, $80
  SIR X
  LDI S, STACK >> 8
  LDI T, STACK & $FF

  GOTO kernel_start

; Starts the desktop. When a program ends, it is loaded again.
desktop:
  CALL program_clear
  INT DOS_HOME
  TEXT name_system
  INT FOLDER_OPEN
  IFNZ X, program_error
  TEXT name_desktop
  INT FILE_OPEN
  IFNZ X, program_error

; Loads the open file and starts it. Only the first 19.5K if it is longer: an app
; can load the rest itself, file_data shows where it is.
program_load:
  PUT IO_ADDR_H, APP_START >> 8
  PUT IO_ADDR_L, 0
  LDI X, (APP_END - APP_START) / 512
  INT FILE_READ
  IFNZ X, program_error
  LOAD2 APP_START
  IFEQ Y, 'D', @maybe
  GOTO program_error
@maybe:
  IFEQ Z, '8', @app
  GOTO program_error
@app:
  LOAD X, SYS_BANKS
  LOAD Y, APP_START + APP_BANKS
  POINT program_error
  JLR X, Y
  CALL APP_CODE
  GOTO desktop

program_error:
  TEXT text_no_program
  LDI X, 0
  CALL ask
  GOTO desktop

; Starts the program with the name at Y:Z in the selected folder. It only
; returns if that is not possible, X = FILE_...
run:
  INT FILE_OPEN
  IFEQ X, 0, @found
  RTS
@found:
  LDI T, STACK & $FF
  CALL program_clear
  GOTO program_load

; Removes everything that belongs to the last program
program_clear:
  LDI X, 0
  STORE window_count, X
  STORE modal, X
  STORE SND_CTRL, X
  STORE SND_PLAY, X
  STORE SND_PLAY + SND_VOICE, X
  STORE SND_PLAY + SND_VOICE * 2, X
  LDI Y, 0
  LDI Z, 0
  CALL set_menus
  LDI Y, 0
  LDI Z, 0
  GOTO set_desktop

.INC "draw.asm"
.INC "pointer.asm"
.INC "window.asm"
.INC "menu.asm"
.INC "event.asm"
.INC "service.asm"

; New services can use the memory from here to the font
code_end:
.ORG FONT_START
.INC "font.asm"
font_end:
kernel_end:

; This is only needed once. It is at the place where menus keep the picture under
; them, so it can be overwritten.
.ORG KEEP_START
.INC "start.asm"

;------------------------------------- Data -----------------------------------

; The first ones are in desk08.asm, programs can use them
.ORG system_data + 14

window_list:  .RES MAX_WINDOWS * 2
window_count: .RES 1

click_new: .RES 1
click_col: .RES 1
click_row: .RES 1
flash_start: .RES 1
polling:   .RES 1 ; 1 if wait_event must not wait

origin_col: .RES 1
origin_row: .RES 1

text_col:   .RES 1
text_row:   .RES 1
text_left:  .RES 1
text_and:   .RES 1
text_xor:   .RES 1

draw_stack: .RES 1
draw_first: .RES 1
draw_count: .RES 1
draw_row:   .RES 1
draw_left:  .RES 1
draw_page:  .RES 1
draw_low:   .RES 1
draw_n:     .RES 1

fill_even: .RES 1
fill_odd:  .RES 1
fill_last: .RES 1
fill_rest: .RES 1
fill_top:  .RES 1

frame_h:     .RES 1
frame_row:   .RES 1
side_byte:   .RES 1
side_invert: .RES 1
side_and:    .RES 1
side_xor:    .RES 1

part_byte: .RES 1
part_left: .RES 1

kept_bank:  .RES 1
keep_s:     .RES 1
keep_t:     .RES 1
keep_full:  .RES 1 ; 1 if there was no place for something
keep_entry: .RES 2

char_s:     .RES 1
char_t:     .RES 1
char_byte:  .RES 1
char_count: .RES 1
font_to:    .RES 2

number:         .RES 2
number_place:   .RES 1
number_digit:   .RES 1
number_started: .RES 1

pointer_busy:      .RES 1 ; Not 0 if it is hidden
pointer_x:         .RES 2
pointer_y:         .RES 1
pointer_end:       .RES 1 ; The row after it
pointer_byte:      .RES 1
pointer_from:      .RES 2
pointer_stack:     .RES 1
pointer_kept:      .RES 1
pointer_split:     .RES 1
pointer_page:      .RES 1
pointer_part:      .RES 1
pointer_direction: .RES 1
pointer_shift:     .RES 1 ; These are only for pointer_start
pointer_line:      .RES 1
pointer_to:        .RES 2
pointer_pixels:    .RES 3
pointer_invert:    .RES 1

window_address:  .RES 2
window_index:    .RES 1
window_col:      .RES 1 ; The loaded window, in the order of WINDOW
window_row:      .RES 1
window_w:        .RES 1
window_h:        .RES 1
window_flags:    .RES 1
window_title:    .RES 2
window_routine:  .RES 2
window_controls: .RES 2
window_focus:    .RES 1

control_index:   .RES 1
control_address: .RES 2
control_type:    .RES 1 ; The loaded control, in the order of CONTROL
control_col:     .RES 1
control_row:     .RES 1
control_w:       .RES 1
control_text:    .RES 2

focus:       .RES 1 ; Control of the top window
focus_shown: .RES 1 ; The same, or FOCUS_NONE while another window is drawn
focus_tries: .RES 1

hit_col:      .RES 1
hit_row:      .RES 1
press_inside: .RES 1
press_button: .RES 1

repair_col:   .RES 1
repair_row:   .RES 1
repair_w:     .RES 1
repair_h:     .RES 1
repair_all:   .RES 1
repair_index: .RES 1

drag_col:     .RES 1
drag_row:     .RES 1
drag_new_col: .RES 1
drag_new_row: .RES 1
drag_button:  .RES 1
limit_min:    .RES 1
limit_max:    .RES 1

string_length: .RES 1

menu_texts:     .RES 2
menu_items:     .RES 2 ; Of the open menu
menu_index:     .RES 1
menu_count:     .RES 1
menu_col:       .RES 1
menu_open:      .RES 1
menu_item:      .RES 1
menu_title_col: .RES 1
menu_title_w:   .RES 1
menu_left:      .RES 1
menu_width:     .RES 1
menu_length:    .RES 1
menu_held:      .RES 1
menu_button:    .RES 1
menu_last_col:  .RES 1
menu_last_row:  .RES 1

desktop_routine: .RES 2

picture_from: .RES 2
picture_col:  .RES 1
picture_byte: .RES 1

ask_text:   .RES 2
ask_type:   .RES 1
ask_width:  .RES 1
ask_height: .RES 1

; Texts and the window of ASK, start.asm copies them here
moved: .RES MOVED_BYTES
data_end: ; Must be before shell_files

; For each row of the screen
rows_low  = $F800
rows_page = $F900
rows_bank = $FA00

pointer_shapes    = $FB00 ; Until $FC90
pointer_under     = $FC90 ; 36 bytes
pointer_under_end = $FCB4

; The pointer is drawn here instead of the row that is split between two banks.
; The low bytes of the addresses are the same as on the screen: $FCD0 - $FD41.
pointer_split_page = $FC
