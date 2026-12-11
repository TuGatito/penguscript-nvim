-- `pengu check --json` y publicación de diagnósticos.

local config = require("pengu.config")
local bin = require("pengu.bin")
local project = require("pengu.project")
local quickfix = require("pengu.quickfix")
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

---Construye el argv de `pengu check`.
---@param file string|nil
---@param args string[]
---@return string[]
function M.command(file, args)
	local cmd = { bin.path(), "check", "--json" }
	vim.list_extend(cmd, args or {})
	if file and file ~= "" then
		table.insert(cmd, file)
	end
	return cmd
end

---Convierte la salida de `pengu check --json` en items de quickfix.
---@param output string
---@param file string|nil
---@return table[]
function M.items(output, file)
	local ok, payload = pcall(vim.json.decode, output)
	if ok and type(payload) == "table" then
		return quickfix.from_json(payload, file)
	end
	return quickfix.parse_text(output, file and vim.fs.dirname(file) or nil)
end

---Ejecuta check sobre un archivo.
---@param file string
---@param opts { bufnr?: integer, open?: boolean, notify?: boolean, quiet?: boolean, args?: string[], target?: string }|nil
function M.check_file(file, opts)
	opts = opts or {}
	if not bin.ensure() then
		return
	end
	local path = vim.fn.fnamemodify(file, ":p")
	if vim.fn.filereadable(path) == 0 then
		util.notify("No existe el archivo «" .. file .. "»", vim.log.levels.ERROR)
		return
	end

	if opts.bufnr and vim.api.nvim_buf_is_valid(opts.bufnr) and vim.bo[opts.bufnr].modified then
		util.ensure_saved(opts.bufnr, function(ok)
			if ok then
				M.check_file(path, opts)
			end
		end)
		return
	end

	local args = vim.deepcopy(opts.args or {})
	if opts.target and not has_flag(args, "--target") then
		table.insert(args, "--target")
		table.insert(args, opts.target)
	end
	local cmd = M.command(path, args)
	local cwd = project.root_for_path(path)
	util.system(cmd, { cwd = cwd, timeout = 15000 }, function(out)
		local output = (out.stdout or "") .. (out.stderr or "")
		local items = M.items(output, path)
		quickfix.load(items, { open = opts.open ~= false, title = "pengu check" })
		if opts.notify ~= false and not opts.quiet then
			if #items == 0 then
				util.notify("Sin diagnósticos.", vim.log.levels.INFO)
			else
				util.notify(("%d diagnóstico(s)."):format(#items), vim.log.levels.WARN)
			end
		end
	end)
end

---Check del proyecto completo (la entrada de `pengu.toml`).
---@param opts { open?: boolean, args?: string[], target?: string }|nil
function M.check_project(opts)
	opts = opts or {}
	if not bin.ensure() then
		return
	end
	local args = vim.deepcopy(opts.args or {})
	if opts.target and not has_flag(args, "--target") then
		table.insert(args, "--target")
		table.insert(args, opts.target)
	end
	local cwd = project.root()
	local cmd = M.command(nil, args)
	util.system(cmd, { cwd = cwd, timeout = 15000 }, function(out)
		local output = (out.stdout or "") .. (out.stderr or "")
		local items = M.items(output, nil)
		quickfix.load(items, { open = opts.open ~= false, title = "pengu check" })
	end)
end

return M
