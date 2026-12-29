# Poly P08

A fantasy 8-bit personal computer. See the [specification](P08.txt).

Build it with `./build.sh` in the main folder of the repository.

## Running

Open `build/Release/polyp08`, everything else is in the toolbar:

| Button | Function |
| ------ | -------- |
| Power | Turns the computer off and on |
| Reset | Starts it again without turning it off |
| Pause | Stops the time in the computer |
| A, B | Insert, create or eject a floppy disk, and the list of the last ones |
| C | Light of the hard drive |
| Model | Changes the model: 1 (G020 graphics, 40K RAM) or 2 (G160 graphics, 168K RAM) |
| Sound | Volume |
| Picture | Saves the screen to your Pictures folder |
| Full screen | Hides the toolbar too |
| Help | Keys |

The icons of the drives are yellow while they are working. In a small window, only the icons are visible.

The first time, the disk of DOS08 is in drive A if the hard drive is empty. It is also in the menus of the drives, together with the disks of Desk08, Office08 and Studio08. After that, the emulator remembers the model, the volume and the disks.

| Key | Function |
| --- | -------- |
| `F1` | Setup, while the computer starts |
| `F11` | Full screen |
| `F12` | Reset |
| `Shift` + `F12` | Turn it off and on |
| `Ctrl` + `F12` | Eject the floppy disks |

A disk image can also be dropped on the window: it goes into drive A, or into drive B with `Shift` or on the button of drive B.

What the P08 prints is saved as a PDF in your Documents folder. `--print FOLDER` selects another one.

The command line is optional, for example:

```sh
cd build/Release
./polyp08 --model 1                       # The other model
./polyp08 One.K08 Two.K08                 # Disks in both drives
./polyp08 Disks/Examples/Mouse.K08        # Draw with the mouse
./polyp08 --help                          # Every option
```

**The computer writes to the disk images.** Make an image read-only to protect it. `build.sh` makes the example disks again each time.

Both models have a 10 MB hard drive (drive C), which is empty the first time. It is saved in your user folder together with the settings of the setup screen, separately for each model (on Linux: `~/.local/share/Poly Computer Systems/P08`). `--hard FILE` and `--setup FILE` use other files, and create them if they do not exist.

The mouse pointer of your system is hidden over the screen of the P08, because the programs draw their own. AUTO does not use the mouse.

The startup program is [AUTO](../../Software/AUTO/AUTO.txt).

## Making a system disk

Start from [hello.A08](../../Software/Examples/hello.A08). It uses [common08.A08](../../Software/API/API.txt), and it is assembled with [PolyASM](../../Tools/PolyASM/PolyASM.txt):

```sh
build/Release/Tools/polyasm Software/Examples/hello.A08 -o Hello.K08
truncate -s 368640 Hello.K08
build/Release/polyp08 Hello.K08
```

`truncate` makes it as big as a 360K disk.
