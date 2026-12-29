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

#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The names in the listing */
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
  size_t size = load("auto.bin", rom, sizeof(rom));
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

static uint16_t find(const char *listing, const char *name) {
  char path[1024];
  char line[1024];
  unsigned address = 0;
  snprintf(path, sizeof(path), "%s/%s", folder, listing);
  FILE *file = fopen(path, "r");
  while (file && fgets(line, sizeof(line), file)) {
    unsigned number;
    char found[256];
    if (sscanf(line, "%4X : %255s", &number, found) == 2 &&
        strcmp(found, name) == 0) {
      address = number;
    }
  }
  if (file) {
    fclose(file);
  }
  if (!address) {
    printf("%s is not in %s\n", name, path);
    exit(1);
  }
  return address;
}

static uint8_t *ram(uint16_t addr) {
  return addr < 0xE000 ? &p08.main_ram[addr - 0x2000]
                       : &p08.auto_ram[addr - 0xE000];
}

static int word(uint16_t address) {
  return ram(address)[0] << 8 | ram(address)[1];
}

#define TEXT_MAX 0x6000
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

#define KEYS " F2 Save   F3 Save as   Esc Quit"
#define SAVE (P08_KEY_F1 + 1)
#define SAVE_AS (P08_KEY_F1 + 2)

