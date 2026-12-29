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
| FILE        | print.c                                                        |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | Printed pages - saves them as a PDF                            |
+-------------+---------------------------------------------------------------*/

#include "print.h"

#include <stdio.h>
#include <stdlib.h>

#define PAGE_POINTS_W 595 /* A4 */
#define PAGE_POINTS_H 842

/* A page is never longer than this after compression */
#define PAGE_MAX (P08_PAGE_SIZE + P08_PAGE_SIZE / 128 + 2)

/* RunLengthDecode of the PDF: 0 - 127: n + 1 bytes follow, 129 - 255: the next
   byte 257 - n times, 128: end */
static size_t compress(const uint8_t *page, uint8_t *to) {
  size_t size = 0;
  size_t from = 0;
  while (from < P08_PAGE_SIZE) {
    size_t run = 1;
    while (run < 128 && from + run < P08_PAGE_SIZE &&
           page[from + run] == page[from]) {
      run++;
    }
    if (run > 1) {
      to[size++] = 257 - run;
      to[size++] = page[from];
      from += run;
      continue;
    }
    size_t count = 1;
    while (count < 128 && from + count < P08_PAGE_SIZE &&
           (from + count + 1 == P08_PAGE_SIZE ||
            page[from + count] != page[from + count + 1])) {
      count++;
    }
    to[size++] = count - 1;
    for (size_t i = 0; i < count; i++) {
      to[size++] = page[from + i];
    }
    from += count;
  }
  to[size++] = 128;
  return size;
}

bool Print_add(Print *print, const uint8_t page[P08_PAGE_SIZE]) {
  if (print->capacity - print->size < PAGE_MAX) {
    size_t capacity = print->capacity * 2 + PAGE_MAX;
    uint8_t *data = realloc(print->data, capacity);
    if (!data) {
      return false;
    }
    print->data = data;
    print->capacity = capacity;
  }
  size_t *ends =
      realloc(print->ends, (print->page_count + 1) * sizeof(*print->ends));
  if (!ends) {
    return false;
  }
  print->ends = ends;
  print->size += compress(page, print->data + print->size);
  print->ends[print->page_count++] = print->size;
  return true;
}

/* Objects: 1 catalogue, 2 list of the pages, then 3 for each page: the page,
   what is on it, and its picture */
bool Print_save(const Print *print, const char *path) {
  int count = 3 + print->page_count * 3;
  long *places = calloc(count, sizeof(*places));
  FILE *file = places ? fopen(path, "wb") : NULL;
  if (!file) {
    free(places);
    return false;
  }
  fprintf(file, "%%PDF-1.4\n");
  places[1] = ftell(file);
  fprintf(file, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");
  places[2] = ftell(file);
  fprintf(file, "2 0 obj\n<< /Type /Pages /Count %d /Kids [",
          print->page_count);
  for (int i = 0; i < print->page_count; i++) {
    fprintf(file, " %d 0 R", 3 + i * 3);
  }
  fprintf(file, " ] >>\nendobj\n");

  for (int i = 0; i < print->page_count; i++) {
    int object = 3 + i * 3;
    char content[64];
    int length = snprintf(content, sizeof(content), "%d 0 0 %d 0 0 cm /P Do",
                          PAGE_POINTS_W, PAGE_POINTS_H);
    size_t start = i ? print->ends[i - 1] : 0;
    size_t size = print->ends[i] - start;
    places[object] = ftell(file);
    fprintf(file,
            "%d 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] "
            "/Contents %d 0 R /Resources << /XObject << /P %d 0 R >> >> >>\n"
            "endobj\n",
            object, PAGE_POINTS_W, PAGE_POINTS_H, object + 1, object + 2);
    places[object + 1] = ftell(file);
    fprintf(file, "%d 0 obj\n<< /Length %d >>\nstream\n%s\nendstream\nendobj\n",
            object + 1, length, content);
    places[object + 2] = ftell(file);
    fprintf(file,
            "%d 0 obj\n<< /Type /XObject /Subtype /Image /Width %d /Height %d "
            "/ColorSpace /DeviceGray /BitsPerComponent 1 /Decode [1 0] "
            "/Filter /RunLengthDecode /Length %zu >>\nstream\n",
            object + 2, P08_PAGE_WIDTH, P08_PAGE_HEIGHT, size);
    fwrite(print->data + start, 1, size, file);
    fprintf(file, "\nendstream\nendobj\n");
  }

  long table = ftell(file);
  fprintf(file, "xref\n0 %d\n0000000000 65535 f \n", count);
  for (int i = 1; i < count; i++) {
    fprintf(file, "%010ld 00000 n \n", places[i]);
  }
  fprintf(file,
          "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%ld\n%%%%EOF\n",
          count, table);
  free(places);
  bool ok = !ferror(file);
  return fclose(file) == 0 && ok;
}

void Print_clear(Print *print) {
  free(print->data);
  free(print->ends);
  *print = (Print){0};
}
