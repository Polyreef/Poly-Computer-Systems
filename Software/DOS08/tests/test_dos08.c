/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |           ____   ___   ___           |                   |
|                   |          |  _ \ / _ \ ( _ )          |                   |
|                   |          | |_) | | | |/ _ \          |                   |
|                   |          |  __/| |_| | (_) |         |                   |
|                   |          |_|    \___/ \___/          |                   |
|                   |                                      |                   |
|                   |               EMULATOR               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | test_dos08.c                                                   |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | DOS08 - test program                                           |
+-------------+---------------------------------------------------------------*/

#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static P08 p08;
static uint8_t image[P08_DISK_SIZE];
static uint8_t hard[P08_HARD_SIZE];
static uint8_t buffer[P08_HARD_SIZE];
static const char *folder;
static int checks = 0;
static int failures = 0;

/*---------------------------------- Screen ----------------------------------*/

static void frames(int count) {
  while (count--) {
    P08_run_frame(&p08);
  }
}

/* Reads a row of the screen without the spaces at its end */
static const char *row(int number) {
  static char text[81];
  bool model_2 = p08.model == P08_MODEL_2;
  const uint8_t *vram = model_2 ? p08.g160.vram : p08.g020.vram;
  int scroll = model_2 ? p08.g160.scroll : p08.g020.scroll;
  int length = 0;
  for (int i = 0; i < 80; i++) {
    uint8_t c = vram[(number + scroll) % 25 * 80 + i] & 0x7F; /* Inverted */
    text[i] = c < 0x20 || c > 0x7E ? ' ' : c;
    if (text[i] != ' ') {
      length = i + 1;
    }
  }
  text[length] = '\0';
  return text;
}

static bool on_screen(const char *text) {
  for (int i = 0; i < 25; i++) {
    if (strstr(row(i), text)) {
      return true;
    }
  }
  return false;
}

static bool text_mode(void) {
  uint8_t mode = p08.model == P08_MODEL_2 ? p08.g160.mode : p08.g020.mode;
  return mode == 80;
}

/* The text of the last row that is not empty */
static const char *last_row(void) {
  for (int i = 24; i > 0; i--) {
    if (*row(i)) {
      return row(i);
    }
  }
  return row(0);
}

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    if (failures <= 5) {
      printf("FAIL line %d (model %d): %s\n", line, p08.model, what);
      for (int i = 0; i < 25; i++) {
        if (*row(i)) {
          printf("  |%s\n", row(i));
        }
      }
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

/* Waits until the text is on the screen */
static bool wait_for(const char *text) {
  for (int i = 0; i < 3000; i++) {
    if (text_mode() && on_screen(text)) {
      return true;
    }
    frames(1);
  }
  return false;
}

/* The prompt is there, and nothing is running */
static bool wait_prompt(void) {
  for (int i = 0; i < 3000; i++) {
    const char *text = last_row();
    size_t length = strlen(text);
    if (text_mode() && length > 3 && text[1] == ':' && text[2] == '\\' &&
        text[length - 1] == '>') {
      return true;
    }
    frames(1);
  }
  return false;
}

static void type(const char *text) {
  for (; *text; text++) {
    P08_press_key(&p08, *text);
    frames(2);
  }
}

/* Writes a command to an empty screen, and waits until it ends */
static bool run(const char *command) {
  type("cls\n");
  frames(4);
  wait_prompt();
  type(command);
  type("\n");
  frames(4);
  return wait_prompt();
}

#define RUN(command) CHECK(run(command))
#define SHOWS(command, text) CHECK(run(command) && on_screen(text))

/*----------------------------------- Disks ----------------------------------*/

static size_t load(const char *name, uint8_t *data, size_t max) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s", folder, name);
  FILE *file = fopen(path, "rb");
  if (!file) {
    printf("Cannot open %s\n", path);
    exit(1);
  }
  size_t size = fread(data, 1, max, file);
  fclose(file);
  return size;
}

static FS08 disk(int drive) {
  FS08 fs;
  P08_Drive *d = &p08.drives[drive];
  memset(&fs, 0, sizeof(fs));
  if (FS08_open(&fs, d->data, drive == 2 ? P08_HARD_SIZE : P08_DISK_SIZE) !=
      FS08_OK) {
    printf("Drive %d has no file system\n", drive);
    exit(1);
  }
  return fs;
}

