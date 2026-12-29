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
| FILE        | gui.c                                                          |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - toolbar and menus                          |
+-------------+---------------------------------------------------------------*/

#include "gui.h"

#include "g160_font.h"

#define CHAR_WIDTH 8
#define CHAR_HEIGHT 16
#define CHAR_COUNT 128
#define ICON_SIZE 16
#define PADDING 7
#define ITEM_HEIGHT 24
#define LINE_HEIGHT 9
#define NOTICE_TIME 4000

typedef enum Icon {
  ICON_POWER,
  ICON_RESET,
  ICON_PAUSE,
  ICON_PLAY,
  ICON_FLOPPY,
  ICON_HARD,
  ICON_SCREEN,
  ICON_SOUND,
  ICON_MUTE,
  ICON_PICTURE,
  ICON_FULL,
  ICON_HELP,
  ICON_CHECK,
  ICON_ARROW,
  ICON_COUNT,
} Icon;

/* 16 rows, the leftmost pixel is the MSB */
static const uint16_t icon_rows[ICON_COUNT][ICON_SIZE] = {
    [ICON_POWER] = {0x0000, 0x0180, 0x0180, 0x1998, 0x318C, 0x6186, 0x6186,
                    0x6006, 0x6006, 0x6006, 0x300C, 0x1818, 0x0FF0, 0x03C0,
                    0x0000, 0x0000},
    [ICON_RESET] = {0x0000, 0x0000, 0x03CC, 0x0FF4, 0x181C, 0x303C, 0x2000,
                    0x6000, 0x6000, 0x2004, 0x300C, 0x1818, 0x0FF0, 0x03C0,
                    0x0000, 0x0000},
    [ICON_PAUSE] = {0x0000, 0x0000, 0x1E78, 0x1E78, 0x1E78, 0x1E78, 0x1E78,
                    0x1E78, 0x1E78, 0x1E78, 0x1E78, 0x1E78, 0x1E78, 0x0000,
                    0x0000, 0x0000},
    [ICON_PLAY] = {0x0000, 0x0000, 0x0C00, 0x0F00, 0x0FC0, 0x0FF0, 0x0FFC,
                   0x0FFC, 0x0FF0, 0x0FC0, 0x0F00, 0x0C00, 0x0000, 0x0000,
                   0x0000, 0x0000},
    [ICON_FLOPPY] = {0x0000, 0x7FFC, 0x6FDE, 0x6F5E, 0x6F5E, 0x6FDE, 0x601E,
                     0x7FFE, 0x7FFE, 0x700E, 0x77EE, 0x700E, 0x77EE, 0x700E,
                     0x7FFE, 0x0000},
    [ICON_HARD] = {0x0000, 0x0000, 0x0000, 0x1FF8, 0x2004, 0x2004, 0x4002,
                   0x7FFE, 0x7FFE, 0x7FE6, 0x7FE6, 0x7FFE, 0x7FFE, 0x0000,
                   0x0000, 0x0000},
    [ICON_SCREEN] = {0x0000, 0x7FFE, 0x7FFE, 0x6006, 0x6006, 0x6006, 0x6006,
                     0x6006, 0x6006, 0x7FFE, 0x7FFE, 0x03C0, 0x03C0, 0x0FF0,
                     0x0000, 0x0000},
    [ICON_SOUND] = {0x0000, 0x0000, 0x0108, 0x0304, 0x0724, 0x7F12, 0x7F12,
                    0x7F12, 0x7F12, 0x7F12, 0x0724, 0x0304, 0x0108, 0x0000,
                    0x0000, 0x0000},
    [ICON_MUTE] = {0x0000, 0x0000, 0x0100, 0x0300, 0x0700, 0x7F44, 0x7F28,
                   0x7F10, 0x7F28, 0x7F44, 0x0700, 0x0300, 0x0100, 0x0000,
                   0x0000, 0x0000},
    [ICON_PICTURE] = {0x0000, 0x0000, 0x07E0, 0x07E0, 0x7FFE, 0x7C3E, 0x781E,
                      0x718E, 0x73CE, 0x73CE, 0x718E, 0x781E, 0x7C3E, 0x7FFE,
                      0x0000, 0x0000},
    [ICON_FULL] = {0x0000, 0x7C3E, 0x7C3E, 0x6006, 0x6006, 0x6006, 0x0000,
                   0x0000, 0x0000, 0x0000, 0x6006, 0x6006, 0x6006, 0x7C3E,
                   0x7C3E, 0x0000},
    [ICON_HELP] = {0x0000, 0x0000, 0x07E0, 0x0C30, 0x0C30, 0x0030, 0x0060,
                   0x00C0, 0x0180, 0x0180, 0x0000, 0x0180, 0x0180, 0x0000,
                   0x0000, 0x0000},
    [ICON_CHECK] = {0x0000, 0x0000, 0x0000, 0x000C, 0x0018, 0x0030, 0x0060,
                    0x30C0, 0x1980, 0x0F00, 0x0600, 0x0000, 0x0000, 0x0000,
                    0x0000, 0x0000},
    [ICON_ARROW] = {0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0FE0,
                    0x07C0, 0x0380, 0x0100, 0x0000, 0x0000, 0x0000, 0x0000,
                    0x0000, 0x0000},
};

