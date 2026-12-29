/*-----------------------------------------------------------------------------+
|                                                                              |
|                   +--------------------------------------+                   |
|                   |            P O L Y A S M             |                   |
|                   |              ASSEMBLER               |                   |
|                   +--------------------------------------+                   |
|                                                                              |
+------------------------------------------------------------------------------+
|                                C99-COMPATIBLE                                |
+-------------+----------------------------------------------------------------+
| FILE        | polyasm.c                                                      |
+-------------+----------------------------------------------------------------+
| DESCRIPTION | PolyASM - assembler for the Poly C080                          |
+-------------+---------------------------------------------------------------*/

#include <ctype.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MEMORY_SIZE 0x10000
#define MAX_DEPTH 32
#define MAX_ARGS 16
#define MAX_ERRORS 20
#define MAX_RUNS 1000

/*---------------------------------- Tables ----------------------------------*/

typedef enum Format {
  FORMAT_OX,   // opc
  FORMAT_OR,   // opc reg
  FORMAT_OXI,  // opc imm
  FORMAT_ORI,  // opc reg, imm
  FORMAT_ORXR, // opc reg, reg
} Format;

typedef struct Instruction {
  const char *name;
  Format format;
} Instruction;

/* The index is the opcode */
static const Instruction instructions[32] = {
    {"NOP", FORMAT_OX},   {"JMP", FORMAT_OX},   {"JSR", FORMAT_OX},
    {"RTS", FORMAT_OX},   {"RTI", FORMAT_OX},   {"NOT", FORMAT_OR},
    {"SHL", FORMAT_OR},   {"SHR", FORMAT_OR},   {"SIR", FORMAT_OR},
    {"GIR", FORMAT_OR},   {"STR", FORMAT_OR},   {"GTR", FORMAT_OR},
    {"STM", FORMAT_OR},   {"LDM", FORMAT_OR},   {"PSH", FORMAT_OR},
    {"POP", FORMAT_OR},   {"INT", FORMAT_OXI},  {"ADI", FORMAT_ORI},
    {"SUI", FORMAT_ORI},  {"JEI", FORMAT_ORI},  {"JLI", FORMAT_ORI},
    {"LDI", FORMAT_ORI},  {"LDR", FORMAT_ORXR}, {"LSR", FORMAT_ORXR},
    {"ADD", FORMAT_ORXR}, {"SUB", FORMAT_ORXR}, {"AND", FORMAT_ORXR},
    {"IOR", FORMAT_ORXR}, {"EOR", FORMAT_ORXR}, {"JER", FORMAT_ORXR},
    {"JLR", FORMAT_ORXR}, {"UNI", FORMAT_ORXR},
};

static const char registers[] = "MNOSTXYZ";

/*----------------------------------- Data -----------------------------------*/

typedef struct Line {
  char *text;   // Without the comment, ready to be assembled
  char *source; // For the listing
  const char *file;
  int number;
  int depth;     // Macro depth, 0 = written in a file
  bool left_out; // See .OPT
  bool needed;
} Line;

typedef struct Symbol {
  char *name;
  long value;
  bool label;
  int run; // The last run that defined it
} Symbol;

typedef struct Macro {
  char *name;
  char *params[MAX_ARGS];
  int param_count;
  char **lines;
  int line_count;
} Macro;

static Line *lines;
static int line_count;
static Symbol *symbols;
static int symbol_count;
static Macro *macros;
static int macro_count;
static int expansion_count;

static uint8_t memory[MEMORY_SIZE];
static bool used[MEMORY_SIZE];

/* 1: Finding the addresses, 2: Assembling, 3: Listing */
static int pass;
static int run; // Pass 1 can run more than once
static long address;
static long moved; // .RUN: add this to get the address of a label
static int errors;
static bool changed; // A name got another value, or a line was left out

/* .OPT: what M contains here, or -1 */
static bool optimize;
static int known_m;

/* The line being processed, for error messages */
static const char *current_file;
static int current_line;

/*--------------------------------- Helpers ----------------------------------*/

static void error(const char *format, ...) {
  if (errors++ >= MAX_ERRORS) {
    return;
  }
  if (current_file) {
    fprintf(stderr, "%s:%d: ", current_file, current_line);
  }
  fprintf(stderr, "error: ");
  va_list args;
  va_start(args, format);
  vfprintf(stderr, format, args);
  va_end(args);
  fputc('\n', stderr);
}

