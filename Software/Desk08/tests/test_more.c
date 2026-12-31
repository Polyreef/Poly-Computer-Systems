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
| FILE        | test_more.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Desk08: Disk tools, Music, Mines, Solitaire                    |
+-------------+---------------------------------------------------------------*/

#include "desk_test.h"

/*--------------------------------- Disk tools -------------------------------*/

static struct {
  uint16_t disk_state, problems, file_count, folder_count, disk_result;
  uint16_t length, place, playing, note, result, title;
  uint16_t mines_state, left, flags, seconds, level;
  uint16_t can_undo, chosen;
} in;

static void count_all(FS08 *fs, const char *path, int *files, int *folders) {
  FS08_Entry folder, entry;
  FS08_find(fs, path, &folder);
  uint32_t position = 0;
  while (FS08_next(fs, &folder, &position, &entry)) {
    if (strcmp(entry.name, "..") == 0) {
      continue;
    }
    if (entry.type == FS08_FOLDER) {
      char name[80];
      snprintf(name, sizeof(name), "%s%s%s", path, *path ? "/" : "", entry.name);
      (*folders)++;
      count_all(fs, name, files, folders);
    } else {
      (*files)++;
    }
  }
}

static bool right_counts(int drive) {
  FS08 fs = disk(drive);
  int files = 0;
  int folders = 1; /* The main one too */
  count_all(&fs, "", &files, &folders);
  if (word(in.file_count) != files || word(in.folder_count) != folders) {
    printf("  %d files, %d folders instead of %d, %d\n", word(in.file_count),
           word(in.folder_count), files, folders);
    return false;
  }
  return true;
}

/* Waits until it is ready, a hard drive takes longer */
static void work(void) {
  for (int i = 0; i < 12000; i += 50) {
    frames(50);
    if (asking() || (*ram(in.disk_state) != 1 && *ram(in.disk_state) != 5)) {
      break;
    }
  }
  settle();
}

static void test_disk_tools(P08_Model model, const uint8_t *drive) {
  static uint8_t before[P08_HARD_SIZE];
  start_desk08(model, drive);
  CHECK(open_app("Disk tools.G08"));
  memcpy(before, p08.drives[2].data, sizeof(before));
  menu(0, 0); /* Check */
  work();
  CHECK(*ram(in.disk_state) == 2 && !asking() && word(in.problems) == 0);
  CHECK(right_counts(2));
  CHECK(memcmp(before, p08.drives[2].data, sizeof(before)) == 0);

  /* No disk, another disk, not formatted */
  press('a');
  CHECK(*ram(in.disk_result) != 0);
  menu(0, 0);
  CHECK(asking());
  press('\n');
  insert(0, "Release/Disks/DOS08.K08");
  menu(0, 3); /* Other disk */
  CHECK(*ram(in.disk_result) == 0);

  /* A mistake: a block that belongs to nothing */
  FS08 fs = disk(0);
  uint8_t *table = p08.drives[0].data + 8 * 512;
  int free_block = 700;
  CHECK(table[free_block * 2] == 0 && table[free_block * 2 + 1] == 0);
  table[free_block * 2] = table[free_block * 2 + 1] = 0xFF;
  menu(0, 0);
  work();
  CHECK(asking() && word(in.problems) == 1);
  press(P08_KEY_ESCAPE); /* Nothing is repaired */
  CHECK(table[free_block * 2] == 0xFF);
  menu(0, 0);
  work();
  CHECK(asking());
  press('\n');
  work();
  CHECK(!asking() && *ram(in.disk_state) == 3 && word(in.problems) == 1);
  CHECK(table[free_block * 2] == 0 && table[free_block * 2 + 1] == 0);
  CHECK(no_damage() && right_counts(0));

  /* The copy is the same, and it can start */
  insert(1, "Release/Disks/Desk08 apps.K08");
  menu(0, 2);
  CHECK(asking());
  press(P08_KEY_ESCAPE);
  CHECK(memcmp(p08.drives[0].data, p08.drives[1].data, P08_DISK_SIZE) != 0);
  menu(0, 2);
  P08_press_key(&p08, '\n');
  work();
  CHECK(*ram(in.disk_state) == 6 && !asking());
  CHECK(memcmp(p08.drives[0].data, p08.drives[1].data, P08_DISK_SIZE) == 0);

  /* Formatting with another title, but never the disk of the system */
  press('b');
  menu(0, 1);
  CHECK(asking());
  for (int i = 0; i < 4; i++) {
    press(P08_KEY_BACKSPACE);
  }
  for (const char *c = "My new disk"; *c; c++) {
    press(*c);
  }
  press('\n');
  CHECK(asking());
  press('\n');
  work();
  fs = disk(1);
  CHECK(strcmp(FS08_label(&fs), "My new disk") == 0 && no_damage());
  CHECK(!exists(1, "DOS") && FS08_free_space(&fs) > 350 * 1024);
  press('c');
  memcpy(before, p08.drives[2].data, sizeof(before));
  menu(0, 1);
  CHECK(asking());
  press('\n');
  CHECK(!asking());
  menu(0, 2);
  CHECK(asking());
  press('\n');
  CHECK(!asking());
  CHECK(memcmp(before, p08.drives[2].data, sizeof(before)) == 0);
  P08_eject_disk(&p08, 1);
  press('a');
  menu(0, 2); /* There is no disk for the copy */
  press('\n');
  work();
  CHECK(asking());
  press('\n');
  press(P08_KEY_ESCAPE);
  CHECK(desktop());
}

