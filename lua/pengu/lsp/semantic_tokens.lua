-- Semantic tokens LSP. La leyenda la define el servidor; el plugin solo los
-- activa y deja que los grupos @lsp.* se enlacen en highlights.lua.

local M = {}

---@param client vim.lsp.Client
---@param bufnr integer
function M.start(client, bufnr)
	if not client.server_capabilities.semanticTokensProvider then
		return
	end
	if type(vim.lsp.semantic_tokens.enable) == "function" then
		pcall(vim.lsp.semantic_tokens.enable, true, { bufnr = bufnr, client_id = client.id })
		return
	end
	pcall(vim.lsp.semantic_tokens.start, bufnr, client.id)
end

---@param bufnr integer
function M.stop(bufnr)
	if type(vim.lsp.semantic_tokens.enable) == "function" then
		pcall(vim.lsp.semantic_tokens.enable, false, { bufnr = bufnr })
		return
	end
	pcall(vim.lsp.semantic_tokens.stop, bufnr)
end

return M
