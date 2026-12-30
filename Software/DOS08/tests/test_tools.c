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
| FILE        | test_tools.c                                                   |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | DOS08 - its small programs                                     |
+-------------+---------------------------------------------------------------*/

#include "dos_test.h"

/*--------------------------------- Text tools -------------------------------*/

static void test_texts(P08_Model model) {
  turn_on(model, false);
  RUN("b:");
  put_file("list.T08", "pear\nApple\nfig\npear 10\npear 9\n");
  put_file("other.T08", "An apple\nno line end: fig");

  IS("sort list.t08", "Apple|fig|pear|pear 10|pear 9");
  IS("sort /r list.t08", "pear 9|pear 10|pear|fig|Apple");
  IS("find \"fig\" *.t08",
     "---------- list.T08|fig|---------- other.T08|no line end: fig");
  IS("find \"apple\" list.t08", "---------- list.T08|Apple");
  IS("find /v \"p\" list.t08", "---------- list.T08|fig");
  IS("find /n \"fig\" list.t08", "---------- list.T08|       3: fig");
  IS("find /c \"pear\" list.t08", "---------- list.T08|       3 line(s)");
  SHOWS("find \"x\" missing.t08", "There is no such file or folder.");
  SHOWS("find", "FIND [/V]");
  SHOWS("sort missing.t08", "There is no such file or folder.");

  /* A lot of lines: every one of them is still there, in order */
  static char many[60000];
  static char sorted[60000];
  many[0] = sorted[0] = '\0';
  for (int i = 0; i < 700; i++) {
    sprintf(many + strlen(many), "Line %03d\n", (i * 277) % 700);
    sprintf(sorted + strlen(sorted), "Line %03d\n", i);
  }
  put_file("many.T08", many);
  RUN("sort many.t08 > sorted");
  CHECK(file_is(1, "sorted.T08", sorted));
  RUN("sort /r many.t08 | sort > again");
  CHECK(file_is(1, "again.T08", sorted));
  RUN("type sorted.t08 | find \"99\" > found");
  CHECK(file_is(1, "found.T08",
                "Line 099\nLine 199\nLine 299\nLine 399\nLine 499\nLine 599\n"
                "Line 699\n"));

  /* Too long for the memory of SORT: nothing is lost without a message */
  many[0] = '\0';
  for (int i = 0; i < 1000; i++) {
    strcat(many, "This is a very long line, 50 characters are in it.\n");
  }
  put_file("large.T08", many);
  RUN("sort large.t08 > result");
  CHECK(!exists(1, "result.T08") || !file_is(1, "result.T08", many));
  CHECK(on_screen("too long") || on_screen("Too long") ||
        contains(1, "result.T08", "too long") ||
        contains(1, "result.T08", "Not enough memory"));

  /* MORE stops after every page, and Esc ends it */
  type("cls\n");
  wait_prompt();
  type("more sorted.t08\n");
  CHECK(wait_for("Line 020"));
  frames(30);
  CHECK(!on_screen("Line 030"));
  press(' ');
  CHECK(wait_for("Line 030"));
  frames(30);
  press(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && !on_screen("Line 060"));
  IS("more other.t08", "An apple|no line end: fig");
  IS("echo Hello | more", "Hello");

  /* Every page of HELP fits on the screen */
  RUN("help");
  CHECK(on_screen("HELP COPY shows more"));
  static const char *pages[] = {
      "dir",    "type",  "copy",    "move",    "ren",     "del",    "find",
      "sort",   "more",  "print",   "edit",    "cd",      "md",     "rd",
      "tree",   "xcopy", "deltree", "format",  "sys",     "label",  "diskcopy",
      "chkdsk", "set",   "path",    "prompt",  "call",    "choice", "echo",
      "for",    "goto",  "if",      "pause",   "rem",     "shift",  "ver",
      "mem",    "cls",   "restart", "shell",   "install", "help",   "keys",
      "names",  "pipes", "batch",   "programs"};
  for (size_t i = 0; i < sizeof(pages) / sizeof(*pages); i++) {
    char command[40];
    snprintf(command, sizeof(command), "help %s", pages[i]);
    RUN(command);
    if (!on_screen("B:\\>help") || on_screen("There is no")) {
      printf("  Page: %s\n", pages[i]);
      CHECK(!"the page is good");
    }
  }
  SHOWS("help nothing", "There is no");
  CHECK(no_damage());
}

