-- Code lens: el servidor publica "▶ Ejecutar" sobre main. El comando real se
-- registra en lsp/init.lua como vim.lsp.commands["pengu.runFile"].

local M = {}

---@param bufnr integer
function M.enable(bufnr)
	if not vim.lsp.codelens then
		return
	end
	local ok = pcall(vim.lsp.codelens.enable, true, { bufnr = bufnr })
	if not ok then
		pcall(vim.lsp.codelens.enable, true, bufnr)
	end
end

---@param bufnr integer
function M.refresh(bufnr)
	if not vim.lsp.codelens then
		return
	end
	local ok = pcall(vim.lsp.codelens.refresh, { bufnr = bufnr })
	if not ok then
		pcall(vim.lsp.codelens.refresh, bufnr)
	end
end

--- Ejecuta un comando de code lens. El servidor solo usa `pengu.runFile`.
---@param command table
function M.execute(command)
	if not command or type(command) ~= "table" then
		return
	end
	local name = command.command
	if name == "pengu.runFile" then
		local file = command.arguments and command.arguments[1]
		if file then
			require("pengu.run").run_file(file, {})
		end
		return
	end
	if type(name) == "function" then
		name(command.arguments or {})
	end
end

return M