static void *grow(void *data, size_t count, size_t size) {
  data = realloc(data, count * size);
  if (!data) {
    fprintf(stderr, "error: out of memory\n");
    exit(1);
  }
  return data;
}

static char *copy(const char *text, size_t length) {
  char *result = grow(NULL, length + 1, 1);
  memcpy(result, text, length);
  result[length] = '\0';
  return result;
}

/* Copies without the spaces around it */
static char *copy_trimmed(const char *text, size_t length) {
  while (length > 0 && isspace((unsigned char)text[0])) {
    text++;
    length--;
  }
  while (length > 0 && isspace((unsigned char)text[length - 1])) {
    length--;
  }
  return copy(text, length);
}

typedef struct Buffer {
  char *data;
  size_t length;
} Buffer;

static void append(Buffer *buffer, const char *text, size_t length) {
  buffer->data = grow(buffer->data, buffer->length + length + 1, 1);
  memcpy(buffer->data + buffer->length, text, length);
  buffer->length += length;
  buffer->data[buffer->length] = '\0';
}

static bool same(const char *a, const char *b) {
  while (*a && toupper((unsigned char)*a) == toupper((unsigned char)*b)) {
    a++;
    b++;
  }
  return *a == '\0' && *b == '\0';
}

static bool is_name_start(char c) {
  return isalpha((unsigned char)c) || c == '_' || c == '@';
}

/* '#' only occurs in the generated names of local labels */
static bool is_name(char c) {
  return isalnum((unsigned char)c) || c == '_' || c == '@' || c == '#';
}

static const char *skip_spaces(const char *text) {
  while (isspace((unsigned char)*text)) {
    text++;
  }
  return text;
}

static size_t name_length(const char *text) {
  size_t length = 0;
  if (is_name_start(text[0])) {
    while (is_name(text[length])) {
      length++;
    }
  }
  return length;
}

/* Returns the end of the string or character that starts at text */
static const char *skip_quoted(const char *text) {
  char quote = *text++;
  while (*text && *text != quote) {
    if (*text == '\\' && text[1]) {
      text++;
    }
    text++;
  }
  return *text ? text + 1 : text;
}

static int find_register(const char *name, size_t length) {
  if (length != 1) {
    return -1;
  }
  const char *found = strchr(registers, toupper((unsigned char)name[0]));
  return found && *found ? (int)(found - registers) : -1;
}

static int find_instruction(const char *name) {
  for (int i = 0; i < 32; i++) {
    if (same(name, instructions[i].name)) {
      return i;
    }
  }
  return -1;
}

static Macro *find_macro(const char *name) {
  for (int i = 0; i < macro_count; i++) {
    if (same(name, macros[i].name)) {
      return &macros[i];
    }
  }
  return NULL;
}

static Symbol *find_symbol(const char *name, size_t length) {
  for (int i = 0; i < symbol_count; i++) {
    if (strlen(symbols[i].name) == length &&
        memcmp(symbols[i].name, name, length) == 0) {
      return &symbols[i];
    }
  }
  return NULL;
}

/* Splits at the commas, returns the number of arguments */
static int split_args(const char *text, char *args[MAX_ARGS]) {
  text = skip_spaces(text);
  if (!*text) {
    return 0;
  }

  int count = 0;
  int depth = 0;
  const char *start = text;
  while (true) {
    if (*text == '"' || *text == '\'') {
      text = skip_quoted(text);
      continue;
    }
    if (*text == '(') {
      depth++;
    } else if (*text == ')') {
      depth--;
    } else if (*text == '\0' || (*text == ',' && depth == 0)) {
      if (count == MAX_ARGS) {
        error("too many arguments");
        return count;
      }
      args[count++] = copy_trimmed(start, text - start);
      if (*text == '\0') {
        return count;
      }
      start = text + 1;
    }
    text++;
  }
}

static void free_args(char *args[MAX_ARGS], int count) {
  for (int i = 0; i < count; i++) {
    free(args[i]);
  }
}

/*-------------------------------- Expressions -------------------------------*/

typedef struct Parser {
  const char *text;
  bool unknown; // Contains a symbol that is not defined yet
  bool failed;
} Parser;

static void parse_error(Parser *parser, const char *message) {
  if (!parser->failed) {
    error("%s", message);
  }
  parser->failed = true;
}

