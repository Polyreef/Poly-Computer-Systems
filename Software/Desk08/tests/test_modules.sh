#!/bin/bash
# Checks the modules of Desk08: they are not always in the memory, so their names can
# only be used inside them, or with MODULE. The start code is only there once, nothing
# else can use it.
cd "$(dirname "$0")/../System"
export LC_ALL=C
failed=0

code() { sed -E 's/"([^"\\]|\\.)*"//g; s/;.*//' "$@"; }
names() { code "$1" | sed -nE 's/^([a-z][a-z_0-9]*):.*/\1/p'; }
start=$(ls Start/*.A08)
modules=$(ls Modules/*.A08 | grep -v "Modules/modules.A08")
all=$(find . -name "*.A08" | sed 's|^\./||')

check() { # File with the names, files that cannot use them
  local file=$1 name
  shift
  for name in $(names "$file"); do
    # .INC is not a use, and MODULE is the right way
    # @name is another label, and PICK_... finds the copy that Modules/folder.A08 made
    if grep -nHE "(^|[^@a-z_0-9])$name\b" "$@" | sed 's/;.*//' | grep -E ":[0-9]+:.*\b$name\b" |
      grep -vE "\.INC|:  MODULE [A-Z_]+, $name *$|:  PICK_[A-Z]+ "; then
      echo "FAILED: $name is in $file, that is not always in the memory"
      failed=1
    fi
  done
}

for file in $modules; do
  check "$file" $(grep -vxF "$file" <<< "$all")
done
for file in $start; do
  # kernel.A08 goes to kernel_start, the texts in texts.A08 have other names after
  # they are copied
  [ "$file" = Start/texts.A08 ] && continue
  check "$file" $(grep -v "^Start/\|^kernel.A08" <<< "$all")
done

[ "$(wc -w <<< "$modules")" -ge 3 ] || { echo "FAILED: the modules are missing"; failed=1; }
[ $failed = 0 ] && echo "Modules of Desk08: OK"
exit $failed
