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

#include "fs08.h"
#include "gui.h"
#include "p08.h"
#include "print.h"
#include "version.h"

#define ROM_FILE "AUTO.R08"

/* The first one is in drive A the first time */
static const struct {
  const char *file, *name;
} system_disks[GUI_SYSTEM_DISK_COUNT] = {
    {"Disks/DOS08.K08", "DOS08 disk"},
    {"Disks/Desk08.K08", "Desk08 disk"},
    {"Disks/Desk08 apps.K08", "Desk08 apps disk"},
    {"Disks/Office08.K08", "Office08 disk"},
    {"Disks/Studio08.K08", "Studio08 disk"},
    {"Disks/Studio08 library.K08", "Studio08 library disk"},
};
#define MAX_LATE_FRAMES 5
#define LIGHT_TIME 6  // Frames, a disk command is often shorter than one
#define SAVE_DELAY 60 // Frames between a change and saving it

/* The sound that waits for the speaker, in samples */
#define SOUND_DELAY (P08_SOUND_HZ / 20)
#define SOUND_LIMIT (P08_SOUND_HZ / 5)

typedef struct App {
  SDL_Window *window;
  SDL_Renderer *renderer;
  SDL_Texture *texture;
  Gui gui;

  P08 p08;
  uint32_t pixels[P08_WIDTH * P08_HEIGHT];
  bool on;
  bool paused;

  uint64_t next_frame; // In nanoseconds

  SDL_FRect screen; // Place of the P08 in the window
  float mouse_x;
  float mouse_y;
  bool cursor_hidden;

  SDL_AudioStream *audio; // NULL if there is no sound
  int volume;             // 0 - GUI_VOLUME_MAX

  /* From the command line, or NULL */
  const char *rom;
  const char *hard;
  const char *setup;
  const char *print; // Folder for the printed documents

  Print printed; // Pages of the document that is printed now

  char *system_disks[GUI_SYSTEM_DISK_COUNT]; // NULL if it is missing
  char *disk_paths[P08_DRIVE_COUNT];
  int lights[P08_DRIVE_COUNT]; // Frames until they are turned off
  char *setup_path;
  int save_timer;

  char *config_path;
  char *folder; // Where the last disk was chosen
  char *recent[GUI_RECENT_COUNT];
  uint32_t dialog_event; // Sent when a file was chosen
} App;

/* The answer of a file window */
typedef struct Dialog {
  App *app;
  int drive;
  bool new_disk;
  char *path;
  char *error;
} Dialog;

static SDL_AppResult fail(SDL_Window *window, const char *message) {
  SDL_LogError(SDL_LOG_CATEGORY_APPLICATION, "%s", message);
  SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Poly P08", message, window);
  return SDL_APP_FAILURE;
}

static void print_usage(void) {
  SDL_Log("Poly P08 " POLY_VERSION "\n"
          "Usage: polyp08 [options] [A.K08] [B.K08]\n"
          "  --model 1    G020 graphics, 40K RAM\n"
          "  --model 2    G160 graphics, 168K RAM (default)\n"
          "  --rom FILE   Use another AUTO ROM\n"
          "  --hard FILE  Use another hard drive, a new file is empty\n"
          "  --setup FILE Keep the setup memory in another file\n"
          "  --print FOLDER Save the printed documents there\n"
          "  --mute       No sound\n"
          "  --config FILE Keep the settings of the emulator in another file\n"
          "The images are the disks in drive A and B. Everything is also in\n"
          "the toolbar. Without options, the last model and disks are used.");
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
  char *copy = SDL_strdup(path); // It can be the same as the old one
  SDL_free(app->disk_paths[drive]);
  app->disk_paths[drive] = copy;
  return NULL;
}

/* The path of a file in the folder of the user, each model has its own. Returns
   NULL if there is no such folder. */