static int parse_escape(const char **text) {
  char c = *(*text)++;
  if (c != '\\') {
    return (unsigned char)c;
  }
  c = *(*text)++;
  switch (c) {
  case 'n':
    return '\n';
  case 't':
    return '\t';
  case '0':
    return '\0';
  case '\\':
  case '"':
  case '\'':
    return c;
  default:
    (*text)--;
    return -1;
  }
}

static long parse_expression(Parser *parser, int level);

static long parse_number(Parser *parser, int base) {
  char *end;
  if (!isxdigit((unsigned char)*parser->text)) {
    parse_error(parser, "invalid number");
    return 0;
  }
  long value = strtol(parser->text, &end, base);
  if (end == parser->text || is_name(*end)) {
    parse_error(parser, "invalid number");
    return 0;
  }
  if (value > 0xFFFFFF) {
    parse_error(parser, "number is too big");
    return 0;
  }
  parser->text = end;
  return value;
}

static long parse_value(Parser *parser) {
  parser->text = skip_spaces(parser->text);
  char c = *parser->text;

  if (c == '(') {
    parser->text++;
    long value = parse_expression(parser, 0);
    parser->text = skip_spaces(parser->text);
    if (*parser->text != ')') {
      parse_error(parser, "missing )");
      return 0;
    }
    parser->text++;
    return value;
  }
  if (c == '-' || c == '~') {
    parser->text++;
    long value = parse_value(parser);
    return c == '-' ? -value : ~value;
  }
  if (c == '$' || c == '%') {
    parser->text++;
    return parse_number(parser, c == '$' ? 16 : 2);
  }
  if (isdigit((unsigned char)c)) {
    return parse_number(parser, 10);
  }
  if (c == '\'') {
    parser->text++;
    int value = *parser->text ? parse_escape(&parser->text) : -1;
    if (value < 0 || *parser->text != '\'') {
      parse_error(parser, "invalid character");
      return 0;
    }
    parser->text++;
    return value;
  }

  size_t length = name_length(parser->text);
  if (length == 0) {
    parse_error(parser, c ? "invalid expression" : "missing value");
    return 0;
  }
  if (find_register(parser->text, length) >= 0) {
    parse_error(parser, "a register cannot be used as a value");
    return 0;
  }
  Symbol *symbol = find_symbol(parser->text, length);
  if (!symbol) {
    parser->unknown = true;
    if (pass == 2 && !parser->failed) {
      const char *name = parser->text;
      const char *local = memchr(name, '@', length);
      int shown = (int)(local ? length - (local - name) : length);
      error("unknown name: %.*s", shown, local ? local : name);
      parser->failed = true;
    }
  }
  parser->text += length;
  return symbol ? symbol->value : 0;
}

/* From the loosest to the tightest, << and >> can be used for < and > */
static const char *const operators[] = {"|", "^", "&", "<>", "+-", "*/%"};

static long parse_expression(Parser *parser, int level) {
  if (level == 6) {
    return parse_value(parser);
  }

  long left = parse_expression(parser, level + 1);
  while (!parser->failed) {
    parser->text = skip_spaces(parser->text);
    char op = *parser->text;
    if (!op || !strchr(operators[level], op)) {
      break;
    }
    parser->text++;
    if ((op == '<' || op == '>') && *parser->text == op) {
      parser->text++;
    }

    long right = parse_expression(parser, level + 1);
    if (parser->failed) {
      break;
    }
    if ((op == '/' || op == '%') && right == 0) {
      if (!parser->unknown) {
        parse_error(parser, "division by 0");
      }
      return 0;
    }
    if ((op == '<' || op == '>') && (right < 0 || right > 16)) {
      parse_error(parser, "invalid shift");
      return 0;
    }

    switch (op) {
    case '|':
      left |= right;
      break;
    case '^':
      left ^= right;
      break;
    case '&':
      left &= right;
      break;
    case '<':
      left = (long)((unsigned long)left << right);
      break;
    case '>':
      left >>= right;
      break;
    case '+':
      left += right;
      break;
    case '-':
      left -= right;
      break;
    case '*':
      left *= right;
      break;
    case '/':
      left /= right;
      break;
    case '%':
      left %= right;
      break;
    }
    if (left > 0x7FFFFFFF || left < -0x7FFFFFFF) {
      parse_error(parser, "result is too big");
    }
  }
  return left;
}

/* Returns false if it is invalid or contains unknown names */
static bool evaluate(const char *text, long *value) {
  Parser parser = {text, false, false};
  *value = parse_expression(&parser, 0);
  parser.text = skip_spaces(parser.text);
  if (!parser.failed && *parser.text) {
    parse_error(&parser, "invalid expression");
  }
  return !parser.failed && !parser.unknown;
}