static const SDL_Color BAR = {0x26, 0x28, 0x33, 0xFF};
static const SDL_Color EDGE = {0x10, 0x11, 0x17, 0xFF};
static const SDL_Color PANEL = {0x2E, 0x31, 0x3E, 0xFF};
static const SDL_Color HOVER = {0x45, 0x4A, 0x5E, 0xFF};
static const SDL_Color TEXT = {0xE8, 0xE8, 0xF0, 0xFF};
static const SDL_Color DIM = {0x85, 0x89, 0x99, 0xFF};
static const SDL_Color ACCENT = {0xFF, 0xD8, 0x4A, 0xFF};
static const SDL_Color GREEN = {0x5A, 0xE0, 0x7A, 0xFF};

/*---------------------------------- Drawing ---------------------------------*/

/* White pixels, the colour is chosen when it is drawn */
static SDL_Texture *make_texture(SDL_Renderer *renderer, int width, int height,
                                 int count, bool (*pixel)(int, int, int)) {
  SDL_Surface *surface =
      SDL_CreateSurface(width * count, height, SDL_PIXELFORMAT_ARGB8888);
  if (!surface) {
    return NULL;
  }
  for (int y = 0; y < height; y++) {
    uint32_t *row =
        (uint32_t *)((uint8_t *)surface->pixels + y * surface->pitch);
    for (int x = 0; x < width * count; x++) {
      row[x] = pixel(x / width, x % width, y) ? 0xFFFFFFFF : 0x00FFFFFF;
    }
  }
  SDL_Texture *texture = SDL_CreateTextureFromSurface(renderer, surface);
  SDL_DestroySurface(surface);
  if (texture) {
    SDL_SetTextureScaleMode(texture, SDL_SCALEMODE_NEAREST);
    SDL_SetTextureBlendMode(texture, SDL_BLENDMODE_BLEND);
  }
  return texture;
}

static bool font_pixel(int number, int x, int y) {
  return G160_font[number * CHAR_HEIGHT + y] >> (7 - x) & 1;
}

static bool icon_pixel(int number, int x, int y) {
  return icon_rows[number][y] >> (15 - x) & 1;
}

static void fill(const Gui *gui, SDL_FRect rect, SDL_Color colour) {
  SDL_SetRenderDrawColor(gui->renderer, colour.r, colour.g, colour.b, colour.a);
  SDL_RenderFillRect(gui->renderer, &rect);
}

static void draw_icon(const Gui *gui, Icon icon, float x, float y,
                      SDL_Color colour) {
  const SDL_FRect from = {icon * ICON_SIZE, 0, ICON_SIZE, ICON_SIZE};
  const SDL_FRect to = {x, y, ICON_SIZE * gui->scale, ICON_SIZE * gui->scale};
  SDL_SetTextureColorMod(gui->icons, colour.r, colour.g, colour.b);
  SDL_RenderTexture(gui->renderer, gui->icons, &from, &to);
}

