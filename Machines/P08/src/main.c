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
| FILE        | main.c                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - window and input (SDL3)                    |
+-------------+---------------------------------------------------------------*/

#define SDL_MAIN_USE_CALLBACKS 1
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include "p08.h"

#define ROM_FILE "auto.bin"
#define MAX_LATE_FRAMES 5
#define SAVE_DELAY 60 // Frames between a change and saving it

typedef struct App {
  SDL_Window *window;
  SDL_Renderer *renderer;
  SDL_Texture *texture;

  P08 p08;
  uint32_t pixels[P08_WIDTH * P08_HEIGHT];

  uint64_t next_frame; // In nanoseconds

  char *disk_paths[P08_DRIVE_COUNT];
  char *setup_path;
  int save_timer;
} App;

static SDL_AppResult fail(SDL_Window *window, const char *message) {
  SDL_LogError(SDL_LOG_CATEGORY_APPLICATION, "%s", message);
  SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Poly P08", message, window);
  return SDL_APP_FAILURE;
}

static void print_usage(void) {
  SDL_Log("Usage: polyp08 [options] [a.img] [b.img]\n"
          "  --model 1    G020 graphics, 40K RAM\n"
          "  --model 2    G160 graphics, 168K RAM (default)\n"
          "  --rom FILE   Use another AUTO ROM\n"
          "  --hard FILE  Use another hard drive, a new file is empty\n"
          "  --setup FILE Keep the setup memory in another file\n"
          "The images are the disks in drive A and B. A disk can also be\n"
          "inserted by dropping it on the window, with Shift into drive B.\n"
          "F11: Full screen   F12: Reset   Shift+F12: Turn off and on\n"
          "Ctrl+F12: Eject the floppy disks");
}

/* Returns NULL or an error message */
static const char *load_rom(P08 *p08, const char *path) {
  static char message[512];

  size_t size;
  uint8_t *data = SDL_LoadFile(path, &size);
  if (!data) {
    SDL_snprintf(message, sizeof(message), "Cannot open %s: %s", path,
                 SDL_GetError());
    return message;
  }

  bool ok = P08_load_rom(p08, data, size);
  SDL_free(data);
  if (!ok) {
    SDL_snprintf(message, sizeof(message), "%s is too big", path);
    return message;
  }
  return NULL;
}

static void save_file(App *app, const char *path, const void *data,
                      size_t size) {
  if (!SDL_SaveFile(path, data, size)) {
    char message[512];
    SDL_snprintf(message, sizeof(message), "Cannot save %s: %s", path,
                 SDL_GetError());
    fail(app->window, message);
  }
}

/* Writes only the changed sectors, returns false if the file is missing */
static bool save_sectors(const P08_Drive *drive, const char *path) {
  SDL_IOStream *file = SDL_IOFromFile(path, "r+b");
  if (!file) {
    return false;
  }

  bool ok = SDL_GetIOSize(file) == (Sint64)drive->size;
  for (size_t i = 0; i < drive->size / P08_SECTOR_SIZE && ok; i++) {
    if (drive->changed_sectors[i]) {
      size_t start = i * P08_SECTOR_SIZE;
      ok = SDL_SeekIO(file, start, SDL_IO_SEEK_SET) == (Sint64)start &&
           SDL_WriteIO(file, drive->data + start, P08_SECTOR_SIZE) ==
               P08_SECTOR_SIZE;
    }
  }
  return SDL_CloseIO(file) && ok;
}

/* Writes the changed disks and the setup memory back to their files */
static void save_changes(App *app) {
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    P08_Drive *drive = &app->p08.drives[i];
    if (drive->changed) {
      if (!save_sectors(drive, app->disk_paths[i])) {
        save_file(app, app->disk_paths[i], drive->data, drive->size);
      }
      P08_clear_changes(&app->p08, i);
    }
  }
  if (app->p08.setup_changed) {
    app->p08.setup_changed = false;
    if (app->setup_path) {
      save_file(app, app->setup_path, app->p08.setup, sizeof(app->p08.setup));
    }
  }
  app->save_timer = 0;
}

static void eject_disk(App *app, int drive) {
  save_changes(app);
  P08_eject_disk(&app->p08, drive);
  SDL_free(app->disk_paths[drive]);
  app->disk_paths[drive] = NULL;
}

