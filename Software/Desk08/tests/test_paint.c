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
| FILE        | test_paint.c                                                   |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Paint: every tool is compared with the same in C                |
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
  uint16_t tool, ink, queue_full;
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

static bool asking(void) { return *ram(at.modal) == 1; }
static int windows(void) { return *ram(at.window_count); }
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

/*---------------------------------- Picture ---------------------------------*/

#define WIDTH 256
#define HEIGHT 160
#define SCREEN_X 48
#define SCREEN_Y 28
#define FILE_BYTES (WIDTH / 8 * HEIGHT + 2)
#define CANVAS 0x7000

enum { PENCIL, BRUSH, ERASER, LINE, FRAME, FILLED, CIRCLE, FILL };

static bool picture[HEIGHT][WIDTH]; /* What it should be */
static int ink;

static bool ink_pixel(int x, int y, int number) {
  static const uint8_t patterns[6][4] = {
      {0xFF, 0xFF, 0xFF, 0xFF}, {0xDD, 0x77, 0xDD, 0x77},
      {0xAA, 0x55, 0xAA, 0x55}, {0x88, 0x22, 0x88, 0x22},
      {0x88, 0x44, 0x22, 0x11}, {0, 0, 0, 0}};
  return patterns[number][y & 3] >> (7 - (x & 7)) & 1;
}

static void set(int x, int y, int number) {
  if (x >= 0 && x < WIDTH && y >= 0 && y < HEIGHT) {
    picture[y][x] = ink_pixel(x, y, number);
  }
}

static void set_brush(int x, int y, int number) {
  int left = x ? x - 1 : 0;
  for (int i = 0; i < 16; i++) {
    set(left + i % 4, y - 1 + i / 4, number);
  }
}

static void draw_line(int x0, int y0, int x1, int y1, int tool) {
  int dx = abs(x1 - x0);
  int dy = abs(y1 - y0);
  int step_x = x0 < x1 ? 1 : -1;
  int step_y = y0 < y1 ? 1 : -1;
  int major = dx > dy ? dx : dy;
  int minor = dx > dy ? dy : dx;
  int error = major / 2;
  for (int i = 0; i <= major; i++) {
    if (tool == BRUSH || tool == ERASER) {
      set_brush(x0, y0, tool == ERASER ? 5 : ink);
    } else {
      set(x0, y0, ink);
    }
    error += minor;
    bool both = error >= major;
    error -= both ? major : 0;
    x0 += both || dx > dy ? step_x : 0;
    y0 += both || dx <= dy ? step_y : 0;
  }
}

static void draw_circle(int x, int y, int radius) {
  int a = radius;
  int error = radius / 16;
  for (int b = 0; b <= a; b++) {
    for (int i = 0; i < 8; i++) {
      int p = i & 1 ? a : b;
      int q = i & 1 ? b : a;
      set(x + (i & 2 ? p : -p), y + (i & 4 ? q : -q), ink);
    }
    error += b + 1;
    if (error >= a) {
      error -= a;
      a--;
    }
  }
}

static void draw_fill(int x, int y) {
  static int stack[WIDTH * HEIGHT * 4 + 4];
  static bool done[HEIGHT][WIDTH];
  bool colour = picture[y][x];
  int count = 0;
  memset(done, 0, sizeof(done));
  stack[count++] = y * WIDTH + x;
  while (count) {
    int place = stack[--count];
    x = place % WIDTH;
    y = place / WIDTH;
    if (done[y][x] || picture[y][x] != colour) {
      continue;
    }
    done[y][x] = true;
    if (x > 0) stack[count++] = place - 1;
    if (x < WIDTH - 1) stack[count++] = place + 1;
    if (y > 0) stack[count++] = place - WIDTH;
    if (y < HEIGHT - 1) stack[count++] = place + WIDTH;
  }
  for (int i = 0; i < WIDTH * HEIGHT; i++) {
    if (done[i / WIDTH][i % WIDTH]) {
      set(i % WIDTH, i / WIDTH, ink);
    }
  }
}

static void draw(int tool, int x0, int y0, int x1, int y1) {
  if (tool <= LINE) {
    draw_line(x0, y0, x1, y1, tool);
  } else if (tool == FRAME) {
    draw_line(x0, y0, x1, y0, tool);
    draw_line(x0, y1, x1, y1, tool);
    draw_line(x0, y0, x0, y1, tool);
    draw_line(x1, y0, x1, y1, tool);
  } else if (tool == FILLED) {
    for (int y = y0 < y1 ? y0 : y1; y <= (y0 < y1 ? y1 : y0); y++) {
      for (int x = x0 < x1 ? x0 : x1; x <= (x0 < x1 ? x1 : x0); x++) {
        set(x, y, ink);
      }
    }
  } else if (tool == CIRCLE) {
    int dx = abs(x1 - x0);
    int dy = abs(y1 - y0);
    draw_circle(x0, y0, dx > dy ? dx : dy);
  } else {
    draw_fill(x0, y0);
  }
}

