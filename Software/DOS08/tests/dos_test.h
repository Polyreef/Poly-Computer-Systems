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
| FILE        | dos_test.h                                                     |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | DOS08 - what its test programs share                           |
+-------------+---------------------------------------------------------------*/

#ifndef DOS_TEST_H
#define DOS_TEST_H

#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static P08 p08;
static uint8_t image[P08_DISK_SIZE];
static uint8_t hard[P08_HARD_SIZE];
static uint8_t buffer[P08_HARD_SIZE];
static const char *folder;
static int checks = 0;
static int failures = 0;

/*---------------------------------- Screen ----------------------------------*/

static inline void frames(int count) {
  while (count--) {
    P08_run_frame(&p08);
  }
}

/* Reads a row of the screen without the spaces at its end */
static inline const char *row(int number) {
  static char text[81];
  bool model_2 = p08.model == P08_MODEL_2;
  const uint8_t *vram = model_2 ? p08.g160.vram : p08.g020.vram;
  int scroll = model_2 ? p08.g160.scroll : p08.g020.scroll;
  int length = 0;
  for (int i = 0; i < 80; i++) {
    uint8_t c = vram[(number + scroll) % 25 * 80 + i] & 0x7F; /* Inverted */
    text[i] = c < 0x20 || c > 0x7E ? ' ' : c;
    if (text[i] != ' ') {
      length = i + 1;
    }
  }
  text[length] = '\0';
  return text;
}

static inline bool on_screen(const char *text) {
  for (int i = 0; i < 25; i++) {
    if (strstr(row(i), text)) {
      return true;
    }
  }
  return false;
}

static inline bool text_mode(void) {
  uint8_t mode = p08.model == P08_MODEL_2 ? p08.g160.mode : p08.g020.mode;
  return mode == 80;
}

/* The text of the last row that is not empty */
static inline const char *last_row(void) {
  for (int i = 24; i > 0; i--) {
    if (*row(i)) {
      return row(i);
    }
  }
  return row(0);
}

static inline void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    if (failures <= 5) {
      printf("FAIL line %d (model %d): %s\n", line, p08.model, what);
      for (int i = 0; i < 25; i++) {
        if (*row(i)) {
          printf("  |%s\n", row(i));
        }
      }
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

/* Waits until the text is on the screen */
static inline bool wait_for(const char *text) {
  for (int i = 0; i < 3000; i++) {
    if (text_mode() && on_screen(text)) {
      return true;
    }
    frames(1);
  }
  return false;
}

/* The prompt is there, and nothing is running */
static inline bool wait_prompt(void) {
  for (int i = 0; i < 3000; i++) {
    const char *text = last_row();
    size_t length = strlen(text);
    if (text_mode() && length > 3 && text[1] == ':' && text[2] == '\\' &&
        text[length - 1] == '>') {
      return true;
    }
    frames(1);
  }
  return false;
}

static inline void type(const char *text) {
  for (; *text; text++) {
    P08_press_key(&p08, *text);
    frames(2);
  }
}

/* Writes a command to an empty screen, and waits until it ends */
static inline bool run(const char *command) {
  type("cls\n");
  frames(4);
  wait_prompt();
  type(command);
  type("\n");
  frames(4);
  return wait_prompt();
}

#define RUN(command) CHECK(run(command))
#define SHOWS(command, text) CHECK(run(command) && on_screen(text))

/*----------------------------------- Disks ----------------------------------*/

static inline size_t load(const char *name, uint8_t *data, size_t max) {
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

static inline FS08 disk(int drive) {
  FS08 fs;
  P08_Drive *d = &p08.drives[drive];
  memset(&fs, 0, sizeof(fs));
  if (FS08_open(&fs, d->data, drive == 2 ? P08_HARD_SIZE : P08_DISK_SIZE) !=
      FS08_OK) {
    printf("Drive %d has no file system\n", drive);
    exit(1);
  }
  return fs;
}

static inline bool exists(int drive, const char *path) {
  FS08 fs = disk(drive);
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK;
}

static inline bool same(int drive, const char *path, int other,
                        const char *path_2) {
  static uint8_t data[2][100000];
  FS08 fs[2] = {disk(drive), disk(other)};
  FS08_Entry file[2];
  if (FS08_find(&fs[0], path, &file[0]) != FS08_OK ||
      FS08_find(&fs[1], path_2, &file[1]) != FS08_OK ||
      file[0].size != file[1].size || file[0].type != file[1].type) {
    return false;
  }
  FS08_read(&fs[0], &file[0], data[0]);
  FS08_read(&fs[1], &file[1], data[1]);
  return memcmp(data[0], data[1], file[0].size) == 0;
}

static inline void report(const char *problem) { printf("  %s\n", problem); }

static inline bool no_damage(void) {
  int problems = 0;
  for (int i = 0; i < P08_DRIVE_COUNT; i++) {
    if (p08.drives[i].inserted) {
      FS08 fs = disk(i);
      problems += FS08_check(&fs, report);
    }
  }
  return problems == 0;
}

static inline void insert(int drive, const char *name) {
  load(name, buffer, P08_DISK_SIZE);
  P08_insert_disk(&p08, drive, buffer, P08_DISK_SIZE, false);
}

/* B is an empty disk */
static inline void turn_on(P08_Model model, bool hard_drive) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("Release/AUTO.R08", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), false);
  FS08_format(buffer, P08_DISK_SIZE, "Second");
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
  if (hard_drive) {
    memset(hard, 0, sizeof(hard));
    P08_insert_disk(&p08, 2, hard, sizeof(hard), false);
  }
  CHECK(wait_for("DOS08 version") && wait_prompt());
}

