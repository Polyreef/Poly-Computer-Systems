#!/bin/bash
# Only one part of an app is in the memory (Library/Desk08/parts.A08), so a part
# cannot use a routine or a variable of another part. The assembler does not know
# this. Also, the labels of a part have to be different from those of the others.
# Another part is only possible with "LDI X, part", "TEXT label", GOTO go_part or
# CALL call_part.
cd "$(dirname "$0")/../../.."

apps=$(grep -rlE '^ *PART [0-9]' --include='*.A08' Software)
[ "$apps" ] || { echo "No app has parts"; exit 1; }
result=0
while IFS= read -r app; do
  # Every line of the program with its part in front of it, "main" is always there
  flat() {
    local folder=${1%/*} line
    while IFS= read -r line || [ "$line" ]; do
      if [[ $line =~ ^[[:space:]]*\.INC[[:space:]]+\"(.*)\" ]]; then
        file=$folder/${BASH_REMATCH[1]}
        # The templates and examples of Studio08 only have the names of the library
        [ -f "$file" ] || file=$(find Software/Library Software/API -name "${file##*/}")
        flat "$file"
      else
        printf '%s\n' "$line"
      fi
    done < "$1"
  }
  flat "$app" | awk -v app="$app" '
    BEGIN { part = "main" }
    /^ *\.ORG PART_AREA$/ { part = 0 }
    /^ *PART [0-9]+/ { part = $2 }
    /^ *\.ORG (PART_AREA \+|APP_END \+|program_end)/ { part = "main" }
    {
      sub(/;.*/, "")
      gsub(/"[^"]*"/, "")
      if (match($0, /^[a-z][a-z0-9_]*:/)) {
        name = substr($0, 1, RLENGTH - 1)
        if (name in home && home[name] != part) {
          print "  " name " is in part " part " and in " home[name]; bad = 1
        }
        home[name] = part
        $0 = substr($0, RLENGTH + 1)
      }
      if ($1 == "TEXT") { # It is only known in the next line what it is for
        text = $2; text_part = number; number = ""
        next
      }
      if (text != "") {
        if ($2 != "go_part" && $2 != "call_part") uses[part, text] = 1
        else there[text] = text_part
        text = ""
      }
      number = $1 == "LDI" && $2 == "X," ? $3 : ""
      count = split($0, words, /[^a-z0-9_@A-Z$]+/)
      for (i = 1; i <= count; i++) {
        if (words[i] ~ /^[a-z][a-z0-9_]*$/) uses[part, words[i]] = 1
      }
    }
    END {
      for (name in there) {
        if (home[name] != there[name]) {
          print "  " name " is not in part " there[name]; bad = 1
        }
      }
      for (use in uses) {
        split(use, u, SUBSEP)
        if (u[2] in home && home[u[2]] != "main" && u[1] != "main" && home[u[2]] != u[1]) {
          print "  part " u[1] " uses " u[2] " of part " home[u[2]]; bad = 1
        }
      }
      print app ": " (bad ? "FAILED" : "OK")
      exit bad
    }' || result=1
done <<< "$apps"
exit $result
