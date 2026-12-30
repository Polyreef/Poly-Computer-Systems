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
| FILE        | test_command.c                                                 |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | DOS08 - the command line and batches                           |
+-------------+---------------------------------------------------------------*/

#include "dos_test.h"

#include "dos_test.h"

/*-------------------------------- Command line ------------------------------*/

static void test_line(P08_Model model) {
  turn_on(model, false);

  /* Editing */
  type("cls\n");
  wait_prompt();
  type("ehoo Red");
  press(P08_KEY_HOME);
  press(P08_KEY_RIGHT);
  type("c");
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  press(P08_KEY_DELETE);
  press(P08_KEY_END);
  type("x");
  press(P08_KEY_BACKSPACE);
  CHECK(strcmp(last_row(), "A:\\>echo Red") == 0);
  type("\n");
  frames(10);
  CHECK(wait_prompt() && shows_only("Red"));

  /* An empty line does nothing */
  type("\n");
  frames(10);
  CHECK(wait_prompt() && shows_only("Red"));
  put_file("Empty.B08", "@echo One\n\n\n@echo Two\n");
  IS("b:\\empty", "One|Two");

  /* The earlier commands */
  RUN("echo Blue");
  RUN("echo Blue"); /* Only once */
  type("Green");
  press(P08_KEY_UP); /* cls from RUN is one of them */
  CHECK(strcmp(last_row(), "A:\\>echo Blue") == 0);
  press(P08_KEY_UP);
  press(P08_KEY_UP);
  CHECK(strcmp(last_row(), "A:\\>echo Blue") == 0);
  press(P08_KEY_DOWN);
  CHECK(strcmp(last_row(), "A:\\>cls") == 0);
  press(P08_KEY_ESCAPE);
  CHECK(strcmp(last_row(), "A:\\>") == 0);

  /* It keeps them while a program is running, and a lot of them do not hurt */
  RUN("tree");
  press(P08_KEY_UP);
  CHECK(strcmp(last_row(), "A:\\>tree") == 0);
  press(P08_KEY_ESCAPE);
  for (int i = 0; i < 12; i++) {
    char command[80];
    snprintf(command, sizeof(command), "echo %d.........................", i);
    RUN(command);
  }
  press(P08_KEY_UP);
  CHECK(strncmp(last_row(), "A:\\>echo 11.", 12) == 0);
  for (int i = 0; i < 40; i++) {
    press(P08_KEY_UP);
  }
  CHECK(strncmp(last_row(), "A:\\>", 4) == 0);
  press(P08_KEY_ESCAPE);

  /* Tab: names with spaces, more of them, folders */
  type("type re");
  press(P08_KEY_TAB);
  frames(30);
  CHECK(strcmp(last_row(), "A:\\>type \"Read me.T08\"") == 0);
  press(P08_KEY_ESCAPE);
  type("dir do");
  press(P08_KEY_TAB);
  frames(30);
  CHECK(strncmp(last_row(), "A:\\>dir DOS", 11) == 0);
  press(P08_KEY_ESCAPE);
  type("dir dos\\s");
  press(P08_KEY_TAB);
  frames(60);
  CHECK(strcmp(last_row(), "A:\\>dir dos\\Sys.E08") == 0);
  press(P08_KEY_TAB);
  frames(60);
  CHECK(strcmp(last_row(), "A:\\>dir dos\\Shell.E08") == 0);
  press(P08_KEY_TAB);
  frames(60);
  CHECK(strcmp(last_row(), "A:\\>dir dos\\Sort.E08") == 0);
  press(P08_KEY_TAB);
  frames(60);
  CHECK(strcmp(last_row(), "A:\\>dir dos\\Sys.E08") == 0);
  press(P08_KEY_ESCAPE);
  type("dir qq");
  press(P08_KEY_TAB);
  frames(60);
  CHECK(strcmp(last_row(), "A:\\>dir qq") == 0);
  press(P08_KEY_ESCAPE);

  /* A long command is 2 rows, and it cannot be longer than its limit */
  type("cls\n");
  wait_prompt();
  type("echo ");
  for (int i = 0; i < 130; i++) {
    type("w");
  }
  type("\n");
  frames(30);
  int count = 0;
  for (int i = 0; i < 25; i++) {
    for (const char *c = row(i); *c; c++) {
      count += *c == 'w';
    }
  }
  CHECK(wait_prompt() && count == 2 * 95);
  CHECK(no_damage());
}

/*--------------------------------- Redirection ------------------------------*/

