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
| FILE        | test_edit.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | DOS08 - test program of EDIT                                   |
+-------------+---------------------------------------------------------------*/

#include "addresses.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Addresses in the programs */
static struct {
  uint16_t buffer, cursor, length, gap, starts, get_key, get_key_end;
} at;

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
    uint8_t c = vram[(number + scroll) % 25 * 80 + i];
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

/*----------------------------------- Text -----------------------------------*/

static uint8_t *ram(uint16_t addr) {
  return addr < 0xE000 ? &p08.main_ram[addr - 0x2000]
                       : &p08.auto_ram[addr - 0xE000];
}

static int word(uint16_t address) {
  return ram(address)[0] << 8 | ram(address)[1];
}

#define TEXT_MAX 0x5000
#define COLUMNS 79
#define ROWS 23

/* The same text in C */
static char text[TEXT_MAX + 1];
static int text_length;
static int text_cursor;

static bool same_text(void) {
  int cursor = word(at.cursor);
  int length = word(at.length);
  int gap = word(at.gap);
  if (length != text_length || cursor != text_cursor ||
      gap != TEXT_MAX - length) {
    printf("  length %d (%d), cursor %d (%d), gap %d\n", length, text_length,
           cursor, text_cursor, gap);
    return false;
  }
  return memcmp(ram(at.buffer), text, cursor) == 0 &&
         memcmp(ram(at.buffer + cursor + gap), text + cursor,
                length - cursor) == 0;
}

/* The start of the next line, or -1. visible = its characters on the screen */
static int next_line(int start, int *visible) {
  int last_word = 0;
  for (int i = 0;; i++) {
    if (start + i == text_length) {
      *visible = i;
      return -1;
    }
    char c = text[start + i];
    if (c == '\n' || (i == COLUMNS && c == ' ')) {
      *visible = i;
      return start + i + 1;
    }
    if (i == COLUMNS) {
      *visible = last_word ? last_word : i;
      return start + *visible;
    }
    if (c == ' ') {
      last_word = i + 1;
    }
  }
}

static const uint8_t *vram(void) {
  return p08.model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
}

/* The lines on the screen */
static bool right_lines(void) {
  int start = word(at.starts);
  bool cursor_visible = false;
  for (int row = 0; row < ROWS; row++) {
    int visible = 0;
    int next = -1;
    if (start >= 0) {
      next = next_line(start, &visible);
      cursor_visible |=
          text_cursor >= start && (next < 0 || text_cursor < next);
    }
    for (int i = 0; i < 80; i++) {
      uint8_t expected = i < visible ? text[start + i] : i < COLUMNS ? ' ' : 0;
      if (expected == '\t') {
        expected = '?'; /* The font does not have it */
      }
      if ((vram()[(row + 1) * 80 + i] & 0x7F) != expected) {
        printf("  Line %d, column %d is different\n", row, i);
        return false;
      }
    }
    start = next;
  }
  return cursor_visible;
}

/* A row of the screen that is inverted, without the spaces at its end */
static bool bar(int number, const char *expected) {
  char shown[81];
  int cursors = 0; /* It inverts a character while a question waits */
  for (int i = 0; i < 80; i++) {
    uint8_t c = vram()[number * 80 + i];
    if (c < 0x80 && ++cursors > 1) {
      return false;
    }
    shown[i] = c & 0x7F;
  }
  int length = 80;
  while (length && shown[length - 1] == ' ') {
    length--;
  }
  shown[length] = '\0';
  if (strcmp(shown, expected) != 0) {
    printf("  Bar: \"%s\"\n", shown);
    return false;
  }
  return true;
}

/* The first row: the menus, then the name of the text */
static bool title(const char *name) {
  char expected[128];
  snprintf(expected, sizeof(expected), "  File   Edit   Search   Help   %s", name);
  return bar(0, expected);
}

#define KEYS                                                                   \
  " F10 Menu   F2 Save   F3 Save as   F5 Find   F6 Next   Esc Quit"
#define SAVE (P08_KEY_F1 + 1)
#define SAVE_AS (P08_KEY_F1 + 2)

