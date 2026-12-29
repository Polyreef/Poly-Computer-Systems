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

# The disk of Desk08, it starts with the installation
for name in boot kernel; do
  build/polyasm Software/Desk08/$name.asm -o build/P08/desk08_$name.bin -l build/P08/desk08_$name.lst
done
for name in desktop setup editor settings snake demo paint; do
  build/polyasm Software/Apps/$name.asm -o build/P08/$name.bin -l build/P08/$name.lst
done
disk=build/P08/desk08.img
rm -f $disk
build/polydisk new $disk --label Desk08
build/polydisk boot $disk build/P08/desk08_boot.bin
build/polydisk folder $disk System
build/polydisk put $disk build/P08/desk08_kernel.bin System/Kernel
build/polydisk put $disk build/P08/desktop.bin System/Desktop
build/polydisk put $disk build/P08/setup.bin System/Setup
build/polydisk folder $disk Programs
build/polydisk put $disk build/P08/editor.bin Programs/Editor
build/polydisk put $disk build/P08/settings.bin Programs/Settings
build/polydisk put $disk build/P08/snake.bin Programs/Snake
build/polydisk put $disk build/P08/demo.bin Programs/Demo
build/polydisk put $disk build/P08/paint.bin Programs/Paint
build/polydisk put $disk "Software/Desk08/Read me.txt" "Read me" --type text

# The --tools option stops here, it does not need SDL3
if [[ $1 == --tools ]]; then
  exit
fi

# Emulator of the P08
P08_SOURCES="$P08/src/main.c $P08/src/gui.c $P08/src/p08.c Tools/PolyDisk/src/fs08.c $C080/src/c080.c $G020/src/g020.c $G160/src/g160.c $A040/src/a040.c"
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
