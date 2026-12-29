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
| FILE        | test_setup.c                                                   |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Setup - test program                                           |
+-------------+---------------------------------------------------------------*/

#include "p08.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The names in the listing of the system */
static struct {
  uint16_t wait_event, wait_end, pointer_busy, modal, window_count;
} at;

static P08 p08;
static uint8_t image[P08_DISK_SIZE];
static uint8_t hard[P08_HARD_SIZE];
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

static int windows(void) { return *ram(at.window_count); }
static bool asking(void) { return *ram(at.modal) == 1; }

/* The title of the first menu shows which program is running: Setup has none */
static bool in_setup(void) { return windows() == 1 || asking(); }

static FS08 disk(int drive) {
  FS08 fs;
  uint8_t *data = drive == 2 ? p08.hard_data : p08.floppy_data[drive];
  FS08_open(&fs, data, drive == 2 ? P08_HARD_SIZE : P08_DISK_SIZE);
  return fs;
}

/* The same file on the installation disk and on the hard drive */
static bool same_file(const char *path) {
  static uint8_t a[P08_DISK_SIZE];
  static uint8_t b[P08_DISK_SIZE];
  FS08 from;
  FS08_open(&from, image, sizeof(image));
  FS08 to = disk(2);
  FS08_Entry first;
  FS08_Entry second;
  if (FS08_find(&from, path, &first) != FS08_OK ||
      FS08_find(&to, path, &second) != FS08_OK || first.size != second.size ||
      first.type != second.type) {
    return false;
  }
  FS08_read(&from, &first, a);
  FS08_read(&to, &second, b);
  return memcmp(a, b, first.size) == 0;
}

static bool exists(const char *path) {
  FS08 fs = disk(2);
  FS08_Entry file;
  return FS08_find(&fs, path, &file) == FS08_OK;
}

static int problems;
static void report(const char *problem) {
  problems++;
  printf("  %s\n", problem);
}

static bool installed(void) {
  FS08 fs = disk(2);
  problems = 0;
  FS08_check(&fs, report);
  return problems == 0 && same_file("System/Kernel") &&
         same_file("System/Desktop") && same_file("Programs/Demo") &&
         !exists("System/Setup") && !exists("System/Desk08 new file") &&
         memcmp(image, p08.hard_data, 0x1E0) == 0 &&
         memcmp(image + 0x1FD, p08.hard_data + 0x1FD, 0xE03) == 0;
}

static uint8_t user_data[100000];

/* A hard drive with files of the user and an older system */
static void make_hard_drive(void) {
  FS08 fs;
  FS08_format(hard, sizeof(hard), "My files");
  FS08_open(&fs, hard, sizeof(hard));
  for (size_t i = 0; i < sizeof(user_data); i++) {
    user_data[i] = i * 13 + i / 256;
  }
  FS08_write(&fs, "Letter", FS08_TEXT, user_data, 5000);
  FS08_create_folder(&fs, "System");
  FS08_write(&fs, "System/Desktop", FS08_PROGRAM, user_data, 9000);
  FS08_write(&fs, "System/Kernel", FS08_PROGRAM, user_data, 20000);
  FS08_create_folder(&fs, "programs"); /* The size of letters is different */
  FS08_write(&fs, "programs/My game", FS08_PROGRAM, user_data, 100000);
}

static bool user_file(const char *path, uint32_t size) {
  static uint8_t data[sizeof(user_data)];
  FS08 fs = disk(2);
  FS08_Entry file;
  if (FS08_find(&fs, path, &file) != FS08_OK || file.size != size) {
    return false;
  }
  FS08_read(&fs, &file, data);
  return memcmp(data, user_data, size) == 0;
}

static bool user_files(void) {
  FS08 fs = disk(2);
  return user_file("Letter", 5000) && user_file("Programs/My game", 100000) &&
         strcmp(FS08_label(&fs), "My files") == 0;
}