static bool exists(int drive, const char *path) {
  FS08 fs = disk(drive);
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK;
}

static bool same(int drive, const char *path, int other, const char *path_2) {
  static uint8_t data[2][100000];
  FS08 fs[2] = {disk(drive), disk(other)};
  FS08_Entry file[2];
  if (FS08_find(&fs[0], path, &file[0]) != FS08_OK ||
      FS08_find(&fs[1], path_2, &file[1]) != FS08_OK ||
      file[0].size != file[1].size || file[0].type != file[1].type) {
    return false;
  }
  FS08_read(&fs[0], &file[0], data[0]);
  FS08_read(&fs[1], &file[1], data[1]);
  return memcmp(data[0], data[1], file[0].size) == 0;
}

static void report(const char *problem) { printf("  %s\n", problem); }

static bool no_damage(void) {
  int problems = 0;
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    if (p08.drives[i].inserted) {
      FS08 fs = disk(i);
      problems += FS08_check(&fs, report);
    }
  }
  return problems == 0;
}

static void insert(int drive, const char *name) {
  load(name, buffer, P08_DISK_SIZE);
  P08_insert_disk(&p08, drive, buffer, P08_DISK_SIZE, false);
}

/* B is an empty disk */
static void turn_on(P08_Model model, bool hard_drive) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  FS08_format(buffer, P08_DISK_SIZE, "Second");
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  if (hard_drive) {
    memset(hard, 0, sizeof(hard));
    P08_insert_disk(&p08, 2, hard, sizeof(hard), false);
  }
  CHECK(wait_for("DOS08 version") && wait_prompt());
}

/*---------------------------------- Commands --------------------------------*/

