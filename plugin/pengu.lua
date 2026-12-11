-- Carga temprana de pengu.nvim.  No llama a setup(): LazyVim lo hace con las
-- opciones del spec.  Los comandos se registran aquí para que existan aunque
-- el usuario aún no haya ejecutado setup.

if vim.g.loaded_pengu == 1 then
  return
end
vim.g.loaded_pengu = 1

vim.filetype.add({
  extension = {
    pengu = "pengu",
  },
  pattern = {
    [".*%.d%.pengu$"] = "pengu",
  },
})

local ok, commands = pcall(require, "pengu.commands")
if ok then
  commands.setup()
end
