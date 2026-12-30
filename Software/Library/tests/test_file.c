/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |          _____ ____   ___   ___      |                   |
|                   |         |  ___/ ___| / _ \ ( _ )     |                   |
|                   |         | |_  \___ \| | | |/ _ \     |                   |
|                   |         |  _|  ___) | |_| | (_) |    |                   |
|                   |         |_|   |____/ \___/ \___/     |                   |
|                   |                                      |                   |
|                   |              FILE SYSTEM             |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | test_file.c                                                    |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | FS08 on the P08 and on the PC - test program                   |
+-------------+---------------------------------------------------------------*/

#include "fs08.h"
#include "fs08.h"
#include "p08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The addresses of test_file.A08 */
#define PROGRAM 0x2000
#define COMMAND 0x9000
#define FILE_NEW 0x9010
#define FILE_ENTRY 0x9012
#define NAME 0x9600
#define NEW_NAME 0x9640
#define BUFFER 0x4000
#define BUFFER_SECTORS 40

enum { /* In the order of the list in test_file.A08 */
  MOUNT = 1,
  ROOT,
  OPEN_FOLDER,
  FIRST,
  NEXT,
  CREATE_FOLDER,
  OPEN,
  CREATE,
  READ,
  WRITE,
  CLOSE,
  SWAP,
  DELETE,
  RENAME,
  SPACE,
  MOVE,
  FORMAT,
  READ_SECTOR,
  WRITE_SECTOR,
};

#define ERROR 1 /* The other results are in fs08.h */
#define END 9

static P08 p08;
static uint8_t image[FS08_HARD_SIZE];
static uint8_t shadow[FS08_HARD_SIZE]; /* The PC does the same on this one */
static uint8_t content[200000];
static uint8_t content_2[200000];
static int checks = 0;
static int failures = 0;

static void check(int line, bool ok, const char *what) {
  checks++;
  if (!ok) {
    failures++;
    if (failures <= 20) {
      printf("FAIL line %d: %s\n", line, what);
    }
  }
}

#define CHECK(condition) check(__LINE__, condition, #condition)

static uint8_t *ram(uint16_t addr) {
  return addr < 0xE000 ? &p08.main_ram[addr - 0x2000]
                       : &p08.auto_ram[addr - 0xE000];
}

/* Calls a routine on the P08, returns X */
static uint8_t call(int routine, uint8_t x, uint8_t y, uint8_t z) {
  uint8_t *mailbox = ram(COMMAND);
  mailbox[1] = x;
  mailbox[2] = y;
  mailbox[3] = z;
  mailbox[0] = routine;
  for (int i = 0; i < 6000 && mailbox[0]; i++) {
    P08_run_frame(&p08);
  }
  /* It must come back with an empty stack and O = 0 */
  if (mailbox[0] || mailbox[4] || p08.cpu.regs[C080_S] != 0xFF ||
      (p08.cpu.regs[C080_T] != 0 && p08.cpu.regs[C080_T] < 0xFE)) {
    printf("Routine %d did not return correctly\n", routine);
    exit(1);
  }
  return mailbox[1];
}

static uint8_t call_name(int routine, const char *name, uint8_t x) {
  strcpy((char *)ram(NAME), name);
  return call(routine, x, NAME >> 8, NAME & 0xFF);
}

static void set_address(uint16_t addr) {
  p08.auto_ram[0x1003] = addr >> 8;
  p08.auto_ram[0x1004] = addr & 0xFF;
}

static uint16_t get_address(void) {
  return p08.auto_ram[0x1003] << 8 | p08.auto_ram[0x1004];
}