static char *user_file(const App *app, const char *name,
                       const char *extension) {
  char *path = NULL;
  char *folder = SDL_GetPrefPath("Poly Computer Systems", "P08");
  if (folder) {
    if (SDL_asprintf(&path, "%s%s %d.%s", folder, name, app->p08.model,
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

  char *file = path ? SDL_strdup(path) : user_file(app, "Hard drive", "K08");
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
  SDL_free(app->setup_path);
  app->setup_path = path ? SDL_strdup(path) : user_file(app, "Setup", "U08");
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

/* The computer also works without sound */
static void open_audio(App *app) {
  const SDL_AudioSpec spec = {SDL_AUDIO_S16, 1, P08_SOUND_HZ};
  if (SDL_InitSubSystem(SDL_INIT_AUDIO)) {
    app->audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
                                           &spec, NULL, NULL);
  }
  if (!app->audio) {
    SDL_Log("No sound: %s", SDL_GetError());
    return;
  }
  SDL_ResumeAudioStreamDevice(app->audio);
}

static void set_volume(App *app, int volume) {
  app->volume = SDL_clamp(volume, 0, GUI_VOLUME_MAX);
  if (app->audio) {
    SDL_SetAudioStreamGain(app->audio, (float)app->volume / GUI_VOLUME_MAX);
  }
}

/* The clocks of the window and the speaker are not exactly the same. The speed
   changes a little to keep the same amount of sound waiting. */
static void play_sound(App *app) {
  static const int16_t silence[SOUND_DELAY];
  const int sample_size = sizeof(app->p08.sound[0]);

  int waiting = SDL_GetAudioStreamQueued(app->audio) / sample_size;
  if (waiting > SOUND_LIMIT) {
    SDL_ClearAudioStream(app->audio);
    waiting = 0;
  }
  if (waiting == 0) {
    SDL_PutAudioStreamData(app->audio, silence, sizeof(silence));
    waiting = SOUND_DELAY;
  }
  float difference = (float)(waiting - SOUND_DELAY) / SOUND_DELAY;
  SDL_SetAudioStreamFrequencyRatio(
      app->audio, 1.0f + 0.005f * SDL_clamp(difference, -1.0f, 1.0f));
  SDL_PutAudioStreamData(app->audio, app->p08.sound,
                         app->p08.sound_count * sample_size);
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

/*----------------------------------- Files ----------------------------------*/

static const char *file_name(const char *path) {
  const char *name = path;
  for (; *path; path++) {
    if (*path == '/' || *path == '\\') {
      name = path + 1;
    }
  }
  return name;
}

/* The folder can be different the next time */
static char *full_path(const char *path) {
  char *full = NULL;
  bool relative = path[0] != '/' && path[0] != '\\' && !SDL_strchr(path, ':');
  char *folder = relative ? SDL_GetCurrentDirectory() : NULL;
  if (folder && SDL_asprintf(&full, "%s%s", folder, path) < 0) {
    full = NULL;
  }
  SDL_free(folder);
  return full ? full : SDL_strdup(path);
}

static void save_config(const App *app) {
  SDL_IOStream *file =
      app->config_path ? SDL_IOFromFile(app->config_path, "wb") : NULL;
  if (!file) {
    return;
  }
  SDL_IOprintf(file, "model=%d\nvolume=%d\n", app->p08.model, app->volume);
  for (int i = 0; i < P08_FLOPPY_COUNT; i++) {
    if (app->disk_paths[i]) {
      SDL_IOprintf(file, "disk_%c=%s\n", 'a' + i, app->disk_paths[i]);
    }
  }
  if (app->folder) {
    SDL_IOprintf(file, "folder=%s\n", app->folder);
  }
  for (int i = 0; i < GUI_RECENT_COUNT && app->recent[i]; i++) {
    SDL_IOprintf(file, "recent=%s\n", app->recent[i]);
  }
  SDL_CloseIO(file);
}

/* Returns false if there is no such file. The disks are only stored in
   disks. */
static bool load_config(App *app, int *model, char *disks[P08_FLOPPY_COUNT]) {
  char *data = app->config_path ? SDL_LoadFile(app->config_path, NULL) : NULL;
  if (!data) {
    return false;
  }

  int recent_count = 0;
  char *rest = NULL;
  for (char *line = SDL_strtok_r(data, "\r\n", &rest); line;
       line = SDL_strtok_r(NULL, "\r\n", &rest)) {
    char *value = SDL_strchr(line, '=');
    if (!value) {
      continue;
    }
    *value++ = '\0';
    if (SDL_strcmp(line, "model") == 0) {
      *model = SDL_atoi(value) == 1 ? P08_MODEL_1 : P08_MODEL_2;
    } else if (SDL_strcmp(line, "volume") == 0) {
      app->volume = SDL_clamp(SDL_atoi(value), 0, GUI_VOLUME_MAX);
    } else if (SDL_strcmp(line, "disk_a") == 0 && !disks[0]) {
      disks[0] = SDL_strdup(value);
    } else if (SDL_strcmp(line, "disk_b") == 0 && !disks[1]) {
      disks[1] = SDL_strdup(value);
    } else if (SDL_strcmp(line, "folder") == 0 && !app->folder) {
      app->folder = SDL_strdup(value);
    } else if (SDL_strcmp(line, "recent") == 0 &&
               recent_count < GUI_RECENT_COUNT) {
      app->recent[recent_count++] = SDL_strdup(value);
    }
  }
  SDL_free(data);
  return true;
}

/* Moves the disk to the start of the list */
static void add_recent(App *app, const char *path) {
  for (int i = 0; i < GUI_SYSTEM_DISK_COUNT; i++) {
    if (app->system_disks[i] && SDL_strcmp(path, app->system_disks[i]) == 0) {
      return; /* It is always in the menu */
    }
  }
  int place = 0;
  while (place < GUI_RECENT_COUNT - 1 && app->recent[place] &&
         SDL_strcmp(app->recent[place], path) != 0) {
    place++;
  }
  char *copy = SDL_strdup(path);
  SDL_free(app->recent[place]);
  for (; place > 0; place--) {
    app->recent[place] = app->recent[place - 1];
  }
  app->recent[0] = copy;
}

static void remove_recent(App *app, int place) {
  SDL_free(app->recent[place]);
  for (; place < GUI_RECENT_COUNT - 1; place++) {
    app->recent[place] = app->recent[place + 1];
  }
  app->recent[GUI_RECENT_COUNT - 1] = NULL;
}

/* Inserts the disk that the user has chosen, returns false if it is not
   possible */
static bool use_disk(App *app, int drive, const char *chosen) {
  char *path = full_path(chosen);
  const char *error = insert_disk(app, drive, path);
  if (error) {
    fail(app->window, error);
  } else {
    add_recent(app, path);
    save_config(app);
  }
  SDL_free(path);
  return !error;
}

static void make_disk(App *app, int drive, const char *chosen) {
  static uint8_t data[P08_DISK_SIZE];
  const char *name = file_name(chosen);
  const char *dot = SDL_strrchr(name, '.');
  bool has_extension = dot && SDL_strcasecmp(dot, ".K08") == 0;
  char *path;
  if (SDL_asprintf(&path, "%s%s", chosen, has_extension ? "" : ".K08") < 0) {
    return;
  }

  /* The file window has only asked about the name without the extension */
  const char *error = NULL;
  if (!has_extension && SDL_GetPathInfo(path, NULL)) {
    error = "There is already a file with this name";
  }
  for (int i = 0; i < P08_DRIVE_COUNT && !error; i++) {
    if (app->disk_paths[i] && SDL_strcmp(app->disk_paths[i], path) == 0) {
      error = "This disk is in a drive, eject it first";
    }
  }
  if (!error && (FS08_format(data, sizeof(data), "Disk") != FS08_OK ||
                 !SDL_SaveFile(path, data, sizeof(data)))) {
    error = SDL_GetError();
  }
  if (error) {
    fail(app->window, error);
  } else {
    use_disk(app, drive, path);
  }
  SDL_free(path);
}

/* This can run on another thread */
static void SDLCALL dialog_closed(void *userdata, const char *const *files,
                                  int filter) {
  (void)filter;
  Dialog *dialog = userdata;
  if (!files) {
    dialog->error = SDL_strdup(SDL_GetError());
  } else if (files[0]) {
    dialog->path = SDL_strdup(files[0]);
  }
  SDL_Event event;
  SDL_zero(event);
  event.type = dialog->app->dialog_event;
  event.user.data1 = dialog;
  SDL_PushEvent(&event);
}

static void open_dialog(App *app, int drive, bool new_disk) {
  static const SDL_DialogFileFilter filters[] = {{"P08 disks", "K08;k08"},
                                                 {"All files", "*"}};
  Dialog *dialog = SDL_calloc(1, sizeof(Dialog));
  if (!dialog) {
    return;
  }
  dialog->app = app;
  dialog->drive = drive;
  dialog->new_disk = new_disk;
  if (new_disk) {
    char *path = NULL;
    if (SDL_asprintf(&path, "%sNew disk.K08", app->folder ? app->folder : "") <
        0) {
      path = NULL;
    }
    SDL_ShowSaveFileDialog(dialog_closed, dialog, app->window, filters,
                           SDL_arraysize(filters), path);
    SDL_free(path);
  } else {
    SDL_ShowOpenFileDialog(dialog_closed, dialog, app->window, filters,
                           SDL_arraysize(filters), app->folder, false);
  }
}

static void finish_dialog(App *app, Dialog *dialog) {
  if (dialog->error) {
    fail(app->window, dialog->error);
  } else if (dialog->path) {
    size_t length = file_name(dialog->path) - dialog->path;
    SDL_free(app->folder);
    app->folder = SDL_strndup(dialog->path, length);
    if (dialog->new_disk) {
      make_disk(app, dialog->drive, dialog->path);
    } else {
      use_disk(app, dialog->drive, dialog->path);
    }
  }
  SDL_free(dialog->path);
  SDL_free(dialog->error);
  SDL_free(dialog);
}

/* The name of a new file in the folder with this extension, false if the time
   is not known */
static bool new_file_name(char *path, size_t size, const char *folder,
                          const char *name, const char *extension) {
  SDL_Time now;
  SDL_DateTime date;
  if (!SDL_GetCurrentTime(&now) || !SDL_TimeToDateTime(now, &date, true)) {
    return false;
  }
  SDL_snprintf(path, size, "%s%s %04d-%02d-%02d %02d-%02d-%02d.%s", folder,
               name, date.year, date.month, date.day, date.hour, date.minute,
               date.second, extension);
  for (int i = 2; SDL_GetPathInfo(path, NULL) && i < 100; i++) {
    SDL_snprintf(path, size, "%s%s %04d-%02d-%02d %02d-%02d-%02d (%d).%s",
                 folder, name, date.year, date.month, date.day, date.hour,
                 date.minute, date.second, i, extension);
  }
  return true;
}

/* The pages from the printer are one PDF */
static void save_printed(App *app) {
  if (app->printed.page_count == 0) {
    return;
  }
  char folder[900];
  const char *user = SDL_GetUserFolder(SDL_FOLDER_DOCUMENTS);
  if (!user) {
    user = SDL_GetUserFolder(SDL_FOLDER_HOME);
  }
  if (app->print) {
    SDL_snprintf(folder, sizeof(folder), "%s/", app->print);
  } else {
    SDL_strlcpy(folder, user ? user : "", sizeof(folder));
  }
  char path[1024];
  bool ok =
      new_file_name(path, sizeof(path), folder, "Poly P08 print", "pdf") &&
      Print_save(&app->printed, path);
  char message[128];
  SDL_snprintf(message, sizeof(message),
               ok ? "Printed to %s: %s" : "Cannot save the printed pages",
               app->print ? "a file" : "Documents", ok ? file_name(path) : "");
  Gui_notify(&app->gui, message);
  Print_clear(&app->printed);
}

static void take_pages(App *app) {
  if (app->p08.page_printed) {
    app->p08.page_printed = false;
    if (!Print_add(&app->printed, app->p08.printed_page)) {
      Gui_notify(&app->gui, "Not enough memory for the printed page");
    }
  }
  if (app->p08.document_printed) {
    app->p08.document_printed = false;
    save_printed(app);
  }
}

static void save_picture(App *app) {
  SDL_Time now;
  SDL_DateTime date;
  if (!SDL_GetCurrentTime(&now) || !SDL_TimeToDateTime(now, &date, true)) {
    return;
  }
  const char *pictures = SDL_GetUserFolder(SDL_FOLDER_PICTURES);
  if (!pictures) {
    pictures = SDL_GetUserFolder(SDL_FOLDER_HOME);
  }
#if SDL_VERSION_ATLEAST(3, 4, 0)
  const char *extension = "png";
#else
  const char *extension = "bmp";
#endif
  char path[1024];
  SDL_snprintf(path, sizeof(path),
               "%sPoly P08 %04d-%02d-%02d %02d-%02d-%02d.%s",
               pictures ? pictures : "", date.year, date.month, date.day,
               date.hour, date.minute, date.second, extension);

  P08_render(&app->p08, app->pixels);
  SDL_Surface *surface =
      SDL_CreateSurfaceFrom(P08_WIDTH, P08_HEIGHT, SDL_PIXELFORMAT_XRGB8888,
                            app->pixels, P08_WIDTH * sizeof(uint32_t));
#if SDL_VERSION_ATLEAST(3, 4, 0)
  bool ok = surface && SDL_SavePNG(surface, path);
#else
  bool ok = surface && SDL_SaveBMP(surface, path);
#endif
  SDL_DestroySurface(surface);

  char message[128];
  SDL_snprintf(message, sizeof(message),
               ok ? "Saved in Pictures: %s" : "Cannot save the picture: %s",
               ok ? file_name(path) : SDL_GetError());
  Gui_notify(&app->gui, message);
}

/*--------------------------------- The machine ------------------------------*/

/* A new computer with the same floppy disks. Returns NULL or an error
   message. */
static const char *start_machine(App *app, P08_Model model) {
  save_changes(app);
  P08_init(&app->p08, model);
  SDL_free(app->disk_paths[P08_HARD_DRIVE]);
  app->disk_paths[P08_HARD_DRIVE] = NULL;

  const char *error = load_rom(&app->p08, app->rom);
  for (int i = 0; i < P08_FLOPPY_COUNT && !error; i++) {
    if (app->disk_paths[i]) {
      error = insert_disk(app, i, app->disk_paths[i]);
    }
  }
  if (!error) {
    error = load_hard_drive(app, app->hard);
  }
  load_setup(app, app->setup);
  app->on = true;
  app->paused = false;
  return error;
}

static void set_title(App *app) {
  SDL_SetWindowTitle(app->window, app->p08.model == P08_MODEL_2
                                      ? "Poly P08 - Model 2"
                                      : "Poly P08 - Model 1");
}

static void set_power(App *app, bool on) {
  save_changes(app);
  if (on) {
    P08_power_cycle(&app->p08);
  }
  app->on = on;
  app->paused = false;
}

static void toggle_full_screen(App *app) {
  bool full = SDL_GetWindowFlags(app->window) & SDL_WINDOW_FULLSCREEN;
  SDL_SetWindowFullscreen(app->window, !full);
  if (!full) {
    Gui_notify(&app->gui, "F11: Back to the window");
  }
}

static void do_action(App *app, GuiAction action) {
  switch (action.command) {
  case GUI_POWER:
    set_power(app, !app->on);
    break;
  case GUI_RESET:
    P08_reset(&app->p08);
    app->paused = false;
    break;
  case GUI_PAUSE:
    app->paused = !app->paused;
    break;
  case GUI_INSERT:
    open_dialog(app, action.value, false);
    break;
  case GUI_NEW_DISK:
    open_dialog(app, action.value, true);
    break;
  case GUI_SYSTEM_DISK:
    use_disk(app, action.value, app->system_disks[action.number]);
    break;
  case GUI_RECENT:
    if (!SDL_GetPathInfo(app->recent[action.number], NULL)) {
      fail(app->window, "This disk does not exist any more");
      remove_recent(app, action.number);
      save_config(app);
    } else {
      use_disk(app, action.value, app->recent[action.number]);
    }
    break;
  case GUI_EJECT:
    eject_disk(app, action.value);
    save_config(app);
    break;
  case GUI_MODEL:
    if (action.value != (int)app->p08.model) {
      const char *error = start_machine(app, action.value);
      if (error) {
        fail(app->window, error);
      }
      set_title(app);
      save_config(app);
    }
    break;
  case GUI_VOLUME:
    set_volume(app, action.value);
    save_config(app);
    break;
  case GUI_PICTURE:
    save_picture(app);
    break;
  case GUI_FULL_SCREEN:
    toggle_full_screen(app);
    break;
  default:
    break;
  }
}

/*---------------------------------- Window ----------------------------------*/

static void update_gui(App *app) {
  GuiState *state = &app->gui.state;
  state->on = app->on;
  state->paused = app->paused;
  state->model = app->p08.model;
  state->audio = app->audio != NULL;
  state->volume = app->volume;
  for (int i = 0; i < GUI_SYSTEM_DISK_COUNT; i++) {
    state->system_disks[i] = app->system_disks[i] ? system_disks[i].name : NULL;
  }
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    const P08_Drive *drive = &app->p08.drives[i];
    const char *path = drive->inserted ? app->disk_paths[i] : NULL;
    SDL_strlcpy(state->drives[i].name, path ? file_name(path) : "",
                GUI_TEXT_SIZE);
    state->drives[i].protected = drive->protected;
    state->drives[i].busy = app->on && app->lights[i] > 0;
  }
  state->recent_count = 0;
  for (int i = 0; i < GUI_RECENT_COUNT && app->recent[i]; i++) {
    SDL_strlcpy(state->recent[i], file_name(app->recent[i]), GUI_TEXT_SIZE);
    state->recent_count++;
  }
}

/* The toolbar is at the top, the screen of the P08 is as big as possible */
static void place_screen(App *app) {
  int width = 0;
  int height = 0;
  SDL_GetRenderOutputSize(app->renderer, &width, &height);
  bool full = SDL_GetWindowFlags(app->window) & SDL_WINDOW_FULLSCREEN;
  int bar = Gui_layout(&app->gui, width, height, full);
  float scale =
      SDL_min((float)width / P08_WIDTH, (float)(height - bar) / P08_HEIGHT);
  scale = SDL_max(scale, 0.1f);
  app->screen.w = SDL_floorf(P08_WIDTH * scale);
  app->screen.h = SDL_floorf(P08_HEIGHT * scale);
  app->screen.x = SDL_floorf((width - app->screen.w) / 2);
  app->screen.y = bar + SDL_floorf((height - bar - app->screen.h) / 2);
}

/* The programs of the P08 draw their own pointer */
static void update_cursor(App *app) {
  const SDL_FPoint mouse = {app->mouse_x, app->mouse_y};
  bool hide = app->on && !app->paused && app->gui.menu == GUI_NO_BUTTON &&
              SDL_PointInRectFloat(&mouse, &app->screen) &&
              !Gui_contains(&app->gui, mouse.x, mouse.y);
  if (hide != app->cursor_hidden) {
    app->cursor_hidden = hide;
    if (hide) {
      SDL_HideCursor();
    } else {
      SDL_ShowCursor();
    }
  }
}

/* Twice as big as the screen if there is enough space, or the same size */
static bool open_window(App *app) {
  int scale = 2;
  SDL_Rect usable;
  if (SDL_GetDisplayUsableBounds(SDL_GetPrimaryDisplay(), &usable) &&
      (usable.w < P08_WIDTH * 2 ||
       usable.h < P08_HEIGHT * 2 + GUI_BAR_HEIGHT + 40)) {
    scale = 1;
  }
  if (!SDL_CreateWindowAndRenderer(
          "Poly P08", P08_WIDTH * scale, P08_HEIGHT * scale + GUI_BAR_HEIGHT,
          SDL_WINDOW_RESIZABLE, &app->window, &app->renderer)) {
    return false;
  }
  SDL_SetWindowMinimumSize(app->window, 480, 300 + GUI_BAR_HEIGHT);
  set_title(app);

  app->texture =
      SDL_CreateTexture(app->renderer, SDL_PIXELFORMAT_ARGB8888,
                        SDL_TEXTUREACCESS_STREAMING, P08_WIDTH, P08_HEIGHT);
  if (!app->texture || !Gui_init(&app->gui, app->renderer)) {
    return false;
  }
#if SDL_VERSION_ATLEAST(3, 4, 0)
  SDL_SetTextureScaleMode(app->texture, SDL_SCALEMODE_PIXELART);
#else
  SDL_SetTextureScaleMode(app->texture, SDL_SCALEMODE_NEAREST);
#endif
  SDL_StartTextInput(app->window);
  update_gui(app);
  place_screen(app);
  return true;
}

static bool has_system(const P08_Drive *drive) {
  return drive->inserted && drive->data[0x1FE] == 0x50 &&
         drive->data[0x1FF] == 0x08;
}

SDL_AppResult SDL_AppInit(void **appstate, int argc, char *argv[]) {
  int chosen_model = 0;
  const char *rom = NULL;
  const char *hard = NULL;
  const char *setup = NULL;
  const char *config = NULL;
  bool mute = false;
  const char *print = NULL;
  const char *disks[P08_FLOPPY_COUNT] = {NULL};
  int disk_count = 0;

  for (int i = 1; i < argc; i++) {
    if (SDL_strcmp(argv[i], "--model") == 0 && i + 1 < argc) {
      chosen_model = SDL_atoi(argv[++i]);
      if (chosen_model != 1 && chosen_model != 2) {
        print_usage();
        return SDL_APP_FAILURE;
      }
    } else if (SDL_strcmp(argv[i], "--rom") == 0 && i + 1 < argc) {
      rom = argv[++i];
    } else if (SDL_strcmp(argv[i], "--hard") == 0 && i + 1 < argc) {
      hard = argv[++i];
    } else if (SDL_strcmp(argv[i], "--setup") == 0 && i + 1 < argc) {
      setup = argv[++i];
    } else if (SDL_strcmp(argv[i], "--config") == 0 && i + 1 < argc) {
      config = argv[++i];
    } else if (SDL_strcmp(argv[i], "--print") == 0 && i + 1 < argc) {
      print = argv[++i];
    } else if (SDL_strcmp(argv[i], "--mute") == 0) {
      mute = true;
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
  app->volume = GUI_VOLUME_MAX;
  app->hard = hard;
  app->setup = setup;
  app->print = print;
  app->dialog_event = SDL_RegisterEvents(1);

  /* These files are next to the emulator */
  static char rom_path[1024];
  const char *base = SDL_GetBasePath();
  SDL_snprintf(rom_path, sizeof(rom_path), "%s%s", base ? base : "", ROM_FILE);
  app->rom = rom ? rom : rom_path;
  for (int i = 0; i < GUI_SYSTEM_DISK_COUNT; i++) {
    char **path = &app->system_disks[i];
    if (SDL_asprintf(path, "%s%s", base ? base : "", system_disks[i].file) <
        0) {
      *path = NULL;
    } else if (!SDL_GetPathInfo(*path, NULL)) {
      SDL_free(*path);
      *path = NULL;
    }
  }

  /* Like the last time, but the command line is more important */
  if (config) {
    app->config_path = SDL_strdup(config);
  } else {
    char *folder = SDL_GetPrefPath("Poly Computer Systems", "P08");
    if (folder &&
        SDL_asprintf(&app->config_path, "%sEmulator.Z08", folder) < 0) {
      app->config_path = NULL;
    }
    SDL_free(folder);
  }
  int model = P08_MODEL_2;
  char *last_disks[P08_FLOPPY_COUNT] = {NULL};
  bool first_time = !load_config(app, &model, last_disks);
  const char *error = start_machine(app, chosen_model ? chosen_model : model);
  for (int i = 0; i < P08_FLOPPY_COUNT; i++) {
    if (disks[i] && !error) {
      char *path = full_path(disks[i]);
      error = insert_disk(app, i, path);
      if (!error) {
        add_recent(app, path);
      }
      SDL_free(path);
    } else if (disk_count == 0 && last_disks[i]) {
      insert_disk(app, i, last_disks[i]); /* It is not a problem if it fails */
    }
    SDL_free(last_disks[i]);
  }
  if (error) {
    return fail(NULL, error);
  }
  if (first_time && disk_count == 0 && app->system_disks[0] &&
      !has_system(&app->p08.drives[P08_HARD_DRIVE])) {
    insert_disk(app, 0, app->system_disks[0]);
  }

  if (!open_window(app)) {
    return fail(app->window, SDL_GetError());
  }
  if (!mute) {
    open_audio(app);
  }
  set_volume(app, app->volume);
  save_config(app);

  app->next_frame = SDL_GetTicksNS();
  return SDL_APP_CONTINUE;
}

static void move_mouse(App *app, float x, float y, uint8_t buttons) {
  app->mouse_x = x;
  app->mouse_y = y;
  x = (x - app->screen.x) * P08_MOUSE_WIDTH / app->screen.w;
  y = (y - app->screen.y) * P08_MOUSE_HEIGHT / app->screen.h;
  P08_set_mouse(&app->p08, (int)SDL_floorf(x), (int)SDL_floorf(y), buttons);
}

static void press_key(App *app, const SDL_KeyboardEvent *event, uint8_t mods) {
  if (event->key == SDLK_F12) {
    if (event->repeat) {
      return;
    }
    if (mods & P08_MOD_CONTROL) {
      eject_disk(app, 0);
      eject_disk(app, 1);
      save_config(app);
    } else if (mods & P08_MOD_SHIFT) {
      set_power(app, true);
    } else if (app->on) {
      do_action(app, (GuiAction){GUI_RESET, 0, 0});
    }
  } else if (event->key == SDLK_F11) {
    if (!event->repeat) {
      toggle_full_screen(app);
    }
  } else if (app->on && !app->paused) {
    uint8_t key = special_key(event->key);
    if ((mods & P08_MOD_CONTROL) && !(mods & P08_MOD_ALT) &&
        event->key >= SDLK_A && event->key <= SDLK_Z) {
      key = event->key - SDLK_A + 1;
    }
    if (key) {
      P08_press_key(&app->p08, key);
    }
  }
}

SDL_AppResult SDL_AppEvent(void *appstate, SDL_Event *event) {
  App *app = appstate;
  if (event->type == app->dialog_event) {
    finish_dialog(app, event->user.data1);
    return SDL_APP_CONTINUE;
  }

  /* From here, the positions are in the pixels of the window */
  SDL_ConvertEventToRenderCoordinates(app->renderer, event);
  GuiAction action;
  bool used = Gui_event(&app->gui, event, &action);
  do_action(app, action);

  switch (event->type) {
  case SDL_EVENT_QUIT:
    return SDL_APP_SUCCESS;

  case SDL_EVENT_TEXT_INPUT:
    for (const char *c = event->text.text;
         *c && !used && app->on && !app->paused; c++) {
      if (*c >= 0x20 && *c <= 0x7E) {
        P08_press_key(&app->p08, *c);
      }
    }
    break;

  case SDL_EVENT_DROP_FILE: {
    const SDL_FPoint place = {event->drop.x, event->drop.y};
    bool drive_b =
        SDL_GetModState() & SDL_KMOD_SHIFT ||
        (!app->gui.hidden &&
         SDL_PointInRectFloat(&place, &app->gui.buttons[GUI_BUTTON_DRIVE_B]));
    use_disk(app, drive_b ? 1 : 0, event->drop.data);
    break;
  }

  case SDL_EVENT_MOUSE_MOTION:
    /* Also over the toolbar: the pointer stops at the edge */
    move_mouse(app, event->motion.x, event->motion.y, app->p08.mouse_buttons);
    break;

  case SDL_EVENT_MOUSE_BUTTON_DOWN:
  case SDL_EVENT_MOUSE_BUTTON_UP: {
    uint8_t button = mouse_button(event->button.button);
    uint8_t buttons = app->p08.mouse_buttons;
    if (!event->button.down) {
      buttons &= ~button; /* Always, or it could stay pressed */
    } else if (!used) {
      buttons |= button;
    }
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
    if (event->type == SDL_EVENT_KEY_DOWN && !used) {
      press_key(app, &event->key, mods);
    }
    break;
  }

  default:
    break;
  }
  return SDL_APP_CONTINUE;
}

static void run_frame(App *app) {
  P08_run_frame(&app->p08);
  take_pages(app);
  if (app->audio) {
    play_sound(app);
  }
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    if (app->p08.disk_command && app->p08.disk_drive == i) {
      app->lights[i] = LIGHT_TIME;
    } else if (app->lights[i] > 0) {
      app->lights[i]--;
    }
  }
}

static void draw(App *app) {
  update_gui(app);
  place_screen(app);
  update_cursor(app);

  SDL_SetRenderDrawColor(app->renderer, 0, 0, 0, 0xFF);
  SDL_RenderClear(app->renderer);
  if (app->on) {
    P08_render(&app->p08, app->pixels);
    SDL_UpdateTexture(app->texture, NULL, app->pixels,
                      P08_WIDTH * sizeof(uint32_t));
    uint8_t light = app->paused ? 0x70 : 0xFF;
    SDL_SetTextureColorMod(app->texture, light, light, light);
    SDL_RenderTexture(app->renderer, app->texture, NULL, &app->screen);
  }
  Gui_draw(&app->gui);
  SDL_RenderPresent(app->renderer);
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
    if (app->on && !app->paused) {
      run_frame(app);
    }
    app->next_frame += frame_ns;
  }

  bool changed = app->p08.setup_changed;
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    changed |= app->p08.drives[i].changed;
  }
  if (changed && ++app->save_timer >= SAVE_DELAY) {
    save_changes(app);
  }

  draw(app);
  return SDL_APP_CONTINUE;
}

void SDL_AppQuit(void *appstate, SDL_AppResult result) {
  (void)result;

  App *app = appstate;
  if (app) {
    save_changes(app);
    save_printed(app); /* If the document was not complete */
    for (int i = 0; i < P08_DRIVE_COUNT; i++) {
      SDL_free(app->disk_paths[i]);
    }
    for (int i = 0; i < GUI_RECENT_COUNT; i++) {
      SDL_free(app->recent[i]);
    }
    for (int i = 0; i < GUI_SYSTEM_DISK_COUNT; i++) {
      SDL_free(app->system_disks[i]);
    }
    SDL_free(app->folder);
    SDL_free(app->config_path);
    SDL_free(app->setup_path);
    SDL_DestroyAudioStream(app->audio);
    Gui_free(&app->gui);
    SDL_DestroyTexture(app->texture);
    SDL_DestroyRenderer(app->renderer);
    SDL_DestroyWindow(app->window);
    SDL_free(app);
  }
}
