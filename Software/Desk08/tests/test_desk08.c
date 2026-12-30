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
| FILE        | test_desk08.c                                                  |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Desk08 - test program                                          |
+-------------+---------------------------------------------------------------*/

#include "addresses.h"
#include "p08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Addresses in the programs */
static struct {
  uint16_t event, answer, count, window_test, window_about, controls;
  uint16_t window_more, more, more_list, more_scroll, more_field, field_text;
  uint16_t menu_texts, window_list, window_count, pointer_busy, kernel_end;
} at;

static P08 p08;
static P08 other;
static uint8_t image[P08_DISK_SIZE];
static const char *folder;
static int mouse_x;
static int mouse_y;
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

static bool load(const char *name, uint8_t *data, size_t max, size_t *size) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s", folder, name);
  FILE *file = fopen(path, "rb");
  if (!file) {
    printf("Cannot open %s\n", path);
    return false;
  }
  *size = fread(data, 1, max, file);
  fclose(file);
  return true;
}

static uint8_t *ram(uint16_t addr) {
  return addr < 0xE000 ? &p08.main_ram[addr - 0x2000]
                       : &p08.auto_ram[addr - 0xE000];
}

/* The top window is a dialog: FLAG_MODAL, see desk08.A08 */
static bool modal(void) {
  int count = *ram(at.window_count);
  if (count == 0) {
    return false;
  }
  const uint8_t *top = ram(at.window_list + (count - 1) * 2);
  return ram(top[0] << 8 | top[1])[4] & 2;
}

static void frames(int count) {
  for (int i = 0; i < count; i++) {
    P08_run_frame(&p08);
  }
}

static uint8_t *vram(P08 *machine) {
  return machine->model == P08_MODEL_2 ? machine->g160.vram
                                       : machine->g020.vram;
}

static size_t vram_size(void) {
  return p08.model == P08_MODEL_2 ? 16000 : 8000;
}

/* A pixel as 0 (black) - 3 (white) */
static int pixel(int x, int y) {
  if (p08.model == P08_MODEL_2) {
    return vram(&p08)[y * 80 + x / 4] >> (6 - x % 4 * 2) & 3;
  }
  return vram(&p08)[y * 40 + x / 8] >> (7 - x % 8) & 1 ? 3 : 0;
}

static void move(int x, int y) {
  mouse_x = x;
  mouse_y = y;
  P08_set_mouse(&p08, x, y, p08.mouse_buttons);
  frames(4);
}

static void button(bool down) {
  P08_set_mouse(&p08, mouse_x, mouse_y, down ? P08_BUTTON_LEFT : 0);
  frames(6);
}

static void click(int x, int y) {
  move(x, y);
  button(true);
  button(false);
  frames(40);
}

static void press(uint8_t key) {
  P08_press_key(&p08, key);
  frames(40);
}

static void turn_on(P08_Model model) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size;
  P08_init(&p08, model);
  load("Release/AUTO.R08", rom, sizeof(rom), &size);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  /* Desk08 is always on the hard drive, so this has its speed */
  p08.drives[0].sector_cycles = P08_HARD_SECTOR_CYCLES;
  P08_set_mouse(&p08, 300, 190, 0);
  mouse_x = 300;
  mouse_y = 190;
  frames(500);
}

/* The screen, with the pointer out of the way */
static const uint8_t *screen(int number) {
  static uint8_t screens[2][16000];
  int x = mouse_x;
  int y = mouse_y;
  move(319, 199);
  memcpy(screens[number], vram(&p08), sizeof(screens[0]));
  move(x, y);
  return screens[number];
}

static bool same_screen(const uint8_t *a, const uint8_t *b) {
  return memcmp(a, b, vram_size()) == 0;
}

static bool event(int type, int y, int z) {
  const uint8_t *last = ram(at.event);
  bool ok = last[0] == type && (y < 0 || last[1] == y) &&
            (z < 0 || last[2] == z);
  memset(ram(at.event), 0, 3);
  return ok;
}

static bool ready(void) { /* The system is waiting, nothing is left behind */
  return *ram(at.pointer_busy) == 0 && !modal() &&
         p08.cpu.regs[C080_S] == 0xFF && p08.cpu.regs[C080_T] > 0xE0;
}

static int window_count(void) { return *ram(at.window_count); }

static uint16_t top_window(void) {
  const uint8_t *top = ram(at.window_list) + (window_count() - 1) * 2;
  return top[0] << 8 | top[1];
}

