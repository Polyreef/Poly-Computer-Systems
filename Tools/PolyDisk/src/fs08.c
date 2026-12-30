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
| FILE        | fs08.c                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | FS08 file system - source file                                 |
+-------------+---------------------------------------------------------------*/

#include "fs08.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define VERSION 0x10 // 1.0
#define ROOT 1
#define LAST 0xFFFF
#define ENTRY_SIZE 32

enum { // Places in the header
  HEADER_VERSION = 4,
  HEADER_BLOCK_SIZE = 5,
  HEADER_BLOCKS = 6,
  HEADER_TABLE = 8,
  HEADER_FIRST_DATA = 10,
  HEADER_LABEL = 12,
  HEADER_SIZE = 25,
};

enum { // Places in an entry
  ENTRY_TYPE = 21,
  ENTRY_FIRST = 22,
  ENTRY_BYTES = 24,
};

static uint16_t get16(const uint8_t *data) { return data[0] << 8 | data[1]; }

static void set16(uint8_t *data, uint16_t value) {
  data[0] = value >> 8;
  data[1] = value & 0xFF;
}

static uint8_t *block_data(const FS08 *fs, uint32_t block) {
  return fs->data + fs->first_data + (block - 1) * fs->block_size;
}

static bool is_block(const FS08 *fs, uint32_t block) {
  return block >= 1 && block <= fs->blocks;
}

static uint16_t get_next(const FS08 *fs, uint32_t block) {
  return get16(fs->data + fs->table + block * 2);
}

static void set_next(FS08 *fs, uint32_t block, uint16_t next) {
  set16(fs->data + fs->table + block * 2, next);
}

const char *FS08_error(FS08_Result result) {
  switch (result) {
  case FS08_OK:
    return "No error";
  case FS08_NOT_FOUND:
    return "File or folder not found";
  case FS08_EXISTS:
    return "The name is already used";
  case FS08_FULL:
    return "The disk is full";
  case FS08_NO_FS:
    return "Not an FS08 disk";
  case FS08_BAD_NAME:
    return "Wrong name";
  case FS08_DENIED:
    return "Not possible with this file or folder";
  case FS08_NOT_EMPTY:
    return "The folder is not empty";
  }
  return "Unknown error";
}

static char capital(char c) { return c >= 'a' && c <= 'z' ? c - 'a' + 'A' : c; }

static bool is_name(const char *name, size_t length) {
  if (length == 0 || length > FS08_NAME_LENGTH) {
    return false;
  }
  for (size_t i = 0; i < length; i++) {
    if (name[i] < 0x20 || name[i] > 0x7E || name[i] == '/') {
      return false;
    }
  }
  return true;
}

uint8_t FS08_type(const char *name) {
  size_t length = strlen(name);
  const char *end = name + length - 4;
  if (length < 5 || end[0] != '.' || end[2] != '0' || end[3] != '8') {
    return FS08_FOLDER;
  }
  char letter = capital(end[1]);
  return letter >= 'A' && letter <= 'Z' ? letter : FS08_FOLDER;
}

FS08_Result FS08_format(uint8_t *data, size_t size, const char *label) {
  if (size != FS08_FLOPPY_SIZE && size != FS08_HARD_SIZE) {
    return FS08_NO_FS;
  }
  if (!is_name(label, strlen(label)) || strlen(label) > FS08_LABEL_LENGTH) {
    return FS08_BAD_NAME;
  }

  bool hard = size == FS08_HARD_SIZE;
  memset(data, 0, size);
  uint8_t *header = data + FS08_HEADER;
  memcpy(header, "FS08", 4);
  header[HEADER_VERSION] = VERSION;
  header[HEADER_BLOCK_SIZE] = hard ? 4 : 1;
  set16(header + HEADER_BLOCKS, hard ? 5113 : 709);
  set16(header + HEADER_TABLE, FS08_BOOT_SECTORS);
  set16(header + HEADER_FIRST_DATA, hard ? 28 : 11);
  memcpy(header + HEADER_LABEL, label, strlen(label));

  FS08 fs;
  FS08_Result result = FS08_open(&fs, data, size);
  if (result == FS08_OK) {
    set_next(&fs, 0, LAST);
    set_next(&fs, ROOT, LAST);
  }
  return result;
}

