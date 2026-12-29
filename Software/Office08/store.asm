; The memory of the document: 56K on both models. An address in it is 2 bytes,
; from 0.
;
;   Model 2   It is in the high memory.
;   Model 1   It is in the file "Office swap" in the folder of the system. The
;             parts that are used are in the memory, 512 bytes each: as many as
;             there is space for after the app. The one that was not used for the
;             longest time is replaced by a new one.
;
; The end of an app:
;
;   program_end:
;   .RES STORE_LIMIT - program_end ; An error here means that it is too long
;   .ORG program_end
;   .INC "store_start.asm"

STORE_BANK  = 2 ; The first two belong to Desk08
STORE_SIZE  = $E000
STORE_LIMIT = line_bits - 3 * 512 ; Fewer parts would be very slow

store_main  = ((program_end + $FF) >> 8) < 8
SWAP_FRAMES = (line_bits - store_main) / 512
SWAP_PARTS  = STORE_SIZE / 512
SWAP_BLOCK  = 4 ; Sectors in a block of the hard drive

; M:N = the place of Y:Z in the memory, the other registers do not change. After
; writing something there, store_dirty must not be 0.
store_at:
  PSH X
  LDR X, Y
  SHR X
  SHR X
  SHR X
  SHR X
  SHR X
  ADI X, STORE_BANK
  STORE SYS_BANK, X
  LDI X, $1F
  AND X, Y
  ADI X, HIGH_RAM >> 8
  LDR M, X
  LDR N, Z
  POP X
  RTS

; X = the byte at Y:Z
store_read:
  CALL store_at
  LDM X
  RTS

store_write:
  CALL store_at
  STM X
  POINT store_dirty
  STM M ; Not 0
  RTS

; The same, then goes to the next byte
store_next:
  CALL store_at
  LDM X
  GOTO store_step
store_put:
  CALL store_write
store_step:
  ADI Z, 1
  IFNZ Z, @end
  ADI Y, 1
@end:
  RTS

store_dirty: .RES 1

;------------------------------------ Swap ------------------------------------

swap_at: ; store_at on model 1
  PSH X
  PSH Y
  LDR X, Y
  SHR X
  LOAD Y, swap_now
  EOR X, Y
  POP Y
  IFNZ X, @other
@ready:
  LDI X, 1
  AND X, Y
  POINT swap_base
  LDM M
  ADD M, X
  LDR N, Z
  POP X
  RTS

@other:
  PSH Y
  PSH Z
  LOAD Z, swap_frame ; The last one
  LOAD X, store_dirty
  SET swap_dirty, Z, X
  SHR Y
  STORE swap_now, Y
  LDI Z, 0
@find:
  GET X, swap_parts, Z
  EOR X, Y
  IFEQ X, 0, @found
  ADI Z, 1
  IFLT Z, SWAP_FRAMES, @find

  LDI Z, 0 ; The oldest one
  LDR Y, Z
  LDI X, $FF
  STORE swap_oldest, X
@age:
  GET X, swap_ages, Z
  PSH Y
  LOAD Y, swap_oldest
  IFLESS X, Y, @older
  POP Y
  GOTO @next
@older:
  POP Y
  STORE swap_oldest, X
  LDR Y, Z
@next:
  ADI Z, 1
  IFLT Z, SWAP_FRAMES, @age
  LDR Z, Y
  GET X, swap_dirty, Z
  IFEQ X, 0, @read
  GET X, swap_parts, Z
  CALL swap_place
  PSH Z
  INT WRITE_SECTOR
  POP Z
@read:
  LOAD X, swap_now
  SET swap_parts, Z, X
  LDI Y, 0
  SET swap_dirty, Z, Y
  CALL swap_place
  PSH Z
  INT READ_SECTOR
  POP Z

@found: ; Part Z of the memory
  STORE swap_frame, Z
  GET X, swap_dirty, Z
  STORE store_dirty, X
  INC swap_clock
  IFNZ X, @age_ready
  LDR Y, X ; It started again, so all of them are old