static void test_start(P08_Model model) {
  turn_on(model);
  CHECK(ready());
  CHECK(window_count() == 2);
  CHECK(top_window() == at.window_test);
  CHECK(at.kernel_end <= 0x4A00); /* The modules need the memory after it */
  CHECK(pixel(0, 0) == 3 && pixel(319, 0) == 3 && pixel(0, 11) == 0);

  /* The pointer: black corner, white inside, black at the end of the arrow */
  move(100, 180);
  CHECK(pixel(100, 180) == 0 && pixel(101, 182) == 3 && pixel(107, 187) == 0);
}

/* The pointer has to look the same everywhere, and must not leave anything
   behind */
static void test_pointer(P08_Model model) {
  static const uint8_t solid[12] = {0x80, 0xC0, 0xE0, 0xF0, 0xF8, 0xFC,
                                    0xFE, 0xFF, 0xFC, 0xFE, 0x1E, 0x0C};
  static const uint8_t white[12] = {0x00, 0x00, 0x40, 0x60, 0x70, 0x78,
                                    0x7C, 0x70, 0x58, 0x0C, 0x0C, 0x00};
  /* Rows that are on 2 banks, and where that is on both models */
  static const int rows[] = {40, 45, 51, 95, 102, 142, 153, 188, 195, 199};
  static const int cols[] = {0, 48, 56, 64, 112, 120, 128, 176, 192, 304, 312};

  turn_on(model);
  static uint8_t before[200][320];
  static uint8_t boot[0x1000];
  move(319, 199);
  for (int y = 0; y < 200; y++) {
    for (int x = 0; x < 320; x++) {
      before[y][x] = pixel(x, y);
    }
  }
  move(0, 0);
  before[199][319] = pixel(319, 199);
  memcpy(boot, ram(0xE000), sizeof(boot));

  int wrong = 0;
  for (int i = 0; i < 2500; i++) {
    int x = rand() % 320;
    int y = rand() % 200;
    if (i < 880) {
      x = cols[i / 80] + i % 8;
      y = rows[i / 8 % 10];
    }
    move(x, y);
    for (int row = 0; row < 200; row++) {
      for (int col = 0; col < 320; col++) {
        int expected = before[row][col];
        if (row >= y && row < y + 12 && col >= x && col < x + 8) {
          if (white[row - y] >> (7 - col + x) & 1) {
            expected = 3;
          } else if (solid[row - y] >> (7 - col + x) & 1) {
            expected = 0;
          }
        }
        wrong += pixel(col, row) != expected;
      }
    }
  }
  CHECK(wrong == 0);
  CHECK(memcmp(boot, ram(0xE000), sizeof(boot)) == 0);
}

/* Programs must be able to run while the mouse is moving */
static void test_pointer_speed(P08_Model model) {
  turn_on(model);
  uint64_t longest = 0;
  for (int i = 0; i < 300; i++) {
    P08_set_mouse(&p08, rand() % 320, rand() % 200, 0);
    P08_run_frame(&p08);
    uint64_t start = p08.cycles;
    C080_step(&p08.cpu);
    while (p08.cpu.irq_active) {
      C080_step(&p08.cpu);
    }
    if (p08.cycles - start > longest) {
      longest = p08.cycles - start;
    }
  }
  CHECK(longest > 1000 && longest < 6000); /* A third of a frame */
}

static void test_menus(P08_Model model) {
  turn_on(model);
  uint8_t before[16000];
  memcpy(before, screen(0), sizeof(before));

  /* Click, click */
  click(30, 5);
  CHECK(!same_screen(before, screen(1)));
  CHECK(pixel(1, 1) == 0); /* The title is inverted */
  click(300, 150);         /* Outside */
  CHECK(ready());
  CHECK(same_screen(before, screen(1)));
  CHECK(event(0, 0, 0));
  click(30, 5);
  click(30, 5); /* The title closes it too */
  CHECK(same_screen(before, screen(1)));

  /* The other menu opens when the mouse goes there, then back */
  click(30, 5);
  move(90, 5);
  frames(20);
  CHECK(pixel(1, 1) == 3);
  move(90, 27);
  button(true);
  button(false);
  frames(60);
  CHECK(event(2, 1, 1));
  CHECK(top_window() == at.window_about);

  /* Held down until it is on the item */
  move(90, 5);
  button(true);
  move(90, 17);
  button(false);
  frames(60);
  CHECK(event(2, 1, 0));
  CHECK(top_window() == at.window_test);
  CHECK(same_screen(before, screen(1)));

  /* The line cannot be chosen */
  click(30, 5);
  click(30, 37);
  CHECK(event(0, 0, 0));
  CHECK(same_screen(before, screen(1)));

  /* Keyboard */
  press(P08_KEY_F1 + 9);
  press(P08_KEY_RIGHT);
  press(P08_KEY_RIGHT);
  press(P08_KEY_LEFT);
  press(P08_KEY_UP);
  press(P08_KEY_UP);
  press(P08_KEY_ENTER);
  CHECK(event(2, 1, 1));
  press(P08_KEY_F1 + 9);
  press(P08_KEY_RIGHT);
  press(P08_KEY_ENTER);
  CHECK(event(2, 1, 0));
  press(P08_KEY_F1 + 9);
  press(P08_KEY_UP);
  press(P08_KEY_UP); /* Over the line */
  press(P08_KEY_ENTER);
  CHECK(event(2, 0, 1));
  press(P08_KEY_F1 + 9);
  press(P08_KEY_ESCAPE);
  CHECK(ready());
  CHECK(same_screen(before, screen(1)));
}

