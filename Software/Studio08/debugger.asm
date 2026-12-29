; Debugger - Runs an app step by step, a part of Studio08
;
; Builder starts it, the name of the app is in document. The file "Debug" of
; Builder contains its lines and names, see Studio08.txt.
;
; The app has all of its memory, because the debugger is not there while it is
; running, see stub.asm. Single instructions are not run by the processor: the
; debugger does what they would do with the memory of the app in the file. Only
; the services (INT) and longer runs need the real app.

.INC "studio08.asm"
.INC "stub.asm"

fs_folder = file_data + 81 ; The byte before it is its drive

KEYS_BREAK = 6 ; Control + Alt

ROWS        = 12
STATUS_ROW  = 114 ; Registers
MEMORY_ROW  = 138
TEXT_SIZE   = $0E00 ; Source that is in the memory
FRAMES      = 5     ; Sectors of the app that are in the memory
MAX_BREAKS  = 8
STEP_LIMIT  = 2     ; * 256 instructions before a routine is really started
MAX_BLOCKS  = 48    ; Of the file Debug

; State of the app
NOT_STARTED = 0
STOPPED     = 1
ENDED       = 2

place     = words + 8
top       = words + 10 ; First line in the window, all of them are from 0
cursor    = words + 12 ; The selected line
text_line = words + 14 ; First line in source_text
text_end  = words + 16 ; Address after the last letter
app_pc    = words + 18
line_start = words + 20 ; Addresses of the current line
line_stop  = words + 22
found_at  = words + 24
memory_at = words + 26
back_at   = words + 28 ; Where the app goes on after stub_back
stop_at   = words + 30 ; An address where it also has to stop
now_line  = words + 32 ; The line of app_pc
wanted    = words + 34
over_at   = words + 36 ; The same as back_at, for Step over
drawn_top = words + 38
text_last = words + 40 ; The line after the last complete one

row_widths  = bytes
frame_tags  = bytes + 16
frame_dirty = bytes + 24
frame_ages  = bytes + 32
break_high  = bytes + 40 ; Address, or 0
break_low   = bytes + 48
break_file  = bytes + 56
break_line_high = bytes + 64
break_line_low  = bytes + 72
old_bytes   = bytes + 80 ; What was there, 3 of them for each breakpoint
app_regs    = bytes + 108 ; M N O S T X Y Z

REG_M = app_regs
REG_N = app_regs + 1
REG_O = app_regs + 2
REG_S = app_regs + 3
REG_T = app_regs + 4
REG_X = app_regs + 5
REG_Y = app_regs + 6
REG_Z = app_regs + 7

info       = pick_memory ; A sector of the file Debug
INFO_FILES = 1 ; Its sectors
INFO_LINES = 2
LINES_IN_PAGE = 51

  APP 0, APP_NO_FILES
  .DEF %00000000, %00000000, %00000000
  .DEF %00000000, %00000000, %00000000
  .DEF %00001000, %00000000, %00010000
  .DEF %00000100, %01111110, %00100000
  .DEF %00000010, %11111111, %01000000
  .DEF %00000001, %11111111, %10000000
  .DEF %00000001, %11111111, %10000000
  .DEF %00000011, %11111111, %11000000
  .DEF %01111111, %11100111, %11111110
  .DEF %00000111, %11100111, %11100000
  .DEF %00000111, %11100111, %11100000
  .DEF %00000111, %11100111, %11100000
  .DEF %01111111, %11100111, %11111110
  .DEF %00000111, %11100111, %11100000
  .DEF %00000011, %11100111, %11000000
  .DEF %00000101, %11100111, %10100000
  .DEF %00001000, %11100111, %00010000
  .DEF %00010000, %00111100, %00001000
  .DEF %00000000, %00000000, %00000000
  .DEF %00000000, %00000000, %00000000
  APP_BEGIN

  CALL prepare
  IFEQ Y, 0, @ready
  LDI X, 0
  INT ASK
  GOTO leave
@ready:
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_OPEN
  CALL start_app
  GOTO stopped

loop:
  INT WAIT_EVENT
  IFEQ X, EVENT_KEY, key
  IFEQ X, EVENT_MENU, menu
  IFEQ X, EVENT_CLICK, click
  IFEQ X, EVENT_CLOSE, quit
  GOTO loop

quit:
  LOAD X, SYS_BANKS
  IFNZ X, leave
  LOAD2 IVT + KEEP_VECTOR * 2 ; Menus can use all of the memory again
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDI X, (APP_START >> 8) - 1
  STM X
  LDI O, 0
leave:
  PUT shell_return, 1
  PUT studio_job, JOB_NONE
  RTS

menu: ; Menu Y, item Z
  IFEQ Y, 1, @breaks
  IFEQ Y, 2, @view
  GET Y, run_keys, Z
  GOTO key
@breaks:
  IFEQ Z, 0, toggle_break
  GOTO clear_breaks
@view:
  IFEQ Z, 0, show_name
  IFEQ Z, 1, show_address
  GOTO show_now

run_keys: .DEF KEY_F9, KEY_F1 + 6, KEY_F1 + 7, KEY_F1 + 3, 0, KEY_F1 + 2, KEY_F1 + 4, 0, KEY_ESCAPE

key: ; Y = key
  IFEQ Y, KEY_UP, @up
  IFEQ Y, KEY_DOWN, @down
  IFEQ Y, KEY_PAGE_UP, @page_up
  IFEQ Y, KEY_PAGE_DOWN, @page_down
  IFEQ Y, KEY_F1 + 1, toggle_break
  IFEQ Y, KEY_F1 + 3, go_to_cursor
  IFEQ Y, KEY_F1 + 4, restart
  IFEQ Y, KEY_F1 + 2, show_screen
  IFEQ Y, KEY_F1 + 6, step_into
  IFEQ Y, KEY_F1 + 7, step_over
  IFEQ Y, KEY_F9, go
  IFEQ Y, KEY_ESCAPE, quit
  GOTO loop
@up:
  LDI X, 1
  GOTO @back
@page_up:
  LDI X, ROWS - 1
@back:
  LOADW cursor
  IFNZ Y, @far
  IFLESS Z, X, @first
@far:
  CALL sub2
  GOTO move_cursor
@first:
  LDI Y, 0
  LDI Z, 0
  GOTO move_cursor
@down:
  LDI X, 1
  GOTO @forward
@page_down:
  LDI X, ROWS - 1
@forward:
  LOADW cursor
  CALL add2

move_cursor: ; To line Y:Z
  STOREW cursor
  CALL show_cursor
  CALL draw_source
  GOTO loop

click: ; Row Z
  IFLT Z, FIRST_ROW, loop
  SUI Z, FIRST_ROW
  LDI X, 0
@row:
  IFLT Z, ROW_HEIGHT, @found
  SUI Z, ROW_HEIGHT
  ADI X, 1
  GOTO @row
@found:
  IFLT X, ROWS, @inside
  GOTO loop
@inside:
  LOADW top
  CALL add2
  GOTO move_cursor

;----------------------------------- Running ----------------------------------

; Every command is only possible while the app is stopped
is_stopped: ; X is not 0 if it is
  LOAD X, state
  IFEQ X, STOPPED, @end
  TEXT text_ended
  LDI X, 0
  INT ASK
  LDI X, 0
@end:
  RTS

restart:
  CALL start_app
  GOTO stopped

go:
  CALL is_stopped
  IFEQ X, 0, loop
  PUT2 stop_at, 0
