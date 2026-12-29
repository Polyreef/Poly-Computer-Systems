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
| FILE        | test_window.c                                                  |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - toolbar and window test program (SDL3)     |
+-------------+---------------------------------------------------------------*/

/* The emulator runs with a window that does not exist, and with a clock that
   does not wait. Nothing appears on the screen, and the files are in the folder
   of the test. */
#define SDL_MAIN_USE_CALLBACKS 1
#define SDL_MAIN_NOIMPL 1
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#undef main /* This program has a normal one */

#include <stdio.h>

static uint64_t clock_ns = 1000000000;
static char last_error[512];
static char chosen_file[512]; /* The answer of the next file window */
static int open_windows, save_windows;
static char test_folder[512];

static bool fake_message(SDL_MessageBoxFlags flags, const char *title,
                         const char *message, SDL_Window *window) {
  (void)flags, (void)title, (void)window;
  SDL_strlcpy(last_error, message, sizeof(last_error));
  return true;
}

static void answer(SDL_DialogFileCallback callback, void *userdata) {
  const char *files[] = {chosen_file[0] ? chosen_file : NULL, NULL};
  callback(userdata, files, 0);
}

static void fake_open(SDL_DialogFileCallback callback, void *userdata,
                      SDL_Window *window, const SDL_DialogFileFilter *filters,
                      int count, const char *location, bool many) {
  (void)window, (void)filters, (void)count, (void)location, (void)many;
  open_windows++;
  answer(callback, userdata);
}

static void fake_save(SDL_DialogFileCallback callback, void *userdata,
                      SDL_Window *window, const SDL_DialogFileFilter *filters,
                      int count, const char *location) {
  (void)window, (void)filters, (void)count, (void)location;
  save_windows++;
  answer(callback, userdata);
}

static uint64_t fake_ticks(void) { return clock_ns; }
static void fake_delay(uint64_t ns) { clock_ns += ns; }
static const char *fake_folder(SDL_Folder folder) {
  (void)folder;
  return test_folder;
}

#define SDL_ShowSimpleMessageBox fake_message
#define SDL_ShowOpenFileDialog fake_open
#define SDL_ShowSaveFileDialog fake_save
#define SDL_GetTicksNS fake_ticks
#define SDL_DelayNS fake_delay
#define SDL_GetUserFolder fake_folder
/* clang-format off */
#include "../src/gui.c"
#include "../src/main.c"
/* clang-format on */

static App *app;
static int checks = 0;
static int failures = 0;

#define CHECK(condition) check(__LINE__, condition, #condition)

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    printf("FAIL line %d: %s (last message: %s)\n", line, what, last_error);
  }
}

static const char *in_folder(const char *name) {
  static char paths[4][600];
  static int next;
  char *path = paths[next++ % 4];
  SDL_snprintf(path, sizeof(paths[0]), "%s%s", test_folder, name);
  return path;
}

static void frames(int count) {
  for (int i = 0; i < count; i++) {
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
      SDL_AppEvent(app, &event);
    }
    SDL_AppIterate(app);
  }
}

static void send(SDL_Event event) {
  SDL_AppEvent(app, &event);
  frames(1);
}

static void move(float x, float y) {
  SDL_Event event = {.type = SDL_EVENT_MOUSE_MOTION};
  event.motion.windowID = SDL_GetWindowID(app->window);
  event.motion.x = x;
  event.motion.y = y;
  send(event);
}

static void button(float x, float y, bool down) {
  SDL_Event event = {.type = down ? SDL_EVENT_MOUSE_BUTTON_DOWN
                                  : SDL_EVENT_MOUSE_BUTTON_UP};
  event.button.windowID = SDL_GetWindowID(app->window);
  event.button.button = SDL_BUTTON_LEFT;
  event.button.down = down;
  event.button.x = x;
  event.button.y = y;
  send(event);
}

static void click(float x, float y) {
  move(x, y);
  button(x, y, true);
  button(x, y, false);
}

static void click_button(GuiButton number) {
  SDL_FRect rect = app->gui.buttons[number];
  click(rect.x + rect.w / 2, rect.y + rect.h / 2);
}

/* Clicks on the item with this text, returns false if there is none */
static bool click_item(const char *text) {
  for (int i = 0; i < app->gui.item_count; i++) {
    if (SDL_strcmp(app->gui.items[i].text, text) == 0) {
      SDL_FRect rect = item_rect(&app->gui, i);
      click(rect.x + 20, rect.y + rect.h / 2);
      return true;
    }
  }
  return false;
}

