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

Software/Studio08/Help/Manual/make.sh "$folder/help" || exit 1

cut -c1-28 "$folder/help/Index.X08" | sed 's/ *$//' | sort > "$folder/words"
for file in API/versions API/common08 API/system08 API/desk08 API/dos08; do
  sed -nE 's/^([A-Za-z_0-9]+) *=.*/\1/p; s/^\.MAC ([A-Z_0-9]+).*/\1/p' "Software/$file.A08"
done | sort -u > "$folder/names"
for name in NOP JMP JSR RTS RTI NOT SHL SHR SIR GIR STR GTR STM LDM PSH POP INT \
  ADI SUI JEI JLI LDI LDR LSR ADD SUB AND IOR EOR JER JLR UNI; do
  echo "$name"
done >> "$folder/names"
while read -r name; do
  grep -qix "$name" "$folder/words" || fail "$name is not in the manual"
done < "$folder/names"

# The library is next to the programs, the same way as in Studio08
for file in API/versions API/common08 API/system08 API/desk08 API/dos08 Library/Desk08/document Library/General/types \
  Library/Desk08/macros08 Library/General/decimal_names; do
  sed -E 's|\.INC ".*/|.INC "|' "Software/$file.A08" > "$folder/$(basename $file).A08"
done
for topic in Software/Studio08/Help/Manual/*.H08; do
  name=$(basename "$topic" .H08)
  # Tutorial 5 is about a template, and 6 continues one
  if [[ $name == Tutorial* && $name != "Tutorial 5" ]]; then
    : > "$folder/tutorial.A08"
    [[ $name == "Tutorial 6" ]] && sed '/APP_BEGIN/q' Software/Studio08/Templates/Empty.A08 > "$folder/tutorial.A08"
    sed -n 's/^|//p' "$topic" >> "$folder/tutorial.A08"
    build/Release/Tools/polyasm "$folder/tutorial.A08" -o "$folder/tutorial.M08" > "$folder/log" 2>&1 ||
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
      cp "$part" "$folder/example.A08"
    else
      { echo '.INC "macros08.A08"'; echo '.ORG $5200'; echo 'before_example:'; cat "$part"; } > "$folder/example.A08"
    fi
    build/Release/Tools/polyasm "$folder/example.A08" -o "$folder/example.M08" 2>&1 |
      grep "error: " | grep -v "unknown name" > "$folder/log"
    if [[ -s $folder/log ]]; then
      cat "$part" "$folder/log"
      fail "an example in $name"
    fi
  done
done

[[ $failed == 0 ]] && echo "Manual of Studio08: OK"
exit $failed