go_on:
  CALL one ; There can be a breakpoint at the first one
  CALL must_stop
  IFNZ X, stopped
  CALL run_app
stopped:
  CALL show_stop
  GOTO loop

go_to_cursor:
  CALL is_stopped
  IFEQ X, 0, loop
  CALL cursor_address
  IFEQ X, 0, loop
  STOREW stop_at
  GOTO go_on

; X is not 0 if the app has ended, or there is a breakpoint, or the user has
; stopped it
must_stop:
  LOAD X, state
  IFEQ X, STOPPED, @still
  LDI X, 1
  RTS
@still:
  LOAD X, stub_reason
  IFEQ X, 0, is_break
  RTS

step_into:
  LDI X, 0
  GOTO step
step_over:
  LDI X, 1
step: ; Until the next line, X is not 0 if routines are not shown
  STORE over, X
  CALL is_stopped
  IFEQ X, 0, loop
  PUT2 stop_at, 0
  PUT steps, 0
@next:
  INC steps
  IFNZ X, @no_key
  INT POLL_EVENT ; A key stops it if it takes too long
  IFEQ X, EVENT_KEY, stopped
@no_key:
  LOADW app_pc
  CALL app_read
  SHR X
  SHR X
  SHR X
  IFEQ X, 2, @routine
@one:
  CALL one
  LOAD X, state
  IFEQ X, STOPPED, @still
  GOTO stopped
@still:
  LOAD X, stub_reason
  IFNZ X, stopped
@check: ; Is it still in the line, but not at its start?
  LOADW app_pc
  LOAD X, line_start
  EOR X, Y
  IFNZ X, @not_start
  LOAD X, line_start + 1
  EOR X, Z
  IFEQ X, 0, stopped
@not_start:
  IFLESS2 line_start, @left
  IFLESS2 line_stop, @next
@left: ; Something without a source is not interesting
  LOADW app_pc
  CALL find_line
  IFEQ X, 0, @next
  GOTO stopped

@routine:
  LOAD X, over
  IFEQ X, 0, @one
  LOADW app_pc
  LDI X, 1
  CALL add2
  STOREW over_at
  CALL one
  COPY over_t, REG_T ; The place of the return address
  PUT inside, 0
  PUT inside + 1, STEP_LIMIT
@inside: ; Short ones are faster without starting the app
  CALL one
  CALL must_stop
  IFNZ X, stopped
  CALL is_back
  IFNZ X, @check
  INC inside
  IFNZ X, @inside
  DEC inside + 1
  IFNZ X, @inside
  COPY back_t, over_t
  COPY2 back_at, over_at
  CALL run_back
  CALL must_stop
  IFNZ X, stopped
  CALL is_back
  IFNZ X, @check
  GOTO stopped

is_back: ; X is not 0 if the routine has returned
  LOADW app_pc
  LOAD X, over_at
  EOR Y, X
  LOAD X, over_at + 1
  EOR Z, X
  IOR Y, Z
  LOAD X, over_t
  ADI X, 2
  LOAD Z, REG_T
  EOR X, Z
  IOR Y, X
  LDI X, 1
  IFEQ Y, 0, @end
  LDI X, 0
@end:
  RTS

; One instruction. A service needs the app itself, it returns to stub_back.
one:
  PUT stub_reason, 0
  CALL simulate
  IFNZ X, @service
  RTS
@service:
  LOADW app_pc
  LDI X, 2
  CALL add2
  STOREW back_at
  LDR X, Y
  CALL app_push
  LOAD X, back_at + 1
  CALL app_push
  COPY back_t, REG_T
  LDI Y, IVT >> 8
  LOAD Z, operand
  SHL Z
  CALL app_read
  STORE app_pc, X
  ADI Z, 1
  CALL app_read
  STORE app_pc + 1, X

; Runs it until it returns to back_at, that address is at back_t in the stack
run_back:
  LOAD Y, REG_S
  LOAD Z, back_t
  LDI X, stub_back & $FF
  CALL app_write
  ADI Z, 1
  LDI X, stub_back >> 8
  CALL app_write
  CALL run_app
  LOAD Y, REG_S ; Another stop: the real address has to be there again
  LOAD Z, back_t
  CALL app_read
  IFEQ X, stub_back & $FF, @maybe
  RTS
@maybe:
  ADI Z, 1
  CALL app_read
  IFEQ X, stub_back >> 8, @restore
  RTS
@restore:
  LOAD X, back_at
  CALL app_write
  SUI Z, 1
  LOAD X, back_at + 1
  GOTO app_write

; Starts it from the beginning, it stops at its first instruction
start_app:
  LDI X, NOT_STARTED
  STORE state, X
  PUT really_ran, 1
  PUT2 stop_at, 0
  CALL copy_app
  IFNZ X, @problem
  CALL forget_frames
  LDI Z, 0
@hook: ; Only the app gets these
  GET Y, hooks, Z
  LDI M, IVT >> 8
  LDR N, Y
  LDM X
  SET own_vectors, Z, X
  LDI O, 1
  ADI Z, 1
  LDI M, IVT >> 8
  LDR N, Y
  LDM X
  LDI O, 0
  SET own_vectors, Z, X
  ADI Z, 1
  GET X, hooks, Z
  LDI M, IVT >> 8
  LDR N, Y
  STM X
  ADI Z, 1
  GET X, hooks, Z
  LDI M, IVT >> 8
  LDR N, Y
  LDI O, 1
  STM X
  LDI O, 0
  ADI Z, 1
  IFLT Z, 12, @hook
  LDI X, 0
  CALL STUB
  LDI Z, 0
@unhook:
  GET Y, hooks, Z
  GET X, own_vectors, Z
  LDI M, IVT >> 8
  LDR N, Y
  STM X
  ADI Z, 1
  GET X, own_vectors, Z
  LDI M, IVT >> 8
  LDR N, Y
  LDI O, 1
  STM X
  LDI O, 0
  ADI Z, 3
  IFLT Z, 12, @unhook
  PUT stub_skip, (own_data - APP_START) / $800
  CALL take_state
  LDI Y, APP_CODE >> 8 ; The first instruction was not there yet
  LDI Z, APP_CODE & $FF
  LOAD X, first_bytes
  CALL app_write
  ADI Z, 1
  LOAD X, first_bytes + 1
  CALL app_write
  LDI Y, $FF ; Its last RTS goes to the stub
  LDI Z, $FE
  LDI X, stub_ended & $FF
  CALL app_write
  ADI Z, 1
  LDI X, stub_ended >> 8
  CALL app_write
  CALL document_folder ; Its folder is that of the project
  LDI Y, fs_folder >> 8
  LDI Z, (fs_folder & $FF) - 1 ; The first byte is the drive
@folder:
  LDR M, Y
  LDR N, Z
  LDM X
  CALL app_write
  ADI Z, 1
  IFLT Z, (fs_folder & $FF) + 2, @folder
  RTS
@problem:
  TEXT text_no_copy
  IFLT X, $FF, @ask
  TEXT text_no_banks
@ask:
  LDI X, 0
  INT ASK
  RTS

; Runs it until a breakpoint or stop_at
run_app:
  PUT really_ran, 1
@again:
  LDI X, 0
@break:
  STORE index, X
  CALL break_place
  IFEQ Y, 0, @next
  CALL is_covered
  IFEQ X, 0, @put ; It would stop at once
  LDI X, 0
  GOTO @count