static uint8_t evaluate_byte(const char *text) {
  long value;
  if (!evaluate(text, &value)) {
    return 0;
  }
  if (value < -128 || value > 255) {
    error("value does not fit in a byte: %ld", value);
    return 0;
  }
  return value & 0xFF;
}

/*------------------------------- Preprocessor -------------------------------*/

static void add_line(char *text, const char *source, int depth) {
  lines = grow(lines, line_count + 1, sizeof(*lines));
  lines[line_count++] = (Line){text,         copy(source, strlen(source)),
                               current_file, current_line,
                               depth,        false,
                               false};
}

/* Removes the comment and gives local labels (@name) their full name */
static char *clean_line(const char *text, const char *scope) {
  Buffer result = {0};
  append(&result, "", 0);

  while (*text && *text != ';') {
    if (*text == '"' || *text == '\'') {
      const char *end = skip_quoted(text);
      append(&result, text, end - text);
      text = end;
    } else if (is_name(*text)) {
      size_t length = 0;
      while (is_name(text[length])) {
        length++;
      }
      if (*text == '@') {
        append(&result, scope, strlen(scope));
      }
      append(&result, text, length);
      text += length;
    } else {
      append(&result, text++, 1);
    }
  }
  while (result.length > 0 &&
         isspace((unsigned char)result.data[result.length - 1])) {
    result.data[--result.length] = '\0';
  }
  return result.data;
}

/* Replaces the parameters of the macro */
static char *replace_params(const char *text, const Macro *macro,
                            char *args[MAX_ARGS]) {
  Buffer result = {0};
  append(&result, "", 0);

  while (*text) {
    if (*text == '"' || *text == '\'') {
      const char *end = skip_quoted(text);
      append(&result, text, end - text);
      text = end;
      continue;
    }
    size_t length = 0;
    while (is_name(text[length])) {
      length++;
    }
    if (length == 0) {
      append(&result, text++, 1);
      continue;
    }
    const char *word = text;
    size_t word_length = length;
    for (int i = 0; i < macro->param_count; i++) {
      if (strlen(macro->params[i]) == length &&
          memcmp(macro->params[i], text, length) == 0) {
        word = args[i];
        word_length = strlen(args[i]);
      }
    }
    append(&result, word, word_length);
    text += length;
  }
  return result.data;
}

/* Returns the length of the label at the start of the line, 0 if none */
static size_t label_length(const char *text) {
  size_t length = name_length(text);
  return length > 0 && *skip_spaces(text + length) == ':' ? length : 0;
}

/* The first word after the label, and what follows it */
static char *get_word(const char *text, const char **rest) {
  text = skip_spaces(text);
  size_t label = label_length(text);
  if (label > 0) {
    text = skip_spaces(strchr(text, ':') + 1);
  }
  size_t length = *text == '.';
  while (is_name(text[length])) {
    length++;
  }
  *rest = text + length;
  return copy(text, length);
}

static void expand_line(const char *text, const char *source, int depth) {
  const char *rest;
  char *word = get_word(text, &rest);
  Macro *macro = find_macro(word);
  free(word);
  if (!macro) {
    add_line(copy(text, strlen(text)), source, depth);
    return;
  }
  if (depth >= MAX_DEPTH) {
    error("macros are nested too deeply");
    return;
  }

  /* Only the label remains of the original line */
  const char *start = skip_spaces(text);
  size_t label = label_length(start);
  char *label_text =
      label ? copy(start, strchr(start, ':') + 1 - start) : copy("", 0);
  add_line(label_text, source, depth);

  char *args[MAX_ARGS];
  int count = split_args(rest, args);
  if (count != macro->param_count) {
    error("%s needs %d argument(s), not %d", macro->name, macro->param_count,
          count);
    free_args(args, count);
    return;
  }

  char scope[32];
  snprintf(scope, sizeof(scope), "m#%d", ++expansion_count);
  Macro body = *macro; // More macros may be added while expanding
  for (int i = 0; i < body.line_count; i++) {
    char *cleaned = clean_line(body.lines[i], scope);
    char *replaced = replace_params(cleaned, &body, args);
    if (*skip_spaces(replaced)) {
      expand_line(replaced, replaced, depth + 1);
    }
    free(cleaned);
    free(replaced);
  }
  free_args(args, count);
}