static void pack(uint8_t *bytes) {
  memset(bytes, 0, WIDTH / 8 * HEIGHT);
  for (int i = 0; i < WIDTH * HEIGHT; i++) {
    bytes[i / 8] |= picture[i / WIDTH][i % WIDTH] << (7 - i % 8);
  }
}

/* In the memory, and on the screen */
static bool right_picture(void) {
  uint8_t bytes[WIDTH / 8 * HEIGHT];
  int wrong = 0;
  int wrong_screen = 0;
  pack(bytes);
  for (int i = 0; i < WIDTH * HEIGHT; i++) {
    int x = i % WIDTH;
    int y = i / WIDTH;
    int row = SCREEN_Y + y;
    int column = SCREEN_X + x;
    int pixel;
    if (p08.model == P08_MODEL_1) {
      pixel = p08.g020.vram[row * 40 + column / 8] >> (7 - column % 8) & 1;
    } else {
      pixel = p08.g160.vram[row * 80 + column / 4] >> (6 - column % 4 * 2) & 3;
      pixel = pixel == 3 ? 1 : pixel == 0 ? 0 : 2;
    }
    wrong_screen += pixel != !picture[y][x];
    wrong += (*ram(CANVAS + i / 8) >> (7 - i % 8) & 1) != picture[y][x];
  }
  if (wrong || wrong_screen) {
    printf("  %d pixels are wrong, %d on the screen\n", wrong, wrong_screen);
  }
  return !wrong && !wrong_screen;
}

/*----------------------------------- Mouse ----------------------------------*/

static void mouse(int x, int y, bool down) {
  P08_set_mouse(&p08, x, y, down);
  frames(2);
}

static void click(int x, int y) {
  mouse(x, y, false);
  mouse(x, y, true);
  mouse(x, y, false);
  settle();
}

static void use_tool(int tool) {
  if (rand() % 2) {
    press('1' + tool);
  } else {
    click(8 + tool % 2 * 16 + rand() % 16, 28 + tool / 2 * 18 + rand() % 16);
  }
  CHECK(*ram(at.tool) == tool);
}

static void use_ink(int number) {
  click(8 + number % 2 * 16 + rand() % 16,
        24 + 84 + number / 2 * 18 + rand() % 16);
  ink = number;
  CHECK(*ram(at.ink) == number);
}

/* With other positions between the two ends for the shapes */
static void drag(int tool, int x0, int y0, int x1, int y1) {
  mouse(SCREEN_X + x0, SCREEN_Y + y0, false);
  mouse(SCREEN_X + x0, SCREEN_Y + y0, true);
  if (tool >= LINE && tool != FILL) {
    for (int i = rand() % 3; i > 0; i--) {
      mouse(rand() % 320, rand() % 200, true);
      frames(rand() % 40);
    }
  }
  if (tool != FILL) {
    mouse(SCREEN_X + x1, SCREEN_Y + y1, true);
  }
  frames(60);
  mouse(SCREEN_X + (tool == FILL ? x0 : x1),
        SCREEN_Y + (tool == FILL ? y0 : y1), false);
  settle();
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
}

static void start_paint(P08_Model model) {
  turn_on(model);
  open_program(6);
  settle();
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
  memset(picture, 0, sizeof(picture));
  ink = 0;
}

/*----------------------------------- Tools ----------------------------------*/