static void draw_text(const Gui *gui, const char *text, float x, float y,
                      SDL_Color colour) {
  SDL_SetTextureColorMod(gui->font, colour.r, colour.g, colour.b);
  for (; *text; text++) {
    const SDL_FRect from = {*text * CHAR_WIDTH, 0, CHAR_WIDTH, CHAR_HEIGHT};
    const SDL_FRect to = {x, y, CHAR_WIDTH * gui->scale,
                          CHAR_HEIGHT * gui->scale};
    SDL_RenderTexture(gui->renderer, gui->font, &from, &to);
    x += CHAR_WIDTH * gui->scale;
  }
}

/* A copy that fits, with only the characters of the font */
static void copy_text(char *to, const char *from, int limit) {
  int length = 0;
  for (; *from && length < limit; from++) {
    if ((*from & 0xC0) == 0x80) {
      continue; /* The rest of a UTF-8 character */
    }
    to[length++] = *from >= 0x20 && *from <= 0x7E ? *from : '?';
  }
  if (*from && length >= 2) {
    to[length - 1] = '.';
    to[length - 2] = '.';
  }
  to[length] = '\0';
}

/*---------------------------------- Buttons ---------------------------------*/

static bool has_menu(GuiButton button) {
  return button == GUI_BUTTON_DRIVE_A || button == GUI_BUTTON_DRIVE_B ||
         button == GUI_BUTTON_MODEL || button == GUI_BUTTON_SOUND ||
         button == GUI_BUTTON_HELP;
}

static bool is_drive(GuiButton button) {
  return button >= GUI_BUTTON_DRIVE_A && button <= GUI_BUTTON_DRIVE_C;
}

/* These need a computer that is turned on */
static bool is_disabled(const Gui *gui, GuiButton button) {
  return !gui->state.on &&
         (button == GUI_BUTTON_RESET || button == GUI_BUTTON_PAUSE ||
          button == GUI_BUTTON_PICTURE);
}

static Icon button_icon(const Gui *gui, GuiButton button) {
  switch (button) {
  case GUI_BUTTON_POWER:
    return ICON_POWER;
  case GUI_BUTTON_RESET:
    return ICON_RESET;
  case GUI_BUTTON_PAUSE:
    return gui->state.paused ? ICON_PLAY : ICON_PAUSE;
  case GUI_BUTTON_DRIVE_A:
  case GUI_BUTTON_DRIVE_B:
    return ICON_FLOPPY;
  case GUI_BUTTON_DRIVE_C:
    return ICON_HARD;
  case GUI_BUTTON_MODEL:
    return ICON_SCREEN;
  case GUI_BUTTON_SOUND:
    return gui->state.audio && gui->state.volume ? ICON_SOUND : ICON_MUTE;
  case GUI_BUTTON_PICTURE:
    return ICON_PICTURE;
  case GUI_BUTTON_FULL_SCREEN:
    return ICON_FULL;
  default:
    return ICON_HELP;
  }
}

