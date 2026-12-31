#!/bin/bash
# Checks that programs only use the API: no private names of the systems, no
# addresses in their memory, and no numbers instead of the names of the services
cd "$(dirname "$0")/../.."
export LC_ALL=C
failed=0

report() { # Lines of grep, what is wrong
  if [ "$1" ]; then
    echo "FAILED: $2"
    echo "$1"
    failed=1
  fi
}

# Every program: the systems themselves, and the BIOS, are the only exceptions
programs=$(find Desk08/Apps Desk08/Setup Office08 Studio08 Library Examples DOS08/Programs \
  DOS08/Setup -name "*.A08" | grep -v "/tests/")

# These make or repair disks without the services, so they contain the file
# routines, and need the memory for them
disk_tools="DOS08/Programs/format.A08 DOS08/Setup/setup.A08 Studio08/Maker/maker.A08"
state=$(sed -nE 's/^([A-Za-z_0-9]+) *=.*/\1/p' DOS08/System/state.A08 | paste -sd "|")
others=$(echo "$programs" | grep -vxF "$(tr ' ' '\n' <<< "$disk_tools")" | grep -v "Library/Files/f\|Library/Files/FS08/")

IFS=$'\n'
code() { # Without comments and texts
  for file in $1; do
    sed -E 's/"([^"\\]|\\.)*"//g; s/;.*//; s|^|'"$file"': |' "$file"
  done
}
report "$(code "$others" | grep -wE "$state")" "the private memory of DOS08 is used"
report "$(code "$others" | grep -E 'file_data')" "FILE_... has names for this"
report "$(code "$programs" | grep -E '\$[EF][0-9A-F]{3}\b' | grep -v 'Shared/store\|store_bytes.A08: STORE_SIZE\|\$FFFF')" \
  "an address in the memory of the systems"
# The debugger and the profiler put a part of themselves there, with KEEP_VECTOR, and app_setup is a
# program for DOS
report "$(code "$programs" | grep '^Desk08/Apps\|^Office08\|^Studio08\|^Library/Desk08' |
  grep -E '\$(4[0-9A-F]{3}|5[01][0-9A-F]{2})\b' | grep -v '^Studio08/Debugger/target_app.A08\|^Studio08/Profiler/stub.A08\|^Studio08/Maker/app_setup.A08')" \
  "an address in the memory of Desk08"
report "$(code "$programs" | grep -E '\bINT +[$0-9]')" "a service without its name"
# The desktop and Files are parts of Desk08
report "$(grep -lE '\.INC ".*System/' $others | \
  grep -v "Desk08/Apps/Desktop/\|Desk08/Apps/Files/")" "a part of a system is included"

[ $failed = 0 ] && echo "API: OK"
exit $failed
