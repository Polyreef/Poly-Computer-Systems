# Poly Computer Systems

A fantasy computer that never existed, with everything it needs: a processor, graphics and sound chips, an emulator, an assembler and software.

It is called the **Poly P08**, an 8-bit personal computer. It has also become a place to experiment, to see what Polyreef's original C080 processor is capable of.

![The emulator with DOS08](Images/emulator.png)

![The start screen of the P08](Images/auto.png)

![The setup screen](Images/setup.png)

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

This has become an experiment: how far can the C080 go? Polyreef designed it by hand, as a small processor with only 32 instructions, before there was a computer around it. Its instruction set is still the original one. When something is difficult to do with it, the software has to find a way, the processor does not get new instructions.

So far, it runs a BIOS with a setup screen, a DOS, and a graphical system with windows and apps on top of that, all at 1 MHz.

- Polyreef decides what gets made and how it should work.
- Claude writes the code, the tests and the documentation, including this README.

| Part | Made by |
| ---- | ------- |
| C080 | Polyreef. Claude reworked the interrupts, corrected the documentation and added the tests. |
| G020, G160 | Claude, based on Polyreef's older graphics chips. |
| A040 | Claude |
| P08 | The original specification is Polyreef's. Claude extended it and wrote the emulator. |
| PolyASM | Claude, with the syntax of Polyreef's older assembler plans. |
| FS08, PolyDisk | Claude |
| AUTO, API, DOS08, Desk08, Office08, Studio08, apps, examples | The idea and the names are Polyreef's, the code is Claude's. |

## State

| Working | Planned |
| ------- | ------- |
| C080 processor | |
| G020 (monochrome) and G160 (colour) graphics | |
| A040 sound chip with 4 voices | |
| FS08 file system | |
| P08 emulator: two models, floppy drives, hard drive, mouse, setup memory, a toolbar for everything | |
| PolyASM assembler, PolyDisk for disk images, PolyWords for the dictionary | |
| AUTO (the BIOS), and an API for programs | |
| DOS08: command line with pipes and history, batch files, settings, disk tools, a file manager, a text editor, help, a setup program, and installation of programs from floppy disks | |
| Desk08: desktop with groups, more open apps, file manager with a trash, help, notepad, paint, calculator, music, disk tools, settings, and its own setup program | |
| More apps for Desk08: Snake, Mines, Solitaire | |
| Office08: word processor, spreadsheet with charts, presentations, database, and its own setup program | |
| Studio08: source editor, assembler, checker, debuggers, profiler, designers, help with tutorials, and its own setup program, on the P08 itself | |
| R080 printer, the emulator saves the pages as PDF | |

DOS08 is the operating system. It has the usual commands, and everything else is installed from it, from its own floppy disk. A program gets the whole main memory, and if it needs more than the computer has, then too bad: "Not enough memory".

![DOS08 on both models](Images/dos.png)

SHELL is a file manager with two folders next to each other, and EDIT is a text editor with menus. Both work with the keyboard and the mouse.

![SHELL on model 1, EDIT on model 2](Images/shell.png)

![Setup puts DOS08 on the hard drive](Images/dos_setup.png)

Desk08 is the graphical system. It is installed from DOS, and it can start the programs of DOS too. Its apps have windows, menus and the mouse, four of them can be open together, and more can be installed from floppy disks. [This guide](Software/Desk08/Guide.txt) shows how to write one.

![Desk08 on both models](Images/desk.png)

![Files, Notepad, Paint and Music](Images/apps.png)

![Disk tools, Help, Mines and Solitaire](Images/more.png)

![Setup of Desk08](Images/desk_setup.png)

[Office08](Software/Office08/Office08.txt) is an office suite for Desk08, from its own floppy disk. Write is for letters and checks the spelling, Sheet is for tables with formulas and charts, Slides is for presentations, and Cards is for lists. They work together: cells of Sheet become a table in a letter, and Cards writes a letter for every card. There are templates to start with, Undo, and a view of the pages before printing. They work on both models.

![Write, Sheet, Slides and Cards](Images/office.png)

[Studio08](Software/Studio08/Studio08.txt) is for making apps on the P08 itself, in assembly, for Desk08 or for DOS. It has a source editor that completes and explains names, an assembler that makes the same programs as PolyASM, a checker for typical mistakes, debuggers for apps and DOS programs, a profiler, a view of what is in a program, editors for windows, icons, sounds and tunes, and complete help with tutorials. Disk maker puts a finished app on a floppy disk with its own setup.

![Studio completing a name, Debugger, Profile, Program, Windows and Tunes](Images/studio.png)

This was a personal project, and now AI is finishing it, so successors such as a C160 processor or a Poly P16 are unlikely.

## Folders

| Folder | Content |
| ------ | ------- |
| [Components](Components) | Chips: [C080](Components/CPU/C080/C080.txt), [G020](Components/GPU/G020/G020.txt), [G160](Components/GPU/G160/G160.txt), [A040](Components/APU/A040/A040.txt) |
| [Machines](Machines) | Computers built from the chips: [P08](Machines/P08/README.md) |
| [Software](Software) | Programs for the P08: [AUTO](Software/AUTO/AUTO.txt), [API](Software/API/API.txt), [library](Software/Library/Library.txt), [FS08](Software/Library/Files/FS08.txt), [DOS08](Software/DOS08/DOS08.txt), [Desk08](Software/Desk08/Desk08.txt), [Office08](Software/Office08/Office08.txt), [Studio08](Software/Studio08/Studio08.txt), [examples](Software/Examples) |
| [Tools](Tools) | Programs for development: [PolyASM](Tools/PolyASM/PolyASM.txt), [PolyDisk](Tools/PolyDisk/PolyDisk.txt), [PolyWords](Tools/PolyWords/PolyWords.txt) |

`build.sh` makes the folder `build`, which is not in the repository:

| Folder | Content |
| ------ | ------- |
| `Release` | What a user needs: the emulator, the ROM, the disks, the tools and the documents |
| `Programs` | Every program of the P08, the disks are made from these |
| `Demos`, `Tests` | Test screens of the graphics chips, and what `test.sh` makes |

## Files and versions

Every file of the P08 has an extension with a letter and 08, on the P08 and on a PC too: `.A08` is assembly, `.E08` is a program for DOS08, `.G08` is an app for Desk08, `.T08` is a text, `.K08` is a disk image. One extension is always one type, [FS08.txt](Software/Library/Files/FS08.txt) has the list.

Everything is on version 1.0. The first number changes if older programs or files do not work any more, the second one if there is something new.

## Building

Needs a C compiler, `pkg-config` and SDL3 (on Fedora: `sudo dnf install gcc pkgconf SDL3-devel`).

```sh
./build.sh
build/Release/polyp08
```

The first time, this starts the computer with the disk of DOS08 in drive A. Setup starts by itself, and puts DOS08 on the hard drive. At the end, eject the disk in the menu of drive A.

For Desk08, select the disk of Desk08 in the same menu, then write `A:` and `INSTALL`. Office08 and Studio08 are installed the same way after that, from their own disks.

Disks, models and the rest are in the toolbar of the window. See the [P08](Machines/P08/README.md) for more.

`./test.sh` runs every test, only the one of the window needs SDL3.

## Licence

There is no licence for the whole repository. These parts are under the [Zlib licence](https://opensource.org/license/zlib):

- the C080 ([licence](Components/CPU/C080/LICENCE.txt)), except its test program
- the original P08 specification ([licence](Machines/P08/LICENCE.txt))
