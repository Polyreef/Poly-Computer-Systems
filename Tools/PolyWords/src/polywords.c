/* PolyWords - makes the dictionary of Write (.Y08) from a list of words

   The dictionary does not contain the words, only bits: a word is in it if its 4 bits
   are 1. A few wrong words are accepted too, less than 1 in 1000.

   The file has 129 sectors:
     0        A table with the numbers 0 - 255 in a mixed order, then "Dictionary"
     1 - 128  Bits, all of those that belong to a word are in one sector

   The hash of a word is 7 bytes. They start as 0 - 6, and for each letter:
   byte = table[byte ^ letter]. The letters are small ones or apostrophes.
     byte 0          Sector - 1, its highest bit does not matter
     byte 1 - 4      The low 8 bits of the 4 places in the sector
     byte 5, 6       Their high 4 bits: 1 and 2 (<< 4), then 3 and 4 (<< 4) */

#include "../../version.h"
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define SECTORS 128
#define HASH_BYTES 7
#define MAX_LETTERS 20

static uint8_t file[(SECTORS + 1) * 512];

static void make_table(void) {
  uint32_t random = 80;
  for (int i = 0; i < 256; i++) {
    file[i] = (uint8_t)i;
  }
  for (int i = 255; i > 0; i--) {
    random = random * 1103515245u + 12345u;
    int j = (int)(random >> 16) % (i + 1);
    uint8_t byte = file[i];
    file[i] = file[j];
    file[j] = byte;
  }
  strcpy((char *)file + 256, "Dictionary");
}

static void hash_word(const char *word, uint8_t *hash) {
  for (int i = 0; i < HASH_BYTES; i++) {
    hash[i] = (uint8_t)i;
    for (const char *letter = word; *letter; letter++) {
      hash[i] = file[hash[i] ^ (uint8_t)*letter];
    }
  }
}

/* The byte and the bit of place i, 0 - 3 */
static uint8_t *place(const uint8_t *hash, int i, uint8_t *bit) {
  int high = (hash[5 + i / 2] >> (i % 2 * 4)) & 15;
  int number = high << 8 | hash[1 + i];
  *bit = (uint8_t)(1 << (number & 7));
  return file + ((hash[0] % SECTORS) + 1) * 512 + (number >> 3);
}

static void add_word(const char *word) {
  uint8_t hash[HASH_BYTES];
  uint8_t bit;
  hash_word(word, hash);
  for (int i = 0; i < 4; i++) {
    uint8_t *byte = place(hash, i, &bit);
    *byte |= bit;
  }
}

static bool good_word(const char *word) {
  size_t length = strlen(word);
  return length > 0 && length <= MAX_LETTERS &&
         strspn(word, "abcdefghijklmnopqrstuvwxyz'") == length;
}

int main(int argc, char *argv[]) {
  if (argc != 3) {
    printf("PolyWords " POLY_VERSION " - makes a dictionary for Write\n"
           "Usage: polywords WORDS.txt DICTIONARY.Y08\n");
    return argc == 1 ? 0 : 1;
  }
  FILE *input = fopen(argv[1], "r");
  if (!input) {
    fprintf(stderr, "Cannot open %s\n", argv[1]);
    return 1;
  }
  char word[256];
  int words = 0;
  make_table();
  while (fgets(word, sizeof(word), input)) {
    word[strcspn(word, "\r\n")] = '\0';
    if (word[0] == '\0') {
      continue;
    }
    if (!good_word(word)) {
      fprintf(stderr, "Not a good word: %s\n", word);
      return 1;
    }
    add_word(word);
    words++;
  }
  fclose(input);
  FILE *output = fopen(argv[2], "wb");
  if (!output || fwrite(file, sizeof(file), 1, output) != 1 ||
      fclose(output) != 0) {
    fprintf(stderr, "Cannot write %s\n", argv[2]);
    return 1;
  }
  printf("%s: %d words\n", argv[2], words);
  return 0;
}
