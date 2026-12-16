-- Runner de tests headless: nvim --headless -u tests/minimal_init.lua -l tests/run.lua

local failures = 0
local total = 0

local function test(name, fn)
	total = total + 1
	local ok, err = pcall(fn)
	if ok then
		print("ok   " .. name)
	else
		failures = failures + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local fixture = root .. "/tests/fixtures/project/src/main.pengu"
local all_syntax = root .. "/tests/fixtures/project/src/all_syntax.pengu"

local function open(path)
	vim.cmd("edit " .. vim.fn.fnameescape(path))
end

local function find_line(text, needle)
	for index, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
		local start = line:find(needle, 1, true)
		if start then
			return index, start
		end
	end
	error("no se encontró «" .. needle .. "» en " .. text)
end

local function syntax_at(lnum, col)
	local id = vim.fn.synID(lnum, col, 1)
	return vim.fn.synIDattr(id, "name")
end

local function assert_syntax(needle, expected)
	local line, col = find_line(all_syntax, needle)
	local name = syntax_at(line, col)
	assert(name == expected, ("«%s» -> %s (esperado %s)"):format(needle, name, expected))
end

test("filetype .pengu", function()
	vim.cmd("edit " .. vim.fn.fnameescape(fixture))
	assert(vim.bo.filetype == "pengu", "filetype=" .. vim.bo.filetype)
end)

test("opciones de buffer", function()
	assert(vim.bo.shiftwidth == 2, "shiftwidth=" .. tostring(vim.bo.shiftwidth))
	assert(vim.bo.expandtab == true, "expandtab=false")
	assert(vim.bo.commentstring == "-- %s", "commentstring=" .. tostring(vim.bo.commentstring))
end)

test("config defaults", function()
	local config = require("pengu.config").get()
	assert(config.lsp.enabled == true)
	assert(config.format.on_save == false)
	assert(config.keymaps == false)
	assert(config.run.target == "cpp")
end)

test("sintaxis completa", function()
	open(all_syntax)
	vim.cmd("syntax on")
	assert_syntax("--", "penguComment")
	assert_syntax("realm", "penguStructure")
	assert_syntax("invoke", "penguInclude")
	assert_syntax("uint32_t", "penguType")
	assert_syntax("Punto", "penguTypeName")
	assert_syntax("main = ->", "penguFunction")
	assert_syntax("Hola", "penguString")
	assert_syntax("#{", "penguInterpolation")
	assert_syntax("'p'", "penguCharacter")
	assert_syntax("1_000", "penguNumber")
	assert_syntax("@x", "penguSelf")
	assert_syntax("->", "penguOperator")
	assert_syntax("and", "penguOperator")
	assert_syntax("glyph Mostrable", "penguStructure")
	assert_syntax("inscribe Mostrable", "penguStructure")
	assert_syntax("mirror<CajaPrivada>", "penguStructure")
	assert_syntax("defer", "penguStatement")
	assert_syntax("private saldo", "penguStorage")
	assert_syntax("Channel<int>", "penguType")
	assert_syntax("pipe normalizar", "penguPipe")
	local hash_line, hash_col = find_line(all_syntax, "#texto")
	assert(syntax_at(hash_line, hash_col) == "penguOperator", "# de longitud no es operador")

	local line, col = find_line(all_syntax, "Color::Red")
	assert(syntax_at(line, col + 5) == "penguOperator", ":: no es operador")
	assert(syntax_at(line, col + 7) == "penguVariant", "Red no es variante")
end)

test("configuración LSP", function()
	local lsp = require("pengu.lsp")
	local cfg = lsp.make_config()
	assert(cfg.cmd[2] == "lsp", "cmd=" .. vim.inspect(cfg.cmd))
	assert(cfg.init_options.inlayHints.sizes == false)
	assert(cfg.init_options.hover.sizes == true)
	assert(type(cfg.on_attach) == "function")
	assert(type(vim.lsp.commands["pengu.runFile"]) == "function")

	if type(vim.lsp.config) == "function" then
		lsp.setup()
		local registered = vim.lsp.config("pengu")
		assert(registered and registered.cmd, "LSP sin registrar")
		assert(registered.cmd[2] == "lsp")
	end
end)

test("on_attach sin capacidades no falla", function()
	local attach = require("pengu.lsp.on_attach")
	local bufnr = vim.api.nvim_get_current_buf()
	attach.attach({ server_capabilities = {} }, bufnr)
end)

test("comandos de usuario", function()
	for _, name in ipairs({
		"PenguRun",
		"PenguRunProject",
		"PenguBuild",
		"PenguBuildProject",
		"PenguCheck",
		"PenguCheckProject",
		"PenguTest",
		"PenguFmt",
		"PenguDoctor",
		"PenguSize",
		"PenguDoc",
		"PenguLspRestart",
		"PenguGotoModule",
		"PenguSizeAt",
	}) do
		assert(vim.fn.exists(":" .. name) == 2, "falta :" .. name)
	end
end)