/* Returns NULL or an error message */
static const char *insert_disk(App *app, int drive, const char *path) {
  static char message[512];

  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    const char *other = app->disk_paths[i];
    if (i != drive && other && SDL_strcmp(other, path) == 0) {
      return "This disk is already in another drive";
    }
  }
  save_changes(app); // It can be the disk that is already in the drive

  size_t size;
  uint8_t *data = SDL_LoadFile(path, &size);
  if (!data) {
    SDL_snprintf(message, sizeof(message), "Cannot open %s: %s", path,
                 SDL_GetError());
    return message;
  }

  /* A disk is write protected if its file is */
  SDL_IOStream *file = SDL_IOFromFile(path, "r+b");
  bool protected = !file;
  if (file) {
    SDL_CloseIO(file);
  }

  bool ok = P08_insert_disk(&app->p08, drive, data, size, protected);
  SDL_free(data);
  if (!ok) {
    SDL_snprintf(message, sizeof(message),
                 "%s is not a P08 %s image, its size must be %d bytes", path,
                 drive == P08_HARD_DRIVE ? "hard drive" : "disk",
                 (int)app->p08.drives[drive].size);
    return message;
  }
  SDL_free(app->disk_paths[drive]);
  app->disk_paths[drive] = SDL_strdup(path);
  return NULL;
}

/* The path of a file in the folder of the user, each model has its own. Returns
   NULL if there is no such folder. */
static char *user_file(const App *app, const char *name,
                       const char *extension) {
  char *path = NULL;
  char *folder = SDL_GetPrefPath("Poly Computer Systems", "P08");
  if (folder) {
    if (SDL_asprintf(&path, "%s%s%d.%s", folder, name, app->p08.model,
                     extension) < 0) {
      path = NULL;
    }
    SDL_free(folder);
  }
  return path;
}

/* Creates the hard drive if it does not exist. Returns NULL or an error
   message. */
static const char *load_hard_drive(App *app, const char *path) {
  static char message[512];

  char *file = path ? SDL_strdup(path) : user_file(app, "hard", "img");
  if (!file) {
    return "Cannot find the folder of the hard drive, use --hard";
  }

  const char *error = NULL;
  if (!SDL_GetPathInfo(file, NULL) &&
      !SDL_SaveFile(file, app->p08.hard_data, P08_HARD_SIZE)) {
    SDL_snprintf(message, sizeof(message), "Cannot create %s: %s", file,
                 SDL_GetError());
    error = message;
  }
  if (!error) {
    error = insert_disk(app, P08_HARD_DRIVE, file);
  }
  SDL_free(file);
  return error;
}

static void load_setup(App *app, const char *path) {
  app->setup_path = path ? SDL_strdup(path) : user_file(app, "setup", "bin");
  if (!app->setup_path) {
    return;
  }

  size_t size;
  uint8_t *data = SDL_LoadFile(app->setup_path, &size);
  if (data && size == sizeof(app->p08.setup)) {
    SDL_memcpy(app->p08.setup, data, size);
  }
  SDL_free(data);
}

