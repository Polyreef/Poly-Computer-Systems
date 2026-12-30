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
| FILE        | polydisk.c                                                     |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | PolyDisk - files on Poly P08 disk images                       |
+-------------+---------------------------------------------------------------*/

#include "fs08.h"
#include "version.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The letters of the extensions, .A08 - .Z08 */
static const char *const type_names[26] = {
    ['A' - 'A'] = "Source",     ['B' - 'A'] = "Batch file",
    ['C' - 'A'] = "Cards",      ['D' - 'A'] = "Document",
    ['E' - 'A'] = "Program",    ['G' - 'A'] = "App",
    ['H' - 'A'] = "Help",       ['I' - 'A'] = "Picture",
    ['J' - 'A'] = "Project",    ['K' - 'A'] = "Disk image",
    ['L' - 'A'] = "Disk list",  ['M' - 'A'] = "Module",
    ['N' - 'A'] = "Names",      ['O' - 'A'] = "System",
    ['P' - 'A'] = "Slides",     ['R' - 'A'] = "ROM",
    ['S' - 'A'] = "Sheet",      ['T' - 'A'] = "Text",
    ['U' - 'A'] = "Setup memory", ['V' - 'A'] = "Table",
    ['W' - 'A'] = "Work file",  ['X' - 'A'] = "Index",
    ['Z' - 'A'] = "Settings",
};

static int usage(void) {
  fprintf(stderr,
          "PolyDisk " POLY_VERSION " - files on Poly P08 disk images\n"
          "Usage: polydisk COMMAND DISK.K08 ...\n"
          "  new DISK.K08 [--hard] [--label NAME]     Create an empty disk\n"
          "  list DISK.K08 [FOLDER]                   Show the files\n"
          "  put DISK.K08 FILE [PATH]                 Copy a file to the disk\n"
          "  get DISK.K08 PATH [FILE]                 Copy a file from the disk\n"
          "  folder DISK.K08 PATH                     Create a folder\n"
          "  delete DISK.K08 PATH                     Delete a file or folder\n"
          "  rename DISK.K08 PATH NAME                Rename a file or folder\n"
          "  move DISK.K08 PATH FOLDER                Move it to a folder\n"
          "  boot DISK.K08 PROGRAM                    Make it a system disk\n"
          "  check DISK.K08                           Look for damage\n"
          "Every file needs an extension from .A08 to .Z08, see FS08.txt\n");
  return 1;
}

static int fail(const char *what, const char *why) {
  fprintf(stderr, "%s: %s\n", what, why);
  return 1;
}

/* Returns NULL if it cannot be read, or if it is longer than max */
static uint8_t *load_file(const char *path, size_t max, size_t *size) {
  FILE *file = fopen(path, "rb");
  if (!file) {
    fail(path, "cannot be opened");
    return NULL;
  }
  uint8_t *data = malloc(max + 1);
  if (!data) {
    fclose(file);
    fail(path, "out of memory");
    return NULL;
  }
  *size = fread(data, 1, max + 1, file);
  bool ok = !ferror(file);
  fclose(file);
  if (!ok || *size > max) {
    fail(path, ok ? "is too big" : "cannot be read");
    free(data);
    return NULL;
  }
  return data;
}

static int save_file(const char *path, const uint8_t *data, size_t size) {
  FILE *file = fopen(path, "wb");
  if (!file) {
    return fail(path, "cannot be created");
  }
  bool ok = fwrite(data, 1, size, file) == size;
  ok = fclose(file) == 0 && ok;
  return ok ? 0 : fail(path, "cannot be written");
}

static bool file_exists(const char *path) {
  FILE *file = fopen(path, "rb");
  if (file) {
    fclose(file);
  }
  return file != NULL;
}

/* The part after the last slash */
static const char *file_name(const char *path) {
  const char *name = path;
  for (const char *c = path; *c; c++) {
    if (*c == '/' || *c == '\\') {
      name = c + 1;
    }
  }
  return name;
}

static int create_disk(const char *path, int argc, char *argv[]) {
  bool hard = false;
  const char *label = "Disk";
  for (int i = 0; i < argc; i++) {
    if (strcmp(argv[i], "--hard") == 0) {
      hard = true;
    } else if (strcmp(argv[i], "--label") == 0 && i + 1 < argc) {
      label = argv[++i];
    } else {
      return usage();
    }
  }
  if (file_exists(path)) {
    return fail(path, "already exists");
  }

  size_t size = hard ? FS08_HARD_SIZE : FS08_FLOPPY_SIZE;
  uint8_t *data = malloc(size);
  if (!data) {
    return fail(path, "out of memory");
  }
  FS08_Result result = FS08_format(data, size, label);
  int status = result == FS08_OK ? save_file(path, data, size)
                                 : fail(label, FS08_error(result));
  free(data);
  return status;
}