/*------------------------------------ Music ---------------------------------*/

#define STEPS 0x7000

static uint8_t tune[3][2048];
static int tune_length;

/* What the program should make of a tune: 0 = hold, 1 = rest, or a note */
static void read_tune(const char *text) {
  int counts[3] = {0};
  memset(tune, 1, sizeof(tune));
  tune_length = 0;
  while ((text = strchr(text, '\n')) != NULL) {
    text++;
    if (*text < '1' || *text > '3') {
      continue;
    }
    int voice = *text++ - '1';
    while (*text && *text != '\n') {
      static const int places[] = {9, 11, 0, 2, 4, 5, 7};
      int code = -1;
      if (*text == '-' || *text == '.') {
        code = *text == '.';
      } else if (*text >= 'A' && *text <= 'G') {
        code = places[*text++ - 'A'];
        if (*text == '#' || *text == 'b') {
          code += *text++ == '#' ? 1 : -1;
        }
        code += (*text - '0') * 12;
      }
      text++;
      if (code >= 0) {
        tune[voice][counts[voice]++] = code;
      }
    }
    if (counts[voice] > tune_length) {
      tune_length = counts[voice];
    }
  }
}

static double note_pitch(int note) { /* In Hz, note 57 is A4 */
  double pitch = 440;
  for (; note > 57; note--) {
    pitch *= 1.0594630943592953;
  }
  for (; note < 57; note++) {
    pitch /= 1.0594630943592953;
  }
  return pitch;
}

static bool right_pitch(int voice, int note) {
  double pitch = (A040_read_reg(&p08.a040, 0x10 + voice * 16) << 8 |
                  A040_read_reg(&p08.a040, 0x11 + voice * 16)) /
                 8.0;
  double right = note_pitch(note);
  return pitch > right * 0.99 && pitch < right * 1.01;
}

/* Chooses the item of the window for opening */
static void open_item(int item) {
  menu(0, 0);
  CHECK(asking());
  for (int i = 0; i < item; i++) {
    press(P08_KEY_DOWN);
  }
  P08_press_key(&p08, '\n');
  frames(100);
}