static void test_commands(P08_Model model) {
  turn_on(model, false);
  CHECK(strcmp(last_row(), "A:\\>") == 0);
  SHOWS("dir", "3 file(s),");
  CHECK(on_screen("Disk in drive A: DOS08"));
  SHOWS("VeR", "DOS08 version 1.0");
  SHOWS("mem", model == P08_MODEL_2 ? "High memory: 128K" : "High memory: 0K");
  SHOWS("", "A:\\>");
  SHOWS("   help  ", "FORMAT drive:");
  SHOWS("nothing", "There is no such command or program.");
  SHOWS("dirx", "There is no such command or program.");
  SHOWS("c:", "The disk cannot be used");
  SHOWS("d:", "There is no such drive.");
  SHOWS("dir q:", "There is no such drive.");
  SHOWS("echo Some  \"text\"", "Some  \"text\"");
  SHOWS("type", "Something is missing");
  SHOWS("type nothing.t08", "There is no such file or folder.");
  SHOWS("type install.b08", "@FORMAT C: Hard drive");
  SHOWS("type dos", "This is not possible");
  SHOWS("cd nothing", "There is no such file or folder.");
  SHOWS("cd install.b08", "This is not a folder.");
  SHOWS("read me", "There is no such command or program.");

  /* Folders */
  RUN("md b:Games");
  RUN("md b:\\games\\Old");
  CHECK(exists(1, "Games/Old"));
  SHOWS("md b:games", "This name already exists.");
  SHOWS("md b:games/a/b", "There is no such file or folder.");
  RUN("cd b:games\\old");
  CHECK(strcmp(last_row(), "A:\\>") == 0);
  RUN("b:");
  CHECK(strcmp(last_row(), "B:\\Games\\Old>") == 0);
  RUN("cd..");
  CHECK(strcmp(last_row(), "B:\\Games>") == 0);
  RUN("cd ..\\GAMES\\.\\old\\..\\old");
  CHECK(strcmp(last_row(), "B:\\Games\\Old>") == 0);
  SHOWS("rd \\games\\old", "This folder is being used");
  SHOWS("rd \\games", "This folder is being used");
  SHOWS("ren \\games Other", "This folder is being used");
  RUN("md New");
  RUN("rd new");
  CHECK(!exists(1, "Games/Old/New"));
  RUN("cd\\");
  CHECK(strcmp(last_row(), "B:\\>") == 0);
  SHOWS("cd ..", "There is no such file or folder.");
  SHOWS("rd games", "The folder is not empty.");
  SHOWS("cd", "B:\\");

  /* Files */
  SHOWS("copy a:\\dos\\* games", "file(s) copied");
  CHECK(same(0, "DOS/Command.E08", 1, "Games/Command.E08"));
  CHECK(same(0, "DOS/Sys.E08", 1, "Games/Sys.E08"));
  SHOWS("copy a:install.b08", "1 file(s) copied");
  CHECK(same(0, "Install.B08", 1, "Install.B08"));
  SHOWS("copy install.b08 install.b08", "cannot be copied to itself");
  SHOWS("copy install.b08 \"New name.b08\"", "1 file(s) copied");
  CHECK(same(0, "Install.B08", 1, "New name.B08"));
  SHOWS("copy \"a:read me.t08\" games\\old\\readme.t08", "1 file(s) copied");
  CHECK(same(0, "Read me.T08", 1, "Games/Old/readme.T08"));
  SHOWS("copy nothing games", "There is no such file or folder.");
  SHOWS("copy games\\* other", "This is not a folder.");
  SHOWS("copy install.b08 nothing\\name.b08", "There is no such file or folder.");
  RUN("copy games\\edit.e08 install.e08");
  type("cls\ncopy games\\sys.e08 install.e08\n");
  CHECK(wait_for("already exists. Replace it?"));
  type("n");
  CHECK(wait_prompt() && same(0, "DOS/Edit.E08", 1, "Install.E08"));
  type("cls\ncopy games\\sys.e08 install.e08\n");
  CHECK(wait_for("already exists. Replace it?"));
  type("y");
  CHECK(wait_prompt() && same(0, "DOS/Sys.E08", 1, "Install.E08"));
  SHOWS("ren install.e08 \"new name.b08\"", "This name already exists.");
  RUN("ren install.e08 Program.E08");
  SHOWS("dir p*", "Program.E08            Program");
  CHECK(!on_screen("New name"));
  SHOWS("dir games\\old", "readme.t08             Text");
  SHOWS("del games\\old", "Use RD");
  RUN("del games\\old\\readme.t08");
  CHECK(!exists(1, "Games/Old/readme.t08"));
  type("cls\ndel games\\*\n");
  CHECK(wait_for("Delete all of them? (Y/N)"));
  type("n");
  CHECK(wait_prompt() && exists(1, "Games/Sys.E08"));
  type("cls\ndel games\\*\n");
  CHECK(wait_for("Delete all of them? (Y/N)"));
  type("y");
  CHECK(wait_prompt() && !exists(1, "Games/Sys.E08") && exists(1, "Games/Old"));
  RUN("rd games\\old");
  RUN("rd games");
  CHECK(!exists(1, "Games") && no_damage());

  /* A long name and a long path */
  RUN("md 12345678901234567890");
  SHOWS("md 123456789012345678901", "This name cannot be used.");
  RUN("cd 12345678901234567890");
  RUN("md 12345678901234567890");
  RUN("cd 12345678901234567890");
  RUN("md 12345678901234567890");
  SHOWS("cd 12345678901234567890", "The path is too long.");
  CHECK(strcmp(last_row(), "B:\\12345678901234567890\\12345678901234567890>") ==
        0);
  RUN("cd \\");

  /* More than a screen */
  type("cls\ncopy a:\\dos\\command.e08 text.t08\n");
  frames(10);
  CHECK(wait_prompt());
  type("type text.t08\n");
  frames(200);
  CHECK(wait_for("Press a key to continue, Esc to stop"));
  type("\x1B");
  CHECK(wait_prompt());

  /* Another disk in the drive */
  RUN("cd 12345678901234567890");
  insert(1, "Release/Disks/DOS08.K08");
  SHOWS("dir", "Disk in drive B: DOS08");
  CHECK(strcmp(last_row(), "B:\\>") == 0);
  P08_eject_disk(&p08, 1);
  SHOWS("dir", "The disk cannot be used.");
  CHECK(strcmp(last_row(), "B:\\>") == 0);
}

