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

# The tests do not depend on each other, so they run at the same time, but not
# more than JOBS. The results are printed in order at the end.
JOBS=${JOBS:-6}
RESULTS=$(mktemp -d)
trap 'rm -rf "$RESULTS"' EXIT
names=()

start() { # name, command
  local name=$1
  shift
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do
    wait -n || true
  done
  names+=("$name")
  (
    if "$@" > "$RESULTS/$name.txt" 2>&1; then
      touch "$RESULTS/$name.ok"
    fi
  ) &
}

compile_and_run() { # name, sources and flags, arguments
  $CC $FLAGS $2 -o "build/tests/$1" && "build/tests/$1" $3
}

run() {
  start "$1" compile_and_run "$@"
}

MACHINE="$P08/src/p08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c -I $P08/src -I $C080/src -I $G020/src -I $G160/src"
build/polyasm Software/Common08/tests/test_file.asm -o build/tests/test_file.bin > /dev/null

# Disks without the installation: one starts the desktop, the other the demo
cp build/P08/desk08.img build/P08/desk08_desktop.img
build/polydisk delete build/P08/desk08_desktop.img System/Setup
cp build/P08/desk08_desktop.img build/P08/desk08_demo.img
build/polydisk delete build/P08/desk08_demo.img System/Desktop
build/polydisk put build/P08/desk08_demo.img build/P08/demo.bin System/Desktop

# The slowest ones are the first
run test_file "Software/Common08/tests/test_file.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" build
for model in 1 2; do
  run test_desk08_$model "Software/Desk08/tests/test_desk08.c $MACHINE" "build/P08 $model"
  for part in 1 2 3; do
    run test_desktop_${model}_$part "Software/Desk08/tests/test_desktop.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build/P08 $model $part"
  done
  for part in 1 2 3; do
    run test_setup_${model}_$part "Software/Desk08/tests/test_setup.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build/P08 $model $part"
    run test_apps_${model}_$part "Software/Desk08/tests/test_apps.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build/P08 $model $part"
  done
done
run test_auto "$P08/tests/test_auto.c $MACHINE" build/P08
run test_p08 "$P08/tests/test_p08.c $MACHINE"
run test_c080 "$C080/tests/test_c080.c $C080/src/c080.c -I $C080/src"
run test_g020 "$G020/tests/test_g020.c $G020/src/g020.c -I $G020/src"
run test_g160 "$G160/tests/test_g160.c $G160/src/g160.c -I $G160/src"
start test_polyasm Tools/PolyASM/tests/test_polyasm.sh build/polyasm
start test_polydisk Tools/PolyDisk/tests/test_polydisk.sh build/polydisk
wait

failed=0
for name in "${names[@]}"; do
  echo "$name:"
  cat "$RESULTS/$name.txt"
  if [ ! -f "$RESULTS/$name.ok" ]; then
    echo "FAILED: $name"
    failed=1
  fi
done
exit $failed
