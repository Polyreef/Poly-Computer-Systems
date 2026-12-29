#!/bin/bash
# Checks the manual of Studio08: every name and instruction is in the index, the
# tutorials are complete programs, and there is no mistake in the other examples
cd "$(dirname "$0")/../../.."
export LC_ALL=C
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
failed=0

fail() {
  echo "FAILED: $1"
  failed=1
}

Software/Studio08/Manual/make.sh "$folder/help" || exit 1

cut -c1-28 "$folder/help/Index" | sed 's/ *$//' | sort > "$folder/words"
for file in Common08/common08 Desk08/desk08 DOS08/dos08; do
  sed -nE 's/^([A-Za-z_0-9]+) *=.*/\1/p; s/^\.MAC ([A-Z_0-9]+).*/\1/p' "Software/$file.asm"
done | sort -u > "$folder/names"
for name in NOP JMP JSR RTS RTI NOT SHL SHR SIR GIR STR GTR STM LDM PSH POP INT \
  ADI SUI JEI JLI LDI LDR LSR ADD SUB AND IOR EOR JER JLR UNI; do
  echo "$name"
done >> "$folder/names"
while read -r name; do
  grep -qix "$name" "$folder/words" || fail "$name is not in the manual"
done < "$folder/names"

# The library is next to the programs, the same way as in Studio08
for file in Common08/common08 Desk08/desk08 DOS08/dos08 Apps/document; do
  sed -E 's|\.INC ".*/|.INC "|' "Software/$file.asm" > "$folder/$(basename $file).asm"
done
for topic in Software/Studio08/Manual/*.txt; do
  name=$(basename "$topic" .txt)
  if [[ $name == Tutorial* ]]; then
    sed -n 's/^|//p' "$topic" > "$folder/tutorial.asm"
    build/polyasm "$folder/tutorial.asm" -o "$folder/tutorial.bin" > "$folder/log" 2>&1 ||
      { cat "$folder/log"; fail "$name"; }
    continue
  fi

  # Each example alone. The names that it uses do not have to exist.
  rm -f "$folder"/part_*
  awk -v folder="$folder" '
  /^\|/ { if (!inside) part++; inside = 1; print substr($0, 2) > (folder "/part_" part); next }
  { inside = 0 }' "$topic"
  for part in "$folder"/part_*; do
    [[ -f $part ]] || continue
    if grep -qE '^\.INC "(desk|dos)' "$part"; then
      cp "$part" "$folder/example.asm"
    else
      { echo '.INC "desk08.asm"'; echo '.ORG $5200'; echo 'before_example:'; cat "$part"; } > "$folder/example.asm"
    fi
    build/polyasm "$folder/example.asm" -o "$folder/example.bin" 2>&1 |
      grep "error: " | grep -v "unknown name" > "$folder/log"
    if [[ -s $folder/log ]]; then
      cat "$part" "$folder/log"
      fail "an example in $name"
    fi
  done
done

[[ $failed == 0 ]] && echo "Manual of Studio08: OK"
exit $failed
