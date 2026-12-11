-- `pengu build` asíncrono con diagnósticos en la lista rápida.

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

---Construye el argv de `pengu build`.
---@param file string|nil
---@param opts { args?: string[], target?: string }|nil
---@return string[]
function M.command(file, opts)
	opts = opts or {}
	local args = { bin.path(), "build" }
	if file and file ~= "" then
		table.insert(args, file)
	end
	if not has_flag(opts.args, "--target") then
		table.insert(args, "--target")
		table.insert(args, opts.target or config.target("build"))
	end
	if config.get().build.release and not has_flag(opts.args, "--release") then
		table.insert(args, "--release")
	end
	vim.list_extend(args, opts.args or {})
	return args
end

local function finish(out, cwd, label)
	local output = (out.stdout or "") .. (out.stderr or "")
	local items = quickfix.parse_text(output, cwd)
	if out.code == 0 then
		local first = output:match("[^\n]+")
		util.notify(first or (label .. " completado"), vim.log.levels.INFO)
		if #items > 0 then
			quickfix.load(items, { open = false })
		end
		return
	end

	if #items > 0 then
		quickfix.load(items, { open = true, title = label })
	else
		util.notify(output ~= "" and output or (label .. " falló"), vim.log.levels.ERROR)
	end
end

---Compila un archivo.
---@param file string
---@param opts { args?: string[], target?: string, bufnr?: integer }|nil
function M.build_file(file, opts)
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
	if bufnr and vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].modified then
		util.ensure_saved(bufnr, function(ok)
			if ok then
				M.build_file(path, opts)
			end
		end)
		return
	end

	local cwd = project.root_for_path(path)
	local cmd = M.command(path, opts)
	util.system(cmd, { cwd = cwd }, function(out)
		finish(out, cwd, "pengu build")
	end)
end

---Compila la entrada del proyecto (sin archivo posicional).
---@param args string[]
function M.build_project(args)
	if not bin.ensure() then
		return
	end
	local cwd = project.root()
	local cmd = M.command(nil, { args = args })
	util.system(cmd, { cwd = cwd }, function(out)
		finish(out, cwd, "pengu build")
	end)
end

return M
