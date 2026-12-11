-- Comandos de usuario de pengu.nvim.

local bin = require("pengu.bin")
local config = require("pengu.config")
local project = require("pengu.project")
local util = require("pengu.util")

local M = {}

M._setup = false

local function scratch(title, text, filetype)
	if text == nil or text == "" then
		text = "(sin salida)"
	end
	local buf = vim.api.nvim_create_buf(false, true)
	vim.cmd("botright split")
	vim.api.nvim_win_set_buf(0, buf)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text:gsub("\n$", ""), "\n"))
	vim.bo[buf].buftype = "nofile"
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	vim.bo[buf].modifiable = false
	vim.bo[buf].filetype = filetype or "pengu-output"
	pcall(vim.api.nvim_buf_set_name, buf, title)
end

local function exec(args, opts)
	opts = opts or {}
	if not bin.ensure() then
		return
	end
	local cmd = { bin.path() }
	vim.list_extend(cmd, args)
	local cwd = opts.cwd or project.root()
	util.system(cmd, { cwd = cwd, timeout = opts.timeout }, function(result)
		local output = ((result.stdout or "") .. (result.stderr or "")):gsub("%s+$", "")
		if opts.show then
			scratch(opts.title or ("pengu " .. (args[1] or "")), output, opts.filetype)
		elseif result.code == 0 and opts.quiet ~= true then
			local first = output:match("[^\n]+")
			if first and first ~= "" then
				util.notify(first, vim.log.levels.INFO)
			end
		end
		if result.code ~= 0 and not opts.show then
			util.notify(output ~= "" and output or ("pengu " .. (args[1] or "") .. " falló"), vim.log.levels.ERROR)
		end
	end)
end

local function command(name, fn, opts)
	opts = opts or {}
	vim.api.nvim_create_user_command(name, fn, {
		nargs = opts.nargs or "*",
		desc = opts.desc or ("pengu.nvim: " .. name),
		complete = opts.complete,
		force = true,
	})
end

local function split(args)
	return util.split_args(args)
end

local function lsp_request(method, params, on_result)
	local bufnr = vim.api.nvim_get_current_buf()
	local sent = vim.lsp.buf_request(bufnr, method, params, function(err, result)
		if err then
			util.notify(("LSP %s: %s"):format(method, err.message or err), vim.log.levels.WARN)
			return
		end
		on_result(result)
	end)
	if not sent then
		util.notify("No hay un cliente LSP de PenguScript activo", vim.log.levels.WARN)
	end
end