static bool turn_on(P08_Model model, const char *folder) {
  static uint8_t data[P08_AUTO_ROM_SIZE + 1];
  char path[1024];

  P08_init(&p08, model);
  snprintf(path, sizeof(path), "%s/Release/AUTO.R08", folder);
  FILE *file = fopen(path, "rb");
  if (!file) {
    return false;
  }
  P08_load_rom(&p08, data, fread(data, 1, sizeof(data), file));
  fclose(file);
  for (int i = 0; i < 300; i++) { /* AUTO sets up its services */
    P08_run_frame(&p08);
  }

  snprintf(path, sizeof(path), "%s/Tests/File.E08", folder);
  file = fopen(path, "rb");
  if (!file) {
    return false;
  }
  size_t size = fread(ram(PROGRAM), 1, BUFFER - PROGRAM, file);
  fclose(file);
  p08.cpu.regs[C080_S] = 0xFF;
  p08.cpu.regs[C080_T] = 0x00;
  p08.cpu.regs[C080_O] = 0x00;
  p08.cpu.reg_prg = PROGRAM;

  /* Interrupts all the time: they must not damage anything */
  P08_write(&p08, 0xC003, 1);
  P08_write(&p08, 0xC004, 1);
  return size > 0;
}

static void print_problem(const char *problem) { printf("  %s\n", problem); }

static uint8_t read_file(uint8_t *data, uint32_t size, uint8_t sectors) {
  for (uint32_t done = 0; done < size;) {
    set_address(BUFFER);
    uint8_t result = call(READ, sectors, 0, 0);
    if (result != FS08_OK) {
      return result;
    }
    uint32_t count = size - done;
    if (count > sectors * 512U) {
      count = sectors * 512U;
    }
    if (get_address() != BUFFER + (count + 511) / 512 * 512) {
      return 100;
    }
    memcpy(data + done, ram(BUFFER), count);
    done += count;
  }
  return FS08_OK;
}

static uint8_t write_file(const uint8_t *data, uint32_t size, uint8_t sectors) {
  for (uint32_t done = 0; done < size;) {
    uint32_t count = size - done;
    if (count > sectors * 512U) {
      count = sectors * 512U;
    }
    memcpy(ram(BUFFER), data + done, count);
    set_address(BUFFER);
    uint8_t result = call(WRITE, 0, count >> 8, count & 0xFF);
    if (result != FS08_OK) {
      return result;
    }
    done += count;
  }
  return FS08_OK;
}

static void random_content(uint32_t size) {
  for (uint32_t i = 0; i < size; i++) {
    content[i] = rand() >> 7;
  }
}

/* Are the folders and the files the same on the 2 disks? */
static bool same_folder(const FS08 *a, const FS08_Entry *folder_a,
                        const FS08 *b, const FS08_Entry *folder_b) {
  uint32_t position_a = 0;
  uint32_t position_b = 0;
  FS08_Entry entry_a;
  FS08_Entry entry_b;
  while (FS08_next(a, folder_a, &position_a, &entry_a)) {
    if (!FS08_next(b, folder_b, &position_b, &entry_b) ||
        strcmp(entry_a.name, entry_b.name) != 0 ||
        entry_a.type != entry_b.type || entry_a.size != entry_b.size) {
      return false;
    }
    if (entry_a.type != FS08_FOLDER) {
      FS08_read(a, &entry_a, content);
      FS08_read(b, &entry_b, content_2);
      if (memcmp(content, content_2, entry_a.size) != 0) {
        return false;
      }
    } else if (strcmp(entry_a.name, "..") != 0 &&
               !same_folder(a, &entry_a, b, &entry_b)) {
      return false;
    }
  }
  return !FS08_next(b, folder_b, &position_b, &entry_b);
}

static bool same_disks(const FS08 *a, const FS08 *b) {
  FS08_Entry root_a;
  FS08_Entry root_b;
  return FS08_find(a, "", &root_a) == FS08_OK &&
         FS08_find(b, "", &root_b) == FS08_OK &&
         same_folder(a, &root_a, b, &root_b);
}

static void insert(int drive, const uint8_t *data) {
  P08_insert_disk(&p08, drive, data,
                  drive == P08_HARD_DRIVE ? P08_HARD_SIZE : P08_DISK_SIZE,
                  false);
}