static int list(const FS08 *fs, const char *path) {
  FS08_Entry folder;
  FS08_Result result = FS08_find(fs, path, &folder);
  if (result != FS08_OK) {
    return fail(path, FS08_error(result));
  }
  if (folder.type != FS08_FOLDER) {
    return fail(path, "is not a folder");
  }

  printf("Disk \"%s\", %luK free\n", FS08_label(fs),
         (unsigned long)FS08_free_space(fs) / 1024);
  uint32_t position = 0;
  FS08_Entry entry;
  while (FS08_next(fs, &folder, &position, &entry)) {
    const char *type = entry.type == FS08_FOLDER ? "Folder" : NULL;
    if (entry.type >= 'A' && entry.type <= 'Z') {
      type = type_names[entry.type - 'A'];
    }
    printf("%-*s  %-12s", FS08_NAME_LENGTH, entry.name, type ? type : "Unknown");
    if (entry.type == FS08_FOLDER) {
      printf("\n");
    } else {
      printf("  %8lu\n", (unsigned long)entry.size);
    }
  }
  return 0;
}

static int put(FS08 *fs, int argc, char *argv[]) {
  const char *names[2] = {NULL, ""};
  int count = 0;
  for (; count < argc && count < 2; count++) {
    names[count] = argv[count];
  }
  if (argc < 1 || argc > 2) {
    return usage();
  }

  /* Into a folder: keep the name of the file */
  char path[1024];
  FS08_Entry entry;
  bool folder = FS08_find(fs, names[1], &entry) == FS08_OK &&
                entry.type == FS08_FOLDER;
  int length = snprintf(path, sizeof(path), "%s%s%s", names[1],
                        folder ? "/" : "", folder ? file_name(names[0]) : "");
  if (length < 0 || (size_t)length >= sizeof(path)) {
    return fail(names[1], "is too long");
  }
  /* "Folder/" + "/" would be an empty name */
  char *twice = strstr(path, "//");
  if (twice) {
    memmove(twice, twice + 1, strlen(twice));
  }

  size_t size;
  uint8_t *data = load_file(names[0], FS08_MAX_SIZE, &size);
  if (!data) {
    return 1;
  }
  FS08_Result result = FS08_write(fs, path, data, size);
  free(data);
  return result == FS08_OK ? 0 : fail(path, FS08_error(result));
}

static int get(const FS08 *fs, const char *path, const char *output) {
  FS08_Entry entry;
  FS08_Result result = FS08_find(fs, path, &entry);
  if (result == FS08_OK && entry.type == FS08_FOLDER) {
    result = FS08_DENIED;
  }
  if (result != FS08_OK) {
    return fail(path, FS08_error(result));
  }
  uint8_t *data = malloc(entry.size + 1);
  if (!data) {
    return fail(path, "out of memory");
  }
  FS08_read(fs, &entry, data);
  int status = save_file(output ? output : entry.name, data, entry.size);
  free(data);
  return status;
}

static int boot(FS08 *fs, const char *path) {
  size_t size;
  uint8_t *data =
      load_file(path, FS08_BOOT_SECTORS * FS08_SECTOR_SIZE, &size);
  if (!data) {
    return 1;
  }
  bool ok = FS08_install_boot(fs, data, size);
  free(data);
  return ok ? 0
            : fail(path, "is not a system disk program, or it uses the place "
                         "of the header (0x1E0 - 0x1F8)");
}

static void report(const char *problem) { printf("%s\n", problem); }

int main(int argc, char *argv[]) {
  if (argc < 3) {
    return usage();
  }
  const char *command = argv[1];
  const char *image = argv[2];
  argc -= 3;
  argv += 3;
  if (strcmp(command, "new") == 0) {
    return create_disk(image, argc, argv);
  }

  size_t size;
  uint8_t *data = load_file(image, FS08_HARD_SIZE, &size);
  if (!data) {
    return 1;
  }
  FS08 fs;
  FS08_Result result = FS08_open(&fs, data, size);
  if (result != FS08_OK) {
    free(data);
    return fail(image, FS08_error(result));
  }

  int status = 0;
  bool changed = false;
  if (strcmp(command, "list") == 0 && argc <= 1) {
    status = list(&fs, argc == 1 ? argv[0] : "");
  } else if (strcmp(command, "get") == 0 && (argc == 1 || argc == 2)) {
    status = get(&fs, argv[0], argc == 2 ? argv[1] : NULL);
  } else if (strcmp(command, "check") == 0 && argc == 0) {
    status = FS08_check(&fs, report) != 0;
    if (status == 0) {
      printf("No problems\n");
    }
  } else if (strcmp(command, "put") == 0 && argc >= 1) {
    status = put(&fs, argc, argv);
    changed = true;
  } else if (strcmp(command, "boot") == 0 && argc == 1) {
    status = boot(&fs, argv[0]);
    changed = true;
  } else {
    if (strcmp(command, "folder") == 0 && argc == 1) {
      result = FS08_create_folder(&fs, argv[0]);
    } else if (strcmp(command, "delete") == 0 && argc == 1) {
      result = FS08_delete(&fs, argv[0]);
    } else if (strcmp(command, "move") == 0 && argc == 2) {
      result = FS08_move(&fs, argv[0], argv[1]);
    } else if (strcmp(command, "rename") == 0 && argc == 2) {
      result = FS08_rename(&fs, argv[0], argv[1]);
    } else {
      free(data);
      return usage();
    }
    if (result != FS08_OK) {
      status = fail(argv[0], FS08_error(result));
    }
    changed = true;
  }

  if (changed && status == 0) {
    status = save_file(image, data, size);
  }
  free(data);
  return status;
}
