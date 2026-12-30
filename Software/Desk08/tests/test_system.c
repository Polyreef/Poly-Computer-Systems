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
| FILE        | test_system.c                                                  |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Desk08: setup, desktop, calculator, notepad, programs of DOS |
- test
+-------------+---------------------------------------------------------------*/

#include "desk_test.h"

static const char *const parts[] = {
    "Desk08/Desk08.E08",           "Desk08/System/Desktop.G08",
    "Desk08/Apps/Files.G08",       "Desk08/Apps/Settings.G08",
    "Desk08/Apps/Notepad.G08",     "Desk08/Apps/Paint.G08",
    "Desk08/Apps/Calculator.G08",  "Desk08/Documents/Welcome.T08",
    "Desk08/Documents/Picture.I08", "Desk08/Apps/Help.G08",
    "Desk08/Help/Desktop.H08",     "Desk08/Help/Notepad.H08",
    "Desk08/Help/Files.H08"};

/* Bits: which parts are there, and the same as on the floppy */
static int installed(void) {
  int result = 0;
  for (int i = 0; i < 9; i++) {
    result |= same(0, parts[i], 2, parts[i]) << i;
  }
  return result;
}

static void test_setup(P08_Model model) {
  /* DOS is missing */
  static uint8_t empty[P08_HARD_SIZE];
  static uint8_t floppy[P08_DISK_SIZE];
  FS08 fs;
  load("Release/Disks/DOS08.K08", floppy, sizeof(floppy));
  FS08_open(&fs, floppy, sizeof(floppy));
  FS08_delete(&fs, "Startup.B08");
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, floppy, sizeof(floppy), false);
  P08_insert_disk(&p08, 2, empty, sizeof(empty), false);
  insert(1, "Release/Disks/Desk08.K08");
  CHECK(wait_prompt());
  type("b:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 needs DOS08 1.0 on the hard drive."));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());

  /* The same with a DOS that does not have DOS_VERSION: as an unused service */
  start(model, dos_hard, "Release/Disks/Desk08.K08");
  memcpy(ram(0xFE00 + 0x1C * 2), ram(0xFE00 + 0x1D * 2), 2);
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("needs DOS08 1.0"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  type("cls\na:\\desk08\\desk08\n");
  CHECK(wait_for("Desk08 needs DOS08 1.0."));
  key(' ');
  CHECK(wait_prompt());

  /* An app does not run in DOS */
  SHOWS("a:\\desk08\\apps\\files", "This is an app for Desk08");

  /* Complete, then it is started */
  start(model, dos_hard, "Release/Disks/Desk08.K08");
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt());
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("How would you like to install"));
  key('\n');
  CHECK(memcmp(p08.drives[2].data, dos_hard, P08_HARD_SIZE) == 0);
  finish_setup(false);
  CHECK(installed() == 0x1FF && no_damage() && !exists(2, "Startup.B08"));
  CHECK(same(0, "Desk08/Desk08.E08", 2, "Desk08/Desk08.E08"));
  key('\n');
  frames(200);
  CHECK(desktop() && apps() == 8);
  quit_to_dos();
}

static void test_custom(P08_Model model) {
  /* Without Paint and the examples, Desk08 starts with the computer. The user
     has a Startup already. */
  static uint8_t with_startup[P08_HARD_SIZE];
  FS08 fs;
  memcpy(with_startup, dos_hard, sizeof(dos_hard));
  FS08_open(&fs, with_startup, sizeof(with_startup));
  FS08_write(&fs, "Startup.B08", (const uint8_t *)"ECHO Hello", 10);
  start(model, with_startup, "Release/Disks/Desk08.K08");
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("How would you like to install"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Which parts") && on_screen("[X]  Paint"));
  CHECK(on_screen("[X]  Examples") && strstr(row(24), "Space")); /* All fit */
  key(P08_KEY_DOWN);
  key(' ');
  CHECK(on_screen("[ ]  Paint"));
  key(P08_KEY_UP);
  key(P08_KEY_UP);
  key(' ');
  CHECK(on_screen("[ ]  Examples") && on_screen("[X]  Notepad"));
  key('\n');
  finish_setup(true);
  CHECK(installed() == 0x05F && no_damage());
  CHECK(text_is(2, "Startup.B08", "ECHO Hello\nDESK08\n"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());
  P08_eject_disk(&p08, 0);
  P08_power_cycle(&p08);
  frames(700);
  CHECK(desktop() && apps() == 7);

  /* Upgrade: an old file is replaced, the missing parts stay missing, the
     documents and other apps are kept */
  quit_to_dos();
  CHECK(wait_prompt());
  fs = disk(2);
  FS08_write(&fs, "Desk08/System/Desktop.G08", dos_hard, 3000);
  FS08_write(&fs, "Desk08/Documents/Letter.T08", (const uint8_t *)"Hello", 5);
  add(&fs, "Desk08/Apps/Snake.G08", "Programs/Desk08/Snake.G08");
  insert(0, "Release/Disks/Desk08.K08");
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 is already on the hard drive."));
  key('\n');
  finish_setup(false);
  CHECK(installed() == 0x05F && no_damage());
  CHECK(text_is(2, "Desk08/Documents/Letter.T08", "Hello"));
  CHECK(text_is(2, "Startup.B08", "ECHO Hello\n") &&
        exists(2, "Desk08/Apps/Snake.G08"));

  /* Removing it, the letter stays */
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_prompt());
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 is already"));
  key(P08_KEY_UP);
  key('\n');
  CHECK(wait_for("Setup will remove Desk08"));
  key('\n'); /* No */
  CHECK(wait_for("Desk08 is already") && exists(2, "Desk08/Desk08.E08"));
  key(P08_KEY_UP);
  key('\n');
  CHECK(wait_for("Setup will remove Desk08"));
  key(P08_KEY_DOWN);
  key('\n');
  CHECK(wait_for("Desk08 is removed.") && wait_for("Your files are still"));
  CHECK(!exists(2, "Desk08/Desk08.E08") && !exists(2, "Desk08/Apps") &&
        !exists(2, "Desk08/System") && exists(2, "Desk08/Documents/Letter.T08"));
  CHECK(exists(2, "Mine.R08") && exists(2, "DOS/Command.E08") && no_damage());
  key('\n');
  CHECK(wait_prompt());

  /* The hard drive is full */
  fs = disk(2);
  static uint8_t filler[P08_HARD_SIZE];
  FS08_write(&fs, "Filler.W08", filler, FS08_free_space(&fs) - 40000);
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("How would you like to install"));
  key('\n');
  CHECK(wait_for("start Desk08 with the computer?"));
  key('\n');
  CHECK(wait_for("There is not enough space"));
  key(P08_KEY_ESCAPE);
  CHECK(wait_prompt() && !exists(2, "Desk08/Desk08.E08") && no_damage());
}