/* The size of every file on the disk of a big list */
static void test_sizes(P08_Model model) {
  static const uint32_t sizes[] = {0, 1, 511, 512, 9999, 13312, 13313, 70001};
  turn_on(model, false);
  FS08 fs = disk(1);
  static uint8_t data[70001];
  for (int i = 0; i < 70001; i++) {
    data[i] = rand();
  }
  for (int i = 0; i < 8; i++) {
    char name[20];
    snprintf(name, sizeof(name), "File %d.W08", i);
    CHECK(FS08_write(&fs, name, data, sizes[i]) == FS08_OK);
  }
  P08_eject_disk(&p08, 1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  RUN("dir b:");
  for (int i = 0; i < 8; i++) {
    char line[60];
    snprintf(line, sizeof(line), " File %d.W08             Work file%8u", i,
             (unsigned)sizes[i]);
    CHECK(on_screen(line));
  }
  SHOWS("copy b:*", "8 file(s) copied");
  for (int i = 0; i < 8; i++) {
    char name[20];
    snprintf(name, sizeof(name), "File %d.W08", i);
    CHECK(same(0, name, 1, name));
  }
  CHECK(no_damage());

  /* The disk gets full, and the incomplete file is deleted */
  RUN("md b:more");
  for (int i = 0; i < 3; i++) {
    char command[60];
    snprintf(command, sizeof(command), "copy \"b:file 7.w08\" b:more\\%d.w08", i);
    SHOWS(command, "1 file(s) copied");
  }
  SHOWS("copy \"b:file 7.w08\" b:more\\last.w08", "The disk is full.");
  CHECK(!exists(1, "more/last.w08") && !exists(1, "more/DOS new.W08"));
  CHECK(no_damage());
}

/*---------------------------------- Programs --------------------------------*/

static void test_programs(P08_Model model) {
  static uint8_t big[2000];
  size_t size = load("Tests/Big.E08", big, sizeof(big));
  turn_on(model, false);
  FS08 fs = disk(1);
  FS08_create_folder(&fs, "Big");
  FS08_write(&fs, "Big/Big.E08", big, size);
  FS08_write(
      &fs, "Text.B08", (const uint8_t *)"@echo One\necho Two\nb:\\big\\big in a batch file"
                       "\necho Three\n@rem Nothing\n@: Nothing\n@ver",
      85);
  static uint8_t lines[2000];
  FS08_write(&fs, "Lines.E08", lines,
             load("Tests/Run.E08", lines, sizeof(lines)));
  const uint8_t app[] = {0xAD, 0, 0, 0};
  FS08_write(&fs, "App.E08", app, sizeof(app));
  P08_eject_disk(&p08, 1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);

  SHOWS("b:app", "is not for this version of DOS.");

  /* DOS_VERSION, and DOS_RUN: the lines run after the program */
  type("cls\nb:lines\n");
  CHECK(wait_for("Second") && wait_prompt());
  CHECK(on_screen("Version [16]") && on_screen("First"));
  CHECK(!on_screen("Wrong") && strcmp(last_row(), "B:\\>") == 0);
  RUN("a:");
  CHECK(no_damage());

  if (model == P08_MODEL_1) {
    SHOWS("b:\\big\\big", "Not enough memory.");
    CHECK(on_screen("This program needs 160K, this computer has 32K"));
    SHOWS("b:text", "Three");
    CHECK(on_screen("Not enough memory.") && on_screen("DOS08 version 1.0"));
    return;
  }
  type("cls\nb:\\big\\big   one \"two\"\n");
  CHECK(wait_for("Arguments: [one \"two\"]"));
  type(" ");
  frames(30);
  CHECK(wait_prompt() && exists(1, "Big/Not closed.W08"));
  CHECK(!on_screen("Arguments"));
  RUN("dir");
  CHECK(on_screen("Disk in drive A: DOS08") && no_damage());

  /* From its own folder, and in a batch file, which continues after it */
  RUN("del \"b:\\big\\not closed.w08\"");
  RUN("b:");
  RUN("cd big");
  type("cls\n..\\text\n");
  CHECK(wait_for("Arguments: [in a batch file]"));
  CHECK(on_screen("One") && on_screen("echo Two") && !on_screen("echo One"));
  type(" ");
  frames(30);
  CHECK(wait_for("DOS08 version 1.0"));
  CHECK(wait_prompt() && on_screen("echo Three") && !on_screen("Nothing"));
  CHECK(strcmp(last_row(), "B:\\Big>") == 0);
  CHECK(exists(1, "Big/Not closed.W08") && no_damage());

  /* The disk of DOS is not in the drive when a program ends */
  type("cls\nbig\n");
  CHECK(wait_for("Arguments: []"));
  P08_eject_disk(&p08, 0);
  type(" ");
  CHECK(wait_for("Insert the disk of DOS"));
  type(" ");
  frames(30);
  CHECK(on_screen("Insert the disk of DOS"));
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  type(" ");
  frames(30);
  CHECK(wait_prompt() && strcmp(last_row(), "B:\\Big>") == 0);
}

/*-------------------------------- Installation ------------------------------*/

enum { GAME = 1, LEVELS = 2, BIG = 4 };

/* A disk with INSTALL and these in drive A */
static void insert_programs(int what) {
  static uint8_t data[20000];
  FS08 fs;
  FS08_format(buffer, P08_DISK_SIZE, "Programs");
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  size_t size = load("Programs/DOS08/Install.E08", data, sizeof(data));
  FS08_write(&fs, "Install.E08", data, size);
  if (what & (GAME | LEVELS)) {
    FS08_create_folder(&fs, "Game");
    FS08_create_folder(&fs, "Game/Levels");
  }
  for (size_t i = 0; i < sizeof(data); i++) {
    data[i] = i * 7 + i / 256;
  }
  if (what & GAME) {
    FS08_write(&fs, "Game/Levels/One.W08", data, sizeof(data));
    FS08_create_folder(&fs, "Game/Levels/Old");
    FS08_write(&fs, "Game/Levels/Old/Zero.W08", data, 513);
  }
  if (what & LEVELS) {
    FS08_write(&fs, "Game/Levels/Two.W08", data, 16384);
  }
  size = load("Tests/Big.E08", data, sizeof(data));
  if (what & BIG) {
    FS08_create_folder(&fs, "Big");
    FS08_write(&fs, "Big/Big.E08", data, size);
  }
  if (what & GAME) {
    data[3] = 0; /* The same program, but model 1 is enough for it */
    FS08_write(&fs, "Game/Game.E08", data, size);
  }
  P08_insert_disk(&p08, 0, buffer, P08_DISK_SIZE, false);
}

static void test_install(P08_Model model) {
  turn_on(model, true);
  SHOWS("c:", "The disk is not formatted, see FORMAT.");
  SHOWS("sys c:", "The disk is not formatted, see FORMAT.");
  SHOWS("sys a:", "it is already there.");
  SHOWS("format", "FORMAT drive: [label]");
  SHOWS("format b: 1234567890123", "The label can be 12");
  type("cls\nformat c:\n");
  CHECK(wait_for("Continue? (Y/N)"));
  type("n");
  CHECK(wait_prompt());
  SHOWS("dir c:", "The disk is not formatted");

  type("cls\ninstall\n");
  CHECK(wait_for("from the disk in drive C. Continue? (Y/N)"));
  type("y");
  CHECK(wait_for("Ready") && wait_prompt());
  CHECK(on_screen("the computer can start from it."));
  CHECK(no_damage() && same(0, "DOS/Command.E08", 2, "DOS/Command.E08") &&
        same(0, "DOS/Format.E08", 2, "DOS/Format.E08"));
  FS08 fs = disk(2);
  CHECK(strcmp(FS08_label(&fs), "Hard drive") == 0);

  /* It starts without the floppy, and keeps the files the next time */
  P08_eject_disk(&p08, 0);
  type("restart\n");
  frames(300);
  CHECK(wait_for("DOS08 version 1.0") && wait_prompt());
  CHECK(strcmp(last_row(), "C:\\>") == 0);
  RUN("md Mine");
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  RUN("a:");
  type("cls\ninstall\n");
  CHECK(wait_for("(Y/N)"));
  type("n");
  frames(60);
  CHECK(wait_for("Ready") && wait_prompt() && exists(2, "Mine"));
  SHOWS("sys c:", "it is already there.");

  /* The levels cannot be installed without the game */
  insert_programs(LEVELS);
  SHOWS("install", "This can only be installed after Game");
  CHECK(!exists(2, "Game"));

  insert_programs(GAME);
  type("cls\ninstall\n");
  CHECK(wait_for("Install Game on drive C? (Y/N)"));
  type("n");
  CHECK(wait_prompt() && !exists(2, "Game"));
  SHOWS("install a:", "Install it on another drive");
  type("cls\ninstall\n");
  CHECK(wait_for("Install Game on drive C? (Y/N)"));
  type("y");
  CHECK(wait_for("is installed. To start it, write Game") && wait_prompt());
  CHECK(no_damage() && same(0, "Game/Game.E08", 2, "Game/Game.E08") &&
        same(0, "Game/Levels/One.W08", 2, "Game/Levels/One.W08") &&
        same(0, "Game/Levels/Old/Zero.W08", 2, "Game/Levels/Old/Zero.W08"));
  insert_programs(LEVELS);
  type("cls\ninstall\n");
  CHECK(wait_for("Install more files for Game on drive C? (Y/N)"));
  type("y");
  CHECK(wait_for("the files are installed.") && wait_prompt());
  CHECK(no_damage() && exists(2, "Game/Levels/One.W08") &&
        same(0, "Game/Levels/Two.W08", 2, "Game/Levels/Two.W08"));

  /* The game starts from any folder, and DOS returns to the same one */
  P08_eject_disk(&p08, 0);
  RUN("c:");
  RUN("cd mine");
  for (int i = 0; i < 2; i++) {
    type("cls\ngame fast\n");
    CHECK(wait_for("Arguments: [fast]"));
    type(" ");
    frames(30);
    CHECK(wait_prompt() && strcmp(last_row(), "C:\\Mine>") == 0);
    CHECK(exists(2, "Game/Not closed.W08"));
    RUN("del \"\\game\\not closed.w08\"");
  }
  CHECK(no_damage());

  /* DOS is on a floppy, the game on the hard drive */
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  type("restart\n");
  frames(300);
  CHECK(wait_for("DOS08 version 1.0") && wait_prompt());
  SHOWS("game", "There is no such command or program.");
  RUN("c:");
  type("cls\ngame\n");
  CHECK(wait_for("Arguments: []"));
  type(" ");
  frames(30);
  CHECK(wait_prompt() && strcmp(last_row(), "C:\\>") == 0);

  P08_eject_disk(&p08, 0);
  type("restart\n");
  frames(300);
  CHECK(wait_for("DOS08 version 1.0") && wait_prompt());

  /* Not enough memory, but the user can install it for another computer */
  insert_programs(LEVELS | BIG);
  type("cls\na:install\n");
  CHECK(wait_for("Install more files for Game"));
  type("n");
  CHECK(wait_for("Install Big on drive C? (Y/N)"));
  CHECK(on_screen("Big needs 160K memory, this computer has 32K") ==
        (model == P08_MODEL_1));
  type("y");
  CHECK(wait_for("Big is installed") && wait_prompt() &&
        same(0, "Big/Big.E08", 2, "Big/Big.E08") && no_damage());
}

/* The disk of DOS without Setup, it starts with the prompt */
static void load_prompt_disk(void) {
  static const char text[] = "@FORMAT C: Hard drive\n@SYS C:\n@ECHO Ready\n";
  FS08 fs;
  load("Release/Disks/DOS08.K08", image, sizeof(image));
  FS08_open(&fs, image, sizeof(image));
  FS08_delete(&fs, "Startup.B08");
  FS08_delete(&fs, "Setup.E08");
  FS08_write(&fs, "Install.B08", (const uint8_t *)text,
             sizeof(text) - 1);
}

/*----------------------------------- Setup ----------------------------------*/

static void start(P08_Model model, bool hard_drive) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  if (hard_drive) {
    P08_insert_disk(&p08, 2, hard, sizeof(hard), false);
  }
}

