; The code of the part that stays in the memory, see stub.asm

stub_code:
  .RUN STUB
  GOTO stub_go
stub_ended: ; The app returns here at its end
  .DEF BREAK, BREAK, 0
stub_back: ; A routine or a service returns here if the debugger waits for it
  .DEF BREAK, BREAK

; Instead of WAIT_EVENT: Control and Alt together stop the app
stub_wait:
  LOAD X, KEY_MODS
  IFEQ X, KEYS_BREAK, stub_keys
  CALL stub_poll_old
  IFEQ X, 0, stub_wait
  RTS

stub_poll: ; Instead of POLL_EVENT
  LOAD X, KEY_MODS
  IFEQ X, KEYS_BREAK, stub_keys
stub_poll_old:
  GOTO 0 ; Patched: the service of the system

stub_keys:
  PUT stub_reason, 1
; INT 0: the app stops
stub_trap:
  PSH M
  PSH N
  PSH O
  PSH X
  PSH Y
  PSH Z
  LDI O, 0
  INT DRAW_BEGIN
  GIR X
  STORE app_irq, X
  LDI X, $80 ; No interrupts
  SIR X
  LDR X, S
  STORE app_s, X
  LDR X, T
  STORE app_t, X
  LDI S, (STUB_STACK >> 8) - 1
  LDI T, STUB_STACK & $FF
  COPY app_bank, SYS_BANK
  COPY app_screen, GPU_BANK
  LDI Z, 0
@io: ; The debugger uses the disks too
  GET X, IO_DRIVE, Z
  SET app_io, Z, X
  ADI Z, 1
  IFLT Z, 5, @io
  LDI X, 2 ; Write
  LDI Y, BLOCK_APP
  LDI Z, 0
  CALL stub_memory
  LDI X, 2
  CALL stub_screen
  LDI X, 1 ; Read
  LDI Y, BLOCK_OWN
  LDI Z, 0
  CALL stub_memory
  LOAD X, own_s
  LDR S, X
  LOAD X, own_t
  LDR T, X
  LOAD X, own_irq
  SIR X
  INT DRAW_END
  RTS

; The debugger calls this: X = 1: the app goes on, 0: it starts, it is the open
; file. It returns when the app stops.
stub_go:
  STORE stub_new, X
  INT DRAW_BEGIN
  GIR X
  STORE own_irq, X
  LDI X, $80
  SIR X
  LDR X, S
  STORE own_s, X
  LDR X, T
  STORE own_t, X
  LDI S, (STUB_STACK >> 8) - 1
  LDI T, STUB_STACK & $FF
  LDI X, 2
  LDI Y, BLOCK_OWN
  LOAD Z, stub_skip
  CALL stub_memory
  LOAD X, stub_new
  IFEQ X, 0, @start
  LDI X, 1
  LDI Y, BLOCK_APP
  LDI Z, 0
  CALL stub_memory
  LDI X, 1
  CALL stub_screen
  LDI Z, 0
@io:
  GET X, app_io, Z
  SET IO_DRIVE, Z, X
  ADI Z, 1
  IFLT Z, 5, @io
  COPY SYS_BANK, app_bank
  COPY GPU_BANK, app_screen
  LOAD X, app_s
  LDR S, X
  LOAD X, app_t
  LDR T, X
  LOAD X, app_irq
  SIR X
  INT DRAW_END
  POP Z
  POP Y
  POP X
  POP O
  POP N
  POP M
  RTS
@start:
  LDI S, STACK >> 8
  LDI T, STACK & $FF
  LOAD X, own_irq
  SIR X
  INT DRAW_END
  TEXT stub_name
  INT RUN
  RTS

; X = command, Y = first block: the app area without its first Z blocks, and the
; data of the system
stub_memory:
  STORE stub_command, X
  PSH Y
  ADD Y, Z
  STORE stub_block, Y
  SHL Z
  SHL Z
  LDI X, APP_SECTORS
  SUB X, Z
  STORE stub_count, X
  SHL Z
  ADI Z, APP_START >> 8
  STORE stub_page, Z
  CALL stub_transfer
  POP Y
  ADI Y, BLOCK_SYSTEM - BLOCK_APP
  STORE stub_block, Y
  PUT stub_page, $F2
  PUT stub_count, SYSTEM_SECTORS
  GOTO stub_transfer

stub_screen: ; X = command, 2 or 4 banks with 4K
  STORE stub_command, X
  PUT stub_block, BLOCK_SCREEN
  LDI X, 0
@bank:
  STORE GPU_BANK, X
  PSH X
  PUT stub_page, VIDEO >> 8
  PUT stub_count, 8
  CALL stub_transfer
  POP X
  ADI X, 1
  LOAD Y, stub_banks
  POINT @bank
  JLR X, Y
  RTS

; stub_count sectors from stub_page, they start at stub_block. POP and PSH are the
; fastest way, so S:T is the place in the memory until the end.
stub_transfer:
  COPY DISK_DRIVE, stub_drive
  LDR X, S
  STORE stub_s, X
  LDR X, T
  STORE stub_t, X
  LDI Z, 0 ; Sector in the block
@sector:
  LOAD X, stub_block
  SHL X
  GET Y, stub_sectors, X
  STORE DISK_SECTOR_H, Y
  ADI X, 1
  GET Y, stub_sectors, X
  ADD Y, Z
  STORE DISK_SECTOR_L, Y
  LOAD X, stub_page
  LDR S, X
  LOAD X, stub_command
  IFEQ X, 2, @write
  STORE DISK_COMMAND, X
@wait:
  LOAD X, DISK_STATUS
  IFLT X, $80, @read
  GOTO @wait
@read:
  LDI T, 2
@read_loop:
  POINT DISK_DATA
  TWO_BYTES
  TWO_BYTES
  TWO_BYTES
  TWO_BYTES
  LDR X, T
  SUI X, 2
  IFNZ X, @read_loop
  NEXT_PAGE @read
  GOTO @next
@write:
  LDI T, 0
@write_loop:
  POINT DISK_DATA
  POP X
  STM X
  POP X
  STM X
  POP X
  STM X
  POP X
  STM X
  IFNZ T, @write_loop
  NEXT_PAGE @write
  PUT DISK_COMMAND, 2
@wait_write:
  LOAD X, DISK_STATUS
  IFLT X, $80, @next
  GOTO @wait_write
@next:
  LOAD X, stub_page
  ADI X, 2
  STM X
  ADI Z, 1
  IFLT Z, 4, @same_block
  LDI Z, 0
  INC stub_block
@same_block:
  DEC stub_count
  IFNZ X, @sector
  LOAD X, stub_s
  LDR S, X
  LOAD X, stub_t
  LDR T, X
  RTS

stub_name: .DEF "Debug app", 0

app_s:      .RES 1
app_t:      .RES 1
app_irq:    .RES 1
app_bank:   .RES 1
app_screen: .RES 1
own_s:      .RES 1
own_t:      .RES 1
own_irq:    .RES 1

app_io:     .RES 5 ; IO_DRIVE...

stub_reason:  .RES 1 ; 1 if the keys have stopped it
stub_skip:    .RES 1 ; Blocks of the debugger that are in the file, and never change
stub_s:       .RES 1
stub_t:       .RES 1
stub_new:     .RES 1
stub_command: .RES 1
stub_block:   .RES 1
stub_page:    .RES 1
stub_count:   .RES 1
stub_banks:   .RES 1 ; Of the screen
stub_drive:   .RES 1
stub_sectors: .RES STUB_BLOCKS * 2 ; The first one of each block

stub_end:
  .RES STUB_STACK - 24 - stub_end ; An error here means that it is too long