/* The power goes out during an upgrade */
static void test_power(P08_Model model, const uint8_t *drive) {
  static P08 before;
  static uint8_t after[P08_HARD_SIZE];
  start(model, drive, "Release/Disks/Desk08.K08");
  FS08 fs = disk(2);
  FS08_write(&fs, "Desk08/Documents/Letter.T08", (const uint8_t *)"Hello", 5);
  type("a:install\n");
  CHECK(wait_for("Welcome to Desk08!"));
  key('\n');
  CHECK(wait_for("Desk08 is already"));
  key('\n');
  CHECK(wait_for("start Desk08 with the computer?"));
  key('\n');
  CHECK(wait_for("Setup is ready to install"));
  before = p08;
  P08_press_key(&p08, '\n');
  int length = 0;
  for (; !on_screen("Desk08 is installed.") && length < 3000; length++) {
    frames(1);
  }
  int bad = 0;
  for (int i = 0; i < 25; i++) {
    p08 = before;
    P08_press_key(&p08, '\n');
    frames(rand() % length);
    fs = disk(2);
    bad += !text_is(2, "Desk08/Documents/Letter.T08", "Hello") ||
           !exists(2, "DOS/Command.E08");
    memcpy(after, p08.drives[2].data, sizeof(after));
    if (i % 6 == 0) { /* Setup can be started again */
      start(model, after, "Release/Disks/Desk08.K08");
      type("a:install\n");
      CHECK(wait_for("Welcome to Desk08!"));
      key('\n');
      /* Not if the system itself was just being replaced */
      frames(300);
      CHECK(on_screen("Desk08 is already") ||
            on_screen("How would you like"));
      key('\n');
      finish_setup(false);
      CHECK(installed() == 0x1FF);
    }
  }
  CHECK(bad == 0);
}

/*---------------------------------- Desktop ---------------------------------*/

static void test_desktop(P08_Model model, const uint8_t *drive) {
  static uint8_t before[16000];
  start_desk08(model, drive);
  uint8_t *vram = model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
  size_t size = model == P08_MODEL_2 ? 16000 : 8000;
  memcpy(before, vram, size);

  /* The keys stay on the icons */
  static const uint8_t keys[] = {P08_KEY_LEFT, P08_KEY_RIGHT, P08_KEY_UP,
                                 P08_KEY_DOWN};
  for (int i = 0; i < 60; i++) {
    press(keys[rand() % 4]);
    CHECK(*ram(0xF7F2) < 8);
  }
  while (*ram(0xF7F2)) {
    press(P08_KEY_LEFT);
  }
  CHECK(memcmp(before, vram, size) == 0);

  /* About, a menu over the icons, a question over them */
  menu(0, 0);
  CHECK(asking());
  press('\n');
  CHECK(!asking() && memcmp(before, vram, size) == 0);

  /* A click selects, a double click opens: Paint is the third one */
  click(12 * 8 * 2 + 40, 25);
  settle();
  CHECK(*ram(0xF7F2) == 2 && windows() == 0);
  frames(300);
  click(12 * 8 * 2 + 40, 25);
  click(12 * 8 * 2 + 40, 25);
  P08_set_mouse(&p08, 319, 199, 0);
  frames(100);
  settle();
  CHECK(windows() == 1);
  menu(0, 5);
  frames(60);
  CHECK(desktop() && *ram(0xF7F2) == 2);

  /* A drive that is empty, then one with a disk */
  click(36 * 8 + 5, 25);
  click(36 * 8 + 5, 25);
  frames(100);
  settle();
  CHECK(asking());
  press('\n');
  CHECK(windows() == 1 && *ram(at.pane) == 0x7A); /* C instead of it */
  menu(0, 1);
  frames(60);
  CHECK(desktop());

  /* A document of the examples is opened from Files, then Files comes back */
  P08_press_key(&p08, 'c');
  frames(100);
  settle();
  CHECK(windows() == 1);
  CHECK(select_name("Desk08"));
  press('\n');
  CHECK(strcmp((char *)ram(0x7A10), "C: Desk08") == 0);
  CHECK(select_name("Documents"));
  press('\n');
  CHECK(strcmp((char *)ram(0x7A10), "C: Documents") == 0);
  CHECK(select_name("Picture.I08"));
  P08_press_key(&p08, '\n');
  frames(120);
  settle();
  CHECK(!asking() && ram(0x72FE)[0] == 32 && ram(0x72FE)[1] == 160);
  menu(0, 5);
  frames(120);
  settle();
  CHECK(windows() == 1 && strcmp((char *)ram(0x7A10), "C: Documents") == 0);

  /* An app that is not an app */
  menu(0, 1);
  frames(60);
  CHECK(desktop());
  FS08 fs = disk(2);
  FS08_write(&fs, "Desk08/Apps/Bad.G08", dos_hard, 100);
  add(&fs, "Desk08/Apps/Big.G08", "Programs/Desk08/Calculator.G08");
  FS08_Entry big;
  FS08_find(&fs, "Desk08/Apps/Big.G08", &big);
  static uint8_t data[40000];
  FS08_read(&fs, &big, data);
  data[2] = 16; /* It needs a model 2 */
  FS08_write(&fs, "Desk08/Apps/Big.G08", data, big.size);
  data[1] = 0x20; /* For another major version of Desk08 */
  data[2] = 0;
  FS08_write(&fs, "Desk08/Apps/Old.G08", data, big.size);
  menu(0, 2);
  CHECK(desktop() && apps() == 11);
  CHECK(open_app("Old.G08") && asking());
  press('\n');
  CHECK(desktop());
  CHECK(open_app("Bad.G08") && asking());
  press('\n');
  CHECK(desktop());
  CHECK(open_app("Big.G08") && asking() == (model == P08_MODEL_1));
  P08_press_key(&p08, model == P08_MODEL_1 ? '\n' : P08_KEY_F1 + 9);
  frames(60);
  press(P08_KEY_ESCAPE);

  /* More apps than what fits on a page */
  start_desk08(model, drive);
  fs = disk(2);
  for (int i = 0; i < 30; i++) {
    char name[40];
    snprintf(name, sizeof(name), "Desk08/Apps/Number %d.G08", i);
    add(&fs, name, "Programs/Desk08/Demo.G08");
  }
  menu(0, 2);
  CHECK(apps() == 38 && *ram(0xF7F1) == 0);
  menu(0, 1);
  CHECK(*ram(0xF7F1) == 15 && *ram(0xF7F2) == 15);
  press(P08_KEY_PAGE_DOWN);
  CHECK(*ram(0xF7F1) == 30);
  CHECK(open_app("Number 29.G08"));
  press(P08_KEY_PAGE_DOWN);
  P08_power_cycle(&p08);
  CHECK(wait_prompt());
}