/* Waits until the program waits for the next key, returns the frames */
static int settle(void) {
  int waiting = 0;
  for (int i = 0; i < 3000; i++) {
    frames(1);
    bool waits = p08.key_count == 0 && p08.cpu.reg_prg >= at.get_key &&
                 p08.cpu.reg_prg < at.get_key_end;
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
  if (FS08_find(&fs, path, &file) != FS08_OK || file.type != FS08_TEXT ||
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
static void put_file(const char *path, FS08_Type type) {
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  if (type == FS08_FOLDER) {
    FS08_create_folder(&fs, path);
  } else {
    FS08_write(&fs, path, type, (const uint8_t *)text, text_length);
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
  CHECK(bar(0, " Edit: New text") && bar(24, KEYS));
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
      CHECK(bar(0, " Edit: New text *") && bar(24, KEYS));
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
  CHECK(bar(0, " Edit: b:Typed text") && bar(24, " Saved"));
  CHECK(on_disk(1, "Typed text") && right_lines() && same_text());
  insert('\n');
  CHECK(bar(0, " Edit: b:Typed text *") && bar(24, KEYS));
  press(SAVE);
  CHECK(on_disk(1, "Typed text") && no_damage());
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
  static const int sizes[] = {0, 1, 511, 512, 513, 5000, 0x5FFF};
  for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
    make_text(sizes[i]);
    put_file("Sizes", i % 2 ? FS08_TEXT : FS08_DATA);
    edit("edit b:sizes");
    CHECK(bar(0, " Edit: b:sizes") && same_text() && right_lines());
    insert('A');
    press(P08_KEY_END);
    text_cursor = word(at.cursor);
    insert('B');
    CHECK(sizes[i] < 0x5FFF ? bar(24, KEYS)
                            : bar(24, " The text is too long."));
    CHECK(same_text() && right_lines());
    press(SAVE);
    CHECK(bar(24, " Saved") && same_text() && on_disk(1, "sizes"));
    CHECK(!exists(1, "Edit new file") && no_damage());
    LEAVES();
  }

  /* These cannot be opened */
  make_text(TEXT_MAX);
  put_file("Big", FS08_TEXT);
  SHOWS("edit b:big", "This file is too big, the limit is 24K.");
  put_file("Folder", FS08_FOLDER);
  SHOWS("edit b:folder", "This is a folder.");
  SHOWS("edit dos\\command", "This file is not a text.");
  SHOWS("edit nothing\\name", "There is no such folder.");
  SHOWS("edit c:name", "The disk cannot be used.");
  SHOWS("edit x:name", "There is no such drive.");
  SHOWS("edit 123456789012345678901", "This name cannot be used.");

  /* A new file, from another folder */
  RUN("b:");
  RUN("cd folder");
  edit("edit \\folder\\Startup");
  CHECK(bar(0, " Edit: \\folder\\Startup") && bar(24, " New file"));
  text_length = text_cursor = 0;
  for (const char *c = "@echo It works"; *c; c++) {
    insert(*c);
  }
  press(SAVE);
  CHECK(on_disk(1, "Folder/Startup"));
  LEAVES();
  SHOWS("startup", "It works");

  /* Save as: Enter without a name cancels it */
  edit("edit startup");
  text_cursor = 0;
  insert('@');
  press(SAVE_AS);
  press('\n');
  CHECK(bar(0, " Edit: startup *") && right_lines());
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
  CHECK(bar(0, " Edit: startup *") && bar(24, KEYS));
  CHECK(!on_disk(1, "Big") && right_lines());
  press(SAVE_AS);
  type("..\\big\n");
  frames(60);
  settle();
  press('y');
  CHECK(bar(0, " Edit: ..\\big") && bar(24, " Saved") && on_disk(1, "Big"));

  LEAVES();
  CHECK(no_damage());
}

/* Problems while saving do not lose the text or the old file */
static void test_problems(P08_Model model) {
  turn_on(model, false);
  make_text(9000);
  put_file("Text", FS08_TEXT);
  put_file("Empty", FS08_FOLDER);
  edit("edit b:text");
  insert('A');
  press(SAVE_AS);
  type("b:empty\n");
  frames(60);
  settle();
  CHECK(bar(24, " This is a folder.") && exists(1, "Empty"));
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
  CHECK(FS08_write(&fs, "Full", FS08_DATA, data, space) == FS08_OK);
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  press(SAVE);
  CHECK(bar(24, " The disk is full.") && bar(0, " Edit: b:text *"));
  CHECK(!on_disk(1, "Text") && exists(1, "Text") && same_text());
  CHECK(!exists(1, "Edit new file") && no_damage());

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
  CHECK(wait_prompt() && on_disk(1, "Text") && no_damage());

  /* The changes are not saved */
  edit("edit b:text");
  press('B');
  press(P08_KEY_ESCAPE);
  type("n");
  CHECK(wait_prompt() && on_disk(1, "Text"));
}

static void test_speed(P08_Model model) {
  turn_on(model, false);
  make_text(0x5FF0);
  put_file("Long", FS08_TEXT);
  edit("edit b:long");
  int worst = 0;
  for (int i = 0; i < 30; i++) {
    int time = press('a');
    worst = time > worst ? time : worst;
    press(P08_KEY_BACKSPACE);
  }
  int page = press(P08_KEY_PAGE_DOWN);
  int up = press(P08_KEY_PAGE_UP);
  printf("In a text of 24K: a key %d ms, page down %d ms, page up %d ms\n",
         worst * 1000 / 60, page * 1000 / 60, up * 1000 / 60);
  CHECK(worst <= 20 && page <= 60 && up <= 120);
}

/* The disk of DOS without Setup, it starts with the prompt */
static void load_prompt_disk(void) {
  static const char text[] = "@FORMAT C: Hard drive\n@SYS C:\n@ECHO Ready\n";
  FS08 fs;
  load("dos08.img", image, sizeof(image));
  FS08_open(&fs, image, sizeof(image));
  FS08_delete(&fs, "Startup");
  FS08_delete(&fs, "Setup");
  FS08_write(&fs, "Install", FS08_TEXT, (const uint8_t *)text,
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
  at.buffer = 0x4000;
  at.cursor = find("dos08_edit.lst", "cursor");
  at.length = find("dos08_edit.lst", "length");
  at.gap = find("dos08_edit.lst", "gap");
  at.starts = find("dos08_edit.lst", "starts");
  at.get_key = find("auto.lst", "text_get_key");
  at.get_key_end = find("auto.lst", "text_read_line");
  if (atoi(argv[3]) == 1) {
    test_typing(model, 2500);
    test_speed(model);
  } else {
    test_moving(model);
    test_files(model);
    test_problems(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