static void test_music(P08_Model model, const uint8_t *drive) {
  static uint8_t with_tunes[P08_HARD_SIZE];
  FS08 fs;
  memcpy(with_tunes, drive, sizeof(with_tunes));
  FS08_open(&fs, with_tunes, sizeof(with_tunes));
  static const char bad[] = "Bad\nSpeed 9\n1 C4 D4\n2 C4 X4\n";
  static const char small[] = "Short\n; Nothing\nSpeed 4\nVoice 2 0 15 0\n"
                              "1 C#5 Db5 | Bb2 -\n2 . - F#8 C1 G4";
  FS08_write(&fs, "Desk08/Documents/Bad.Q08", (const uint8_t *)bad,
             sizeof(bad) - 1);
  FS08_write(&fs, "Desk08/Documents/Short.Q08", (const uint8_t *)small,
             sizeof(small) - 1);
  start_desk08(model, with_tunes);
  CHECK(open_app("Music.G08"));

  /* Every key of the keyboard, with the mouse. The window is at 1, 28. */
  static const int whites[] = {0, 2, 4, 5, 7, 9, 11};
  for (int key = 0; key < 35; key++) {
    int note = 24 + key / 7 * 12 + whites[key % 7];
    int x = (1 + 2 + key) * 8;
    P08_set_mouse(&p08, x + 4, 28 + 12 + 38 + 30, 1);
    frames(6);
    CHECK(*ram(in.note) == note && right_pitch(0, note));
    P08_set_mouse(&p08, x + 4, 28 + 12 + 38 + 30, 0);
    frames(6);
    if (key % 7 != 2 && key % 7 != 6) { /* The black one after it, both sides */
      for (int side = 0; side < 2; side++) {
        P08_set_mouse(&p08, x + (side ? 9 : 6), 28 + 12 + 38 + 5, 1);
        frames(6);
        CHECK(*ram(in.note) == note + 1 && right_pitch(0, note + 1));
        P08_set_mouse(&p08, x + (side ? 9 : 6), 28 + 12 + 38 + 5, 0);
        frames(6);
      }
    }
  }
  P08_set_mouse(&p08, 319, 199, 0);
  frames(3);

  /* A mistake: the number of its line */
  open_item(2); /* .. and the folder of the tunes are before it */
  settle();
  CHECK(asking() && word(in.length) == 0);
  press('\n');
  CHECK(!asking());

  /* Notes with all the signs, it stops at the end */
  open_item(3);
  frames(200);
  settle();
  read_tune(small);
  CHECK(strcmp((char *)ram(in.title), "Short") == 0 && tune_length == 5);
  CHECK(word(in.length) == 5 && !*ram(in.playing));
  for (int voice = 0; voice < 3; voice++) {
    CHECK(memcmp(ram(STEPS + voice * 2048), tune[voice], 2048) == 0);
  }

  /* The tunes on the disk: every step, and what is audible at the start */
  FS08_Entry folder, entry;
  uint32_t position = 0;
  int item = 1;
  fs = disk(2);
  FS08_find(&fs, "Desk08/Documents/Music", &folder);
  menu(0, 0);
  press(P08_KEY_DOWN);
  press('\n'); /* Into the folder */
  press(P08_KEY_ESCAPE);
  while (FS08_next(&fs, &folder, &position, &entry)) {
    if (entry.type != 'Q') {
      continue;
    }
    static uint8_t text[20000];
    FS08_read(&fs, &entry, text);
    text[entry.size] = 0;
    read_tune((char *)text);
    menu(0, 0);
    press(P08_KEY_DOWN);
    if (item == 1) {
      press('\n');
      press(P08_KEY_DOWN);
    } else {
      for (int i = 1; i < item; i++) {
        press(P08_KEY_DOWN);
      }
    }
    item++;
    P08_press_key(&p08, '\n');
    for (int i = 0; i < 400 && !*ram(in.playing); i++) {
      frames(1);
    }
    CHECK(*ram(in.playing) && word(in.length) == tune_length);
    for (int voice = 0; voice < 3; voice++) {
      CHECK(memcmp(ram(STEPS + voice * 2048), tune[voice], tune_length) == 0);
    }
    int now[3] = {0};
    int late = 0;
    int longest = 0;
    int waited = 0;
    for (int place = 0; place < 40;) {
      frames(1);
      waited++;
      if (word(in.place) == place) {
        continue;
      }
      late += word(in.place) != place + 1;
      place = word(in.place);
      longest = waited > longest && place > 2 ? waited : longest;
      waited = 0;
      for (int voice = 0; voice < 3; voice++) {
        int code = tune[voice][place - 1];
        now[voice] = code > 1 ? code : now[voice];
        if (code > 1) {
          CHECK(right_pitch(voice, now[voice]));
        }
      }
    }
    CHECK(late == 0);
    printf("%s: %d steps, the longest is %d frames\n", entry.name, tune_length,
           longest);
    P08_press_key(&p08, ' '); /* Pause */
    frames(20);
    int place = word(in.place);
    frames(60);
    CHECK(!*ram(in.playing) && word(in.place) == place);
  }
  CHECK(item == 6);

  /* Notepad changes the speed, then it plays again */
  FS08_find(&fs, "Desk08/Documents/Music", &folder);
  menu(0, 3);
  frames(200);
  settle();
  CHECK(word(at.length) > 500 && !asking());
  press('X');
  menu(0, 2);
  frames(100);
  menu_start(0, 5);
  frames(600);
  CHECK(*ram(in.playing) && strcmp((char *)ram(in.title), "XOde to Joy") == 0);
  press(P08_KEY_ESCAPE);
  CHECK(desktop());

  /* From Files: Enter on a tune */
  P08_press_key(&p08, 'c');
  frames(100);
  settle();
  CHECK(select_name("Desk08"));
  press('\n');
  CHECK(select_name("Documents"));
  press('\n');
  CHECK(select_name("Short.Q08"));
  P08_press_key(&p08, '\n');
  frames(600);
  settle();
  CHECK(strcmp((char *)ram(in.title), "Short") == 0);
  press(P08_KEY_ESCAPE);
  frames(100);
  settle();
  CHECK(windows() == 1 && select_name("Short.Q08")); /* Files is back */
  CHECK(no_damage());
}

