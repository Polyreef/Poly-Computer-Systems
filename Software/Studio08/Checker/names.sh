#!/bin/bash
# Makes two files in the folder $1 about the names that a program can use. They are made
# from the sources: the folder API, the library of Studio08, and the manual.
#
# Names.X08 is for completing and explaining names in Studio. The first sector has a
# character for each letter from A to Z, then for the other names, and for the end:
# 32 + the sector where they start. The sectors have lines, sorted, without the size of the letters:
#
#   NAME tab what it is
#
# The names with another first letter are in another sector, the free space before
# that is full of empty lines.
#
# Codes.X08 is for Checker, it has a line for each name that does something: NAME, a
# space and its code.
#
#   S       A service, then X or Y if X or Y:Z has a result, e if nothing continues
#           after it
#   I, M    An instruction, a macro: a letter for each parameter, r: a register that
#           it reads, w: writes, b: both, v: a value. Then a - and what else happens:
#           1, 2, 3: it needs X, Y, Z, M, N, X, Y, Z: it changes this register, or
#           m, n, x, y, z if that is its result, a: reads or writes at M:N + O,
#           j: jumps, c: calls a routine, i: uses a service, e: nothing continues
#           after it, o: it does not need O to be 0
#   D       A macro that makes data
set -e
cd "$(dirname "$0")/../.."
export LC_ALL=C

# The files of the library, common08.A08 has the first macros
library=$(sed -n 's/^file\t\.\.\/\(.*\)\tDesk08\/Studio\/Library\/.*/\1/p' "Studio08/Studio08 library.L08" |
  grep -v "^API/")