static void key(uint8_t code) {
  P08_press_key(&p08, code);
  frames(10);
}

/* The option with this text is selected */
static bool is_selected(const char *text) {
  const uint8_t *vram =
      p08.model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  for (int row = 14; row <= 16; row += 2) {
    const uint8_t *place = vram + row * 80 + 6;
    bool same = true;
    for (int i = 0; text[i]; i++) {
      same &= place[i + 1] == ((uint8_t)text[i] | 0x80);
    }
    if (same) {
      return true;
    }
  }
  return false;
}

static bool selected(const char *text) {
  for (int i = 0; i < 60 && !is_selected(text); i++) {
    frames(1);
  }
  return is_selected(text);
}

/* The hard drive has these from now on, the old Command is damaged */
static void prepare(bool dos, bool files) {
  static uint8_t data[30000];
  FS08 fs;
  for (size_t i = 0; i < sizeof(data); i++) {
    data[i] = i * 3 + i / 256;
  }
  FS08_format(hard, sizeof(hard), "My drive");
  FS08_open(&fs, hard, sizeof(hard));
  if (files) {
    FS08_write(&fs, "Mine.W08", data, sizeof(data));
    FS08_create_folder(&fs, "Games");
    FS08_write(&fs, "Games/Data.W08", data, 5000);
  }
  if (dos) {
    FS08_create_folder(&fs, "DOS");
    FS08_write(&fs, "DOS/Command.E08", data, 9000);
    FS08_write(&fs, "DOS/My tool.E08", data, 700);
  }
}

