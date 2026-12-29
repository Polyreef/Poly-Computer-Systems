#!/bin/bash
# Makes a disk image from a list: make_disk.sh IMAGE.K08 LIST.L08 PROGRAMS
#
# The lines of the list, their parts are separated by tabs:
#
#   label    TEXT
#   boot     FILE        System disk with this program, .O08
#   folder   NAME
#   file     FILE NAME   Copies a file, also with a new name
#   files    FOLDER NAME Copies every file of a folder to another one
#
# A file that starts with @ is in the folder PROGRAMS, where build.sh puts the
# programs. The others are relative to the list.
set -e
image=$1
base=$(dirname "$2")
programs=$3
polydisk=${POLYDISK:-build/Release/Tools/polydisk}

place() {
  if [[ $1 == @* ]]; then echo "$programs/${1#@}"; else echo "$base/$1"; fi
}

while IFS=$'\t' read -r what from to; do
  case $what in
    '' | '#'*) ;;
    label)
      rm -f "$image"
      "$polydisk" new "$image" --label "$from" ;;
    boot) "$polydisk" boot "$image" "$(place "$from")" ;;
    folder) "$polydisk" folder "$image" "$from" ;;
    file) "$polydisk" put "$image" "$(place "$from")" "$to" ;;
    files)
      for file in "$(place "$from")"/*; do
        "$polydisk" put "$image" "$file" "$to"
      done ;;
    *)
      echo "$2: unknown line: $what" >&2
      exit 1 ;;
  esac
done < "$2"