test("quickfix parsea diagnósticos", function()
	local quickfix = require("pengu.quickfix")
	local items = quickfix.parse_text("src/main.pengu:3:7: error[E0001]: algo falló\n", "/tmp/x")
	assert(#items == 1)
	assert(items[1].filename == "/tmp/x/src/main.pengu")
	assert(items[1].lnum == 3)
	assert(items[1].col == 7)
	assert(items[1].type == "E")
	assert(items[1].code == "E0001")
end)

test("quickfix convierte check --json", function()
	local quickfix = require("pengu.quickfix")
	local items = quickfix.from_json({
		ok = false,
		diagnostics = {
			{ code = "E0002", severity = "warning", message = "ojo", file = "/a.pengu", line = 2, column = 4 },
		},
	})
	assert(#items == 1)
	assert(items[1].type == "W")
	assert(items[1].code == "E0002")
end)

test("argv de run/build", function()
	local run = require("pengu.run")
	local build = require("pengu.build")
	local run_args = run.command("/tmp/a.pengu", { target = "js", passthrough = { "uno", "dos" } })
	assert(run_args[1] == require("pengu.bin").path())
	assert(run_args[2] == "run")
	assert(run_args[3] == "/tmp/a.pengu")
	assert(vim.tbl_contains(run_args, "js"))
	assert(vim.tbl_contains(run_args, "--"))
	local build_args = build.command("/tmp/a.pengu", { target = "cpp" })
	assert(build_args[2] == "build")
	assert(vim.tbl_contains(build_args, "cpp"))
end)

local function indent_of(lines, lnum)
	vim.cmd("enew!")
	vim.bo.filetype = "pengu"
	vim.bo.indentexpr = "v:lua.require'pengu.indent'.get_indent()"
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	return vim.fn.indent(lnum)
end

test("indentación de bloques", function()
	assert(indent_of({ "main = ->", '  io::println("x")' }, 2) == 2)
	assert(indent_of({ "if listo", "  pasar()", "else", "  pasar()" }, 3) == 0)
	assert(indent_of({ "switch valor", "  when 1 then", "    uno()", "  else", "    dos()" }, 5) == 4)
	assert(indent_of({ "repeat", "  paso()", "until listo" }, 3) == 0)
	assert(indent_of({ "foo(", "  a,", ")" }, 3) == 0)
	assert(indent_of({ "rune P", "  x: int" }, 2) == 2)
	assert(indent_of({ "declare", "  leer = (x: int) -> int", "  escribir = (x: int) -> int" }, 3) == 2)
	assert(indent_of({ "async cargar = -> void", "  esperar()" }, 2) == 2)
	assert(indent_of({ "unsafe", "  leer()" }, 2) == 2)
	assert(indent_of({ "glyph Mostrable<T>", "  mostrar = -> string" }, 2) == 2)
	assert(indent_of({ "inscribe Mostrable for Punto", "  mostrar = -> string", '    "x"' }, 3) == 4)
	assert(indent_of({ "unsafe inscribe Send for Punto", "  cuerpo()" }, 2) == 2)
	assert(indent_of({ "defer", "  limpiar()" }, 2) == 2)
	assert(indent_of({ "procesar = -> int", "  defer limpiar()", "  siguiente()" }, 3) == 2)
	assert(indent_of({ "private normalizar = (x: int) -> int", "  x" }, 2) == 2)
	assert(indent_of({ "  private constructor(inicial: int)", "    @saldo = inicial" }, 2) == 4)
	assert(indent_of({ "  private mut sumar = (x: int) -> void", "    @saldo += x" }, 2) == 4)
	assert(indent_of({ "  final = cuenta", "    .depositar(5)", "    .resumen()", "  io::println(final)" }, 3) == 4)
	assert(indent_of({ "  final = cuenta", "    .depositar(5)", "    .resumen()", "  io::println(final)" }, 4) == 2)
	assert(
		indent_of({ '  label = " x "', "    pipe normalizar()", "    pipe formatear()", "  io::println(label)" }, 2)
			== 4
	)
	assert(
		indent_of({ '  label = " x "', "    pipe normalizar()", "    pipe formatear()", "  io::println(label)" }, 3)
			== 4
	)
	assert(
		indent_of({ '  label = " x "', "    pipe normalizar()", "    pipe formatear()", "  io::println(label)" }, 4)
			== 2
	)
end)

test("snippets cargados", function()
	local snippets = require("pengu.snippets")
	assert(vim.fn.filereadable(snippets.path()) == 1, "falta snippets/pengu.json")
	assert(snippets.count() >= 91, "pocos snippets: " .. snippets.count())
	local loaded = snippets.load()
	for _, key in ipairs({
		"main",
		"glifo",
		"glifo-needs",
		"inscribir",
		"inscribir-unsafe",
		"diferido",
		"diferido-bloque",
		"privado",
		"privado-campo",
		"privado-constructor",
		"privado-metodo",
		"tuberia",
		"tuberia-multiple",
		"cadena-metodo",
		"espejo",
		"espejo-destructuring",
		"propagacion",
		"parametro-default",
		"campo-default",
		"mapa-shorthand",
		"retorno-ref",
		"retorno-mut-ref",
		"iterable",
	}) do
		assert(loaded[key] ~= nil, "falta snippet " .. key)
	end
end)

test("tree-sitter opcional", function()
	local ts = require("pengu.integrations.treesitter")
	ts.setup()
	assert(type(ts.available()) == "boolean")
	if ts.available() then
		open(all_syntax)
		assert(ts.start(0))
		local ok, parser = pcall(vim.treesitter.get_parser, 0, "pengu")
		assert(ok and parser ~= nil)
		local tree = parser:parse()[1]
		assert(tree:root():type() == "source_file")
	end
end)

test("health no falla", function()
	vim.cmd("checkhealth pengu")
end)

if failures > 0 then
	print(("%d/%d tests fallaron"):format(failures, total))
	vim.cmd("cq")
else
	print(("%d tests pasaron"):format(total))
	vim.cmd("qa!")
end
