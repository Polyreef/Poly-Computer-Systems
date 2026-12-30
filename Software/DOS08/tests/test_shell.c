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
| FILE        | test_shell.c                                                   |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | DOS08 - SHELL                                                  |
+-------------+---------------------------------------------------------------*/

#include "addresses.h"
#include "dos_test.h"

/* The text of a panel, row 0 is its first file. Without the spaces at the end.
 */
static const char *file_row(int panel, int number) {
  static char text[40];
  char line[90];
  snprintf(line, sizeof(line), "%-80s", row(number + 2));
  memcpy(text, line + panel * 40 + 2, 22);
  text[22] = '\0';
  for (int i = 21; i >= 0 && text[i] == ' '; i--) {
    text[i] = '\0';
  }
  return text;
}

/* "One|Two|Three": every file of the panel */
static bool panel_is(int panel, const char *files) {
  char text[600] = "";
  for (int i = 0; i < 19 && *file_row(panel, i); i++) {
    if (i) {
      strcat(text, "|");
    }
    strcat(text, file_row(panel, i));
  }
  if (strcmp(text, files) != 0) {
    printf("  Shown: \"%s\"\n  Right: \"%s\"\n", text, files);
    return false;
  }
  return true;
}

/* Waits until SHELL, or a program that it has started, waits for a key */
static void settle(void) {
  int waiting = 0;
  for (int i = 0; i < 6000; i++) {
    frames(1);
    int prg = p08.cpu.reg_prg;
    bool waits =
        p08.key_count == 0 && ((prg >= ADDRESS(dos08_shell, con_event) &&
                                prg < ADDRESS(dos08_shell, con_event_end)) ||
                               (prg >= ADDRESS(dos08_edit, con_event) &&
                                prg < ADDRESS(dos08_edit, con_event_end)) ||
                               (prg >= ADDRESS(auto, text_get_key) &&
                                prg < ADDRESS(auto, text_read_line)));
    waiting = waits ? waiting + 1 : 0;
    if (waiting == 10) {
      return;
    }
  }
  printf("Nothing waits for a key, PRG = %04X\n", p08.cpu.reg_prg);
  failures++;
}

static bool in_shell(void) {
  for (int i = 0; i < 10; i++) { /* Reading a full floppy disk takes seconds */
    settle();
    if (strncmp(row(24), "F1 Help", 7) == 0 && strstr(row(0), " SHELL")) {
      return true;
    }
    frames(60);
  }
  return false;
}

static void press_key(uint8_t code) {
  P08_press_key(&p08, code);
  settle();
}

static void write_text(const char *text) {
  for (; *text; text++) {
    press_key(*text);
  }
}

static void click_on(int column, int line, uint8_t button) {
  P08_set_mouse(&p08, column * 4 + 1, line * 8 + 3, 0);
  frames(3);
  P08_set_mouse(&p08, column * 4 + 1, line * 8 + 3, button);
  frames(5);
  P08_set_mouse(&p08, column * 4 + 1, line * 8 + 3, 0);
  settle();
}

#define F(number) (P08_KEY_F1 + (number) - 1)

/* The drive menu: the first item is A */
static void change_drive(int drive) {
  press_key(F(9));
  for (int i = 0; i < drive; i++) {
    press_key(P08_KEY_DOWN);
  }
  press_key('\n');
}

static void change_order(int order) {
  press_key(F(10));
  for (int i = 0; i < 3; i++) {
    press_key(P08_KEY_RIGHT);
  }
  for (int i = 0; i < order; i++) {
    press_key(P08_KEY_DOWN);
  }
  press_key('\n');
}

static void answer(const char *question, uint8_t key) {
  CHECK(wait_for(question));
  press_key(key);
}

/* The left panel is B:\, the right one A:\Work */
static void start_shell(P08_Model model) {
  turn_on(model, false);
  RUN("b:");
  RUN("md Texts");
  RUN("md Texts\\Old");
  RUN("md a:\\Work");
  put_file("Zebra.T08", "Zebra");
  put_file("apple.T08", "An apple, and it is longer");
  put_file("Middle.W08", "Middle");
  put_file("Hello.B08", "@echo Hello from a batch file\n");
  put_file("Texts/One.T08", "One");
  put_file("Texts/Old/Two.T08", "Two");
  type("shell\n");
  CHECK(in_shell());
  press_key('\t');
  change_drive(0);
  press_key(P08_KEY_END); /* Work is the last or the second folder */
  press_key(P08_KEY_HOME);
  while (strstr(row(23), "A:>") && *file_row(1, 0) &&
         strcmp(file_row(1, 1), "Work") != 0) {
    printf("  Work is not there\n");
    failures++;
    return;
  }
  press_key(P08_KEY_DOWN);
  press_key('\n');
  CHECK(panel_is(1, ".."));
  press_key('\t');
}

