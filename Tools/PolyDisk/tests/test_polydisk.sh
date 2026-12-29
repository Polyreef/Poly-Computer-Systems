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
  cp a.k08 before.k08
  if "$disk" "$@" > output 2>&1; then
    fail "$*: it should not work"
  elif ! grep -qF -- "$message" output; then
    fail "$*: $(cat output)"
  elif ! cmp -s a.k08 before.k08; then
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
: > empty.e08
head -c 100000 /dev/urandom > random
head -c 400000 /dev/zero > big

ok new a.k08 --label "My disk"
ok list a.k08
shows 'Disk "My disk", 354K free'
bad "already exists" new a.k08
bad "Wrong name" new b.k08 --label "Much longer name"
ok new c.k08 --hard
ok list c.k08
shows "10224K free"
ok put c.k08 big Big.W08
ok get c.k08 big.w08 big_2
same big big_2
ok check c.k08

ok put a.k08 note.txt Note.T08
ok put a.k08 empty.e08
ok folder a.k08 "My games"
cp random Random.w08
ok put a.k08 Random.w08 "My games"
ok put a.k08 random "My games/Picture.i08"
ok put a.k08 Random.w08 "my games/"
ok list a.k08
shows "Note.T08              Text                 7"
shows "empty.e08             Program              0"
shows "My games              Folder"
ok list a.k08 "MY GAMES"
shows ".."
shows "Random.w08            Work file       100000"
shows "Picture.i08           Picture         100000"
ok get a.k08 "My games/PICTURE.I08" copy
same random copy
ok get a.k08 empty.e08
ok put a.k08 random note.t08
ok get a.k08 note.t08 copy
same random copy

bad "The disk is full" put a.k08 big Big.W08
bad "File or folder not found" get a.k08 nothing.t08
bad "File or folder not found" put a.k08 random "No folder/random.t08"
bad "Not possible" get a.k08 "My games"
bad "Not possible" put a.k08 random "note.t08/random.t08"
bad "is not a folder" list a.k08 note.t08
bad "The folder is not empty" delete a.k08 "My games"
bad "Wrong name" put a.k08 random "A name with 22 let.T08"
bad "Wrong name" put a.k08 random
bad "Wrong name" put a.k08 random note.txt
bad "Wrong name" put a.k08 random note.108
bad "Wrong name" put a.k08 random note.t80
bad "Wrong name" put a.k08 random .t08
bad "Wrong name" folder a.k08 "Folder.T08"
bad "Wrong name" rename a.k08 note.t08 note
bad "Wrong name" rename a.k08 "My games" "My games.G08"
bad "The name is already used" folder a.k08 "MY GAMES"
bad "The name is already used" rename a.k08 note.t08 empty.E08
bad "cannot be opened" put a.k08 missing.t08
bad "Usage" put a.k08 random --type folder
bad "Usage" unknown a.k08

ok rename a.k08 note.t08 "Random numbers.S08"
ok list a.k08
shows "Random numbers.S08    Sheet           100000"
ok get a.k08 "random numbers.s08" copy
same random copy
ok delete a.k08 "My games/random.w08"
ok delete a.k08 "My games/Picture.I08"
ok delete a.k08 "My games"
ok delete a.k08 "Random numbers.S08"
ok delete a.k08 empty.E08
ok list a.k08
shows "354K free"
ok check a.k08

# System disks: the files and the header are kept
ok put a.k08 note.txt Note.T08
{ head -c 509 /dev/zero; printf '\1\120\10'; } > boot.o08
printf 'CODE' | dd of=boot.o08 conv=notrunc status=none
ok boot a.k08 boot.o08
ok get a.k08 note.t08 copy
same note.txt copy
ok list a.k08
shows "My disk"
head -c 4 a.k08 > start
printf 'CODE' > code
same start code
printf 'X' | dd of=boot.o08 bs=1 seek=480 conv=notrunc status=none
bad "place of the header" boot a.k08 boot.o08
bad "is not a system disk program" boot a.k08 note.txt

# Damage: block 5 belongs to nobody
printf '\377\377' | dd of=a.k08 bs=1 seek=$((8 * 512 + 10)) conv=notrunc status=none
bad "1 used blocks belong to no file" check a.k08
bad "Not an FS08 disk" list note.txt
head -c 368640 /dev/zero > zero.k08
bad "Not an FS08 disk" list zero.k08

echo "$checks checks, $failures failed"
[[ $failures == 0 ]]