/* The sector routines of AUTO, at every kind of address */
static void test_sectors(void) {
  static const uint16_t addresses[] = {0x4000, 0x4001, 0x5080, 0x60FF};
  insert(0, image);
  random_content(1024);
  for (int i = 0; i < 4; i++) {
    uint16_t addr = addresses[i];
    p08.auto_ram[0x1000] = 0;
    p08.auto_ram[0x1001] = 0;
    p08.auto_ram[0x1002] = 255;
    memset(ram(0x3F00), 0xEE, 0x3000);
    memcpy(ram(addr), content, 512);
    set_address(addr);
    CHECK(call(WRITE_SECTOR, 0, 0, 0) == 0);
    CHECK(memcmp(p08.drives[0].data + 255 * 512, content, 512) == 0);
    CHECK(get_address() == addr + 512);
    CHECK(p08.auto_ram[0x1001] == 1 && p08.auto_ram[0x1002] == 0);

    memset(ram(addr), 0xEE, 512);
    p08.auto_ram[0x1001] = 0;
    p08.auto_ram[0x1002] = 255;
    set_address(addr);
    CHECK(call(READ_SECTOR, 0, 0, 0) == 0);
    CHECK(memcmp(ram(addr), content, 512) == 0);
    CHECK(*ram(addr - 1) == 0xEE && *ram(addr + 512) == 0xEE);
    CHECK(get_address() == addr + 512);
  }
  P08_eject_disk(&p08, 0);
  CHECK(call(READ_SECTOR, 0, 0, 0) == 1);
}

static void test_format(int drive) {
  size_t size = drive == P08_HARD_DRIVE ? FS08_HARD_SIZE : FS08_FLOPPY_SIZE;
  CHECK(call(MOUNT, drive, 0, 0) == ERROR);
  CHECK(call_name(FORMAT, "Name", drive) == ERROR);

  memset(image, 0xA5, sizeof(image));
  insert(drive, image);
  CHECK(call(MOUNT, drive, 0, 0) == FS08_NO_FS);
  CHECK(call_name(FORMAT, "Longer name!!", drive) == FS08_BAD_NAME);
  CHECK(call_name(FORMAT, "", drive) == FS08_BAD_NAME);
  CHECK(p08.drives[drive].data[0] == 0xA5);
  CHECK(call_name(FORMAT, "Long name 12", drive) == FS08_OK);

  /* The same as on the PC, except for the bytes that are not used */
  CHECK(FS08_format(shadow, size, "Long name 12") == FS08_OK);
  uint8_t *data = p08.drives[drive].data;
  FS08 fs;
  CHECK(FS08_open(&fs, data, size) == FS08_OK);
  CHECK(memcmp(data, shadow, 512) == 0);
  CHECK(memcmp(data + 8 * 512, shadow + 8 * 512,
               fs.first_data - 8 * 512 + fs.block_size) == 0);
  CHECK(FS08_check(&fs, print_problem) == 0);
  CHECK(call(MOUNT, drive, 0, 0) == FS08_OK);
}

