#!/bin/bash
# Builds and runs every test, SDL3 is not needed
set -e
cd "$(dirname "$0")"

CC=${CC:-cc}
FLAGS="-std=c99 -O2 -Wall -Wpedantic -Wextra"
C080=Components/CPU/C080
G020=Components/GPU/G020
G160=Components/GPU/G160
P08=Machines/P08

./build.sh --tools > /dev/null
mkdir -p build/tests

run() { # name, sources and flags, arguments
  echo "$1:"
  $CC $FLAGS $2 -o "build/tests/$1"
  "build/tests/$1" $3
}

run test_c080 "$C080/tests/test_c080.c $C080/src/c080.c -I $C080/src"
run test_g020 "$G020/tests/test_g020.c $G020/src/g020.c -I $G020/src"
run test_g160 "$G160/tests/test_g160.c $G160/src/g160.c -I $G160/src"

echo "test_polyasm:"
Tools/PolyASM/tests/test_polyasm.sh build/polyasm

echo "test_polydisk:"
Tools/PolyDisk/tests/test_polydisk.sh build/polydisk

MACHINE="$P08/src/p08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c -I $P08/src -I $C080/src -I $G020/src -I $G160/src"
run test_p08 "$P08/tests/test_p08.c $MACHINE"
run test_auto "$P08/tests/test_auto.c $MACHINE" build/P08

build/polyasm Software/Common08/tests/test_file.asm -o build/tests/test_file.bin > /dev/null
run test_file "Software/Common08/tests/test_file.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" build