/*------------------------------------ Mines ---------------------------------*/

#define BOARD 0x8000

static int columns, rows, mine_count;

static bool is_mine(int col, int row) {
  return col >= 0 && row >= 0 && col < columns && row < rows &&
         *ram(BOARD + row * 16 + col) & 1;
}

static int around(int col, int row) {
  int count = 0;
  for (int i = 0; i < 9; i++) {
    count += i != 4 && is_mine(col + i % 3 - 1, row + i / 3 - 1);
  }
  return count;
}

static void click_place(int col, int row, int button) {
  const uint8_t *window = ram(at.window_list);
  window = ram(window[0] << 8 | window[1]);
  int x = (window[0] + 1 + col * 2) * 8 + rand() % 16;
  int y = window[1] + 12 + 17 + row * 12 + rand() % 12;
  P08_set_mouse(&p08, x, y, 0);
  frames(3);
  P08_set_mouse(&p08, x, y, button);
  frames(4);
  P08_set_mouse(&p08, x, y, 0);
  frames(60); /* Many places can open */
}

static void test_mines(P08_Model model, const uint8_t *drive) {
  static uint8_t with_game[P08_HARD_SIZE];
  FS08 fs;
  memcpy(with_game, drive, sizeof(with_game));
  FS08_open(&fs, with_game, sizeof(with_game));
  add(&fs, "Desk08/Apps/Mines.G08", "Programs/Desk08/Mines.G08");
  start_desk08(model, with_game);
  CHECK(open_app("Mines.G08"));
  static const int sizes[3][3] = {{9, 9, 10}, {12, 12, 22}, {16, 12, 38}};
  for (int game = 0; game < 9; game++) {
    int level = game % 3;
    columns = sizes[level][0];
    rows = sizes[level][1];
    mine_count = sizes[level][2];
    menu(0, 1 + level);
    CHECK(*ram(in.level) == level && *ram(in.mines_state) == 0);
    int col = rand() % columns;
    int row = rand() % rows;
    click_place(col, row, 2); /* No flags before the first place */
    CHECK(*ram(in.flags) == 0);
    click_place(col, row, 1);

    /* The mines are where they can be, and the numbers are right */
    int mines = 0;
    int wrong = 0;
    for (int i = 0; i < columns * rows; i++) {
      int c = i % columns;
      int r = i / columns;
      mines += is_mine(c, r);
      wrong += *ram(BOARD + 256 + r * 16 + c) != around(c, r);
    }
    CHECK(mines == mine_count && wrong == 0);
    CHECK(!is_mine(col, row) && around(col, row) == 0);
    CHECK(*ram(in.mines_state) == 1);

    if (game >= 6) { /* Lost: a flag protects the mine, without it, it explodes */
      do {
        col = rand() % columns;
        row = rand() % rows;
      } while (!is_mine(col, row));
      click_place(col, row, 2);
      CHECK(*ram(in.flags) == 1);
      click_place(col, row, 1);
      CHECK(*ram(in.mines_state) == 1);
      click_place(col, row, 2);
      CHECK(*ram(in.flags) == 0);
      click_place(col, row, 1);
      CHECK(*ram(in.mines_state) == 3 && !asking());
      continue;
    }

    /* Won: opens the others in any order, sometimes with flags around a number */
    while (*ram(in.left) && !failures) {
      col = rand() % columns;
      row = rand() % rows;
      uint8_t *place = ram(BOARD + row * 16 + col);
      if (*place & 1) {
        if (rand() % 4 == 0 && !(*place & 4)) {
          click_place(col, row, 2);
          CHECK(*place & 4);
        }
        continue;
      }
      if (*place & 2) {
        int flagged = 0;
        for (int i = 0; i < 9; i++) {
          int c = col + i % 3 - 1;
          int r = row + i / 3 - 1;
          flagged += is_mine(c, r) && *ram(BOARD + r * 16 + c) & 4;
        }
        if (around(col, row) && flagged == around(col, row)) {
          click_place(col, row, 1);
          for (int i = 0; i < 9; i++) {
            int c = col + i % 3 - 1;
            int r = row + i / 3 - 1;
            CHECK(c < 0 || r < 0 || c >= columns || r >= rows ||
                  is_mine(c, r) || *ram(BOARD + r * 16 + c) & 2);
          }
        }
        continue;
      }
      click_place(col, row, 1);
      CHECK(*place & 2 && *ram(in.mines_state) != 3);
    }
    settle();
    CHECK(*ram(in.mines_state) == 2 && asking());
    press('\n');
  }
  press(P08_KEY_ESCAPE);
  CHECK(desktop());
}

