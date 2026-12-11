-- Plegado mediante textDocument/foldingRange.

local M = {}

---@param bufnr integer
function M.enable(bufnr)
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_win_get_buf(win)
	if buf ~= bufnr then
		return
	end
	vim.wo[win].foldmethod = "expr"
	vim.wo[win].foldexpr = "v:lua.vim.lsp.foldexpr()"
	vim.wo[win].foldlevel = 99
	vim.wo[win].foldenable = true
end

return M