function M.setup()
	if M._setup then
		return
	end
	M._setup = true

	command("PenguRun", function(opts)
		local args, passthrough = util.split_passthrough(opts.args)
		require("pengu.run").run_buffer(vim.api.nvim_get_current_buf(), args, passthrough)
	end, { desc = "PenguScript: ejecutar el buffer actual" })

	command("PenguRunProject", function(opts)
		local args, passthrough = util.split_passthrough(opts.args)
		require("pengu.run").run_project(args, passthrough)
	end, { desc = "PenguScript: ejecutar la entrada del proyecto" })

	command("PenguBuild", function(opts)
		local args = split(opts.args)
		local path = util.buffer_path(0)
		if not path then
			util.notify("El buffer no tiene nombre; guárdalo antes de compilar.", vim.log.levels.WARN)
			return
		end
		require("pengu.build").build_file(path, { args = args, bufnr = 0 })
	end, { desc = "PenguScript: compilar el buffer actual" })

	command("PenguBuildProject", function(opts)
		require("pengu.build").build_project(split(opts.args))
	end, { desc = "PenguScript: compilar la entrada del proyecto" })

	command("PenguCheck", function(opts)
		local path = util.buffer_path(0)
		if not path then
			util.notify("El buffer no tiene nombre; guárdalo antes de comprobar.", vim.log.levels.WARN)
			return
		end
		require("pengu.check").check_file(path, { args = split(opts.args), bufnr = 0 })
	end, { desc = "PenguScript: comprobar el buffer actual" })

	command("PenguCheckProject", function(opts)
		require("pengu.check").check_project({ args = split(opts.args) })
	end, { desc = "PenguScript: comprobar el proyecto" })

	command("PenguTest", function(opts)
		if not bin.ensure() then
			return
		end
		local cmd = { bin.path(), "test" }
		vim.list_extend(cmd, split(opts.args))
		require("pengu.run").open_terminal(cmd, project.root())
	end, { desc = "PenguScript: ejecutar tests *.test.pengu" })

	command("PenguFmt", function()
		require("pengu.format").format_buffer(0)
	end, { desc = "PenguScript: formatear el buffer actual" })

	command("PenguFmtCheck", function(opts)
		local args = split(opts.args)
		require("pengu.format").check(args[1], {})
	end, { desc = "PenguScript: comprobar formato" })

	command("PenguDoctor", function(opts)
		exec({ "doctor", unpack(split(opts.args)) }, { show = true, title = "pengu doctor" })
	end, { desc = "PenguScript: diagnosticar el toolchain" })

	command("PenguSize", function(opts)
		exec({ "size", unpack(split(opts.args)) }, { show = true, title = "pengu size", timeout = 30000 })
	end, { desc = "PenguScript: medir tamaños de tipos" })

	command("PenguDoc", function(opts)
		exec({ "doc", unpack(split(opts.args)) }, { show = true, title = "pengu doc", filetype = "markdown" })
	end, { desc = "PenguScript: generar documentación Markdown" })

	command("PenguBindgen", function(opts)
		local args = split(opts.args)
		if #args == 0 then
			util.notify("Uso: :PenguBindgen <cabecera.h> [opciones]", vim.log.levels.WARN)
			return
		end
		exec({ "bindgen", unpack(args) }, { show = true, title = "pengu bindgen" })
	end, { desc = "PenguScript: generar .d.pengu desde una cabecera", complete = "file" })

	command("PenguNew", function(opts)
		local args = split(opts.args)
		if #args == 0 then
			util.notify("Uso: :PenguNew <nombre> [--template <tipo>]", vim.log.levels.WARN)
			return
		end
		exec({ "new", unpack(args) }, { cwd = vim.fn.getcwd() })
	end, { desc = "PenguScript: crear un proyecto nuevo" })

	command("PenguInit", function(opts)
		local args = split(opts.args)
		if #args == 0 then
			args = { "." }
		end
		exec({ "init", unpack(args) }, { cwd = vim.fn.getcwd() })
	end, { desc = "PenguScript: inicializar un proyecto en el directorio actual" })

	command("PenguAdd", function(opts)
		local args = split(opts.args)
		if #args == 0 then
			util.notify("Uso: :PenguAdd <usuario/repo#ref>", vim.log.levels.WARN)
			return
		end
		exec({ "add", unpack(args) }, { timeout = 60000 })
	end, { desc = "PenguScript: añadir una dependencia" })

	command("PenguRemove", function(opts)
		local args = split(opts.args)
		if #args == 0 then
			util.notify("Uso: :PenguRemove <alias>", vim.log.levels.WARN)
			return
		end
		exec({ "remove", unpack(args) })
	end, { desc = "PenguScript: eliminar una dependencia" })

	command("PenguInstall", function(opts)
		exec({ "install", unpack(split(opts.args)) }, { timeout = 120000 })
	end, { desc = "PenguScript: instalar dependencias" })

	command("PenguUpdate", function(opts)
		exec({ "update", unpack(split(opts.args)) }, { timeout = 120000 })
	end, { desc = "PenguScript: actualizar dependencias" })

	command("PenguAudit", function()
		exec({ "audit" }, { timeout = 60000 })
	end, { desc = "PenguScript: auditar el lock y los checkouts" })

	command("PenguClean", function()
		exec({ "clean" })
	end, { desc = "PenguScript: borrar la caché de compilación" })

	command("PenguLspRestart", function()
		require("pengu.lsp").restart()
	end, { desc = "PenguScript: reiniciar el LSP" })

	command("PenguLspInfo", function()
		require("pengu.lsp").info()
	end, { desc = "PenguScript: información del LSP" })

	command("PenguGotoModule", function()
		require("pengu.lsp.document_links").goto_module(0)
	end, { desc = "PenguScript: abrir el módulo de un invoke" })

	command("PenguLinks", function()
		require("pengu.lsp.document_links").list(0)
	end, { desc = "PenguScript: listar enlaces de módulos" })

	command("PenguInlayToggle", function()
		require("pengu.lsp.inlay_hints").toggle(0)
	end, { desc = "PenguScript: alternar inlay hints" })

	command("PenguSizeAt", function()
		local params = vim.lsp.util.make_position_params(0, "utf-16")
		lsp_request("pengu/sizeAt", params, function(result)
			if type(result) ~= "table" then
				util.notify("No hay tamaño medido para el símbolo bajo el cursor.", vim.log.levels.INFO)
				return
			end
			util.notify(
				("%s: %s · %d B · align %d"):format(
					result.name or "?",
					result.type or "?",
					result.size or 0,
					result.align or 0
				),
				vim.log.levels.INFO
			)
		end)
	end, { desc = "PenguScript: tamaño del símbolo bajo el cursor" })

	command("PenguRefreshSizes", function()
		lsp_request("pengu/refreshSizes", {}, function(result)
			local text = type(result) == "table"
					and ("disponible=%s stale=%s %sms"):format(
						tostring(result.available),
						tostring(result.stale),
						tostring(result.sizes_ms or 0)
					)
				or "sin resultado"
			util.notify(text, vim.log.levels.INFO)
		end)
	end, { desc = "PenguScript: refrescar la tabla de tamaños" })

	command("PenguPerf", function()
		lsp_request("pengu/perf", {}, function(result)
			local text = vim.inspect(result)
			scratch("pengu perf", text, "lua")
		end)
	end, { desc = "PenguScript: tiempos internos del LSP" })

	command("PenguVersion", function()
		local version = bin.version()
		util.notify(version or "pengu no disponible", vim.log.levels.INFO)
	end, { desc = "PenguScript: mostrar la versión del binario" })

	command("PenguInfo", function()
		require("pengu").info()
	end, { desc = "PenguScript: resumen del plugin" })
end

return M
