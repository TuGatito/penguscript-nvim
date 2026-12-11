-- Localización, ejecución y detección de capacidades del binario `pengu`.

local config = require("pengu.config")
local util = require("pengu.util")

local M = {}

local version_cache
local help_cache

---Ruta configurada del binario.
---@return string
function M.path()
	return config.bin()
end

---@return boolean
function M.available()
	return vim.fn.executable(M.path()) == 1
end

---Ruta absoluta si el binario está en PATH.
---@return string|nil
function M.resolved()
	if not M.available() then
		return nil
	end
	local path = vim.fn.exepath(M.path())
	if path == "" then
		return M.path()
	end
	return path
end

---Ejecuta el binario de forma síncrona (solo para health/versión).
---@param args string[]
---@return { code: number, out: string }
function M.sync(args)
	local cmd = { M.path() }
	vim.list_extend(cmd, args or {})
	local out = vim.fn.system(cmd)
	return { code = vim.v.shell_error, out = out or "" }
end

---Versión del binario.  Acepta tanto `pengu 0.1.0` como la línea completa
---`pengu 0.1.0 (PenguScript 0.2.0)`.
---@return string|nil
function M.version()
	if version_cache ~= nil then
		return version_cache or nil
	end
	if not M.available() then
		version_cache = false
		return nil
	end
	local result = M.sync({ "--version" })
	if result.code ~= 0 then
		version_cache = false
		return nil
	end
	local line = vim.trim(result.out)
	if line == "" then
		version_cache = false
		return nil
	end
	version_cache = line
	return line
end

---Subcomandos que anuncia el binario instalado.  El binario puede ser más
---antiguo que el repositorio del lenguaje; el plugin no debe asumir comandos
---como `test` o `audit` sin comprobarlos.
---@return table<string, boolean>
function M.capabilities()
	if help_cache then
		return help_cache
	end
	local caps = {}
	if not M.available() then
		help_cache = caps
		return caps
	end
	local result = M.sync({ "--help" })
	if result.code ~= 0 then
		help_cache = caps
		return caps
	end
	for line in result.out:gmatch("[^\n]+") do
		local name = line:match("^%s%s([%w][%w_-]*)%s%s")
		if name then
			caps[name] = true
		end
	end
	help_cache = caps
	return caps
end

---@param command string
---@return boolean
function M.supports(command)
	return M.capabilities()[command] == true
end

---Invalida las cachés (útil después de reinstalar el compilador).
function M.reset()
	version_cache = nil
	help_cache = nil
end

---Avisa si el binario no está disponible.
---@return boolean
function M.ensure()
	if M.available() then
		return true
	end
	util.notify(
		("No se encontró «%s». Instala PenguScript o configura `vim.g.pengu_bin_path`."):format(M.path()),
		vim.log.levels.ERROR
	)
	return false
end

return M