static bool file_is_good(const char *path, uint32_t size) {
  static uint8_t data[30000];
  FS08 fs = disk(2);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.size != size) {
    return false;
  }
  FS08_read(&fs, &file, data);
  for (uint32_t i = 0; i < size; i++) {
    if (data[i] != (uint8_t)(i * 3 + i / 256)) {
      return false;
    }
  }
  return true;
}

static bool files_are_good(void) {
  return file_is_good("Mine.W08", 30000) && file_is_good("Games/Data.W08", 5000);
}

static bool dos_is_good(void) {
  FS08 fs = disk(2);
  return same(0, "DOS/Command.E08", 2, "DOS/Command.E08") &&
         same(0, "DOS/Edit.E08", 2, "DOS/Edit.E08") &&
         same(0, "DOS/Format.E08", 2, "DOS/Format.E08") &&
         same(0, "DOS/Sys.E08", 2, "DOS/Sys.E08") && !exists(2, "Setup.E08") &&
         !exists(2, "Startup.B08") &&
         memcmp(fs.data, p08.drives[0].data, 0x1E0) == 0 &&
         memcmp(fs.data + 512, p08.drives[0].data + 512, 7 * 512) == 0;
}

static bool hard_is_unchanged(void) {
  return memcmp(p08.drives[2].data, hard, sizeof(hard)) == 0;
}