static void test_tools(P08_Model model, int steps) {
  static bool old[HEIGHT][WIDTH];
  static bool new[HEIGHT][WIDTH];
  start_paint(model);
  CHECK(windows() == 1 && !asking() && right_picture());
  for (int i = 0; i < steps && !failures; i++) {
    int tool = i < 16 ? i % 8 : rand() % 8;
    int x0 = rand() % WIDTH;
    int y0 = rand() % HEIGHT;
    int x1 = rand() % WIDTH;
    int y1 = rand() % HEIGHT;
    if (i % 5 == 0) { /* The edges */
      x0 = rand() % 2 ? 0 : WIDTH - 1;
      y1 = rand() % 2 ? 0 : HEIGHT - 1;
    } else if (i % 5 == 1) { /* Small ones */
      x1 = x0 + rand() % 4 < WIDTH ? x0 + rand() % 2 : x0;
      y1 = y0;
    }
    use_tool(tool);
    if (rand() % 2) {
      use_ink(rand() % 6);
    }
    memcpy(old, picture, sizeof(old));
    draw(tool, x0, y0, x1, y1);
    drag(tool, x0, y0, x1, y1);
    CHECK(right_picture());
    if (rand() % 3 == 0) { /* Undo, then again */
      memcpy(new, picture, sizeof(new));
      menu(1, 0);
      memcpy(picture, old, sizeof(old));
      CHECK(right_picture());
      press('u');
      memcpy(picture, new, sizeof(new));
      CHECK(right_picture());
      if (rand() % 2) {
        press(P08_KEY_BACKSPACE);
        memcpy(picture, old, sizeof(old));
        CHECK(right_picture());
      }
    }
    if (failures) {
      printf("Step %d: tool %d, ink %d, %d %d - %d %d\n", i, tool, ink, x0, y0,
             x1, y1);
    }
  }

  /* The other menu items */
  menu(1, 1);
  for (int i = 0; i < WIDTH * HEIGHT; i++) {
    picture[i / WIDTH][i % WIDTH] ^= 1;
  }
  CHECK(right_picture());
  memcpy(old, picture, sizeof(old));
  menu(1, 2);
  memset(picture, 0, sizeof(picture));
  CHECK(right_picture());
  menu(1, 0);
  memcpy(picture, old, sizeof(old));
  CHECK(right_picture());

  /* The whole window is drawn again after a question */
  menu(0, 0);
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(!asking() && right_picture());

  /* A fast stroke outside the picture stops at the edge */
  use_ink(0);
  use_tool(PENCIL);
  mouse(100, 100, false);
  mouse(100, 100, true);
  mouse(0, 100, true);
  frames(30);
  mouse(0, 100, false);
  settle();
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
  draw_line(100 - SCREEN_X, 100 - SCREEN_Y, 0, 100 - SCREEN_Y, PENCIL);
  CHECK(right_picture());
}

/* Difficult pictures for the fill, they are put into the memory */
static void test_fill(P08_Model model) {
  int queue_was_full = 0;
  start_paint(model);
  for (int kind = 0; kind < 6 && !failures; kind++) {
    for (int i = 0; i < WIDTH * HEIGHT; i++) {
      int x = i % WIDTH;
      int y = i / WIDTH;
      picture[y][x] =
          kind == 0   ? 0
          : kind == 1 ? y % 2 && x != (y & 2 ? 0 : WIDTH - 1) /* Snake */
          : kind == 2 ? x % 2 && y != (x & 2 ? 0 : HEIGHT - 1)
          : kind == 3 ? x % 2 && y % 2 /* Grid */
          : kind == 4 ? rand() % 100 < 30
                      : x % 2 && y > 0; /* Comb */
    }
    picture[0][0] = 0;
    uint8_t bytes[WIDTH / 8 * HEIGHT];
    pack(bytes);
    memcpy(ram(CANVAS), bytes, sizeof(bytes));
    menu(1, 1); /* Invert twice: the undo picture is right too */
    menu(1, 1);
    CHECK(right_picture());
    use_tool(FILL);
    use_ink(kind == 0 ? 2 : kind % 5);
    draw(FILL, 0, 0, 0, 0);
    mouse(SCREEN_X, SCREEN_Y, false);
    mouse(SCREEN_X, SCREEN_Y, true);
    uint64_t start = p08.cycles;
    int last_full = 0;
    mouse(SCREEN_X, SCREEN_Y, false);
    P08_set_mouse(&p08, 319, 199, 0);
    int waiting = 0;
    while (waiting < 8 && p08.cycles < start + 60000000) {
      P08_run_frame(&p08);
      waiting = p08.cpu.reg_prg >= at.wait_event &&
                        p08.cpu.reg_prg < at.wait_end
                    ? waiting + 1
                    : 0;
      last_full |= *ram(at.queue_full);
    }
    queue_was_full += last_full;
    printf("Fill %d takes %d ms\n", kind,
           (int)((p08.cycles - start) / 1000) - 133);
    CHECK(right_picture());
    press('u');
    press('u');
    CHECK(right_picture());
  }
  printf("The queue was full in %d of them\n", queue_was_full);
}

/*----------------------------------- Files ----------------------------------*/

static bool on_disk(const char *path) {
  static uint8_t data[P08_DISK_SIZE];
  uint8_t bytes[WIDTH / 8 * HEIGHT];
  FS08 fs;
  FS08_Entry file;
  FS08_open(&fs, p08.floppy_data[0], P08_DISK_SIZE);
  if (FS08_find(&fs, path, &file) != FS08_OK || file.type != FS08_PICTURE ||
      file.size != FILE_BYTES) {
    return false;
  }
  FS08_read(&fs, &file, data);
  pack(bytes);
  return data[0] == WIDTH / 8 && data[1] == HEIGHT &&
         memcmp(data + 2, bytes, sizeof(bytes)) == 0;
}

