# Poly P08

A fantasy 8-bit personal computer. See the [specification](P08.txt).

Build it with `./build.sh` in the main folder of the repository.

## Running

From the main folder:

```sh
build/P08/polyp08                          # Model 2: G160 graphics, 168K RAM
build/P08/polyp08 --model 1                # Model 1: G020 graphics, 40K RAM
build/P08/polyp08 build/P08/triangle.bin   # Loads a program, start it with RUN
```

`F11`: Full screen, `F12`: Reset

The computer starts [AUTO](../../Software/P08/AUTO/AUTO.txt), type `HELP` for its commands.

## Writing a program

Start from [hello.asm](../../Software/P08/Examples/hello.asm). It uses [Common08](../../Software/P08/Common08/Common08.txt), and it is assembled with [PolyASM](../../Tools/PolyASM/PolyASM.txt):

```sh
build/polyasm Software/P08/Examples/hello.asm -o hello.bin
build/P08/polyp08 hello.bin
```
