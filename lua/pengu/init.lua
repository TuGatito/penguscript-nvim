-- pengu.nvim: soporte de PenguScript para Neovim / LazyVim.

local M = {}

local config = require("pengu.config")

---Configura el plugin.  LazyVim lo llama automáticamente al cargar el spec
---con `opts = {}` (o cualquier tabla de opciones).
---@param opts table|nil
---@return table
function M.setup(opts)
	if vim.fn.has("nvim-0.10") == 0 then
		vim.notify("pengu.nvim requiere Neovim 0.10 o superior.", vim.log.levels.ERROR)
		return M
	end

	config.setup(opts)
	require("pengu.highlights").setup()

	local ok_snippets, snippets = pcall(require, "pengu.snippets")
	if ok_snippets and config.get().snippets then
		snippets.setup()
	end

	local ok_commands, commands = pcall(require, "pengu.commands")
	if ok_commands then
		commands.setup()
	end

	local ok_lsp, lsp = pcall(require, "pengu.lsp")
	if ok_lsp and config.get().lsp.enabled then
		lsp.setup()
	end

	local ok_ts, treesitter = pcall(require, "pengu.integrations.treesitter")
	if ok_ts and config.get().treesitter ~= false then
		treesitter.setup()
	end

	M._setup_autocmds()
	return M
end

function M._setup_autocmds()
	local opts = config.get()
	local group = vim.api.nvim_create_augroup("pengu.autocmds", { clear = true })

	if opts.format.on_save then
		vim.api.nvim_create_autocmd("BufWritePre", {
			group = group,
			pattern = "*.pengu",
			callback = function(args)
				require("pengu.format").format_buffer(
					args.buf,
					{ async = false, timeout = opts.format.timeout, silent = true }
				)
			end,
			desc = "pengu.nvim: formatear al guardar",
		})
	end

	if opts.check.on_save then
		vim.api.nvim_create_autocmd("BufWritePost", {
			group = group,
			pattern = "*.pengu",
			callback = function(args)
				require("pengu.check").check_file(vim.api.nvim_buf_get_name(args.buf), {
					bufnr = args.buf,
					open = false,
					notify = false,
					quiet = true,
				})
			end,
			desc = "pengu.nvim: comprobar al guardar",
		})
	end
end

---@return string|nil
function M.version()
	return require("pengu.bin").version()
end

---@return string
function M.bin()
	return require("pengu.bin").path()
end

---Muestra un resumen del estado del plugin.
function M.info()
	local bin = require("pengu.bin")
	local project = require("pengu.project")
	local clients = require("pengu.util").lsp_clients({ name = "pengu" })
	local lines = {
		"pengu.nvim",
		"  binario: " .. bin.path(),
		"  versión: " .. tostring(bin.version() or "no disponible"),
		"  proyecto: " .. project.root(),
		"  clientes LSP: " .. tostring(#clients),
		"  target build: " .. config.target("build"),
		"  target run: " .. config.target("run"),
	}
	vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "pengu.nvim" })
end

return M