/* detail 0: only the necessary ones, 3: everything */
static void set_label(Gui *gui, GuiButton button, int detail) {
  static const char *names[GUI_BUTTON_COUNT] = {
      [GUI_BUTTON_POWER] = "Power",
      [GUI_BUTTON_RESET] = "Reset",
      [GUI_BUTTON_SOUND] = "Sound",
      [GUI_BUTTON_PICTURE] = "Picture",
      [GUI_BUTTON_FULL_SCREEN] = "Full screen",
      [GUI_BUTTON_HELP] = "Help",
  };
  char *label = gui->labels[button];
  label[0] = '\0';

  if (is_drive(button)) {
    int drive = button - GUI_BUTTON_DRIVE_A;
    char name[GUI_TEXT_SIZE];
    copy_text(name, gui->state.drives[drive].name, detail == 3 ? 18 : 10);
    if (button == GUI_BUTTON_DRIVE_C || detail == 0) {
      SDL_snprintf(label, GUI_TEXT_SIZE, "%c", 'A' + drive);
    } else {
      SDL_snprintf(label, GUI_TEXT_SIZE, "%c: %s", 'A' + drive,
                   name[0] ? name : "Empty");
    }
  } else if (button == GUI_BUTTON_MODEL) {
    SDL_snprintf(label, GUI_TEXT_SIZE, detail >= 2 ? "Model %d" : "%d",
                 gui->state.model);
  } else if (button == GUI_BUTTON_PAUSE && detail >= 2) {
    SDL_strlcpy(label, gui->state.paused ? "Resume" : "Pause", GUI_TEXT_SIZE);
  } else if (detail >= 2 && names[button]) {
    SDL_strlcpy(label, names[button], GUI_TEXT_SIZE);
  }
}

static int button_width(const Gui *gui, GuiButton button) {
  int length = SDL_strlen(gui->labels[button]);
  int width = PADDING * 2 + ICON_SIZE;
  width += length ? 5 + length * CHAR_WIDTH : 0;
  width += has_menu(button) && button != GUI_BUTTON_HELP ? 12 : 0;
  return width * gui->scale;
}

/* A gap between the groups */
static bool starts_group(GuiButton button) {
  return button == GUI_BUTTON_DRIVE_A || button == GUI_BUTTON_MODEL ||
         button == GUI_BUTTON_PICTURE;
}

static SDL_FRect item_rect(const Gui *gui, int number) {
  SDL_FRect rect = gui->menu_rect;
  rect.y += 4 * gui->scale;
  for (int i = 0; i <= number; i++) {
    rect.y += i ? rect.h : 0;
    rect.h = (gui->items[i].text[0] ? ITEM_HEIGHT : LINE_HEIGHT) * gui->scale;
  }
  return rect;
}

static void place_menu(Gui *gui) {
  int length = 0;
  for (int i = 0; i < gui->item_count; i++) {
    int now = SDL_strlen(gui->items[i].text);
    length = now > length ? now : length;
  }
  SDL_FRect *rect = &gui->menu_rect;
  rect->w = (ICON_SIZE + PADDING * 3 + length * CHAR_WIDTH) * gui->scale;
  rect->y = GUI_BAR_HEIGHT * gui->scale;
  rect->x = gui->buttons[gui->menu].x;
  if (rect->x + rect->w > gui->width) {
    rect->x = SDL_max(gui->width - rect->w, 0);
  }
  rect->h = 0;
  SDL_FRect last = item_rect(gui, gui->item_count - 1);
  rect->h = last.y + last.h + 4 * gui->scale - rect->y;
}

int Gui_layout(Gui *gui, int width, int height, bool hidden) {
  gui->width = width;
  gui->height = height;
  gui->hidden = hidden;
  gui->scale = SDL_clamp(width / 1280, 1, 4);
  if (hidden) {
    gui->menu = GUI_NO_BUTTON;
    gui->hover = GUI_NO_BUTTON;
    return 0;
  }

  /* As many labels as possible */
  int total = 0;
  for (int detail = 3; detail >= 0; detail--) {
    total = 8 * gui->scale;
    for (int i = 0; i < GUI_BUTTON_COUNT; i++) {
      set_label(gui, i, detail);
      total += button_width(gui, i) + (starts_group(i) ? 12 * gui->scale : 0);
    }
    if (total <= width) {
      break;
    }
  }

  float x = 4 * gui->scale;
  for (int i = 0; i < GUI_BUTTON_COUNT; i++) {
    if (starts_group(i)) {
      x += 12 * gui->scale;
    }
    if (i == GUI_BUTTON_PICTURE && total < width) {
      x += width - total; /* The last group is on the right side */
    }
    int button = button_width(gui, i);
    gui->buttons[i] = (SDL_FRect){x, 3 * gui->scale, button,
                                  (GUI_BAR_HEIGHT - 6) * gui->scale};
    x += button;
  }
  if (gui->menu != GUI_NO_BUTTON) {
    place_menu(gui);
  }
  return GUI_BAR_HEIGHT * gui->scale;
}