FS08_Result FS08_open(FS08 *fs, uint8_t *data, size_t size) {
  if (size != FS08_FLOPPY_SIZE && size != FS08_HARD_SIZE) {
    return FS08_NO_FS;
  }
  const uint8_t *header = data + FS08_HEADER;
  if (memcmp(header, "FS08", 4) != 0 || header[HEADER_VERSION] != VERSION) {
    return FS08_NO_FS;
  }

  fs->data = data;
  fs->block_size = header[HEADER_BLOCK_SIZE] * FS08_SECTOR_SIZE;
  fs->blocks = get16(header + HEADER_BLOCKS);
  fs->table = get16(header + HEADER_TABLE) * FS08_SECTOR_SIZE;
  fs->first_data = get16(header + HEADER_FIRST_DATA) * FS08_SECTOR_SIZE;

  /* Nothing may lead out of the image */
  if (fs->block_size == 0 || fs->blocks == 0 ||
      header[HEADER_LABEL + FS08_LABEL_LENGTH] != 0 ||
      fs->table < FS08_SECTOR_SIZE ||
      fs->table + (fs->blocks + 1) * 2 > fs->first_data ||
      fs->first_data + (uint64_t)fs->blocks * fs->block_size > size) {
    return FS08_NO_FS;
  }
  return FS08_OK;
}

const char *FS08_label(const FS08 *fs) {
  return (const char *)fs->data + FS08_HEADER + HEADER_LABEL;
}

static uint32_t free_blocks(const FS08 *fs) {
  uint32_t count = 0;
  for (uint32_t i = 1; i <= fs->blocks; i++) {
    count += get_next(fs, i) == 0;
  }
  return count;
}

uint32_t FS08_free_space(const FS08 *fs) {
  return free_blocks(fs) * fs->block_size;
}

static FS08_Entry root_entry(void) {
  FS08_Entry root = {.type = FS08_FOLDER, .first = ROOT};
  return root;
}

static void load_entry(const FS08 *fs, uint32_t place, FS08_Entry *entry) {
  const uint8_t *data = fs->data + place;
  memcpy(entry->name, data, FS08_NAME_LENGTH);
  entry->name[FS08_NAME_LENGTH] = '\0';
  entry->type = data[ENTRY_TYPE];
  entry->first = get16(data + ENTRY_FIRST);
  entry->size = data[ENTRY_BYTES] << 16 | get16(data + ENTRY_BYTES + 1);
  entry->place = place;
}

static void store_entry(FS08 *fs, const FS08_Entry *entry) {
  uint8_t *data = fs->data + entry->place;
  memset(data, 0, ENTRY_SIZE);
  memcpy(data, entry->name, strlen(entry->name));
  data[ENTRY_TYPE] = entry->type;
  set16(data + ENTRY_FIRST, entry->first);
  data[ENTRY_BYTES] = entry->size >> 16;
  set16(data + ENTRY_BYTES + 1, entry->size & 0xFFFF);
}

/* Returns the place of an entry, free ones too, or 0 after the last one. A
   damaged folder that never ends is stopped. */
static uint32_t entry_place(const FS08 *fs, uint16_t first, uint32_t number) {
  uint32_t entries = fs->block_size / ENTRY_SIZE;
  uint32_t skip = number / entries;
  uint32_t block = first;
  for (uint32_t i = 0; i < skip && i <= fs->blocks && is_block(fs, block); i++) {
    block = get_next(fs, block);
  }
  if (!is_block(fs, block) || skip > fs->blocks) {
    return 0;
  }
  return block_data(fs, block) - fs->data + number % entries * ENTRY_SIZE;
}

