-- Inlay hints del LSP de PenguScript (tipos inferidos y, opcionalmente, tamaños).

local M = {}

local function enable(bufnr)
	local ok = pcall(vim.lsp.inlay_hint.enable, true, { bufnr = bufnr })
	if not ok then
		ok = pcall(vim.lsp.inlay_hint.enable, true, bufnr)
	end
	if ok then
		vim.b[bufnr].pengu_inlay_hints = true
	end
	return ok
end

local function disable(bufnr)
	local ok = pcall(vim.lsp.inlay_hint.enable, false, { bufnr = bufnr })
	if not ok then
		ok = pcall(vim.lsp.inlay_hint.enable, false, bufnr)
	end
	if ok then
		vim.b[bufnr].pengu_inlay_hints = false
	end
	return ok
end

---@param bufnr integer
function M.enable(bufnr)
	if vim.lsp.inlay_hint then
		enable(bufnr)
	end
end

---@param bufnr integer
function M.toggle(bufnr)
	if not vim.lsp.inlay_hint then
		require("pengu.util").notify("inlay hints no disponibles en este Neovim", vim.log.levels.WARN)
		return
	end

	local enabled = vim.b[bufnr].pengu_inlay_hints
	if enabled == nil then
		local ok, value = pcall(vim.lsp.inlay_hint.is_enabled, { bufnr = bufnr })
		if not ok then
			ok, value = pcall(vim.lsp.inlay_hint.is_enabled, bufnr)
		end
		enabled = ok and value or false
	end

	if enabled then
		disable(bufnr)
	else
		enable(bufnr)
	end
end

return M