static void test_files(P08_Model model) {
  start_shell(model);
  CHECK(panel_is(0, "Texts|apple.T08|Hello.B08|Middle.W08|Zebra.T08"));
  CHECK(on_screen("A:\\Work"));

  /* The order */
  change_order(1);
  CHECK(panel_is(0, "Texts|Hello.B08|apple.T08|Zebra.T08|Middle.W08"));
  change_order(2);
  CHECK(panel_is(0, "Texts|Hello.B08|apple.T08|Middle.W08|Zebra.T08"));
  change_order(0);
  CHECK(panel_is(0, "Texts|apple.T08|Hello.B08|Middle.W08|Zebra.T08"));

  /* Copying one file, then some of them */
  press_key(P08_KEY_HOME);
  press_key(P08_KEY_DOWN);
  press_key(F(5));
  answer("Copy apple.T08?", 'n');
  CHECK(!exists(0, "Work/apple.T08"));
  press_key(F(5));
  answer("Copy apple.T08?", 'y');
  CHECK(same(1, "apple.T08", 0, "Work/apple.T08") && in_shell());
  CHECK(panel_is(1, "..|apple.T08"));
  press_key(P08_KEY_HOME);
  press_key(' '); /* The folder */
  press_key(P08_KEY_END);
  press_key(' ');
  CHECK(strstr(row(21), "2 selected") != NULL);
  press_key(F(5));
  answer("Copy 2 selected?", 'y');
  CHECK(in_shell() && file_is(0, "Work/Texts/One.T08", "One") &&
        file_is(0, "Work/Texts/Old/Two.T08", "Two") &&
        file_is(0, "Work/Zebra.T08", "Zebra"));
  CHECK(!exists(0, "Work/Middle.W08") && no_damage());

  /* It asks before it replaces a file */
  put_file("apple.T08", "New");
  press_key(18);
  press_key(P08_KEY_HOME);
  press_key(P08_KEY_DOWN);
  press_key(F(5));
  answer("Copy apple.T08?", 'y');
  answer("apple.T08 already exists. Replace it?", 'n');
  CHECK(in_shell() && !file_is(0, "Work/apple.T08", "New"));
  press_key(F(5));
  answer("Copy apple.T08?", 'y');
  answer("apple.T08 already exists. Replace it?", 'y');
  CHECK(in_shell() && file_is(0, "Work/apple.T08", "New"));

  /* Moving: a folder with everything in it */
  press_key(P08_KEY_HOME);
  press_key(F(6));
  answer("Move Texts?", 'y');
  while (on_screen("Replace it?")) {
    press_key('y');
    frames(60);
  }
  CHECK(in_shell() && !exists(1, "Texts") &&
        file_is(0, "Work/Texts/Old/Two.T08", "Two"));

  /* New folder, another name, deleting */
  press_key(F(7));
  CHECK(wait_for("New folder"));
  write_text("Fresh\n");
  CHECK(exists(1, "Fresh") && strcmp(file_row(0, 0), "Fresh") == 0);
  press_key(F(2));
  CHECK(wait_for("New name"));
  press_key(P08_KEY_END);
  write_text("er\n");
  CHECK(exists(1, "Fresher") && !exists(1, "Fresh"));
  press_key(F(7));
  CHECK(wait_for("New folder"));
  write_text("fresher\n");
  CHECK(on_screen("already"));
  press_key('\n');
  press_key(F(7));
  CHECK(wait_for("New folder"));
  press_key(P08_KEY_ESCAPE);
  press_key(P08_KEY_HOME);
  press_key(F(8));
  answer("Delete Fresher?", 'y');
  CHECK(in_shell() && !exists(1, "Fresher"));
  CHECK(panel_is(0, "apple.T08|Hello.B08|Middle.W08|Zebra.T08"));

  /* A folder is not copied into itself, or to the same place */
  press_key('\t');
  press_key(P08_KEY_BACKSPACE);
  CHECK(on_screen("\x10 A:\\ ") || strstr(row(1), "A:\\") != NULL);
  press_key('\t');
  change_drive(0);
  CHECK(panel_is(0, "DOS|Work|Install.B08|Read me.T08"));
  press_key(F(5));
  CHECK(wait_for("Both panels show the same folder."));
  press_key('\n');
  press_key('\t');
  press_key(P08_KEY_HOME);
  press_key(P08_KEY_DOWN);
  press_key('\n');
  press_key(P08_KEY_HOME);
  press_key(P08_KEY_DOWN);
  press_key('\n'); /* A:\Work\Texts */
  CHECK(strstr(row(1), "A:\\Work\\Texts") != NULL);
  press_key('\t');
  press_key(P08_KEY_HOME);
  press_key(P08_KEY_DOWN);
  press_key(F(5));
  answer("Copy Work?", 'y');
  CHECK(wait_for("A folder cannot be copied into itself."));
  press_key('\n');
  CHECK(in_shell() && !exists(0, "Work/Texts/Work") && no_damage());

  /* Everything in a folder */
  press_key('\t');
  press_key(1);
  CHECK(strstr(row(21), "2 selected") != NULL);
  press_key(F(8));
  answer("Delete 2 selected?", 'y');
  CHECK(in_shell() && panel_is(1, "..") && !exists(0, "Work/Texts/Old") &&
        exists(0, "Work/Texts") && no_damage());
}

