#!/bin/bash
# Tests PolyDisk. Usage: test_polydisk.sh path/to/polydisk

disk=$(realpath "$1")
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cd "$folder" || exit 1
checks=0
failures=0

fail() {
  failures=$((failures + 1))
  echo "FAIL $1"
}

ok() { # The command must work
  checks=$((checks + 1))
  "$disk" "$@" > output 2>&1 || fail "$*: $(cat output)"
}

bad() { # Expected message, the command must fail and keep the disk
  local message=$1
  shift
  checks=$((checks + 1))
  cp a.img before.img
  if "$disk" "$@" > output 2>&1; then
    fail "$*: it should not work"
  elif ! grep -qF -- "$message" output; then
    fail "$*: $(cat output)"
  elif ! cmp -s a.img before.img; then
    fail "$*: the disk has changed"
  fi
}

shows() { # Expected text in the output of the last command
  checks=$((checks + 1))
  grep -qF -- "$1" output || fail "\"$1\" is missing: $(cat output)"
}

same() {
  checks=$((checks + 1))
  cmp -s "$1" "$2" || fail "$1 and $2 are different"
}

printf 'Hello!\n' > note.txt
: > empty.bin
head -c 100000 /dev/urandom > random
head -c 400000 /dev/zero > big

ok new a.img --label "My disk"
ok list a.img
shows 'Disk "My disk", 354K free'
bad "already exists" new a.img
bad "Wrong name" new b.img --label "Much longer name"
ok new c.img --hard
ok list c.img
shows "10224K free"
ok put c.img big
ok get c.img big big_2
same big big_2
ok check c.img

ok put a.img note.txt
ok put a.img empty.bin
ok folder a.img "My games"
ok put a.img random "My games"
ok put a.img random "My games/Picture" --type picture
ok put a.img random "my games/"
ok list a.img
shows "note.txt              Text            7"
shows "empty.bin             Program         0"
shows "My games              Folder"
ok list a.img "MY GAMES"
shows ".."
shows "random                Data       100000"
shows "Picture               Picture    100000"
ok get a.img "My games/PICTURE" copy
same random copy
ok get a.img empty.bin
ok put a.img random note.txt
ok get a.img note.txt copy
same random copy

bad "The disk is full" put a.img big
bad "File or folder not found" get a.img nothing
bad "File or folder not found" put a.img random "No folder/random"
bad "Not possible" get a.img "My games"
bad "Not possible" put a.img random "note.txt/random"
bad "is not a folder" list a.img note.txt
bad "The folder is not empty" delete a.img "My games"
bad "Wrong name" put a.img random "A name with 22 letters"
bad "The name is already used" folder a.img NOTE.TXT
bad "The name is already used" rename a.img note.txt "my games"
bad "cannot be opened" put a.img missing
bad "Usage" put a.img random --type folder
bad "Usage" unknown a.img

ok rename a.img note.txt "Random numbers"
ok get a.img "random numbers" copy
same random copy
ok delete a.img "My games/random"
ok delete a.img "My games/Picture"
ok delete a.img "My games"
ok delete a.img "Random numbers"
ok delete a.img empty.bin
ok list a.img
shows "354K free"
ok check a.img

# System disks: the files and the header are kept
ok put a.img note.txt
{ head -c 509 /dev/zero; printf '\1\120\10'; } > boot.bin
printf 'CODE' | dd of=boot.bin conv=notrunc status=none
ok boot a.img boot.bin
ok get a.img note.txt copy
same note.txt copy
ok list a.img
shows "My disk"
head -c 4 a.img > start
printf 'CODE' > code
same start code
printf 'X' | dd of=boot.bin bs=1 seek=480 conv=notrunc status=none
bad "place of the header" boot a.img boot.bin
bad "is not a system disk program" boot a.img note.txt

# Damage: block 5 belongs to nobody
printf '\377\377' | dd of=a.img bs=1 seek=$((8 * 512 + 10)) conv=notrunc status=none
bad "1 used blocks belong to no file" check a.img
bad "Not an FS08 disk" list note.txt
head -c 368640 /dev/zero > zero.img
bad "Not an FS08 disk" list zero.img

echo "$checks checks, $failures failed"
[[ $failures == 0 ]]
