-- Callback común cuando el servidor LSP se engancha a un buffer.

local config = require("pengu.config")

local M = {}

local function keymaps(bufnr)
	local map = function(mode, lhs, rhs, desc)
		vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc, silent = true })
	end
	map("n", "K", vim.lsp.buf.hover, "PenguScript: hover")
	map("n", "gd", vim.lsp.buf.definition, "PenguScript: definición")
	map("n", "gD", vim.lsp.buf.definition, "PenguScript: definición")
	map("n", "gr", vim.lsp.buf.references, "PenguScript: referencias")
	map("n", "<leader>rn", vim.lsp.buf.rename, "PenguScript: renombrar")
	map("n", "<leader>ca", vim.lsp.buf.code_action, "PenguScript: acciones de código")
	map("n", "<leader>cf", function()
		require("pengu.format").format_buffer(bufnr)
	end, "PenguScript: formatear")
end

---@param client vim.lsp.Client
---@param bufnr integer
function M.attach(client, bufnr)
	local opts = config.get().lsp

	if opts.semantic_tokens and client.server_capabilities.semanticTokensProvider then
		require("pengu.lsp.semantic_tokens").start(client, bufnr)
	end

	if opts.inlay_hints and client.server_capabilities.inlayHintProvider then
		require("pengu.lsp.inlay_hints").enable(bufnr)
	end

	if opts.code_lens and client.server_capabilities.codeLensProvider then
		require("pengu.lsp.codelens").enable(bufnr)
	end

	if opts.folding and client.server_capabilities.foldingRangeProvider then
		require("pengu.lsp.folding").enable(bufnr)
	end

	if opts.document_links and client.server_capabilities.documentLinkProvider then
		-- El servidor resuelve los `invoke`; el comando :PenguGotoModule los usa.
		vim.b[bufnr].pengu_document_links = true
	end

	if config.get().keymaps then
		keymaps(bufnr)
	end
end

return M