@put:
  LDI X, 0
@byte:
  STORE length, X
  CALL old_place
  CALL app_read
  PSH Y
  LOAD Y, old_index
  SET old_bytes, Y, X
  POP Y
  LDI X, BREAK
  CALL app_write
  LDI X, 1
  CALL add2
  INC length
  IFLT X, 2, @byte
  IFEQ X, 3, @count
  CALL old_first ; The next instruction can be there if this has only 1 byte
  IFLT X, $80, @third
  LDI X, 2
  GOTO @count
@third:
  LDI X, 2
  GOTO @byte
@count:
  LOAD Y, index
  SET break_bytes, Y, X
@next:
  LOAD X, index
  ADI X, 1
  IFLT X, MAX_BREAKS + 1, @break

  CALL give_state
  CALL write_frames
  LDI X, 1
  CALL STUB
  CALL forget_frames
  CALL take_state
  LDI X, MAX_BREAKS ; The other way, two of them can be at the same place
@remove:
  STORE index, X
  CALL break_place
  IFEQ Y, 0, @removed
  LDI X, 0
@old:
  STORE length, X
  LOAD X, index
  GET X, break_bytes, X
  PSH Y
  LOAD Y, length
  SUB X, Y
  POP Y
  IFEQ X, 0, @removed
  CALL app_read
  LDI N, BREAK
  EOR X, N
  IFNZ X, @changed ; The app has written something else there
  CALL old_place
  LOAD X, old_index
  GET X, old_bytes, X
  CALL app_write
@changed:
  LDI X, 1
  CALL add2
  LOAD X, length
  ADI X, 1
  GOTO @old
@removed:
  LOAD X, index
  SUI X, 1
  IFLT X, MAX_BREAKS + 1, @remove

  CALL must_stop
  IFNZ X, @end
  LOAD X, returned
  IFNZ X, @end
  ; It went to the second or third byte of a breakpoint
@covered:
  CALL simulate
  IFNZ X, @again
  CALL covered_by_any
  IFNZ X, @covered
  CALL must_stop
  IFEQ X, 0, @again
@end:
  RTS

; old_index = place of byte length of breakpoint index in old_bytes
old_place:
  LOAD X, index
  PSH X
  SHL X
  STORE old_index, X
  POP X
  PSH Y
  LOAD Y, old_index
  ADD X, Y
  LOAD Y, length
  ADD X, Y
  STORE old_index, X
  POP Y
  RTS

old_first: ; X = the first byte
  LOAD X, old_index
  SUI X, 1
  GET X, old_bytes, X
  RTS

covered_by_any: ; X is not 0 if app_pc is in one of the breakpoints
  LDI X, 0
@next:
  STORE index, X
  CALL break_place
  IFEQ Y, 0, @no
  CALL is_covered
  IFNZ X, @end
@no:
  LOAD X, index
  ADI X, 1
  IFLT X, MAX_BREAKS + 1, @next
  LDI X, 0
@end:
  RTS

is_covered: ; The same for the one at Y:Z
  PSH Y
  PSH Z
  STOREW place
  LOADW app_pc
  LOAD X, place + 1
  CALL sub2
  LOAD X, place
  SUB Y, X
  LDI X, 0
  IFNZ Y, @end
  IFLT Z, 3, @yes
  GOTO @end
@yes:
  LDI X, 1
@end:
  POP Z
  POP Y
  RTS

; Y:Z = address of breakpoint X, Y is 0 if there is none
break_place:
  IFEQ X, MAX_BREAKS, @stop
  GET Y, break_high, X
  GET Z, break_low, X
  RTS
@stop:
  LOADW stop_at
  RTS

is_break: ; X is not 0 if there is a breakpoint at app_pc
  LDI X, 0
@next:
  STORE index, X
  CALL break_place
  LOAD X, app_pc
  EOR X, Y
  IFNZ X, @other
  LOAD X, app_pc + 1
  EOR X, Z
  IFEQ X, 0, @yes
@other:
  LOAD X, index
  ADI X, 1
  IFLT X, MAX_BREAKS + 1, @next
  LDI X, 0
  RTS
@yes:
  LDI X, 1
  RTS

; The registers are on the stack of the app after it stops, see stub_trap
take_state:
  LOAD X, app_s
  STORE REG_S, X
  LOAD X, app_t
  STORE REG_T, X
  CALL app_pop
  STORE REG_Z, X
  CALL app_pop
  STORE REG_Y, X
  CALL app_pop
  STORE REG_X, X
  CALL app_pop
  STORE REG_O, X
  CALL app_pop
  STORE REG_N, X
  CALL app_pop
  STORE REG_M, X
  CALL app_pop
  PSH X
  CALL app_pop
  LDR Y, X
  POP Z
  PUT state, STOPPED
  PUT returned, 0
  IFEQ Y, STUB >> 8, @stub
@breakpoint: ; Back to the INT that has stopped it
  LDI X, 2
  CALL sub2
  STOREW app_pc
  RTS
@stub:
  IFEQ Z, (stub_ended & $FF) + 2, @ended
  IFEQ Z, (stub_back & $FF) + 2, @back
  LOADW back_at ; The keys, while the debugger waited for the service
  GOTO @breakpoint
@back:
  COPY2 app_pc, back_at
  PUT returned, 1
  RTS
@ended:
  PUT state, ENDED
  RTS

give_state:
  LOAD X, app_pc
  CALL app_push
  LOAD X, app_pc + 1
  CALL app_push
  LOAD X, REG_M
  CALL app_push
  LOAD X, REG_N
  CALL app_push
  LOAD X, REG_O
  CALL app_push
  LOAD X, REG_X
  CALL app_push
  LOAD X, REG_Y
  CALL app_push
  LOAD X, REG_Z
  CALL app_push
  COPY app_s, REG_S
  COPY app_t, REG_T
  RTS

app_push: ; X
  PSH X
  LOAD Z, REG_T
  SUI Z, 1
  STORE REG_T, Z
  LOAD Y, REG_S
  POP X
  GOTO app_write

app_pop: ; -> X
  LOAD Y, REG_S
  LOAD Z, REG_T
  CALL app_read
  ADI Z, 1
  STORE REG_T, Z
  RTS

;-------------------------------- Instructions --------------------------------

; Does what the instruction at app_pc would do. X is not 0 if it is a service.
simulate:
  LOADW app_pc
  CALL app_read
  STORE opcode, X
  LDI X, 1
  CALL add2
  LOAD X, opcode
  IFLT X, $80, @short
  PSH X
  CALL app_read
  STORE operand, X
  LDI X, 1
  CALL add2
  POP X
@short:
  SHR X
  SHR X
  SHR X
  IFEQ X, 16, @service
  STOREW app_pc
  SHL X
  GET Y, routines, X
  ADI X, 1
  GET Z, routines, X
  PSH Y
  PSH Z
  LOAD Z, opcode ; Z = register, Y = second register, X = operand
  LDI X, 7
  AND Z, X
  LOAD Y, operand
  AND Y, X
  STORE register, Z
  POP N
  POP M
  JSR
  LDI X, 0
  RTS
@service:
  LDI X, 1
  RTS