/*---------------------------------- Solitaire -------------------------------*/

#define CARDS 0x7000
#define PILES 13

typedef struct {
  uint8_t cards[PILES][32];
  uint8_t counts[PILES];
  uint8_t hidden[PILES];
} Cards;

static Cards cards;

static bool same_cards(const Cards *other) {
  for (int i = 0; i < PILES; i++) {
    if (*ram(CARDS + PILES * 32 + i) != other->counts[i] ||
        *ram(CARDS + PILES * 33 + i) != other->hidden[i] ||
        memcmp(ram(CARDS + i * 32), other->cards[i], other->counts[i])) {
      printf("  Pile %d is different\n", i);
      return false;
    }
  }
  return true;
}

static void get_cards(void) {
  memcpy(cards.cards, ram(CARDS), sizeof(cards.cards));
  memcpy(cards.counts, ram(CARDS + PILES * 32), PILES);
  memcpy(cards.hidden, ram(CARDS + PILES * 33), PILES);
}

static bool complete(void) { /* Every card is there once */
  int found[64] = {0};
  for (int i = 0; i < PILES; i++) {
    for (int j = 0; j < cards.counts[i]; j++) {
      found[cards.cards[i][j] & 63]++;
    }
  }
  for (int i = 0; i < 64; i++) {
    if (found[i] != (i % 16 >= 1 && i % 16 <= 13)) {
      return false;
    }
  }
  return true;
}

static bool fits(int card, int to) {
  int count = cards.counts[to];
  int top = count ? cards.cards[to][count - 1] : 0;
  if (to < 6) {
    return count ? card == top + 1 : card % 16 == 1;
  }
  return count ? card % 16 + 1 == top % 16 && (card ^ top) & 16
               : card % 16 == 13;
}

static bool move_cards(int from, int to) {
  int count = cards.counts[from];
  if (from == to || to < 2 || !count) {
    return false;
  }
  for (int i = from >= 6 && to >= 6 ? cards.hidden[from] : count - 1; i < count;
       i++) {
    if (fits(cards.cards[from][i], to)) {
      for (int j = i; j < count; j++) {
        cards.cards[to][cards.counts[to]++] = cards.cards[from][j];
      }
      cards.counts[from] = i;
      if (i && cards.hidden[from] == i) {
        cards.hidden[from]--;
      }
      return true;
    }
  }
  return false;
}

static void click_pile(int pile) {
  int i = pile < 2 ? pile : pile < 6 ? pile + 1 : pile - 6;
  int y = pile < 6 ? 5 + rand() % 28 : 39 + rand() % 130;
  click((1 + 1 + i * 5) * 8 + rand() % 32, 14 + 12 + y);
  settle();
}

