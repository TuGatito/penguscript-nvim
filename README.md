# pengu.nvim

Soporte completo de **PenguScript 0.4** para Neovim y LazyVim: resaltado de
sintaxis, LSP, compilación, ejecución, tests, formateo, snippets, indentación y
Tree-sitter.

> El plugin usa el binario `pengu` que ya esté en el `PATH`. No compila ni
> empaqueta el compilador por su cuenta. Instálalo desde el repositorio del
> lenguaje con `scripts/install.sh`.

- Repositorio del lenguaje: <https://github.com/TuGatito/PenguScript>
- Documentación del lenguaje: <https://github.com/TuGatito/PenguScript/tree/main/docs>

## Características

- Filetype `pengu` para `.pengu` y `.d.pengu`.
- Comentarios `--`, indentación de 2 espacios y `commentstring` correcto.
- Sintaxis Vim completa, enlazada solo a grupos estándar para funcionar con
  cualquier tema (Catppuccin, Tokyonight, etc.).
- LSP nativo con `pengu lsp`: diagnósticos, hover, completion, firma,
  definición, referencias, rename, símbolos, formato, inlay hints, semantic
  tokens, plegado, code actions, document links y code lens.
- Compilación y ejecución para los targets `cpp` y `js` desde Neovim.
- Diagnósticos de `pengu check --json` en la lista rápida.
- Tests `*.test.pengu` en una terminal.
- Formato con el LSP y fallback a `pengu fmt` (sin `--stdin`).
- Snippets de PenguScript para blink.cmp, LuaSnip y el formato VSCode.
- Sintaxis 0.4: `glyph`, `inscribe`, `mirror`, `defer`, `private`, tuberías
  `pipe`, cadenas de métodos multilínea, valores por defecto, `?` postfijo,
  retornos por referencia y `Channel`/`ThreadPool`/`Task`.
- Indentación para funciones, control, runes, omens, switches, `glyph`,
  `inscribe`, `defer`, `private`, cadenas de métodos y tuberías.
- Tree-sitter opcional con queries de resaltado, plegado, indentación, locals e
  inyecciones.
- `:checkhealth pengu` (valida el lenguaje 0.4.0 y los comandos nuevos) y tests
  headless en CI.

## Requisitos

- Neovim **0.10** o superior. Se recomienda 0.11+ para el LSP nativo.
- `pengu` en el `PATH` (o configurar `vim.g.pengu_bin_path`).
- Un compilador de **C++20** (`g++` o `clang++`) para el target `cpp`.
- Opcional: `tree-sitter` CLI y un compilador C para construir el parser.
- Opcional: `blink.cmp`, `LuaSnip` o `mini.snippets` para los snippets.

## Instalación con LazyVim

Añade el plugin a `lua/plugins/pengu.lua`:

```lua
return {
  {
    "TuGatito/penguscript-nvim",
    ft = "pengu",
    opts = {},
  },
}
```

Lazy.nvim llamará a `require("pengu").setup(opts)` automáticamente. Si no usas
LazyVim, cualquier gestor de plugins sirve; el plugin no depende de LazyVim.

### Instalación manual

```lua
require("pengu").setup({
  -- opciones (ver más abajo)
})
```

Asegúrate de que el directorio del plugin esté en `runtimepath`.

## Inicio rápido

1. Instala el compilador desde el repositorio del lenguaje:

   ```sh
   cd /ruta/a/PenguScript
   ./scripts/install.sh
   ```

2. Comprueba que Neovim lo encuentra:

   ```vim
   :PenguVersion
   ```

3. Abre un archivo `.pengu`, por ejemplo `examples/01_hello/main.pengu`, y usa
   `:PenguRun`.

## Comandos