routines:
  WORD do_nothing
  WORD do_jump
  WORD do_routine
  WORD do_return
  WORD do_return
  WORD do_not
  WORD do_shl
  WORD do_shr
  WORD do_sir
  WORD do_gir
  WORD do_nothing
  WORD do_gtr
  WORD do_stm
  WORD do_ldm
  WORD do_psh
  WORD do_pop
  WORD do_nothing
  WORD do_adi
  WORD do_sui
  WORD do_jei
  WORD do_jli
  WORD do_ldi
  WORD do_ldr
  WORD do_lsr
  WORD do_add
  WORD do_sub
  WORD do_and
  WORD do_ior
  WORD do_eor
  WORD do_jer
  WORD do_jlr
  WORD do_nothing

do_nothing:
  RTS

pointed: ; Y:Z = M:N + O of the app
  LOAD Y, REG_M
  LOAD Z, REG_N
  LOAD X, REG_O
  GOTO add2

do_routine:
  LOAD X, app_pc
  CALL app_push
  LOAD X, app_pc + 1
  CALL app_push
do_jump:
  CALL pointed
  STOREW app_pc
  RTS

do_return:
  CALL app_pop
  STORE app_pc + 1, X
  CALL app_pop
  STORE app_pc, X
  RTS

do_not:
  GET X, app_regs, Z
  NOT X
  GOTO set_register
do_shl:
  GET X, app_regs, Z
  SHL X
  GOTO set_register
do_shr:
  GET X, app_regs, Z
  SHR X
set_register: ; The first one = X
  LOAD Z, register
  SET app_regs, Z, X
  RTS

do_sir:
  GET X, app_regs, Z
  STORE app_irq, X
  RTS
do_gir:
  LOAD X, app_irq
  GOTO set_register
do_gtr:
  LDI X, IVT >> 8
  GOTO set_register

do_stm:
  CALL pointed
  LOAD X, register
  GET X, app_regs, X
  GOTO app_write
do_ldm:
  CALL pointed
  CALL app_read
  GOTO set_register
do_psh:
  GET X, app_regs, Z
  GOTO app_push
do_pop:
  CALL app_pop
  GOTO set_register

do_adi:
  GET X, app_regs, Z
  LOAD Y, operand
  ADD X, Y
  GOTO set_register
do_sui:
  GET X, app_regs, Z
  LOAD Y, operand
  SUB X, Y
  GOTO set_register
do_ldi:
  LOAD X, operand
  GOTO set_register
do_ldr:
  GET X, app_regs, Y
  GOTO set_register
do_lsr:
  GET X, app_regs, Z
  PSH X
  GET X, app_regs, Y
  STORE operand, X
  POP X
  SET app_regs, Y, X
  LOAD X, operand
  GOTO set_register

do_jei:
  GET X, app_regs, Z
  LOAD Y, operand
  IFSAME X, Y, do_jump
  RTS
do_jli:
  GET X, app_regs, Z
  LOAD Y, operand
  IFLESS X, Y, do_jump
  RTS
do_jer:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  IFSAME X, Y, do_jump
  RTS
do_jlr:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  IFLESS X, Y, do_jump
  RTS

do_add:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  ADD X, Y
  GOTO set_register
do_sub:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  SUB X, Y
  GOTO set_register
do_and:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  AND X, Y
  GOTO set_register
do_ior:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  IOR X, Y
  GOTO set_register
do_eor:
  GET X, app_regs, Z
  GET Y, app_regs, Y
  EOR X, Y
  GOTO set_register

;------------------------------ Memory of the app -----------------------------

; The app area, the screen, the data of the system and the stack are in the file,
; the rest is the real memory. X = byte at Y:Z, which does not change.
app_read:
  CALL app_place
  LDM X
  RTS

app_write: ; X at Y:Z
  CALL app_place
  STM X
  PSH X
  LOAD X, in_file
  IFEQ X, 0, @end
  LOAD X, frame
  PSH Y
  LDI Y, 1
  SET frame_dirty, X, Y
  POP Y
@end:
  POP X
  RTS

app_place: ; -> M:N
  PSH X
  PUT in_file, 1
  LDR X, Y ; X = number of the sector in the file * 2
  IFLT Y, APP_START >> 8, @real
  SUI X, (APP_START >> 8) - BLOCK_APP * 8
  IFLT Y, APP_END >> 8, @sector
  LDR X, Y
  IFLT Y, VIDEO >> 8, @real
  IFLT Y, (VIDEO >> 8) + 16, @screen
  SUI X, $F2 - BLOCK_SYSTEM * 8
  IFLT Y, $F2, @real
@sector:
  SHR X
  PSH Y
  LOAD Y, frame ; Usually the same as the last time
  GET Y, frame_tags, Y
  IFSAME X, Y, @ready
  PSH Z
  CALL find_frame
  POP Z
@ready:
  POP Y
  LDI X, 1
  AND X, Y
  PSH Y
  LOAD Y, frame
  SHL Y
  ADD X, Y
  POP Y
  ADI X, frames >> 8
  LDR M, X
  LDR N, Z
  POP X
  RTS
@screen: ; The bank is $1000 bytes
  SUI X, VIDEO >> 8
  PSH Y
  LOAD Y, app_screen
  SHL Y
  SHL Y
  SHL Y
  SHL Y
  ADD X, Y
  POP Y
  GOTO @sector

@real:
  PUT in_file, 0
  COPY SYS_BANK, app_bank
  POP X
  IFEQ Y, SYS_BANK >> 8, @system
  IFEQ Y, GPU_BANK >> 8, @graphics
  IFEQ Y, IO_DRIVE >> 8, @io
@there:
  LDR M, Y
  LDR N, Z
  RTS
@system: ; These belong to the debugger now
  IFEQ Z, SYS_BANK & $FF, @bank
  GOTO @there
@bank:
  POINT app_bank
  RTS
@graphics:
  IFEQ Z, GPU_BANK & $FF, @video
  GOTO @there
@video:
  POINT app_screen
  RTS
@io:
  IFLT Z, 5, @transfer
  GOTO @there
@transfer:
  PSH X
  LDI X, app_io & $FF
  ADD X, Z
  LDI M, app_io >> 8
  LDR N, X
  POP X
  RTS

; frame = the place of sector X of the app
find_frame:
  PSH Y
  STORE sector, X
  LDI Z, 0
@search:
  GET Y, frame_tags, Z
  IFSAME X, Y, @found
  ADI Z, 1
  IFLT Z, FRAMES, @search
  LDI Z, 0 ; The oldest one is replaced
  LDI X, 255
  STORE oldest, X
@age:
  GET X, frame_ages, Z
  LOAD Y, oldest
  IFLESS X, Y, @older
  GOTO @next
@older:
  STORE oldest, X
  STORE frame, Z
@next:
  ADI Z, 1
  IFLT Z, FRAMES, @age
  LOAD Z, frame
  CALL write_frame
  LOAD Z, frame
  LOAD X, sector
  SET frame_tags, Z, X
  CALL frame_io
  INT READ_SECTOR
  LOAD Z, frame
@found:
  STORE frame, Z
  INC clock
  IFNZ X, @age_ready
  LDR Y, X
@forget:
  SET frame_ages, Y, X
  ADI Y, 1
  IFLT Y, FRAMES, @forget
  LDI X, 1
  STORE clock, X
@age_ready:
  SET frame_ages, Z, X
  POP Y
  RTS

write_frame: ; Frame Z, if it has changed
  GET X, frame_dirty, Z
  IFEQ X, 0, @end
  LDI X, 0
  SET frame_dirty, Z, X
  CALL frame_io
  INT WRITE_SECTOR