bool FS08_next(const FS08 *fs, const FS08_Entry *folder, uint32_t *position,
               FS08_Entry *entry) {
  uint32_t place;
  while ((place = entry_place(fs, folder->first, *position)) != 0) {
    (*position)++;
    if (fs->data[place] != 0) {
      load_entry(fs, place, entry);
      return true;
    }
  }
  return false;
}

static bool same_name(const char *a, const char *b, size_t length) {
  for (size_t i = 0; i < length; i++) {
    if (capital(a[i]) != capital(b[i]) || a[i] == '\0') {
      return false;
    }
  }
  return a[length] == '\0';
}

static bool find_name(const FS08 *fs, const FS08_Entry *folder,
                      const char *name, size_t length, FS08_Entry *entry) {
  uint32_t position = 0;
  while (FS08_next(fs, folder, &position, entry)) {
    if (same_name(entry->name, name, length)) {
      return true;
    }
  }
  return false;
}

/* Finds the folder that contains the last name of the path */
static FS08_Result find_folder(const FS08 *fs, const char *path,
                               FS08_Entry *folder, const char **name) {
  *folder = root_entry();
  while (*path == '/') {
    path++;
  }

  const char *slash;
  while ((slash = strchr(path, '/')) != NULL) {
    FS08_Entry entry;
    if (!find_name(fs, folder, path, slash - path, &entry)) {
      return FS08_NOT_FOUND;
    }
    if (entry.type != FS08_FOLDER) {
      return FS08_DENIED;
    }
    *folder = entry;
    path = slash + 1;
  }
  *name = path;
  return FS08_OK;
}

FS08_Result FS08_find(const FS08 *fs, const char *path, FS08_Entry *entry) {
  FS08_Entry folder;
  const char *name;
  FS08_Result result = find_folder(fs, path, &folder, &name);
  if (result != FS08_OK) {
    return result;
  }
  if (*name == '\0') { /* "", "/" or "Folder/" */
    *entry = folder;
    return FS08_OK;
  }
  return find_name(fs, &folder, name, strlen(name), entry) ? FS08_OK
                                                           : FS08_NOT_FOUND;
}

void FS08_read(const FS08 *fs, const FS08_Entry *entry, uint8_t *buffer) {
  uint32_t left = entry->size;
  uint32_t block = entry->first;
  while (left > 0 && is_block(fs, block)) {
    uint32_t count = left < fs->block_size ? left : fs->block_size;
    memcpy(buffer, block_data(fs, block), count);
    buffer += count;
    left -= count;
    block = get_next(fs, block);
  }
  memset(buffer, 0, left); /* Only if it is damaged */
}

/* The caller has checked that there is one */
static uint16_t allocate(FS08 *fs) {
  uint32_t block = 1;
  while (get_next(fs, block) != 0) {
    block++;
  }
  set_next(fs, block, LAST);
  memset(block_data(fs, block), 0, fs->block_size);
  return block;
}

static void free_chain(FS08 *fs, uint32_t block) {
  while (is_block(fs, block)) {
    uint32_t next = get_next(fs, block);
    set_next(fs, block, 0);
    block = next;
  }
}

/* Finds a free entry in the folder, or makes it longer. Needs 1 free block at
   most. */
static uint32_t free_entry(FS08 *fs, const FS08_Entry *folder) {
  uint32_t place;
  for (uint32_t i = 0; (place = entry_place(fs, folder->first, i)) != 0; i++) {
    if (fs->data[place] == 0) {
      return place;
    }
  }
  uint32_t last = folder->first;
  while (is_block(fs, get_next(fs, last))) {
    last = get_next(fs, last);
  }
  uint16_t block = allocate(fs);
  set_next(fs, last, block);
  return block_data(fs, block) - fs->data;
}