/* A power cut can leave blocks that belong to no file, that is only space */
static int real_problems;

static void count_problem(const char *problem) {
  real_problems += !strstr(problem, "belong to no file");
}

static bool no_real_damage(void) {
  FS08 fs = disk(2);
  real_problems = 0;
  FS08_check(&fs, count_problem);
  return real_problems == 0;
}

/* The end of a good installation */
static void restart(bool lost_space) {
  CHECK(wait_for("DOS08 is installed."));
  CHECK(dos_is_good() && (lost_space ? no_real_damage() : no_damage()));
  key('\n');
  CHECK(on_screen("The disk is still in the drive."));
  P08_eject_disk(&p08, 0);
  key('\n');
  CHECK(wait_for("Basic Input/Output System"));
  CHECK(wait_for("DOS08 version 1.0") && wait_prompt());
  CHECK(strcmp(last_row(), "C:\\>") == 0);
}

static void test_setup(P08_Model model) {
  /* Without a hard drive */
  start(model, false);
  CHECK(wait_for("Welcome to Setup."));
  key('x');
  key('\n');
  CHECK(wait_for("Setup cannot use the hard drive."));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && on_screen("DOS08 is running from the floppy disk."));
  SHOWS("mem", "Main memory");

  /* A new hard drive: nothing is written before the decision */
  memset(hard, 0, sizeof(hard));
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  type("setup\n");
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("The hard drive is not formatted yet."));
  key(P08_KEY_ESCAPE);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("not formatted yet.") && selected("Format the hard drive"));
  key(P08_KEY_DOWN);
  CHECK(selected("Go back"));
  key('\n');
  CHECK(wait_for("Welcome to Setup.") && hard_is_unchanged());
  key('\n');
  CHECK(wait_for("not formatted yet."));
  P08_press_key(&p08, '\n');
  int last = 0;
  bool bar_is_good = true;
  for (int i = 0; i < 1200 && !on_screen("DOS08 is installed."); i++) {
    frames(1);
    int percent;
    if (sscanf(row(12) + strspn(row(12), " "), "%d%%", &percent) == 1) {
      bar_is_good &= percent >= last && percent <= 100;
      last = percent;
    }
  }
  CHECK(bar_is_good && last >= 80);
  restart(false);
  FS08 fs = disk(2);
  CHECK(strcmp(FS08_label(&fs), "Hard drive") == 0);

  /* It is not possible from the hard drive */
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  SHOWS("a:setup", "Setup only works from the floppy disk of DOS08.");

  /* Files without DOS: they stay */
  prepare(false, true);
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("There is no DOS on the hard drive"));
  CHECK(selected("Install DOS08, and keep my files"));
  key('\n');
  restart(false);
  CHECK(files_are_good());

  /* Upgrade */
  prepare(true, true);
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("DOS08 is already on the hard drive."));
  CHECK(selected("Upgrade DOS08, and keep my files"));
  key('\n');
  restart(false);
  CHECK(files_are_good() && file_is_good("DOS/My tool.E08", 700));
  fs = disk(2);
  CHECK(strcmp(FS08_label(&fs), "My drive") == 0);

  /* Delete everything: "No" is the first answer */
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("already on the hard drive."));
  key(P08_KEY_UP);
  CHECK(selected("Delete everything"));
  key('\n');
  CHECK(wait_for("WARNING!") && selected("No, go back"));
  key('\n');
  CHECK(wait_for("already on the hard drive.") && hard_is_unchanged());
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("WARNING!"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_for("already on the hard drive.") && hard_is_unchanged());
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("WARNING!"));
  key(P08_KEY_DOWN);
  CHECK(selected("Yes, delete everything"));
  key('\n');
  restart(false);
  CHECK(!exists(2, "Mine.W08") && !exists(2, "DOS/My tool.E08"));

  /* The hard drive is full */
  static uint8_t filler[P08_HARD_SIZE];
  prepare(false, true);
  FS08_open(&fs, hard, sizeof(hard));
  FS08_write(&fs, "Filler.W08", filler, FS08_free_space(&fs) - 9000);
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("There is no DOS"));
  key('\n');
  CHECK(wait_for("The hard drive is full.") && files_are_good() && no_damage());

  /* The disk is taken out while it is copying, then it is tried again */
  prepare(true, true);
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("already on the hard drive."));
  key('\n');
  CHECK(wait_for("Copying Format"));
  P08_eject_disk(&p08, 0);
  CHECK(wait_for("The installation is not complete."));
  CHECK(files_are_good() && no_damage());
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  key('\n');
  CHECK(wait_for("already on the hard drive."));
  key('\n');
  restart(false);
  CHECK(files_are_good() && file_is_good("DOS/My tool.E08", 700));
}