/* Waits until the program waits for the next key, returns the frames */
static int settle(void) {
  int waiting = 0;
  for (int i = 0; i < 3000; i++) {
    frames(1);
    int prg = p08.cpu.reg_prg; /* EDIT, or the command line after it */
    bool waits = p08.key_count == 0 &&
                 ((prg >= at.get_key && prg < at.get_key_end) ||
                  (prg >= ADDRESS(auto, text_get_key) &&
                   prg < ADDRESS(auto, text_read_line)));
    waiting = waits ? waiting + 1 : 0;
    if (waiting == 2) {
      return i - 1;
    }
  }
  printf("EDIT does not wait for a key, PRG = %04X\n", p08.cpu.reg_prg);
  failures++;
  return 3000;
}

static int press(uint8_t key) {
  P08_press_key(&p08, key);
  return settle();
}

static void insert(char c) {
  if (text_length < TEXT_MAX) {
    memmove(text + text_cursor + 1, text + text_cursor,
            text_length - text_cursor);
    text[text_cursor++] = c;
    text_length++;
  }
  press(c);
}

static void remove_character(bool before) {
  if (before && text_cursor > 0) {
    text_cursor--;
  } else if (before || text_cursor == text_length) {
    press(before ? P08_KEY_BACKSPACE : P08_KEY_DELETE);
    return;
  }
  text_length--;
  memmove(text + text_cursor, text + text_cursor + 1,
          text_length - text_cursor);
  press(before ? P08_KEY_BACKSPACE : P08_KEY_DELETE);
}

static bool on_disk(int drive, const char *path) {
  static uint8_t data[P08_DISK_SIZE];
  FS08 fs = disk(drive);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.type != FS08_type(path) ||
      file.size != (uint32_t)text_length) {
    return false;
  }
  FS08_read(&fs, &file, data);
  return memcmp(data, text, text_length) == 0;
}

static void make_text(int length) {
  text_length = length;
  text_cursor = 0;
  for (int i = 0; i < length; i++) {
    int number = (i * 7 + i / 11) % 131;
    text[i] = number < 115   ? 'a' + number % 26
              : number < 129 ? ' '
              : number < 130 ? '\t'
                             : '\n';
  }
}

/* Changes the disk in drive B */
static void put_file(const char *path) {
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  if (FS08_type(path) == FS08_FOLDER) {
    FS08_create_folder(&fs, path);
  } else {
    FS08_write(&fs, path, (const uint8_t *)text, text_length);
  }
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
}

static void edit(const char *command) {
  type("cls\n");
  frames(4);
  wait_prompt();
  type(command);
  type("\n");
  frames(60);
  settle();
}

#define LEAVES() CHECK((press(P08_KEY_ESCAPE), wait_prompt()))

/*----------------------------------- Tests ----------------------------------*/

static void test_typing(P08_Model model, int steps) {
  turn_on(model, false);
  edit("edit");
  CHECK(title("New text") && bar(24, KEYS));
  text_length = text_cursor = 0;
  static const char words[] = "aaeeiioouu bcdfgh lmnr stwy  ,.\n";
  for (int i = 0; i < steps && !failures; i++) {
    int action = rand() % 100;
    if (action < 62 || i < 400) {
      insert(rand() % 60 == 0 ? '\n'
             : i % 900 < 170  ? 'x' /* Sometimes very long words */
                              : words[rand() % (sizeof(words) - 1)]);
    } else if (action < 71) {
      remove_character(true);
    } else if (action < 77) {
      remove_character(false);
    } else if (action < 82) {
      text_cursor -= text_cursor > 0;
      press(P08_KEY_LEFT);
    } else if (action < 87) {
      text_cursor += text_cursor < text_length;
      press(P08_KEY_RIGHT);
    } else {
      /* The C080 decides where the cursor goes, only the line is checked */
      static const uint8_t keys[] = {
          P08_KEY_UP,  P08_KEY_UP,      P08_KEY_DOWN,     P08_KEY_HOME,
          P08_KEY_END, P08_KEY_PAGE_UP, P08_KEY_PAGE_DOWN};
      press(keys[rand() % sizeof(keys)]);
      text_cursor = word(at.cursor);
      CHECK(text_cursor <= text_length);
    }
    CHECK(same_text());
    CHECK(right_lines());
    if (i % 100 == 99) {
      CHECK(title("New text *") && bar(24, KEYS));
    }
    if (failures) {
      printf("After step %d\n", i);
    }
  }

  /* An own name, then a new line in the middle of the text */
  press(SAVE);
  type("b:Typed text\n");
  frames(60);
  settle();
  CHECK(title("b:Typed text.T08") && bar(24, " Saved"));
  CHECK(on_disk(1, "Typed text.T08") && right_lines() && same_text());
  insert('\n');
  CHECK(title("b:Typed text.T08 *") && bar(24, KEYS));
  press(SAVE);
  CHECK(on_disk(1, "Typed text.T08") && no_damage());
  LEAVES();
}