static void test_solitaire(P08_Model model, const uint8_t *drive) {
  static uint8_t with_game[P08_HARD_SIZE];
  FS08 fs;
  memcpy(with_game, drive, sizeof(with_game));
  FS08_open(&fs, with_game, sizeof(with_game));
  add(&fs, "Desk08/Apps/Solitaire.G08", "Programs/Desk08/Solitaire.G08");
  start_desk08(model, with_game);
  CHECK(open_app("Solitaire.G08"));
  static Cards previous;
  int moves = 0;
  int highest = 0;
  for (int game = 0; game < 3; game++) {
    get_cards();
    CHECK(complete() && cards.counts[0] == 24 && cards.counts[1] == 0);
    for (int i = 0; i < 7; i++) {
      CHECK(cards.counts[6 + i] == i + 1 && cards.hidden[6 + i] == i);
    }
    CHECK(!*ram(in.can_undo));
    for (int step = 0; step < 250 && !failures; step++) {
      int from = rand() % 8 ? rand() % 12 + 1 : 0;
      int to = rand() % 11 + 2;
      Cards now = cards;
      if (from == 0 && cards.counts[0] + cards.counts[1]) {
        if (cards.counts[0]) {
          cards.cards[1][cards.counts[1]++] =
              cards.cards[0][--cards.counts[0]];
        } else {
          while (cards.counts[1]) {
            cards.cards[0][cards.counts[0]++] =
                cards.cards[1][--cards.counts[1]];
          }
        }
        if (rand() % 2) {
          press(' ');
        } else {
          click_pile(0);
        }
      } else if (from && cards.counts[from]) {
        bool right = false;
        if (rand() % 2) { /* Two clicks: to the top */
          for (to = 2; to < 6 && !right; to++) {
            right = move_cards(from, to);
          }
          to = from;
        } else {
          /* A move that works is more interesting */
          for (int i = 0; i < 40 && !right; i++) {
            to = rand() % 11 + 2;
            right = move_cards(from, to);
          }
          if (from == to) {
            continue;
          }
        }
        click_pile(from);
        CHECK(*ram(in.chosen) == from);
        click_pile(to);
        if (*ram(in.chosen) != 0xFF) {
          CHECK(!right && *ram(in.chosen) == to);
          CHECK(same_cards(&cards));
          click_pile(to); /* Not chosen, or to the top */
          for (int i = 2; i < 6 && !move_cards(to, i); i++) {
          }
        }
      } else {
        continue;
      }
      CHECK(asking() || same_cards(&cards));
      moves += memcmp(&now, &cards, sizeof(now)) != 0;
      if (memcmp(&now, &cards, sizeof(now)) && rand() % 5 == 0) {
        previous = cards;
        menu(0, 1); /* Undo, and again */
        CHECK(*ram(in.chosen) == 0xFF);
        menu(0, 1);
        CHECK(same_cards(&previous));
      }
      CHECK(complete());
    }
    int top = cards.counts[2] + cards.counts[3] + cards.counts[4] + cards.counts[5];
    highest = top > highest ? top : highest;
    menu(0, 0);
  }
  printf("%d moves, %d cards at the top\n", moves, highest);

  /* The last card: a new game after it */
  static const uint8_t suits[] = {0x00, 0x10, 0x20, 0x30};
  memset(ram(CARDS + PILES * 32), 0, PILES * 2);
  for (int i = 0; i < 4; i++) {
    for (int j = 0; j < 13; j++) {
      *ram(CARDS + (2 + i) * 32 + j) = suits[i] + j + 1;
    }
    *ram(CARDS + PILES * 32 + 2 + i) = i == 3 ? 12 : 13;
  }
  *ram(CARDS + 6 * 32) = 0x3D;
  *ram(CARDS + PILES * 32 + 6) = 1;
  click_pile(6);
  click_pile(6);
  CHECK(asking());
  press('\n');
  get_cards();
  CHECK(!asking() && complete() && cards.counts[0] == 24);

  /* The keys: the arrows go to the first column, and Enter chooses it */
  press(P08_KEY_UP);
  for (int i = 0; i < 14; i++) {
    press(P08_KEY_LEFT);
  }
  press(P08_KEY_DOWN);
  press(P08_KEY_ENTER);
  CHECK(*ram(in.chosen) == 6);
  press(P08_KEY_ESCAPE);
  CHECK(desktop());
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
  in.disk_state = ADDRESS(disktools, state);
  in.problems = ADDRESS(disktools, problems);
  in.file_count = ADDRESS(disktools, file_count);
  in.folder_count = ADDRESS(disktools, folder_count);
  in.disk_result = ADDRESS(disktools, disk_result);
  in.length = ADDRESS(music, length);
  in.place = ADDRESS(music, place);
  in.playing = ADDRESS(music, playing);
  in.note = ADDRESS(music, note);
  in.result = ADDRESS(music, tune_result);
  in.title = ADDRESS(music, title);
  in.mines_state = ADDRESS(mines, state);
  in.left = ADDRESS(mines, left);
  in.flags = ADDRESS(mines, flags);
  in.seconds = ADDRESS(mines, seconds);
  in.level = ADDRESS(mines, level);
  in.can_undo = ADDRESS(solitaire, can_undo);
  in.chosen = ADDRESS(solitaire, chosen);
  make_hard_drive();
  static uint8_t full[P08_HARD_SIZE];
  make_full(full);

  switch (atoi(argv[3])) {
  case 1:
    test_disk_tools(model, full);
    break;
  case 2:
    test_music(model, full);
    break;
  case 3:
    test_mines(model, full);
    break;
  default:
    test_solitaire(model, full);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