/* Menus of every size: the picture under them has to come back */
static void test_menu_sizes(P08_Model model) {
  turn_on(model);
  uint16_t place = 0x9000; /* The program does not use it */
  uint8_t *texts = ram(at.menu_texts);
  uint8_t before[16000];
  texts[0] = place >> 8;
  texts[1] = place & 0xFF;
  move(319, 199);
  memcpy(before, screen(0), sizeof(before));
  for (int length = 1; length <= 24; length++) {
    for (int items = 1; items <= 17; items++) {
      /* The bytes of a row, and 2 more for each part of 16. Only whole rows
         are counted on a page, so this is a bit less than the real limit. */
      int width = (length + 4) * model;
      int row = width + (width + 15) / 16 * 2;
      int lines = items * 10 + 2;
      if (lines > 255 / row * (model == P08_MODEL_1 ? 4 : 32)) {
        break;
      }
      uint8_t *text = ram(place);
      memcpy(text, "A", 2);
      text += 2;
      for (int i = 0; i < items; i++) {
        memset(text, 'a' + i, length);
        text[length] = 0;
        text += length + 1;
      }
      text[0] = text[1] = 0;
      press(P08_KEY_F1 + 9);
      frames(items * 4);
      press(P08_KEY_UP);
      bool open = pixel(1, 1) == 0;
      press(P08_KEY_ESCAPE);
      frames(items * 2);
      if (!open || memcmp(vram(&p08) + vram_size() * 11 / 200,
                          before + vram_size() * 11 / 200,
                          vram_size() * 180 / 200) != 0) {
        printf("Menu with %d items of %d characters\n", items, length);
        CHECK(false);
        return;
      }
    }
  }
  CHECK(ready());

  /* Too big for model 1, but nothing else can be damaged */
  static uint8_t kernel[0x2B00];
  uint8_t *text = ram(place);
  memcpy(text, "A", 2);
  text += 2;
  for (int i = 0; i < 18; i++) {
    memset(text, 'a', 34);
    text[34] = 0;
    text += 35;
  }
  text[0] = text[1] = 0;
  memcpy(kernel, ram(0x2000), sizeof(kernel));
  press(P08_KEY_F1 + 9);
  frames(100);
  press(P08_KEY_ESCAPE);
  frames(100);
  int changed = 0; /* Only positions that the code writes into itself */
  for (size_t i = 0; i < sizeof(kernel); i++) {
    changed += kernel[i] != *ram(0x2000 + i);
  }
  CHECK(changed < 20);
  CHECK(ready());
}

