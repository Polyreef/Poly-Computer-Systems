# Poly P08

A fantasy 8-bit personal computer. See the [specification](P08.txt).

Build it with `./build.sh` in the main folder of the repository.

## Running

From the main folder:

```sh
build/P08/polyp08                          # Model 2: G160 graphics, 168K RAM
build/P08/polyp08 --model 1                # Model 1: G020 graphics, 40K RAM
build/P08/polyp08 build/P08/triangle.img   # Starts from a disk in drive A
build/P08/polyp08 a.img b.img              # Disks in both drives
```

| Key | Function |
| --- | -------- |
| `F1` | Setup, while the computer starts |
| `F11` | Full screen |
| `F12` | Reset |
| `Shift` + `F12` | Turn it off and on |
| `Ctrl` + `F12` | Eject the disks |

Drop a disk image on the window to insert it into drive A, or hold `Shift` for drive B.

**The computer writes to the disk images.** Make an image read-only to protect it. `build.sh` makes the example disks again each time.

The settings of the setup screen are saved in your user folder, separately for each model. `--setup FILE` uses another file.

The startup program is [AUTO](../../Software/AUTO/AUTO.txt).

## Making a system disk

Start from [hello.asm](../../Software/Examples/hello.asm). It uses [Common08](../../Software/Common08/Common08.txt), and it is assembled with [PolyASM](../../Tools/PolyASM/PolyASM.txt):

```sh
build/polyasm Software/Examples/hello.asm -o hello.img
truncate -s 368640 hello.img
build/P08/polyp08 hello.img
```

`truncate` makes it as big as a 360K disk.