/*----------------------------------- Menus ----------------------------------*/

static GuiItem *add_item(Gui *gui, const char *text, GuiCommand command,
                         int value) {
  GuiItem *item = &gui->items[gui->item_count++];
  SDL_zerop(item);
  SDL_strlcpy(item->text, text, sizeof(item->text));
  item->action.command = command;
  item->action.value = value;
  return item;
}

static void add_line(Gui *gui) { add_item(gui, "", GUI_NOTHING, 0); }

static void open_drive_menu(Gui *gui, int drive) {
  const GuiState *state = &gui->state;
  add_item(gui, "Insert a disk...", GUI_INSERT, drive);
  add_item(gui, "New empty disk...", GUI_NEW_DISK, drive);
  for (int i = 0; i < GUI_SYSTEM_DISK_COUNT; i++) {
    if (state->system_disks[i]) {
      add_item(gui, state->system_disks[i], GUI_SYSTEM_DISK, drive)
          ->action.number = i;
    }
  }
  if (state->recent_count) {
    add_line(gui);
  }
  for (int i = 0; i < state->recent_count; i++) {
    char name[GUI_TEXT_SIZE];
    copy_text(name, state->recent[i], 40);
    add_item(gui, name, GUI_RECENT, drive)->action.number = i;
  }
  add_line(gui);
  bool empty = !state->drives[drive].name[0];
  add_item(gui, "Eject", GUI_EJECT, drive)->disabled = empty;
  if (!empty && state->drives[drive].protected) {
    add_item(gui, "This disk is write protected", GUI_NOTHING, 0);
  }
}

static void open_menu(Gui *gui, GuiButton button) {
  static const char *models[] = {"Model 1: black and white, 40K RAM",
                                 "Model 2: 16 colours, 168K RAM"};
  static const char *help[] = {
      "F11          Full screen",
      "F12          Reset",
      "Shift+F12    Power off and on",
      "Ctrl+F12     Eject the floppy disks",
      "",
      "F1           Setup, while the computer starts",
      "F10          Menus of Desk08",
      "",
      "A disk can also be dropped on the window.",
      "On the button of drive B, it goes there.",
      "",
      "The computer writes to the disk files.",
  };
  const GuiState *state = &gui->state;
  gui->menu = button;
  gui->item = -1;
  gui->item_count = 0;

  switch (button) {
  case GUI_BUTTON_DRIVE_A:
  case GUI_BUTTON_DRIVE_B:
    open_drive_menu(gui, button - GUI_BUTTON_DRIVE_A);
    break;
  case GUI_BUTTON_MODEL:
    for (int i = 1; i <= 2; i++) {
      add_item(gui, models[i - 1], GUI_MODEL, i)->checked = state->model == i;
    }
    add_line(gui);
    add_item(gui, "Each has its own hard drive.", GUI_NOTHING, 0);
    add_item(gui, "Changing it restarts the computer.", GUI_NOTHING, 0);
    break;
  case GUI_BUTTON_SOUND:
    if (!state->audio) {
      add_item(gui, "There is no sound device.", GUI_NOTHING, 0);
      break;
    }
    for (int i = GUI_VOLUME_MAX; i >= 0; i--) {
      char text[16] = "Off";
      if (i) {
        SDL_snprintf(text, sizeof(text), "%d%%", i * 100 / GUI_VOLUME_MAX);
      }
      add_item(gui, text, GUI_VOLUME, i)->checked = state->volume == i;
    }
    break;
  default:
    for (size_t i = 0; i < SDL_arraysize(help); i++) {
      add_item(gui, help[i], GUI_NOTHING, 0);
    }
    break;
  }
  place_menu(gui);
}

