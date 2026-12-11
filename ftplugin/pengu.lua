-- Opciones de buffer para archivos PenguScript.

local function set(name, value)
  vim.bo[name] = value
end

set("commentstring", "-- %s")
set("comments", ":--")
set("expandtab", true)
set("shiftwidth", 2)
set("tabstop", 2)
set("softtabstop", 2)
set("suffixesadd", ".pengu,.d.pengu")
set("iskeyword", "@,48-57,_,192-255")
set("indentexpr", "v:lua.require'pengu.indent'.get_indent()")
set("indentkeys", "0{,0},0),0],:,0#,!^F,o,O,e")
set("makeprg", require("pengu.bin").path() .. " build %")
set(
  "errorformat",
  table.concat({
    "%f:%l:%c: %t%*[^:]: %m",
    "%f:%l: %t%*[^:]: %m",
    "%t%*[^:]: %m",
    "%-G%.%#",
  }, ",")
)

vim.b.undo_ftplugin = table.concat({
  "setlocal commentstring< comments< expandtab< shiftwidth< tabstop< softtabstop<",
  "setlocal suffixesadd< iskeyword< indentexpr< indentkeys< makeprg< errorformat<",
}, " | ")