static void test_controls(P08_Model model) {
  turn_on(model);
  uint8_t before[16000];
  memcpy(before, screen(0), sizeof(before));
  uint8_t *checkbox = ram(at.controls + 6 + 3);

  click(106, 95); /* The first checkbox */
  CHECK(event(3, 1, -1));
  CHECK(*checkbox == 0);
  click(120, 95); /* Its text works too */
  CHECK(*checkbox == 1);
  click(120, 143); /* The first button */
  CHECK(event(3, 3, -1));
  CHECK(ram(at.count)[1] == 1);

  /* Released outside */
  move(120, 143);
  button(true);
  move(120, 110);
  button(false);
  CHECK(event(0, 0, 0));
  CHECK(ram(at.count)[1] == 1);

  /* The number is drawn correctly at the limits */
  ram(at.count)[0] = 0;
  ram(at.count)[1] = 0xFF;
  press(P08_KEY_ENTER); /* The button has the focus */
  CHECK(ram(at.count)[0] == 1 && ram(at.count)[1] == 0);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB); /* The first checkbox */
  press(P08_KEY_ENTER);
  CHECK(event(3, 1, -1));
  CHECK(*checkbox == 0);
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  CHECK(event(3, 1, -1));

  /* Other places */
  click(250, 110);
  CHECK(event(4, 31 - 12, 110 - 72));
  press('a');
  CHECK(event(1, 'a', -1));
  click(20, 180);
  CHECK(event(6, 2, 180));

  /* A question: nothing else can be used until the answer */
  uint8_t with_number[16000];
  memcpy(with_number, screen(0), sizeof(before));
  click(230, 143);
  CHECK(window_count() == 3 && modal());
  click(20, 40);
  click(30, 5);
  CHECK(window_count() == 3);
  press(P08_KEY_ENTER);
  CHECK(window_count() == 2 && *ram(at.answer) == 1);
  click(230, 143);
  press(P08_KEY_ESCAPE);
  CHECK(window_count() == 2 && *ram(at.answer) == 0);
  CHECK(ram(at.window_test)[11] == 4); /* The button still has the focus */
  press(P08_KEY_ENTER);
  CHECK(window_count() == 3);
  press(P08_KEY_ESCAPE);
  CHECK(ready());
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  CHECK(!same_screen(before, with_number));
}

static void drag(int from_x, int from_y, int to_x, int to_y) {
  move(from_x, from_y);
  button(true);
  move((from_x + to_x) / 2, (from_y + to_y) / 2);
  move(to_x, to_y);
  button(false);
  frames(60);
}

static void test_windows(P08_Model model) {
  turn_on(model);
  uint8_t before[16000];
  memcpy(before, screen(0), sizeof(before));
  uint8_t *window = ram(at.window_test);

  drag(200, 65, 170, 40);
  CHECK(window[0] == 8 && window[1] == 35);
  drag(170, 40, 200, 65);
  CHECK(window[0] == 12 && window[1] == 60);
  CHECK(same_screen(before, screen(1)));

  /* It stays on the screen */
  drag(200, 65, 319, 199);
  CHECK(window[0] == 14 && window[1] == 100);
  drag(200, 105, 0, 0);
  CHECK(window[0] == 0 && window[1] == 12);

  /* The other one comes to the top, F6 does the same */
  click(40, 80); /* Hidden under the first: nothing */
  CHECK(top_window() == at.window_test);
  drag(100, 17, 200, 65);
  click(30, 80);
  CHECK(top_window() == at.window_about);
  press(P08_KEY_F1 + 5);
  CHECK(top_window() == at.window_test);

  /* Closing */
  int col = window[0];
  int row = window[1];
  click(col * 8 + 11, row + 6);
  CHECK(event(5, -1, -1));
  CHECK(window_count() == 1 && top_window() == at.window_about);
  CHECK(ready());

  /* The program ends and starts again */
  press(P08_KEY_F1 + 9);
  press(P08_KEY_UP);
  press(P08_KEY_ENTER);
  frames(200);
  CHECK(ready());
  CHECK(same_screen(before, screen(1)));
}

/* Random clicks and keys. After them, the screen must be the same as if
   everything was drawn again. */
static void test_random(P08_Model model, int steps) {
  turn_on(model);
  static const uint8_t keys[] = {
      P08_KEY_F1 + 9, P08_KEY_TAB,   P08_KEY_ENTER, P08_KEY_ESCAPE,
      P08_KEY_F1 + 5, P08_KEY_DOWN,  P08_KEY_UP,    P08_KEY_LEFT,
      P08_KEY_RIGHT,  P08_KEY_ENTER, 'x',           P08_KEY_F1 + 9};
  for (int i = 0; i < steps; i++) {
    int action = rand() % 10;
    if (action < 3) {
      P08_press_key(&p08, keys[rand() % sizeof(keys)]);
    } else if (action < 5) {
      P08_set_mouse(&p08, rand() % 320, rand() % 200, p08.mouse_buttons);
    } else if (action < 6) { /* The title of a window */
      const uint8_t *window =
          ram(rand() % 2 ? at.window_test : at.window_about);
      P08_set_mouse(&p08, window[0] * 8 + 60, window[1] + 5, 1);
    } else if (action < 7) {
      P08_set_mouse(&p08, rand() % 130, rand() % 60, rand() % 2);
    } else {
      P08_set_mouse(&p08, p08.mouse_x, p08.mouse_y, rand() % 2);
    }
    frames(rand() % 30);

    if (i % 25 == 24) {
      P08_set_mouse(&p08, 310, 199, 0);
      frames(60);
      for (int j = 0; j < 3; j++) { /* Close the menus and questions */
        press(P08_KEY_ESCAPE);
      }
      CHECK(ready());
      memcpy(&other, &p08, sizeof(p08));
      press(P08_KEY_F1 + 9);
      press(P08_KEY_DOWN);
      press(P08_KEY_DOWN);
      press(P08_KEY_ENTER);
      frames(60);
      CHECK(ready());
      CHECK(same_screen(vram(&other), vram(&p08)));
      if (failures) {
        printf("After step %d\n", i);
        return;
      }
    }
  }
}

