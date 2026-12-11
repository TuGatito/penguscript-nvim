-- Registro del servidor LSP `pengu lsp` en Neovim 0.10+.
--
-- Neovim 0.11 introdujo `vim.lsp.config`/`vim.lsp.enable`; en 0.10 se arranca
-- con `vim.lsp.start` desde un autocmd FileType.  Nunca se arrancan dos
-- clientes para el mismo buffer.

local config = require("pengu.config")
local bin = require("pengu.bin")
local project = require("pengu.project")
local util = require("pengu.util")
local on_attach = require("pengu.lsp.on_attach")

local M = {}

local manual_group = "pengu.lsp.manual"

local function root_for(bufnr)
	local path = util.buffer_path(bufnr)
	local root = project.find_root(bufnr)
	if root then
		return root
	end
	if path and path ~= "" then
		return vim.fs.dirname(path)
	end
	return vim.fn.getcwd()
end

local function init_options(opts)
	return {
		inlayHints = {
			sizes = opts.lsp.inlay_sizes == true,
		},
		hover = {
			sizes = opts.lsp.hover_sizes ~= false,
		},
	}
end

---Configuración base del cliente.  No incluye `root_dir` para poder pasarla
---tanto a `vim.lsp.config` (0.11+) como a `vim.lsp.start` (0.10).
---@return table
function M.make_config()
	local opts = config.get()
	return {
		name = "pengu",
		cmd = { bin.path(), "lsp" },
		filetypes = opts.filetypes,
		capabilities = vim.lsp.protocol.make_client_capabilities(),
		init_options = init_options(opts),
		settings = opts.lsp.settings or {},
		single_file_support = true,
		flags = {
			debounce_text_changes = 120,
		},
		on_attach = on_attach.attach,
	}
end

local function setup_native()
	if type(vim.lsp.config) ~= "function" or type(vim.lsp.enable) ~= "function" then
		return false
	end
	local cfg = M.make_config()
	cfg.root_dir = function(bufnr, on_dir)
		on_dir(root_for(bufnr))
	end
	vim.lsp.config("pengu", cfg)
	vim.lsp.enable("pengu")
	return true
end

local function setup_legacy()
	local group = vim.api.nvim_create_augroup(manual_group, { clear = true })
	local filetypes = config.get().filetypes or { "pengu" }
	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = filetypes,
		callback = function(args)
			if #vim.lsp.get_clients({ bufnr = args.buf, name = "pengu" }) > 0 then
				return
			end
			local cfg = M.make_config()
			cfg.root_dir = root_for(args.buf)
			vim.lsp.start(cfg, { bufnr = args.buf })
		end,
		desc = "pengu.nvim: iniciar LSP",
	})
	return true
end

---Activa o actualiza el cliente LSP.
function M.setup()
	local opts = config.get()
	if not opts.lsp.enabled then
		return
	end

	if not bin.available() then
		util.notify(
			("No se encontró el binario «%s»; el LSP no arrancará."):format(bin.path()),
			vim.log.levels.WARN
		)
	end

	-- El comando del code lens lo invoca el servidor, no Neovim.
	vim.lsp.commands["pengu.runFile"] = function(command)
		local file = command and command.arguments and command.arguments[1]
		if type(file) ~= "string" or file == "" then
			return
		end
		local ok, runner = pcall(require, "pengu.run")
		if ok then
			runner.run_file(file, {})
		else
			util.notify("El módulo de ejecución no está disponible", vim.log.levels.ERROR)
		end
	end

	local native = setup_native()
	if not native then
		setup_legacy()
	end

	-- Si lazy.nvim carga el plugin desde `ft = "pengu"`, el autocmd de
	-- `vim.lsp.enable` puede registrarse después del FileType actual. Arranca
	-- explícitamente el buffer visible una sola vez.
	local bufnr = vim.api.nvim_get_current_buf()
	if vim.bo[bufnr].filetype == "pengu" and #vim.lsp.get_clients({ bufnr = bufnr, name = "pengu" }) == 0 then
		local cfg = M.make_config()
		cfg.root_dir = root_for(bufnr)
		vim.lsp.start(cfg, { bufnr = bufnr })
	end
end

---Reinicia los clientes LSP de PenguScript.
function M.restart()
	for _, client in ipairs(vim.lsp.get_clients({ name = "pengu" })) do
		pcall(function()
			client:stop()
		end)
	end

	if type(vim.lsp.enable) == "function" then
		pcall(vim.lsp.enable, "pengu", false)
	end

	vim.defer_fn(function()
		if type(vim.lsp.config) == "function" then
			local cfg = M.make_config()
			cfg.root_dir = function(bufnr, on_dir)
				on_dir(root_for(bufnr))
			end
			vim.lsp.config("pengu", cfg)
		end
		if type(vim.lsp.enable) == "function" then
			pcall(vim.lsp.enable, "pengu")
		end
		-- `vim.lsp.enable` solo arranca en el próximo FileType/BufReadPost; para el
		-- buffer actual se arranca explícitamente.
		local bufnr = vim.api.nvim_get_current_buf()
		if vim.bo[bufnr].filetype == "pengu" and #vim.lsp.get_clients({ bufnr = bufnr, name = "pengu" }) == 0 then
			local cfg = M.make_config()
			cfg.root_dir = root_for(bufnr)
			vim.lsp.start(cfg, { bufnr = bufnr })
		end
	end, 100)

	util.notify("Reiniciando el LSP de PenguScript", vim.log.levels.INFO)
end

---Muestra información de los clientes activos.
function M.info()
	local clients = vim.lsp.get_clients({ name = "pengu" })
	if #clients == 0 then
		util.notify("No hay ningún cliente LSP de PenguScript activo", vim.log.levels.WARN)
		return
	end
	local lines = { "Clientes LSP de PenguScript:" }
	for _, client in ipairs(clients) do
		table.insert(lines, ("  id=%d root=%s"):format(client.id, client.config.root_dir or "?"))
	end
	util.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "pengu.nvim" })
end

return M