@forget:
  SET swap_ages, Y, X
  ADI Y, 1
  IFLT Y, SWAP_FRAMES, @forget
  ADI X, 1
  STORE swap_clock, X
@age_ready:
  SET swap_ages, Z, X
  SHL Z
  ADI Z, store_main >> 8
  STORE swap_base, Z
  POP Z
  POP Y
  GOTO @ready

; Prepares the transfer of part X of the file, Z is its place. Y and Z do not
; change.
swap_place:
  PSH Z
  SHL Z
  ADI Z, store_main >> 8
  STORE IO_ADDR_H, Z
  LDI Z, 0
  STORE IO_ADDR_L, Z
  LDI Z, SWAP_BLOCK - 1
  AND Z, X
  SHR X ; Block * 2
  LDI M, $FE
  AND X, M
  PSH Y
  GET Y, swap_sectors, X
  STORE IO_SECTOR_H, Y
  ADI X, 1
  GET Y, swap_sectors, X
  ADD Y, Z ; A block does not start near the end of 256 sectors
  STORE IO_SECTOR_L, Y
  POP Y
  LOAD X, swap_drive
  STORE IO_DRIVE, X
  POP Z
  RTS

swap_now:    .RES 1 ; Part of the file that was used last
swap_frame:  .RES 1 ; Its place in the memory
swap_base:   .RES 1 ; The page of that
swap_clock:  .RES 1
swap_oldest: .RES 1
swap_drive:  .RES 1

; For each place in the memory
swap_parts: .RES 16
swap_dirty: .RES 16
swap_ages:  .RES 16

; First sector of the blocks
swap_sectors = pick_memory + $1A8 ; 56 bytes, in what is left before words

; Copies move_size bytes from move_from to move_to, the two can overlap. These
; are changed.
store_move:
  LOADW move_from
  IFLESS2 move_to, @from_end
@up:
  CALL move_part
  IFEQ X, 0, @end
  LOAD Y, move_from + 1 ; Only until the end of the page
  LOAD Z, move_to + 1
  IFLESS Y, Z, @later
  LDR Z, Y
@later: ; The place that is closer to the end of its page
  LDI Y, 0
  SUB Y, Z
  CALL move_limit
  CALL move_run
  LOAD X, move_count
  LOADW move_from
  CALL add2
  STOREW move_from
  LOADW move_to
  CALL add2
  STOREW move_to
  GOTO @up
@end:
  RTS

@from_end: ; From the last byte
  LOADW move_size
  LOAD X, move_from + 1
  CALL add2
  LOAD X, move_from
  ADD Y, X
  STOREW move_from
  LOADW move_size
  LOAD X, move_to + 1
  CALL add2
  LOAD X, move_to
  ADD Y, X
  STOREW move_to
@down:
  CALL move_part
  IFEQ X, 0, @end
  LOAD Y, move_from + 1
  CALL move_limit
  LOAD Y, move_to + 1
  CALL move_limit
  LOAD X, move_count
  LOADW move_from
  CALL sub2
  STOREW move_from
  LOAD X, move_count
  LOADW move_to
  CALL sub2
  STOREW move_to
  CALL move_run
  GOTO @down

; move_count = 128 bytes at most, X is 0 if there is nothing left
move_part:
  LDI Y, 128
  LOAD X, move_size
  IFNZ X, @store
  LOAD X, move_size + 1
  IFLT X, 128, @last
  GOTO @store
@last:
  LDR Y, X
@store:
  STORE move_count, Y
  LDR X, Y
  RTS

; move_count is not more than Y, but 0 means 256
move_limit:
  IFEQ Y, 0, @end
  LOAD X, move_count
  IFLESS X, Y, @end
  STORE move_count, Y
@end:
  RTS

; Copies move_count bytes, nothing crosses a page. Both can be in another bank,
; so they are in line_bits between the two.
move_run:
  LOADW move_from
  CALL store_at
  LDR X, M
  LDR Y, N
  STORE @from + 1, X
  STORE @from + 3, Y
  LOAD Y, move_count
  LDI Z, 0
