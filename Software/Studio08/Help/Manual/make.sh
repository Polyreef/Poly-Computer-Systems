#!/bin/bash
# Makes the help files of Studio08 in the folder $1: the topics without the lines
# that are only for the index ("! NAME ..."), the list of the words, and Index, see
# help.A08. Stops if a topic has a mistake.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
rm -rf "$1"
mkdir -p "$1"

awk -v out="$1" '
function add(word) {
  if (length(word) > 26) problem("the word is too long")
  if (toupper(word) in known) return
  known[toupper(word)] = 1
  printf "%-28s%-28s%04d   \n", word, topic, line > (out "/unsorted")
}
function problem(text) {
  print FILENAME ":" FNR ": " text > "/dev/stderr"
  failed = 1
  exit
}
FNR == 1 {
  topic = FILENAME
  sub(/\.H08$/, "", topic)
  line = 0
  add(topic)
}
/^!/ {
  count = split($0, words, " ")
  for (i = 2; i <= count; i++) add(words[i])
  next
}
/^= / {
  name = substr($0, 3)
  place = index(name, " - ")
  if (place) {
    count = split(substr(name, 1, place - 1), words, ", ")
    for (i = 1; i <= count; i++) add(words[i])
  } else if (length(name) <= 26) add(name)
}
{
  mark = substr($0, 1, 1)
  if (length($0) - (mark == "=" ? 2 : mark == "|") > 48) problem("the line is too long")
  if (++line > 250) problem("the topic is too long")
  print > (out "/" topic ".H08")
}
END { exit failed }
' *.H08

# Every word is a link in the topic Words, but that would be too long for one
grep -E "^[A-Z._0-9]{2,} |^[a-z]+(_[a-z]+)+ " "$1/unsorted" | cut -c1-28 | sed "s/ *$//" | sort -f |
  awk -v out="$1" '
{
  part = int((NR - 1) / 100) + 1
  file = out "/Words " part ".H08"
  if ((NR - 1) % 100 == 0) {
    print "= Words " part > file
    first[part] = $0
  }
  last[part] = $0
  print "> " $0 > file
}
END {
  print "= Every word" > (out "/Words.H08")
  for (i = 1; i <= part; i++) {
    printf "%s - %s\n> Words %d\n\n", first[i], last[i], i > (out "/Words.H08")
    printf "%-28s%-28s%04d   \n", "Words " i, "Words " i, 0 > (out "/unsorted2")
  }
  printf "%-28s%-28s%04d   \n", "Words", "Words", 0 > (out "/unsorted2")
}'
cat "$1/unsorted" "$1/unsorted2" | sort -f > "$1/Index.X08"
rm "$1/unsorted" "$1/unsorted2"

# The links have to go somewhere
grep -h "^> " "$1"/*.H08 | cut -c3- | sort -u | while read -r link; do
  if ! grep -q "^$link  " "$1/Index.X08"; then
    echo "There is no topic or word for the link: $link" >&2
    exit 1
  fi
done
