#!/bin/bash
# Builds everything into build/
set -e
cd "$(dirname "$0")"

CC=${CC:-cc}
FLAGS="-std=c99 -O2 -Wall -Wpedantic -Wextra"
C080=Components/CPU/C080
G020=Components/GPU/G020
G160=Components/GPU/G160
A040=Components/APU/A040
P08=Machines/P08

mkdir -p build/P08

# Tools
$CC $FLAGS Tools/PolyASM/src/polyasm.c -o build/polyasm
$CC $FLAGS Tools/PolyDisk/src/polydisk.c Tools/PolyDisk/src/fs08.c -o build/polydisk

# Software
build/polyasm Software/AUTO/auto.asm -o build/P08/auto.bin -l build/P08/auto.lst
for file in Software/Examples/*.asm; do
  name=build/P08/$(basename "$file" .asm)
  build/polyasm "$file" -o "$name.bin"

  # The program is the start of a 360K disk
  cp "$name.bin" "$name.img"
  truncate -s 368640 "$name.img"
done

# Programs
for name in boot command format sys edit setup install; do
  build/polyasm Software/DOS08/$name.asm -o build/P08/dos08_$name.bin -l build/P08/dos08_$name.lst
done

build/polyasm Software/Desk08/kernel.asm -o build/P08/desk08_kernel.bin -l build/P08/desk08_kernel.lst
build/polyasm Software/Desk08/setup.asm -o build/P08/desk08_setup.bin -l build/P08/desk08_setup.lst
for name in desktop files notepad paint calculator settings snake demo; do
  build/polyasm Software/Apps/$name.asm -o build/P08/$name.bin -l build/P08/$name.lst
done
for name in write sheet slides cards; do
  build/polyasm Software/Office08/$name.asm -o build/P08/$name.bin -l build/P08/$name.lst
done
build/polyasm Software/Office08/setup.asm -o build/P08/office08_setup.bin -l build/P08/office08_setup.lst
for name in studio builder debugger designer icons sounds maker help app_setup; do
  build/polyasm Software/Studio08/$name.asm -o build/P08/$name.bin -l build/P08/$name.lst
done
build/polyasm Software/Studio08/setup.asm -o build/P08/studio08_setup.bin -l build/P08/studio08_setup.lst

# The disk of DOS08
disk=build/P08/dos08.img
rm -f $disk
build/polydisk new $disk --label DOS08
build/polydisk boot $disk build/P08/dos08_boot.bin
build/polydisk folder $disk DOS
build/polydisk put $disk build/P08/dos08_command.bin DOS/Command
build/polydisk put $disk build/P08/dos08_format.bin DOS/Format
build/polydisk put $disk build/P08/dos08_sys.bin DOS/Sys
build/polydisk put $disk build/P08/dos08_edit.bin DOS/Edit
build/polydisk put $disk build/P08/dos08_setup.bin Setup
build/polydisk put $disk Software/DOS08/startup.txt Startup --type text
build/polydisk put $disk "Software/DOS08/Read me.txt" "Read me" --type text

# The disk of Desk08, its setup program is INSTALL
disk=build/P08/desk08.img
rm -f $disk
build/polydisk new $disk --label Desk08
build/polydisk put $disk build/P08/desk08_setup.bin Install
build/polydisk put $disk "Software/Desk08/Read me.txt" "Read me" --type text
build/polydisk folder $disk Desk08
build/polydisk folder $disk Desk08/System
build/polydisk folder $disk Desk08/Apps
build/polydisk folder $disk Desk08/Documents
build/polydisk put $disk build/P08/desktop.bin Desk08/System/Desktop
for name in Files Notepad Paint Calculator Settings; do
  build/polydisk put $disk build/P08/${name,,}.bin Desk08/Apps/$name
done
build/polydisk put $disk Software/Desk08/Welcome.txt Desk08/Documents/Welcome --type text
build/polydisk put $disk Software/Desk08/Picture.p08 Desk08/Documents/Picture --type picture
build/polydisk put $disk "Software/Desk08/Read me.txt" "Desk08/Read me" --type text
build/polydisk put $disk build/P08/desk08_kernel.bin Desk08/Desk08

# More apps for Desk08, INSTALL is the one of DOS08 here
disk=build/P08/desk08_apps.img
rm -f $disk
build/polydisk new $disk --label "Desk08 apps"
build/polydisk put $disk build/P08/dos08_install.bin Install
build/polydisk folder $disk Desk08
build/polydisk folder $disk Desk08/Apps
build/polydisk put $disk build/P08/snake.bin Desk08/Apps/Snake
build/polydisk put $disk build/P08/demo.bin Desk08/Apps/Demo

# The disk of Office08. An older Desk08 cannot start it, so the files that have
# changed are on it too.
disk=build/P08/office08.img
rm -f $disk
build/polydisk new $disk --label Office08
build/polydisk put $disk build/P08/office08_setup.bin Install
build/polydisk put $disk "Software/Office08/Read me.txt" "Read me" --type text
build/polydisk folder $disk Desk08
build/polydisk folder $disk Desk08/System
build/polydisk folder $disk Desk08/Apps
build/polydisk folder $disk Desk08/Documents
build/polydisk put $disk build/P08/desktop.bin Desk08/System/Desktop
for name in Write Sheet Slides Cards Files; do
  build/polydisk put $disk build/P08/${name,,}.bin Desk08/Apps/$name
done
examples=Software/Office08/Examples
build/polydisk put $disk $examples/Letter.p08 "Desk08/Documents/Office letter" --type document
build/polydisk put $disk $examples/Budget.p08 "Desk08/Documents/Office budget" --type sheet
build/polydisk put $disk $examples/Talk.p08 "Desk08/Documents/Office talk" --type slides
build/polydisk put $disk $examples/People.p08 "Desk08/Documents/Office people" --type cards
build/polydisk put $disk $examples/Chart.p08 "Desk08/Documents/Office chart" --type picture
build/polydisk put $disk build/P08/desk08_kernel.bin Desk08/Desk08

# The disk of Studio08, also with the newest system
disk=build/P08/studio08.img
rm -f $disk
build/polydisk new $disk --label Studio08
build/polydisk put $disk build/P08/studio08_setup.bin Install
build/polydisk put $disk "Software/Studio08/Read me.txt" "Read me" --type text
for folder in Desk08 Desk08/System Desk08/Apps Desk08/Studio Desk08/Studio/Library \
  Desk08/Studio/Templates Desk08/Studio/Topics Desk08/Projects; do
  build/polydisk folder $disk $folder
done
build/polydisk put $disk build/P08/desktop.bin Desk08/System/Desktop
build/polydisk put $disk build/P08/studio.bin Desk08/Apps/Studio
for name in Builder Debugger Designer Help; do
  build/polydisk put $disk build/P08/${name,,}.bin Desk08/Studio/$name
done
build/polydisk put $disk build/P08/icons.bin "Desk08/Studio/Icon editor"
build/polydisk put $disk build/P08/sounds.bin "Desk08/Studio/Sound editor"
build/polydisk put $disk build/P08/maker.bin "Desk08/Studio/Disk maker"
build/polydisk put $disk build/P08/app_setup.bin "Desk08/Studio/App setup"
for file in Common08/common08 Desk08/desk08 DOS08/dos08 Apps/document Apps/filemenu \
  Apps/filedata Apps/pick Common08/edit08; do
  build/polydisk put $disk Software/$file.asm Desk08/Studio/Library/$(basename $file).asm --type text
done
for file in Software/Studio08/Templates/*.txt; do
  build/polydisk put $disk $file Desk08/Studio/Templates/$(basename $file .txt) --type text
done
Software/Studio08/Manual/make.sh "$PWD/build/P08/help"
for file in build/P08/help/*; do
  build/polydisk put $disk "$file" "Desk08/Studio/Topics/$(basename "$file")" --type text
done

# Its examples: two apps of Desk08, and two tutorials
example() { # Name of the project, its source file
  build/polydisk folder $disk Desk08/Projects/$1
  build/polydisk put $disk "$2" Desk08/Projects/$1/$1.asm --type text
  echo "$1.asm" > build/P08/project.txt
  build/polydisk put $disk build/P08/project.txt Desk08/Projects/$1/Project --type text
}
example Snake Software/Apps/snake.asm
example Calculator Software/Apps/calculator.asm
for name in decimal decimal_names; do
  build/polydisk put $disk Software/Apps/$name.asm Desk08/Projects/Calculator/$name.asm --type text
done
sed -n 's/^|//p' "Software/Studio08/Manual/Tutorial 2.txt" > build/P08/ball.txt
example Ball build/P08/ball.txt
sed -n 's/^|//p' "Software/Studio08/Manual/Tutorial 4.txt" > build/P08/guess.txt
example Guess build/P08/guess.txt
build/polydisk put $disk build/P08/desk08_kernel.bin Desk08/Desk08

# The --tools option stops here, it does not need SDL3
if [[ $1 == --tools ]]; then
  exit
fi

# Emulator of the P08
P08_SOURCES="$P08/src/main.c $P08/src/gui.c $P08/src/print.c $P08/src/p08.c Tools/PolyDisk/src/fs08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c $A040/src/a040.c"
P08_INCLUDES="-I Tools/PolyDisk/src -I $C080/src -I $G020/src -I $G160/src -I $A040/src"
SDL=$(pkg-config --cflags --libs sdl3)
$CC $FLAGS $P08_SOURCES $P08_INCLUDES -o build/P08/polyp08 $SDL

# Test screens of the graphics chips
$CC $FLAGS $G020/demo/demo_g020.c $G020/src/g020.c -I $G020/src -o build/demo_g020 $SDL
$CC $FLAGS $G160/demo/demo_g160.c $G160/src/g160.c -I $G160/src -o build/demo_g160 $SDL

# The Windows version is only built if SDL is available for it
if [[ -d $HOME/SDL-win32 ]]; then
  clang --target=i686-w64-windows-gnu $FLAGS $P08_SOURCES $P08_INCLUDES -o build/P08/polyp08.exe -I "$HOME/SDL-win32/include" -L "$HOME/SDL-win32/lib" -lSDL3 -mwindows
fi