@from:
  LDI M, 0 ; Patched
  LDI N, 0
  LDR O, Z
  LDM X
  POINT line_bits
  STM X
  LDI O, 0
  ADI Z, 1
  IFLESS Z, Y, @from
  LOADW move_to
  CALL store_at
  LDR X, M
  LDR Y, N
  STORE @to + 1, X
  STORE @to + 3, Y
  LOAD Y, move_count
  LDI Z, 0
@next:
  POINT line_bits
  LDR O, Z
  LDM X
@to:
  LDI M, 0 ; Patched
  LDI N, 0
  STM X
  LDI O, 0
  ADI Z, 1
  IFLESS Z, Y, @next
  PUT store_dirty, 1

  LOADW move_size
  LOAD X, move_count
  CALL sub2
  STOREW move_size
  RTS

;--------------------------------- Arithmetic ---------------------------------

; Y:Z += X, X does not change
add2:
  ADD Z, X
  IFLESS Z, X, @carry
  RTS
@carry:
  ADI Y, 1
  RTS

; Y:Z -= X
sub2:
  IFLESS Z, X, @borrow
  SUB Z, X
  RTS
@borrow:
  SUB Z, X
  SUI Y, 1
  RTS

; X is 1 if Y:Z < the number at words + X, see IFLESS2
less2:
  PSH X
  LDI M, words >> 8
  LDR N, X
  LDM X
  IFLESS Y, X, @yes
  IFSAME Y, X, @same
  POP X
  LDI X, 0
  RTS
@yes:
  POP X
  LDI X, 1
  RTS
@same:
  POP X
  LDI M, words >> 8
  LDR N, X
  LDI O, 1
  LDM X
  LDI O, 0
  IFLESS Z, X, @low
  LDI X, 0
  RTS
@low:
  LDI X, 1
  RTS

;------------------------------------ Files -----------------------------------

; The open file as single bytes, through line_bits. These cannot be used while
; something is drawn.

read_start:
  PUT2 file_place, 512
  LOAD2 FILE_SIZE + 1
  STORE2 file_left
  LOAD X, FILE_SIZE
  IFEQ X, 0, @end
  PUT2 file_left, $FFFF ; Too long for every app
@end:
  RTS

; X = next byte. Y is not 0 at the end or if there is a problem, then
; file_error = FILE_...
read_byte:
  LOAD2 file_left
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, @end
  LDI X, 1
  CALL sub2
  STORE2 file_left
  LOAD Y, file_place
  IFLT Y, 2, @ready
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  STORE file_error, X
  IFNZ X, @stop
  PUT2 file_place, 0
@ready:
  LOAD2 file_place
  ADI Y, line_bits >> 8
  LDR M, Y
  LDR N, Z
  LDM X
  PSH X
  INC2 file_place
  POP X
  LDI Y, 0
  RTS
@end:
  PUT file_error, 0
@stop:
  LDI Y, 1
  RTS

write_start:
  LDI X, 0
  STORE file_error, X
  STORE file_place, X
  STORE file_place + 1, X
  RTS

; Adds the byte X to the new file. No register changes.
write_byte:
  PSH Y
  PSH Z
  PSH X
  LOAD2 file_place
  ADI Y, line_bits >> 8
  POP X
  PSH X
  LDR M, Y
  LDR N, Z
  STM X
  INC2 file_place
  LOAD X, file_place
  IFLT X, 2, @end
  CALL write_part
@end:
  POP X
  POP Z
  POP Y
  RTS

; The end of the file, X = FILE_...
write_end:
  LOAD X, file_place
  LOAD Y, file_place + 1
  IOR X, Y
  IFEQ X, 0, @end
  CALL write_part
@end:
  LOAD X, file_error
  RTS

write_part:
  LOAD X, file_error
  IFNZ X, @end ; The rest cannot help
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LOAD2 file_place
  INT FILE_WRITE
  STORE file_error, X
@end:
  PUT2 file_place, 0
  RTS

file_place: .RES 2
file_left:  .RES 2
file_error: .RES 1
move_count: .RES 1
