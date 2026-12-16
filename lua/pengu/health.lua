-- `:checkhealth pengu`

local M = {}

local function plugin_root()
	local source = debug.getinfo(1, "S").source:sub(2)
	return vim.fn.fnamemodify(source, ":p:h:h:h")
end

local function has_any(commands)
	for _, command in ipairs(commands) do
		if vim.fn.executable(command) == 1 then
			return command
		end
	end
	return nil
end

function M.check()
	local health = vim.health
	health.start("pengu.nvim")

	if vim.fn.has("nvim-0.10") == 1 then
		health.ok("Neovim " .. tostring(vim.version()))
	else
		health.error("Se requiere Neovim 0.10 o superior")
	end

	local ok, bin = pcall(require, "pengu.bin")
	if not ok then
		health.error("No se pudo cargar lua/pengu/bin.lua")
		return
	end

	local path = bin.path()
	if not bin.available() then
		health.error(("No se encontró el binario «%s»."):format(path), {
			"Instala PenguScript con ./scripts/install.sh desde el repositorio del lenguaje.",
			"O configura vim.g.pengu_bin_path / $PENGU_BIN_PATH.",
		})
		return
	end
	health.ok("Binario: " .. tostring(bin.resolved() or path))

	local expected_language = "0.4.0"
	local version = bin.version()
	if version then
		health.ok("Versión: " .. version)
		if not version:find("PenguScript", 1, true) then
			health.warn("El binario no anuncia la versión del lenguaje; probablemente es antiguo.", {
				"Reinstálalo con ./scripts/install.sh en el repositorio de PenguScript.",
			})
		elseif not version:find(expected_language, 1, true) then
			health.warn(("Se esperaba PenguScript %s; el binario anuncia otra versión."):format(expected_language), {
				"Reinstálalo con ./scripts/install.sh para usar el parser y LSP actuales.",
			})
		end
	else
		health.warn("No se pudo leer `pengu --version`.")
	end

	local caps = bin.capabilities()
	local required = { "build", "run", "check", "fmt", "lsp", "doctor", "doc", "audit" }
	local missing = {}
	for _, command in ipairs(required) do
		if not caps[command] then
			table.insert(missing, command)
		end
	end
	if #missing == 0 then
		health.ok("Subcomandos básicos disponibles.")
	else
		health.warn("El binario no anuncia: " .. table.concat(missing, ", "), {
			"El binario instalado puede ser más antiguo que el repositorio del lenguaje.",
			"Ejecuta ./scripts/install.sh en PenguScript para reinstalarlo.",
		})
	end
	if not caps.test then
		health.warn("El binario no anuncia `test`; `:PenguTest` puede fallar.", {
			"Actualiza el compilador con ./scripts/install.sh.",
		})
	end

	if caps.doctor then
		local result = bin.sync({ "doctor", "--json" })
		if result.code == 0 then
			local decoded_ok, decoded = pcall(vim.json.decode, result.out)
			if decoded_ok and type(decoded) == "table" then
				health.ok(
					("Doctor: PenguScript %s · lenguaje %s"):format(
						tostring(decoded.pengu or "?"),
						tostring(decoded.language or "?")
					)
				)
				if decoded.language ~= nil and tostring(decoded.language) ~= expected_language then
					health.warn(
						("El doctor anuncia lenguaje %s; se esperaba %s."):format(
							tostring(decoded.language),
							expected_language
						),
						{ "Actualiza el binario con ./scripts/install.sh." }
					)
				end
				if type(decoded.compilers) == "table" and #decoded.compilers > 0 then
					local compilers = {}
					for _, compiler in ipairs(decoded.compilers) do
						table.insert(compilers, tostring(compiler.name) .. " " .. tostring(compiler.version))
					end
					health.ok("Compiladores C++: " .. table.concat(compilers, ", "))
				else
					health.warn("No hay compilador de C++20 en PATH (g++ o clang++).")
				end
				local project = decoded.project or {}
				if project.std and project.std.matches == false then
					health.warn("La std/ del proyecto no coincide con la del binario.", {
						"Instala el compilador con ./scripts/install.sh para que CLI y LSP usen la misma stdlib.",
					})
				end
			else
				health.warn("`pengu doctor --json` no devolvió JSON válido.")
			end
		else
			health.warn("`pengu doctor --json` falló con código " .. tostring(result.code))
		end
	end

	local compiler = has_any({ "g++", "clang++", "c++" })
	if compiler then
		health.ok("Compilador C++ encontrado: " .. compiler)
	else
		health.warn("No se encontró g++ ni clang++; `pengu run` y `pengu build` no podrán compilar.")
	end

	local clients = require("pengu.util").lsp_clients({ name = "pengu" })
	if #clients > 0 then
		health.ok(("%d cliente(s) LSP activo(s)."):format(#clients))
	else
		health.info("No hay un cliente LSP activo; se iniciará al abrir un archivo .pengu.")
	end

	local snippets_ok, snippets = pcall(require, "pengu.snippets")
	if snippets_ok and vim.fn.filereadable(snippets.path()) == 1 then
		health.ok(("Snippets: %d plantillas en snippets/pengu.json"):format(snippets.count()))
	else
		health.warn("No se encontró snippets/pengu.json")
	end

	local ts_ok, ts_loaded = pcall(function()
		return vim.treesitter.language.add("pengu")
	end)
	if ts_ok and ts_loaded == true then
		health.ok("Parser Tree-sitter de PenguScript disponible.")
	else
		health.info("Parser Tree-sitter no instalado; se usa syntax/pengu.vim.", {
			"Instala el parser desde tree-sitter/ (ver README).",
		})
	end
end

return M
