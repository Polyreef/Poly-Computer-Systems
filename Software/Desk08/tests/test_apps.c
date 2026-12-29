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
| FILE        | test_apps.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Notepad, Snake, Settings                                        |
+-------------+---------------------------------------------------------------*/

#include "p08.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The names in the listings of the assembler */
static struct {
  uint16_t wait_event, wait_end, pointer_busy, modal, window_count;
  uint16_t length, cursor, gap, starts, shown;
  uint16_t playing, score, head, tail, snake_direction;
  uint16_t pick_entries, pick_count, pick_selected;
} at;

static P08 p08;
static uint8_t image[P08_DISK_SIZE];
static const char *folder;
static int checks = 0;
static int failures = 0;

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    if (failures <= 20) {
      printf("FAIL line %d (model %d): %s\n", line, p08.model, what);
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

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

/* Finds the address of a name in a listing */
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

/* Runs until the system has been waiting for 8 frames */
static bool settle(void) {
  int waiting = 0;
  for (int i = 0; i < 6000; i++) {
    P08_run_frame(&p08);
    bool waits = p08.cpu.reg_prg >= at.wait_event &&
                 p08.cpu.reg_prg < at.wait_end &&
                 *ram(at.pointer_busy) == 0;
    waiting = waits ? waiting + 1 : 0;
    if (waiting == 8) {
      return true;
    }
  }
  printf("The system does not wait for events, PRG = %04X\n",
         p08.cpu.reg_prg);
  failures++;
  return false;
}

static void press(uint8_t key) {
  P08_press_key(&p08, key);
  settle();
}

static void menu(int number, int item) { /* Lines do not count */
  P08_press_key(&p08, P08_KEY_F1 + 9);
  for (int i = 0; i < 10; i++) {
    P08_run_frame(&p08);
  }
  int downs = number ? item : item + 1;
  for (int i = 0; i < number + downs; i++) {
    P08_press_key(&p08, i < number ? P08_KEY_RIGHT : P08_KEY_DOWN);
    for (int j = 0; j < 10; j++) {
      P08_run_frame(&p08);
    }
  }
  press(P08_KEY_ENTER);
}

static void write_text(const char *text) {
  for (int i = 0; i < 20; i++) {
    press(P08_KEY_BACKSPACE);
  }
  while (*text) {
    press(*text++);
  }
}

static void click(int x, int y) {
  for (int i = 0; i < 9; i++) {
    P08_set_mouse(&p08, x, y, i / 3 == 1);
    P08_run_frame(&p08);
  }
}

static bool asking(void) { return *ram(at.modal) == 1; }
static int windows(void) { return *ram(at.window_count); }
static int word(uint16_t address) {
  return ram(address)[0] << 8 | ram(address)[1];
}

static void frames(int count) {
  for (int i = 0; i < count; i++) {
    P08_run_frame(&p08);
  }
}

static void turn_on(P08_Model model) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("auto.bin", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  P08_set_mouse(&p08, 319, 199, 0);
  frames(400); /* AUTO and DOS */
  settle();
  settle();
}

/* From the desktop: opens drive A in Files, then the names in the list */
static void open_file(int position) {
  P08_press_key(&p08, 'a');
  frames(100);
  settle();
  for (int i = 0; i < position; i++) {
    press(P08_KEY_DOWN);
  }
  P08_press_key(&p08, P08_KEY_ENTER);
  frames(200);
}

/* The icons on the desktop, from 1. Files is always the first. */
static void open_program(int position) {
  for (int i = 1; i < position; i++) {
    press(P08_KEY_RIGHT);
  }
  P08_press_key(&p08, P08_KEY_ENTER);
  frames(200);
}

/* Selects the name in the window for opening files */
static bool pick(const char *name) {
  for (int page = 0; page < 5; page++) {
    int count = *ram(at.pick_count);
    for (int i = 0; i < count; i++) {
      if (strcmp((char *)ram(at.pick_entries + i * 32), name) == 0) {
        for (int j = 0; j < count && *ram(at.pick_selected) < i; j++) {
          press(P08_KEY_DOWN);
        }
        return *ram(at.pick_selected) == i;
      }
    }
    press(P08_KEY_PAGE_DOWN);
  }
  return false;
}

static void open_name(const char *name) {
  CHECK(pick(name));
  press(P08_KEY_ENTER);
}

/* Save as: in this folder, with this name */
static void save_name(const char *name) {
  press(P08_KEY_ENTER);
  write_text(name);
  press(P08_KEY_ENTER);
}

/*---------------------------------- Notepad ---------------------------------*/

#define TEXT_MAX 0x2A00
#define COLUMNS 37
#define ROWS 18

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
  return memcmp(ram(0x7600), text, cursor) == 0 &&
         memcmp(ram(0x7600 + cursor + gap), text + cursor, length - cursor) ==
             0;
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

/* The lines, the characters that were drawn, and the place of the cursor */
static bool right_lines(void) {
  int start = word(at.starts);
  bool cursor_visible = false;
  for (int row = 0; row < ROWS; row++) {
    int visible = 0;
    int next = -1;
    if (word(at.starts + row * 2) != (start < 0 ? 0xFFFF : start)) {
      printf("  Line %d starts at %d, not %d\n", row,
             word(at.starts + row * 2), start);
      return false;
    }
    if (start >= 0) {
      next = next_line(start, &visible);
      cursor_visible |=
          text_cursor >= start && (next < 0 || text_cursor < next);
    }
    for (int i = 0; i < COLUMNS; i++) {
      char expected = i < visible ? text[start + i] : ' ';
      if (*ram(at.shown + row * 40 + i) != (uint8_t)expected) {
        printf("  Line %d, column %d is different\n", row, i);
        return false;
      }
    }
    start = next;
  }
  return cursor_visible;
}

static uint8_t *vram(void) {
  return p08.model == P08_MODEL_2 ? p08.g160.vram : p08.g020.vram;
}

/* The screen is the same after the whole window is drawn again */
static bool right_screen(void) {
  static uint8_t before[16000];
  size_t size = p08.model == P08_MODEL_2 ? 16000 : 8000;
  memcpy(before, vram(), size);
  menu(0, 1); /* Open..., it is cancelled. The first question can be about an
                 unsaved text. */
  press(P08_KEY_ESCAPE);
  return !asking() && memcmp(before, vram(), size) == 0;
}

static void type(char c) {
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

static void test_typing(P08_Model model, int steps) {
  turn_on(model);
  open_program(2);
  CHECK(windows() == 1 && word(at.length) == 0);
  text_length = text_cursor = 0;
  static const char words[] = "aaeeiioouu bcdfgh lmnr stwy  ,.\n";
  for (int i = 0; i < steps && !failures; i++) {
    int action = rand() % 100;
    if (action < 60 || i < 300) {
      /* Sometimes very long words */
      type(rand() % 40 == 0 ? '\n'
           : i % 900 < 150  ? 'x'
                            : words[rand() % (sizeof(words) - 1)]);
    } else if (action < 70) {
      remove_character(true);
    } else if (action < 76) {
      remove_character(false);
    } else if (action < 81) {
      if (text_cursor > 0) {
        text_cursor--;
      }
      press(P08_KEY_LEFT);
    } else if (action < 86) {
      if (text_cursor < text_length) {
        text_cursor++;
      }
      press(P08_KEY_RIGHT);
    } else if (action < 97) {
      /* The C080 decides where the cursor goes, only the line is checked */
      static const uint8_t keys[] = {
          P08_KEY_UP,  P08_KEY_UP,      P08_KEY_DOWN,     P08_KEY_HOME,
          P08_KEY_END, P08_KEY_PAGE_UP, P08_KEY_PAGE_DOWN};
      press(keys[rand() % sizeof(keys)]);
      text_cursor = word(at.cursor);
      CHECK(text_cursor <= text_length);
    } else {
      click(8 + rand() % 300, 28 + rand() % 160);
      P08_set_mouse(&p08, 319, 199, 0);
      settle();
      text_cursor = word(at.cursor);
      CHECK(text_cursor <= text_length);
    }
    CHECK(same_text());
    CHECK(right_lines());
    if (i % 100 == 99) {
      CHECK(right_screen());
    }
    if (failures) {
      printf("After step %d\n", i);
    }
  }
}

static void test_moving(P08_Model model) {
  turn_on(model);
  open_program(2);
  text_length = text_cursor = 0;
  for (int i = 0; i < 45; i++) { /* Lines of 0 - 8 characters */
    for (int j = 0; j < i % 9; j++) {
      type('a' + j);
    }
    type('\n');
  }
  CHECK(same_text() && right_lines());
  press(P08_KEY_UP); /* Line 44 has 8 characters */
  CHECK(word(at.cursor) == text_length - 9);
  press(P08_KEY_END);
  CHECK(word(at.cursor) == text_length - 1);
  press(P08_KEY_UP); /* 7, then up and down keep the column */
  CHECK(word(at.cursor) == text_length - 1 - 9);
  press(P08_KEY_UP);
  press(P08_KEY_DOWN);
  press(P08_KEY_DOWN);
  CHECK(word(at.cursor) == text_length - 1);
  press(P08_KEY_HOME);
  CHECK(word(at.cursor) == text_length - 9);
  for (int i = 0; i < 60; i++) {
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
  CHECK(word(at.cursor) == 0);
  text_cursor = 0;
  CHECK(same_text() && right_lines());
  click(8 + 3 * 8, 24 + 3 + 9 * 5 + 4); /* Column 3 of line 5: 0+1+2+3+4+5 */
  settle();
  CHECK(word(at.cursor) == 15 + 3 - 0);
}

static FS08 disk(void) {
  FS08 fs;
  FS08_open(&fs, p08.floppy_data[0], P08_DISK_SIZE);
  return fs;
}

static bool on_disk(const char *path) {
  static uint8_t data[P08_DISK_SIZE];
  FS08 fs = disk();
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.type != FS08_TEXT ||
      file.size != (uint32_t)text_length) {
    return false;
  }
  FS08_read(&fs, &file, data);
  return memcmp(data, text, text_length) == 0;
}

static bool exists(const char *path) {
  FS08 fs = disk();
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK;
}

static void report(const char *problem) { printf("  %s\n", problem); }

static void make_text(int length) {
  text_length = length;
  text_cursor = 0;
  for (int i = 0; i < length; i++) {
    int number = (i * 7 + i / 11) % 31;
    text[i] = number < 26 ? 'a' + number : number < 30 ? ' ' : '\n';
  }
}

static void quit_editor(void) { menu(0, 4); }

/* A pointer that does not move has no effect on a menu opened with F10 */
static void test_resting_pointer(P08_Model model) {
  turn_on(model);
  open_program(2);
  settle();
  for (int row = 14; row < 80; row += 10) {
    P08_set_mouse(&p08, 20, row, 0);
    settle();
    menu(0, 1); /* Open... */
    CHECK(asking());
    press(P08_KEY_ESCAPE);
    CHECK(!asking() && windows() == 1);
  }
}

static void test_files(P08_Model model) {
  static uint8_t original[P08_DISK_SIZE];
  memcpy(original, image, sizeof(original));

  /* Every size can be opened, changed, and saved */
  static const int sizes[] = {0, 1, 511, 512, 513, 5000, 0x29FF};
  for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
    FS08 fs;
    FS08_open(&fs, image, sizeof(image));
    make_text(sizes[i]);
    FS08_write(&fs, "Read me", FS08_TEXT, (uint8_t *)text, text_length);
    turn_on(model);
    open_file(2);
    settle();
    CHECK(windows() == 1 && !asking());
    CHECK(same_text() && right_lines());
    type('!');
    press(P08_KEY_PAGE_DOWN);
    press(P08_KEY_PAGE_DOWN);
    text_cursor = word(at.cursor);
    CHECK(same_text() && right_lines());
    if (text_length < TEXT_MAX) {
      type('?');
    }
    menu(0, 2); /* Save */
    CHECK(!asking() && on_disk("Read me") && !exists("Notepad new file"));
    CHECK(same_text() && right_lines());
    if (text_length == TEXT_MAX) {
      press('x');
      CHECK(asking()); /* Full */
      press(P08_KEY_ESCAPE);
      CHECK(same_text());
    }
    quit_editor(); /* No question, it is saved */
    CHECK(!asking() && windows() == 1);
  }

  /* Too big, and other types */
  FS08 fs;
  static uint8_t big[TEXT_MAX];
  FS08_open(&fs, image, sizeof(image));
  FS08_write(&fs, "Read me", FS08_TEXT, big, sizeof(big));
  FS08_create_folder(&fs, "Empty");
  turn_on(model);
  open_file(2);
  settle();
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(word(at.length) == 0);
  type('x');
  menu(0, 2); /* Save asks for a name, it must not replace the big text */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  fs = disk();
  FS08_Entry big_file;
  CHECK(FS08_find(&fs, "Read me", &big_file) == FS08_OK &&
        big_file.size == sizeof(big));
  press(P08_KEY_BACKSPACE);
  text_length = text_cursor = 0;
  menu(0, 1);
  press(P08_KEY_ENTER); /* The text is not saved, that is not a problem */
  CHECK(!pick("Desk08")); /* A program */
  press(P08_KEY_ESCAPE);
  menu(0, 1);
  CHECK(asking());
  press(P08_KEY_ENTER); /* Still not saved */
  open_name("Read me"); /* The big one */
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(!asking() && word(at.length) == 0);

  /* Save as: a new name, a used name, cancel */
  text_length = text_cursor = 0;
  type('A');
  type('b');
  menu(0, 2); /* It has no name yet */
  CHECK(asking());
  save_name("My text");
  CHECK(!asking() && on_disk("My text"));
  type('c');
  quit_editor();
  CHECK(asking()); /* It would be lost */
  press(P08_KEY_ESCAPE);
  CHECK(!asking() && same_text());
  menu(0, 3);
  save_name("Read me");
  CHECK(asking()); /* Replace? No. */
  press(P08_KEY_ESCAPE);
  fs = disk();
  FS08_Entry file;
  FS08_find(&fs, "Read me", &file);
  CHECK(file.size == TEXT_MAX);
  menu(0, 3);
  save_name("Read me");
  press(P08_KEY_ENTER);
  CHECK(!asking() && on_disk("Read me") && exists("My text"));
  menu(0, 3);
  save_name("a/b");
  CHECK(asking()); /* Not a name */
  press(P08_KEY_ESCAPE);
  menu(0, 3);
  save_name("Empty");
  CHECK(asking() && exists("Empty")); /* The folder is not replaced */
  press(P08_KEY_ESCAPE);
  CHECK(!exists("Notepad new file") && same_text());

  /* New, without saving */
  type('d');
  menu(0, 0);
  CHECK(asking());
  press(P08_KEY_ENTER);
  CHECK(!asking() && word(at.length) == 0);

  /* The disk is full: the old file stays */
  fs = disk();
  static uint8_t filler[P08_DISK_SIZE];
  FS08_write(&fs, "Filler", FS08_DATA, filler, FS08_free_space(&fs));
  menu(0, 1);
  open_name("Read me");
  text_length = 3;
  text_cursor = 0;
  memcpy(text, "Abc", 3);
  CHECK(same_text());
  type('z');
  menu(0, 2);
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(!on_disk("Read me") && exists("Read me") && same_text());
  fs = disk();
  CHECK(FS08_check(&fs, report) == 0);
  memcpy(image, original, sizeof(image));
}

/* How long a key takes in a full window, in frames */
static void test_speed(P08_Model model) {
  turn_on(model);
  open_file(2);
  settle();
  uint64_t start = p08.cycles;
  for (int i = 0; i < 12; i++) {
    P08_press_key(&p08, 'a' + i);
  }
  int length = word(at.length);
  while (word(at.length) < length + 12 && p08.cycles < start + 5000000) {
    P08_run_frame(&p08);
  }
  int each = (p08.cycles - start) / 12000;
  printf("A key takes %d ms\n", each);
  CHECK(each < 100);
}

/*----------------------------------- Sound ----------------------------------*/

static int voices_started; /* Bits, since listen was called */
static int peak;

static void listen(int count) {
  voices_started = 0;
  peak = 0;
  for (int i = 0; i < count; i++) {
    P08_run_frame(&p08);
    voices_started |= A040_read_reg(&p08.a040, A040_PLAYING);
    for (int j = 0; j < p08.sound_count; j++) {
      peak = abs(p08.sound[j]) > peak ? abs(p08.sound[j]) : peak;
    }
  }
}

static int pitch(int voice) { /* As it was set, in Hz */
  const uint8_t *regs = p08.a040.voices[voice].regs;
  return (regs[A040_PITCH_H] << 8 | regs[A040_PITCH_L]) / 8;
}

static void test_sound(P08_Model model) {
  turn_on(model);
  listen(60);
  CHECK(voices_started == 0); /* The desktop is quiet */
  open_program(2);
  settle();

  /* A question to type into has no sound, a warning has */
  menu(0, 3);
  press(P08_KEY_ENTER);
  CHECK(asking() && pitch(3) == 0);
  write_text("a/b");
  P08_press_key(&p08, P08_KEY_ENTER);
  listen(120);
  CHECK(asking() && voices_started == 1 << 3 && pitch(3) == 660);
  CHECK(peak > 1000);
  CHECK(A040_read_reg(&p08.a040, A040_PLAYING) == 0); /* It has ended */
  press(P08_KEY_ESCAPE);

  /* Everything stops when a program ends */
  A040_write_reg(&p08.a040, 0x10, 10);
  A040_write_reg(&p08.a040, 0x17, 1);
  A040_write_reg(&p08.a040, 0x02, 1);
  quit_editor();
  settle();
  CHECK(A040_read_reg(&p08.a040, A040_PLAYING) == 0);
  CHECK(A040_read_reg(&p08.a040, A040_CTRL) == 0);
}

/*----------------------------------- Snake ----------------------------------*/

static uint8_t *cell(int col, int row) { return ram(0x8200 + row * 32 + col); }

static bool right_snake(void) {
  int body = 0;
  int food = 0;
  for (int row = 0; row < 18; row++) {
    for (int col = 0; col < 30; col++) {
      body += *cell(col, row) == 1;
      food += *cell(col, row) == 2;
    }
  }
  return food == 1 && body == (uint8_t)(*ram(at.head) - *ram(at.tail)) + 1 &&
         body == 3 + *ram(at.score);
}

static void test_snake(P08_Model model) {
  turn_on(model);
  open_program(4);
  CHECK(windows() == 1 && *ram(at.playing) == 0);
  P08_press_key(&p08, P08_KEY_ENTER);
  frames(30);
  CHECK(*ram(at.playing) == 1 && right_snake());

  /* It hits the wall alone */
  listen(300);
  CHECK(*ram(at.playing) == 0);
  CHECK(voices_started == 3 && pitch(0) == 200 && pitch(1) == 400);
  CHECK(p08.a040.voices[1].regs[A040_SLIDE] == 0x100 - 8);
  CHECK(A040_read_reg(&p08.a040, A040_PLAYING) == 0);

  /* A simple player: goes to the food, but not into anything */
  static const int cols[] = {0, 1, 0, -1};
  static const int rows[] = {-1, 0, 1, 0};
  static const uint8_t keys[] = {P08_KEY_UP, P08_KEY_RIGHT, P08_KEY_DOWN,
                                 P08_KEY_LEFT};
  P08_press_key(&p08, P08_KEY_ENTER);
  frames(20);
  int best = 0;
  int wrong = 0;
  int eat_sounds = 0;
  int faster_sounds = 0;
  uint8_t old_head = *ram(at.head);
  int games = 1;
  for (int i = 0; i < 60000; i++) {
    if (!*ram(at.playing)) { /* The food is random, a game can be short */
      if (best >= 15 || games == 4) {
        break;
      }
      games++;
      best = eat_sounds = faster_sounds = 0;
      P08_press_key(&p08, P08_KEY_ENTER);
      frames(30);
      old_head = *ram(at.head);
    }
    P08_run_frame(&p08);
    uint8_t head = *ram(at.head);
    if (head == old_head) {
      continue;
    }
    frames(2); /* The step is complete */
    old_head = head;
    wrong += *ram(at.playing) && !right_snake();
    int col = *ram(0x8000 + head);
    int row = *ram(0x8100 + head);
    int food_col = 0;
    int food_row = 0;
    for (int j = 0; j < 18 * 30; j++) {
      if (*cell(j % 30, j / 30) == 2) {
        food_col = j % 30;
        food_row = j / 30;
      }
    }
    int choice = -1;
    int distance = 1000;
    for (int j = 0; j < 4; j++) {
      int new_col = col + cols[j];
      int new_row = row + rows[j];
      if ((*ram(at.snake_direction) ^ j) == 2 || new_col < 0 ||
          new_col >= 30 || new_row < 0 || new_row >= 18 ||
          *cell(new_col, new_row) == 1) {
        continue;
      }
      int d = abs(new_col - food_col) + abs(new_row - food_row);
      if (d < distance) {
        distance = d;
        choice = j;
      }
    }
    if (choice >= 0 && choice != *ram(at.snake_direction)) {
      P08_press_key(&p08, keys[choice]);
    }
    if (*ram(at.score) != best) {
      best = *ram(at.score);
      eat_sounds += pitch(0) == 500;
      faster_sounds += best % 6 == 0 && pitch(1) == 250;
    }
  }
  printf("The snake has eaten %d apples\n", best);
  CHECK(wrong == 0);
  CHECK(best >= 15);
  CHECK(eat_sounds == best);
  CHECK(faster_sounds >= 2);

  /* Pause, a new game from the menu, quit */
  P08_press_key(&p08, P08_KEY_ENTER);
  frames(30);
  P08_press_key(&p08, ' ');
  frames(40);
  CHECK(asking());
  uint8_t head = *ram(at.head);
  frames(100);
  CHECK(*ram(at.head) == head);
  P08_press_key(&p08, P08_KEY_ENTER);
  frames(40);
  CHECK(!asking() && *ram(at.head) != head);
  P08_press_key(&p08, P08_KEY_ESCAPE);
  frames(20);
  CHECK(*ram(at.playing) == 0);
  P08_press_key(&p08, P08_KEY_ESCAPE);
  settle();
  CHECK(windows() == 0); /* The desktop */
}

/*---------------------------------- Settings --------------------------------*/

static void test_settings(P08_Model model) {
  turn_on(model);
  open_program(3);
  settle();
  uint8_t *vram_byte = vram() + (model == P08_MODEL_2 ? 80 : 40) * 190;
  uint8_t before = *vram_byte;
  uint8_t palette = p08.g160.pal4a;
  press(P08_KEY_ENTER);
  press(P08_KEY_ENTER);
  if (model == P08_MODEL_2) {
    CHECK(palette == 1 && p08.g160.pal4a == 3);
  } else {
    CHECK(*vram_byte != before);
  }
  press(P08_KEY_ESCAPE); /* Everything is the same as before */
  settle();
  CHECK(*vram_byte == before && p08.g160.pal4a == palette);
  CHECK(p08.setup[16] == 0);
  CHECK(*ram(0xFCC9) == 30);

  /* Saved, also after it was turned off */
  turn_on(model);
  open_program(3);
  settle();
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER); /* Save */
  settle();
  CHECK(p08.setup[16] == 0xD8);
  uint8_t after = *vram_byte;
  uint8_t speed = *ram(0xFCC9);
  CHECK(speed == 18);
  P08_power_cycle(&p08);
  frames(400);
  settle();
  CHECK(*vram_byte == after && *ram(0xFCC9) == speed);
  CHECK(model == P08_MODEL_1 ? after != before : p08.g160.pal4a == 2);

  /* Without sound, it is kept too */
  turn_on(model);
  open_program(3);
  settle();
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  P08_press_key(&p08, P08_KEY_ENTER);
  listen(30);
  CHECK(voices_started == 1 && peak == 0);
  int last_peak = 0;
  for (int i = 0; i < 3; i++) { /* Low, medium, high */
    P08_press_key(&p08, P08_KEY_ENTER);
    listen(30);
    CHECK(voices_started == 1 && peak > last_peak);
    last_peak = peak;
  }
  press(P08_KEY_ENTER);
  press(P08_KEY_ESCAPE); /* Cancel: it is on again */
  settle();
  CHECK(A040_read_reg(&p08.a040, A040_VOLUME) == 15 && p08.setup[16] == 0);
  turn_on(model);
  open_program(3);
  settle();
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  settle();
  CHECK(p08.setup[16] == 0xD8 && p08.setup[21] == 1);
  P08_power_cycle(&p08);
  frames(400);
  settle();
  settle();
  CHECK(A040_read_reg(&p08.a040, A040_VOLUME) == 0);

  /* The settings from before there was sound are still valid */
  static const uint8_t old[] = {0xD8, 2, 1, 18, (0x55 + 0xD8 + 2 + 1 + 18) & 0xFF,
                                0};
  memcpy(p08.setup + 16, old, sizeof(old));
  P08_power_cycle(&p08);
  frames(400);
  settle();
  settle();
  CHECK(A040_read_reg(&p08.a040, A040_VOLUME) == 15);
  CHECK(*ram(0xFCC9) == 18);

  /* A damaged setting is not used */
  p08.setup[17]++;
  P08_power_cycle(&p08);
  frames(400);
  settle();
  CHECK(*vram_byte == before && *ram(0xFCC9) == 30);
  CHECK(model == P08_MODEL_1 || p08.g160.pal4a == 1);
}