static bool choose_item(GuiButton number, const char *text) {
  click_button(number);
  return app->gui.menu == number && click_item(text);
}

static void press(SDL_Keycode key, SDL_Keymod mod) {
  SDL_Event event = {.type = SDL_EVENT_KEY_DOWN};
  event.key.key = key;
  event.key.mod = mod;
  send(event);
  event.type = SDL_EVENT_KEY_UP;
  send(event);
}

/* The picture of the whole window is only for looking at it */
static void picture(const char *name) {
  frames(1);
  draw(app);
  SDL_Surface *surface = SDL_RenderReadPixels(app->renderer, NULL);
  if (surface) {
    SDL_SaveBMP(surface, in_folder(name));
    SDL_DestroySurface(surface);
  }
}

static void start(int count, char *more[]) {
  static char config[600], hard[600], setup[600];
  SDL_strlcpy(config, in_folder("test.cfg"), sizeof(config));
  SDL_strlcpy(hard, in_folder("hard.img"), sizeof(hard));
  SDL_strlcpy(setup, in_folder("setup.bin"), sizeof(setup));
  char *args[16] = {"polyp08", "--config", config,   "--hard",  hard,
                    "--setup", setup,      "--mute", "--print", test_folder};
  for (int i = 0; i < count; i++) {
    args[10 + i] = more[i];
  }
  CHECK(SDL_AppInit((void **)&app, 10 + count, args) == SDL_APP_CONTINUE);
  frames(2);
}

static void quit(void) {
  SDL_AppQuit(app, SDL_APP_SUCCESS);
  app = NULL;
}

static void test_first_start(void) {
  start(0, NULL);
  /* The disk of DOS08 is inserted if there is nothing to start from */
  CHECK(app->p08.model == P08_MODEL_2 && app->on);
  CHECK(app->disk_paths[0] && app->system_disks[0] &&
        SDL_strcmp(app->disk_paths[0], app->system_disks[0]) == 0);
  CHECK(!app->disk_paths[1] && !app->recent[0]);
  bool light = false;
  for (int i = 0; i < 600; i++) {
    frames(1);
    light |= app->gui.state.drives[0].busy;
  }
  CHECK(light);
  CHECK(app->p08.g160.mode == 80 && app->p08.main_ram[0] == 'P'); /* DOS */
  picture("start.bmp");
}

static void test_buttons(void) {
  click_button(GUI_BUTTON_PAUSE);
  uint64_t cycles = app->p08.cycles;
  frames(10);
  CHECK(app->paused && app->p08.cycles == cycles && !app->cursor_hidden);
  press('a', 0);
  CHECK(app->p08.key_count == 0);
  picture("paused.bmp");
  click_button(GUI_BUTTON_PAUSE);
  frames(10);
  CHECK(!app->paused && app->p08.cycles > cycles);

  click_button(GUI_BUTTON_POWER);
  CHECK(!app->on);
  cycles = app->p08.cycles;
  frames(10);
  CHECK(app->p08.cycles == cycles);
  click_button(GUI_BUTTON_PAUSE); /* Not possible now */
  click_button(GUI_BUTTON_RESET);
  press(SDLK_F12, 0);
  CHECK(!app->paused && !app->on);
  picture("off.bmp");
  app->p08.main_ram[0x7FFF] = 0x5A;
  click_button(GUI_BUTTON_POWER);
  CHECK(app->on && app->p08.main_ram[0x7FFF] == 0);
  frames(300);

  app->p08.g160.mode = 0;
  app->p08.main_ram[0x7FF0] = 0x5A;
  click_button(GUI_BUTTON_RESET);
  CHECK(app->p08.g160.mode != 0 && app->p08.main_ram[0x7FF0] == 0x5A);
  press(SDLK_F12, SDL_KMOD_LSHIFT);
  CHECK(app->on && app->p08.main_ram[0x7FF0] == 0);

  click_button(GUI_BUTTON_PICTURE);
  CHECK(SDL_strstr(app->gui.notice, "Saved in Pictures: Poly P08 ") != NULL);
  int count = 0;
  SDL_free(SDL_GlobDirectory(test_folder, "Poly P08 *", 0, &count));
  CHECK(count == 1);
  CHECK(last_error[0] == '\0');
}

