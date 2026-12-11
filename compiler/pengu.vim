" Compilador de PenguScript para `:make` y `:compiler pengu`.
if exists("current_compiler")
  finish
endif
let current_compiler = "pengu"

let s:save_cpo = &cpo
set cpo&vim

CompilerSet makeprg=pengu\ build\ %
CompilerSet errorformat=%f:%l:%c:\ %t%*[^:]:\ %m,%f:%l:\ %t%*[^:]:\ %m,%t%*[^:]:\ %m,%-G%.%#

let &cpo = s:save_cpo
unlet s:save_cpo
