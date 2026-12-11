-- Formato de buffers.  Preferimos textDocument/formatting del LSP; si no hay
-- cliente, usamos `pengu fmt <archivo>` en su lugar (el comando no acepta stdin).

local config = require("pengu.config")
local bin = require("pengu.bin")
local util = require("pengu.util")

local M = {}

local function formatting_client(bufnr)
	if not vim.lsp.get_clients then
		return nil
	end
	for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
		if client.server_capabilities.documentFormattingProvider then
			return client
		end
	end
	return nil
end

---@param bufnr integer
---@return boolean
function M.has_lsp(bufnr)
	return formatting_client(bufnr) ~= nil
end

local function reload(bufnr)
	if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
		return
	end
	vim.api.nvim_buf_call(bufnr, function()
		vim.cmd("silent noautocmd edit!")
	end)
end

---Formatea con `pengu fmt` de forma síncrona.  En BufWritePre se escribe el
---buffer sin autocmds para que el formateador vea el contenido actual.
---@param bufnr integer
---@param opts table
---@return boolean
function M.format_external_sync(bufnr, opts)
	local path = util.buffer_path(bufnr)
	if not path then
		return false
	end
	if not bin.ensure() then
		return false
	end
	if vim.bo[bufnr].modified then
		local ok = pcall(vim.api.nvim_buf_call, bufnr, function()
			vim.cmd("silent noautocmd write")
		end)
		if not ok then
			return false
		end
	end
	local result = vim.system({ bin.path(), "fmt", path }, { text = true, timeout = opts.timeout or 3000 }):wait()
	if result.code ~= 0 then
		if not opts.silent then
			util.notify((result.stderr or result.stdout or "pengu fmt falló"):gsub("%s+$", ""), vim.log.levels.ERROR)
		end
		return false
	end
	reload(bufnr)
	return true
end

---Formatea con `pengu fmt` de forma asíncrona.
---@param bufnr integer
---@param opts table
---@return boolean
function M.format_external_async(bufnr, opts)
	local path = util.buffer_path(bufnr)
	if not path then
		return false
	end
	if not bin.ensure() then
		return false
	end
	if vim.bo[bufnr].modified then
		util.ensure_saved(bufnr, function(ok)
			if not ok then
				return
			end
			M.format_external_async(bufnr, opts)
		end)
		return true
	end
	util.system({ bin.path(), "fmt", path }, { timeout = opts.timeout or 3000 }, function(result)
		if result.code ~= 0 then
			if not opts.silent then
				util.notify(
					(result.stderr or result.stdout or "pengu fmt falló"):gsub("%s+$", ""),
					vim.log.levels.ERROR
				)
			end
			return
		end
		if vim.api.nvim_buf_is_valid(bufnr) and not vim.bo[bufnr].modified then
			reload(bufnr)
		end
	end)
	return true
end

---Formatea un buffer.
---@param bufnr integer|nil
---@param opts { async?: boolean, timeout?: integer, silent?: boolean }|nil
---@return boolean
function M.format_buffer(bufnr, opts)
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	opts = opts or {}
	local async = opts.async ~= false

	if formatting_client(bufnr) then
		local ok = pcall(vim.lsp.buf.format, {
			bufnr = bufnr,
			async = async,
			timeout_ms = opts.timeout or 3000,
			filter = function(client)
				return client.name == "pengu"
			end,
		})
		if ok then
			return true
		end
	end

	if async then
		return M.format_external_async(bufnr, opts)
	end
	return M.format_external_sync(bufnr, opts)
end

---Comprueba el formato de un archivo o directorio (`pengu fmt --check`).
---@param target string|nil
---@param opts { open?: boolean, notify?: boolean }|nil
function M.check(target, opts)
	opts = opts or {}
	if not bin.ensure() then
		return
	end
	local args = { bin.path(), "fmt", "--check" }
	if target and target ~= "" then
		table.insert(args, target)
	end
	util.system(args, { cwd = require("pengu.project").root() }, function(result)
		local output = (result.stdout or "") .. (result.stderr or "")
		if result.code == 0 then
			if opts.notify ~= false then
				util.notify(output:gsub("%s+$", ""), vim.log.levels.INFO)
			end
			return
		end
		if opts.notify ~= false then
			util.notify(output:gsub("%s+$", ""), vim.log.levels.WARN)
		end
	end)
end

return M