| Comando | Acción |
| --- | --- |
| `:PenguRun [args] [-- args]` | Compila y ejecuta el buffer actual. |
| `:PenguRunProject [args] [-- args]` | Ejecuta la entrada de `pengu.toml`. |
| `:PenguBuild [args]` | Compila el buffer actual. |
| `:PenguBuildProject [args]` | Compila la entrada del proyecto. |
| `:PenguCheck [args]` | Analiza el buffer y llena la lista rápida. |
| `:PenguCheckProject [args]` | Analiza la entrada del proyecto. |
| `:PenguTest [dir]` | Ejecuta `*.test.pengu` en una terminal. |
| `:PenguFmt` | Formatea el buffer actual (LSP o `pengu fmt`). |
| `:PenguFmtCheck [dir]` | Comprueba el formato sin escribir. |
| `:PenguDoctor [args]` | Muestra el toolchain y la stdlib. |
| `:PenguSize [args]` | Mide tamaños y alineación (target `cpp`). |
| `:PenguDoc [args]` | Genera documentación Markdown. |
| `:PenguBindgen <cabecera.h> [args]` | Genera un `.d.pengu` desde C/C++. |
| `:PenguNew <nombre> [args]` | Crea un proyecto nuevo. |
| `:PenguInit [args]` | Inicializa un proyecto en el directorio actual. |
| `:PenguAdd <spec>` | Añade una dependencia Git. |
| `:PenguRemove <alias>` | Elimina una dependencia. |
| `:PenguInstall [args]` | Instala dependencias y escribe `pengu.lock`. |
| `:PenguUpdate [alias]` | Actualiza dependencias. |
| `:PenguAudit` | Audita el lock y los checkouts. |
| `:PenguClean` | Borra `.pengu-cache`. |
| `:PenguLspRestart` | Reinicia el cliente LSP. |
| `:PenguLspInfo` | Muestra los clientes LSP activos. |
| `:PenguGotoModule` | Abre el módulo de un `invoke` bajo el cursor. |
| `:PenguLinks` | Lista los enlaces de módulos del buffer. |
| `:PenguInlayToggle` | Alterna los inlay hints. |
| `:PenguSizeAt` | Muestra el tamaño del símbolo bajo el cursor. |
| `:PenguRefreshSizes` | Refresca la tabla de tamaños del LSP. |
| `:PenguPerf` | Muestra los tiempos internos del LSP. |
| `:PenguInfo` | Resumen del plugin. |
| `:PenguVersion` | Versión de `pengu`. |

Los argumentos anteriores a `--` se pasan a `pengu run`; los posteriores se
pasan al programa:

```vim
:PenguRun --release -- uno dos
```

## Configuración

Valores por defecto:

```lua
require("pengu").setup({
  bin = nil, -- nil usa vim.g.pengu_bin_path, $PENGU_BIN_PATH o "pengu"
  filetypes = { "pengu" },
  root_markers = { "pengu.toml", "pengu.lock", ".git" },

  lsp = {
    enabled = true,
    inlay_hints = true,
    inlay_sizes = false,
    hover_sizes = true,
    semantic_tokens = true,
    code_lens = true,
    folding = true,
    document_links = true,
    settings = {},
  },

  build = { target = "cpp", release = false, args = {} },
  run = { target = "cpp", release = false, args = {} },
  check = { on_save = false, args = {} },
  format = { on_save = false, timeout = 3000, conform = false },

  snippets = true,
  treesitter = "auto",
  keymaps = false,
  notify = true,
  terminal = "auto",
})
```

`build.target` y `run.target` aceptan `"cpp"` o `"js"`. También puedes pasar
`--target js` en los comandos.

### Formato al guardar

Está **desactivado** por defecto. Para activarlo:

```lua
require("pengu").setup({
  format = { on_save = true },
})
```

El plugin intenta primero `textDocument/formatting` del LSP y usa `pengu fmt`
como fallback. Para usar conform.nvim, configura el LSP como formateador; el
plugin no registra un formatter de conform que vacíe el buffer:

```lua
{
  "stevearc/conform.nvim",
  opts = {
    formatters_by_ft = {
      -- El LSP de pengu ya implementa el formato; no hace falta conform.
    },
  },
}
```

### Comprobación al guardar

```lua
require("pengu").setup({
  check = { on_save = true },
})
```

Los diagnósticos se publican en la lista rápida sin abrirla.

### Keymaps opcionales

Con `keymaps = true`, se añaden keymaps locales al buffer: `K`, `gd`, `gD`,
`gr`, `<leader>rn`, `<leader>ca` y `<leader>cf`. Por defecto no se toca ningún
keymap global.

### Terminal

`terminal = "auto"` usa Snacks si está disponible y, si no, una terminal nativa.
Usa `terminal = "native"` para forzar la terminal de Neovim.

## LSP

El plugin configura `pengu lsp` mediante `vim.lsp.config`/`vim.lsp.enable` en
Neovim 0.11+ y mediante un autocmd y `vim.lsp.start` en 0.10. No arranca dos
clientes para el mismo buffer.

Capacidades que aprovecha:

- diagnósticos, hover, completion, signature help, definición, referencias y
  rename;
- símbolos de documento y de workspace;
- formato de documento;
- inlay hints de tipos inferidos y, opcionalmente, tamaños;
- semantic tokens;
- plegado;
- code actions;
- document links de `invoke`;
- code lens `▶ Ejecutar` sobre `main`, que ejecuta el archivo con `:PenguRun`.

