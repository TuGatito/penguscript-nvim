# Tree-sitter para PenguScript

Gramática de PenguScript 0.2 para Tree-sitter, con scanner externo de
`INDENT`/`DEDENT` y consultas para nvim-treesitter.

## Generar y compilar

```sh
cd tree-sitter
tree-sitter generate --abi 14
tree-sitter build --output pengu.so
```

Copia `pengu.so` a un directorio `parser/` dentro de tu `runtimepath`, por
ejemplo:

```sh
mkdir -p ~/.local/share/nvim/site/parser
cp pengu.so ~/.local/share/nvim/site/parser/pengu.so
```

Neovim usará las queries de `queries/pengu/` del plugin. La sintaxis Vim sigue
siendo el fallback cuando el parser no está instalado.

## Estructura

- `grammar.js`: gramática de tokens, líneas y bloques por indentación.
- `src/scanner.c`: scanner de `_newline`, `_indent`, `_dedent` y
  `_same_indent`.
- `queries/pengu/`: resaltado, indentación, plegado, locals e inyecciones.
- `src/parser.c`, `src/grammar.json`, `src/node-types.json`: parser generado
  (se versiona para que el plugin funcione sin ejecutar `tree-sitter generate`).

## Limitaciones

La gramática es deliberadamente tolerante: reconoce tokens, líneas y bloques,
pero no construye un AST semántico completo. El LSP sigue siendo la fuente de
verdad para tipos, símbolos y diagnósticos.