static void test_mouse(void) {
  float middle_x = app->screen.x + app->screen.w / 2;
  float middle_y = app->screen.y + app->screen.h / 2;
  move(middle_x, middle_y);
  CHECK(app->p08.mouse_x == 160 && app->p08.mouse_y == 100);
  CHECK(app->cursor_hidden);
  move(app->screen.x + 1, app->screen.y + 1);
  CHECK(app->p08.mouse_x == 0 && app->p08.mouse_y == 0);
  button(middle_x, middle_y, true);
  CHECK(app->p08.mouse_buttons == P08_BUTTON_LEFT);

  /* Released over the toolbar: it does not stay pressed */
  move(app->screen.x + 10, 5);
  CHECK(!app->cursor_hidden);
  button(app->screen.x + 10, 5, false);
  CHECK(app->p08.mouse_buttons == 0);

  /* A click on the toolbar, or one that closes a menu, is not for the P08 */
  app->p08.mouse_status = 0;
  click_button(GUI_BUTTON_HELP);
  CHECK(app->gui.menu == GUI_BUTTON_HELP);
  picture("help.bmp");
  press('a', 0);
  click(middle_x, middle_y + 200);
  CHECK(app->gui.menu == GUI_NO_BUTTON);
  CHECK((app->p08.mouse_status & 0x02) == 0);
  click(middle_x, middle_y);
  CHECK((app->p08.mouse_status & 0x02) != 0);
}

static void test_disks(void) {
  /* A new disk without an extension, in drive B */
  SDL_strlcpy(chosen_file, in_folder("Games"), sizeof(chosen_file));
  CHECK(choose_item(GUI_BUTTON_DRIVE_B, "New empty disk..."));
  frames(2);
  CHECK(save_windows == 1 && last_error[0] == '\0');
  CHECK(app->p08.drives[1].inserted && !app->p08.drives[1].protected);
  CHECK(SDL_strcmp(app->disk_paths[1], in_folder("Games.img")) == 0);
  CHECK(SDL_strcmp(app->gui.state.drives[1].name, "Games.img") == 0);
  FS08 fs;
  CHECK(FS08_open(&fs, app->p08.drives[1].data, P08_DISK_SIZE) == FS08_OK);

  /* It never replaces a file without a question, or a disk in a drive */
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "New empty disk..."));
  frames(2);
  CHECK(SDL_strstr(last_error, "already a file") != NULL);
  SDL_strlcpy(chosen_file, in_folder("Games.img"), sizeof(chosen_file));
  CHECK(choose_item(GUI_BUTTON_DRIVE_B, "New empty disk..."));
  frames(2);
  CHECK(SDL_strstr(last_error, "eject it first") != NULL);
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Insert a disk..."));
  frames(2);
  CHECK(SDL_strstr(last_error, "another drive") != NULL);
  CHECK(SDL_strcmp(app->disk_paths[0], app->system_disks[0]) == 0);

  /* Wrong file, cancelled, eject, the list of the last ones */
  SDL_strlcpy(chosen_file, in_folder("test.cfg"), sizeof(chosen_file));
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Insert a disk..."));
  frames(2);
  CHECK(SDL_strstr(last_error, "is not a P08 disk") != NULL);
  last_error[0] = '\0';
  chosen_file[0] = '\0';
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Insert a disk..."));
  frames(2);
  CHECK(last_error[0] == '\0' && app->p08.drives[0].inserted);
  CHECK(open_windows == 3);
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Eject"));
  CHECK(!app->p08.drives[0].inserted && !app->disk_paths[0]);
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Eject")); /* Nothing happens */
  CHECK(app->gui.menu == GUI_BUTTON_DRIVE_A);
  press(SDLK_ESCAPE, 0);
  CHECK(app->gui.menu == GUI_NO_BUTTON);
  CHECK(choose_item(GUI_BUTTON_DRIVE_B, "Eject"));
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Games.img"));
  CHECK(app->p08.drives[0].inserted && last_error[0] == '\0');
  CHECK(choose_item(GUI_BUTTON_DRIVE_B, "DOS08 disk"));
  CHECK(has_system(&app->p08.drives[1]));
  CHECK(choose_item(GUI_BUTTON_DRIVE_B, "Desk08 disk"));
  CHECK(app->p08.drives[1].inserted && !has_system(&app->p08.drives[1]));
  CHECK(choose_item(GUI_BUTTON_DRIVE_B, "Desk08 apps disk"));
  CHECK(app->p08.drives[1].inserted && last_error[0] == '\0');

  /* With the keyboard */
  click_button(GUI_BUTTON_DRIVE_A);
  picture("menu.bmp");
  press(SDLK_UP, 0);
  CHECK(SDL_strcmp(app->gui.items[app->gui.item].text, "Eject") == 0);
  press(SDLK_RETURN, 0);
  CHECK(!app->p08.drives[0].inserted);

  /* A disk that was deleted leaves the list */
  SDL_RemovePath(in_folder("Games.img"));
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Games.img"));
  CHECK(SDL_strstr(last_error, "does not exist") != NULL);
  CHECK(!app->recent[0] && !app->p08.drives[0].inserted);
  last_error[0] = '\0';

  /* The list has a limit, and every disk is only there once */
  for (int i = 0; i < 9; i++) {
    char name[32];
    SDL_snprintf(name, sizeof(name), "Disk %d.img", i % 8);
    if (i < 8) {
      SDL_strlcpy(chosen_file, in_folder(name), sizeof(chosen_file));
      CHECK(choose_item(GUI_BUTTON_DRIVE_A, "New empty disk..."));
      frames(2);
    }
  }
  CHECK(SDL_strcmp(file_name(app->recent[0]), "Disk 7.img") == 0);
  CHECK(SDL_strcmp(file_name(app->recent[5]), "Disk 2.img") == 0);
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Disk 4.img"));
  CHECK(SDL_strcmp(file_name(app->recent[0]), "Disk 4.img") == 0);
  CHECK(SDL_strcmp(file_name(app->recent[3]), "Disk 5.img") == 0);
  CHECK(SDL_strcmp(file_name(app->recent[5]), "Disk 2.img") == 0);
  CHECK(last_error[0] == '\0');

  /* Dropped on the button of drive B, then on the screen */
  SDL_Event event = {.type = SDL_EVENT_DROP_FILE};
  event.drop.windowID = SDL_GetWindowID(app->window);
  event.drop.x = app->gui.buttons[GUI_BUTTON_DRIVE_B].x + 5;
  event.drop.y = 10;
  event.drop.data = in_folder("Disk 3.img");
  send(event);
  CHECK(SDL_strcmp(file_name(app->disk_paths[1]), "Disk 3.img") == 0);
  event.drop.y = 300;
  event.drop.data = in_folder("Disk 6.img");
  send(event);
  CHECK(SDL_strcmp(file_name(app->disk_paths[0]), "Disk 6.img") == 0);
}

