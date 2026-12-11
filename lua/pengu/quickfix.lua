-- Conversión de diagnósticos de PenguScript a la lista rápida de Vim.

local M = {}

local severity_type = {
	error = "E",
	warning = "W",
	info = "I",
	hint = "N",
}

---Convierte una línea `archivo:línea:columna: error[E0001]: mensaje`.
---@param line string
---@param cwd string|nil
---@return table|nil
function M.parse_line(line, cwd)
	local file, lnum, col, severity, code, message = line:match("^(.-):(%d+):(%d+):%s*(%a+)%[([%w]+)%]:%s*(.+)$")
	if not file then
		file, lnum, col, severity, message = line:match("^(.-):(%d+):(%d+):%s*(%a+):%s*(.+)$")
	end
	if not file then
		return nil
	end
	if cwd and not file:match("^/") then
		file = cwd .. "/" .. file
	end
	return {
		filename = file,
		lnum = tonumber(lnum),
		col = tonumber(col),
		text = message,
		type = severity_type[severity:lower()] or "E",
		code = code,
		valid = 1,
	}
end

---Extrae diagnósticos de la salida de texto? `pengu check`/`pengu build`.
---@param text string
---@param cwd string|nil
---@return table[]
function M.parse_text(text, cwd)
	local items = {}
	for line in (text or ""):gmatch("[^\n]+") do
		local item = M.parse_line(line, cwd)
		if item then
			table.insert(items, item)
		end
	end
	return items
end

---Convierte el JSON de `pengu check --json` en items de quickfix.
---@param payload table|nil
---@param default_file string|nil
---@return table[]
function M.from_json(payload, default_file)
	local items = {}
	if type(payload) ~= "table" or type(payload.diagnostics) ~= "table" then
		return items
	end
	for _, diagnostic in ipairs(payload.diagnostics) do
		local file = diagnostic.file or default_file
		if file and file ~= "" then
			local notes = diagnostic.notes
			local text = diagnostic.message or ""
			if type(notes) == "table" and #notes > 0 then
				text = text .. " — " .. table.concat(notes, "; ")
			end
			table.insert(items, {
				filename = file,
				lnum = diagnostic.line or 1,
				col = diagnostic.column or 1,
				end_lnum = diagnostic.endLine,
				end_col = diagnostic.endColumn,
				text = text,
				type = severity_type[diagnostic.severity] or "E",
				code = diagnostic.code,
				valid = 1,
			})
		end
	end
	return items
end

---Publica los items en la lista rápida.
---@param items table[]
---@param opts { open?: boolean, title?: string }|nil
function M.load(items, opts)
	opts = opts or {}
	vim.fn.setqflist({}, "r", {
		title = opts.title or "pengu",
		items = items,
	})
	if #items > 0 then
		if opts.open ~= false then
			vim.cmd("botright copen")
		end
	elseif opts.open ~= false then
		require("pengu.util").notify("Sin diagnósticos.", vim.log.levels.INFO)
	end
end

return M
