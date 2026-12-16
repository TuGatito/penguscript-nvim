; Resaltado Tree-sitter para PenguScript 0.2.
; Todas las capturas son estándar para que cualquier tema las enlace.

(comment) @comment
(string) @string
(escape_sequence) @string.escape
(interpolation) @string.special
(char) @character
(number) @number

((keyword) @keyword.conditional
  (#match? @keyword.conditional "^(if|unless|else|switch|when|then|match|do|while|until|repeat|for|in|break|continue|return|pass)$"))

((keyword) @keyword.repeat
  (#match? @keyword.repeat "^(while|until|repeat|for)$"))

((keyword) @keyword.exception
  (#match? @keyword.exception "^(declare|extern|unsafe|defer)$"))

((keyword) @keyword.type
  (#match? @keyword.type "^(realm|rune|omen|echo|seal|enchanting|glyph|inscribe|mirror|heir|flags|meld|host|opaque|callback|define|link)$"))

((keyword) @keyword.storage
  (#match? @keyword.storage "^(mut|const|static|async|await|needs|private|operator|constructor|destructor|parent)$"))

((keyword) @keyword.import
  (#match? @keyword.import "^(invoke|from|as)$"))

((keyword) @boolean
  (#match? @boolean "^(true|false)$"))

((keyword) @constant.builtin
  (#match? @constant.builtin "^(none|nullptr)$"))

((keyword) @keyword
  (#not-match? @keyword "^(if|unless|else|switch|when|then|match|do|while|until|repeat|for|in|break|continue|return|pass|declare|extern|unsafe|realm|rune|omen|echo|seal|enchanting|glyph|inscribe|mirror|heir|flags|meld|host|opaque|callback|define|link|mut|const|static|async|await|needs|private|operator|constructor|destructor|parent|defer|invoke|from|as|true|false|none|nullptr)$"))

(operator) @operator
(punctuation) @punctuation.delimiter
(type_identifier) @type
(identifier) @variable

((operator) @variable.builtin
  (#eq? @variable.builtin "@"))

((identifier) @namespace
  .
  (operator) @_scope
  (#eq? @_scope "::"))

((operator) @_variant
  .
  (type_identifier) @constructor
  (#eq? @_variant "::"))

(ERROR) @error
