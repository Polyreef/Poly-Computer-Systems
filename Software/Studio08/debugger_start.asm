; The start of the debugger: everything that is needed only once. The memory of
; the app replaces it.

; Y:Z = the problem, or Y = 0
prepare:
  LDI Z, 0
@name: ; The app must not open its own file as a document
  GET X, document, Z
  SET app_name, Z, X
  LDI X, 0
  SET document, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  CALL glyph_start
  LDI X, 0
  LDI Z, 0
@clear:
  SET bytes, Z, X
  ADI Z, 1
  IFLT Z, 116, @clear
  STORE known, X
  STORE draw_all, X
  STORE state, X
  STORE text_end, X
  STORE index, X
  PUT info_now, $FF
  STORE view_file, X
  PUT2 cursor, 0
  PUT2 top, 0
  PUT2 now_line, 0
  PUT2 memory_at, APP_START

  CALL studio_folder
  IFNZ X, @no_debug
  TEXT name_debug
  INT FILE_OPEN
  IFNZ X, @no_debug
  LOAD X, fs_block_size
  IFEQ X, 4, @blocks
  GOTO @no_space
@blocks: ; How many blocks there are
  LOAD2 FILE_SIZE
  SHL Y
  SHL Y
  SHL Y
  SHL Y
  SHL Y
  SHR Z
  SHR Z
  SHR Z
  ADD Z, Y
  ADI Z, 1
  IFLT Z, MAX_BLOCKS + 1, @count
  LDI Z, MAX_BLOCKS
@count:
  STORE chain_count, Z
  CALL chain_start
  COPY stub_drive_copy, chain_drive
  PUT2 chain_table, info_sectors
  CALL read_chain
  INT FILE_CLOSE

  CALL copy_stub
  LDI X, 0
  CALL read_info
  LDI Z, 0 ; Is it that of this app?
@compare:
  GET X, info, Z
  GET Y, app_name, Z
  EOR X, Y
  IFNZ X, @no_debug
  IFEQ Y, 0, @same
  ADI Z, 1
  IFLT Z, NAME_BYTES, @compare
@same:
  LOAD X, info + 32
  IFEQ X, APP_START >> 8, @app
  TEXT text_only_apps
  RTS
@no_debug:
  TEXT text_no_debug
  RTS
@no_space:
  TEXT text_no_space
  RTS
@app:
  COPY line_pages, info + 34
  LDI X, 0
@page: ; The first address of each page
  LOAD Y, line_pages
  IFLESS X, Y, @start
  GOTO @memory
@start:
  STORE record_page, X
  PUT record_low, 0
  CALL this_record
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDM Z
  LDI O, 0
  LDR Y, X
  LOAD X, record_page
  SHL X
  SET page_starts, X, Y
  ADI X, 1
  SET page_starts, X, Z
  LOAD X, record_page
  ADI X, 1
  GOTO @page

@memory:
  CALL studio_folder
  TEXT name_memory
  INT FILE_OPEN
  IFEQ X, FILE_NOT_FOUND, @create
  IFNZ X, @no_space
  LOAD X, FILE_SIZE
  IFEQ X, 1, @opened
  INT FILE_CLOSE ; Not complete
  TEXT name_memory
  INT FILE_DELETE
@create:
  LDI X, TYPE_DATA
  TEXT name_memory
  INT FILE_CREATE
  IFNZ X, @no_space
  LDI X, 8 ; 8K at a time, what is in it does not matter
@write:
  STORE chain_count, X
  PUT IO_ADDR_H, $20
  PUT IO_ADDR_L, 0
  LDI Y, $20
  LDI Z, 0
  INT FILE_WRITE
  IFNZ X, @full
  LOAD X, chain_count
  SUI X, 1
  IFNZ X, @write
  INT FILE_CLOSE
  GOTO @memory
@full:
  INT FILE_CLOSE
  TEXT name_memory
  INT FILE_DELETE
  GOTO @no_space
@opened:
  PUT chain_count, STUB_BLOCKS
  CALL chain_start
  PUT2 chain_table, stub_sectors
  CALL read_chain
  INT FILE_CLOSE

  LOAD2 IVT + POLL_EVENT * 2
  STORE stub_poll_old + 1, Y
  STORE stub_poll_old + 3, Z
  LDI X, 0
  STORE stub_skip, X
  STORE stub_reason, X
  LDI X, 4
  LOAD Y, SYS_BANKS
  IFNZ Y, @banks
  LOAD2 IVT + KEEP_VECTOR * 2 ; Menus must not use the memory of the stub
  LDR M, Y
  LDR N, Z
  LDI O, 1
  LDI X, (STUB >> 8) - 1
  STM X
  LDI O, 0
  LDI X, 2
@banks:
  STORE stub_banks, X
  LDI Y, 0
  RTS

copy_stub:
  LDI Z, 0
@next:
  GET X, stub_image, Z
  SET STUB, Z, X
  GET X, stub_image + 256, Z
  SET STUB + 256, Z, X
  GET X, stub_image + 512, Z
  SET STUB + 512, Z, X
  GET X, stub_image + 768, Z
  SET STUB + 768, Z, X
  ADI Z, 1
  IFNZ Z, @next
  COPY stub_drive, stub_drive_copy
  RTS

; The first sectors of chain_count blocks -> chain_table
read_chain:
  CALL chain_sector
  LDR X, Y
  CALL @put
  LDR X, Z
  CALL @put
  DEC chain_count
  IFEQ X, 0, @end
  CALL chain_next
  GOTO read_chain
@end:
  RTS
@put: ; X
  PSH Y
  PSH Z
  PSH X
  LOAD2 chain_table
  POP X
  LDR M, Y
  LDR N, Z
  STM X
  INC2 chain_table
  POP Z
  POP Y
  RTS

chain_count:     .RES 1
chain_table:     .RES 2
stub_drive_copy: .RES 1

.INC "../Office08/chain.asm"
.INC "code_start.asm"