/* A DOS program from Files, and back */
static void test_dos_programs(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  insert(0, "Release/Disks/Desk08 apps.K08");
  P08_press_key(&p08, 'a');
  frames(100);
  settle();
  CHECK(strcmp((char *)ram(0x7C00), "Install.E08") == 0);
  P08_press_key(&p08, '\n');
  CHECK(wait_for("Install more files for Desk08 on drive C? (Y/N)"));
  type("y");
  CHECK(wait_for("Press a key to continue"));
  type(" ");
  frames(200);
  CHECK(desktop() && apps() == 12 && no_damage());
  CHECK(open_app("Snake.G08"));
  press(P08_KEY_ESCAPE);
  frames(60);
  CHECK(desktop());

  /* Its folder becomes the current one, and Quit to DOS still works */
  FS08 fs = disk(2);
  FS08_create_folder(&fs, "Some folder");
  FS08_create_folder(&fs, "Some folder/And one");
  add(&fs, "Some folder/And one/My edit.E08", "Programs/DOS08/Edit.E08");
  P08_press_key(&p08, 'c');
  frames(100);
  settle();
  press(P08_KEY_PAGE_DOWN);
  press('\n');
  CHECK(strcmp((char *)ram(0x7A10), "C: Some folder") == 0);
  press(P08_KEY_DOWN);
  press('\n');
  press(P08_KEY_DOWN);
  P08_press_key(&p08, '\n');
  frames(300);
  CHECK(text_mode());
  type("x");
  P08_press_key(&p08, P08_KEY_ESCAPE);
  frames(30);
  type("n");
  CHECK(wait_for("Press a key to continue"));
  type(" ");
  frames(300);
  CHECK(desktop());
  quit_to_dos();
  CHECK(wait_prompt() && strcmp(last_row(), "C:\\Some folder\\And one>") == 0);
  SHOWS("ver", "DOS08 version 1.0");
  CHECK(no_damage());
}

/*--------------------------------- Calculator -------------------------------*/

static void show(char *text) { /* What is on the display, without the spaces */
  const char *shown = (char *)ram(at.shown);
  int length = 0;
  for (int i = 0; i < 14; i++) {
    if (shown[i] != ' ') {
      text[length++] = shown[i];
    }
  }
  text[length] = '\0';
}

static bool shows(const char *expected) {
  char text[20];
  show(text);
  if (strcmp(text, expected) != 0) {
    printf("  %s instead of %s\n", text, expected);
    return false;
  }
  return true;
}

static void calculate(const char *keys) {
  for (; *keys; keys++) {
    press(*keys);
  }
}

/* The value * 10000 as the calculator shows it */
static void expected_text(long long value, char *text) {
  char digits[40];
  snprintf(digits, sizeof(digits), "%lld.%04lld", llabs(value) / 10000,
           llabs(value) % 10000);
  char *end = digits + strlen(digits) - 1;
  while (*end == '0') {
    *end-- = '\0';
  }
  if (*end == '.') {
    *end = '\0';
  }
  sprintf(text, "%s%s", value < 0 ? "-" : "", digits);
}

