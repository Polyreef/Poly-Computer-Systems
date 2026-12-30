#!/bin/bash
# Checks the topics of Help: the lines fit in its window, every link has a topic, and the
# name is not too long for a link
cd "$(dirname "$0")/../.."
export LC_ALL=C
topics=(Desk08/Help/*.H08 "Desk08/More help"/*.H08 Office08/Help/*.H08 Studio08/Help/Tools/*.H08)
failed=0
awk '{
  mark = substr($0, 1, 1)
  if (length($0) - (mark == "=" || mark == ">" ? 2 : mark == "|") > 48) {
    print "FAILED: " FILENAME ":" FNR ": the line is too long"
    failed = 1
  }
}
FNR == 1 && $0 !~ /^= / { print "FAILED: " FILENAME " has no heading"; failed = 1 }
END { exit failed }' "${topics[@]}" || failed=1
while read -r link; do
  if ! printf '%s\n' "${topics[@]}" | grep -q "/$link\.H08$"; then
    echo "FAILED: there is no topic for the link: $link"
    failed=1
  fi
done < <(grep -h "^> " "${topics[@]}" | cut -c3- | sort -u)
for app in ../build/Programs/{Desk08,Office08}/*.G08; do
  name=$(basename "$app" .G08)
  if ! printf '%s\n' "${topics[@]}" | grep -q "/$name\.H08$"; then
    echo "FAILED: $name has no topic"
    failed=1
  fi
done
echo "${#topics[@]} topics"
exit $failed