int main(int argc, char *argv[]) {
  if (argc < 4) {
    printf("Usage: %s BUILD_FOLDER MODEL PART [SEED]\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  int part = atoi(argv[3]);
  srand(argc > 4 ? atoi(argv[4]) : 8);
  load("desk08_desktop.img", image, sizeof(image));
  at.wait_event = find("desk08_kernel.lst", "wait_event");
  at.wait_end = find("desk08_kernel.lst", "window_hit");
  at.pointer_busy = find("desk08_kernel.lst", "pointer_busy");
  at.modal = 0xF7F3; /* See desk08.asm */
  at.window_count = find("desk08_kernel.lst", "window_count");
  at.pick_entries = find("notepad.lst", "pick_memory");
  at.pick_count = find("notepad.lst", "pick_count");
  at.pick_selected = find("notepad.lst", "pick_selected");
  at.length = find("notepad.lst", "length");
  at.cursor = find("notepad.lst", "cursor");
  at.gap = find("notepad.lst", "gap");
  at.starts = find("notepad.lst", "starts");
  at.shown = find("notepad.lst", "shown");
  at.playing = find("snake.lst", "playing");
  at.score = find("snake.lst", "score");
  at.head = find("snake.lst", "head");
  at.tail = find("snake.lst", "tail");
  at.snake_direction = find("snake.lst", "direction");

  if (part == 1) {
    test_typing(model, 2500);
    test_speed(model);
  } else if (part == 2) {
    test_files(model);
    test_moving(model);
    test_resting_pointer(model);
  } else {
    test_sound(model);
    test_snake(model);
    test_settings(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