static bool has_free_entry(const FS08 *fs, const FS08_Entry *folder) {
  uint32_t place;
  for (uint32_t i = 0; (place = entry_place(fs, folder->first, i)) != 0; i++) {
    if (fs->data[place] == 0) {
      return true;
    }
  }
  return false;
}

/* Checks if the path can be created, and finds its folder. If a file already
   exists there, *old is its entry, otherwise old->place is 0. */
static FS08_Result prepare(FS08 *fs, const char *path, FS08_Entry *folder,
                           const char **name, FS08_Entry *old) {
  old->place = 0;
  FS08_Result result = find_folder(fs, path, folder, name);
  if (result != FS08_OK) {
    return result;
  }
  if (!is_name(*name, strlen(*name))) {
    return FS08_BAD_NAME;
  }
  if (strcmp(*name, "..") == 0) {
    return FS08_DENIED;
  }
  if (!find_name(fs, folder, *name, strlen(*name), old)) {
    old->place = 0;
  }
  return FS08_OK;
}

FS08_Result FS08_write(FS08 *fs, const char *path, const uint8_t *data,
                       uint32_t size) {
  FS08_Entry folder;
  FS08_Entry old;
  const char *name;
  FS08_Result result = prepare(fs, path, &folder, &name, &old);
  if (result != FS08_OK) {
    return result;
  }
  if (old.place && old.type == FS08_FOLDER) {
    return FS08_DENIED;
  }
  uint8_t type = FS08_type(name);
  if (type == FS08_FOLDER) {
    return FS08_BAD_NAME;
  }

  /* Check the space first, so a failed write keeps the old file */
  uint32_t needed = size / fs->block_size + (size % fs->block_size != 0);
  uint32_t available = free_blocks(fs);
  if (old.place) {
    for (uint32_t block = old.first; is_block(fs, block) &&
                                     available <= fs->blocks;
         block = get_next(fs, block)) {
      available++;
    }
  } else {
    needed += !has_free_entry(fs, &folder);
  }
  if (needed > available || size > FS08_MAX_SIZE) {
    return FS08_FULL;
  }

  FS08_Entry entry = {.type = type, .size = size, .place = old.place};
  if (old.place) {
    free_chain(fs, old.first);
  } else {
    entry.place = free_entry(fs, &folder);
  }
  memcpy(entry.name, name, strlen(name) + 1);

  uint16_t last = 0;
  while (size > 0) {
    uint32_t count = size < fs->block_size ? size : fs->block_size;
    uint16_t block = allocate(fs);
    memcpy(block_data(fs, block), data, count);
    if (last) {
      set_next(fs, last, block);
    } else {
      entry.first = block;
    }
    last = block;
    data += count;
    size -= count;
  }
  store_entry(fs, &entry);
  return FS08_OK;
}

FS08_Result FS08_create_folder(FS08 *fs, const char *path) {
  FS08_Entry folder;
  FS08_Entry old;
  const char *name;
  FS08_Result result = prepare(fs, path, &folder, &name, &old);
  if (result != FS08_OK) {
    return result;
  }
  if (old.place) {
    return FS08_EXISTS;
  }
  if (FS08_type(name) != FS08_FOLDER) {
    return FS08_BAD_NAME;
  }
  if (free_blocks(fs) < (has_free_entry(fs, &folder) ? 1U : 2U)) {
    return FS08_FULL;
  }

  FS08_Entry entry = {.type = FS08_FOLDER, .place = free_entry(fs, &folder)};
  memcpy(entry.name, name, strlen(name) + 1);
  entry.first = allocate(fs);
  store_entry(fs, &entry);

  /* The first entry leads back */
  FS08_Entry up = {.name = "..", .type = FS08_FOLDER, .first = folder.first};
  up.place = block_data(fs, entry.first) - fs->data;
  store_entry(fs, &up);
  return FS08_OK;
}

