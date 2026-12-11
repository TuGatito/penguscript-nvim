-- Snippets VSCode de PenguScript y su registro en blink.cmp / LuaSnip.
--
-- El archivo `snippets/pengu.json` es la fuente canónica (mismo formato que la
-- extensión de VS Code y que friendly-snippets).

local M = {}

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h:h")
local file = root .. "/snippets/pengu.json"
local cache

---@return string
function M.path()
	return file
end

---Carga y valida el JSON de snippets.
---@return table
function M.load()
	if cache then
		return cache
	end
	local ok, decoded = pcall(function()
		local text = table.concat(vim.fn.readfile(file), "\n")
		return vim.json.decode(text)
	end)
	if not ok or type(decoded) ~= "table" then
		cache = {}
		return cache
	end
	cache = decoded
	return cache
end

---@return integer
function M.count()
	local total = 0
	for _ in pairs(M.load()) do
		total = total + 1
	end
	return total
end

local function setup_blink()
	local ok, blink_config = pcall(require, "blink.cmp.config")
	if not ok or type(blink_config) ~= "table" then
		return false
	end
	local providers = blink_config.sources and blink_config.sources.providers
	local provider = providers and providers.snippets
	if not provider then
		return false
	end

	provider.opts = provider.opts or {}
	local paths = provider.opts.search_paths or {}
	local normalized = vim.fs.normalize(root)
	if not vim.tbl_contains(paths, normalized) then
		table.insert(paths, normalized)
	end
	provider.opts.search_paths = paths

	-- Si blink ya había construido su registro, al menos invalidamos la caché
	-- de items; el registro se relee al reiniciar Neovim.
	pcall(function()
		require("blink.cmp").reload("snippets")
	end)
	return true
end

local function setup_luasnip()
	local ok, from_vscode = pcall(require, "luasnip.loaders.from_vscode")
	if not ok then
		return false
	end
	pcall(from_vscode.load, { paths = { root } })
	return true
end

---Registra los snippets en los motores disponibles.
function M.setup()
	if M._setup then
		return
	end
	M._setup = true
	local blink = setup_blink()
	local luasnip = setup_luasnip()
	vim.g.pengu_snippets_loaded = blink or luasnip
	vim.g.pengu_snippets_path = root
end

return M
