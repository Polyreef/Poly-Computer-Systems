; Arithmetic with 2 bytes, for LOADW, STOREW and IFLESS2 of office.asm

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
