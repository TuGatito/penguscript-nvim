# Changelog

Todas las novedades relevantes de este proyecto se documentan aquí.
El formato sigue [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/)
y el versionado semántico.

## [1.1.0] - 2026-12-16

### Added

- Soporte de PenguScript 0.3/0.4: `glyph`, `inscribe`, `mirror`, `defer`,
  `private`, tuberías contextuales `pipe`, cadenas de métodos multilínea,
  `Channel`, `ThreadPool` y `Task`.
- Snippets nuevos (`glifo`, `glifo-needs`, `inscribir`, `inscribir-unsafe`,
  `diferido`, `diferido-bloque`, `privado`, `privado-campo`,
  `privado-constructor`, `privado-metodo`, `tuberia`, `tuberia-multiple`,
  `cadena-metodo`, `espejo`, `espejo-destructuring`, `propagacion`,
  `parametro-default`, `campo-default`, `mapa-shorthand`, `retorno-ref`,
  `retorno-mut-ref`, `iterable`): 91 plantillas en total.
- Indentación de bloques `glyph`/`inscribe`/`defer`, miembros `private` y
  continuaciones de cadenas `.metodo()` y tuberías `pipe`.
- Gramática Tree-sitter y queries actualizadas y regeneradas con ABI 14.
- `:checkhealth pengu` valida el lenguaje 0.4.0, los comandos `doc`/`audit` y
  avisa si el binario instalado es antiguo.

### Changed

- Documentación, fixtures y tests actualizados a PenguScript 0.4.0.
- Versión del plugin 1.1.0.

## [1.0.0] - 2026-12-11

### Added

- Fase 1: esqueleto del plugin para PenguScript 0.2 (`pengu`), detección de
  filetype `pengu`, opciones de buffer (2 espacios, `--`, `.pengu/.d.pengu`),
  configuración, resolución del binario en PATH, raíz de proyecto por
  `pengu.toml`, enlaces de semantic tokens, health check, tests headless y CI.
- Fase 2: sintaxis Vim completa para PenguScript 0.2 (declaraciones, control,
  tipos, literales, interpolación `#{...}`, Unicode y todos los operadores),
  enlaces exclusivos a grupos estándar para compatibilidad con cualquier tema,
  fixture `all_syntax.pengu` y tests de resaltado.
- Fase 3: integración LSP nativa (`pengu lsp`) para Neovim 0.11+ y arranque
  manual compatible con 0.10, sin duplicar clientes; semantic tokens, inlay
  hints, code lens (`pengu.runFile`), plegado, enlaces de módulo
  (`:PenguGotoModule`/`:PenguLinks`), keymaps opcionales y reinicio del servidor.
- Fase 4: comandos `:PenguRun`, `:PenguRunProject`, `:PenguBuild`,
  `:PenguBuildProject`, `:PenguCheck`, `:PenguCheckProject`, `:PenguTest`,
  `:PenguFmt`, `:PenguFmtCheck`, `:PenguDoctor`, `:PenguSize`, `:PenguDoc`,
  `:PenguBindgen`, `:PenguNew`, `:PenguInit`, `:PenguAdd`, `:PenguRemove`,
  `:PenguInstall`, `:PenguUpdate`, `:PenguAudit`, `:PenguClean`, `:PenguSizeAt`,
  `:PenguRefreshSizes` y `:PenguPerf`; ejecución en terminal, build/check
  asíncronos con `vim.system`, diagnósticos JSON en quickfix y formato LSP con
  fallback a `pengu fmt`.
- Fase 5: snippets VSCode de PenguScript (69 plantillas, incluidas FFI, host,
  bits, memoria y match con guard) con integración automática en blink.cmp y
  LuaSnip; indentación de 2 espacios para funciones, control, runes, omens,
  switches, declares, continuaciones entre paréntesis y dedent de
  `else`/`when`/`until`.
- Fase 6: documentación completa en `README.md` y `doc/pengu.txt`, salud con
  recuento de snippets, CI para Neovim 0.10/0.11/nightly, versión 1.0.0 y guía
  de migración desde el plugin antiguo de `pengus`.
- Fase 7: gramática Tree-sitter (`tree-sitter/`), scanner de
  `INDENT`/`DEDENT`/`SAME_INDENT`, parser C generado con ABI 14, integración
  opcional con `vim.treesitter.start` y consultas de resaltado, indentación,
  plegado, locals e inyecciones, con job de CI que verifica que el parser
  generado está al día.

### Fixed

- Arranque explícito del LSP cuando lazy.nvim carga el plugin desde
  `ft = "pengu"` y el FileType actual ya se disparó.
- Resaltado de los operadores lógicos `and`, `or` y `not`.