/* The disk of DOS without Setup, it starts with the prompt */
static inline void load_prompt_disk(void) {
  static const char text[] = "@FORMAT C: Hard drive\n@SYS C:\n@ECHO Ready\n";
  FS08 fs;
  load("Release/Disks/DOS08.K08", image, sizeof(image));
  FS08_open(&fs, image, sizeof(image));
  FS08_delete(&fs, "Startup.B08");
  FS08_delete(&fs, "Setup.E08");
  FS08_write(&fs, "Install.B08", (const uint8_t *)text, sizeof(text) - 1);
}

static inline bool contains(int drive, const char *path, const char *text) {
  static uint8_t data[P08_DISK_SIZE + 1];
  FS08 fs = disk(drive);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK) {
    return false;
  }
  FS08_read(&fs, &file, data);
  data[file.size] = '\0';
  return strstr((const char *)data, text) != NULL;
}

/* The whole file */
static inline bool file_is(int drive, const char *path, const char *text) {
  FS08 fs = disk(drive);
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK && file.size == strlen(text) &&
         contains(drive, path, text);
}

/* Changes the disk in drive B like another computer */
static inline void put_file(const char *path, const char *text) {
  FS08 fs = disk(1);
  memcpy(buffer, fs.data, P08_DISK_SIZE);
  FS08_open(&fs, buffer, P08_DISK_SIZE);
  CHECK(FS08_write(&fs, path, (const uint8_t *)text, strlen(text)) == FS08_OK);
  P08_insert_disk(&p08, 1, buffer, P08_DISK_SIZE, false);
}

static inline void keys(const char *text) {
  for (; *text; text++) {
    P08_press_key(&p08, *text);
    frames(3);
  }
}

static inline void press(uint8_t key) {
  P08_press_key(&p08, key);
  frames(5);
}

/* The lines after the command, without the empty ones. "|" is between them. */
static inline bool shows_only(const char *expected) {
  static char text[2100];
  text[0] = '\0';
  bool after = false;
  for (int i = 0; i < 25; i++) {
    const char *line = row(i);
    size_t length = strlen(line);
    bool prompt = length > 3 && line[1] == ':' && line[2] == '\\';
    if (after && length && !prompt) {
      if (*text) {
        strcat(text, "|");
      }
      strcat(text, line);
    }
    after |= prompt;
  }
  if (strcmp(text, expected) != 0) {
    printf("  Shown: \"%s\"\n  Right: \"%s\"\n", text, expected);
    return false;
  }
  return true;
}

#define IS(command, text) CHECK(run(command) && shows_only(text))

#endif
