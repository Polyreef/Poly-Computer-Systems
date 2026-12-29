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
| FILE        | print.h                                                        |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Printed pages - header file                                    |
+-------------+---------------------------------------------------------------*/

#ifndef PRINT_H
#define PRINT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "p08.h"

// The pages of a document until it is saved
typedef struct Print {
  uint8_t *data; // Compressed, one after the other
  size_t size;
  size_t capacity;
  size_t *ends; // Of each page in the data
  int page_count;
} Print;

// Returns false if there is not enough memory
bool Print_add(Print *print, const uint8_t page[P08_PAGE_SIZE]);

// Writes the pages as a PDF, A4
bool Print_save(const Print *print, const char *path);
void Print_clear(Print *print);

#endif // PRINT_H