static void test_moving(P08_Model model) {
  turn_on(model, false);
  edit("edit");
  text_length = text_cursor = 0;
  for (int i = 0; i < 63; i++) { /* Lines of 0 - 8 characters */
    for (int j = 0; j < i % 9; j++) {
      insert('a' + j);
    }
    insert('\n');
  }
  CHECK(same_text() && right_lines());
  press(P08_KEY_UP); /* The last line has 8 characters */
  CHECK(word(at.cursor) == text_length - 9);
  press(P08_KEY_END);
  CHECK(word(at.cursor) == text_length - 1);
  press(P08_KEY_UP); /* 7, then up and down keep the column */
  press(P08_KEY_UP);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  CHECK(word(at.cursor) == text_length - 1);
  press(P08_KEY_HOME);
  CHECK(word(at.cursor) == text_length - 9);
  for (int i = 0; i < 70; i++) {
    press(P08_KEY_UP);
  }
  CHECK(word(at.cursor) == 0 && word(at.starts) == 0);
  for (int i = 0; i < 4; i++) {
    press(P08_KEY_PAGE_DOWN);
  }
  CHECK(word(at.cursor) == text_length);
  for (int i = 0; i < 4; i++) {
    press(P08_KEY_PAGE_UP);
  }
  text_cursor = 0;
  CHECK(same_text() && right_lines());

  /* A line that is exactly as wide as the screen */
  text_length = text_cursor = 0;
  press(P08_KEY_ESCAPE);
  type("n");
  CHECK(wait_prompt());
  edit("edit");
  for (int i = 0; i < COLUMNS; i++) {
    insert('x');
  }
  CHECK(same_text() && right_lines());
  insert(' ');
  insert('y');
  CHECK(same_text() && right_lines());
}

static void test_files(P08_Model model) {
  turn_on(model, false);
  static const int sizes[] = {0, 1, 511, 512, 513, 5000, 0x4FFF};
  for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
    make_text(sizes[i]);
    put_file(i % 2 ? "Sizes.T08" : "Sizes.B08");
    edit(i % 2 ? "edit b:sizes" : "edit b:sizes.b08");
    CHECK(title(i % 2 ? "b:sizes.T08" : "b:sizes.b08") && same_text() &&
          right_lines());
    insert('A');
    press(P08_KEY_END);
    text_cursor = word(at.cursor);
    insert('B');
    CHECK(sizes[i] < 0x4FFF ? bar(24, KEYS)
                            : bar(24, " The text is too long."));
    CHECK(same_text() && right_lines());
    press(SAVE);
    CHECK(bar(24, " Saved") && same_text() && on_disk(1, i % 2 ? "sizes.t08" : "sizes.b08"));
    CHECK(!exists(1, "Edit new.W08") && no_damage());
    LEAVES();
  }

  /* These cannot be opened */
  make_text(TEXT_MAX);
  put_file("Big.T08");
  SHOWS("edit b:big", "This file is too big, the limit is 20K.");
  put_file("Folder");
  SHOWS("edit dos\\command.e08", "This file is not a text.");
  SHOWS("edit nothing\\name", "There is no such folder.");
  SHOWS("edit c:name", "The disk cannot be used.");
  SHOWS("edit x:name", "There is no such drive.");
  SHOWS("edit 123456789012345678901", "This name cannot be used.");

  /* A new file, from another folder */
  RUN("b:");
  RUN("cd folder");
  edit("edit \\folder\\Startup.B08");
  CHECK(title("\\folder\\Startup.B08") && bar(24, " New file"));
  text_length = text_cursor = 0;
  for (const char *c = "@echo It works"; *c; c++) {
    insert(*c);
  }
  press(SAVE);
  CHECK(on_disk(1, "Folder/Startup.B08"));
  LEAVES();
  SHOWS("startup", "It works");

  /* Save as: Esc cancels it */
  edit("edit startup.b08");
  text_cursor = 0;
  insert('@');
  press(SAVE_AS);
  press(P08_KEY_ESCAPE);
  CHECK(title("startup.b08 *") && right_lines());
  press(SAVE_AS);
  type("\"wrong/\n");
  frames(60);
  settle();
  CHECK(bar(24, " There is no such folder.") && right_lines());
  press(SAVE_AS);
  type("..\\big\n");
  frames(60);
  settle();
  CHECK(bar(24, " This file already exists. Replace it? (Y/N)"));
  press('n');
  CHECK(title("startup.b08 *") && bar(24, KEYS));
  CHECK(!on_disk(1, "Big.T08") && right_lines());
  press(SAVE_AS);
  type("..\\big\n");
  frames(60);
  settle();
  press('y');
  CHECK(title("..\\big.T08") && bar(24, " Saved") && on_disk(1, "Big.T08"));

  LEAVES();
  CHECK(no_damage());
}

