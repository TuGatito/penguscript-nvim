-- Inicialización mínima para tests headless.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(root)

vim.opt.swapfile = false
vim.opt.shadafile = "NONE"
vim.opt.undofile = false
vim.opt.backup = false
vim.opt.writebackup = false

vim.cmd("filetype plugin indent on")
vim.cmd("syntax on")

vim.g.pengu_bin_path = vim.env.PENGU_BIN_PATH or "pengu"
require("pengu").setup({ notify = false })