static char *read_file(const char *path) {
  FILE *file = fopen(path, "rb");
  if (!file) {
    return NULL;
  }
  Buffer buffer = {0};
  append(&buffer, "", 0);
  char chunk[4096];
  size_t size;
  while ((size = fread(chunk, 1, sizeof(chunk), file)) > 0) {
    append(&buffer, chunk, size);
  }
  bool failed = ferror(file);
  fclose(file);
  if (failed) {
    free(buffer.data);
    return NULL;
  }
  return buffer.data;
}

static Macro *start_macro(const char *text) {
  text = skip_spaces(text);
  size_t length = name_length(text);
  if (length == 0) {
    error(".MAC needs a name");
  }

  Macro macro = {0};
  macro.name = copy(text, length);
  macro.param_count = split_args(text + length, macro.params);
  if (length > 0 &&
      (find_macro(macro.name) || find_instruction(macro.name) >= 0)) {
    error("name is already used: %s", macro.name);
  }
  for (int i = 0; i < macro.param_count; i++) {
    size_t param = name_length(macro.params[i]);
    if (param == 0 || macro.params[i][param] || macro.params[i][0] == '@' ||
        find_register(macro.params[i], param) >= 0) {
      error("invalid parameter name: %s", macro.params[i]);
    }
  }

  macros = grow(macros, macro_count + 1, sizeof(*macros));
  macros[macro_count] = macro;
  return &macros[macro_count++];
}

static bool include_file(const char *path, int depth);

/* The path is relative to the file that contains the directive */
static void include_from(const char *text, int depth) {
  text = skip_spaces(text);
  const char *end = *text == '"' ? skip_quoted(text) : text;
  if (end - text < 3 || end[-1] != '"' || *skip_spaces(end)) {
    error(".INC needs a file name in quotes");
    return;
  }
  if (depth >= MAX_DEPTH) {
    error("files are included too deeply");
    return;
  }

  Buffer path = {0};
  append(&path, "", 0);
  const char *slash = strrchr(current_file, '/');
  if (slash && text[1] != '/') {
    append(&path, current_file, slash + 1 - current_file);
  }
  append(&path, text + 1, end - text - 2);

  const char *file = current_file;
  int number = current_line;
  /* The path is kept, the lines refer to it */
  bool found = include_file(path.data, depth + 1);
  current_file = file;
  current_line = number;
  if (!found) {
    error("cannot open file: %s", path.data);
  }
}

static bool include_file(const char *path, int depth) {
  char *content = read_file(path);
  if (!content) {
    return false;
  }

  current_file = path;
  current_line = 0;
  char *scope = copy("", 0);
  Macro *macro = NULL;
  int macro_line = 0;

  for (char *next = content; next;) {
    char *text = next;
    next = strchr(text, '\n');
    if (next) {
      *next++ = '\0';
    } else if (!*text) {
      break; // The file ends with a new line
    }
    size_t length = strlen(text);
    if (length > 0 && text[length - 1] == '\r') {
      text[length - 1] = '\0';
    }
    current_line++;

    /* A global label starts a new scope for the local ones */
    char *plain = clean_line(text, "");
    const char *start = skip_spaces(plain);
    size_t label = label_length(start);
    if (!macro && label > 0 && start[0] != '@') {
      free(scope);
      scope = copy(start, label);
    }

    const char *rest;
    char *word = get_word(plain, &rest);
    if (macro) {
      if (same(word, ".CAM")) {
        macro = NULL;
      } else if (same(word, ".MAC")) {
        error("a macro cannot be defined inside another one");
      } else {
        int index = macro->line_count++;
        macro->lines = grow(macro->lines, index + 1, sizeof(*macro->lines));
        macro->lines[index] = copy(plain, strlen(plain));
      }
      add_line(copy("", 0), text, 0);
    } else if (same(word, ".MAC")) {
      add_line(copy("", 0), text, 0);
      macro = start_macro(rest);
      macro_line = current_line;
    } else if (same(word, ".CAM")) {
      error(".CAM without .MAC");
    } else if (same(word, ".INC")) {
      add_line(copy("", 0), text, 0);
      include_from(rest, depth);
    } else {
      char *cleaned = clean_line(text, scope);
      expand_line(cleaned, text, 0);
      free(cleaned);
    }
    free(word);
    free(plain);
  }

  if (macro) {
    current_line = macro_line;
    error(".MAC without .CAM");
  }
  free(scope);
  free(content);
  return true;
}

/*--------------------------------- Assembler --------------------------------*/