/* A big window: every label is visible */
static void test_big(void) {
  SDL_SetWindowSize(app->window, 1280, 832);
  frames(2);
  CHECK(app->screen.w == 1280 && app->screen.h == 800);
  CHECK(app->screen.y == GUI_BAR_HEIGHT);
  CHECK(SDL_strcmp(app->gui.labels[GUI_BUTTON_PICTURE], "Picture") == 0);
  move(1279, 831);
  CHECK(app->p08.mouse_x == 319 && app->p08.mouse_y == 199);
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "DOS08 disk"));
  press(SDLK_F12, SDL_KMOD_LSHIFT);
  frames(500);
  move(700, 500);
  frames(20);
  app->gui.notice[0] = '\0';
  picture("big.bmp");
  move(app->gui.buttons[GUI_BUTTON_RESET].x + 9, 9);
  picture("tip.bmp");
  click_button(GUI_BUTTON_MODEL);
  picture("big_menu.bmp");
  press(SDLK_ESCAPE, 0);
  SDL_SetWindowSize(app->window, 640, 432);
  frames(2);
}

/* The pages of a document are one PDF */
/* Control and a letter is a code from 1 to 26, like in a terminal. The computer
   does not run between the events, so it cannot read them. */
static void test_control_keys(void) {
  SDL_Event event = {.type = SDL_EVENT_KEY_DOWN};
  while (P08_read(&app->p08, 0xC200)) {
  }
  event.key.key = SDLK_C;
  event.key.mod = SDL_KMOD_LCTRL;
  SDL_AppEvent(app, &event);
  event.key.key = SDLK_Z;
  event.key.mod = SDL_KMOD_RCTRL;
  SDL_AppEvent(app, &event);
  event.type = SDL_EVENT_KEY_UP;
  event.key.mod = 0;
  SDL_AppEvent(app, &event);
  CHECK(P08_read(&app->p08, 0xC200) == 3);
  CHECK(P08_read(&app->p08, 0xC204) == P08_MOD_CONTROL);
  CHECK(P08_read(&app->p08, 0xC200) == 26);
  CHECK(P08_read(&app->p08, 0xC200) == 0);
  CHECK(P08_read(&app->p08, 0xC203) == 0);
}