static void test_calculator(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  CHECK(open_app("Calculator.G08") && shows("0"));
  static const char *const examples[][2] = {
      {"C1+2\n", "3"},
      {"C0.1+0.2=", "0.3"},
      {"C1/3=", "0.3333"},
      {"C2/3=", "0.6667"},
      {"C5-8=", "-3"},
      {"C5-8=*2=", "-6"},
      {"C2+3*4=", "20"},
      {"C99999999+1=", "Notpossible"},
      {"C1/0=", "Notpossible"},
      {"C1/0=5", "Notpossible"},
      {"C200*5%=", "10"},
      {"C12.50", "12.50"},
      {"C007", "7"},
      {"C1.23456", "1.2345"},
      {"C5+-3=", "2"},
      {"C3-3=", "0"},
      {"C0-0=", "0"},
      {"C9999.9999*9999.9999=", "99999998"},
      {"C10000*10000=", "Notpossible"},
      {"C0.01*0.01=", "0.0001"},
      {"C0.01*0.004=", "0"},
      {"C5+3==", "8"},
      {"C5.", "5."}};
  for (size_t i = 0; i < sizeof(examples) / sizeof(examples[0]); i++) {
    calculate(examples[i][0]);
    CHECK(shows(examples[i][1]) || !printf("  %s\n", examples[i][0]));
  }
  calculate("C123");
  press(P08_KEY_BACKSPACE);
  CHECK(shows("12"));
  calculate(".5");
  press(P08_KEY_BACKSPACE);
  CHECK(shows("12."));
  press(P08_KEY_BACKSPACE);
  press(P08_KEY_BACKSPACE);
  CHECK(shows("1"));
  press(P08_KEY_BACKSPACE);
  CHECK(shows("0"));
  click(9 * 8 + 1 * 8 + 5 * 8 + 10, 26 + 12 + 26 + 20 + 5); /* 8 */
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
  CHECK(shows("8"));

  /* The same in C */
  for (int i = 0; i < 150; i++) {
    long long limit = i % 3 ? 100000000 : 1000000000000;
    long long a = ((long long)rand() * 32768 + rand()) % limit;
    long long b = ((long long)rand() * 32768 + rand()) % limit;
    if (i % 5 == 0) {
      b %= 100000;
    }
    bool minus = i % 4 == 0; /* 0 - a is the first number */
    char op = "+-*/"[rand() % 4];
    char keys[100];
    char text[60];
    snprintf(keys, sizeof(keys),
             "C%s%lld.%04lld%c%lld.%04lld=", minus ? "0-" : "", a / 10000,
             a % 10000, op, b / 10000, b % 10000);
    a = minus ? -a : a;
    __extension__ typedef __int128 Long;
    Long result;
    if (op == '+') {
      result = a + b;
    } else if (op == '-') {
      result = a - b;
    } else {
      Long top = op == '*' ? (Long)a * b : (Long)a * 10000;
      Long bottom = op == '*' ? 10000 : b;
      if (bottom == 0) {
        continue;
      }
      bool negative = top < 0;
      top = negative ? -top : top;
      result = (top * 2 + bottom) / (bottom * 2);
      if (op == '/') { /* The calculator only looks at the next digit */
        result = (top * 10 / bottom + 5) / 10;
      }
      result = negative ? -result : result;
    }
    if (result >= 1000000000000 || result <= -1000000000000) {
      strcpy(text, "Notpossible");
    } else {
      expected_text((long long)result, text);
    }
    calculate(keys);
    CHECK(shows(text) || !printf("  %s\n", keys));
  }
}

/*----------------------------------- Notepad --------------------------------*/

static bool text_now(const char *text) {
  int length = word(at.length);
  int cursor = word(at.cursor);
  char now[400];
  if (length != (int)strlen(text) || length >= 400) {
    printf("  The length is %d\n", length);
    return false;
  }
  memcpy(now, ram(0x7E00), cursor);
  memcpy(now + cursor, ram(0x7E00 + cursor + word(at.gap)), length - cursor);
  return memcmp(now, text, length) == 0;
}

static void write_input(const char *text) {
  for (int i = 0; i < 20; i++) {
    press(P08_KEY_BACKSPACE);
  }
  calculate(text);
  press('\n');
}

static void same_picture(uint8_t *before, bool keep) {
  static uint8_t now[16000];
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
  memcpy(now, p08.model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram,
         p08.model == P08_MODEL_2 ? 16000 : 8000);
  if (keep) {
    memcpy(before, now, sizeof(now));
  }
  CHECK(memcmp(before, now, sizeof(now)) == 0);
}

/* A key with Shift or Control */
static void press_with(int mods, uint8_t key) {
  P08_set_mods(&p08, mods);
  press(key);
  P08_set_mods(&p08, 0);
}

static bool nothing_selected(void) { return *ram(at.mark) == 0xFF; }

/* Runs until the document is printed, returns its pages. The last one stays. */
static int print_document(void) {
  int pages = 0;
  p08.page_printed = p08.document_printed = false;
  for (int i = 0; i < 6000 && !p08.document_printed; i++) {
    P08_run_frame(&p08);
    pages += p08.page_printed;
    p08.page_printed = false;
  }
  CHECK(p08.document_printed);
  settle();
  return pages;
}

/* Dots in a letter of the printed page */
static int printed_dots(int column, int line) {
  int dots = 0;
  for (int row = 0; row < 16; row++) {
    uint8_t byte = p08.printed_page[(64 + line * 16 + row) * 96 + 8 + column];
    for (int bit = 0; bit < 8; bit++) {
      dots += byte >> bit & 1;
    }
  }
  return dots;
}