@end:
  RTS

frame_io: ; Prepares the transfer of frame Z
  LDR X, Z
  SHL X
  ADI X, frames >> 8
  STORE IO_ADDR_H, X
  PUT IO_ADDR_L, 0
  COPY IO_DRIVE, stub_drive
  GET X, frame_tags, Z
  LDR Y, X
  SHR X
  SHR X
  SHL X
  LDI Z, 3
  AND Y, Z
  GET Z, stub_sectors, X
  STORE IO_SECTOR_H, Z
  ADI X, 1
  GET Z, stub_sectors, X
  ADD Z, Y
  STORE IO_SECTOR_L, Z
  RTS

write_frames:
  LDI Z, 0
@next:
  STORE frame, Z
  CALL write_frame
  LOAD Z, frame
  ADI Z, 1
  IFLT Z, FRAMES, @next
  PUT frame, 0
  RTS

forget_frames:
  LDI Z, 0
@next:
  LDI X, $FF
  SET frame_tags, Z, X
  LDI X, 0
  SET frame_dirty, Z, X
  SET frame_ages, Z, X
  ADI Z, 1
  IFLT Z, FRAMES, @next
  STORE frame, X
  STORE clock, X
  RTS

;----------------------------------- Breaks -----------------------------------

toggle_break: ; At the cursor, or the first instruction after it
  CALL cursor_address
  IFEQ X, 0, loop
  COPY2 cursor, place
  LDI X, 0
@find:
  STORE index, X
  GET Y, break_high, X
  LOAD Z, found_at
  EOR Y, Z
  GET Z, break_low, X
  LOAD X, found_at + 1
  EOR Z, X
  IOR Y, Z
  IFEQ Y, 0, @remove
  LOAD X, index
  ADI X, 1
  IFLT X, MAX_BREAKS, @find
  LDI X, 0
@free:
  GET Y, break_high, X
  IFEQ Y, 0, @here
  ADI X, 1
  IFLT X, MAX_BREAKS, @free
  TEXT text_breaks
  LDI X, 0
  INT ASK
  GOTO loop
@here:
  LOADW found_at
  SET break_high, X, Y
  SET break_low, X, Z
  LOAD Y, view_file
  SET break_file, X, Y
  LOADW cursor
  SET break_line_high, X, Y
  SET break_line_low, X, Z
  GOTO @show
@remove:
  LOAD X, index
  LDI Y, 0
  SET break_high, X, Y
@show:
  CALL show_cursor
  CALL draw_source
  GOTO loop

clear_breaks:
  CALL no_breaks
  PUT draw_all, 1
  CALL draw_source
  GOTO loop

no_breaks:
  LDI X, 0
  LDI Y, 0
@next:
  SET break_high, X, Y
  ADI X, 1
  IFLT X, MAX_BREAKS, @next
  RTS

;------------------------------------ Lines -----------------------------------

; Reads sector X of the file Debug to info
read_info:
  LOAD Y, info_now
  IFSAME X, Y, @end
  STORE info_now, X
  LDR Y, X
  SHR X
  LDI Z, $FE
  AND X, Z
  LDI Z, 3
  AND Y, Z
  GET Z, info_sectors, X
  STORE IO_SECTOR_H, Z
  ADI X, 1
  GET Z, info_sectors, X
  ADD Z, Y
  STORE IO_SECTOR_L, Z
  COPY IO_DRIVE, stub_drive
  PUT IO_ADDR_H, info >> 8
  PUT IO_ADDR_L, 0
  INT READ_SECTOR
@end:
  RTS

; Goes through the lines: X = page, Z = 0 at the start. next_record goes to the
; next one, X is 0 at the end. Y:Z = place of the record: address, line, file.
first_record:
  PUT record_page, 0
  PUT record_low, 0
this_record:
  LOAD X, record_page
  LOAD Y, line_pages
  IFLESS X, Y, @read
@none:
  LDI X, 0
  RTS
@read:
  SHR X
  ADI X, INFO_LINES
  CALL read_info
  LOAD X, record_page
  LDI Y, 1
  AND Y, X
  ADI Y, info >> 8
  LOAD Z, record_low
  LDR M, Y
  LDR N, Z
  LDM X ; An address is never 0
  RTS
next_record:
  LOAD X, record_low
  ADI X, 5
  STORE record_low, X
  IFLT X, LINES_IN_PAGE * 5, this_record
  PUT record_low, 0
  INC record_page
  GOTO this_record

; Finds the line of the address Y:Z: now_file, now_line, line_start and
; line_stop. X is 0 if it does not belong to a line.
find_line:
  STOREW wanted
  LDI X, 0
  STORE has_line, X
  PUT2 line_stop, APP_END
  CALL first_page ; The last page that starts before it
@next:
  CALL this_record
  IFEQ X, 0, @end
  STORE2 record
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDM Z
  LDI O, 0
  LDR Y, X
  STOREW place
  LOADW wanted
  IFLESS2 place, @after
  PUT has_line, 1
  COPY2 line_start, place
  LOAD2 record
  LDR M, Y
  LDR N, Z
  LDI O, 2
  LDM Y
  LDI O, 3
  LDM Z
  LDI O, 4
  LDM X
  LDI O, 0
  STORE now_file, X
  LDI X, 1
  CALL sub2
  STOREW now_line
  LOAD X, record_low
  ADI X, 5
  STORE record_low, X
  IFLT X, LINES_IN_PAGE * 5, @next
  PUT record_low, 0
  INC record_page
  GOTO @next
@after:
  COPY2 line_stop, place
@end:
  LOADW wanted ; The services are not in the app
  LOAD X, has_line
  IFLT Y, APP_START >> 8, @no
  IFLT Y, APP_END >> 8, @yes
@no:
  LDI X, 0
@yes:
  RTS

first_page:
  PUT record_low, 0
  LDI X, 0
@next:
  STORE record_page, X
  ADI X, 1
  LOAD Y, line_pages
  IFLESS X, Y, @maybe
  RTS
@maybe: ; Does the next one start before it?
  SHL X
  GET Y, page_starts, X
  ADI X, 1
  GET Z, page_starts, X
  STOREW place
  LOADW wanted
  IFLESS2 place, @end
  LOAD X, record_page
  ADI X, 1
  GOTO @next
@end:
  RTS

; Y:Z = address of the line with the cursor, or of the next one that has one. X
; is 0 if there is none.
cursor_address:
  PUT has_line, 0
  CALL first_record
@next:
  IFEQ X, 0, @end
  STORE2 record
  LDR M, Y
  LDR N, Z
  LDI O, 4
  LDM X
  LDI O, 2
  LDM Y
  LDI O, 3
  LDM Z
  LDI O, 0
  LOAD M, view_file
  EOR X, M
  IFNZ X, @other
  LDI X, 1
  CALL sub2
  IFLESS2 cursor, @other
  LOAD X, has_line ; Is it closer than the last one?
  IFEQ X, 0, @take
  IFLESS2 place, @take
  GOTO @other
@take:
  STOREW place
  PUT has_line, 1
  LOAD2 record
  LDR M, Y
  LDR N, Z
  LDM Y
  LDI O, 1
  LDM Z
  LDI O, 0
  STOREW found_at
@other:
  CALL next_record
  GOTO @next
@end:
  LOADW found_at
  LOAD X, has_line
  RTS

;------------------------------------ Source ----------------------------------