static void define(const char *name, size_t length, long value, bool label) {
  if (find_register(name, length) >= 0) {
    error("a register cannot be used as a name: %.*s", (int)length, name);
    return;
  }

  Symbol *symbol = find_symbol(name, length);
  if (!symbol) {
    symbols = grow(symbols, symbol_count + 1, sizeof(*symbols));
    symbol = &symbols[symbol_count++];
    symbol->name = copy(name, length);
    symbol->value = value;
    changed = true;
  } else if (symbol->run == run) {
    const char *local = memchr(name, '@', length);
    int shown = (int)(local ? length - (local - name) : length);
    error("name is already used: %.*s", shown, local ? local : name);
    return;
  }
  changed |= symbol->value != value;
  symbol->value = value;
  symbol->label = label;
  symbol->run = run;
}

static void emit(uint8_t value) {
  if (address >= MEMORY_SIZE) {
    if (address == MEMORY_SIZE) {
      error("the program does not fit in the memory");
    }
  } else if (pass == 2) {
    if (used[address]) {
      error("address is already used: $%04lX", address);
    }
    used[address] = true;
    memory[address] = value;
  }
  address++;
}

static uint8_t parse_register(const char *text) {
  int reg = find_register(text, strlen(text));
  if (reg < 0) {
    error("not a register: %s", text);
    return 0;
  }
  return reg;
}

static void assemble_instruction(int opcode, const char *operands) {
  static const int arg_counts[] = {0, 1, 1, 2, 2};
  const Instruction *instruction = &instructions[opcode];

  char *args[MAX_ARGS];
  int count = split_args(operands, args);
  int needed = arg_counts[instruction->format];
  if (pass != 2) {
    /* Only the length matters */
    address += opcode & 0x10 ? 2 : 1;
  } else if (count != needed) {
    error("%s needs %d operand(s), not %d", instruction->name, needed, count);
    address += opcode & 0x10 ? 2 : 1;
  } else {
    uint8_t byte1 = opcode << 3;
    switch (instruction->format) {
    case FORMAT_OX:
      emit(byte1);
      break;
    case FORMAT_OR:
      emit(byte1 | parse_register(args[0]));
      break;
    case FORMAT_OXI:
      emit(byte1);
      emit(evaluate_byte(args[0]));
      break;
    case FORMAT_ORI:
      emit(byte1 | parse_register(args[0]));
      emit(evaluate_byte(args[1]));
      break;
    case FORMAT_ORXR:
      emit(byte1 | parse_register(args[0]));
      emit(parse_register(args[1]));
      break;
    }
  }
  free_args(args, count);
}

/* Follows the value of M for .OPT. Returns true if the instruction would load
   the value that is already there, so it is not needed. Only instructions of
   macros are left out: a program can change the ones that were written in it.
 */
static bool is_known(Line *line, int opcode, const char *operands) {
  const char *name = instructions[opcode].name;
  if (same(name, "JMP") || same(name, "JSR") || same(name, "INT") ||
      same(name, "RTS") || same(name, "RTI")) {
    known_m = -1;
    return false;
  }

  char *args[MAX_ARGS];
  int count = split_args(operands, args);
  bool first = count > 0 && same(args[0], "M");
  bool second = count > 1 && same(args[1], "M");
  if (first && count == 2 && same(name, "LDI")) {
    long value;
    int new_m = evaluate(args[1], &value) ? (int)(value & 0xFF) : -1;
    if (pass == 1) {
      bool known = line->depth > 0 && new_m >= 0 && new_m == known_m;
      if (line->left_out && !known) {
        line->needed = true; // It would never end if this changed again
      }
      known = known && !line->needed;
      changed |= known != line->left_out;
      line->left_out = known;
    }
    known_m = new_m;
  } else if ((first && !same(name, "STM") && !same(name, "PSH")) ||
             (second && same(name, "LSR"))) {
    known_m = -1;
  }
  free_args(args, count);
  return line->left_out;
}

