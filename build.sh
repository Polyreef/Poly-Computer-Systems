#!/bin/bash
# Builds everything into build/:
#
#   Release    What the users get: the emulator, the disks, tools, documents
#   Programs   Every program of the P08 alone, the disks are made from them
#   Demos      Test screens of the graphics chips
#
# build.sh --tools does not make the emulator and the demos, so it does not need
# SDL3.
set -e
cd "$(dirname "$0")"

VERSION=$(sed -n 's/^#define POLY_VERSION "\(.*\)"/\1/p' Tools/version.h)
CC=${CC:-cc}
FLAGS="-std=c99 -O2 -Wall -Wpedantic -Wextra"
C080=Components/CPU/C080
G020=Components/GPU/G020
G160=Components/GPU/G160
A040=Components/APU/A040
P08=Machines/P08

release=build/Release
programs=build/Programs
rm -rf $programs
mkdir -p $release/Disks/Examples $release/Tools $release/Documents $programs

# Tools
$CC $FLAGS -I Tools Tools/PolyASM/src/polyasm.c -o $release/Tools/polyasm
$CC $FLAGS -I Tools Tools/PolyDisk/src/polydisk.c Tools/PolyDisk/src/fs08.c -o $release/Tools/polydisk
$CC $FLAGS -I Tools Tools/PolyWords/src/polywords.c -o $release/Tools/polywords

# Programs of the P08
assemble() { # Folder in Software, then: program=source without .A08
  local product=$1 pair
  shift
  mkdir -p "$programs/$product"
  for pair in "$@"; do
    $release/Tools/polyasm "Software/$product/${pair#*=}.A08" -o "$programs/$product/${pair%%=*}"
  done
}

assemble AUTO AUTO.R08=auto

assemble DOS08 Boot.O08=System/boot Command.E08=Command/command Setup.E08=Setup/setup \
  Format.E08=Programs/format Sys.E08=Programs/sys Edit.E08=Programs/edit \
  Install.E08=Programs/install Chkdsk.E08=Programs/chkdsk Deltree.E08=Programs/deltree \
  Diskcopy.E08=Programs/diskcopy Find.E08=Programs/find Help.E08=Programs/help \
  Label.E08=Programs/label More.E08=Programs/more Print.E08=Programs/print \
  Sort.E08=Programs/sort Tree.E08=Programs/tree Xcopy.E08=Programs/xcopy \
  Shell.E08=Programs/Shell/shell

assemble Desk08 Desk08.E08=System/kernel Setup.E08=Setup/setup Desktop.G08=Apps/Desktop/desktop \
  Files.G08=Apps/Files/files Notepad.G08=Apps/notepad Paint.G08=Apps/Paint/paint \
  Calculator.G08=Apps/calculator Settings.G08=Apps/settings Snake.G08=Apps/snake \
  Demo.G08=Apps/demo Help.G08=Apps/help "Disk tools.G08=Apps/disktools" Music.G08=Apps/music Mines.G08=Apps/mines Solitaire.G08=Apps/solitaire

assemble Office08 Write.G08=Write/write Sheet.G08=Sheet/sheet Slides.G08=Slides/slides \
  Cards.G08=Cards/cards Setup.E08=Setup/setup
$release/Tools/polywords Software/Office08/Write/Dictionary/English.txt $programs/Office08/English.Y08

assemble Studio08 Studio.G08=Studio/studio Builder.G08=Builder/builder \
  Debugger.G08=Debugger/debugger "DOS debugger.G08=Debugger/dos_debugger" Designer.G08=Designer/designer \
  "Icon editor.G08=Icons/icons" "Sound editor.G08=Sounds/sounds" "Tune editor.G08=Tunes/tunes" Viewer.G08=Viewer/viewer \
  Profiler.G08=Profiler/profiler \
  Checker.G08=Checker/checker "Disk maker.G08=Maker/maker" "App setup.E08=Maker/app_setup" Help.G08=Help/help \
  Setup.E08=Setup/setup

manual=Software/Studio08/Help/Manual
$manual/make.sh "$PWD/$programs/Studio08/Help"
Software/Studio08/Checker/names.sh "$PWD/$programs/Studio08"
sed -n 's/^|//p' "$manual/Tutorial 2.H08" > $programs/Studio08/Ball.A08
sed -n 's/^|//p' "$manual/Tutorial 4.H08" > $programs/Studio08/Guess.A08

# Examples without DOS: they are the start of a disk
for source in Software/Examples/*.A08; do
  name=$(basename "$source" .A08)
  assemble Examples ${name^}.O08=$name
  cp $programs/Examples/${name^}.O08 $release/Disks/Examples/${name^}.K08
  truncate -s 368640 $release/Disks/Examples/${name^}.K08
done

# The release: the ROM, the disks and the documents
cp $programs/AUTO/AUTO.R08 $release/
for list in DOS08/DOS08 Desk08/Desk08 "Desk08/Desk08 apps" Office08/Office08 Studio08/Studio08 "Studio08/Studio08 library"; do
  Tools/PolyDisk/make_disk.sh "$release/Disks/$(basename "$list").K08" "Software/$list.L08" $programs
done
for text in Software/{AUTO/AUTO,DOS08/DOS08,Desk08/Desk08,Desk08/Guide,Office08/Office08,Studio08/Studio08} \
  Software/{API/API,Library/Files/File08,Library/Files/FS08} Tools/PolyASM/PolyASM Tools/PolyDisk/PolyDisk \
  $P08/P08 $C080/C080 $G020/G020 $G160/G160 $A040/A040; do
  cp $text.txt $release/Documents/
done
sed "s/VERSION/$VERSION/" $P08/Release.txt > "$release/Read me.txt"

if [[ $1 == --tools ]]; then
  exit
fi

# Emulator of the P08
P08_SOURCES="$P08/src/main.c $P08/src/gui.c $P08/src/print.c $P08/src/p08.c Tools/PolyDisk/src/fs08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c $A040/src/a040.c"
P08_INCLUDES="-I Tools -I Tools/PolyDisk/src -I $C080/src -I $G020/src -I $G160/src -I $A040/src"
SDL=$(pkg-config --cflags --libs sdl3)
$CC $FLAGS $P08_SOURCES $P08_INCLUDES -o $release/polyp08 $SDL

mkdir -p build/Demos
$CC $FLAGS $G020/demo/demo_g020.c $G020/src/g020.c -I $G020/src -o build/Demos/demo_g020 $SDL
$CC $FLAGS $G160/demo/demo_g160.c $G160/src/g160.c -I $G160/src -o build/Demos/demo_g160 $SDL

# The Windows version is only built if SDL is available for it
if [[ -d $HOME/SDL-win32 ]]; then
  clang --target=i686-w64-windows-gnu $FLAGS $P08_SOURCES $P08_INCLUDES -o $release/polyp08.exe -I "$HOME/SDL-win32/include" -L "$HOME/SDL-win32/lib" -lSDL3 -mwindows
fi
