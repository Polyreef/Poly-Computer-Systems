; Names and macros for decimal.asm, include this before using them

DIGITS  = 12
WHOLE   = 8
SIGN    = DIGITS ; Place of the sign
NUMBER  = DIGITS + 1

; reg = byte idx at addr
.MAC GET reg, addr, idx
  POINT addr
  LDR O, idx
  LDM reg
  LDI O, 0
.CAM

; byte idx at addr = reg
.MAC SET addr, idx, reg
  POINT addr
  LDR O, idx
  STM reg
  LDI O, 0
.CAM