/*--------------------------------- Folder tools -----------------------------*/

static void test_folders(P08_Model model) {
  turn_on(model, false);
  RUN("b:");
  RUN("md One");
  RUN("md One\\Two");
  RUN("md One\\Two\\Three");
  RUN("md One\\Four");
  RUN("md Five");
  put_file("One/Two/File.T08", "Text");
  put_file("One/Top.T08", "Top");
  put_file("One/Other.W08", "Other");
  IS("tree", "B:\\|+---One||   +---Two||   |   \\---Three||   \\---Four|"
             "\\---Five");
  RUN("tree one /f");
  CHECK(on_screen("|       File.T08") && on_screen("|   \\---Three") &&
        on_screen("Top.T08"));
  SHOWS("tree nothing", "There is no such file or folder.");

  /* XCOPY */
  RUN("xcopy one five");
  CHECK(file_is(1, "Five/Top.T08", "Top") &&
        file_is(1, "Five/Other.W08", "Other") &&
        file_is(1, "Five/Two/File.T08", "Text") &&
        exists(1, "Five/Two/Three") && exists(1, "Five/Four"));
  RUN("xcopy one new");
  CHECK(file_is(1, "new/Two/File.T08", "Text"));
  CHECK(run("xcopy one one\\two") && !exists(1, "One/Two/Two"));
  CHECK(run("xcopy one one") && file_is(1, "One/Top.T08", "Top"));
  RUN("xcopy a:\\dos system");
  CHECK(same(0, "DOS/Command.E08", 1, "system/Command.E08") &&
        same(0, "DOS/Edit.E08", 1, "system/Edit.E08") &&
        same(0, "DOS/Help.T08", 1, "system/Help.T08"));
  SHOWS("xcopy nothing five", "There is no such file or folder.");
  CHECK(no_damage());

  /* DELTREE */
  type("cls\n");
  wait_prompt();
  type("deltree one\n");
  CHECK(wait_for("(Y/N)"));
  press('n');
  CHECK(wait_prompt() && file_is(1, "One/Two/File.T08", "Text"));
  type("deltree one\n");
  CHECK(wait_for("(Y/N)"));
  press('y');
  frames(60);
  CHECK(wait_prompt() && !exists(1, "One") && exists(1, "Five/Top.T08"));
  RUN("deltree /y five");
  RUN("deltree /y system");
  RUN("deltree /y new");
  FS08 fs = disk(1);
  CHECK(!exists(1, "Five") && no_damage());
  RUN("deltree /y nothing");
  CHECK(on_screen("There is no such file or folder."));

  /* LABEL */
  RUN("label b: My disk");
  fs = disk(1);
  CHECK(strcmp(FS08_label(&fs), "My disk") == 0);
  SHOWS("dir", "Disk in drive B: My disk");
  RUN("label a:Other");
  fs = disk(0);
  CHECK(strcmp(FS08_label(&fs), "Other") == 0 && no_damage());

  /* PRINT: every page, and two times the same dots */
  char text[4000] = "";
  for (int i = 0; i < 150; i++) {
    sprintf(text + strlen(text), "Line %d\n", i);
  }
  put_file("long.T08", text);
  put_file("short.T08", "Hello");
  put_file("other.T08", "Hallo");
  uint32_t hashes[4];
  int pages[4];
  static const char *commands[] = {"print short.t08\n", "echo Hello> prn\n",
                                   "print other.t08\n", "print long.t08\n"};
  for (int i = 0; i < 4; i++) {
    hashes[i] = 0;
    pages[i] = 0;
    p08.page_printed = p08.document_printed = false;
    type(commands[i]);
    for (int j = 0; j < 20000 && !p08.document_printed; j++) {
      P08_run_frame(&p08);
      if (p08.page_printed) {
        p08.page_printed = false;
        pages[i]++;
        for (size_t k = 0; k < sizeof(p08.printed_page); k++) {
          hashes[i] = (hashes[i] ^ p08.printed_page[k]) * 16777619u;
        }
      }
    }
    CHECK(wait_prompt());
  }
  CHECK(pages[0] == 1 && pages[1] == 1 && pages[2] == 1 && pages[3] >= 2);
  CHECK(hashes[0] == hashes[1] && hashes[0] != hashes[2]);
  CHECK(no_damage());
}

/*------------------------------------ Disks ---------------------------------*/