static void test_redirection(P08_Model model) {
  turn_on(model, false);
  RUN("b:");
  RUN("echo One> list");
  CHECK(file_is(1, "list.T08", "One\n"));
  RUN("echo Two >>list");
  RUN("echo Three >> list.t08");
  CHECK(file_is(1, "list.T08", "One\nTwo\nThree\n"));
  RUN("echo Four > \"my list.V08\"");
  CHECK(file_is(1, "my list.V08", "Four\n"));
  IS("echo \"a > b | c\"", "\"a > b | c\"");
  RUN("echo New >> other");
  CHECK(file_is(1, "other.T08", "New\n"));

  /* Longer than a sector, the end of the first one is in the middle of a line
   */
  static char expected[8000];
  expected[0] = '\0';
  for (int i = 0; i < 60; i++) {
    strcat(expected, "123456789012345678901234567890123456789\n");
  }
  put_file("long.T08", expected);
  RUN("type long.t08 > copy");
  CHECK(file_is(1, "copy.T08", expected));
  RUN("type long.t08 >> copy");
  static char twice[8000];
  snprintf(twice, sizeof(twice), "%s%s", expected, expected);
  CHECK(file_is(1, "copy.T08", twice));
  RUN("echo End>> copy");
  strcat(twice, "End\n");
  CHECK(file_is(1, "copy.T08", twice));

  /* Of a program, also when it reads the same disk */
  RUN("find \"9\" long.t08 > found");
  strcpy(twice, "---------- long.T08\n");
  strcat(twice, expected);
  CHECK(file_is(1, "found.T08", twice));
  RUN("a:\\dos\\tree a: /f > tree");
  CHECK(contains(1, "tree.T08", "\\---DOS\n") &&
        contains(1, "tree.T08", "Command.E08\n"));

  /* < and | */
  put_file("names.T08", "pear\nApple\nfig\n\nbanana");
  IS("sort < names.t08", "Apple|banana|fig|pear");
  IS("sort names.t08 /r", "pear|fig|banana|Apple");
  IS("type names.t08 | sort | find \"a\"", "Apple|banana|pear");
  RUN("type names.t08 | sort > sorted");
  CHECK(file_is(1, "sorted.T08", "\nApple\nbanana\nfig\npear\n"));
  RUN("sort < names.t08 >> sorted");
  CHECK(file_is(1, "sorted.T08",
                "\nApple\nbanana\nfig\npear\n\nApple\nbanana\nfig\npear\n"));
  CHECK(!exists(0, "DOS/Pipe 1.W08") && !exists(0, "DOS/Pipe 2.W08"));
  CHECK(!exists(1, "DOS out.W08"));

  /* Problems: the old file stays */
  SHOWS("echo x > nothing\\list", "There is no such file or folder.");
  SHOWS("echo x > d:list", "There is no such drive.");
  SHOWS("echo x >", "Something is missing after the command");
  SHOWS("sort < nothing", "There is no such file or folder.");
  SHOWS("sort", "Something is missing after the command");
  SHOWS("echo x > wrong/", "There is no such file or folder.");
  static uint8_t large[P08_DISK_SIZE]; /* Less than 3K stays free */
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  size_t size = P08_DISK_SIZE;
  while (FS08_write(&fs, "full.W08", large, size) != FS08_OK) {
    size -= 2048;
  }
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  SHOWS("type copy.t08 > names.t08", "The disk is full.");
  CHECK(contains(1, "names.T08", "banana"));
  CHECK(!exists(1, "DOS out.W08") && no_damage());
  IS("echo Again", "Again");
}

/*------------------------------- Batch files --------------------------------*/