static void test_files(int drive) {
  uint8_t *data = p08.drives[drive].data;
  size_t size = p08.drives[drive].size;
  FS08 fs;
  FS08_format(image, size, "Test");
  insert(drive, image);
  FS08_open(&fs, data, size);
  CHECK(call(MOUNT, drive, 0, 0) == FS08_OK);
  CHECK(call(FIRST, 0, 0, 0) == END);

  /* Names */
  static const char *const bad_names[] = {
      "",        "a/b.T08", "12345678901234567.T08", "Tab\t.T08", "\x7F.T08",
      "Hello",   ".T08",    "Hello.T8",              "Hello.108",  "Hello.T80",
      "Hello.T", "Hello-T08"};
  for (int i = 0; i < 12; i++) {
    CHECK(call_name(CREATE, bad_names[i], 0) == FS08_BAD_NAME);
  }
  CHECK(call_name(CREATE, "..", 0) == FS08_DENIED);
  CHECK(call_name(CREATE_FOLDER, "Folder.T08", 0) == FS08_BAD_NAME);
  CHECK(call_name(CREATE, "1234567890123456.t08", 0) == FS08_OK);
  CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
  CHECK(call_name(CREATE, "Hello.t08", 0) == FS08_OK);
  CHECK(call(READ, 1, 0, 0) == FS08_DENIED); /* It is being written */
  strcpy((char *)content, "Hello!");
  CHECK(write_file(content, 6, 1) == FS08_OK);
  CHECK(call(WRITE, 0, 0, 1) == FS08_DENIED); /* After a partial sector */
  CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
  CHECK(call(WRITE, 0, 0, 1) == FS08_DENIED); /* It is closed */
  CHECK(call_name(CREATE, "HELLO.T08", 0) == FS08_EXISTS);
  CHECK(call_name(OPEN, "hello2.t08", 0) == FS08_NOT_FOUND);
  CHECK(call_name(OPEN, "Hell", 0) == FS08_NOT_FOUND);
  CHECK(call_name(OPEN, "hELLo.T08", 0) == FS08_OK);
  CHECK(strcmp((char *)ram(FILE_ENTRY), "Hello.t08") == 0);
  CHECK(ram(FILE_ENTRY)[21] == 'T' && ram(FILE_ENTRY)[26] == 6);
  CHECK(call(WRITE, 0, 0, 1) == FS08_DENIED); /* It is being read */
  CHECK(read_file(content_2, 6, 1) == FS08_OK);
  CHECK(memcmp(content_2, "Hello!", 6) == 0);
  CHECK(call(READ, 1, 0, 0) == END);

  /* Renaming */
  *ram(FILE_NEW) = NEW_NAME >> 8;
  *ram(FILE_NEW + 1) = NEW_NAME & 0xFF;
  static const struct {
    const char *from;
    const char *to;
    uint8_t result;
  } names[] = {{"Hello.t08", "1234567890123456.t08", FS08_EXISTS},
               {"Hello.t08", "HeLLo.t08", FS08_OK},
               {"hello.t08", "Bye.s08", FS08_OK},
               {"Hello.t08", "Bye 2.t08", FS08_NOT_FOUND},
               {"Hello.t08", "Bye.s08", FS08_NOT_FOUND},
               {"Bye.s08", "..", FS08_DENIED},
               {"..", "Bye 2", FS08_DENIED},
               {"Bye.s08", "a/b.t08", FS08_BAD_NAME},
               {"Bye.s08", "Bye", FS08_BAD_NAME},
               {"Bye.s08", "Hello.E08", FS08_OK}};
  for (int i = 0; i < 10; i++) {
    strcpy((char *)ram(NEW_NAME), names[i].to);
    CHECK(call_name(RENAME, names[i].from, 0) == names[i].result);
  }
  FS08_Entry entry;
  CHECK(FS08_find(&fs, "Hello.e08", &entry) == FS08_OK && entry.size == 6);
  CHECK(strcmp(entry.name, "Hello.E08") == 0 && entry.type == 'E');

  /* Folders */
  CHECK(call_name(OPEN_FOLDER, "..", 0) == FS08_NOT_FOUND);
  CHECK(call_name(OPEN_FOLDER, "Hello.E08", 0) == FS08_DENIED);
  CHECK(call_name(CREATE_FOLDER, "Games", 0) == FS08_OK);
  CHECK(call_name(CREATE_FOLDER, "GAMES", 0) == FS08_EXISTS);
  strcpy((char *)ram(NEW_NAME), "Games.T08");
  CHECK(call_name(RENAME, "Games", 0) == FS08_BAD_NAME);
  CHECK(call_name(OPEN, "Games", 0) == FS08_DENIED);
  CHECK(call_name(OPEN_FOLDER, "games", 0) == FS08_OK);
  CHECK(call_name(CREATE_FOLDER, "Inside", 0) == FS08_OK);
  CHECK(call_name(OPEN_FOLDER, "Inside", 0) == FS08_OK);
  CHECK(call_name(DELETE, "..", 0) == FS08_DENIED);
  CHECK(call_name(CREATE, "Deep.w08", 0) == FS08_OK);
  CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
  CHECK(FS08_find(&fs, "Games/Inside/Deep.W08", &entry) == FS08_OK);
  CHECK(call_name(OPEN_FOLDER, "..", 0) == FS08_OK);
  CHECK(call_name(DELETE, "Inside", 0) == FS08_NOT_EMPTY);
  CHECK(call_name(OPEN_FOLDER, "Inside", 0) == FS08_OK);
  CHECK(call_name(DELETE, "Deep.w08", 0) == FS08_OK);
  CHECK(call(ROOT, 0, 0, 0) == FS08_OK);
  CHECK(call_name(OPEN_FOLDER, "Games", 0) == FS08_OK);
  CHECK(call_name(DELETE, "Inside", 0) == FS08_OK);
  CHECK(FS08_check(&fs, print_problem) == 0);

  /* A long folder: list, delete every second, then the free places are used
     again */
  char name[32];
  for (int i = 0; i < 40; i++) {
    sprintf(name, "File %d.%c08", i, i % 2 ? 'I' : 'E');
    CHECK(call_name(CREATE, name, 0) == FS08_OK);
    CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
  }
  for (int i = 0; i < 40; i += 2) {
    sprintf(name, "File %d.%c08", i, i % 2 ? 'I' : 'E');
    CHECK(call_name(DELETE, name, 0) == FS08_OK);
  }
  uint8_t result = call(FIRST, 0, 0, 0);
  CHECK(result == FS08_OK && strcmp((char *)ram(FILE_ENTRY), "..") == 0);
  for (int i = 1; i < 40; i += 2) {
    sprintf(name, "File %d.%c08", i, i % 2 ? 'I' : 'E');
    result = call(NEXT, 0, 0, 0);
    CHECK(result == FS08_OK && strcmp((char *)ram(FILE_ENTRY), name) == 0);
  }
  CHECK(call(NEXT, 0, 0, 0) == END);
  uint32_t before = FS08_free_space(&fs);
  CHECK(call_name(CREATE, "New.T08", 0) == FS08_OK);
  CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
  CHECK(FS08_free_space(&fs) == before);
  CHECK(FS08_check(&fs, print_problem) == 0);

  /* Another disk in the same drive is noticed */
  memset(image, 0, sizeof(image));
  FS08_format(image, size, "Other");
  insert(drive, image);
  CHECK(call(MOUNT, drive, 0, 0) == FS08_OK);
  CHECK(call_name(OPEN, "New.T08", 0) == FS08_NOT_FOUND);
  p08.drives[drive].protected = true;
  CHECK(call_name(CREATE, "New.T08", 0) == ERROR);
  CHECK(call_name(CREATE_FOLDER, "New", 0) == ERROR);
  p08.drives[drive].protected = false;
  CHECK(call(FIRST, 0, 0, 0) == END);
  FS08_open(&fs, data, size);
  CHECK(FS08_check(&fs, print_problem) == 0);
  CHECK(call_name(CREATE, "New.T08", 0) == FS08_OK);
  P08_eject_disk(&p08, drive);
  CHECK(write_file(content, 100, 1) == ERROR);
  CHECK(call(CLOSE, 0, 0, 0) == ERROR);
  CHECK(call(FIRST, 0, 0, 0) == ERROR);
}