/* Lists, scroll bars, choices, text fields, shortcuts and the size of a window */
static void test_more_controls(P08_Model model) {
  turn_on(model);
  uint8_t before[16000];
  memcpy(before, screen(0), sizeof(before));
  P08_set_mods(&p08, P08_MOD_CONTROL);
  press('M' - 0x40); /* The shortcut of the third item */
  P08_set_mods(&p08, 0);
  CHECK(event(2, 1, 2) && top_window() == at.window_more);
  uint8_t *list = ram(at.more_list);
  uint8_t *scroll = ram(at.more_scroll);
  uint8_t *controls = ram(at.more);
  const char *text = (char *)ram(at.field_text);
  const int x = 32, y = 42; /* The inside of the window */

  /* The field has the keys from the start */
  uint8_t opened[16000];
  memcpy(opened, screen(0), sizeof(opened));
  press('A');
  press(P08_KEY_END);
  for (const char *c = " 12"; *c; c++) {
    press(*c);
  }
  CHECK(strcmp(text, "AWrite here 12") == 0);
  press(P08_KEY_BACKSPACE);
  press(P08_KEY_LEFT);
  press(P08_KEY_LEFT);
  press(P08_KEY_DELETE);
  CHECK(strcmp(text, "AWrite here1") == 0);
  press(P08_KEY_LEFT);
  press('-');
  CHECK(strcmp(text, "AWrite her-e1") == 0);
  press(P08_KEY_HOME);
  press(P08_KEY_BACKSPACE); /* Nothing is before it */
  CHECK(strcmp(text, "AWrite her-e1") == 0);
  press(P08_KEY_END);
  for (int i = 0; i < 20; i++) { /* At most 24 letters */
    press('a' + i);
  }
  CHECK(strcmp(text, "AWrite her-e1abcdefghijk") == 0);
  click(x + 16 + 3 * 6 + 2, y + 10); /* A click moves the cursor */
  press('?');
  CHECK(strlen(text) == 24);
  press(P08_KEY_DELETE);
  press('?');
  CHECK(strcmp(text, "AWr?te her-e1abcdefghijk") == 0);
  CHECK(event(0, 0, 0));
  press(P08_KEY_ENTER);
  CHECK(event(3, 0, 1));
  strcpy((char *)ram(at.field_text), "Write here"); /* The app changes it */
  ram(at.more_field)[1] = 0;

  /* Only one of the choices */
  click(x + 20, y + 52);
  CHECK(event(3, 3, 0));
  CHECK(controls[1 * 6 + 3] == 0 && controls[2 * 6 + 3] == 0 &&
        controls[3 * 6 + 3] == 1);
  press(P08_KEY_TAB); /* The scroll bar */
  press(P08_KEY_UP);
  CHECK(event(3, 4, 0) && scroll[1] == 49);
  press(P08_KEY_PAGE_DOWN);
  CHECK(event(3, 4, 0) && scroll[1] == 59);
  press(P08_KEY_END);
  press(P08_KEY_DOWN);
  CHECK(scroll[1] == 200);
  press(P08_KEY_HOME);
  press(P08_KEY_PAGE_UP);
  CHECK(scroll[1] == 0);

  /* The mouse holds the bar, it stays between its ends */
  move(x + 26 * 8 + 3, y + 4 + 30);
  button(true);
  frames(20);
  CHECK(scroll[1] > 60 && scroll[1] < 120);
  move(x + 26 * 8 + 3, 199);
  frames(40);
  CHECK(scroll[1] == 200);
  move(x + 26 * 8 + 3, 0);
  frames(40);
  CHECK(scroll[1] == 0);
  button(false);
  frames(30);
  move(x + 26 * 8 + 3, y + 4 + 60); /* The arrow, more while it is held */
  button(true);
  frames(60);
  button(false);
  frames(20);
  CHECK(scroll[1] >= 3 && scroll[1] < 30);
  int value = scroll[1];
  frames(60);
  CHECK(scroll[1] == value);

  /* The list */
  click(x + 100, y + 24 + 1 + 25);
  CHECK(event(3, 5, 0) && list[3] == 2 && list[2] == 0);
  frames(60);
  click(x + 100, y + 24 + 1 + 35);
  CHECK(list[3] == 3);
  move(x + 100, y + 24 + 1 + 45);
  for (int i = 0; i < 2; i++) {
    button(true);
    button(false);
  }
  frames(30);
  CHECK(event(3, 5, 1) && list[3] == 4); /* A double click */
  press(P08_KEY_PAGE_DOWN);
  CHECK(list[3] == 11 && list[2] == 4);
  press(P08_KEY_DOWN);
  CHECK(list[3] == 11 && list[2] == 4);
  press(P08_KEY_UP);
  CHECK(list[3] == 10 && list[2] == 4);
  press(P08_KEY_HOME);
  CHECK(list[3] == 0 && list[2] == 0);
  for (int i = 0; i < 8; i++) {
    press(P08_KEY_DOWN);
  }
  CHECK(list[3] == 8 && list[2] == 1);
  press(P08_KEY_ENTER);
  CHECK(event(3, 5, 1));
  move(x + 21 * 8 + 3, y + 24 + 78); /* Its bar does not select anything */
  button(true);
  frames(60);
  button(false);
  CHECK(list[3] == 8 && list[2] == 4);
  press(P08_KEY_HOME);

  /* Everything is drawn right after the changes too */
  scroll[1] = 50;
  click(x + 20, y + 28);
  click(x + 10, y + 10);
  ram(at.more_field)[1] = 0;
  memset(ram(at.event), 0, 3);

  /* Its size: smaller, then the same again */
  int right = x + 30 * 8, bottom = 30 + 140;
  move(right - 4, bottom - 3);
  button(true);
  move(5, 5);
  button(false);
  frames(60);
  uint8_t *window = ram(at.window_more);
  CHECK(event(8, -1, -1) && window[2] == 12 && window[3] == 60);
  move(x + 12 * 8 - 4, 30 + 60 - 3);
  button(true);
  move(right - 4, bottom - 3);
  button(false);
  frames(60);
  CHECK(window[2] == 30 && window[3] == 140);
  CHECK(same_screen(opened, screen(1)));
  move(right - 4, bottom - 3); /* No change, no event */
  memset(ram(at.event), 0, 3);
  button(true);
  button(false);
  frames(30);
  CHECK(event(0, 0, 0));

  click(x + 11, 36);
  CHECK(event(5, -1, -1));
  CHECK(ready() && same_screen(before, screen(1)));
}