; Shows where the app has stopped
show_stop:
  PUT known, 0
  LOAD X, state
  IFEQ X, STOPPED, @find
  GOTO @draw
@find:
  LOADW app_pc
  CALL find_line
  STORE known, X
  IFEQ X, 0, @draw
  LOAD X, now_file
  LOAD Y, view_file
  IFSAME X, Y, @same_file
  STORE view_file, X
  PUT text_end, 0
@same_file:
  COPY2 cursor, now_line
  CALL show_cursor
@draw:
  LOAD X, really_ran
  IFEQ X, 0, @only_changes
  PUT really_ran, 0
  CALL refresh ; This draws everything
  GOTO @message
@only_changes:
  INT DRAW_BEGIN
  CALL draw_source
  CALL draw_registers
  CALL draw_memory
  INT DRAW_END
@message:
  LOAD X, state
  IFEQ X, ENDED, @ended
  RTS
@ended:
  TEXT text_ended
  LDI X, 0
  INT ASK
  RTS

show_now:
  CALL show_stop
  GOTO loop

; Loads what is needed, and moves the window
show_cursor:
  LOADW cursor
  IFLESS2 top, @move
  LOAD X, top + 1
  CALL sub2
  LOAD X, top
  SUB Y, X
  IFNZ Y, @move
  IFLT Z, ROWS, @load
@move:
  LOADW cursor
  LDI X, ROWS / 2
  IFNZ Y, @far
  IFLESS Z, X, @first
@far:
  CALL sub2
  GOTO @set
@first:
  LDI Z, 0
@set:
  STOREW top
@load:
  LOAD X, text_end
  IFEQ X, 0, load_text
  LOADW top
  IFLESS2 text_line, load_text
  LOADW top ; Is the last line there?
  LDI X, ROWS
  CALL add2
  IFLESS2 text_last, @end
  LOAD X, text_whole
  IFEQ X, 0, load_text
@end:
  RTS

; Loads the text from some lines before top
load_text:
  PUT draw_all, 1
  PUT2 text_end, source_text
  LOADW top
  IFNZ Y, @far
  IFLT Z, 24, @start
@far:
  LDI X, 24
  CALL sub2
  GOTO @wanted
@start:
  LDI Y, 0
  LDI Z, 0
@wanted:
  STOREW text_line
  STOREW text_last
  STOREW wanted
  PUT text_whole, 1
  CALL open_view
  IFNZ X, @end
  LOAD2 FILE_SIZE + 1
  STOREW place
@sector:
  LOADW place
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  LOADW place ; count = 512 or what is left
  IFLT Y, 2, @last
  SUI Y, 2
  STOREW place
  LDI Y, 2
  LDI Z, 0
  GOTO @count
@last:
  PUT2 place, 0
@count:
  STORE count, Y
  STORE count + 1, Z
  PUT @from + 1, line_bits >> 8
  LDI Z, 0
@next:
  LOAD X, @from + 1
  SUI X, line_bits >> 8
  LOAD Y, count
  IFLESS X, Y, @from
  LOAD Y, count + 1
  IFLESS Z, Y, @from
  GOTO @sector
@from:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  LOAD Y, wanted
  IFNZ Y, @skip
  LOAD Y, wanted + 1
  IFNZ Y, @skip
  LOAD Y, text_end
  IFEQ Y, (source_text + TEXT_SIZE) >> 8, @full
  PSH Z
  LOAD Z, text_end + 1
  LDR M, Y
  LDR N, Z
  STM X
  POP Z
  PSH X
  INC2 text_end
  POP X
  IFEQ X, '\n', @line
@step:
  ADI Z, 1
  IFNZ Z, @check
  INC @from + 1
@check:
  IFEQ Z, 0, @next
  LOAD X, count
  IFEQ X, 2, @from
  GOTO @next
@line:
  INC2 text_last
  GOTO @step
@skip:
  IFEQ X, '\n', @skipped
  GOTO @step
@skipped:
  DEC2 wanted
  GOTO @step
@full:
  PUT text_whole, 0
@end:
  RTS

open_view: ; Opens the file view_file, X = FILE_...
  LDI X, INFO_FILES
  CALL read_info
  LOAD X, view_file
  LDI Y, info >> 8
  IFLT X, 8, @first_half
  ADI Y, 1
@first_half:
  LDR Z, X
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  SHL Z
  STORE2 name_at
  LDR M, Y
  LDR N, Z
  LDI O, 21 ; It belongs to Desk08
  LDM X
  LDI O, 0
  IFNZ X, @library
  CALL document_folder
  GOTO @open
@library:
  CALL studio_folder
  TEXT name_library
  INT FOLDER_OPEN
@open:
  IFNZ X, @end
  LOAD2 name_at
  INT FILE_OPEN
@end:
  RTS

studio_folder:
  INT DOS_HOME
  TEXT name_studio
  INT FOLDER_OPEN
  RTS

;----------------------------------- Drawing ----------------------------------

draw: ; The system draws the window
  LDI X, 0
  LDI Y, 0
@row:
  SET row_widths, X, Y
  ADI X, 1
  IFLT X, ROWS, @row
  LDI X, 1
  STORE draw_all, X
  LOAD X, text_end
  IFEQ X, 0, @end ; It has not started
  CALL draw_source
  CALL draw_registers
  CALL draw_memory
@end:
  RTS

draw_source: ; Only the rows that have changed if draw_all is 0
  LDI X, 0
  STORE left, X
  STORE with_cursor, X
  STORE row, X
  LOADW drawn_top
  LOAD X, top
  EOR Y, X
  LOAD X, top + 1
  EOR Z, X
  IOR Y, Z
  LOAD X, draw_all
  IOR X, Y
  STORE draw_all, X
  COPY2 drawn_top, top
  LOAD X, cursor + 1 ; The rows of the cursor and of the next line
  LOAD Y, top + 1
  SUB X, Y
  STORE changed_rows + 2, X
  LOAD X, now_line + 1
  SUB X, Y
  STORE changed_rows + 3, X
  LOADW top ; The first line in source_text
  LOAD X, text_line + 1
  CALL sub2
  LOAD X, text_line
  SUB Y, X
  STOREW wanted
  TEXT source_text
@skip:
  STORE2 text_at
  LOAD X, wanted
  LOAD Y, wanted + 1
  IOR X, Y
  IFEQ X, 0, @row
  DEC2 wanted
  LOAD2 text_at
  CALL take_line
  GOTO @skip
@row:
  LOAD2 text_at
  CALL take_line
  STORE2 text_at
  LOAD X, draw_all
  IFNZ X, @draw
  LDI X, 0
@changed:
  GET Y, changed_rows, X
  LOAD Z, row
  IFSAME Y, Z, @draw
  ADI X, 1
  IFLT X, 4, @changed
  GOTO @next
@draw:
  LDI X, fetched >> 8
  CALL draw_line
  CALL draw_mark
@next:
  INC row
  IFLT X, ROWS, @row
  COPY changed_rows, changed_rows + 2
  COPY changed_rows + 1, changed_rows + 3
  PUT draw_all, 0
  RTS

; The line at Y:Z -> fetched, Y:Z = the next one
take_line:
  LDI X, 0
@next:
  STORE shown_length, X
  LOAD X, text_end
  EOR X, Y
  IFNZ X, @letter
  LOAD X, text_end + 1
  EOR X, Z
  IFEQ X, 0, @end
