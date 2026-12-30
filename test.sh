#!/bin/bash
# Builds and runs every test, or only those that have one of the arguments in
# their names. Only the one of the window needs SDL3, it is skipped without it.
set -e
cd "$(dirname "$0")"

CC=${CC:-cc}
FLAGS="-std=c99 -O2 -Wall -Wpedantic -Wextra"
C080=Components/CPU/C080
G020=Components/GPU/G020
G160=Components/GPU/G160
A040=Components/APU/A040
P08=Machines/P08

./build.sh --tools > /dev/null
mkdir -p build/Tests

# The tests do not depend on each other, so they run at the same time, but not
# more than JOBS. The results are printed in order at the end.
JOBS=${JOBS:-6}
RESULTS=$(mktemp -d)
trap 'rm -rf "$RESULTS"' EXIT
names=()
FILTERS=("$@")

start() { # name, command
  local name=$1
  shift
  if [ ${#FILTERS[@]} -gt 0 ]; then
    local found=
    for filter in "${FILTERS[@]}"; do
      [[ $name == *$filter* ]] && found=1
    done
    [ "$found" ] || return 0
  fi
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
  # A test that hangs is a failure, the longest ones need about 10 seconds
  $CC $FLAGS $2 -o "build/Tests/$1" && timeout "${LIMIT:-90}" "build/Tests/$1" $3
}

run() {
  start "$1" compile_and_run "$@"
}

MACHINE="$P08/src/p08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c $A040/src/a040.c -I $P08/src -I $C080/src -I $G020/src -I $G160/src -I $A040/src -I build/Tests"
Software/API/tests/addresses.sh build/Tests
polyasm=build/Release/Tools/polyasm
$polyasm Software/Library/tests/test_file.A08 -o build/Tests/File.E08 > /dev/null
$polyasm Software/DOS08/tests/big.A08 -o build/Tests/Big.E08 > /dev/null
$polyasm Software/DOS08/tests/run.A08 -o build/Tests/Run.E08 > /dev/null
$polyasm Software/Desk08/Apps/Desktop/desktop.A08 -p -o build/Tests/Desktop.G08 > /dev/null
$polyasm Software/Desk08/Apps/settings.A08 -p -o build/Tests/Settings.G08 > /dev/null

# Disks that start Desk08 from DOS, one with the desktop, the others with Files or
# Demo instead of it. Desk08 is in the main folder here, test_system has the
# installed one.
Tools/PolyDisk/make_disk.sh build/Tests/Desktop.K08 "Software/Desk08/tests/Desktop test.L08" build/Programs
for name in Files Demo; do
  cp build/Tests/Desktop.K08 build/Tests/$name.K08
  build/Release/Tools/polydisk put build/Tests/$name.K08 build/Programs/Desk08/$name.G08 System/Desktop.G08
done

# The slowest ones are the first
run test_file08 "Software/Library/tests/test_file.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" build
DISK="Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src"
for model in 1 2; do
  run test_desk08_$model "Software/Desk08/tests/test_desk08.c $MACHINE" "build $model"
  run test_files_${model}_4 "Software/Desk08/tests/test_files.c $DISK $MACHINE" "build $model 4"
  for part in 1 2 3; do
    run test_files_${model}_$part "Software/Desk08/tests/test_files.c $DISK $MACHINE" "build $model $part"
    run test_apps_${model}_$part "Software/Desk08/tests/test_apps.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2; do
    run test_paint_${model}_$part "Software/Desk08/tests/test_paint.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3 4; do
    run test_more_${model}_$part "Software/Desk08/tests/test_more.c $DISK $MACHINE" "build $model $part"
  done
  for part in 5 6 7 8; do
    run test_system_${model}_$part "Software/Desk08/tests/test_system.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3 4; do
    run test_system_${model}_$part "Software/Desk08/tests/test_system.c $DISK $MACHINE" "build $model $part"
    run test_dos08_${model}_$part "Software/DOS08/tests/test_dos08.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build $model $part"
  done
  for part in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22; do
    run test_office_${model}_$part "Software/Office08/tests/test_office.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3 4 5 6 7; do
    run test_studio_${model}_$part "Software/Studio08/tests/test_studio.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3; do
    run test_command_${model}_$part "Software/DOS08/tests/test_command.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3; do
    run test_tools_${model}_$part "Software/DOS08/tests/test_tools.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3 4; do
    run test_shell_${model}_$part "Software/DOS08/tests/test_shell.c $DISK $MACHINE" "build $model $part"
  done
  for part in 1 2 3; do
    run test_edit_${model}_$part "Software/DOS08/tests/test_edit.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build $model $part"
  done
done
if pkg-config --exists sdl3; then
  # It needs what is next to the emulator, and an empty folder
  mkdir -p build/Tests/Window "$RESULTS/window"
  cp -r build/Release/AUTO.R08 build/Release/Disks build/Tests/Window/
  start test_window bash -c "$CC $FLAGS $P08/tests/test_window.c $P08/src/print.c Tools/PolyDisk/src/fs08.c -I Tools -I Tools/PolyDisk/src $MACHINE $(pkg-config --cflags --libs sdl3) -o build/Tests/Window/test_window && build/Tests/Window/test_window '$RESULTS/window/' 2> /dev/null"
else
  echo "SDL3 is missing, test_window is skipped"
fi
run test_auto "$P08/tests/test_auto.c $MACHINE" build
run test_p08 "$P08/tests/test_p08.c $MACHINE"
run test_c080 "$C080/tests/test_c080.c $C080/src/c080.c -I $C080/src"
run test_g020 "$G020/tests/test_g020.c $G020/src/g020.c -I $G020/src"
run test_g160 "$G160/tests/test_g160.c $G160/src/g160.c -I $G160/src"
run test_a040 "$A040/tests/test_a040.c $A040/src/a040.c -I $A040/src"
start test_api Software/API/tests/test_api.sh
start test_disks Software/API/tests/test_disks.sh
start test_modules Software/Desk08/tests/test_modules.sh
start test_parts Software/Library/tests/test_parts.sh
start test_help Software/Desk08/tests/test_help.sh
start test_manual Software/Studio08/tests/test_manual.sh
start test_polyasm Tools/PolyASM/tests/test_polyasm.sh build/Release/Tools/polyasm
start test_polydisk Tools/PolyDisk/tests/test_polydisk.sh build/Release/Tools/polydisk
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
