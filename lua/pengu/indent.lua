-- Indentación de PenguScript: bloques por indentación y 2 espacios.
--
-- No intenta ser un parser: usa la línea anterior, los aperturas de bloque
-- evidentes y el balance de paréntesis/corchetes/llaves.  Para casos raros el
-- usuario siempre puede ajustar con `<<`/`>>`.

local M = {}

local function trim(line)
	return (line:gsub("%s+$", ""))
end

---Quita comentarios `--` y el contenido de cadenas para analizar estructura.
---@param line string
---@return string
local function code_only(line)
	local out = {}
	local quote
	local escaped = false
	local i = 1
	while i <= #line do
		local char = line:sub(i, i)
		if quote then
			if escaped then
				escaped = false
			elseif char == "\\" then
				escaped = true
			elseif char == quote then
				quote = nil
			end
			table.insert(out, " ")
		elseif char == '"' or char == "'" then
			quote = char
			table.insert(out, " ")
		elseif char == "-" and line:sub(i + 1, i + 1) == "-" then
			break
		else
			table.insert(out, char)
		end
		i = i + 1
	end
	return table.concat(out)
end

local function starts_with_keyword(code, keyword)
	return code:match("^%s*" .. keyword .. "%f[%W]") ~= nil
end

local function is_control(code)
	return code:match("^%s*(if|unless|while|for|repeat|do|switch|match)%f[%W]") ~= nil
end

local function is_decl_block(code)
	return code:match("^%s*(rune|omen|enchanting|glyph|inscribe|meld|declare|extern)%f[%W]") ~= nil
		or code:match("^%s*flags%s+omen%f[%W]") ~= nil
		or code:match("^%s*unsafe%s+inscribe%f[%W]") ~= nil
		or code:match("^%s*host%f[%W]") ~= nil
end

---¿La línea es una continuación de cadena de métodos o de tubería?
---@param code string
---@return boolean
local function is_chain_code(code)
	return code:match("^%.") ~= nil or code:match("^pipe%f[%W]") ~= nil
end

local function is_function_open(code)
	if code:match("^%s*(callback|const|static|define|link|echo|seal)%f[%W]") then
		return false
	end
	if code:match("^%s*(private%s+)?constructor%f[%W]") or code:match("^%s*(private%s+)?destructor%f[%W]") then
		return true
	end
	if code:match("^%s*(private%s+)?operator%f[%W]") or code:match("^%s*(private%s+)?mut%s+operator%f[%W]") then
		return true
	end
	if code:match("^%s*(private%s+)?(async|unsafe)%s+[%w_@]+%s*=") and code:match("%->") then
		return true
	end
	if code:match("^%s*(private%s+)?[%w_@]+%s*=") and code:match("%->") then
		return true
	end
	return false
end

---¿La línea abre un bloque en la siguiente línea?
---@param line string
---@return boolean
function M.opens_block(line)
	local code = trim(code_only(line))
	if code == "" then
		return false
	end

	-- `then` al final abre bloque; `then expr` no.
	if code:match("then%s*$") then
		return true
	end

	-- Cuerpos de función/método/operador.
	if code:match("%->%s*[%w_%.:<>%[%],%s]*%s*$") then
		if code:match("%->%s*$") or code:match("%->%s*[%w_%.:<>%[%],%s]+$") then
			return is_function_open(code) or code:match("^%s*[%w_@]+%s*=") ~= nil
		end
	end
	if code:match("%->%s*$") then
		return true
	end

	if code == "else" or code:match("^else%s+if%f[%W]") or code:match("^else%s+unless%f[%W]") then
		return true
	end
	if code == "unsafe" or code == "defer" then
		return true
	end
	if is_control(code) then
		-- `if x then y` no abre bloque.
		return not code:match("then%s+%S")
	end
	if is_decl_block(code) then
		-- `host global nombre: tipo` y `host namespace` son especiales.
		if starts_with_keyword(code, "host") and code:match("^host%s+global%f[%W]") then
			return false
		end
		return true
	end
	if is_function_open(code) then
		return true
	end
	return false
