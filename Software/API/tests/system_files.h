/* Is the system on a hard drive still the same? The setup of an app must never
   change DOS08 or Desk08. Only the documents can be different, and the files
   that programs use while they are running. */
#ifndef SYSTEM_FILES_H
#define SYSTEM_FILES_H

#include "fs08.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int compared_files;

static bool same_files(FS08 *before, FS08 *after, const char *path) {
  static uint8_t data[2][100000];
  char name[600];
  uint32_t position = 0;
  FS08_Entry folder, entry, other;
  bool result = true;
  if (FS08_find(before, path, &folder) != FS08_OK) {
    printf("  %s is missing\n", path);
    return false;
  }
  while (FS08_next(before, &folder, &position, &entry)) {
    size_t length = strlen(entry.name);
    if (entry.name[0] == '.' || strcmp(entry.name, "Documents") == 0 ||
        (length > 4 && strcmp(entry.name + length - 4, ".W08") == 0)) {
      continue;
    }
    snprintf(name, sizeof(name), "%s/%s", path, entry.name);
    if (entry.type == FS08_FOLDER) {
      result &= same_files(before, after, name);
      continue;
    }
    compared_files++;
    if (FS08_find(after, name, &other) != FS08_OK || other.size != entry.size ||
        entry.size > sizeof(data[0])) {
      printf("  %s was changed\n", name);
      result = false;
      continue;
    }
    FS08_read(before, &entry, data[0]);
    FS08_read(after, &other, data[1]);
    if (memcmp(data[0], data[1], entry.size) != 0) {
      printf("  %s was changed\n", name);
      result = false;
    }
  }
  return result;
}

/* Two images of hard drives */
static bool same_system(uint8_t *before, uint8_t *after, size_t size) {
  FS08 old, new;
  FS08_open(&old, before, size);
  FS08_open(&new, after, size);
  compared_files = 0;
  bool result = same_files(&old, &new, "DOS");
  result &= same_files(&old, &new, "Desk08");
  return result && compared_files > 20;
}

#endif