La raíz del proyecto se localiza por `pengu.toml`, con `pengu.lock` y `.git`
como respaldo.

## Snippets

`snippets/pengu.json` usa el formato VSCode y contiene 91 plantillas: `main`,
`invoke`, `realm`, `rune`, `omen`, `flags`, `echo`, `seal`, `enchanting`,
`declare`, `extern`, funciones, control, literales, FFI, `host`, `meld`, `bits`,
memoria, `glyph`, `inscribe`, `mirror`, `defer`, `private`, tuberías `pipe`,
cadenas de métodos, valores por defecto, propagación `?` y protocolo `iter`.

- **blink.cmp**: el plugin añade su directorio a `snippets` en
  `search_paths`. Si blink ya había construido su registro, reinicia Neovim.
- **LuaSnip**: se cargan con `luasnip.loaders.from_vscode`.
- **mini.snippets**: puedes cargar el JSON con su API; el plugin no depende de
  mini.snippets.

Para usar los snippets en otro motor, apunta a `snippets/pengu.json`.

## Indentación

`indent/pengu.vim` usa `lua/pengu/indent.lua` y aplica 2 espacios. Reconoce
funciones y métodos, `if/unless/while/for/repeat/do/switch/match`, `rune`,
`omen`, `flags omen`, `enchanting`, `glyph`, `inscribe`, `defer`, `private`,
`declare`, `extern`, `host`, `meld`, constructores, destructores y operadores.
Dedenta `else`, `when` y `until`, mantiene continuaciones dentro de paréntesis
y corchetes y alinea cadenas `.metodo()` y líneas `pipe`.

## Sintaxis 0.4

- Declaraciones: `glyph Nombre<T> [needs ...]`, `inscribe Glyph for Rune`,
  `unsafe inscribe Send for Rune`, `mirror<Rune>`, `defer` (inline o bloque) y
  `private` en declaraciones, campos, constructores y métodos.
- Expresiones: tuberías `pipe funcion()` (incluido `alias::funcion()`), cadenas
  de métodos multilínea `.metodo()`, propagación `?`, parámetros y campos con
  valor por defecto y literales de mapa abreviados.
- Retornos por referencia `-> ref<T>` / `-> mut ref<T>` con `return @`, y
  protocolo `iter`/`next` para iterables personalizados.
- `Channel`, `ThreadPool` y `Task` se resaltan como tipos.
- Los snippets nuevos usan prefijos en español (`glifo`, `inscribir`,
  `diferido`, `privado`, `tuberia`, `cadena-metodo`, `espejo`, `propagacion`).

## Tree-sitter

El parser vive en [`tree-sitter/`](tree-sitter) (gramática, scanner de
INDENT/DEDENT y queries). La sintaxis Vim sigue funcionando aunque no instales
el parser.

Instalación local:

```sh
cd tree-sitter
tree-sitter generate
tree-sitter build --output pengu.so
mkdir -p ~/.local/share/nvim/site/parser
cp pengu.so ~/.local/share/nvim/site/parser/pengu.so
```

Con `nvim-treesitter`, añade el directorio del parser a `parser_install_dir` o
copia `pengu.so` al directorio de parsers. Las queries están en
`tree-sitter/queries/pengu/`.

## Salud

```vim
:checkhealth pengu
```

Comprueba Neovim, el binario y su versión, los subcomandos disponibles,
`pengu doctor --json`, compiladores C++, clientes LSP, snippets y parser
Tree-sitter.

## Migración desde el plugin antiguo

El plugin antiguo daba soporte a PenguScript 0.31, que compilaba a C y usaba el
filetype `pengus`, el binario `psc` y comentarios con `#`. PenguScript 0.4 es
otro lenguaje: filetype `pengu`, binario `pengu`, backend C++20/JS y comentarios
`--`.

No hay capa de compatibilidad con `pengus`. Si tienes archivos antiguos,
conviértelos o elimina el plugin viejo. La referencia vigente del lenguaje está
en el [repositorio de PenguScript](https://github.com/TuGatito/PenguScript).

## Desarrollo

```sh
stylua lua tests
nvim --headless -u tests/minimal_init.lua -l tests/run.lua
```

Los tests no necesitan que `pengu` esté instalado; las comprobaciones que lo
usan se omiten o se marcan como advertencia.

## Licencia

MIT. Consulta [LICENSE](LICENSE).