#define TABLE (8 * 512)

static void set_next(uint8_t *data, int block, int value) {
  data[TABLE + block * 2] = value >> 8;
  data[TABLE + block * 2 + 1] = value;
}

static int get_next(const uint8_t *data, int block) {
  return data[TABLE + block * 2] << 8 | data[TABLE + block * 2 + 1];
}

static uint8_t *entry(uint8_t *data, const char *name) {
  for (int i = 11 * 512; i < P08_DISK_SIZE; i += 32) {
    if (strcmp((char *)data + i, name) == 0) {
      return data + i;
    }
  }
  printf("  There is no %s\n", name);
  exit(1);
}

static int first(const uint8_t *file) { return file[22] << 8 | file[23]; }

static bool is_damaged(void) {
  FS08 fs = disk(1);
  return FS08_check(&fs, NULL) != 0;
}

static void test_disks(P08_Model model) {
  turn_on(model, true);

  /* DISKCOPY */
  type("diskcopy a: b:\n");
  CHECK(wait_for("press a key"));
  press(' ');
  CHECK(wait_for("(Y/N)"));
  press('n');
  CHECK(wait_prompt() && !exists(1, "DOS"));
  type("cls\n");
  wait_prompt();
  type("diskcopy a: b:\n");
  CHECK(wait_for("press a key"));
  press(' ');
  CHECK(wait_for("(Y/N)"));
  press('y');
  frames(60);
  CHECK(wait_prompt());
  CHECK(memcmp(disk(0).data, disk(1).data, P08_DISK_SIZE) == 0);
  SHOWS("diskcopy a: a:", "DISKCOPY");
  CHECK(run("diskcopy a: c:") && !on_screen("(Y/N)"));

  SHOWS("chkdsk b:", "Everything is good.");
  CHECK(on_screen("355K on the disk"));
  SHOWS("chkdsk c:", "not formatted");

  /* Many kinds of damage at once */
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  uint8_t *file = entry(buffer, "Command.E08");
  set_next(buffer, get_next(buffer, first(file)), 0); /* The end is lost */
  file = entry(buffer, "Edit.E08"); /* It continues in another file */
  set_next(buffer, get_next(buffer, first(file)),
           first(entry(buffer, "Sort.E08")));
  entry(buffer, "Help.T08")[22] = 0x20; /* A block that does not exist */
  entry(buffer, "Tree.E08")[25] = 2;    /* The size is too small */
  file = entry(buffer, "Label.E08");    /* No block */
  file[22] = file[23] = 0;
  file = entry(buffer, "More.E08"); /* No size */
  file[24] = file[25] = file[26] = 0;
  set_next(buffer, 700, 701); /* They belong to nothing */
  set_next(buffer, 701, 0xFFFF);
  static uint8_t damaged[P08_DISK_SIZE];
  memcpy(damaged, buffer, P08_DISK_SIZE);
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  CHECK(is_damaged());
  RUN("chkdsk b:");
  CHECK(on_screen("problem(s) found") && on_screen("Command.E08") &&
        on_screen("Edit.E08") && on_screen("Help.T08") &&
        on_screen("Tree.E08") && on_screen("Label.E08") &&
        on_screen("More.E08") && on_screen("does not belong to anything"));
  CHECK(memcmp(disk(1).data, damaged, P08_DISK_SIZE) == 0);
  SHOWS("chkdsk b: /f", "problem(s) repaired");
  CHECK(!is_damaged());
  CHECK(same(0, "DOS/Sys.E08", 1, "DOS/Sys.E08") &&
        same(0, "DOS/Sort.E08", 1, "DOS/Sort.E08") == false);
  SHOWS("chkdsk b:", "Everything is good.");
  RUN("b:");
  RUN("echo Works> new");
  CHECK(file_is(1, "new.T08", "Works\n") && !is_damaged());

  /* The hard drive */
  RUN("a:");
  type("format c:\n");
  CHECK(wait_for("(Y/N)"));
  press('y');
  CHECK(wait_prompt());
  RUN("xcopy a: c:\\Copy");
  CHECK(same(0, "DOS/Command.E08", 2, "Copy/DOS/Command.E08"));
  SHOWS("chkdsk c:", "Everything is good.");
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
    test_texts(model);
    break;
  case 2:
    test_folders(model);
    break;
  case 3:
    test_disks(model);
    break;
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
