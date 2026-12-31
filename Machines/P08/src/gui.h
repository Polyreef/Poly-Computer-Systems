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
| FILE        | gui.h                                                          |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Poly P08 emulator - toolbar and menus, header file             |
+-------------+---------------------------------------------------------------*/

#ifndef GUI_H
#define GUI_H

#include <SDL3/SDL.h>

#define GUI_BAR_HEIGHT 32 // For scale 1
#define GUI_DRIVE_COUNT 3
#define GUI_RECENT_COUNT 6
#define GUI_SYSTEM_DISK_COUNT 6 // Disks that are next to the emulator
#define GUI_VOLUME_MAX 4
#define GUI_TEXT_SIZE 64
#define GUI_ITEM_COUNT 24

typedef enum GuiButton {
  GUI_BUTTON_POWER,
  GUI_BUTTON_RESET,
  GUI_BUTTON_PAUSE,
  GUI_BUTTON_DRIVE_A,
  GUI_BUTTON_DRIVE_B,
  GUI_BUTTON_DRIVE_C, // Only a light
  GUI_BUTTON_MODEL,
  GUI_BUTTON_SOUND,
  GUI_BUTTON_PICTURE,
  GUI_BUTTON_FULL_SCREEN,
  GUI_BUTTON_HELP,
  GUI_BUTTON_COUNT,
  GUI_NO_BUTTON = -1,
} GuiButton;

typedef enum GuiCommand {
  GUI_NOTHING,
  GUI_POWER,
  GUI_RESET,
  GUI_PAUSE,
  GUI_INSERT,      // Asks for a file, value = drive
  GUI_NEW_DISK,    // value = drive
  GUI_SYSTEM_DISK, // value = drive, number = disk
  GUI_RECENT,      // value = drive, number = place in the list
  GUI_EJECT,       // value = drive
  GUI_MODEL,       // value = model
  GUI_VOLUME,      // value = 0 - GUI_VOLUME_MAX
  GUI_PICTURE,
  GUI_FULL_SCREEN,
} GuiCommand;

typedef struct GuiAction {
  GuiCommand command;
  int value;
  int number;
} GuiAction;

// What the toolbar shows, the emulator sets it
typedef struct GuiState {
  bool on;
  bool paused;
  int model;
  bool audio; // There is a sound device
  int volume;
  const char *system_disks[GUI_SYSTEM_DISK_COUNT]; // Names, NULL: missing

  struct {
    char name[GUI_TEXT_SIZE]; // Empty if there is no disk
    bool protected;
    bool busy;
  } drives[GUI_DRIVE_COUNT];

  char recent[GUI_RECENT_COUNT][GUI_TEXT_SIZE]; // Names of the last disks
  int recent_count;
} GuiState;

typedef struct GuiItem {
  char text[GUI_TEXT_SIZE]; // Empty = a line
  bool checked;
  bool disabled;
  GuiAction action; // GUI_NOTHING = only a text
} GuiItem;

typedef struct Gui {
  GuiState state;

  SDL_Renderer *renderer;
  SDL_Texture *font;
  SDL_Texture *icons;

  int scale;
  int width; // In pixels
  int height;
  bool hidden; // In full screen

  SDL_FRect buttons[GUI_BUTTON_COUNT];
  char labels[GUI_BUTTON_COUNT][GUI_TEXT_SIZE];
  GuiButton hover;

  GuiButton menu; // The one that is open, or GUI_NO_BUTTON
  SDL_FRect menu_rect;
  GuiItem items[GUI_ITEM_COUNT];
  int item_count;
  int item; // Selected one, or -1

  char notice[GUI_TEXT_SIZE * 2];
  uint64_t notice_end; // In milliseconds
} Gui;

bool Gui_init(Gui *gui, SDL_Renderer *renderer);
void Gui_free(Gui *gui);

// Places the buttons, call it before every frame. Returns the height of the
// toolbar, 0 if it is hidden.
int Gui_layout(Gui *gui, int width, int height, bool hidden);
void Gui_draw(Gui *gui);

// Shows a text over the screen for a few seconds
void Gui_notify(Gui *gui, const char *text);

// Mouse positions must be in render coordinates. Returns true if the computer
// must not get the event. The action is what the user has chosen.
bool Gui_event(Gui *gui, const SDL_Event *event, GuiAction *action);

// Is the toolbar or a menu at this position?
bool Gui_contains(const Gui *gui, float x, float y);

#endif // GUI_H