FS08_Result FS08_delete(FS08 *fs, const char *path) {
  FS08_Entry folder;
  FS08_Entry entry;
  const char *name;
  FS08_Result result = prepare(fs, path, &folder, &name, &entry);
  if (result != FS08_OK) {
    return result;
  }
  if (!entry.place) {
    return FS08_NOT_FOUND;
  }
  if (entry.type == FS08_FOLDER) {
    uint32_t position = 0;
    FS08_Entry inside;
    while (FS08_next(fs, &entry, &position, &inside)) {
      if (strcmp(inside.name, "..") != 0) {
        return FS08_NOT_EMPTY;
      }
    }
  }
  fs->data[entry.place] = 0;
  free_chain(fs, entry.first);
  return FS08_OK;
}

FS08_Result FS08_rename(FS08 *fs, const char *path, const char *name) {
  FS08_Entry folder;
  FS08_Entry entry;
  FS08_Entry other;
  const char *old_name;
  FS08_Result result = prepare(fs, path, &folder, &old_name, &entry);
  if (result != FS08_OK) {
    return result;
  }
  if (!entry.place) {
    return FS08_NOT_FOUND;
  }
  if (!is_name(name, strlen(name))) {
    return FS08_BAD_NAME;
  }
  if (strcmp(name, "..") == 0) {
    return FS08_DENIED;
  }
  if (find_name(fs, &folder, name, strlen(name), &other) &&
      other.place != entry.place) {
    return FS08_EXISTS;
  }
  uint8_t type = FS08_type(name);
  if ((type == FS08_FOLDER) != (entry.type == FS08_FOLDER)) {
    return FS08_BAD_NAME;
  }
  memcpy(entry.name, name, strlen(name) + 1);
  entry.type = type;
  store_entry(fs, &entry);
  return FS08_OK;
}

FS08_Result FS08_move(FS08 *fs, const char *path, const char *to) {
  FS08_Entry folder;
  FS08_Entry entry;
  FS08_Entry target;
  FS08_Entry other;
  const char *name;
  FS08_Result result = prepare(fs, path, &folder, &name, &entry);
  if (result == FS08_OK && !entry.place) {
    result = FS08_NOT_FOUND;
  }
  if (result == FS08_OK) {
    result = FS08_find(fs, to, &target);
  }
  if (result != FS08_OK) {
    return result;
  }
  if (target.type != FS08_FOLDER) {
    return FS08_DENIED;
  }

  /* It cannot go into itself: the way up from there must not have it */
  FS08_Entry up = target;
  while (entry.type == FS08_FOLDER && up.first != entry.first &&
         find_name(fs, &up, "..", 2, &other)) {
    up = other;
  }
  if (entry.type == FS08_FOLDER && up.first == entry.first) {
    return FS08_DENIED;
  }
  if (find_name(fs, &target, entry.name, strlen(entry.name), &other)) {
    return FS08_EXISTS;
  }
  if (!has_free_entry(fs, &target) && free_blocks(fs) == 0) {
    return FS08_FULL;
  }
  uint32_t old_place = entry.place;
  entry.place = free_entry(fs, &target);
  store_entry(fs, &entry);
  fs->data[old_place] = 0;
  if (entry.type == FS08_FOLDER) {
    find_name(fs, &entry, "..", 2, &other);
    other.first = target.first;
    store_entry(fs, &other);
  }
  return FS08_OK;
}

bool FS08_install_boot(FS08 *fs, const uint8_t *program, size_t size) {
  if (size < FS08_SECTOR_SIZE || size > FS08_BOOT_SECTORS * FS08_SECTOR_SIZE ||
      program[0x1FD] * FS08_SECTOR_SIZE < (int)size || program[0x1FD] > 8 ||
      program[0x1FE] != 0x50 || program[0x1FF] != 0x08) {
    return false;
  }
  for (int i = 0; i < HEADER_SIZE; i++) {
    if (program[FS08_HEADER + i] != 0) {
      return false;
    }
  }

  uint8_t header[HEADER_SIZE];
  memcpy(header, fs->data + FS08_HEADER, HEADER_SIZE);
  memset(fs->data, 0, FS08_BOOT_SECTORS * FS08_SECTOR_SIZE);
  memcpy(fs->data, program, size);
  memcpy(fs->data + FS08_HEADER, header, HEADER_SIZE);
  return true;
}