static bool can_choose(const Gui *gui, int number) {
  return number >= 0 && number < gui->item_count &&
         gui->items[number].action.command != GUI_NOTHING &&
         !gui->items[number].disabled;
}

/*---------------------------------- Events ----------------------------------*/

static bool inside(SDL_FRect rect, float x, float y) {
  return x >= rect.x && x < rect.x + rect.w && y >= rect.y &&
         y < rect.y + rect.h;
}

static GuiButton button_at(const Gui *gui, float x, float y) {
  for (int i = 0; i < GUI_BUTTON_COUNT && !gui->hidden; i++) {
    if (inside(gui->buttons[i], x, y)) {
      return i;
    }
  }
  return GUI_NO_BUTTON;
}

static int item_at(const Gui *gui, float x, float y) {
  for (int i = 0; i < gui->item_count; i++) {
    if (inside(item_rect(gui, i), x, y)) {
      return can_choose(gui, i) ? i : -1;
    }
  }
  return -1;
}

bool Gui_contains(const Gui *gui, float x, float y) {
  if (gui->hidden) {
    return false;
  }
  return y < GUI_BAR_HEIGHT * gui->scale ||
         (gui->menu != GUI_NO_BUTTON && inside(gui->menu_rect, x, y));
}

static void choose(Gui *gui, GuiAction *action) {
  *action = gui->items[gui->item].action;
  gui->menu = GUI_NO_BUTTON;
}

static void press_mouse(Gui *gui, float x, float y, GuiAction *action) {
  static const GuiCommand commands[GUI_BUTTON_COUNT] = {
      [GUI_BUTTON_POWER] = GUI_POWER,
      [GUI_BUTTON_RESET] = GUI_RESET,
      [GUI_BUTTON_PAUSE] = GUI_PAUSE,
      [GUI_BUTTON_PICTURE] = GUI_PICTURE,
      [GUI_BUTTON_FULL_SCREEN] = GUI_FULL_SCREEN,
  };
  if (gui->menu != GUI_NO_BUTTON && inside(gui->menu_rect, x, y)) {
    gui->item = item_at(gui, x, y);
    if (gui->item >= 0) {
      choose(gui, action);
    }
    return;
  }

  GuiButton button = button_at(gui, x, y);
  GuiButton old = gui->menu;
  gui->menu = GUI_NO_BUTTON;
  if (button == GUI_NO_BUTTON || is_disabled(gui, button)) {
    return;
  }
  if (!has_menu(button)) {
    action->command = commands[button];
  } else if (button != old) {
    open_menu(gui, button);
  }
}

static void press_menu_key(Gui *gui, SDL_Keycode key, GuiAction *action) {
  if (key == SDLK_ESCAPE) {
    gui->menu = GUI_NO_BUTTON;
  } else if (key == SDLK_RETURN && can_choose(gui, gui->item)) {
    choose(gui, action);
  } else if (key == SDLK_DOWN || key == SDLK_UP) {
    int step = key == SDLK_DOWN ? 1 : -1;
    int number = gui->item < 0 && step < 0 ? 0 : gui->item;
    for (int i = 0; i < gui->item_count; i++) {
      number = (number + step + gui->item_count) % gui->item_count;
      if (can_choose(gui, number)) {
        gui->item = number;
        break;
      }
    }
  }
}

bool Gui_event(Gui *gui, const SDL_Event *event, GuiAction *action) {
  SDL_zerop(action);
  bool open = gui->menu != GUI_NO_BUTTON;

  switch (event->type) {
  case SDL_EVENT_MOUSE_MOTION: {
    float x = event->motion.x;
    float y = event->motion.y;
    gui->hover = button_at(gui, x, y);
    if (open) {
      /* An open menu follows the mouse to the next button */
      if (gui->hover != GUI_NO_BUTTON && gui->hover != gui->menu &&
          has_menu(gui->hover)) {
        open_menu(gui, gui->hover);
      }
      gui->item = item_at(gui, x, y);
    }
    return open || Gui_contains(gui, x, y);
  }

  case SDL_EVENT_MOUSE_BUTTON_DOWN:
    if (!open && !Gui_contains(gui, event->button.x, event->button.y)) {
      return false;
    }
    if (event->button.button == SDL_BUTTON_LEFT) {
      press_mouse(gui, event->button.x, event->button.y, action);
    }
    return true;

  case SDL_EVENT_WINDOW_MOUSE_LEAVE:
    gui->hover = GUI_NO_BUTTON;
    return false;

  case SDL_EVENT_KEY_DOWN:
    if (open) {
      press_menu_key(gui, event->key.key, action);
    }
    return open;

  case SDL_EVENT_TEXT_INPUT:
    return open;

  default:
    return false;
  }
}