static void test_notepad(P08_Model model, const uint8_t *drive) {
  static uint8_t before[16000];
  start_desk08(model, drive);
  CHECK(open_app("Notepad.G08"));
  calculate("One\nTwo\nThree\nFour");
  same_picture(before, true);

  /* Shift selects, Control + C, X and V */
  press(P08_KEY_UP);
  press(P08_KEY_UP);
  press(P08_KEY_HOME); /* Two */
  press_with(P08_MOD_CONTROL, 'C' - 0x40);
  CHECK(asking()); /* Nothing is selected */
  press('\n');
  press_with(P08_MOD_SHIFT, P08_KEY_DOWN);
  CHECK(word(at.mark) == 4 && word(at.cursor) == 8);
  press_with(P08_MOD_CONTROL, 'C' - 0x40);
  CHECK(!asking() && text_now("One\nTwo\nThree\nFour"));
  press(P08_KEY_UP);
  CHECK(nothing_selected() && word(at.cursor) == 4);
  press(P08_KEY_PAGE_DOWN);
  same_picture(before, false); /* Nothing is left of the selection */
  press(P08_KEY_PAGE_UP);
  press_with(P08_MOD_CONTROL, 'V' - 0x40);
  CHECK(text_now("Two\nOne\nTwo\nThree\nFour") && word(at.cursor) == 4);
  press_with(P08_MOD_SHIFT, P08_KEY_END);
  menu(1, 0); /* Cut */
  CHECK(text_now("Two\n\nTwo\nThree\nFour") && word(at.cursor) == 4);
  press(P08_KEY_DELETE);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  menu(1, 2);
  CHECK(text_now("Two\nTwo\nThree\nOneFour"));

  /* A key replaces it, Delete deletes it */
  press_with(P08_MOD_SHIFT, P08_KEY_LEFT);
  press_with(P08_MOD_SHIFT, P08_KEY_LEFT);
  press('?');
  CHECK(text_now("Two\nTwo\nThree\nO?Four") && nothing_selected());
  press_with(P08_MOD_SHIFT, P08_KEY_HOME);
  press(P08_KEY_DELETE);
  CHECK(text_now("Two\nTwo\nThree\nFour"));

  /* With the mouse: from the second letter of the first line to the third one */
  P08_set_mouse(&p08, 8 + 6 + 2, 24 + 3 + 4, 0);
  frames(5);
  P08_set_mouse(&p08, 8 + 6 + 2, 24 + 3 + 4, P08_BUTTON_LEFT);
  frames(20);
  P08_set_mouse(&p08, 60, 24 + 3 + 9, P08_BUTTON_LEFT);
  frames(20);
  P08_set_mouse(&p08, 8 + 12 + 2, 24 + 3 + 18 + 4, P08_BUTTON_LEFT);
  frames(20);
  P08_set_mouse(&p08, 8 + 12 + 2, 24 + 3 + 18 + 4, 0);
  settle();
  CHECK(word(at.mark) == 1 && word(at.cursor) == 10);
  same_picture(before, true);
  menu(0, 1); /* The same picture after everything is drawn again */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  same_picture(before, false);
  press('-');
  CHECK(text_now("T-ree\nFour"));
  click(8 + 6 + 2, 24 + 3 + 9 + 4); /* Only a click */
  settle();
  CHECK(nothing_selected() && word(at.cursor) == 7);

  /* Everything, and the clipboard is a file that EDIT uses too */
  press_with(P08_MOD_CONTROL, 'A' - 0x40);
  press_with(P08_MOD_CONTROL, 'X' - 0x40);
  CHECK(word(at.length) == 0 && text_is(2, "DOS/Clipboard.T08", "T-ree\nFour"));
  press_with(P08_MOD_CONTROL, 'V' - 0x40);
  press_with(P08_MOD_CONTROL, 'V' - 0x40);
  CHECK(text_now("T-ree\nFourT-ree\nFour"));

  /* Finding and replacing */
  menu(1, 4);
  CHECK(asking());
  write_input("FOUR");
  CHECK(!asking() && word(at.mark) == 6 && word(at.cursor) == 10);
  press(P08_KEY_F1 + 2);
  CHECK(word(at.mark) == 16 && word(at.cursor) == 20);
  press(P08_KEY_F1 + 2);
  CHECK(word(at.mark) == 6 && word(at.cursor) == 10);
  menu(1, 4);
  write_input("nothing");
  CHECK(asking());
  press('\n');
  CHECK(!asking() && word(at.cursor) == 10);
  menu(1, 6);
  write_input("r");
  write_input("<<>>");
  CHECK(!asking() && text_now("T-<<>>ee\nFou<<>>T-<<>>ee\nFou<<>>"));

  /* A long text, the place is not visible at first */
  press_with(P08_MOD_CONTROL, 'A' - 0x40);
  press(P08_KEY_DELETE);
  calculate("Line\n");
  for (int i = 0; i < 7; i++) {
    press_with(P08_MOD_CONTROL, 'A' - 0x40);
    press_with(P08_MOD_CONTROL, 'C' - 0x40);
    press(P08_KEY_PAGE_DOWN);
    press_with(P08_MOD_CONTROL, 'V' - 0x40);
  }
  CHECK(word(at.length) == 128 * 5);
  calculate("The end");
  for (int i = 0; i < 12; i++) {
    press(P08_KEY_PAGE_UP);
  }
  menu(1, 4);
  write_input("end");
  CHECK(!asking() && word(at.cursor) == 128 * 5 + 7);
  same_picture(before, true);
  menu(0, 1);
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  same_picture(before, false);

  /* 129 lines are 3 pages */
  menu_start(0, 4);
  CHECK(print_document() == 3);
  CHECK(printed_dots(0, 0) > 10 && printed_dots(4, 0) == 0);
  CHECK(printed_dots(3, 8) == 0 && printed_dots(6, 8) > 10);
  CHECK(printed_dots(7, 8) == 0 && printed_dots(0, 9) == 0);
  same_picture(before, false);
}

/*------------------------------- Paint: selecting ----------------------------*/

#define CANVAS 0x7300

static bool dots[160][256]; /* What the picture should be */
static bool cut_dots[160][256];

static void to_canvas(void) {
  memset(ram(CANVAS), 0, 5120);
  for (int i = 0; i < 160 * 256; i++) {
    *ram(CANVAS + i / 8) |= dots[i / 256][i % 256] << (7 - i % 8);
  }
}

static int wrong_dots(void) {
  int wrong = 0;
  for (int i = 0; i < 160 * 256; i++) {
    wrong += (*ram(CANVAS + i / 8) >> (7 - i % 8) & 1) != dots[i / 256][i % 256];
  }
  if (wrong) {
    printf("  %d dots are wrong\n", wrong);
  }
  return wrong;
}

static void drag(int x0, int y0, int x1, int y1) {
  P08_set_mouse(&p08, 48 + x0, 28 + y0, 0);
  frames(5);
  P08_set_mouse(&p08, 48 + x0, 28 + y0, P08_BUTTON_LEFT);
  frames(30);
  P08_set_mouse(&p08, 48 + (x0 + x1) / 2, 28 + y1, P08_BUTTON_LEFT);
  frames(30);
  P08_set_mouse(&p08, 48 + x1, 28 + y1, P08_BUTTON_LEFT);
  frames(40);
  P08_set_mouse(&p08, 48 + x1, 28 + y1, 0);
  settle();
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
}

