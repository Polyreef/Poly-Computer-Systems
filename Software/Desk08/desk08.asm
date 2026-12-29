; Desk08 - Names and macros for the system and its apps
;
; This file does not add any bytes to the program. See Desk08.txt.

.INC "../Common08/common08.asm"

APP_START = $5200 ; Apps are loaded here
APP_END   = $A000

; An app starts with its header: "D8", the banks of high memory that it needs (0
; or 16), the type of the files that it opens (TYPE_...) or APP_NO_FILES, then
; its icon: 24x20 pixels, 3 bytes for a row, 1 = black. The first instruction is
; after it, at APP_CODE.
APP_BANKS   = 2
APP_TYPE    = 3
APP_ICON    = 4
APP_HEADER  = 64
APP_CODE    = APP_START + APP_HEADER
ICON_HEIGHT = 20
APP_NO_FILES = $FF

;---------------------------------- Services ----------------------------------

; Files, see File08.txt
DOS_EXIT      = $18 ; Back to DOS, only the system needs it
DOS_HOME      = $1A ; Selects the folder of Desk08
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

; Drawing. The position is relative to the inside of the window.
DRAW_BEGIN  = $30 ; Hides the mouse pointer until DRAW_END
DRAW_END    = $31
DRAW_FILL   = $32 ; Fills the BOX with X
DRAW_FRAME  = $33 ; Draws a black frame around the BOX
DRAW_INVERT = $34 ; Inverts the BOX
SET_CURSOR  = $35 ; The next text starts in column X, row Y
SET_STYLE   = $36 ; X = style of the text
DRAW_TEXT   = $37 ; Draws the text at Y:Z
DRAW_CHAR   = $38 ; Draws character X
DRAW_NUMBER = $39 ; Draws the number Y:Z
DRAW_PICTURE = $3A ; Draws the picture at Y:Z in the BOX, 1 bit for a pixel
DRAW_TINT   = $3B ; Black in the BOX becomes blue (X = $55) or grey ($AA), model 2

; Windows and events
WAIT_EVENT    = $40 ; Waits for something to happen, X = event
WINDOW_OPEN   = $41 ; Opens the window at Y:Z
WINDOW_CLOSE  = $42 ; Closes the window at Y:Z
WINDOW_REDRAW = $43 ; Draws the window at Y:Z again
SET_MENUS     = $44 ; Y:Z = menus of the program
ASK           = $45 ; Shows the message at Y:Z, X is 1 if the answer is OK
RUN           = $46 ; Starts the app with the name at Y:Z
INPUT         = $47 ; The same as ASK, but the user can change input_text
SET_DESKTOP   = $48 ; Y:Z = routine that draws on the desktop
WINDOW_TOP    = $49 ; Y:Z = top window, X is 0 if there is none
POLL_EVENT    = $4A ; The same as WAIT_EVENT, but X is 0 if there is nothing
SET_SETTINGS  = $4B ; X = colour, Y = pattern, Z = frames for a double click
PLAY_SOUND    = $4C ; Starts the SOUND at Y:Z on voice X, 0 - 2 (3: system)

;   $4D is the address of a value in the system, for the debugger of Studio08
KEEP_VECTOR   = $4D

;----------------------------------- Events -----------------------------------

EVENT_KEY     = 1 ; Y = key
EVENT_MENU    = 2 ; Y = menu, Z = item, both from 0
EVENT_CONTROL = 3 ; Y = number of the control in the top window, from 0
EVENT_CLICK   = 4 ; Y = column, Z = row in the top window
EVENT_CLOSE   = 5 ; The close box of the top window
EVENT_DESKTOP = 6 ; Y = column, Z = row on the screen

;----------------------------------- Drawing ----------------------------------

FILL_BLACK   = 0
FILL_BLUE    = 1 ; Black on model 1
FILL_GREY    = 2 ; Dots on model 1
FILL_WHITE   = 3
FILL_DESKTOP = 4
FILL_BAR     = 5 ; Title of a window that is not the top one

STYLE_NORMAL  = 0 ; Black on white
STYLE_INVERSE = 1 ; White on black
STYLE_TITLE   = 2 ; White on blue
STYLE_BAR     = 3 ; Black on grey, black on white on model 1

CHAR_CLOSE     = $10
CHAR_UNCHECKED = $11
CHAR_CHECKED   = $12
CHAR_UP        = $14
CHAR_DOWN      = $15
CHAR_LEFT      = $16
CHAR_RIGHT     = $17
CHAR_FILE      = $19 ; Then 1 more for each type
CHAR_BACK      = $1E
CHAR_OFFICE    = $1F ; Files with a type after the pictures

;----------------------------------- Windows ----------------------------------

WINDOW_COL      = 0 ; Column of the left side, 0 - 39
WINDOW_ROW      = 1 ; Pixel row of the top
WINDOW_WIDTH    = 2 ; In columns
WINDOW_HEIGHT   = 3 ; In pixels, with the title
WINDOW_FLAGS    = 4
WINDOW_TITLE    = 5 ; 2 bytes: address of the title
WINDOW_DRAW     = 7 ; 2 bytes: address of a drawing routine, or 0
WINDOW_CONTROLS = 9 ; 2 bytes: address of the controls, or 0
WINDOW_FOCUS    = 11 ; Control with the focus, the system changes it
WINDOW_BYTES    = 12