static void test_batch(P08_Model model) {
  turn_on(model, false);
  RUN("b:");

  /* Settings */
  RUN("set Name=Poly P08");
  IS("echo %name% %NAME%! %nothing%.100%%", "Poly P08 Poly P08! .100%");
  RUN("set second=2");
  RUN("set name=Changed");
  IS("set", "SECOND=2|NAME=Changed");
  RUN("set name=");
  IS("set", "SECOND=2");
  SHOWS("set wrong", "Write it like this");
  RUN("set /s");
  CHECK(file_is(0, "DOS/Settings.Z08", "SECOND=2\n"));
  RUN("set third=3");
  type("prompt $n$g$g\n");
  frames(20);
  type("cls\n");
  frames(20);
  CHECK(strcmp(last_row(), "B>>") == 0);
  type("prompt\n");
  frames(20);
  CHECK(wait_prompt() && strcmp(last_row(), "B:\\>") == 0);

  /* PATH */
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  FS08_create_folder(&fs, "Tools");
  FS08_create_folder(&fs, "More");
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  put_file("Tools/Hello.B08", "@echo Hello %1");
  put_file("More/Bye.B08", "@echo Bye %1");
  SHOWS("hello", "There is no such command or program.");
  RUN("path a:\\nothing;b:\\tools;b:\\more");
  IS("path", "PATH=a:\\nothing;b:\\tools;b:\\more");
  RUN("a:");
  IS("hello P08", "Hello P08");
  IS("bye now", "Bye now");
  RUN("path ;");
  SHOWS("bye", "There is no such command or program.");
  SHOWS("path", "There is no PATH.");
  RUN("b:");

  /* IF, GOTO, SHIFT, CALL, results */
  put_file("Test.B08", "@echo off\n"
                       "if \"%1\"==\"\" goto none\n"
                       ":again\n"
                       "echo %1 of %0\n"
                       "shift\n"
                       "if not \"%1\"==\"\" goto AGAIN\n"
                       "goto end\n"
                       ":none\n"
                       "echo Nothing\n"
                       ":end\n");
  IS("test", "Nothing");
  IS("test one \"two words\" 3",
     "one of test.B08|\"two words\" of test.B08|3 of test.B08");
  put_file("Calls.B08",
           "@call test %1 x\n@echo Back %1\n@test last\n@echo No\n");
  IS("calls 7", "7 of test.B08|x of test.B08|Back 7|last of test.B08");
  put_file("Results.B08",
           "@echo off\nfind \"this\" names.t08 > nothing.w08\n"
           "if errorlevel 1 echo Not found\n"
           "if not errorlevel 2 echo But no error\n"
           "find \"fig\" names.t08 > nothing.w08\n"
           "if errorlevel 1 echo Wrong\n"
           "copy missing.t08 x.t08 > nothing.w08\n"
           "if errorlevel 1 echo Missing\n"
           "if exist names.t08 if not exist missing.t08 echo Files\n"
           "if exist *.t08 echo Some\nif exist *.p08 echo Wrong\n"
           "if exist tools echo Folder\n"
           "if A==a echo Same\nif a==b echo Wrong\nif a==ab echo Wrong\n");
  put_file("names.T08", "pear\nfig\n");
  RUN("results");
  CHECK(on_screen("Not found") && on_screen("But no error") &&
        on_screen("Missing") && on_screen("Files") && on_screen("Some") &&
        on_screen("Folder") && on_screen("Same") && !on_screen("Wrong"));
  RUN("a:");
  RUN("b:");
  put_file("Lost.B08", "@goto nowhere\n@echo Wrong\n");
  RUN("lost");
  CHECK(on_screen("does not have this label: nowhere") && !on_screen("Wrong"));

  /* The lines are shown until ECHO OFF, and after the batch file */
  put_file("Shown.B08", "echo First\n@echo off\necho Second\n");
  RUN("shown");
  CHECK(on_screen("B:\\>echo First") && !on_screen("echo Second"));
  IS("echo", "ECHO is on");

  /* FOR */
  put_file("a1.T08", "1");
  put_file("a2.T08", "2");
  put_file("a 3.T08", "3");
  put_file("For.B08", "@echo off\nfor %%x in (a*.t08 Other) do echo [%%x]\n"
                      "echo After\n");
  IS("for", "Write it like this: FOR %F IN (*.T08 Name) DO command");
  RUN(".\\for");
  CHECK(on_screen("[a1.T08]") && on_screen("[a2.T08]") &&
        on_screen("a 3.T08") && on_screen("[Other]") && on_screen("After"));
  RUN("md copies");
  RUN("for %f in (a*.t08) do copy %f copies");
  CHECK(file_is(1, "copies/a1.T08", "1") && file_is(1, "copies/a 3.T08", "3"));
  put_file("Leave.B08", "@echo off\nfor %%x in (1 2 3) do if %%x==2 goto out\n"
                        "echo Wrong\n:out\necho Out\n");
  IS("leave", "Out");

  /* CHOICE and PAUSE */
  put_file("Ask.B08", "@echo off\nchoice ABC Which\nif errorlevel 3 goto c\n"
                      "echo Not C\n:c\necho End\npause\n");
  type("cls\n");
  wait_prompt();
  type("ask\n");
  CHECK(wait_for("Which [A,B,C]"));
  press('x');
  press('c');
  CHECK(wait_for("Press a key to continue") && !on_screen("Not C"));
  press(' ');
  CHECK(wait_prompt());

  /* Ctrl stops it */
  put_file("Endless.B08", "@echo off\n:start\necho Again\ngoto start\n");
  type("endless\n");
  frames(200);
  P08_set_mods(&p08, P08_MOD_CONTROL);
  CHECK(wait_for("Stop the batch file? (Y/N)"));
  P08_set_mods(&p08, 0);
  press('y');
  CHECK(wait_prompt());

  /* The saved settings after a restart */
  RUN("a:");
  type("restart\n");
  frames(30);
  CHECK(wait_for("DOS08 version") && wait_prompt());
  IS("set", "SECOND=2");
  CHECK(no_damage());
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
    test_line(model);
    break;
  case 2:
    test_redirection(model);
    break;
  case 3:
    test_batch(model);
    break;
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
