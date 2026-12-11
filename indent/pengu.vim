" Indentación de archivos PenguScript.

if exists("b:did_indent")
  finish
endif

setlocal indentexpr=v:lua.require'pengu.indent'.get_indent()
setlocal indentkeys=0{,0},0),0],:,0#,!^F,o,O,e,0else,0when,0until

let b:did_indent = 1

let b:undo_indent = 'setlocal indentexpr< indentkeys<'
