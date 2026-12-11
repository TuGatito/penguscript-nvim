# pengu.nvim

Soporte de **PenguScript 0.2** para Neovim y LazyVim: sintaxis, LSP, compilación,
ejecución, tests, formateo, snippets y Tree-sitter.

> Este plugin usa el binario `pengu` que esté en el `PATH`. No compila ni
> empaqueta el compilador por su cuenta.

## Requisitos

- Neovim 0.10 o superior.
- [`pengu`](https://github.com/TuGatito/PenguScript) instalado en el `PATH`
  (el repositorio del lenguaje incluye `scripts/install.sh`).
- Un compilador de C++20 (`g++` o `clang++`) para el target `cpp`.

La instalación, las opciones y los comandos se documentan en detalle más
adelante; el plugin está en desarrollo activo y la versión `1.0.0` se publicará
cuando estén completas todas las fases.
