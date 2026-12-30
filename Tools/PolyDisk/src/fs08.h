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
| FILE        | fs08.h                                                         |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | FS08 file system - header file                                 |
+-------------+---------------------------------------------------------------*/

#ifndef FS08_H
#define FS08_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define FS08_SECTOR_SIZE 512
#define FS08_FLOPPY_SIZE (720 * FS08_SECTOR_SIZE)
#define FS08_HARD_SIZE (20480 * FS08_SECTOR_SIZE)

#define FS08_HEADER 0x1E0      // Place of the header in the first sector
#define FS08_BOOT_SECTORS 8    // Reserved for the system at the start
#define FS08_NAME_LENGTH 20    // At most
#define FS08_LABEL_LENGTH 12   // At most
#define FS08_MAX_SIZE 0xFFFFFF // Of a file

// The type of a file is the letter in its extension: 'T' for "Notes.T08". A
// folder has no extension.
#define FS08_FOLDER 1

// The same numbers as in file08.A08
typedef enum FS08_Result {
  FS08_OK = 0,
  FS08_NOT_FOUND = 2,
  FS08_EXISTS = 3,
  FS08_FULL = 4,
  FS08_NO_FS = 5,
  FS08_BAD_NAME = 6,
  FS08_DENIED = 7,
  FS08_NOT_EMPTY = 8,
} FS08_Result;

// A disk image in the memory
typedef struct FS08 {
  uint8_t *data;
  uint32_t block_size; // In bytes
  uint32_t blocks;     // Number of the last block, the first one is 1
  uint32_t table;      // Places in the image
  uint32_t first_data;
} FS08;

typedef struct FS08_Entry {
  char name[FS08_NAME_LENGTH + 1];
  uint8_t type;
  uint16_t first; // First block, 0 if the file is empty
  uint32_t size;
  uint32_t place; // Place of the entry in the image, 0 for the main folder
} FS08_Entry;

const char *FS08_error(FS08_Result result);

// Deletes everything from the image. The size must be FS08_FLOPPY_SIZE or
// FS08_HARD_SIZE.
FS08_Result FS08_format(uint8_t *data, size_t size, const char *label);
FS08_Result FS08_open(FS08 *fs, uint8_t *data, size_t size);
const char *FS08_label(const FS08 *fs);
uint32_t FS08_free_space(const FS08 *fs); // In bytes

// The paths start from the main folder: "Folder/File". The size of the letters
// does not matter.
FS08_Result FS08_find(const FS08 *fs, const char *path, FS08_Entry *entry);

// Reads the entries of a folder: *position must be 0 at the first call. Returns
// false after the last one.
bool FS08_next(const FS08 *fs, const FS08_Entry *folder, uint32_t *position,
               FS08_Entry *entry);

// The buffer must have space for entry->size bytes
void FS08_read(const FS08 *fs, const FS08_Entry *entry, uint8_t *buffer);

// Replaces the file if it exists
FS08_Result FS08_write(FS08 *fs, const char *path, const uint8_t *data,
                       uint32_t size);

// The type in the extension of the name, FS08_FOLDER if there is none
uint8_t FS08_type(const char *name);
FS08_Result FS08_create_folder(FS08 *fs, const char *path);
FS08_Result FS08_delete(FS08 *fs, const char *path);
FS08_Result FS08_rename(FS08 *fs, const char *path, const char *name);
/* Moves it into the folder TO, "" is the main one */
FS08_Result FS08_move(FS08 *fs, const char *path, const char *to);

// Writes the program to the reserved sectors, the disk becomes a system disk.
// Returns false if it is not a valid one: the program must end with SYSTEM_DISK
// or be longer, and the place of the header must be empty.
bool FS08_install_boot(FS08 *fs, const uint8_t *program, size_t size);

// Looks for damage, and calls report for each problem. Returns their number.
int FS08_check(const FS08 *fs, void (*report)(const char *problem));

#endif // FS08_H