@letter:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFEQ X, '\n', @end
  PSH Y
  LOAD Y, shown_length
  IFLT X, ' ', @no_letter
  SET fetched, Y, X
  ADI Y, 1
@no_letter:
  LDR X, Y
  POP Y
  IFLT X, 240, @next
@end:
  RTS

is_marked: ; The line of the cursor is inverted
  LOADW top
  LOAD X, row
  CALL add2
  LOAD X, cursor
  EOR Y, X
  LOAD X, cursor + 1
  EOR Z, X
  IOR Y, Z
  LDI X, 1
  IFEQ Y, 0, @end
  LDI X, 0
@end:
  RTS

draw_mark: ; > before the next line, * before a breakpoint
  LOADW top
  LOAD X, row
  CALL add2
  STOREW place
  LDI X, ' '
  STORE mark, X
  LDI X, 0
@break:
  STORE index, X
  GET Y, break_high, X
  IFEQ Y, 0, @no_break
  GET Y, break_file, X
  LOAD Z, view_file
  EOR Y, Z
  IFNZ Y, @no_break
  GET Y, break_line_high, X
  LOAD Z, place
  EOR Y, Z
  IFNZ Y, @no_break
  GET Y, break_line_low, X
  LOAD Z, place + 1
  EOR Y, Z
  IFNZ Y, @no_break
  PUT mark, '*'
@no_break:
  LOAD X, index
  ADI X, 1
  IFLT X, MAX_BREAKS, @break
  LOAD X, known
  IFEQ X, 0, @draw
  LOAD X, now_file
  LOAD Y, view_file
  EOR X, Y
  IFNZ X, @draw
  LOADW now_line
  LOAD X, place
  EOR Y, X
  LOAD X, place + 1
  EOR Z, X
  IOR Y, Z
  IFNZ Y, @draw
  PUT mark, CHAR_RIGHT
@draw:
  LOAD X, row
  LDR Y, X
  SHL Y
  SHL Y
  SHL Y
  ADD Y, X
  ADI Y, FIRST_ROW
  LDI X, 1
  INT SET_CURSOR
  LOAD X, mark
  INT DRAW_CHAR
  RTS

draw_registers:
  BOX 1, STATUS_ROW - 3, 38, 1
  LDI X, FILL_BLACK
  INT DRAW_FILL
  WRITE 2, STATUS_ROW, text_registers
  LDI Z, 0
@register:
  STORE index, Z
  GET X, register_columns, Z
  LDI Y, STATUS_ROW
  IFLT Z, 5, @row
  LDI Y, STATUS_ROW + 10
@row:
  INT SET_CURSOR
  LOAD Z, index
  GET X, register_order, Z
  GET X, app_regs, X
  CALL draw_hex
  LOAD Z, index
  ADI Z, 1
  IFLT Z, 8, @register
  LDI X, 19
  LDI Y, STATUS_ROW + 10
  INT SET_CURSOR
  TEXT text_pc
  INT DRAW_TEXT
  LOAD X, app_pc
  CALL draw_hex
  LOAD X, app_pc + 1
  GOTO draw_hex

register_order:   .DEF 5, 6, 7, 0, 1, 2, 3, 4 ; X Y Z M N, O S T
register_columns: .DEF 4, 10, 16, 22, 28, 4, 10, 16

draw_hex: ; X
  PSH X
  SHR X
  SHR X
  SHR X
  SHR X
  CALL @digit
  POP X
  LDI Y, 15
  AND X, Y
@digit:
  ADI X, '0'
  IFLT X, '9' + 1, @draw
  ADI X, 'A' - '0' - 10
@draw:
  INT DRAW_CHAR
  RTS

draw_memory: ; 3 rows with 8 bytes from memory_at
  COPY2 place, memory_at
  WRITE 2, MEMORY_ROW, text_blank
  WRITE 2, MEMORY_ROW, memory_name
  LDI X, 1
@row:
  STORE index, X
  LDR Y, X
  SHL Y
  SHL Y
  ADD Y, X
  SHL Y
  ADI Y, MEMORY_ROW - 1
  LDI X, 2
  INT SET_CURSOR
  LOAD X, place
  CALL draw_hex
  LOAD X, place + 1
  CALL draw_hex
  LDI X, ':'
  INT DRAW_CHAR
  LDI X, 0
@byte:
  STORE column_index, X
  LDI X, ' '
  INT DRAW_CHAR
  LOADW place
  IFLT Y, $C0, @read
  IFLT Y, $F0, @hidden ; Reading these can change something
@read:
  LOAD X, state
  IFEQ X, NOT_STARTED, @hidden
  CALL app_read
  CALL draw_hex
@byte_next:
  INC2 place
  LOAD X, column_index
  ADI X, 1
  IFLT X, 8, @byte
  LOAD X, index
  ADI X, 1
  IFLT X, 4, @row
  RTS
@hidden:
  TEXT text_hidden
  INT DRAW_TEXT
  GOTO @byte_next

; The screen of the app is there after it was running
refresh:
  TEXT menus
  INT SET_MENUS
  TEXT window
  INT WINDOW_REDRAW
  RTS

show_screen: ; Of the app, until a key or a click
  LOAD X, state
  IFEQ X, NOT_STARTED, loop
  CALL write_frames
  INT DRAW_BEGIN
  LDI X, $80 ; It uses S:T for something else
  SIR X
  LDI X, 1
  CALL stub_screen
  LDI X, 0
  SIR X
@wait:
  LOAD X, KEY_DATA
  IFNZ X, @end
  LOAD X, mouse_buttons
  IFEQ X, 0, @wait
@end:
  INT DRAW_END
  CALL refresh
  GOTO loop

;------------------------------------ Names -----------------------------------

show_address:
  PUT input_text, 0
  TEXT text_address
  INT INPUT
  IFEQ X, 0, loop
  PUT2 found_at, 0
  LDI Z, 0
@digit:
  GET X, input_text, Z
  IFEQ X, '$', @next
  IFEQ X, 0, @end
  SUI X, '0'
  IFLT X, 10, @add
  SUI X, 'A' - '0' - 10
  LDI Y, $DF
  IFLT X, 16, @add
  SUI X, 32
  IFLT X, 16, @add
  GOTO @end
@add: ; found_at * 16 + X
  PSH X
  LDI Y, 4
@shift:
  LOAD X, found_at + 1
  PSH X
  SHL X
  STORE found_at + 1, X
  POP X
  LDI M, 0
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  LOAD M, found_at
  SHL M
  IOR X, M
  STORE found_at, X
  SUI Y, 1
  IFNZ Y, @shift
  POP X
  LOAD Y, found_at + 1
  ADD X, Y
  STORE found_at + 1, X
@next:
  ADI Z, 1
  GOTO @digit
@end:
  GOTO show_found

; Shows the memory at a label, or the value of a name
show_name:
  PUT input_text, 0
  TEXT text_name
  INT INPUT
  IFEQ X, 0, loop
  LOAD X, line_pages ; They are after the lines
  ADI X, INFO_LINES * 2
  STORE scan_page, X
  PUT scan_low, 0
@next:
  CALL scan_byte
  STORE found_at, X
  CALL scan_byte
  STORE found_at + 1, X
  CALL scan_byte
  CALL scan_byte
  IFEQ X, 0, @none
  STORE name_left, X
  LDI Z, 0
  PUT different, 0
@letter:
  STORE index, Z
  CALL scan_byte
  LOAD Z, index
  IFLT Z, NAME_BYTES - 1, @compare
  GOTO @wrong
