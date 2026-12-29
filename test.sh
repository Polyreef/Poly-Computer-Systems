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
mkdir -p build/tests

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
  $CC $FLAGS $2 -o "build/tests/$1" && timeout "${LIMIT:-90}" "build/tests/$1" $3
}

run() {
  start "$1" compile_and_run "$@"
}

MACHINE="$P08/src/p08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c $A040/src/a040.c -I $P08/src -I $C080/src -I $G020/src -I $G160/src -I $A040/src"
build/polyasm Software/Common08/tests/test_file.asm -o build/tests/test_file.bin > /dev/null
build/polyasm Software/DOS08/tests/big.asm -o build/tests/big.bin > /dev/null

# Disks that start Desk08 from DOS, one with the desktop, the others with Files or
# Demo instead of it. Desk08 is in the main folder here, test_system has the
# installed one.
disk=build/P08/desk08_desktop.img
rm -f $disk
build/polydisk new $disk --label Desk08
build/polydisk boot $disk build/P08/dos08_boot.bin
build/polydisk folder $disk System
build/polydisk put $disk build/P08/desktop.bin System/Desktop
build/polydisk folder $disk Apps
for name in Notepad Settings Snake Demo Paint Files Calculator; do
  build/polydisk put $disk build/P08/${name,,}.bin Apps/$name
done
build/polydisk put $disk "Software/Desk08/Read me.txt" "Read me" --type text
build/polydisk put $disk build/P08/desk08_kernel.bin Desk08
build/polydisk folder $disk DOS
build/polydisk put $disk build/P08/dos08_command.bin DOS/Command
echo "@Desk08" > build/tests/startup.txt
build/polydisk put $disk build/tests/startup.txt Startup --type text
for name in Files Demo; do
  cp $disk build/P08/desk08_${name,,}.img
  build/polydisk put build/P08/desk08_${name,,}.img build/P08/${name,,}.bin System/Desktop
done

# The slowest ones are the first
run test_file "Software/Common08/tests/test_file.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" build
DISK="Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src"
for model in 1 2; do
  run test_desk08_$model "Software/Desk08/tests/test_desk08.c $MACHINE" "build/P08 $model"
  for part in 1 2 3; do
    run test_files_${model}_$part "Software/Desk08/tests/test_files.c $DISK $MACHINE" "build/P08 $model $part"
    run test_apps_${model}_$part "Software/Desk08/tests/test_apps.c $DISK $MACHINE" "build/P08 $model $part"
  done
  for part in 1 2; do
    run test_paint_${model}_$part "Software/Desk08/tests/test_paint.c $DISK $MACHINE" "build/P08 $model $part"
  done
  for part in 1 2 3 4; do
    run test_system_${model}_$part "Software/Desk08/tests/test_system.c $DISK $MACHINE" "build/P08 $model $part"
    run test_dos08_${model}_$part "Software/DOS08/tests/test_dos08.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build/P08 $model $part"
  done
  for part in 1 2 3 4 5 6; do
    run test_office_${model}_$part "Software/Office08/tests/test_office.c $DISK $MACHINE" "build/P08 $model $part"
  done
  for part in 1 2 3 4 5 6 7; do
    run test_studio_${model}_$part "Software/Studio08/tests/test_studio.c $DISK $MACHINE" "build/P08 $model $part"
  done
  for part in 1 2; do
    run test_edit_${model}_$part "Software/DOS08/tests/test_edit.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE" "build/P08 $model $part"
  done
done
if pkg-config --exists sdl3; then
  # It needs the files next to the emulator, and an empty folder
  start test_window bash -c "$CC $FLAGS $P08/tests/test_window.c $P08/src/print.c Tools/PolyDisk/src/fs08.c -I Tools/PolyDisk/src $MACHINE $(pkg-config --cflags --libs sdl3) -o build/P08/test_window && mkdir '$RESULTS/window' && build/P08/test_window '$RESULTS/window/' 2> /dev/null"
else
  echo "SDL3 is missing, test_window is skipped"
fi
run test_auto "$P08/tests/test_auto.c $MACHINE" build/P08
run test_p08 "$P08/tests/test_p08.c $MACHINE"
run test_c080 "$C080/tests/test_c080.c $C080/src/c080.c -I $C080/src"
run test_g020 "$G020/tests/test_g020.c $G020/src/g020.c -I $G020/src"
run test_g160 "$G160/tests/test_g160.c $G160/src/g160.c -I $G160/src"
run test_a040 "$A040/tests/test_a040.c $A040/src/a040.c -I $A040/src"
start test_manual Software/Studio08/tests/test_manual.sh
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