/* The box of the selection is in the picture while Paint is waiting, another tool
   removes it */
static void no_box(void) {
  press('1');
  settle();
}

static void test_paint_clipboard(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  CHECK(open_app("Paint.G08"));
  for (int i = 0; i < 160 * 256; i++) {
    dots[i / 256][i % 256] = rand() % 3 == 0;
  }
  to_canvas();
  menu(1, 5); /* Invert twice: the picture for Undo is right too */
  menu(1, 5);
  press_with(P08_MOD_CONTROL, 'V' - 0x40);
  CHECK(asking()); /* Nothing was copied */
  press('\n');

  for (int i = 0; i < 6; i++) {
    int x0 = i == 0 ? 251 : rand() % 200;
    int y0 = rand() % 100;
    int size_x = i == 0 ? 0 : rand() % 50 + 1;
    int size_y = rand() % 50 + 1;
    press('9');
    drag(x0, y0, x0 + size_x, y0 + size_y);
    size_x |= 7; /* The width is a multiple of 8 */
    if (x0 + size_x > 255) {
      x0 = 255 - size_x;
    }
    press_with(P08_MOD_CONTROL, (i % 2 ? 'X' : 'C') - 0x40);
    for (int y = 0; y <= size_y; y++) {
      for (int x = 0; x <= size_x; x++) {
        cut_dots[y][x] = dots[y0 + y][x0 + x];
        dots[y0 + y][x0 + x] &= i % 2 == 0;
      }
    }
    no_box();
    CHECK(wrong_dots() == 0);

    /* Pasted at the top left corner, then the mouse moves it */
    press_with(P08_MOD_CONTROL, 'V' - 0x40);
    int x1 = i == 1 ? 255 - size_x : rand() % (255 - size_x);
    int y1 = i == 1 ? 159 - size_y : rand() % (159 - size_y);
    drag(3, 1, x1 + 3 + (i == 1 ? 5 : 0), y1 + 1);
    for (int y = 0; y <= size_y; y++) {
      for (int x = 0; x <= size_x; x++) {
        dots[y1 + y][x1 + x] = cut_dots[y][x];
      }
    }
    if (i == 2) { /* Only the selected part */
      menu(1, 5);
      for (int i = 0; i < (size_y + 1) * (size_x + 1); i++) {
        dots[y1 + i / (size_x + 1)][x1 + i % (size_x + 1)] ^= 1;
      }
    } else if (i == 3) {
      press(P08_KEY_DELETE);
      for (int i = 0; i < (size_y + 1) * (size_x + 1); i++) {
        dots[y1 + i / (size_x + 1)][x1 + i % (size_x + 1)] = 0;
      }
    } else if (i == 4) {
      press_with(P08_MOD_CONTROL, 'Z' - 0x40);
      press_with(P08_MOD_CONTROL, 'Z' - 0x40);
    }
    no_box();
    CHECK(wrong_dots() == 0);
  }

  /* All of it, it is a file that Paint can open */
  press_with(P08_MOD_CONTROL, 'A' - 0x40);
  press_with(P08_MOD_CONTROL, 'C' - 0x40);
  FS08 fs = disk(2);
  FS08_Entry entry;
  static uint8_t data[0x10000];
  CHECK(FS08_find(&fs, "DOS/Clipboard.I08", &entry) == FS08_OK &&
        entry.size == 5122);
  FS08_read(&fs, &entry, data);
  no_box();
  CHECK(data[0] == 32 && data[1] == 160 &&
        memcmp(data + 2, ram(CANVAS), 5120) == 0);

  /* Printing: every dot is 2 x 2 bigger ones in the middle */
  menu_start(0, 4);
  CHECK(print_document() == 1);
  int wrong = 0;
  for (int i = 0; i < 160 * 256; i++) {
    int x = 128 + i % 256 * 2;
    wrong += (p08.printed_page[(64 + i / 256 * 2) * 96 + x / 8] >>
                  (7 - x % 8) & 1) != dots[i / 256][i % 256];
  }
  CHECK(wrong == 0);

  /* Letters: only their black dots, in the selected pattern */
  menu(1, 6);
  memset(dots, 0, sizeof(dots));
  CHECK(wrong_dots() == 0);
  press('0');
  click(48 + 13, 28 + 20);
  settle();
  CHECK(asking());
  write_input("Hi");
  CHECK(!asking());
  static const uint8_t letters[2][8] = {
      {0x88, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88, 0},
      {0x20, 0x00, 0x60, 0x20, 0x20, 0x20, 0x70, 0}};
  for (int i = 0; i < 2 * 64; i++) {
    dots[20 + i / 8 % 8][13 + i / 64 * 6 + i % 8] |=
        letters[i / 64][i / 8 % 8] >> (7 - i % 8) & 1;
  }
  CHECK(wrong_dots() == 0);
}

/*------------------------------------ Apps ----------------------------------*/

/* The menu of the system: the desktop, then the open apps */
static void switch_to(int item) {
  P08_press_key(&p08, P08_KEY_F1 + 9);
  frames(60);
  for (int i = 0; i < 6 && *ram(at.menu_system) == 0; i++) {
    P08_press_key(&p08, P08_KEY_RIGHT);
    frames(60);
  }
  CHECK(*ram(at.menu_system) == 1);
  for (int i = 0; i < 8 && *ram(at.menu_item) != item; i++) {
    P08_press_key(&p08, P08_KEY_DOWN);
    frames(6);
  }
  CHECK(*ram(at.menu_item) == item);
  press('\n');
}