/* Copies a file between 2 drives, with 2 open files */
static void test_copy(void) {
  FS08_format(image, FS08_FLOPPY_SIZE, "Source");
  FS08 fs;
  FS08_open(&fs, image, FS08_FLOPPY_SIZE);
  random_content(100001);
  FS08_write(&fs, "Big file.I08", content, 100001);
  insert(0, image);
  FS08_format(image, FS08_HARD_SIZE, "Hard drive");
  insert(P08_HARD_DRIVE, image);

  CHECK(call(MOUNT, 0, 0, 0) == FS08_OK);
  CHECK(call_name(OPEN, "Big file.I08", 0) == FS08_OK);
  CHECK(call(SWAP, 0, 0, 0) == FS08_OK);
  CHECK(call(MOUNT, P08_HARD_DRIVE, 0, 0) == FS08_OK);
  CHECK(call_name(CREATE, "Copy.I08", 0) == FS08_OK);
  uint64_t start = p08.cycles;
  for (int left = 100001; left > 0; left -= BUFFER_SECTORS * 512) {
    int count = left < BUFFER_SECTORS * 512 ? left : BUFFER_SECTORS * 512;
    CHECK(call(SWAP, 0, 0, 0) == FS08_OK);
    set_address(BUFFER);
    CHECK(call(READ, BUFFER_SECTORS, 0, 0) == FS08_OK);
    CHECK(call(SWAP, 0, 0, 0) == FS08_OK);
    set_address(BUFFER);
    CHECK(call(WRITE, 0, count >> 8, count & 0xFF) == FS08_OK);
  }
  CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
  /* 98K from a floppy disk to the hard drive */
  CHECK(p08.cycles - start < 9 * P08_CLOCK_HZ);

  FS08_Entry entry;
  FS08_open(&fs, p08.drives[P08_HARD_DRIVE].data, FS08_HARD_SIZE);
  CHECK(FS08_find(&fs, "Copy.I08", &entry) == FS08_OK);
  CHECK(entry.size == 100001 && entry.type == 'I');
  FS08_read(&fs, &entry, content_2);
  CHECK(memcmp(content, content_2, 100001) == 0);
  CHECK(FS08_check(&fs, print_problem) == 0);

  /* A 20K program from the hard drive */
  CHECK(call_name(OPEN, "Copy.I08", 0) == FS08_OK);
  set_address(BUFFER);
  start = p08.cycles;
  CHECK(call(READ, BUFFER_SECTORS, 0, 0) == FS08_OK);
  CHECK(p08.cycles - start < P08_CLOCK_HZ / 2);
}