static void report(const char *problem) { printf("  %s\n", problem); }

static void test_files(P08_Model model) {
  FS08 fs;
  start_paint(model);
  use_tool(CIRCLE);
  draw(CIRCLE, 100, 80, 160, 90);
  drag(CIRCLE, 100, 80, 160, 90);
  menu(0, 2); /* It has no name yet */
  CHECK(asking());
  save_name("My circle");
  CHECK(!asking() && on_disk("My circle") && right_picture());
  menu(0, 0); /* New, it is saved */
  CHECK(!asking());
  bool old[HEIGHT][WIDTH];
  memcpy(old, picture, sizeof(old));
  memset(picture, 0, sizeof(picture));
  CHECK(right_picture());
  press('u'); /* Nothing to undo */
  CHECK(right_picture());
  menu(0, 1);
  open_name("My circle");
  memcpy(picture, old, sizeof(old));
  CHECK(!asking() && right_picture());
  press('u');
  CHECK(right_picture());

  /* A double click on the desktop */
  menu(0, 4);
  CHECK(windows() == 0);
  FS08_open(&fs, p08.floppy_data[0], P08_DISK_SIZE);
  CHECK(FS08_check(&fs, report) == 0);
  static uint8_t data[FILE_BYTES + 1];
  data[0] = WIDTH / 8;
  data[1] = HEIGHT;
  pack(data + 2);
  static uint8_t original[P08_DISK_SIZE];
  memcpy(original, image, sizeof(image));
  for (int kind = 0; kind < 3; kind++) { /* Good, wrong size, wrong header */
    memcpy(image, original, sizeof(image));
    FS08_open(&fs, image, sizeof(image));
    FS08_delete(&fs, "Read me");
    data[1] = kind == 2 ? 100 : HEIGHT;
    FS08_write(&fs, "Drawing", FS08_PICTURE, data, FILE_BYTES + (kind == 1));
    turn_on(model);
    open_file(2);
    settle();
    P08_set_mouse(&p08, 319, 199, 0);
    settle();
    CHECK(asking() == (kind != 0));
    if (kind == 0) {
      CHECK(right_picture());
      ink = 0;
      draw(LINE, 3, 3, 250, 60);
      use_tool(LINE);
      drag(LINE, 3, 3, 250, 60);
      menu(0, 2);
      CHECK(!asking() && on_disk("Drawing"));
      memcpy(old, picture, sizeof(old));
    } else { /* An empty one, and Save must not replace the file */
      press(P08_KEY_ESCAPE);
      memcpy(old, picture, sizeof(old));
      memset(picture, 0, sizeof(picture));
      CHECK(right_picture());
      menu(0, 2);
      CHECK(asking());
      press(P08_KEY_ESCAPE);
    }
    memcpy(picture, old, sizeof(old));
  }
  memcpy(image, original, sizeof(image));
}

/* How long the slowest things take */
static void test_speed(P08_Model model) {
  start_paint(model);
  uint64_t start = p08.cycles;
  menu(1, 1);
  printf("Invert takes %d ms\n", (int)((p08.cycles - start) / 1000) - 480);
  use_tool(LINE);
  mouse(SCREEN_X, SCREEN_Y, false);
  mouse(SCREEN_X, SCREEN_Y, true);
  P08_set_mouse(&p08, SCREEN_X + 255, SCREEN_Y + 159, 1);
  int updates = 0;
  uint8_t before = 0;
  start = p08.cycles;
  for (int i = 0; i < 120; i++) { /* Always moves */
    P08_set_mouse(&p08, SCREEN_X + 255 - i % 2, SCREEN_Y + 159, 1);
    P08_run_frame(&p08);
    uint8_t busy = *ram(at.pointer_busy);
    updates += before && !busy;
    before = busy;
  }
  printf("The longest line follows the mouse, about %d times in 2 seconds\n",
         updates);
  CHECK(updates >= 4);
  P08_set_mouse(&p08, SCREEN_X, SCREEN_Y, 0);
  settle();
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
  at.pick_entries = 0x9E00;
  at.pick_count = find("paint.lst", "pick_count");
  at.pick_selected = find("paint.lst", "pick_selected");
  at.tool = find("paint.lst", "tool");
  at.ink = find("paint.lst", "ink");
  at.queue_full = find("paint.lst", "queue_full");

  if (part == 1) {
    test_tools(model, 150);
  } else {
    test_fill(model);
    test_files(model);
    test_speed(model);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
