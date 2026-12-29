; Parts of an app that are not always in the memory. Only one of them is there at
; a time, at PART_AREA. Part 0 is there when the app starts, the others are at
; the end of its file, where the system does not load them.
;
;   NEED 1          Loads part 1 if it is not there, no register changes
;   GOTO print
;
; The variables in a part are lost when another one is loaded.

; Loads part X
need_part:
  PSH Y
  LOAD Y, part_now
  EOR Y, X
  IFNZ Y, @load
  POP Y
  RTS
@load:
  PSH Z
  STORE part_now, X
  LDI Z, 0 ; X * sectors * 2
@multiply:
  IFEQ X, 0, @sectors
  ADI Z, PART_SECTORS * 2
  SUI X, 1
  GOTO @multiply
@sectors:
  COPY IO_DRIVE, part_drive
  PUT IO_ADDR_H, PART_AREA >> 8
  PUT IO_ADDR_L, 0
  LDI Y, PART_SECTORS
@next: ; IO_ADDR moves after the sector
  GET X, part_places, Z
  STORE IO_SECTOR_H, X
  ADI Z, 1
  GET X, part_places, Z
  STORE IO_SECTOR_L, X
  ADI Z, 1
  PSH Y
  PSH Z
@again: ; The disk must be there, there is nothing else to do
  INT READ_SECTOR
  IFNZ X, @again
  POP Z
  POP Y
  SUI Y, 1
  IFNZ Y, @next
  POP Z
  POP Y
  RTS

part_now:    .RES 1
part_drive:  .RES 1
part_places: .RES PARTS * PART_SECTORS * 2 ; Their sectors on the disk