end

local function is_comment_only(line)
	return trim(code_only(line)) == "" and trim(line) ~= ""
end

local function previous_code_line(lnum)
	local i = lnum - 1
	while i >= 1 do
		local line = vim.fn.getline(i)
		if trim(line) ~= "" and not is_comment_only(line) then
			return i, line
		end
		i = i - 1
	end
	return nil, nil
end

local function bracket_delta(line)
	local code = code_only(line)
	local delta = 0
	for char in code:gmatch(".") do
		if char == "(" or char == "[" or char == "{" then
			delta = delta + 1
		elseif char == ")" or char == "]" or char == "}" then
			delta = delta - 1
		end
	end
	return delta
end

local function bracket_balance(lnum)
	local balance = 0
	local i = lnum
	while i >= 1 do
		local line = vim.fn.getline(i)
		local code = code_only(line)
		if trim(code) ~= "" then
			balance = balance + bracket_delta(code)
			if balance <= 0 then
				return balance
			end
		end
		i = i - 1
	end
	return balance
end

---Ancho de la indentación real de una línea, sin evaluar indentexpr.
---@param lnum integer
---@return integer
local function line_indent(lnum)
	local whitespace = vim.fn.getline(lnum):match("^%s*") or ""
	return vim.fn.strdisplaywidth(whitespace)
end

---¿La línea está dentro de un bloque `declare`/`extern`?  Sus entradas son
---declaraciones, no cuerpos de función.
---@param lnum integer
---@return boolean
local function inside_decl_block(lnum)
	local indent = line_indent(lnum)
	local i = lnum - 1
	while i >= 1 do
		local line = vim.fn.getline(i)
		local code = trim(code_only(line))
		if code ~= "" and line_indent(i) < indent then
			return code:match("^%s*(declare|extern)%f[%W]") ~= nil
		end
		i = i - 1
	end
	return false
end

---Indentación para `indentexpr`.
---@return integer
function M.get_indent()
	local lnum = vim.v.lnum
	if lnum <= 1 then
		return 0
	end

	local sw = vim.fn.shiftwidth()
	if sw <= 0 then
		sw = 2
	end

	local prev_lnum, prev_line = previous_code_line(lnum)
	if not prev_lnum then
		return 0
	end

	local prev_indent = line_indent(prev_lnum)
	local prev_code = trim(code_only(prev_line))
	local current = vim.fn.getline(lnum)
	local code = trim(code_only(current))
	local indent = prev_indent

	if is_chain_code(code) then
		if is_chain_code(prev_code) then
			indent = prev_indent
		else
			indent = prev_indent + sw
		end
	elseif is_chain_code(prev_code) then
		-- Al salir de una cadena de métodos o de pipes, volver a la línea que
		-- inició la expresión.
		local base = prev_lnum
		while base > 1 and is_chain_code(trim(code_only(vim.fn.getline(base)))) do
			base = base - 1
		end
		indent = line_indent(base)
	elseif M.opens_block(prev_line) and not inside_decl_block(prev_lnum) then
		indent = prev_indent + sw
	end

	-- Continuación dentro de paréntesis/corchetes/llaves.
	local balance = bracket_balance(prev_lnum)
	if balance > 0 then
		indent = prev_indent + sw
		if code:match("^[%)%]%}]") then
			indent = math.max(0, prev_indent - sw)
		end
	end

	-- `else`, `when` y `until` vuelven al nivel del bloque que cierran.
	if code:match("^else%f[%W]") then
		if prev_line:match("^%s*(switch|match)%f[%W]") or prev_line:match("^%s*when%f[%W].*then%s*$") then
			indent = prev_indent + sw
		else
			indent = math.max(0, indent - sw)
		end
	elseif code:match("^when%f[%W]") then
		if prev_line:match("^%s*(switch|match)%f[%W]") then
			indent = prev_indent + sw
		else
			indent = math.max(0, indent - sw)
		end
	elseif code:match("^until%f[%W]") then
		indent = math.max(0, indent - sw)
	end

	return math.max(0, indent)
end

return M
