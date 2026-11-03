-- Init mínimo para los tests headless del plugin.
--
--   nvim --headless --clean -u tests/minimal_init.lua \
--     tests/fixtures/project/src/main.pengu -c 'luafile tests/run.lua'
--
-- No carga LazyVim ni ningún otro plugin: sólo el repo en el runtimepath.
local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(repo)
vim.opt.swapfile = false
vim.opt.shadafile = "NONE"
vim.opt.shortmess:append("I") -- sin pantalla de intro

vim.filetype.add({
  extension = { pengu = "pengus", pengus = "pengus" },
  pattern = { [".*%.d%.pengu"] = "pengus" },
})

vim.cmd("filetype plugin indent on")
vim.cmd("syntax on")

require("pengus").setup({
  -- Silencia notificaciones durante los tests (los fallos se reportan aparte).
  notify = false,
})
