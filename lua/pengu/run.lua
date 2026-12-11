-- Construcción de comandos y ejecución de `pengu run` en una terminal.

local config = require("pengu.config")
local bin = require("pengu.bin")
local project = require("pengu.project")
local util = require("pengu.util")

local M = {}

local function has_flag(args, flag)
	for _, value in ipairs(args or {}) do
		if value == flag or value:match("^" .. vim.pesc(flag) .. "=") then
			return true
		end
	end
	return false
end

---Construye el argv de `pengu run` sin ejecutarlo (útil para tests).
---@param file string|nil
---@param opts { target?: string, args?: string[], passthrough?: string[] }|nil
---@return string[]
function M.command(file, opts)
	opts = opts or {}
	local args = { bin.path(), "run" }
	if file and file ~= "" then
		table.insert(args, file)
	end
	if not has_flag(opts.args, "--target") then
		table.insert(args, "--target")
		table.insert(args, opts.target or config.target("run"))
	end
	if config.get().run.release and not has_flag(opts.args, "--release") then
		table.insert(args, "--release")
	end
	vim.list_extend(args, opts.args or {})
	if opts.passthrough and #opts.passthrough > 0 then
		table.insert(args, "--")
		vim.list_extend(args, opts.passthrough)
	end
	return args
end

---Abre una terminal con el comando.  snacks.nvim se usa si está disponible.
---@param cmd string[]
---@param cwd string|nil
---@return boolean
function M.open_terminal(cmd, cwd)
	if #cmd == 0 then
		return false
	end
	if config.get().terminal ~= "native" then
		local ok, snacks = pcall(require, "snacks")
		if ok and snacks.terminal and type(snacks.terminal.open) == "function" then
			local opened = pcall(snacks.terminal.open, cmd, { cwd = cwd })
			if opened then
				return true
			end
		end
	end
	return util.termopen(cmd, {
		cwd = cwd,
		on_exit = function(code)
			if code ~= 0 then
				util.notify("PenguScript terminó con código " .. code, vim.log.levels.WARN)
			end
		end,
	}) ~= nil
end

---Ejecuta un archivo.  `opts.args` son opciones de `pengu run`;
---`opts.passthrough` son argumentos del programa (después de `--`).
---@param file string
---@param opts { args?: string[], passthrough?: string[], target?: string, bufnr?: integer }|nil
function M.run_file(file, opts)
	opts = opts or {}
	if not bin.ensure() then
		return
	end
	local path = vim.fn.fnamemodify(file, ":p")
	if vim.fn.filereadable(path) == 0 then
		util.notify("No existe el archivo «" .. file .. "»", vim.log.levels.ERROR)
		return
	end

	local bufnr = opts.bufnr
	if bufnr == nil then
		local candidate = vim.fn.bufnr(path)
		if candidate > 0 then
			bufnr = candidate
		end
	end
	if bufnr and vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].modified then
		util.ensure_saved(bufnr, function(ok)
			if ok then
				M.run_file(path, opts)
			end
		end)
		return
	end

	local cmd = M.command(path, opts)
	local cwd = project.root_for_path(path)
	M.open_terminal(cmd, cwd)
end

---Ejecuta el buffer actual.
---@param bufnr integer
---@param args string[]
---@param passthrough string[]
function M.run_buffer(bufnr, args, passthrough)
	local path = util.buffer_path(bufnr)
	if not path then
		util.notify("El buffer no tiene nombre; guárdalo antes de ejecutar.", vim.log.levels.WARN)
		return
	end
	M.run_file(path, { args = args, passthrough = passthrough, bufnr = bufnr })
end

---Ejecuta la entrada del proyecto (sin archivo posicional).
---@param args string[]
---@param passthrough string[]
function M.run_project(args, passthrough)
	if not bin.ensure() then
		return
	end
	local cmd = M.command(nil, { args = args, passthrough = passthrough })
	M.open_terminal(cmd, project.root())
end

return M