/* The power goes out during an upgrade: the files of the user are safe, and
   Setup can be started again */
static void test_power(P08_Model model) {
  static P08 before;
  prepare(true, true);
  start(model, true);
  CHECK(wait_for("Welcome to Setup."));
  key('\n');
  CHECK(wait_for("already on the hard drive."));
  P08_press_key(&p08, '\n');
  before = p08;
  int length = 0;
  while (!on_screen("DOS08 is installed.") && length < 3000) {
    frames(1);
    length++;
  }
  int bad = 0;
  for (int i = 0; i < 60; i++) {
    p08 = before;
    frames(rand() % length);
    for (int j = rand() % 8000; j > 0; j--) { /* In the middle of a frame */
      C080_step(&p08.cpu);
    }
    bad += !files_are_good() || !no_real_damage() ||
           !file_is_good("DOS/My tool.E08", 700);
    if (i % 10 == 0) {
      memcpy(hard, p08.drives[2].data, sizeof(hard));
      start(model, true);
      CHECK(wait_for("Welcome to Setup."));
      key('\n');
      CHECK(wait_for("already on the hard drive."));
      key('\n');
      restart(true);
      CHECK(files_are_good());
    }
  }
  CHECK(bad == 0);
}

int main(int argc, char *argv[]) {
  if (argc < 4) {
    printf("Usage: %s BUILD_FOLDER MODEL PART\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  load_prompt_disk();
  switch (atoi(argv[3])) {
  case 1:
    test_commands(model);
    break;
  case 2:
    test_sizes(model);
    test_programs(model);
    break;
  case 3:
    test_install(model);
    break;
  default:
    load("Release/Disks/DOS08.K08", image, sizeof(image));
    test_setup(model);
    test_power(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
