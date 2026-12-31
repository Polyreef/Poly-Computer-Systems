#!/bin/bash
# Makes addresses.h with the addresses that the C tests look at, written there
# as ADDRESS(program, name): addresses.sh FOLDER
#
# If more products have a program with this name, it is studio08_help, for example.
#
# A program with its names after it is assembled for this, the addresses are the
# last bytes. An app with parts can fill the memory until its end, so its names are
# before it. FOLDER is build/Tests.
set -e
cd "$(dirname "$0")/../../.."
folder=$1
wanted=$(cat Software/*/tests/*.[ch] | tr -d '\n' | grep -oE 'ADDRESS\([a-z0-9_]+, *[a-z0-9_]+\)' |
  sed -E 's/ADDRESS\((.*), *(.*)\)/\1 \2/' | sort -u)

{
  echo "/* Made by addresses.sh */"
  echo "#define ADDRESS(program, name) address_##program##__##name"
  echo "enum {"
  for program in $(cut -d ' ' -f 1 <<< "$wanted" | uniq); do
    # Modules can have the same name, but only a program has one of these
    folder_of=
    [[ $program == *08_* ]] && folder_of=$(find Software -maxdepth 1 -iname "${program%%_*}")
    source=$(find "${folder_of:-Software}" -name "${program#*08_}.A08" -not -path "*/tests/*" -print0 |
      xargs -0 grep -lE '^\.INC "main\.A08"|^ +(APP|DOS_PROGRAM|DOS_SYSTEM) |^ *(DOS_PROGRAM|DOS_SYSTEM|APP|\.ORG (MAIN_RAM|BOOT_AREA|\$0000))\b' || true)
    if [ "$(wc -l <<< "$source")" != 1 ] || [ ! "$source" ]; then
      echo "addresses.sh: which program is $program?" >&2
      exit 1
    fi
    mapfile -t names < <(sed -n "s/^$program //p" <<< "$wanted")
    from=tail
    main="$(dirname "$source")/main.A08" # Of a program with more than one target
    [ -e "$main" ] || main=$source
    grep -q '^ *PART [0-9]' "$source" "$main" && from=head
    {
      [ $from = head ] || echo ".INC \"$PWD/$source\""
      [ $from = tail ] || echo "  .ORG \$5000"
      for name in "${names[@]}"; do
        echo "  .DEF $name >> 8, $name & \$FF"
      done
      [ $from = tail ] || echo ".INC \"$PWD/$source\""
    } > "$folder/names_$program.A08"
    build/Release/Tools/polyasm "$folder/names_$program.A08" -o "$folder/names_$program.E08" > /dev/null
    bytes=($($from -c $((${#names[@]} * 2)) "$folder/names_$program.E08" | od -An -v -tx1))
    for i in "${!names[@]}"; do
      echo "  address_${program}__${names[$i]} = 0x${bytes[$((i * 2))]}${bytes[$((i * 2 + 1))]},"
    done
  done
  echo "};"
} > "$folder/addresses.h"