typedef struct Check {
  const FS08 *fs;
  uint8_t *used; // For each block
  int problems;
  void (*report)(const char *problem);
} Check;

static void problem(Check *check, const char *what, const char *name) {
  char text[128];
  snprintf(text, sizeof(text), "%s: %s", name, what);
  check->problems++;
  if (check->report) {
    check->report(text);
  }
}

/* Marks the blocks of a file, returns false if they are wrong */
static bool check_chain(Check *check, const FS08_Entry *entry) {
  const FS08 *fs = check->fs;
  uint32_t count = 0;
  uint32_t block = entry->first;
  while (block != 0 && block != LAST) {
    if (!is_block(fs, block)) {
      problem(check, "has a block outside of the disk", entry->name);
      return false;
    }
    if (check->used[block]) {
      problem(check, "shares a block with another file", entry->name);
      return false;
    }
    check->used[block] = 1;
    count++;
    block = get_next(fs, block);
    if (block == 0) {
      problem(check, "uses a free block", entry->name);
      return false;
    }
  }

  uint32_t size = entry->size;
  uint32_t needed = size / fs->block_size + (size % fs->block_size != 0);
  if (entry->type != FS08_FOLDER && count != needed) {
    problem(check, "its size is wrong", entry->name);
  }
  if (entry->type == FS08_FOLDER && (count == 0 || size != 0)) {
    problem(check, "is a damaged folder", entry->name);
    return false;
  }
  return true;
}

static void check_folder(Check *check, const FS08_Entry *folder,
                         uint16_t parent) {
  const FS08 *fs = check->fs;
  uint32_t position = 0;
  FS08_Entry entry;
  while (FS08_next(fs, folder, &position, &entry)) {
    size_t length = strlen(entry.name);
    if (strcmp(entry.name, "..") == 0) {
      if (position != 1 || parent == 0 || entry.type != FS08_FOLDER ||
          entry.first != parent) {
        problem(check, "has a wrong .. entry", folder->name);
      }
      continue;
    }
    if (position == 1 && parent != 0) {
      problem(check, "has no .. entry", folder->name);
    }
    if (!is_name(entry.name, length) ||
        fs->data[entry.place + FS08_NAME_LENGTH] != 0) {
      problem(check, "is a wrong name", entry.name);
    }
    if (entry.type != FS08_type(entry.name)) {
      problem(check, "its extension is not its type", entry.name);
    }

    uint32_t other_position = 0;
    FS08_Entry other;
    while (other_position < position &&
           FS08_next(fs, folder, &other_position, &other)) {
      if (other.place != entry.place &&
          same_name(other.name, entry.name, length)) {
        problem(check, "is used twice", entry.name);
      }
    }
    if (check_chain(check, &entry) && entry.type == FS08_FOLDER) {
      check_folder(check, &entry, folder->first);
    }
  }
}

int FS08_check(const FS08 *fs, void (*report)(const char *problem)) {
  Check check = {fs, calloc(fs->blocks + 1, 1), 0, report};
  if (!check.used) {
    return -1;
  }

  FS08_Entry root = root_entry();
  strcpy(root.name, "Main folder");
  if (get_next(fs, 0) != LAST) {
    problem(&check, "block 0 must be reserved", "Table");
  }
  if (check_chain(&check, &root)) {
    check_folder(&check, &root, 0);
  }

  int lost = 0;
  for (uint32_t i = 1; i <= fs->blocks; i++) {
    lost += !check.used[i] && get_next(fs, i) != 0;
  }
  if (lost) {
    char text[64];
    snprintf(text, sizeof(text), "%d used blocks belong to no file", lost);
    problem(&check, text, "Table");
  }
  free(check.used);
  return check.problems;
}
