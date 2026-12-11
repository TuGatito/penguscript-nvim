-- Resolución de la raíz del proyecto y rutas de módulos PenguScript.

local config = require("pengu.config")
local util = require("pengu.util")

local M = {}

---Raíz del proyecto para un buffer, o nil si no hay marcador.
---@param bufnr integer|nil
---@return string|nil
function M.find_root(bufnr)
	local path = util.buffer_path(bufnr)
	local start
	if path then
		start = vim.fs.dirname(path)
	else
		start = vim.fn.getcwd()
	end
	local markers = config.get().root_markers or { "pengu.toml" }
	local root = vim.fs.root(start, markers)
	if root then
		return vim.fn.fnamemodify(root, ":p"):gsub("/$", "")
	end
	return nil
end

---Raíz del proyecto para una ruta arbitraria.
---@param path string
---@return string
function M.root_for_path(path)
	local start = vim.fs.dirname(vim.fn.fnamemodify(path, ":p"))
	local markers = config.get().root_markers or { "pengu.toml" }
	local root = vim.fs.root(start, markers)
	if root then
		return vim.fn.fnamemodify(root, ":p"):gsub("/$", "")
	end
	return vim.fn.fnamemodify(vim.fn.getcwd(), ":p"):gsub("/$", "")
end

---Raíz del proyecto o el directorio actual como último recurso.
---@param bufnr integer|nil
---@return string
function M.root(bufnr)
	return M.find_root(bufnr) or vim.fn.fnamemodify(vim.fn.getcwd(), ":p"):gsub("/$", "")
end

---@param bufnr integer|nil
---@return boolean
function M.is_project(bufnr)
	return M.find_root(bufnr) ~= nil
end

---Ruta relativa a la raíz para mostrar en mensajes.
---@param path string
---@param root string|nil
---@return string
function M.relative(path, root)
	root = root or M.root()
	local absolute = vim.fn.fnamemodify(path, ":p")
	local prefix = vim.fn.fnamemodify(root, ":p"):gsub("/$", "") .. "/"
	if absolute:sub(1, #prefix) == prefix then
		return absolute:sub(#prefix + 1)
	end
	return absolute
end

---Comprueba si un archivo pertenece a un módulo de bindings.
---@param path string
---@return boolean
function M.is_binding(path)
	return path:sub(-7) == ".d.pengu"
end

return M