static void assemble_define(const char *text) {
  text = skip_spaces(text);
  if (!*text) {
    error(".DEF needs a value");
    return;
  }

  /* There can be more values than MAX_ARGS, so they are handled one by one */
  while (true) {
    text = skip_spaces(text);
    if (*text == '"') {
      const char *end = skip_quoted(text);
      if (end - text < 2 || end[-1] != '"') {
        error("missing \"");
        return;
      }
      text++;
      while (text < end - 1) {
        int value = parse_escape(&text);
        if (value < 0) {
          error("invalid escape: \\%c", *text++);
        } else if (value > 0x7F) {
          error("only ASCII characters can be used");
          return;
        } else {
          emit(value);
        }
      }
      text = skip_spaces(end);
    } else {
      const char *start = text;
      int depth = 0;
      while (*text && (*text != ',' || depth > 0)) {
        if (*text == '\'') {
          text = skip_quoted(text);
          continue;
        }
        depth += (*text == '(') - (*text == ')');
        text++;
      }
      char *value = copy_trimmed(start, text - start);
      emit(pass == 2 ? evaluate_byte(value) : 0);
      free(value);
    }

    if (!*text) {
      return;
    }
    if (*text != ',') {
      error("missing ,");
      return;
    }
    text++;
  }
}

static void assemble_directive(const char *name, const char *text) {
  known_m = -1;
  if (same(name, ".OPT")) {
    optimize = true;
    return;
  }
  if (same(name, ".DEF")) {
    assemble_define(text);
    return;
  }

  bool origin = same(name, ".ORG");
  bool runs_there = same(name, ".RUN");
  if (!origin && !runs_there && !same(name, ".RES")) {
    error("unknown directive: %s", name);
    return;
  }
  long value;
  if (!evaluate(text, &value)) {
    if (pass == 1 && errors == 0) {
      error("the value of %s must be known here", name);
    }
    return;
  }
  if (runs_there) {
    moved = value - address;
    return;
  }
  if (origin) {
    moved = 0;
  }
  long target = origin ? value : address + value;
  if (value < 0 || target > MEMORY_SIZE) {
    if (pass == 2) { // .OPT can still make the program shorter in pass 1
      error("address is out of range");
    }
    return;
  }
  address = target;
}

static void assemble_line(Line *line) {
  current_file = line->file;
  current_line = line->number;

  const char *text = skip_spaces(line->text);
  size_t length = label_length(text);
  if (length > 0) {
    define(text, length, address + moved, true);
    known_m = -1; // The program can come from anywhere
    text = skip_spaces(strchr(text, ':') + 1);
  }
  if (!*text) {
    return;
  }
  if (label_length(text) > 0) {
    error("there can only be one label in a line");
    return;
  }

  length = name_length(text);
  const char *after = skip_spaces(text + length);
  if (length > 0 && *after == '=') {
    long value;
    if (evaluate(after + 1, &value)) {
      define(text, length, value, false);
    }
    return;
  }

  const char *rest;
  char *word = get_word(text, &rest);
  int opcode = find_instruction(word);
  if (word[0] == '.') {
    assemble_directive(word, rest);
  } else if (opcode >= 0) {
    if (!optimize || !is_known(line, opcode, rest)) {
      assemble_instruction(opcode, rest);
    }
  } else {
    error("unknown instruction: %s", *word ? word : text);
  }
  free(word);
}

static void assemble(int new_pass) {
  pass = new_pass;
  run++;
  address = 0;
  moved = 0;
  optimize = false;
  for (int i = 0; i < line_count; i++) {
    assemble_line(&lines[i]);
  }
}

/*---------------------------------- Output ----------------------------------*/

static bool write_binary(const char *path) {
  long start = 0;
  long end = MEMORY_SIZE;
  while (start < end && !used[start]) {
    start++;
  }
  while (end > start && !used[end - 1]) {
    end--;
  }

  FILE *file = fopen(path, "wb");
  bool ok = file && fwrite(memory + start, 1, end - start, file) ==
                        (size_t)(end - start);
  if (file && fclose(file) != 0) {
    ok = false;
  }
  if (!ok) {
    fprintf(stderr, "error: cannot write file: %s\n", path);
    return false;
  }
  if (start == end) {
    printf("%s: empty\n", path);
  } else {
    printf("%s: %ld bytes, $%04lX - $%04lX\n", path, end - start, start,
           end - 1);
  }
  return true;
}

static int compare_symbols(const void *a, const void *b) {
  return strcmp(((const Symbol *)a)->name, ((const Symbol *)b)->name);
}