int main(int argc, char *argv[]) {
  if (argc < 2 || argc > 3) {
    printf("Usage: %s BUILD_FOLDER [MODEL]\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  size_t size;
  if (!load("Tests/Demo.K08", image, sizeof(image), &size)) {
    return 1;
  }
  at.event = ADDRESS(demo, event);
  at.answer = ADDRESS(demo, answer);
  at.count = ADDRESS(demo, count);
  at.window_test = ADDRESS(demo, window_test);
  at.window_about = ADDRESS(demo, window_about);
  at.controls = ADDRESS(demo, controls);
  at.window_more = ADDRESS(demo, window_more);
  at.more = ADDRESS(demo, more);
  at.more_list = ADDRESS(demo, more_list);
  at.more_scroll = ADDRESS(demo, more_scroll);
  at.more_field = ADDRESS(demo, more_field);
  at.field_text = ADDRESS(demo, field_text);
  at.window_list = ADDRESS(desk08_kernel, window_list);
  at.window_count = ADDRESS(desk08_kernel, window_count);
  at.menu_texts = ADDRESS(desk08_kernel, menu_texts);
  at.pointer_busy = ADDRESS(desk08_kernel, pointer_busy);
  at.kernel_end = ADDRESS(desk08_kernel, kernel_end);

  srand(8);
  for (int model = P08_MODEL_1; model <= P08_MODEL_2; model++) {
    if (argc == 3 && model != atoi(argv[2])) {
      continue;
    }
    test_start(model);
    test_pointer(model);
    test_pointer_speed(model);
    test_menus(model);
    test_menu_sizes(model);
    test_controls(model);
    test_more_controls(model);
    test_windows(model);
    test_random(model, 1500);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
