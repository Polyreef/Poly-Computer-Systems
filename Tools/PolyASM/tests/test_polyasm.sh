#!/bin/bash
# Tests PolyASM: compares the bytes or the error message with the expected ones
# Usage: test_polyasm.sh path/to/polyasm

polyasm=$(realpath "${1:?Usage: $0 path/to/polyasm}") || exit 1

dir=$(mktemp -d)
trap 'rm -r "$dir"' EXIT
checks=0
failures=0

report() { # name, actual, expected
  checks=$((checks + 1))
  if [[ "$2" != "$3" ]]; then
    failures=$((failures + 1))
    printf 'FAIL %s\n  got:      %s\n  expected: %s\n' "$1" "$2" "$3"
  fi
}

bytes() { # source, expected bytes
  printf '%b' "$1" > "$dir/test.asm"
  local output
  if output=$("$polyasm" "$dir/test.asm" -o "$dir/test.bin" 2>&1); then
    output=$(od -An -v -tx1 "$dir/test.bin" | tr -d ' \n')
  fi
  report "$1" "$output" "$2"
}

fails() { # source, part of the message
  printf '%b' "$1" > "$dir/test.asm"
  local output
  if output=$("$polyasm" "$dir/test.asm" -o "$dir/test.bin" 2>&1); then
    output="no error"
  fi
  [[ "$output" == *"$2"* ]] && output=$2
  report "$1" "$output" "$2"
}

# Every instruction (opcode * 8 + register)
bytes 'NOP\nJMP\nJSR\nRTS\nRTI' '0008101820'
bytes 'NOT M\nSHL N\nSHR O\nSIR S\nGIR T\nSTR X\nGTR Y' '28313a434c555e'
bytes 'STM Z\nLDM M\nPSH N\nPOP O' '6768717a'
bytes 'INT 8\nADI S, 1\nSUI T, 2\nJEI X, 3\nJLI Y, 4\nLDI Z, 5' '80088b0194029d03a604af05'
bytes 'LDR M, Z\nLSR N, Y\nADD O, X\nSUB S, T' 'b007b906c205cb04'
bytes 'AND T, S\nIOR X, O\nEOR Y, N\nJER Z, M' 'd403dd02e601ef00'
bytes 'JLR M, N\nUNI X, Y' 'f001fd06'
bytes 'ldi x, $1f' 'ad1f'

# Values
bytes '.DEF $fF, %101, 10, -1, -128, ~0 & $FF' 'ff050aff80ff'
bytes ".DEF 'A', ',', '\\\\n', '\\\\'', ';', ' '" '412c0a273b20'
bytes '.DEF 2+3*4, (2+3)*4, 7/2, 7%4, 1|6^2&3, 1<<4, 1<4, $1234>>8, -(1-3)' '0e1403030510101202'
bytes '.DEF "Hi, ;\\"x\\"", 0 ; comment' '48692c203b22782200'

# Names
bytes 'A = B + 1\nB = C * 2\n.DEF A, B\nC = 3' '0706'
bytes '.ORG $20FE\nx1: NOP\ny1: LDI M, y1 >> 8\nLDI N, y1 & $FF' '00a820a9ff'
bytes 'a:\n@l: NOP\n.DEF @l\nb:\n@l: NOP\n.DEF @l\n.DEF a' '0000000200'
fails 'a: b: NOP' 'there can only be one label in a line'

# Directives
bytes '.DEF 1\n.RES 2\n.DEF 2\n.ORG $F000\n.RES 9' '01000002'
bytes '.ORG 4\n.DEF 1\n.ORG 2\n.DEF 2' '020001'

# Macros
bytes '.MAC LD r, v\nLDI r, v\n.CAM\nLD X, 1\nld Y, (2)' 'ad01ae02'
bytes '.MAC W a\n@l: .DEF @l, a\n.CAM\nmain:\n@l: W @l\nW @l' '00000200'
bytes '.MAC A1 v\n.DEF v, "v"\n.CAM\n.MAC B1 v\nA1 v+1\nA1 v\n.CAM\nB1 4' '05760476'

# A part that runs somewhere else
bytes 'a1: .DEF 1\n.RUN $80\na2: .DEF 2, a1, a2, a3, a4\na3:\n.ORG 8\na4: .DEF 3' \
  '0102008085080000''03'

# Leaving out what is not needed
P='.MAC P a\nLDI M, a >> 8\nLDI N, a & $FF\n.CAM\n'
bytes "$P"'P $1234\nP $1256' 'a812a934a812a956'
bytes "$P"'.OPT\nP $1234\nP $1256\nP $1356' 'a812a934a956a813a956'
bytes "$P"'.OPT\nP $1234\nLDI M, $12\nP $1256' 'a812a934a812a956'
bytes "$P"'.OPT\nP $1234\nl1: P $1256' 'a812a934a812a956'
bytes "$P"'.OPT\nP $1234\nPOP M\nP $1256\nJSR\nP $1256' 'a812a93478a812a95610a812a956'
bytes "$P"'.OPT\nP l1\nP l1\n.ORG $FF\nl1: .DEF 7' "$(
  printf 'a800a9ffa9ff'; printf '00%.0s' {1..249}; printf 07)"
bytes "$P"'.OPT\nP l1\nP l1\nP l1\nl1:\n.RES 8 - l1' 'a800a908a908a908'

# Included files
printf 'N1 = 7\n' > "$dir/inc.asm"
bytes '.INC "inc.asm"\n.DEF N1' '07'

# Errors
fails 'LDI X, 256' 'test.asm:1: error: value does not fit in a byte: 256'
fails 'NOP\nLDI X, foo' 'test.asm:2: error: unknown name: foo'
fails 'LDI Q, 1' 'not a register: Q'
fails 'LDI X' 'LDI needs 2 operand(s), not 1'
fails 'HLT' 'unknown instruction: HLT'
fails '.FOO' 'unknown directive: .FOO'
fails 'X = 1' 'a register cannot be used as a name: X'
fails 'a1: NOP\na1: NOP' 'name is already used: a1'
fails '.DEF 1\n.ORG 0\n.DEF 2' 'address is already used: $0000'
fails '.ORG $FFFF\nLDI X, 1' 'the program does not fit in the memory'
fails '.DEF 1/0' 'division by 0'
fails '.DEF (1' 'missing )'
fails '.DEF "abc' 'missing "'
fails '.DEF 1 2' 'invalid expression'
fails '.DEF 12ab' 'invalid number'
fails '.MAC M1 a\nM1 a\n.CAM\nM1 1' 'macros are nested too deeply'
fails '.MAC M1 a\n.CAM\nM1' 'M1 needs 1 argument(s), not 0'
fails '.MAC M1 a' '.MAC without .CAM'
fails '.INC "none.asm"' 'cannot open file'
fails '.INC "test.asm"' 'files are included too deeply'
fails 'A = B\nB = A\n.DEF A' 'unknown name'
fails '.RUN foo' 'the value of .RUN must be known here'
fails '.ORG foo' 'the value of .ORG must be known here'

echo "$checks checks, $failures failed"
[[ $failures == 0 ]]