/* Assembles for the last time, and writes each line with its bytes */
static bool write_listing(const char *path, const char *input) {
  FILE *file = fopen(path, "w");
  if (!file) {
    fprintf(stderr, "error: cannot write file: %s\n", path);
    return false;
  }

  const char *slash = strrchr(input, '/');
  fprintf(file, "POLYASM LST C080 %s\n", slash ? slash + 1 : input);
  fprintf(file, "LINE | ADDR | OBJECT CODE | SOURCE CODE\n"
                "-----+------+-------------+--------------------\n");

  pass = 3; // Only the addresses are needed
  run++;
  address = 0;
  moved = 0;
  optimize = false;
  const char *shown_file = line_count > 0 ? lines[0].file : NULL;
  for (int i = 0; i < line_count; i++) {
    Line *line = &lines[i];
    if (line->file != shown_file) {
      shown_file = line->file;
      fprintf(file, "     |      |             | ; --- %s\n", shown_file);
    }

    long start = address;
    assemble_line(line);
    long count = address - start;
    const char *text = skip_spaces(line->text);
    if (label_length(text) > 0) {
      text = skip_spaces(strchr(text, ':') + 1);
    }
    bool bytes = count > 0 && start < MEMORY_SIZE && used[start] &&
                 text[0] != '\0' && strncmp(text, ".ORG", 4) != 0;
    bool shows_address = bytes || label_length(skip_spaces(line->text)) > 0;

    if (line->depth == 0) {
      fprintf(file, "%04d | ", line->number);
    } else {
      fprintf(file, "   + | ");
    }
    if (shows_address) {
      fprintf(file, "%04lX | ", start + moved);
    } else {
      fprintf(file, "     | ");
    }
    for (long j = 0; j < 4; j++) {
      if (bytes && j < count) {
        fprintf(file, "%02X ", memory[start + j]);
      } else {
        fprintf(file, "   ");
      }
    }
    fprintf(file, "| %s\n", line->source);
    for (long j = 4; bytes && j < count; j++) {
      if (j % 4 == 0) {
        fprintf(file, "     | %04lX | ", start + moved + j);
      }
      fprintf(file, "%02X ", memory[start + j]);
      if (j % 4 == 3 || j == count - 1) {
        fprintf(file, "%*s|\n", (int)(3 - j % 4) * 3, "");
      }
    }
  }

  fprintf(file, "\nSYMBOLS\n");
  qsort(symbols, symbol_count, sizeof(*symbols), compare_symbols);
  for (int i = 0; i < symbol_count; i++) {
    if (!strchr(symbols[i].name, '@')) {
      fprintf(file, "%04lX %c %s\n", symbols[i].value & 0xFFFF,
              symbols[i].label ? ':' : '=', symbols[i].name);
    }
  }
  return fclose(file) == 0;
}

/*----------------------------------- Main -----------------------------------*/

static int usage(void) {
  fprintf(stderr,
          "PolyASM - assembler for the Poly C080\n"
          "Usage: polyasm input.asm [-o output.bin] [-l listing.lst]\n");
  return 1;
}

int main(int argc, char *argv[]) {
  const char *input = NULL;
  const char *output = NULL;
  const char *listing = NULL;
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "-o") == 0 && i + 1 < argc) {
      output = argv[++i];
    } else if (strcmp(argv[i], "-l") == 0 && i + 1 < argc) {
      listing = argv[++i];
    } else if (argv[i][0] != '-' && !input) {
      input = argv[i];
    } else {
      return usage();
    }
  }
  if (!input) {
    return usage();
  }

  /* input.asm -> input.bin */
  Buffer default_output = {0};
  if (!output) {
    const char *dot = strrchr(input, '.');
    const char *slash = strrchr(input, '/');
    bool extension = dot && (!slash || dot > slash);
    append(&default_output, input,
           extension ? (size_t)(dot - input) : strlen(input));
    append(&default_output, ".bin", 4);
    output = default_output.data;
  }
  if (strcmp(output, input) == 0 || (listing && strcmp(listing, input) == 0)) {
    fprintf(stderr, "error: the output would overwrite the input\n");
    return 1;
  }

  if (!include_file(input, 0)) {
    fprintf(stderr, "error: cannot open file: %s\n", input);
    return 1;
  }
  /* A constant can use names that are defined later, and .OPT moves the
     labels, so pass 1 is repeated until nothing changes */
  int runs = 0;
  do {
    changed = false;
    assemble(1);
  } while (errors == 0 && changed && ++runs < MAX_RUNS);
  if (errors == 0) {
    assemble(2);
  }
  if (errors > 0) {
    fprintf(stderr, "%d error(s)\n", errors);
    return 1;
  }

  if (!write_binary(output) || (listing && !write_listing(listing, input))) {
    return 1;
  }
  return 0;
}