/* Problems while saving do not lose the text or the old file */
static void test_problems(P08_Model model) {
  turn_on(model, false);
  make_text(9000);
  put_file("Text.T08");
  put_file("Empty");
  edit("edit b:text");
  insert('A');
  press(SAVE_AS);
  type("b:12345678901234567\n");
  frames(60);
  settle();
  CHECK(bar(24, " This name cannot be used.") && exists(1, "Empty"));
  static uint8_t kept[P08_DISK_SIZE];
  memcpy(kept, p08.drives[1].data, sizeof(kept));
  P08_eject_disk(&p08, 1);
  press(SAVE);
  CHECK(bar(24, " The disk cannot be used. Is there a disk in the drive?"));
  P08_insert_disk(&p08, 1, kept, sizeof(kept), false);

  /* The disk is full */
  FS08 fs = disk(1);
  static uint8_t data[P08_DISK_SIZE];
  uint32_t space = FS08_free_space(&fs) - 9000;
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  CHECK(FS08_write(&fs, "Full.W08", data, space) == FS08_OK);
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  press(SAVE);
  CHECK(bar(24, " The disk is full.") && title("b:text.T08 *"));
  CHECK(!on_disk(1, "Text.T08") && exists(1, "Text.T08") && same_text());
  CHECK(!exists(1, "Edit new.W08") && no_damage());

  /* Esc asks first, and saving is still possible on another disk */
  press(P08_KEY_ESCAPE);
  CHECK(bar(24, " Save the text? (Y/N, Esc: continue)"));
  press(P08_KEY_ESCAPE);
  CHECK(bar(24, KEYS) && right_lines());
  press(P08_KEY_ESCAPE);
  press('y');
  CHECK(bar(24, " The disk is full."));
  P08_insert_disk(&p08, 1, kept, sizeof(kept), false);
  press(P08_KEY_ESCAPE);
  type("y");
  CHECK(wait_prompt() && on_disk(1, "Text.T08") && no_damage());

  /* The changes are not saved */
  edit("edit b:text");
  press('B');
  press(P08_KEY_ESCAPE);
  type("n");
  CHECK(wait_prompt() && on_disk(1, "Text.T08"));
}

static void test_speed(P08_Model model) {
  turn_on(model, false);
  make_text(0x4FF0);
  put_file("Long.T08");
  edit("edit b:long");
  int worst = 0;
  for (int i = 0; i < 30; i++) {
    int time = press('a');
    worst = time > worst ? time : worst;
    press(P08_KEY_BACKSPACE);
  }
  int page = press(P08_KEY_PAGE_DOWN);
  int up = press(P08_KEY_PAGE_UP);
  printf("In a text of 20K: a key %d ms, page down %d ms, page up %d ms\n",
         worst * 1000 / 60, page * 1000 / 60, up * 1000 / 60);
  CHECK(worst <= 20 && page <= 60 && up <= 120);
}

