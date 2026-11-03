" plugin/pengus.vim
" Carga automática: define los comandos :Pengu* y activa los autocomandos del
" plugin (LSP + Treesitter + formateo opcional) al arrancar Neovim, incluso si
" el usuario nunca llama a require("pengus").setup() (en ese caso se usan los
" valores por defecto).
if exists("g:loaded_pengus_plugin")
  finish
endif
let g:loaded_pengus_plugin = 1

" ---------------------------------------------------------------------------
" C embebido en los cuerpos `antiquus`
" ---------------------------------------------------------------------------
" El cuerpo de un `antiquus` es C literal entre r""" y """: lo resaltamos con
" `syntax/c.vim`. No se puede hacer desde `syntax/pengus.vim` porque Neovim
" vuelve a aplicar la sintaxis tras el FileType y `:syntax clear` vacía el
" cluster; desde el evento `Syntax` (que llega después) sí persiste.
function! s:load_embedded_c() abort
  let l:cur = get(b:, 'current_syntax', '')
  unlet! b:current_syntax
  silent! syntax include @pengusC syntax/c.vim
  if !empty(l:cur) && empty(get(b:, 'current_syntax', ''))
    let b:current_syntax = l:cur
  endif
  let b:pengus_embedded_c = 1
endfunction

augroup pengus_embedded_c
  autocmd!
  autocmd Syntax pengus call s:load_embedded_c()
augroup END

" ---------------------------------------------------------------------------
" Compilación, ejecución y diagnóstico
" ---------------------------------------------------------------------------

" C embebido en `antiquus`: arranca/reinicia/para clangd
command! -nargs=0 PenguAntiquusStart lua require("pengus.lsp").start_antiquus()
command! -nargs=0 PenguAntiquusRestart lua require("pengus.antiquus").restart()
command! -nargs=0 PenguAntiquusStop lua require("pengus.antiquus").stop()

" Compila el proyecto (psc build [args...])
command! -nargs=* -complete=file PenguBuild lua require("pengus.commands").build(<f-args>)

" Ejecuta el proyecto o un script (psc run [script] [args...]) en una terminal
command! -nargs=* -complete=file PenguRun lua require("pengus.commands").run(<f-args>)

" Comprueba los tipos del proyecto (psc check [args...]) en la quickfix
command! -nargs=* -complete=file PenguCheck lua require("pengus.commands").check(<f-args>)

" Ejecuta los tests del proyecto (psc test [args...]) en la quickfix
command! -nargs=* -complete=file PenguTest lua require("pengus.commands").test(<f-args>)

" Ejecuta los tests de forma continua ante cambios (psc test --watch) en una terminal
command! -nargs=* -complete=file PenguTestWatch lua require("pengus.commands").test_watch(<f-args>)

" Reejecuta al cambiar cualquier fuente (psc watch [script]) en una terminal
command! -nargs=* -complete=file PenguWatch lua require("pengus.commands").watch(<f-args>)

" Compila y ejecuta un script mostrando los tiempos por fase
command! -nargs=* -complete=file PenguTime lua require("pengus.commands").time(<f-args>)

" Evalúa una expresión de PenguScript (psc eval "EXPR")
command! -nargs=* PenguEval lua require("pengus.commands").eval(<f-args>)

" Imprime el C generado por `psc expand` en un split
command! -nargs=* -complete=file PenguExpand lua require("pengus.commands").expand(<f-args>)

" ---------------------------------------------------------------------------
" Formato, documentación, bindings y assets
" ---------------------------------------------------------------------------

" Formatea el archivo actual (psc fmt --stdin [args...])
command! -nargs=* PenguFmt lua require("pengus.commands").format(<f-args>)

" Genera la documentación Markdown del proyecto (psc doc)
command! -nargs=* -complete=file PenguDoc lua require("pengus.commands").doc(<f-args>)

" Genera un binding .d.pengu desde cabeceras de C (psc bind)
command! -nargs=* -complete=file PenguBind lua require("pengus.commands").bind(<f-args>)

" Inspecciona o regenera los assets embebidos (psc assets [--list])
command! -nargs=* PenguAssets lua require("pengus.commands").assets(<f-args>)

" Ejecuta el arnés de benchmarks (psc benchmark)
command! -nargs=* PenguBench lua require("pengus.commands").benchmark(<f-args>)

" ---------------------------------------------------------------------------
" Proyecto y mantenimiento
" ---------------------------------------------------------------------------

" Crea un proyecto nuevo (pengu init <name>)
command! -nargs=* PenguInit lua require("pengus.commands").init(<f-args>)

" Instala un módulo o binding externo (pengu add <url>)
command! -nargs=* PenguAdd lua require("pengus.commands").add(<f-args>)

" Actualiza las dependencias del proyecto (pengu update)
command! -nargs=* PenguUpdate lua require("pengus.commands").update(<f-args>)

" Limpia el directorio build/ y las cachés (pengu clean)
command! -nargs=* PenguClean lua require("pengus.commands").clean(<f-args>)

" Recoge los binarios de script en caché (pengu gc)
command! -nargs=* PenguGc lua require("pengus.commands").gc(<f-args>)

" Diagnóstico del toolchain y del proyecto (pengu doctor)
command! -nargs=* PenguDoctor lua require("pengus.commands").doctor(<f-args>)

" Muestra la versión del toolchain (pengu -V)
command! -nargs=0 PenguVersion lua require("pengus.commands").version()

" ---------------------------------------------------------------------------
" LSP
" ---------------------------------------------------------------------------

" Inicia el servidor LSP en el buffer actual
command! -nargs=0 PenguLspStart lua require("pengus.lsp").start_current()

" Reinicia el servidor LSP
command! -nargs=0 PenguLspRestart lua require("pengus.lsp").restart()

" Abre el log del LSP
command! -nargs=0 PenguLspLog lua require("pengus.lsp").open_log()

" Alterna los Inlay Hints del buffer actual
command! -nargs=0 PenguInlay lua require("pengus.lsp").toggle_inlay()

" Muestra el estado del LSP y del plugin (binario, config efectiva, clientes,
" snippets y clangd). Equivalente en texto a `:checkhealth pengus`.
command! -nargs=0 PenguLspInfo lua require("pengus.commands").lsp_info()

" Estado de los snippets (motor detectado, número disponible y rutas).
" Con `install`, copia el catálogo a `stdpath("config")/snippets/pengus.json`.
command! -nargs=? PenguSnippets
      \ lua require("pengus.commands").snippets_report(<q-args>)

" ---------------------------------------------------------------------------
" Autocomandos (LSP, Treesitter, formato al guardar) con la configuración
" efectiva: si el usuario ejecutó setup() antes, esta llamada reutiliza sus
" opciones; si no, aplica los valores por defecto.
" ---------------------------------------------------------------------------
lua require("pengus.lsp").setup()
lua require("pengus.commands").setup()
lua require("pengus.highlights").setup(require("pengus.config").get())
lua require("pengus.snippets").setup(require("pengus.config").get())