static void turn_on(P08_Model model) {
  static uint8_t rom[P08_AUTO_ROM_SIZE];
  size_t size = load("auto.bin", rom, sizeof(rom));
  P08_init(&p08, model);
  P08_load_rom(&p08, rom, size);
  P08_insert_disk(&p08, 0, image, sizeof(image), true);
  P08_insert_disk(&p08, 2, hard, sizeof(hard), false);
  P08_set_mouse(&p08, 319, 199, 0);
  settle();
}

static bool starts_from_hard_drive(void) {
  P08_eject_disk(&p08, 0);
  P08_power_cycle(&p08);
  if (!settle()) {
    return false;
  }
  return !in_setup() && *ram(0xF698) == 2;
}

static void test_new(P08_Model model) {
  static uint8_t before[P08_HARD_SIZE];
  memset(hard, 0, sizeof(hard));
  turn_on(model);
  CHECK(in_setup());

  /* Try it: the desktop, and nothing changes */
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  CHECK(!in_setup());
  CHECK(memcmp(hard, p08.hard_data, sizeof(hard)) == 0);

  /* Enter, Enter must not delete anything */
  P08_power_cycle(&p08);
  settle();
  for (int i = 0; i < 6; i++) {
    press(P08_KEY_ENTER);
    CHECK(in_setup());
  }
  press(P08_KEY_ESCAPE);
  CHECK(memcmp(hard, p08.hard_data, sizeof(hard)) == 0);

  P08_power_cycle(&p08);
  settle();
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER); /* Delete all */
  CHECK(in_setup() && installed());
  CHECK(p08.setup[0] == 0); /* The settings only change at the end */
  memcpy(before, p08.hard_data, sizeof(before));

  /* Restart: from the hard drive, although the disk is still there */
  press(P08_KEY_ENTER);
  settle();
  CHECK(!in_setup() && *ram(0xF698) == 2);
  CHECK(p08.setup[0] == 8 && p08.setup[1] == 2 && p08.setup[2] == 0 &&
        p08.setup[3] == 0x1F &&
        p08.setup[4] == (uint8_t)(0x55 + 8 + 2 + 0x1F));
  CHECK(starts_from_hard_drive());
  CHECK(memcmp(before, p08.hard_data, sizeof(before)) == 0);
}

static void test_keep(P08_Model model) {
  make_hard_drive();
  turn_on(model);
  uint8_t settings[5] = {8, 1, 1, 0x2E, 0x55 + 8 + 1 + 1 + 0x2E};
  memcpy(p08.setup, settings, 5);
  P08_power_cycle(&p08);
  settle();
  press(P08_KEY_ENTER);
  press(P08_KEY_ENTER); /* Keep my files */
  CHECK(in_setup() && installed() && user_files());

  /* Without the checkbox, the settings stay */
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER); /* Desktop */
  CHECK(!in_setup() && memcmp(p08.setup, settings, 5) == 0);
  CHECK(starts_from_hard_drive());

  /* Again, now it changes only the first drive */
  P08_insert_disk(&p08, 0, image, sizeof(image), true);
  P08_power_cycle(&p08);
  settle();
  press(P08_KEY_ENTER);
  press(P08_KEY_ENTER);
  CHECK(installed() && user_files());
  press(P08_KEY_ENTER);
  CHECK(p08.setup[1] == 2 && p08.setup[2] == 1 && p08.setup[3] == 0x2E);
  CHECK(starts_from_hard_drive());

  /* Erase everything, the first time it is cancelled */
  P08_insert_disk(&p08, 0, image, sizeof(image), true);
  p08.setup[1] = 0;
  p08.setup[4] -= 2;
  P08_power_cycle(&p08);
  settle();
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  press(P08_KEY_ENTER);
  CHECK(user_files());
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  press(P08_KEY_TAB);
  press(P08_KEY_ENTER);
  CHECK(installed() && !exists("Letter") && !exists("Programs/My game"));
  CHECK(starts_from_hard_drive());
}