/* A key with Shift */
static void shift(uint8_t key, int times) {
  P08_set_mods(&p08, P08_MOD_SHIFT);
  while (times--) {
    press(key);
  }
  P08_set_mods(&p08, 0);
}

/* The inverted characters are the text from "from" until "to", without the cursor */
static bool selected(int from, int to) {
  int cursor = (ram(ADDRESS(dos08_edit, con_cursor_row))[0]) * 80 +
               ram(ADDRESS(dos08_edit, con_cursor_col))[0];
  int start = word(at.starts);
  for (int line = 0; line < ROWS; line++) {
    int visible = 0;
    int next = start < 0 ? -1 : next_line(start, &visible);
    for (int i = 0; i < COLUMNS; i++) {
      bool inverted = vram()[(line + 1) * 80 + i] & 0x80;
      if ((line + 1) * 80 + i != cursor &&
          inverted != (i < visible && start + i >= from && start + i < to)) {
        printf("  Line %d, column %d is %sinverted\n", line, i,
               inverted ? "" : "not ");
        return false;
      }
    }
    start = next;
  }
  return true;
}

static void answer(const char *line) {
  for (; *line; line++) {
    press(*line);
  }
}

static void click(int column, int line) {
  P08_set_mouse(&p08, column * 4 + 1, line * 8 + 3, 0);
  frames(3);
  P08_set_mouse(&p08, column * 4 + 1, line * 8 + 3, 1);
  frames(3);
  P08_set_mouse(&p08, column * 4 + 1, line * 8 + 3, 0);
  settle();
}

static void replace_part(int from, int to, const char *with) {
  int length = strlen(with);
  memmove(text + from + length, text + to, text_length - to);
  memcpy(text + from, with, length);
  text_length += length - (to - from);
  text_cursor = from + length;
}