SDL_AppResult SDL_AppInit(void **appstate, int argc, char *argv[]) {
  P08_Model model = P08_MODEL_2;
  const char *rom = NULL;
  const char *hard = NULL;
  const char *setup = NULL;
  const char *disks[P08_FLOPPY_COUNT] = {NULL};
  int disk_count = 0;

  for (int i = 1; i < argc; i++) {
    if (SDL_strcmp(argv[i], "--model") == 0 && i + 1 < argc) {
      int number = SDL_atoi(argv[++i]);
      if (number != 1 && number != 2) {
        print_usage();
        return SDL_APP_FAILURE;
      }
      model = number;
    } else if (SDL_strcmp(argv[i], "--rom") == 0 && i + 1 < argc) {
      rom = argv[++i];
    } else if (SDL_strcmp(argv[i], "--hard") == 0 && i + 1 < argc) {
      hard = argv[++i];
    } else if (SDL_strcmp(argv[i], "--setup") == 0 && i + 1 < argc) {
      setup = argv[++i];
    } else if (argv[i][0] != '-' && disk_count < P08_FLOPPY_COUNT) {
      disks[disk_count++] = argv[i];
    } else {
      print_usage();
      return SDL_strcmp(argv[i], "--help") == 0 ? SDL_APP_SUCCESS
                                                : SDL_APP_FAILURE;
    }
  }

  SDL_SetAppMetadata("Poly P08", "1.0", "com.polyreef.p08");
  if (!SDL_Init(SDL_INIT_VIDEO)) {
    return fail(NULL, SDL_GetError());
  }

  App *app = SDL_calloc(1, sizeof(App));
  if (!app) {
    return fail(NULL, "Out of memory");
  }
  *appstate = app;

  P08_init(&app->p08, model);

  char rom_path[1024];
  if (!rom) {
    const char *base = SDL_GetBasePath();
    SDL_snprintf(rom_path, sizeof(rom_path), "%s%s", base ? base : "",
                 ROM_FILE);
    rom = rom_path;
  }
  const char *error = load_rom(&app->p08, rom);
  for (int i = 0; i < disk_count && !error; i++) {
    error = insert_disk(app, i, disks[i]);
  }
  if (!error) {
    error = load_hard_drive(app, hard);
  }
  if (error) {
    return fail(NULL, error);
  }
  load_setup(app, setup);

  const char *title =
      model == P08_MODEL_2 ? "Poly P08 - Model 2" : "Poly P08 - Model 1";
  if (!SDL_CreateWindowAndRenderer(title, P08_WIDTH * 2, P08_HEIGHT * 2,
                                   SDL_WINDOW_RESIZABLE, &app->window,
                                   &app->renderer)) {
    return fail(NULL, SDL_GetError());
  }
  app->texture = SDL_CreateTexture(app->renderer, SDL_PIXELFORMAT_ARGB8888,
                                   SDL_TEXTUREACCESS_STREAMING, P08_WIDTH,
                                   P08_HEIGHT);
  if (!app->texture) {
    return fail(app->window, SDL_GetError());
  }
  SDL_SetTextureScaleMode(app->texture, SDL_SCALEMODE_NEAREST);
  SDL_SetRenderLogicalPresentation(app->renderer, P08_WIDTH, P08_HEIGHT,
                                   SDL_LOGICAL_PRESENTATION_LETTERBOX);
  SDL_StartTextInput(app->window);
  SDL_HideCursor(); // The programs draw their own

  app->next_frame = SDL_GetTicksNS();
  return SDL_APP_CONTINUE;
}

static uint8_t special_key(SDL_Keycode key) {
  if (key >= SDLK_F1 && key <= SDLK_F10) {
    return P08_KEY_F1 + (key - SDLK_F1);
  }

  switch (key) {
  case SDLK_BACKSPACE:
    return P08_KEY_BACKSPACE;
  case SDLK_TAB:
    return P08_KEY_TAB;
  case SDLK_RETURN:
  case SDLK_KP_ENTER:
    return P08_KEY_ENTER;
  case SDLK_ESCAPE:
    return P08_KEY_ESCAPE;
  case SDLK_DELETE:
    return P08_KEY_DELETE;
  case SDLK_UP:
    return P08_KEY_UP;
  case SDLK_DOWN:
    return P08_KEY_DOWN;
  case SDLK_LEFT:
    return P08_KEY_LEFT;
  case SDLK_RIGHT:
    return P08_KEY_RIGHT;
  case SDLK_HOME:
    return P08_KEY_HOME;
  case SDLK_END:
    return P08_KEY_END;
  case SDLK_PAGEUP:
    return P08_KEY_PAGE_UP;
  case SDLK_PAGEDOWN:
    return P08_KEY_PAGE_DOWN;
  default:
    return 0;
  }
}

static uint8_t mouse_button(uint8_t button) {
  switch (button) {
  case SDL_BUTTON_LEFT:
    return P08_BUTTON_LEFT;
  case SDL_BUTTON_RIGHT:
    return P08_BUTTON_RIGHT;
  default:
    return 0;
  }
}

/* The window is twice as detailed as the mouse of the P08 */
static void move_mouse(App *app, float x, float y, uint8_t buttons) {
  P08_set_mouse(&app->p08, (int)SDL_floorf(x / 2), (int)SDL_floorf(y / 2),
                buttons);
}