/* Apps wait on the disk, and go on where they were left */
static void test_switching(P08_Model model, const uint8_t *drive) {
  static uint8_t first[16000], second[16000], files[16000];
  start_desk08(model, drive);
  CHECK(open_app("Notepad.G08"));
  calculate("The first text");
  same_picture(first, true);
  switch_to(0);
  CHECK(desktop() && *ram(0xF7F7) == 0xFF && *ram(0xF7FA) == 1);
  CHECK(open_app("Notepad.G08"));
  calculate("Another one\nwith two lines");
  press(P08_KEY_UP);
  same_picture(second, true);
  CHECK(*ram(0xF7F7) == 1 && *ram(0xF7FA) == 2);
  int cursor = word(at.cursor);

  switch_to(1);
  same_picture(first, false);
  CHECK(text_now("The first text"));
  calculate("!");
  CHECK(text_now("The first text!"));
  uint64_t start = p08.cycles;
  P08_set_mods(&p08, P08_MOD_CONTROL);
  press(P08_KEY_TAB);
  P08_set_mods(&p08, 0);
  int time = (int)((p08.cycles - start) / 1000);
  printf("Changing to another app takes %d ms\n", time);
  CHECK(time < 1700);
  same_picture(second, false);
  CHECK(text_now("Another one\nwith two lines") && word(at.cursor) == cursor);

  /* Control and Tab: the next one, the desktop is after the last */
  P08_set_mods(&p08, P08_MOD_CONTROL);
  press(P08_KEY_TAB);
  P08_set_mods(&p08, 0);
  CHECK(desktop());
  P08_press_key(&p08, 'c'); /* Files, with an open folder */
  frames(150);
  settle();
  press(P08_KEY_PAGE_DOWN);
  press('\n');
  CHECK(!asking());
  same_picture(files, true);
  CHECK(*ram(0xF7FA) == 3);
  P08_set_mods(&p08, P08_MOD_CONTROL);
  press(P08_KEY_TAB); /* The desktop */
  press(P08_KEY_TAB);
  P08_set_mods(&p08, 0);
  CHECK(text_now("The first text!"));
  switch_to(3);
  same_picture(files, false);

  /* One more is possible, but not two */
  switch_to(0);
  CHECK(open_app("Calculator.G08") && *ram(0xF7FA) == 4);
  switch_to(0);
  CHECK(open_app("Paint.G08") && asking() && *ram(0xF7FA) == 4);
  press('\n');
  CHECK(desktop());

  /* An app that ends is not in the list, the others are still there */
  switch_to(4);
  menu(0, 1);
  frames(60);
  CHECK(desktop() && *ram(0xF7FA) == 3);
  switch_to(2);
  CHECK(text_now("Another one\nwith two lines"));

  /* No space: the app stays, and nothing is lost */
  FS08 fs = disk(2);
  static uint8_t big[P08_HARD_SIZE];
  FS08_delete(&fs, "Desk08/System/App 2.W08");
  uint32_t space = FS08_free_space(&fs);
  CHECK(FS08_write(&fs, "Big.T08", big, space - 4096) == FS08_OK);
  switch_to(0);
  CHECK(asking());
  CHECK(strcmp((char *)ram(word(at.ask_text)), "There is no space on the disk\nfor the app that has to wait.") == 0);
  press('\n');
  CHECK(!asking() && text_now("Another one\nwith two lines"));
  calculate("x");
  CHECK(word(at.length) == 27);
  fs = disk(2);
  FS08_delete(&fs, "Big.T08");
  CHECK(FS08_check(&fs, report) == 0);
  switch_to(0);
  menu(0, 3); /* Quit: it asks if something is still open */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(desktop());

  /* Turned off now: the files of the open apps are not needed any more */
  CHECK(exists(2, "Desk08/System/App 1.W08"));
  P08_power_cycle(&p08);
  CHECK(wait_prompt());
  type("desk08\n");
  frames(300);
  CHECK(desktop());
  for (int i = 1; i <= 4; i++) {
    char name[40];
    snprintf(name, sizeof(name), "Desk08/System/App %d.W08", i);
    CHECK(!exists(2, name));
  }
}

/*----------------------------- Groups and own icons -------------------------*/

/* The apps on the desktop are the ones in names, with a space after each */
static bool on_desktop(const char *names) {
  char now[600] = "";
  for (int i = 0; i < *ram(at.shown_count); i++) {
    strcat(now, app_name(*ram(0x7800 + i)));
    strcpy(strrchr(now, '.'), " ");
  }
  if (strcmp(now, names) != 0) {
    printf("  on the desktop: %s\n", now);
  }
  return strcmp(now, names) == 0;
}

/* Selects the app: tests of all the apps are in this order */
static void select_app(int app) {
  for (int i = 0; i < 40 && *ram(0xF7F2) != app; i++) {
    press(*ram(0xF7F2) < app ? P08_KEY_RIGHT : P08_KEY_LEFT);
  }
}

