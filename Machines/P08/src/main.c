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
| DESCRIPTION | Poly P08 emulator - window and keyboard (SDL3)                 |
+-------------+---------------------------------------------------------------*/

#define SDL_MAIN_USE_CALLBACKS 1
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include "p08.h"

#define ROM_FILE "auto.bin"
#define MAX_LATE_FRAMES 5

typedef struct App {
  SDL_Window *window;
  SDL_Renderer *renderer;
  SDL_Texture *texture;

  P08 p08;
  uint32_t pixels[P08_WIDTH * P08_HEIGHT];

  uint64_t next_frame; // In nanoseconds
} App;

static SDL_AppResult fail(SDL_Window *window, const char *message) {
  SDL_LogError(SDL_LOG_CATEGORY_APPLICATION, "%s", message);
  SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Poly P08", message, window);
  return SDL_APP_FAILURE;
}

static void print_usage(void) {
  SDL_Log("Usage: polyp08 [options] [program.bin]\n"
          "  --model 1    G020 graphics, 40K RAM\n"
          "  --model 2    G160 graphics, 168K RAM (default)\n"
          "  --rom FILE   Use another AUTO ROM\n"
          "The program is loaded to 0x2000, start it with the RUN command.\n"
          "F11: Full screen   F12: Reset");
}

/* Loads the AUTO ROM or a program, returns NULL or an error message */
static const char *load_file(P08 *p08, const char *path, bool rom) {
  static char message[512];

  size_t size;
  uint8_t *data = SDL_LoadFile(path, &size);
  if (!data) {
    SDL_snprintf(message, sizeof(message), "Cannot open %s: %s", path,
                 SDL_GetError());
    return message;
  }

  bool ok = rom ? P08_load_rom(p08, data, size)
                : P08_load_program(p08, data, size);
  SDL_free(data);
  if (!ok) {
    SDL_snprintf(message, sizeof(message), "%s is too big", path);
    return message;
  }
  return NULL;
}

SDL_AppResult SDL_AppInit(void **appstate, int argc, char *argv[]) {
  P08_Model model = P08_MODEL_2;
  const char *rom = NULL;
  const char *program = NULL;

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
    } else if (argv[i][0] != '-' && !program) {
      program = argv[i];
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
  const char *error = load_file(&app->p08, rom, true);
  if (!error && program) {
    error = load_file(&app->p08, program, false);
  }
  if (error) {
    return fail(NULL, error);
  }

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
      if (!event->key.repeat) {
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
    SDL_DestroyTexture(app->texture);
    SDL_DestroyRenderer(app->renderer);
    SDL_DestroyWindow(app->window);
    SDL_free(app);
  }
}