/* Random work: the P08 and the PC must get the same results */
static void test_random(int drive, int steps) {
  uint8_t *data = p08.drives[drive].data;
  size_t size = p08.drives[drive].size;
  FS08_format(image, size, "Random");
  insert(drive, image);
  memcpy(shadow, image, size);
  FS08 fs;
  FS08 pc;
  FS08_open(&fs, data, size);
  FS08_open(&pc, shadow, size);
  CHECK(call(MOUNT, drive, 0, 0) == FS08_OK);

  char folder[256] = ""; /* Path of the selected one, with a / at the end */
  int full = 0;
  int moved = 0;
  for (int i = 0; i < steps; i++) {
    char name[32];
    char path[300];
    static const char *const types[] = {"", ".T08", ".w08", ".E8"};
    sprintf(name, "%s %d%s", rand() % 2 ? "File" : "FILE", rand() % 15,
            types[rand() % 25 ? rand() % 3 : 3]);
    sprintf(path, "%s%s", folder, name);
    FS08_Entry entry;
    bool exists = FS08_find(&pc, path, &entry) == FS08_OK;
    bool is_folder = exists && entry.type == FS08_FOLDER;
    uint8_t expected;
    uint8_t result;

    int action = rand() % 18;
    if (action < 8) { /* A new file */
      uint32_t length = rand() % 3 ? rand() % 45000 : rand() % 4 * 512;
      random_content(length);
      expected = exists ? FS08_EXISTS
                        : FS08_write(&pc, path, content, length);
      result = call_name(CREATE, name, 0);
      if (result == FS08_OK) {
        result = write_file(content, length, 1 + rand() % BUFFER_SECTORS);
        CHECK(call(CLOSE, 0, 0, 0) == FS08_OK);
        if (result == FS08_FULL) {
          CHECK(FS08_check(&fs, print_problem) == 0);
          CHECK(call_name(DELETE, name, 0) == FS08_OK);
        }
      }
    } else if (action < 11) {
      expected = FS08_delete(&pc, path);
      result = call_name(DELETE, name, 0);
    } else if (action == 11) {
      expected = FS08_create_folder(&pc, path);
      result = call_name(CREATE_FOLDER, name, 0);
    } else if (action == 12) { /* Enter or leave a folder */
      size_t length = strlen(folder);
      if (is_folder && length < 200) {
        expected = FS08_OK;
        result = call_name(OPEN_FOLDER, name, 0);
        sprintf(folder + length, "%s/", name);
      } else if (length > 0) {
        expected = FS08_OK;
        result = call_name(OPEN_FOLDER, "..", 0);
        folder[length - 1] = '\0';
        char *slash = strrchr(folder, '/');
        *(slash ? slash + 1 : folder) = '\0';
      } else {
        expected = exists ? FS08_DENIED : FS08_NOT_FOUND;
        result = call_name(OPEN_FOLDER, name, 0);
      }
    } else if (action == 13) {
      char *new_name = (char *)ram(NEW_NAME);
      sprintf(new_name, "File %d%s", rand() % 15, types[rand() % 3]);
      *ram(FILE_NEW) = NEW_NAME >> 8;
      *ram(FILE_NEW + 1) = NEW_NAME & 0xFF;
      expected = FS08_rename(&pc, path, new_name);
      result = call_name(RENAME, name, 0);
    } else if (action == 14) {
      expected = FS08_free_space(&fs) / 1024 & 0xFF;
      call(SPACE, 0, 0, 0);
      result = ram(COMMAND)[3];
      CHECK(ram(COMMAND)[2] == FS08_free_space(&fs) / 1024 >> 8);
    } else if (action > 15) { /* To the folder above, or to one in this folder */
      static char to[300];
      snprintf(to, sizeof(to), "%s", folder);
      char *slash = NULL;
      if (action == 16) {
        if (to[0]) {
          to[strlen(to) - 1] = '\0';
        }
        slash = strrchr(to, '/');
        *(slash ? slash : to) = '\0';
      } else {
        sprintf(to + strlen(to), "File %d", rand() % 15);
      }
      FS08_Entry target;
      if (FS08_find(&fs, to, &target) != FS08_OK ||
          target.type != FS08_FOLDER || (exists && target.first == entry.first)) {
        continue;
      }
      *ram(FILE_NEW) = target.first >> 8;
      *ram(FILE_NEW + 1) = target.first & 0xFF;
      expected = FS08_move(&pc, path, to);
      result = call_name(MOVE, name, 0);
      moved += result == FS08_OK;
      if (result == FS08_OK || result == FS08_EXISTS || result == FS08_FULL) {
        snprintf(folder, sizeof(folder), "%s%s", to, to[0] ? "/" : "");
      }
    } else { /* Read */
      expected = !exists ? FS08_NOT_FOUND : is_folder ? FS08_DENIED : FS08_OK;
      result = call_name(OPEN, name, 0);
      if (result == FS08_OK && expected == FS08_OK) {
        CHECK(read_file(content_2, entry.size, 1 + rand() % BUFFER_SECTORS) ==
              FS08_OK);
        CHECK(call(READ, 1, 0, 0) == END);
        FS08_read(&pc, &entry, content);
        CHECK(memcmp(content, content_2, entry.size) == 0);
      }
    }
    CHECK(result == expected);
    CHECK(FS08_check(&fs, print_problem) == 0);
    if (expected == FS08_FULL) {
      full++;
      memcpy(shadow, data, size); /* The P08 can keep a longer folder */
    }
    if (failures) {
      printf("Drive %d, step %d, action %d: %s is %d, expected %d\n", drive, i,
             action, path, result, expected);
      return;
    }
    if (i % 10 == 0 || i == steps - 1) {
      CHECK(same_disks(&fs, &pc));
    }
  }
  CHECK(moved > 5);
  CHECK(drive == P08_HARD_DRIVE || full > 0);
}

int main(int argc, char *argv[]) {
  if (argc != 2) {
    printf("Usage: %s BUILD_FOLDER\n", argv[0]);
    return 1;
  }
  srand(8);
  for (int model = P08_MODEL_1; model <= P08_MODEL_2; model++) {
    if (!turn_on(model, argv[1])) {
      printf("Cannot open the programs in %s\n", argv[1]);
      return 1;
    }
    test_sectors();
    test_format(0);
    test_format(P08_HARD_DRIVE);
    test_files(1 - model % 2);
    test_files(P08_HARD_DRIVE);
    test_copy();
  }
  test_random(1, 1500);
  test_random(P08_HARD_DRIVE, 700);

  printf("%d checks, %d failed\n", checks, failures);
  return failures != 0;
}