static void test_running(P08_Model model) {
  start_shell(model);

  /* A command, then it is there again */
  write_text("echo Typed\n");
  CHECK(wait_for("Press a key"));
  CHECK(on_screen("Typed"));
  press_key(' ');
  CHECK(in_shell() &&
        panel_is(0, "Texts|apple.T08|Hello.B08|Middle.W08|Zebra.T08") &&
        strstr(row(1), "A:\\Work") != NULL);

  /* A batch file, a program and the text editor */
  press_key(P08_KEY_DOWN);
  press_key(P08_KEY_DOWN);
  press_key('\n');
  CHECK(wait_for("Hello from a batch file") && wait_for("Press a key"));
  press_key(' ');
  CHECK(in_shell());
  press_key(P08_KEY_UP); /* The cursor stayed on Hello.B08 */
  press_key(F(3));
  CHECK(wait_for("An apple, and it is longer") && wait_for("Press a key"));
  press_key(' ');
  CHECK(in_shell());
  press_key(F(4));
  CHECK(wait_for("apple.T08") && wait_for("Search"));
  CHECK(strstr(row(1), "An apple, and it is longer") != NULL);
  press_key(P08_KEY_ESCAPE);
  if (!strstr(row(0), "SHELL")) {
    press_key(P08_KEY_F1 + 9);
    press_key(P08_KEY_UP); /* The last item is Quit */
    press_key('\n');
  }
  CHECK(in_shell());

  /* Folders with Enter and Backspace, the cursor goes back to the folder */
  press_key(P08_KEY_HOME);
  press_key('\n');
  CHECK(panel_is(0, "..|Old|One.T08"));
  write_text("dir > here\n");
  CHECK(wait_for("Press a key"));
  press_key(' ');
  CHECK(in_shell() && contains(1, "Texts/here.T08", "One.T08"));
  CHECK(panel_is(0, "..|Old|here.T08|One.T08"));
  press_key(P08_KEY_BACKSPACE);
  press_key('\n');
  CHECK(panel_is(0, "..|Old|here.T08|One.T08"));

  /* The mouse: a file, another panel, the second click opens it */
  click_on(5, 3, 1);
  click_on(5, 3, 1);
  CHECK(panel_is(0, "..|Two.T08"));
  click_on(5, 2, 1);
  if (strcmp(file_row(0, 1), "Two.T08") == 0) {
    click_on(5, 2, 1);
  }
  CHECK(panel_is(0, "..|Old|here.T08|One.T08"));
  click_on(5, 4, 2);
  click_on(5, 5, 2);
  CHECK(strstr(row(21), "2 selected") != NULL);
  click_on(45, 2, 1);
  CHECK(strstr(row(23), "A:>") != NULL);
  click_on(5, 4, 1);
  click_on(33, 24, 1); /* F5 */
  answer("Copy 2 selected?", 'y');
  CHECK(in_shell() && file_is(0, "Work/One.T08", "One") &&
        exists(0, "Work/here.T08"));
  click_on(3, 0, 1);
  CHECK(on_screen("Select all"));
  press_key(P08_KEY_ESCAPE);

  /* The end: DOS is in this folder */
  press_key(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && strcmp(last_row(), "B:\\Texts>") == 0);
  CHECK(no_damage());

  /* It is not on the disk of the panel any more */
  RUN("a:");
  RUN("cd \\");
  P08_eject_disk(&p08, 1);
  type("shell\n");
  CHECK(in_shell());
  change_drive(1);
  CHECK(on_screen("There is no disk"));
  press_key(F(5));
  press_key('\n');
  press_key(P08_KEY_DOWN);
  press_key(P08_KEY_END);
  press_key('\n');
  change_drive(0);
  CHECK(panel_is(0, "DOS|Work|Install.B08|Read me.T08") ||
        panel_is(1, "DOS|Work|Install.B08|Read me.T08"));
  CHECK(no_damage());
}