static void test_problems(P08_Model model) {
  /* No space: the old system stays */
  static uint8_t filler[0x4F0000];
  make_hard_drive();
  FS08 fs;
  FS08_open(&fs, hard, sizeof(hard));
  FS08_write(&fs, "Big 1", FS08_DATA, filler, sizeof(filler));
  FS08_write(&fs, "Big 2", FS08_DATA, filler,
             FS08_free_space(&fs) - 10 * 1024);
  turn_on(model);
  press(P08_KEY_ENTER);
  press(P08_KEY_ENTER);
  CHECK(asking());
  CHECK(memcmp(hard, p08.hard_data, sizeof(hard)) == 0);
  press(P08_KEY_ENTER);
  CHECK(in_setup() && !asking());

  /* No hard drive */
  P08_eject_disk(&p08, 2);
  press(P08_KEY_ENTER);
  CHECK(asking());
  press(P08_KEY_ENTER);

  /* The disk is taken out during the copying */
  make_hard_drive();
  P08_insert_disk(&p08, 2, hard, sizeof(hard), false);
  press(P08_KEY_ENTER);
  P08_press_key(&p08, P08_KEY_ENTER);
  for (int i = 0; i < 90; i++) {
    P08_run_frame(&p08);
  }
  P08_eject_disk(&p08, 0);
  settle();
  CHECK(asking());
  CHECK(user_files() && user_file("System/Kernel", 20000));
  press(P08_KEY_ENTER);
  P08_insert_disk(&p08, 0, image, sizeof(image), true);
  press(P08_KEY_ENTER);
  press(P08_KEY_ENTER);
  CHECK(!asking() && installed() && user_files());

  /* The program was copied to the hard drive and started there */
  press(P08_KEY_ENTER);
  settle();
  CHECK(*ram(0xF698) == 2);
}

/* The power goes out at any moment. The files of the user are never lost, and
   the installation can be repeated. */
static void test_power(P08_Model model, int part, int parts) {
  make_hard_drive();
  turn_on(model);
  press(P08_KEY_ENTER);
  static P08 start; /* Just before it starts */
  memcpy(&start, &p08, sizeof(p08));
  P08_press_key(&p08, P08_KEY_ENTER);
  int length = 0;
  while (memcmp(p08.hard_data, start.hard_data, 0x200) == 0) {
    P08_run_frame(&p08);
    length++;
    if (length > 3000) {
      CHECK(false);
      return;
    }
  }
  int without_system = 0;
  for (int cut = part; cut < length + 20; cut += parts) {
    memcpy(&p08, &start, sizeof(p08));
    P08_press_key(&p08, P08_KEY_ENTER);
    for (int i = 0; i < cut; i++) {
      P08_run_frame(&p08);
    }
    P08_power_cycle(&p08);
    CHECK(user_files());
    without_system += !exists("System/Kernel") || !exists("System/Desktop");
    settle();
    press(P08_KEY_ENTER);
    press(P08_KEY_ENTER);
    FS08 fs = disk(2);
    (void)fs;
    CHECK(!asking() && user_files() && same_file("System/Kernel") &&
          same_file("System/Desktop") && same_file("Programs/Demo"));
    CHECK(starts_from_hard_drive());
    if (failures) {
      printf("Power cut after %d of %d frames\n", cut, length);
      return;
    }
  }
  printf("Copying: %d frames, a system file is missing in %d of the cuts\n",
         length, without_system);
}

int main(int argc, char *argv[]) {
  if (argc != 4) {
    printf("Usage: %s BUILD_FOLDER MODEL PART\n", argv[0]);
    return 1;
  }
  folder = argv[1];
  P08_Model model = atoi(argv[2]);
  int part = atoi(argv[3]);
  load("desk08.img", image, sizeof(image));
  at.wait_event = find("desk08_kernel.lst", "wait_event");
  at.wait_end = find("desk08_kernel.lst", "window_hit");
  at.pointer_busy = find("desk08_kernel.lst", "pointer_busy");
  at.modal = find("desk08_kernel.lst", "modal");
  at.window_count = find("desk08_kernel.lst", "window_count");

  if (part == 1) {
    test_new(model);
    test_keep(model);
    test_problems(model);
  } else {
    test_power(model, part - 2, 6);
  }
  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