/* Selecting, the clipboard, searching, the menus and the mouse */
static void test_menus(P08_Model model) {
  turn_on(model, false);
  static const char start[] =
      "First line\nSecond line\nThird one\n\nThe line of the end\n";
  text_length = strlen(start);
  text_cursor = 0;
  memcpy(text, start, text_length);
  put_file("Text.T08");
  edit("edit b:text");
  CHECK(same_text() && right_lines() && selected(0, 0));

  /* Selecting with Shift, also backwards */
  shift(P08_KEY_RIGHT, 5);
  CHECK(selected(0, 5));
  shift(P08_KEY_DOWN, 2);
  CHECK(selected(0, 28));
  shift(P08_KEY_UP, 1);
  CHECK(selected(0, 16));
  press(P08_KEY_RIGHT);
  CHECK(selected(0, 0));
  shift(P08_KEY_UP, 1);
  CHECK(selected(6, 17));
  press(3); /* Ctrl + C */
  CHECK(bar(24, KEYS) && selected(6, 17));
  press(24); /* Ctrl + X */
  replace_part(6, 17, "");
  CHECK(same_text() && right_lines() && selected(0, 0));
  press(P08_KEY_PAGE_DOWN);
  press(22); /* Ctrl + V */
  replace_part(text_length, text_length, "line\nSecond");
  CHECK(same_text() && right_lines());
  press(22);
  replace_part(text_length, text_length, "line\nSecond");
  CHECK(same_text() && right_lines());
  shift(P08_KEY_LEFT, 6); /* A letter replaces it */
  press('x');
  replace_part(text_length - 6, text_length, "x");
  CHECK(same_text() && right_lines());
  shift(P08_KEY_LEFT, 3);
  press(P08_KEY_DELETE);
  replace_part(text_length - 3, text_length, "");
  CHECK(same_text() && right_lines());

  /* Searching: the size of the letters does not matter, it goes around */
  press(P08_KEY_F1 + 4);
  answer("LINE\n");
  int found = word(at.cursor);
  CHECK(found == 11 && selected(7, 11));
  text_cursor = found;
  CHECK(same_text());
  press(P08_KEY_F1 + 5);
  text_cursor = word(at.cursor);
  CHECK(memcmp(text + text_cursor - 4, "line", 4) == 0 && text_cursor > found);
  press(P08_KEY_F1 + 4);
  answer("nothing like this\n");
  CHECK(bar(24, " The text does not contain this.") && same_text());

  /* Replacing: one, not the next, then all */
  press(P08_KEY_HOME);
  press(P08_KEY_PAGE_UP);
  press(P08_KEY_F1 + 6);
  answer("line\n");
  answer("row 1\n");
  CHECK(bar(24, " Replace this one? (Y/N, A: all, Esc: stop)"));
  press('n');
  press('y');
  press('a');
  CHECK(bar(24, KEYS));
  text_length = word(at.length);
  text_cursor = word(at.cursor);
  {
    static char now[TEXT_MAX + 1];
    int gap = word(at.gap);
    memcpy(now, ram(at.buffer), text_cursor);
    memcpy(now + text_cursor, ram(at.buffer + text_cursor + gap),
           text_length - text_cursor);
    now[text_length] = '\0';
    CHECK(strstr(now, "First  line\n") && strstr(now, "The row 1 of") &&
          !strstr(strstr(now, "The row 1 of"), "line"));
    memcpy(text, now, text_length);
  }
  CHECK(same_text() && right_lines());

  /* Going to a line, and the menus */
  press(P08_KEY_F1 + 7);
  answer("2\n");
  text_cursor = strchr(text, '\n') + 1 - text;
  CHECK(same_text() && right_lines());
  press(P08_KEY_F1 + 9);
  CHECK(on_screen("Save as...   F3"));
  press(P08_KEY_RIGHT);
  CHECK(on_screen("Paste      Ctrl+V") && !on_screen("Save as...   F3"));
  press(P08_KEY_UP);
  press('\n'); /* Select all */
  CHECK(!on_screen("Paste      Ctrl+V") && selected(0, text_length));
  press(P08_KEY_LEFT);
  text_cursor = word(at.cursor);
  CHECK(right_lines());

  /* The mouse: a place, a longer selection, and a menu */
  click(2, 2);
  int second = strchr(text, '\n') + 1 - text;
  text_cursor = second + 2;
  CHECK(same_text());
  P08_set_mods(&p08, P08_MOD_SHIFT);
  click(4, 2);
  P08_set_mods(&p08, 0);
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
  CHECK(word(at.cursor) == second + 4);
  click(9, 0);
  CHECK(on_screen("Paste      Ctrl+V"));
  click(70, 20);
  CHECK(!on_screen("Paste      Ctrl+V"));
  click(3, 0);
  click(4, 4); /* Save */
  frames(60);
  settle();
  text_cursor = word(at.cursor);
  CHECK(bar(24, " Saved") && on_disk(1, "Text.T08"));

  /* Printing starts it again with the same text */
  click(3, 0);
  press('p');
  for (int i = 0; i < 3000 && !on_screen("F10 Menu"); i++) {
    frames(1);
  }
  settle();
  text_cursor = 0;
  CHECK(title("b:text.T08") && same_text() && no_damage());

  /* New, then opening it again */
  insert('A');
  press(P08_KEY_F1 + 9);
  press('n');
  press('n');
  text_length = text_cursor = 0;
  CHECK(title("New text") && same_text() && right_lines());
  press(P08_KEY_F1 + 9);
  press('o');
  answer("b:text\n");
  frames(60);
  settle();
  CHECK(title("b:text.T08") && word(at.length) > 40);
  LEAVES();
  SHOWS("echo %path%", "");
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

int main(int argc, char *argv[]) {
  if (argc < 4) {
    printf("Usage: %s BUILD_FOLDER MODEL PART [SEED]\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  srand(argc > 4 ? atoi(argv[4]) : 8);
  load_prompt_disk();
  at.buffer = 0x5000;
  at.cursor = ADDRESS(dos08_edit, cursor);
  at.length = ADDRESS(dos08_edit, length);
  at.gap = ADDRESS(dos08_edit, gap);
  at.starts = ADDRESS(dos08_edit, starts);
  at.get_key = ADDRESS(dos08_edit, con_event);
  at.get_key_end = ADDRESS(dos08_edit, con_event_end);
  if (atoi(argv[3]) == 1) {
    test_typing(model, 2500);
    test_speed(model);
  } else if (atoi(argv[3]) == 3) {
    test_menus(model);
  } else {
    test_moving(model);
    test_files(model);
    test_problems(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
