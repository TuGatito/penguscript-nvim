const KEYWORDS = [
  "realm",
  "invoke",
  "from",
  "as",
  "rune",
  "omen",
  "echo",
  "seal",
  "enchanting",
  "glyph",
  "inscribe",
  "mirror",
  "heir",
  "constructor",
  "destructor",
  "parent",
  "flags",
  "match",
  "when",
  "then",
  "else",
  "if",
  "unless",
  "switch",
  "do",
  "while",
  "until",
  "repeat",
  "for",
  "in",
  "break",
  "continue",
  "return",
  "pass",
  "defer",
  "private",
  "mut",
  "const",
  "static",
  "unsafe",
  "async",
  "await",
  "host",
  "needs",
  "operator",
  "true",
  "false",
  "none",
  "nullptr",
  "and",
  "or",
  "not",
  "declare",
  "extern",
  "link",
  "define",
  "opaque",
  "callback",
  "meld",
];

module.exports = grammar({
  name: "pengu",

  extras: $ => [$.comment, /[ \t\r]/],

  externals: $ => [$._newline, $._indent, $._dedent, $._same_indent],

  conflicts: $ => [
    [$.line_statement, $.block_statement],
    [$._line],
  ],

  rules: {
    source_file: $ => repeat(choice($._statement, $._newline)),

    _statement: $ => choice(
      prec(1, $.block_statement),
      $.line_statement
    ),

    line_statement: $ => seq($._line, optional($._newline)),

    block_statement: $ => seq($._line, $._newline, $.block),

    block: $ => seq(
      $._indent,
      repeat($._statement),
      $._dedent
    ),

    _line: $ => seq(
      optional($._same_indent),
      repeat1($._item)
    ),

    _item: $ => choice(
      $.keyword,
      $.type_identifier,
      $.identifier,
      $.number,
      $.string,
      $.char,
      $.operator,
      $.punctuation
    ),

    keyword: _ => token(prec(2, choice(...KEYWORDS))),

    type_identifier: _ => token(prec(1, /[A-Z][A-Za-z0-9_]*/)),

    identifier: _ => token(prec(1, /[\p{L}_][\p{L}\p{N}_]*/)),

    number: _ => token(
      /0[xX][0-9A-Fa-f_]+|0[bB][01_]+|0[oO][0-7_]+|[0-9][0-9_]*(?:\.[0-9_]+)?(?:[eE][+-]?[0-9_]+)?/
    ),

    string: $ => seq(
      '"',
      repeat(choice(
        $.escape_sequence,
        $.interpolation,
        $.string_text,
        $.string_hash
      )),
      '"'
    ),

    string_text: _ => token(prec(-1, /[^"\\\n#]+/)),

    string_hash: _ => token("#"),

    interpolation: $ => seq(
      "#{",
      repeat(choice(
        $.keyword,
        $.type_identifier,
        $.identifier,
        $.number,
        $.string,
        $.char,
        $.operator,
        $.interp_punctuation
      )),
      "}"
    ),

    interp_punctuation: _ => token(/[\(\)\[\]\{\},.;:]/),

    escape_sequence: _ => token(
      /\\(?:[nrt0abfv\\"'#]|x[0-9A-Fa-f]{2}|u\{[0-9A-Fa-f]+\})/
    ),

    char: $ => seq(
      "'",
      choice($.escape_sequence, /[^'\\\n]/),
      "'"
    ),

    operator: _ => token(
      prec(1, /<=>|\.\.\.|<<=|>>=|\.\.<|->|::|==|!=|<=|>=|\+=|-=|\*=|\/=|%=|&=|\|=|\^=|<<|>>|\.\.|[+\-*\/%&|^~!<>=?:#@]/)
    ),

    punctuation: _ => token(/[\(\)\[\]\{\},.;]/),

    comment: _ => token(prec(3, seq("--", /.*/))),
  },
});
