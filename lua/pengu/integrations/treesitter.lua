-- Integración opcional con Tree-sitter.  Si el parser `pengu` no está
-- instalado, la sintaxis Vim sigue funcionando.

local config = require("pengu.config")

local M = {}

local function parser_available()
	local ok, loaded = pcall(vim.treesitter.language.add, "pengu")
	return ok and loaded == true
end

---@param bufnr integer
---@return boolean
function M.start(bufnr)
	if not parser_available() then
		return false
	end
	if vim.treesitter.highlighter and vim.treesitter.highlighter.active[bufnr] then
		return true
	end
	local ok = pcall(vim.treesitter.start, bufnr, "pengu")
	return ok
end

function M.setup()
	if config.get().treesitter == false then
		return
	end
	local group = vim.api.nvim_create_augroup("pengu.treesitter", { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = "pengu",
		callback = function(args)
			M.start(args.buf)
		end,
		desc = "pengu.nvim: iniciar Tree-sitter si está disponible",
	})
end

---@return boolean
function M.available()
	return parser_available()
end

return M