/*---------------------------------- The rest --------------------------------*/

static void draw_button(const Gui *gui, GuiButton button) {
  const GuiState *state = &gui->state;
  const SDL_FRect *rect = &gui->buttons[button];
  bool disabled = is_disabled(gui, button);
  if (!disabled && button != GUI_BUTTON_DRIVE_C &&
      (button == gui->hover || button == gui->menu)) {
    fill(gui, *rect, HOVER);
  }

  SDL_Color colour = disabled ? DIM : TEXT;
  SDL_Color icon = colour;
  if (is_drive(button)) {
    int drive = button - GUI_BUTTON_DRIVE_A;
    colour = state->drives[drive].name[0] ? TEXT : DIM;
    icon = state->drives[drive].busy ? ACCENT : colour;
  } else if (button == GUI_BUTTON_POWER) {
    icon = state->on ? GREEN : TEXT;
  } else if (button == GUI_BUTTON_PAUSE && state->paused && state->on) {
    icon = ACCENT;
  }

  float x = rect->x + PADDING * gui->scale;
  float y = rect->y + (rect->h - ICON_SIZE * gui->scale) / 2;
  draw_icon(gui, button_icon(gui, button), x, y, icon);
  x += (ICON_SIZE + 5) * gui->scale;
  draw_text(gui, gui->labels[button], x, y, colour);
  if (has_menu(button) && button != GUI_BUTTON_HELP) {
    draw_icon(gui, ICON_ARROW, rect->x + rect->w - 17 * gui->scale, y, DIM);
  }
}

static void draw_menu(const Gui *gui) {
  int s = gui->scale;
  SDL_FRect edge = gui->menu_rect;
  fill(gui, edge, EDGE);
  edge = (SDL_FRect){edge.x + s, edge.y, edge.w - 2 * s, edge.h - s};
  fill(gui, edge, PANEL);

  for (int i = 0; i < gui->item_count; i++) {
    const GuiItem *item = &gui->items[i];
    SDL_FRect rect = item_rect(gui, i);
    if (!item->text[0]) {
      fill(gui,
           (SDL_FRect){rect.x + PADDING * s, rect.y + rect.h / 2,
                       rect.w - 2 * PADDING * s, s},
           HOVER);
      continue;
    }
    if (i == gui->item) {
      fill(gui, (SDL_FRect){rect.x + s, rect.y, rect.w - 2 * s, rect.h}, HOVER);
    }
    float x = rect.x + PADDING * s;
    float y = rect.y + (rect.h - CHAR_HEIGHT * s) / 2;
    if (item->checked) {
      draw_icon(gui, ICON_CHECK, x, y, ACCENT);
    }
    bool help = gui->menu == GUI_BUTTON_HELP;
    draw_text(gui, item->text, x + (ICON_SIZE + 5) * s, y,
              can_choose(gui, i) || help ? TEXT : DIM);
  }
}

