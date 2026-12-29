# Poly Computer Systems

Fantasy computers that never existed, with everything they need: processors, graphics chips, emulators, an assembler and software.

The first one is the **Poly P08**, an 8-bit personal computer.

![The start screen of the P08](Images/auto.png)

![The triangle example in graphics mode](Images/triangle.png)

## About this project

**This was a personal, human-made project. Now it is developed by AI.** Here is what happened, so nobody has to guess.

### Before

Polyreef designed fantasy consoles and computers as a hobby for a long time. The older ones, such as Polycom, were never finished, but many of their ideas live on here.

The C080 processor was started in August 2026. Its specification took a few days, and most of the emulator was written in one night. The README of its old repository said:

> The code is 100% human-written! No AI was used and I intend to keep it that way.

That was true until the last commit made without AI, on 20 December 2026.

### What changed

AI became able to do this kind of work, and that took away much of the motivation to do it by hand. Polyreef had enough of programming, but still wanted to see these projects finished.

So at the end of December 2026, they stopped writing the code and handed it over to Claude, an AI made by Anthropic. The promise above no longer held, so it was removed, and the C080 repository was replaced by this one.

### Now

- Polyreef decides what gets made and how it should work.
- Claude writes the code, the tests and the documentation, including this README.

| Part | Made by |
| ---- | ------- |
| C080 | Polyreef. Claude reworked the interrupts, corrected the documentation and added the tests. |
| G020, G160 | Claude, based on Polyreef's older graphics chips. The fonts are Polyreef's, with a few added symbols. |
| P08 | The original specification is Polyreef's. Claude extended it and wrote the emulator. |
| PolyASM | Claude, with the syntax of Polyreef's older assembler plans. |
| AUTO, Common08, examples | The idea and the names are Polyreef's, the code is Claude's. |

## State

| Working | Planned |
| ------- | ------- |
| C080 processor | Disk drive, and starting programs from it |
| G020 (monochrome) and G160 (colour) graphics | Sound chip |
| P08 emulator, two models | A real 8x16 font for the G160 |
| PolyASM assembler | |
| AUTO startup program and the Common08 library | |

The P08 is probably not the last one. The folders have room for successors, such as a C160 processor or a Poly P16, but those are only ideas for now.

## Folders

| Folder | Content |
| ------ | ------- |
| [Components](Components) | Chips: [C080](Components/CPU/C080/C080.txt), [G020](Components/GPU/G020/G020.txt), [G160](Components/GPU/G160/G160.txt) |
| [Machines](Machines) | Computers built from the chips: [P08](Machines/P08/README.md) |
| [Software](Software) | Programs for each machine: [AUTO](Software/P08/AUTO/AUTO.txt), [Common08](Software/P08/Common08/Common08.txt), [examples](Software/P08/Examples) |
| [Tools](Tools) | Programs for development: [PolyASM](Tools/PolyASM/PolyASM.txt) |

## Building

Needs a C compiler, `pkg-config` and SDL3 (on Fedora: `sudo dnf install gcc pkgconf SDL3-devel`).

```sh
./build.sh
build/P08/polyp08 build/P08/triangle.bin
```

Type `HELP` for the list of commands, or `RUN` to start the loaded program. See the [P08](Machines/P08/README.md) for more.

`./test.sh` runs every test, it does not need SDL3.

## Licence

There is no licence for the whole repository. These parts are under the [Zlib licence](https://opensource.org/license/zlib):

- the C080 ([licence](Components/CPU/C080/LICENCE.txt)), except its test program
- the original P08 specification ([licence](Machines/P08/LICENCE.txt))
- the fonts of the G020 and the G160 (the licence is in the files)