@compare:
  GET Y, input_text, Z
  EOR X, Y
  IFEQ X, 0, @right
@wrong:
  PUT different, 1
@right:
  ADI Z, 1
  LOAD X, name_left
  SUI X, 1
  STORE name_left, X
  IFNZ X, @letter
  IFLT Z, NAME_BYTES, @end
  GOTO @next
@end:
  GET X, input_text, Z
  LOAD Y, different
  IOR X, Y
  IFNZ X, @next
  GOTO show_found
@none:
  TEXT text_no_name
  LDI X, 0
  INT ASK
  GOTO loop

show_found: ; found_at with the name in input_text
  COPY2 memory_at, found_at
  LDI Z, 0
@name:
  GET X, input_text, Z
  SET memory_name, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  CALL draw_memory
  GOTO loop

scan_byte: ; The next byte of the names in the file Debug
  LOAD X, scan_page
  SHR X
  CALL read_info
  LOAD X, scan_page
  LDI Y, 1
  AND Y, X
  ADI Y, info >> 8
  LOAD Z, scan_low
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  STORE scan_low, Z
  IFNZ Z, @end
  PSH X
  INC scan_page
  POP X
@end:
  RTS

;------------------------------------ Files -----------------------------------

; Makes the file "Debug app": the same app, but it stops at its start. X is not 0
; if there is a problem.
copy_app:
  CALL studio_folder
  IFNZ X, @end
  TEXT stub_name
  INT FILE_DELETE
  CALL document_folder
  IFNZ X, @end
  TEXT app_name
  INT FILE_OPEN
  IFNZ X, @end
  LOAD2 FILE_SIZE + 1
  STOREW place
  CALL studio_folder
  IFNZ X, @end
  INT FILE_SWAP
  LDI X, TYPE_PROGRAM
  TEXT stub_name
  INT FILE_CREATE
  PSH X
  INT FILE_SWAP
  POP X
  IFNZ X, @end
  PUT first_sector, 1
@next:
  LOADW place
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @close
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  LOAD X, first_sector
  IFEQ X, 0, @write
  PUT first_sector, 0
  LOAD X, SYS_BANKS
  LOAD Y, line_bits + APP_BANKS
  IFLESS X, Y, @no_banks
  COPY first_bytes, line_bits + APP_HEADER
  COPY first_bytes + 1, line_bits + APP_HEADER + 1
  PUT line_bits + APP_HEADER, BREAK
  PUT line_bits + APP_HEADER + 1, BREAK
@write:
  LOADW place
  IFLT Y, 2, @last
  SUI Y, 2
  STOREW place
  LDI Y, 2
  LDI Z, 0
  GOTO @sector
@last:
  PUT2 place, 0
@sector:
  PSH Y
  PSH Z
  INT FILE_SWAP
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  POP Z
  POP Y
  INT FILE_WRITE
  PSH X
  INT FILE_SWAP
  POP X
  IFEQ X, 0, @next
@end:
  RTS
@close:
  INT FILE_SWAP
  INT FILE_CLOSE
  RTS
@no_banks:
  LDI X, $FF
  RTS

.INC "code.asm"
.INC "../Office08/words.asm"
.INC "../Apps/document.asm"

;------------------------------------ Texts -----------------------------------

window: WINDOW 0, 12, 40, 188, FLAG_CLOSE, title, draw, 0

menus:
  .DEF "Run", 0, "Go         F9", 0, "Step       F7", 0, "Step over  F8", 0
  .DEF "To cursor  F4", 0, "-", 0, "Screen     F3", 0, "Restart    F5", 0
  .DEF "-", 0, "Quit      Esc", 0, 0
  .DEF "Breakpoints", 0, "On / off  F2", 0, "Remove all", 0, 0
  .DEF "View", 0, "Name...", 0, "Address...", 0, "Current line", 0, 0
  .DEF 0

title:         .DEF "Debugger", 0
text_registers: .DEF "X     Y     Z     M     N\nO     S     T", 0
text_pc:       .DEF "Address ", 0
text_hidden:   .DEF "--", 0
text_blank:    .DEF "                              ", 0
text_address:  .DEF "Memory address:", 0
text_name:     .DEF "Name:", 0
text_no_name:  .DEF "There is no such name.", 0
text_ended:    .DEF "The app has ended.\nRestart starts it again.", 0
text_breaks:   .DEF "There are too many\nbreakpoints.", 0
text_no_banks: .DEF "This app needs model 2.", 0
text_no_copy:  .DEF "The app cannot start.", 0
text_no_debug: .DEF "There is nothing to debug,\nbuild it again.", 0
text_no_space: .DEF "There is not enough space\non drive C.", 0
text_only_apps: .DEF "Only apps for Desk08 can be\ndebugged, not DOS programs.", 0

name_studio:  .DEF "Studio", 0
name_library: .DEF "Library", 0
name_debug:   .DEF "Debug", 0
name_memory:  .DEF "Debug memory", 0

; The vectors of the app: their place, the first byte is replaced by the start
hooks:
  .DEF WAIT_EVENT * 2, 0
  WORD stub_wait
  .DEF POLL_EVENT * 2, 0
  WORD stub_poll
  .DEF 0, 0
  WORD stub_trap

stub_image:
.INC "stub_code.asm"
  .ORG stub_image + STUB_STACK - 24 - STUB

;------------------------------------ Data ------------------------------------

; What is before this never changes while the app is running
own_data:


memory_name: .DEF "Start of the app", 0
  .RES NAME_BYTES - 17

app_name:    .RES NAME_BYTES
state:       .RES 1
known:       .RES 1 ; 1 if the source of app_pc is known
over:        .RES 1
really_ran:  .RES 1
returned:    .RES 1 ; 1 if it is at back_at after stub_back
steps:       .RES 1
inside:      .RES 2 ; How long a routine can be before the app is started
back_t:      .RES 1
over_t:      .RES 1
length:      .RES 1
old_index:   .RES 1
break_bytes: .RES MAX_BREAKS + 1
draw_all:    .RES 1
changed_rows: .RES 4
index:       .RES 1
column_index: .RES 1
mark:        .RES 1

opcode:   .RES 1
operand:  .RES 1
register: .RES 1
in_file:  .RES 1
frame:    .RES 1
sector:   .RES 1
oldest:   .RES 1
clock:    .RES 1

first_bytes:  .RES 2
first_sector: .RES 1
own_vectors:  .RES 12

view_file:   .RES 1
now_file:    .RES 1
has_line:    .RES 1
record:      .RES 2
record_page: .RES 1
record_low:  .RES 1
line_pages:  .RES 1
info_now:    .RES 1
info_sectors: .RES MAX_BLOCKS * 2
text_whole:  .RES 1 ; 1 if the file ends in source_text
count:       .RES 2
text_at:     .RES 2
name_at:     .RES 2
scan_page:   .RES 1
scan_low:    .RES 1
name_left:   .RES 1
different:   .RES 1
page_starts: .RES 64 * 2 ; The first address of each page of lines

pages:
  .ORG ((pages + $FF) >> 8) * $100
fetched: .RES 256

program_end:
  .ORG program_end
.INC "debugger_start.asm"

  .ORG program_end
frames:      .RES FRAMES * 512
source_text: .RES TEXT_SIZE
memory_end:
  .RES line_bits - memory_end ; An error here means that it is too long
