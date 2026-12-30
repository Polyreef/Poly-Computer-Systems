#!/bin/bash
# Checks that the disk of an app never brings a part of a system, so installing an app
# cannot change DOS08 or Desk08: test_disks.sh
cd "$(dirname "$0")/../.."
export LC_ALL=C
failed=0

names() { # Where the files of a list go
  awk -F '\t' '$1 == "file" { print $3 } $1 == "folder" || $1 == "files" { print $NF "/" }' "$1"
}
desk08=$(names Desk08/Desk08.L08 | grep '^Desk08/' | grep -v '/$')

while IFS= read -r list; do
  # The systems themselves, and DOS08 can be started from any disk
  [[ $list == Desk08/Desk08.L08 || $list == DOS08/DOS08.L08 || $list == */tests/* ]] && continue
  bad=$(names "$list" | grep -iE '^(DOS|Desk08/System)(/|$)')
  bad+=$(names "$list" | grep -ixF "$desk08")
  bad+=$(grep -P '^boot\t' "$list")
  if [ "$bad" ]; then
    echo "FAILED: $list contains a part of the system:"
    echo "$bad"
    failed=1
  fi
  checked=$((checked + 1))
done < <(find . -name "*.L08" | sed 's|^\./||')

[ "${checked:-0}" -ge 3 ] || { echo "FAILED: the lists of the apps are missing"; failed=1; }
[ $failed = 0 ] && echo "Disks of $checked apps: OK"
exit $failed