FLAG_CLOSE = 1 ; Has a close box

TITLE_HEIGHT = 12

CONTROL_END      = 0
CONTROL_LABEL    = 1
CONTROL_BUTTON   = 2
CONTROL_CHECKBOX = 3 ; Its width is 1 if it is checked
CONTROL_BYTES    = 6

BUTTON_HEIGHT = 13

;----------------------------------- Macros -----------------------------------

; The start of every app, the icon has to be after it, then APP_BEGIN
.MAC APP banks, type
  .ORG APP_START
  .DEF "D8", banks, type
.CAM

.MAC APP_BEGIN
  .ORG APP_CODE ; An error here means that the icon is too big
.CAM

.MAC WORD addr
  .DEF (addr) >> 8, (addr) & $FF
.CAM

; For the list of the controls. The width of a button is in columns.
.MAC CONTROL type, column, row, width, text
  .DEF type, column, row, width
  WORD text
.CAM

; For the window, use it with a label
.MAC WINDOW column, row, width, height, flags, title, draw, controls
  .DEF column, row, width, height, flags
  WORD title
  WORD draw
  WORD controls
  .DEF 0
.CAM

; Sets the area for DRAW_FILL, DRAW_FRAME and DRAW_INVERT, they change it
.MAC BOX column, row, width, height
  PUT box_col, column
  PUT box_row, row
  PUT box_w, width
  PUT box_h, height
.CAM

; Draws the text at addr
.MAC WRITE column, row, addr
  LDI X, column
  LDI Y, row
  INT SET_CURSOR
  TEXT addr
  INT DRAW_TEXT
.CAM

;---------------------------------- Settings ----------------------------------

; In the battery-backed memory, after the settings of AUTO
SETTINGS_SIGN    = SETUP + 16 ; $D8
SETTINGS_COLOUR  = SETUP + 17 ; 1 - 15
SETTINGS_PATTERN = SETUP + 18 ; 0 - 3
SETTINGS_DOUBLE  = SETUP + 19
SETTINGS_CHECK   = SETUP + 20 ; $55 + the other 5 bytes
SETTINGS_SOUND   = SETUP + 21 ; 0: high, 1: off, 2: low, 3: medium

DEFAULT_COLOUR  = 1
DEFAULT_PATTERN = 0
DEFAULT_DOUBLE  = 30

;----------------------------------- Memory -----------------------------------

; $F000 - $F1FF belongs to AUTO
file_table  = $F200
file_buffer = $F400
file_data   = $F600

FILE_NEW   = file_data     ; Address of the new name for FILE_RENAME
FILE_ENTRY = file_data + 2 ; The last entry that was found
FILE_SIZE  = file_data + 38

system_data = $F690

box_col = system_data ; The area for drawing
box_row = system_data + 1
box_w   = system_data + 2
box_h   = system_data + 3

mouse_col     = system_data + 4 ; Position of the mouse on the screen
mouse_row     = system_data + 5
mouse_buttons = system_data + 6
ticks         = system_data + 7 ; Counts the frames, ticks_high is the high byte

ticks_high   = system_data + 9

mouse_x = system_data + 10 ; Pixel, 2 bytes: turn off the interrupts to read it
click_x = system_data + 12 ; The same, where the last EVENT_CLICK was

INPUT_LENGTH = 20
input_text   = $FD42 ; The text of INPUT, then 0

document     = $FCB4 ; Name of the file that the program has to open, then 0
double_click = $FCC9 ; Frames

desktop_state = $FD58 ; The current folder: drive + 1, then its path
DESKTOP_STATE_BYTES = 168

modal = $F7F3 ; 1: only the top window can be used, 0: every window and the menus

; Only for the desktop and Files
shell_files    = $F7F0 ; 1: Files has to open the current folder
shell_page     = $F7F1 ; First app on the desktop
shell_selected = $F7F2
shell_return   = $F7F4 ; 1: the desktop starts Studio again, the next 4 are for it

; What DOS remembers, see dos08.asm. A batch file continues after Desk08.
DOS_PATH_BYTES = 57
dos_system     = $E0C1
dos_drive      = $E0C4
dos_batch      = $E0C5 ; Its drive + 1
dos_line       = $E0C6
dos_paths      = $E0C8
dos_arguments  = $E173 ; What was written after the name of the program
dos_batch_path = $E1B0 ; Its folder, then its name
dos_home       = $EFFD ; Drive and folder of Desk08

; A sound for PLAY_SOUND: pitch in Hz, wave, volume, frames of 10 ms to fade by
; 1, length in 10 ms (0 = until it is stopped), Hz added in every 10 ms
.MAC SOUND pitch, wave, volume, fade, length, slide
  WORD (pitch) * 8
  .DEF wave, volume, fade, length, (slide) & $FF, 1
.CAM