static void test_printing(void) {
  int count = 0;
  for (int page = 0; page < 3; page++) {
    P08_write(&app->p08, 0xC701, 0xAA);
    P08_write(&app->p08, 0xC702, 1);
    frames(2);
    P08_write(&app->p08, 0xC702, page < 2 ? 2 : 3);
    frames(40);
  }
  CHECK(app->printed.page_count == 0);
  CHECK(SDL_strstr(app->gui.notice, "Printed to a file") != NULL);
  char **files = SDL_GlobDirectory(test_folder, "*.pdf", 0, &count);
  CHECK(count == 1);
  size_t size = 0;
  char *pdf = count ? SDL_LoadFile(in_folder(files[0]), &size) : NULL;
  CHECK(pdf && SDL_strncmp(pdf, "%PDF-1.4", 8) == 0 && size < 8000);
  CHECK(pdf && SDL_strstr(pdf, "/Count 3") != NULL);
  SDL_free(pdf);
  SDL_free(files);
}

static void test_model(void) {
  CHECK(choose_item(GUI_BUTTON_DRIVE_A, "Disk 6.img"));
  /* A change on the disk is saved before the other computer is started */
  app->p08.drives[0].data[5000] = 0x77;
  app->p08.drives[0].changed = true;
  app->p08.drives[0].changed_sectors[5000 / 512] = true;
  CHECK(choose_item(GUI_BUTTON_MODEL, "Model 1: black and white, 40K RAM"));
  CHECK(app->p08.model == P08_MODEL_1 && app->on);
  CHECK(app->p08.drives[0].data[5000] == 0x77);
  CHECK(app->p08.drives[1].inserted && app->p08.drives[2].inserted);
  frames(300);
  picture("model1.bmp");
  uint64_t cycles = app->p08.cycles;
  CHECK(choose_item(GUI_BUTTON_MODEL, "Model 1: black and white, 40K RAM"));
  CHECK(app->p08.cycles > cycles); /* The same one goes on */
  CHECK(last_error[0] == '\0');
}

static void test_sizes(void) {
  /* Every button is inside, and they do not cover each other */
  static const int widths[] = {480, 640, 800, 1000, 1280, 1920, 2560, 3840};
  for (size_t i = 0; i < SDL_arraysize(widths); i++) {
    int bar = Gui_layout(&app->gui, widths[i], 800, false);
    float x = 0;
    for (int j = 0; j < GUI_BUTTON_COUNT; j++) {
      SDL_FRect rect = app->gui.buttons[j];
      CHECK(rect.x >= x && rect.y >= 0 && rect.y + rect.h < bar);
      x = rect.x + rect.w;
    }
    CHECK(x <= widths[i]);
    for (int j = 0; j < GUI_BUTTON_COUNT; j++) {
      if (has_menu(j)) {
        open_menu(&app->gui, j);
        SDL_FRect rect = app->gui.menu_rect;
        CHECK(rect.x >= 0 && rect.x + rect.w <= widths[i]);
        CHECK(app->gui.item_count <= GUI_ITEM_COUNT);
      }
    }
    app->gui.menu = GUI_NO_BUTTON;
  }
}

/* The model, the volume and the disks are the same the next time */
static void test_config(void) {
  app->volume = 2;
  save_config(app);
  quit();
  start(0, NULL);
  CHECK(app->p08.model == P08_MODEL_1 && app->volume == 2);
  CHECK(SDL_strcmp(file_name(app->disk_paths[0]), "Disk 6.img") == 0);
  CHECK(SDL_strcmp(file_name(app->disk_paths[1]), "Disk 3.img") == 0);
  CHECK(SDL_strcmp(file_name(app->recent[0]), "Disk 6.img") == 0);
  quit();

  /* The command line is more important, a missing disk is not a problem */
  char disk[600];
  SDL_strlcpy(disk, in_folder("Disk 1.img"), sizeof(disk));
  char *more[] = {"--model", "2", disk};
  start(3, more);
  CHECK(app->p08.model == P08_MODEL_2);
  CHECK(SDL_strcmp(file_name(app->disk_paths[0]), "Disk 1.img") == 0);
  CHECK(!app->disk_paths[1]);
  quit();
  SDL_RemovePath(disk);
  start(0, NULL);
  CHECK(!app->disk_paths[0] && last_error[0] == '\0');
  quit();
}

int main(int argc, char *argv[]) {
  if (argc < 2) {
    printf("Usage: %s EMPTY_FOLDER/\n", argv[0]);
    return 1;
  }
  SDL_strlcpy(test_folder, argv[1], sizeof(test_folder));
  SDL_SetHint(SDL_HINT_VIDEO_DRIVER, "dummy");
  SDL_SetHint(SDL_HINT_RENDER_DRIVER, "software");

  test_first_start();
  test_buttons();
  test_mouse();
  test_disks();
  test_big();
  test_control_keys();
  test_printing();
  test_model();
  test_sizes();
  test_config();

  SDL_Quit();
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