static void test_groups(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  FS08 fs = disk(2);
  add(&fs, "Desk08/Apps/Snake.G08", "Programs/Desk08/Snake.G08");
  menu(0, 2);
  CHECK(on_desktop("Files Notepad Paint Calculator Music Disk tools Help Settings Snake "));
  menu(3, 1);
  CHECK(on_desktop("Files Help Settings "));
  menu(3, 2);
  CHECK(on_desktop("Notepad Paint Calculator Music Disk tools "));
  menu(3, 3);
  CHECK(on_desktop("Snake "));
  menu(3, 4);
  CHECK(on_desktop(""));
  press('\n'); /* There is nothing to open */
  CHECK(!asking() && windows() == 0);
  menu(2, 1);
  CHECK(asking());
  press('\n');

  /* Paint goes to the games, Settings stays */
  menu(3, 0);
  CHECK(on_desktop("Files Notepad Paint Calculator Music Disk tools Help Settings Snake "));
  select_app(2);
  menu(2, 1);
  CHECK(windows() == 1);
  click(9 * 8 + 24, 46 + 12 + 30 + 4);
  click(11 * 8 + 24, 46 + 12 + 82 + 6);
  settle();
  CHECK(windows() == 0);
  select_app(4);
  menu(2, 1);
  press(P08_KEY_ESCAPE);
  menu(3, 3);
  CHECK(on_desktop("Paint Snake "));

  /* A new name for the group */
  menu(3, 7);
  CHECK(asking());
  for (int i = 0; i < 5; i++) { /* Games */
    press(P08_KEY_BACKSPACE);
  }
  write_input("Fun and much more");
  CHECK(!asking() && strcmp((char *)ram(at.group_names + 2 * 13),
                            "Fun and much") == 0);

  /* The icon is a part of the picture that was copied in Paint */
  static uint8_t picture[2 + 5 * 40];
  picture[0] = 5;
  picture[1] = 40;
  for (int i = 2; i < (int)sizeof(picture); i++) {
    picture[i] = rand();
  }
  select_app(1);
  menu(2, 2);
  CHECK(asking()); /* Nothing was copied */
  press('\n');
  CHECK(FS08_write(&fs, "DOS/Clipboard.I08", picture, sizeof(picture)) ==
        FS08_OK);
  menu(2, 2);
  CHECK(!asking());
  for (int start = 0; start < 2; start++) {
    int wrong = 0;
    const uint8_t *icon = ram(0x8000 + 8 * 64 + 4); /* Snake */
    for (int i = 0; i < 60; i++) {
      wrong += icon[i] != picture[2 + i / 3 * 5 + i % 3];
    }
    CHECK(wrong == 0 && strcmp(app_name(8), "Snake.G08") == 0);
    CHECK(on_desktop("Paint Snake "));
    CHECK(strcmp((char *)ram(at.group_names + 2 * 13), "Fun and much") == 0);
    if (start == 0) { /* The same again after the computer was off */
      static uint8_t kept[P08_HARD_SIZE];
      memcpy(kept, p08.drives[2].data, sizeof(kept));
      start_desk08(model, kept);
    }
  }
  fs = disk(2);

  /* A narrow picture, then the icon of the app again */
  picture[0] = 1;
  picture[1] = 3;
  FS08_write(&fs, "DOS/Clipboard.I08", picture, 5);
  select_app(1);
  menu(2, 2);
  int wrong = 0;
  for (int i = 0; i < 60; i++) {
    wrong += *ram(0x8000 + 8 * 64 + 4 + i) !=
             (i % 3 == 0 && i < 9 ? picture[2 + i / 3] : 0);
  }
  CHECK(wrong == 0);
  menu(2, 3);
  static uint8_t file[40000];
  load("Programs/Desk08/Snake.G08", file, sizeof(file));
  CHECK(memcmp(ram(0x8000 + 8 * 64 + 4), file + 4, 60) == 0);
  CHECK(on_desktop("Paint Snake "));

  /* An app is removed, the others stay in their groups */
  FS08_delete(&fs, "Desk08/Apps/Snake.G08");
  menu(0, 2);
  CHECK(on_desktop("Paint "));
  CHECK(no_damage());
}

/*------------------------------------ Help ----------------------------------*/

static bool help_shows(const char *title) { /* Its first line */
  return settle() && !asking() && windows() == 1 &&
         strncmp((char *)ram(at.help_text) + 2, title, strlen(title)) == 0;
}

/* The text of Notepad */
static bool kept(void) {
  return word(at.length) == 4 && memcmp(ram(0x7E00), "Kept", 4) == 0;
}

static void test_help(P08_Model model, const uint8_t *drive) {
  start_desk08(model, drive);
  press(P08_KEY_F1); /* The desktop has a topic too */
  CHECK(help_shows("Desktop\n"));
  press(P08_KEY_ESCAPE);
  CHECK(desktop());

  /* The app that waits is there again after it */
  CHECK(open_app("Notepad.G08"));
  type("Kept");
  press(P08_KEY_F1);
  CHECK(help_shows("Notepad\n"));
  press(P08_KEY_F1);
  CHECK(help_shows("Contents\n"));
  press(P08_KEY_RIGHT); /* Calculator, Desk08, Desktop.. */
  press(P08_KEY_ENTER);
  CHECK(help_shows("Desk08\n"));
  press(P08_KEY_BACKSPACE);
  press(P08_KEY_BACKSPACE);
  CHECK(help_shows("Notepad\n"));
  press(P08_KEY_ESCAPE);
  CHECK(settle() && windows() == 1 &&
        kept());

  /* From its menu, for another app. The old one is replaced. */
  menu(2, 2);
  CHECK(help_shows("Notepad\n"));
  menu(1, 0);
  CHECK(desktop());
  press(P08_KEY_F1);
  CHECK(help_shows("Desktop\n"));
  press(P08_KEY_ESCAPE);
  CHECK(desktop());
  menu(4, 1);
  CHECK(settle() && kept());

  /* An app without a topic: the contents */
  menu(2, 0);
  FS08 fs = disk(2);
  CHECK(FS08_delete(&fs, "Desk08/Help/Calculator.H08") == FS08_OK);
  CHECK(desktop() && open_app("Calculator.G08"));
  press(P08_KEY_F1);
  CHECK(help_shows("Contents\n"));
  press(P08_KEY_ESCAPE);
  CHECK(settle() && windows() == 1);
  CHECK(no_damage());
}

int main(int argc, char *argv[]) {
  if (argc < 4) {
    printf("Usage: %s BUILD_FOLDER MODEL PART [SEED]\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  srand(argc > 4 ? atoi(argv[4]) : 8);
  find_addresses();
  make_hard_drive();
  static uint8_t full[P08_HARD_SIZE];
  make_full(full);

  switch (atoi(argv[3])) {
  case 1:
    test_setup(model);
    test_custom(model);
    break;
  case 2:
    test_power(model, full);
    break;
  case 3:
    test_desktop(model, full);
    test_dos_programs(model, full);
    break;
  case 8:
    test_help(model, full);
    break;
  case 5:
    test_switching(model, full);
    break;
  case 7:
    test_groups(model, full);
    break;
  case 6:
    test_paint_clipboard(model, full);
    break;
  default:
    test_calculator(model, full);
    test_notepad(model, full);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
