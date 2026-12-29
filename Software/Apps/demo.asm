; Demo - Shows the windows, menus and controls of Desk08
;
; An example for writing programs, the tests use it too.

.INC "../Desk08/desk08.asm"

  APP 0, APP_NO_FILES
  .DEF $00, $00, $00
  .DEF $3F, $FF, $FC
  .DEF $2C, $00, $0C
  .DEF $3F, $FF, $FC
  .DEF $20, $00, $04
  .DEF $27, $FF, $C4
  .DEF $20, $00, $04
  .DEF $27, $FC, $04
  .DEF $20, $00, $04
  .DEF $20, $00, $04
  .DEF $23, $E3, $E4
  .DEF $22, $22, $24
  .DEF $23, $E3, $E4
  .DEF $20, $00, $04
  .DEF $3F, $FF, $FC
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  .DEF $00, $00, $00
  APP_BEGIN

  TEXT menus
  INT SET_MENUS
  TEXT window_about
  INT WINDOW_OPEN
  TEXT window_test
  INT WINDOW_OPEN

loop:
  INT WAIT_EVENT
  STORE event, X
  STORE event + 1, Y
  STORE event + 2, Z
  IFEQ X, EVENT_MENU, @menu
  IFEQ X, EVENT_CONTROL, @control
  IFEQ X, EVENT_CLOSE, @close
  GOTO loop

@close: ; Only this window has a close box
  TEXT window_test
  INT WINDOW_CLOSE
  GOTO loop

@control:
  IFEQ Y, 3, @more
  IFEQ Y, 4, @ask
  GOTO loop
@more:
  LOAD X, count + 1
  ADI X, 1
  STORE count + 1, X
  IFNZ X, @redraw
  LOAD X, count
  ADI X, 1
  STORE count, X
@redraw:
  CALL draw_count
  GOTO loop
@ask:
  TEXT message
  LDI X, 1
  INT ASK
  STORE answer, X
  GOTO loop

@menu:
  IFEQ Y, 0, @system_menu
  IFEQ Z, 0, @controls
  TEXT window_about
  GOTO @open
@controls:
  TEXT window_test
@open: ; It comes to the top if it is already open
  PSH Y
  PSH Z
  INT WINDOW_CLOSE
  POP Z
  POP Y
  INT WINDOW_OPEN
  GOTO loop

@system_menu:
  IFEQ Z, 0, @about
  IFEQ Z, 1, @redraw_all
  RTS ; Back to the desktop
@about:
  TEXT message_about
  LDI X, 0
  INT ASK
  GOTO loop
@redraw_all: ; Everything under a closed window is drawn again
  TEXT window_all
  INT WINDOW_OPEN
  TEXT window_all
  INT WINDOW_CLOSE
  GOTO loop

draw_test:
  WRITE 1, 48, text_count
draw_count:
  LDI X, STYLE_NORMAL
  INT SET_STYLE
  LDI X, 10
  LDI Y, 48
  INT SET_CURSOR
  LOAD Y, count
  LOAD Z, count + 1
  INT DRAW_NUMBER
  RTS

draw_about:
  BOX 1, 4, 5, 24
  LDI X, FILL_GREY
  INT DRAW_FILL
  BOX 1, 4, 5, 24 ; The services change the box
  INT DRAW_FRAME
  WRITE 7, 6, text_about
  RTS

menus:
  .DEF "Desk08", 0, "About...", 0, "Redraw screen", 0, "-", 0, "Quit", 0, 0
  .DEF "Windows", 0, "Controls", 0, "About", 0, 0
  .DEF 0

window_about:
  WINDOW 2, 24, 26, 60, 0, title_about, draw_about, 0
window_test:
  WINDOW 12, 60, 26, 100, FLAG_CLOSE, title_test, draw_test, controls
window_all:
  WINDOW 0, 12, 40, 188, 0, title_test, 0, 0

controls:
  CONTROL CONTROL_LABEL, 1, 6, 0, text_label
  CONTROL CONTROL_CHECKBOX, 1, 20, 1, text_c1
  CONTROL CONTROL_CHECKBOX, 1, 32, 0, text_c2
  CONTROL CONTROL_BUTTON, 1, 66, 9, text_b1
  CONTROL CONTROL_BUTTON, 12, 66, 11, text_b2
  .DEF 0

title_about: .DEF "About this computer", 0
title_test: .DEF "Controls", 0
text_label:  .DEF "Everything on a C080!", 0
text_c1: .DEF "Sound", 0
text_c2: .DEF "Fast mode", 0
text_b1: .DEF "Add 1", 0
text_b2: .DEF "Ask me...", 0
text_count: .DEF "Clicks: ", 0
text_about: .DEF "Poly P08\nC080 at 1 MHz", 0
message: .DEF "Do you want to do this?", 0
message_about: .DEF "Desk08\nThe system of the Poly P08", 0

count:  .RES 2
event:  .RES 3 ; The last one, for the tests
answer: .RES 1