/* What DOS keeps in the memory is there after a program that uses all of it */
static void test_memory(P08_Model model) {
  turn_on(model, false);
  RUN("set colour=Red");
  type("edit\n");
  settle();
  CHECK(on_screen("Search") && exists(0, "DOS/Memory.W08"));
  press_key(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && !exists(0, "DOS/Memory.W08"));
  press(P08_KEY_UP);
  CHECK(strcmp(last_row(), "A:\\>edit") == 0);
  press(P08_KEY_ESCAPE);
  RUN("echo %colour%");
  CHECK(on_screen("Red"));
  put_file("Try.B08", "@echo off\nedit\necho After %colour%\n");
  type("b:\\try\n");
  settle();
  CHECK(on_screen("Search"));
  press_key(P08_KEY_ESCAPE);
  CHECK(wait_for("After Red") && wait_prompt());

  /* The disk cannot be written: only the settings are lost */
  FS08 fs = disk(0);
  static uint8_t protected_disk[P08_DISK_SIZE];
  memcpy(protected_disk, fs.data, P08_DISK_SIZE);
  P08_insert_disk(&p08, 0, protected_disk, P08_DISK_SIZE, true);
  type("cls\n");
  wait_prompt();
  type("edit\n");
  settle();
  CHECK(on_screen("Search"));
  press_key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  RUN("echo [%colour%]");
  CHECK(on_screen("[]"));
  RUN("set colour=Blue");
  RUN("echo %colour%");
  CHECK(on_screen("Blue"));
  type("shell\n");
  CHECK(in_shell());
  press_key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  RUN("dir");
  CHECK(on_screen("3 file(s)") && no_damage());
}

/* A folder with more files than a panel can show */
static void test_many(P08_Model model) {
  turn_on(model, false);
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  for (int i = 0; i < 150; i++) {
    char name[30];
    snprintf(name, sizeof(name), "File %03d.W08", (i * 67) % 150);
    FS08_write(&fs, name, (const uint8_t *)name, i);
  }
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  RUN("b:");
  type("shell\n");
  CHECK(in_shell());
  CHECK(on_screen("128 or more"));
  for (int i = 0; i + 1 < 19; i++) {
    char first[30];
    strcpy(first, file_row(0, i));
    CHECK(strcmp(first, file_row(0, i + 1)) < 0);
  }
  press_key(P08_KEY_END);
  char last[30];
  strcpy(last, file_row(0, 18));
  press_key(P08_KEY_UP);
  CHECK(strcmp(file_row(0, 18), last) == 0);
  press_key(P08_KEY_PAGE_UP);
  press_key(P08_KEY_PAGE_UP);
  CHECK(strcmp(file_row(0, 18), last) < 0);
  press_key(P08_KEY_HOME);
  press_key(1);
  CHECK(on_screen("128 selected"));
  press_key(F(8));
  answer("Delete 128 selected?", 'y');
  CHECK(in_shell() && on_screen("22 entries") && no_damage());

  /* The disk becomes full */
  press_key('\t');
  change_drive(0);
  fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  static uint8_t large[P08_DISK_SIZE];
  size_t size = P08_DISK_SIZE;
  while (FS08_write(&fs, "Full.W08", large, size) != FS08_OK) {
    size -= 2048;
  }
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  press_key('\t');
  press_key(18);
  press_key('\t');
  press_key(P08_KEY_HOME);
  press_key(F(5)); /* The folder DOS does not fit */
  answer("Copy DOS?", 'y');
  CHECK(wait_for("The disk is full."));
  press_key('\n');
  CHECK(in_shell() && no_damage());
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
    test_files(model);
    break;
  case 2:
    test_running(model);
    break;
  case 3:
    test_many(model);
    break;
  case 4:
    test_memory(model);
    break;
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