/* What a button does, under it */
static void draw_tip(const Gui *gui, GuiButton button) {
  static const char *tips[GUI_BUTTON_COUNT] = {
      [GUI_BUTTON_POWER] = "Power on or off",
      [GUI_BUTTON_RESET] = "Reset (F12)",
      [GUI_BUTTON_PAUSE] = "Pause or resume",
      [GUI_BUTTON_DRIVE_A] = "Disk in drive A",
      [GUI_BUTTON_DRIVE_B] = "Disk in drive B",
      [GUI_BUTTON_DRIVE_C] = "Hard drive",
      [GUI_BUTTON_MODEL] = "Model of the computer",
      [GUI_BUTTON_SOUND] = "Volume",
      [GUI_BUTTON_PICTURE] = "Save a picture of the screen",
      [GUI_BUTTON_FULL_SCREEN] = "Full screen (F11)",
      [GUI_BUTTON_HELP] = "Keys and help",
  };
  int s = gui->scale;
  float width = (SDL_strlen(tips[button]) * CHAR_WIDTH + 12) * s;
  float x = SDL_min(gui->buttons[button].x, gui->width - width);
  float y = (GUI_BAR_HEIGHT + 4) * s;
  fill(gui, (SDL_FRect){x, y, width, 22 * s}, EDGE);
  draw_text(gui, tips[button], x + 6 * s, y + 3 * s, TEXT);
}

/* A box in the middle, for example when the computer is turned off */
static void draw_message(const Gui *gui, const char *text, float y) {
  int s = gui->scale;
  float width = (SDL_strlen(text) * CHAR_WIDTH + 24) * s;
  SDL_FRect rect = {SDL_floorf((gui->width - width) / 2), y, width, 32 * s};
  fill(gui, rect, EDGE);
  rect = (SDL_FRect){rect.x + s, rect.y + s, rect.w - 2 * s, rect.h - 2 * s};
  fill(gui, rect, PANEL);
  draw_text(gui, text, rect.x + 11 * s, rect.y + 7 * s, TEXT);
}

void Gui_draw(Gui *gui) {
  int s = gui->scale;
  SDL_SetRenderDrawBlendMode(gui->renderer, SDL_BLENDMODE_NONE);

  float middle = SDL_floorf(gui->height / 2.0f);
  if (!gui->state.on) {
    draw_message(gui, "The computer is turned off", middle);
  } else if (gui->state.paused) {
    draw_message(gui, "Paused", middle);
  }
  if (gui->notice[0] && SDL_GetTicks() < gui->notice_end) {
    draw_message(gui, gui->notice, gui->height - 48 * s);
  }
  if (gui->hidden) {
    return;
  }

  fill(gui, (SDL_FRect){0, 0, gui->width, GUI_BAR_HEIGHT * s}, BAR);
  fill(gui, (SDL_FRect){0, (GUI_BAR_HEIGHT - 1) * s, gui->width, s}, EDGE);
  for (int i = 0; i < GUI_BUTTON_COUNT; i++) {
    if (starts_group(i) && i != GUI_BUTTON_PICTURE) {
      fill(gui,
           (SDL_FRect){gui->buttons[i].x - 6 * s, 8 * s, s,
                       (GUI_BAR_HEIGHT - 16) * s},
           HOVER);
    }
    draw_button(gui, i);
  }
  if (gui->menu != GUI_NO_BUTTON) {
    draw_menu(gui);
  } else if (gui->hover != GUI_NO_BUTTON) {
    draw_tip(gui, gui->hover);
  }
}

void Gui_notify(Gui *gui, const char *text) {
  copy_text(gui->notice, text, 70);
  gui->notice_end = SDL_GetTicks() + NOTICE_TIME;
}

bool Gui_init(Gui *gui, SDL_Renderer *renderer) {
  SDL_zerop(gui);
  gui->renderer = renderer;
  gui->menu = GUI_NO_BUTTON;
  gui->hover = GUI_NO_BUTTON;
  gui->font =
      make_texture(renderer, CHAR_WIDTH, CHAR_HEIGHT, CHAR_COUNT, font_pixel);
  gui->icons =
      make_texture(renderer, ICON_SIZE, ICON_SIZE, ICON_COUNT, icon_pixel);
  return gui->font && gui->icons;
}

void Gui_free(Gui *gui) {
  SDL_DestroyTexture(gui->font);
  SDL_DestroyTexture(gui->icons);
}