SDL_AppResult SDL_AppEvent(void *appstate, SDL_Event *event) {
  App *app = appstate;

  switch (event->type) {
  case SDL_EVENT_QUIT:
    return SDL_APP_SUCCESS;

  case SDL_EVENT_TEXT_INPUT:
    for (const char *c = event->text.text; *c; c++) {
      if (*c >= 0x20 && *c <= 0x7E) {
        P08_press_key(&app->p08, *c);
      }
    }
    break;

  case SDL_EVENT_DROP_FILE: {
    int drive = SDL_GetModState() & SDL_KMOD_SHIFT ? 1 : 0;
    const char *error = insert_disk(app, drive, event->drop.data);
    if (error) {
      fail(app->window, error);
    }
    break;
  }

  case SDL_EVENT_MOUSE_MOTION:
    SDL_ConvertEventToRenderCoordinates(app->renderer, event);
    move_mouse(app, event->motion.x, event->motion.y, app->p08.mouse_buttons);
    break;

  case SDL_EVENT_MOUSE_BUTTON_DOWN:
  case SDL_EVENT_MOUSE_BUTTON_UP: {
    SDL_ConvertEventToRenderCoordinates(app->renderer, event);
    uint8_t button = mouse_button(event->button.button);
    uint8_t buttons = app->p08.mouse_buttons;
    buttons = event->button.down ? buttons | button : buttons & ~button;
    move_mouse(app, event->button.x, event->button.y, buttons);
    break;
  }

  case SDL_EVENT_KEY_DOWN:
  case SDL_EVENT_KEY_UP: {
    uint8_t mods = 0;
    if (event->key.mod & SDL_KMOD_SHIFT) {
      mods |= P08_MOD_SHIFT;
    }
    if (event->key.mod & SDL_KMOD_CTRL) {
      mods |= P08_MOD_CONTROL;
    }
    if (event->key.mod & SDL_KMOD_ALT) {
      mods |= P08_MOD_ALT;
    }
    P08_set_mods(&app->p08, mods);

    if (event->type == SDL_EVENT_KEY_UP) {
      break;
    }
    if (event->key.key == SDLK_F12) {
      if (event->key.repeat) {
        break;
      }
      if (mods & P08_MOD_CONTROL) {
        eject_disk(app, 0);
        eject_disk(app, 1);
      } else if (mods & P08_MOD_SHIFT) {
        P08_power_cycle(&app->p08);
      } else {
        P08_reset(&app->p08);
      }
    } else if (event->key.key == SDLK_F11) {
      if (!event->key.repeat) {
        bool full = SDL_GetWindowFlags(app->window) & SDL_WINDOW_FULLSCREEN;
        SDL_SetWindowFullscreen(app->window, !full);
      }
    } else {
      uint8_t key = special_key(event->key.key);
      if (key) {
        P08_press_key(&app->p08, key);
      }
    }
    break;
  }

  default:
    break;
  }
  return SDL_APP_CONTINUE;
}

SDL_AppResult SDL_AppIterate(void *appstate) {
  App *app = appstate;
  const uint64_t frame_ns = SDL_NS_PER_SECOND / P08_FRAME_HZ;

  uint64_t now = SDL_GetTicksNS();
  if (now < app->next_frame) {
    SDL_DelayNS(app->next_frame - now);
    now = SDL_GetTicksNS();
  }
  /* After a long pause, continue from now instead of catching up */
  if (now > app->next_frame + MAX_LATE_FRAMES * frame_ns) {
    app->next_frame = now;
  }
  while (app->next_frame <= now) {
    P08_run_frame(&app->p08);
    app->next_frame += frame_ns;
  }

  bool changed = app->p08.setup_changed;
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    changed |= app->p08.drives[i].changed;
  }
  if (changed && ++app->save_timer >= SAVE_DELAY) {
    save_changes(app);
  }

  P08_render(&app->p08, app->pixels);
  SDL_UpdateTexture(app->texture, NULL, app->pixels,
                    P08_WIDTH * sizeof(uint32_t));
  SDL_RenderClear(app->renderer);
  SDL_RenderTexture(app->renderer, app->texture, NULL, NULL);
  SDL_RenderPresent(app->renderer);
  return SDL_APP_CONTINUE;
}

void SDL_AppQuit(void *appstate, SDL_AppResult result) {
  (void)result;

  App *app = appstate;
  if (app) {
    save_changes(app);
    for (int i = 0; i < P08_DRIVE_COUNT; i++) {
      SDL_free(app->disk_paths[i]);
    }
    SDL_free(app->setup_path);
    SDL_DestroyTexture(app->texture);
    SDL_DestroyRenderer(app->renderer);
    SDL_DestroyWindow(app->window);
    SDL_free(app);
  }
}
