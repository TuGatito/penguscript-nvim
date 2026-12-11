-- Configuración de pengu.nvim.
--
-- Todos los valores son intencionadamente conservadores: el plugin no activa
-- formato al guardar ni keymaps globales.  LazyVim puede sobrescribir cualquier
-- opción pasando una tabla a `require("pengu").setup({...})`.

local M = {}

M.defaults = {
	-- Binario de PenguScript.  Se resuelve, por orden:
	--   1. opts.bin
	--   2. vim.g.pengu_bin_path
	--   3. $PENGU_BIN_PATH
	--   4. "pengu" (PATH)
	bin = nil,

	filetypes = { "pengu" },

	-- El manifiesto es la fuente de verdad.  Los otros dos marcadores permiten
	-- trabajar con proyectos incompletos y con repositorios Git sin manifiesto.
	root_markers = { "pengu.toml", "pengu.lock", ".git" },

	lsp = {
		enabled = true,
		-- Opciones que entiende el servidor LSP actual.
		inlay_hints = true,
		inlay_sizes = false,
		hover_sizes = true,
		semantic_tokens = true,
		code_lens = true,
		folding = true,
		document_links = true,
		-- Se envían tal cual en `initializationOptions`; el servidor ignora las
		-- claves que no conoce, pero así el usuario puede experimentar sin tocar
		-- el plugin.
		settings = {},
	},

	build = {
		target = "cpp",
		release = false,
		args = {},
	},

	run = {
		target = "cpp",
		release = false,
		args = {},
	},

	check = {
		on_save = false,
		args = {},
	},

	format = {
		on_save = false,
		timeout = 3000,
		-- Si conform.nvim está instalado, registra el formatter `pengu`.
		-- No modifica `formatters_by_ft` salvo que esta opción sea true.
		conform = false,
	},

	snippets = true,

	-- "auto" usa Tree-sitter si el parser `pengu` está instalado; si no,
	-- permanece la sintaxis Vim.  false desactiva por completo la integración.
	treesitter = "auto",

	keymaps = false,
	notify = true,
	terminal = "auto",
}

M.options = vim.deepcopy(M.defaults)
M._configured = false

local function merge(base, overrides)
	if type(overrides) ~= "table" then
		return base
	end
	return vim.tbl_deep_extend("force", base, overrides)
end

---Configura el plugin.
---@param opts table|nil
---@return table
function M.setup(opts)
	M.options = merge(vim.deepcopy(M.defaults), opts or {})
	M._configured = true
	return M.options
end

---Devuelve las opciones actuales, inicializando los valores por defecto si
---`setup()` todavía no se ha llamado (por ejemplo, con `:PenguInfo` antes de
---que lazy.nvim cargue el spec).
---@return table
function M.get()
	if not M._configured then
		M.options = vim.deepcopy(M.defaults)
		M._configured = true
	end
	return M.options
end

---Resuelve el binario de PenguScript.
---@return string
function M.bin()
	local opts = M.get()
	if type(opts.bin) == "string" and opts.bin ~= "" then
		return opts.bin
	end
	if type(vim.g.pengu_bin_path) == "string" and vim.g.pengu_bin_path ~= "" then
		return vim.g.pengu_bin_path
	end
	local env = vim.env.PENGU_BIN_PATH
	if type(env) == "string" and env ~= "" then
		return env
	end
	return "pengu"
end

---Target de compilación validado.
---@param kind "build"|"run"
---@return string
function M.target(kind)
	local opts = M.get()
	local value = opts[kind] and opts[kind].target or "cpp"
	if value ~= "cpp" and value ~= "js" then
		return "cpp"
	end
	return value
end

---Argumentos comunes de build/run.
---@param kind "build"|"run"
---@return string[]
function M.target_args(kind)
	local opts = M.get()
	local section = opts[kind] or {}
	local args = { "--target", M.target(kind) }
	if section.release then
		table.insert(args, "--release")
	end
	if type(section.args) == "table" then
		vim.list_extend(args, section.args)
	end
	return args
end

return M
