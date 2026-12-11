#include "tree_sitter/parser.h"

#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define MAX_INDENT 64

enum TokenType {
  NEWLINE,
  INDENT,
  DEDENT,
  SAME_INDENT,
};

typedef struct {
  uint16_t indent[MAX_INDENT];
  uint8_t depth;
  uint8_t pending_dedent;
  bool bol;
} Scanner;

static void advance(TSLexer *lexer) { lexer->advance(lexer, false); }

void *tree_sitter_pengu_external_scanner_create(void) {
  Scanner *scanner = (Scanner *)calloc(1, sizeof(Scanner));
  if (scanner == NULL) return NULL;
  scanner->depth = 1;
  scanner->indent[0] = 0;
  scanner->bol = true;
  return scanner;
}

void tree_sitter_pengu_external_scanner_destroy(void *payload) {
  free(payload);
}

unsigned tree_sitter_pengu_external_scanner_serialize(void *payload, char *buffer) {
  Scanner *scanner = (Scanner *)payload;
  unsigned size = 0;
  memcpy(buffer + size, &scanner->depth, sizeof(uint8_t));
  size += sizeof(uint8_t);
  memcpy(buffer + size, &scanner->pending_dedent, sizeof(uint8_t));
  size += sizeof(uint8_t);
  memcpy(buffer + size, &scanner->bol, sizeof(bool));
  size += sizeof(bool);
  for (uint8_t i = 0; i < scanner->depth; i++) {
    memcpy(buffer + size, &scanner->indent[i], sizeof(uint16_t));
    size += sizeof(uint16_t);
  }
  return size;
}

void tree_sitter_pengu_external_scanner_deserialize(void *payload, const char *buffer, unsigned length) {
  Scanner *scanner = (Scanner *)payload;
  scanner->depth = 1;
  scanner->pending_dedent = 0;
  scanner->bol = true;
  scanner->indent[0] = 0;
  if (length == 0) return;

  unsigned size = 0;
  uint8_t depth = 1;
  if (length >= sizeof(uint8_t)) {
    memcpy(&depth, buffer + size, sizeof(uint8_t));
    size += sizeof(uint8_t);
  }
  if (length >= size + sizeof(uint8_t)) {
    memcpy(&scanner->pending_dedent, buffer + size, sizeof(uint8_t));
    size += sizeof(uint8_t);
  }
  if (length >= size + sizeof(bool)) {
    memcpy(&scanner->bol, buffer + size, sizeof(bool));
    size += sizeof(bool);
  }
  if (depth < 1) depth = 1;
  if (depth > MAX_INDENT) depth = MAX_INDENT;
  scanner->depth = depth;
  for (uint8_t i = 0; i < depth; i++) {
    if (length < size + sizeof(uint16_t)) break;
    memcpy(&scanner->indent[i], buffer + size, sizeof(uint16_t));
    size += sizeof(uint16_t);
  }
}

static bool is_space(char c) { return c == ' ' || c == '\t'; }

static void consume_comment(TSLexer *lexer) {
  while (lexer->lookahead != '\n' && lexer->lookahead != 0) advance(lexer);
}

bool tree_sitter_pengu_external_scanner_scan(void *payload, TSLexer *lexer, const bool *valid_symbols) {
  Scanner *scanner = (Scanner *)payload;

  if (scanner->pending_dedent > 0) {
    if (valid_symbols[DEDENT]) {
      scanner->pending_dedent--;
      lexer->result_symbol = DEDENT;
      return true;
    }
    scanner->pending_dedent = 0;
  }

  if (valid_symbols[NEWLINE] && lexer->lookahead == '\n') {
    advance(lexer);
    scanner->bol = true;
    lexer->result_symbol = NEWLINE;
    return true;
  }

  if (!scanner->bol) return false;

  for (;;) {
    uint16_t width = 0;
    while (is_space((char)lexer->lookahead)) {
      if (lexer->lookahead == '\t') {
        width = (uint16_t)((width + 8) & ~7u);
      } else {
        width++;
      }
      advance(lexer);
    }

    if (lexer->lookahead == '\r') {
      advance(lexer);
      if (lexer->lookahead == '\n') advance(lexer);
      scanner->bol = true;
      continue;
    }

    if (lexer->lookahead == '\n') {
      advance(lexer);
      scanner->bol = true;
      continue;
    }

    if (lexer->lookahead == 0) {
      if (scanner->depth > 1 && valid_symbols[DEDENT]) {
        scanner->depth--;
        lexer->result_symbol = DEDENT;
        return true;
      }
      return false;
    }

    if (lexer->lookahead == '-') {
      advance(lexer);
      if (lexer->lookahead == '-') {
        consume_comment(lexer);
        if (lexer->lookahead == '\n') advance(lexer);
        scanner->bol = true;
        continue;
      }
      // No es un comentario; el lexer normal debe ver este `-`.
      return false;
    }

    uint16_t top = scanner->indent[scanner->depth - 1];
    if (width > top) {
      if (!valid_symbols[INDENT] || scanner->depth >= MAX_INDENT) return false;
      scanner->indent[scanner->depth++] = width;
      scanner->bol = false;
      lexer->result_symbol = INDENT;
      return true;
    }
    if (width < top) {
      if (!valid_symbols[DEDENT]) return false;
      uint8_t dropped = 0;
      while (scanner->depth > 1 && width < scanner->indent[scanner->depth - 1]) {
        scanner->depth--;
        dropped++;
      }
      scanner->pending_dedent = (uint8_t)(dropped > 1 ? dropped - 1 : 0);
      scanner->bol = false;
      lexer->result_symbol = DEDENT;
      return true;
    }

    if (!valid_symbols[SAME_INDENT]) return false;
    scanner->bol = false;
    lexer->result_symbol = SAME_INDENT;
    return true;
  }
}