awk -F '\t' -v codes_file="$1/Codes.X08" '
function trim(text) {
  gsub(/^[ \t]+|[ \t]+$/, "", text)
  return text
}
function add(name, code, hint) {
  gsub(/[ \t]+/, " ", hint)
  hint = trim(hint)
  if (length(hint) > 150) {
    hint = substr(hint, 1, 150)
    if (match(hint, /.*\. /)) hint = substr(hint, 1, RLENGTH - 1)
    else sub(/ [^ ]*$/, "...", hint)
  }
  if (!(name in known) && length(name) <= 20) {
    known[name] = 1
    print (name ~ /^\./ ? "~" : "") toupper(name) "\t" name "\t" hint
    if (code !~ /^[KL]/) print name " " code > codes_file
  }
}
# What a line in a macro does, for the code
function effect(text,   place, op, list, count, i, c, value, code, more) {
  text = trim(text)
  place = index(text, " ")
  op = place ? substr(text, 1, place - 1) : text
  count = place ? split(substr(text, place + 1), list, ",") : 0
  if (op == ".DEF") { data = 1; return }
  if (op == ".ORG") changes["e"] = 1
  if (!(op in codes) || op ~ /^\./) return
  code = codes[op]
  if (code == "D") { data = 1; return }
  place = index(code, "-")
  more = substr(code, place + 1)
  for (i = 1; i < place; i++) {
    c = substr(code, i, 1)
    value = trim(list[i])
    if (value in params) {
      if (c != "v") {
        if (!(value in uses)) uses[value] = c
        else if (uses[value] == "r" && c != "r") uses[value] = "b"
      }
    } else if (value == "O" && c == "w") {
      if (!uses_o) changes["o"] = 1 # It sets O itself
    } else if (c != "v" && value ~ /^[MNXYZ]$/) {
      if (c != "w" && value ~ /[XYZ]/ && !(value in changes))
        changes[index("XYZ", value)] = 1
      if (c != "r") changes[value] = 1
    }
  }
  for (i = 1; i <= length(more); i++) {
    c = substr(more, i, 1)
    if (c ~ /[mnxyz]/) c = toupper(c)
    if (c ~ /[acji]/) uses_o = 1
    if (c !~ /[123]/ || !(substr("XYZ", c, 1) in changes)) changes[c] = 1
  }
}
function end_macro(   i, value, code, text, all) {
  code = ""
  for (i = 1; i <= param_count; i++)
    code = code (param[i] in uses ? uses[param[i]] : "v")
  code = code "-"
  text = ""
  split("M N X Y Z a j c i e 1 2 3 o", all, " ")
  for (i = 1; i <= 14; i++) if (all[i] in changes) {
    value = all[i]
    if (about ~ (i < 3 ? "M:N = " : i == 3 ? "X = " : i < 6 ? "Y:Z = " : "!")) value = tolower(value)
    code = code value
    if (i < 6 && !(about ~ /no register changes/ && i > 2)) text = text (text ? ", " : "") all[i]
  }
  if (data) code = "D"
  if (about ~ /no register changes/) code = "v-MN"
  codes[macro] = code
  if (code ~ /-.*[ci]/) text = "everything"
  add(macro, code == "D" ? code : "M" code, macro_params (macro_params ? ": " : "") \
    (about ? about ". " : "") (data || !text ? "" : "Changes " text "."))
  macro = ""
}
function instructions(names, form, code,   list, count, i) {
  count = split(names, list, " ")
  for (i = 1; i <= count; i++) {
    codes[list[i]] = code
    forms[list[i]] = form
  }
}
BEGIN {
  instructions("LDI", "reg, value", "wv-")
  instructions("ADI SUI", "reg, value", "bv-")
  instructions("LDR", "reg, reg", "wr-")
  instructions("LSR", "reg, reg", "bb-")
  instructions("ADD SUB AND IOR EOR", "reg, reg", "br-")
  instructions("NOT SHL SHR", "reg", "b-")
  instructions("LDM", "reg", "w-a")
  instructions("STM", "reg", "r-a")
  instructions("PSH SIR STR", "reg", "r-")
  instructions("POP GIR GTR", "reg", "w-")
  instructions("JEI JLI", "reg, value", "rv-j")
  instructions("JER JLR", "reg, reg", "rr-j")
  instructions("JMP", "", "-je")
  instructions("JSR", "", "-jc")
  instructions("INT", "service", "v-i")
  instructions("RTS RTI", "", "-e")
  instructions("NOP UNI", "", "-")
}
FNR == 1 { about = ""; file = FILENAME; sub(/.*\//, "", file); services = 0 }

# The instructions of the manual: "= LDI - Register = value"
FILENAME ~ /H08$/ {
  if (sub(/^= /, "") && (place = index($0, " - "))) {
    count = split(substr($0, 1, place - 1), list, ", ")
    for (i = 1; i <= count; i++)
      if (list[i] ~ /^\./) add(list[i], "K", substr($0, place + 3))
      else if (list[i] in codes) add(list[i], "I" codes[list[i]], \
        forms[list[i]] (forms[list[i]] ? ": " : "") substr($0, place + 3))
  }
  next
}

# The names with a comment that goes on in the next line
later && /^ +; / {
  later_hint = later_hint " " trim(substr($0, index($0, "; ") + 2))
  next
}
later { add(later, later_code, later_hint); later = "" }

/^;[-=]/ || /^$/ {
  if (/^;/) services = /services|Services|Programs -|Files -/
  about = ""
  next
}
/^;/ {
  about = trim(about " " trim(substr($0, 2)))
  next
}
/^\.MAC / {
  split("", params); split("", uses); split("", changes); split("", param)
  data = 0
  uses_o = 0
  text = trim(substr($0, 6))
  sub(/ *;.*/, "", text)
  place = index(text " ", " ")
  macro = substr(text, 1, place - 1)
  macro_params = trim(substr(text, place))
  param_count = split(macro_params, param, ",")
  for (i = 1; i <= param_count; i++) {
    param[i] = trim(param[i])
    params[param[i]] = 1
  }
  sub(/[.]$/, "", about)
  next
}
/^\.CAM/ { end_macro(); about = ""; next }
macro { text = $0; if (text !~ /"/) sub(/;.*/, "", text); effect(text); next }

# NAME = value ; Comment
/^[A-Za-z][A-Za-z0-9_]* *= / {
  place = index($0, "=")
  name = trim(substr($0, 1, place - 1))
  text = trim(substr($0, place + 1))
  comment = ""
  if ((place = index(text, "; ")) > 0) {
    comment = substr(text, place + 2)
    text = trim(substr(text, 1, place - 1))
  }
  if (file == "common08.A08" || file == "system08.A08" || file == "desk08.A08")
    if (services && text ~ /^\$[0-9A-F][0-9A-F]$/) {
      later_code = "S"
      if (name ~ /^(FILE|FOLDER|DOS)_|^RUN$/ ||
          comment ~ /X = |X is 0|X is 1|in X$|as ASK|as WAIT/) later_code = "SX"
      if (comment ~ /Y:Z = |in Y:Z|Y = row|X = event|as WAIT/) later_code = "SXY"
      if (name ~ /^DOS_(EXIT|START|RUN)$|^RUN$/) later_code = "SXe"
      later = name
      later_hint = "INT: " comment
      next
    }
  if (FILENAME ~ /^API/) {
    later = name
    later_code = "K"
    later_hint = "= " text (comment ? ": " comment : "")
  }
  next
}
# A routine of the library, with something about it before it or after it
FILENAME ~ /^Library/ && /^[a-z][a-z0-9_]*:/ {
  place = index($0, ":")
  comment = index($0, "; ") ? substr($0, index($0, "; ") + 2) : about
  if (comment && $0 !~ /"/) add(substr($0, 1, place - 1), "L", file ": " comment)
  about = ""
  next
}
{ about = "" }
' Studio08/Help/Manual/Instructions.H08 Studio08/Help/Manual/Directives.H08 \
  API/common08.A08 API/system08.A08 \
  API/versions.A08 API/desk08.A08 API/dos08.A08 $library Library/Desk08/macros08.A08 |
  sort -t "$(printf '\t')" -k1,1 | cut -f2- |
  awk '
# Sectors of 512 bytes, a line is in only one of them
function next_sector() {
  while (used % 512) { text = text "\n"; used++ }
}
{
  letter = index("ABCDEFGHIJKLMNOPQRSTUVWXYZ", toupper(substr($0, 1, 1)))
  if (!letter) letter = 27
  while (last < letter) { next_sector(); start[++last] = used / 512 + 1 }
  size = length($0) + 1
  if (used % 512 + size > 512) next_sector()
  text = text $0 "\n"
  used += size
}
END {
  next_sector()
  while (last < 28) start[++last] = used / 512 + 1
  for (i = 1; i <= 28; i++) printf "%c", 32 + start[i]
  for (i = 28; i < 511; i++) printf " "
  printf "\n%s", text
}' > "$1/Names.X08"
