-- Utilidades compartidas.  Lua 5.1 / LuaJIT y Neovim 0.10+.

local M = {}

---Notifica respetando la opción `notify`.
---@param message string
---@param level integer|nil
function M.notify(message, level)
	local ok, config = pcall(require, "pengu.config")
	if ok and config.get().notify == false then
		return
	end
	vim.notify(message, level or vim.log.levels.INFO, { title = "pengu.nvim" })
end

---Divide argumentos respetando comillas simples/dobles.
---@param input string|nil
---@return string[]
function M.split_args(input)
	local out = {}
	if not input or input == "" then
		return out
	end
	local current = {}
	local quote
	local escaped = false
	for i = 1, #input do
		local char = input:sub(i, i)
		if escaped then
			table.insert(current, char)
			escaped = false
		elseif char == "\\" and quote ~= "'" then
			escaped = true
		elseif quote then
			if char == quote then
				quote = nil
			else
				table.insert(current, char)
			end
		elseif char == '"' or char == "'" then
			quote = char
		elseif char:match("%s") then
			if #current > 0 then
				table.insert(out, table.concat(current))
				current = {}
			end
		else
			table.insert(current, char)
		end
	end
	if escaped then
		table.insert(current, "\\")
	end
	if #current > 0 then
		table.insert(out, table.concat(current))
	end
	return out
end

---Separa los argumentos del comando de los que van tras `--`.
---@param input string|nil
---@return string[] positional, string[] passthrough
function M.split_passthrough(input)
	local args = M.split_args(input)
	for index, value in ipairs(args) do
		if value == "--" then
			local before = {}
			local after = {}
			for i = 1, index - 1 do
				table.insert(before, args[i])
			end
			for i = index + 1, #args do
				table.insert(after, args[i])
			end
			return before, after
		end
	end
	return args, {}
end

---Ruta absoluta del buffer, si tiene nombre.
---@param bufnr integer|nil
---@return string|nil
function M.buffer_path(bufnr)
	bufnr = bufnr or 0
	local name = vim.api.nvim_buf_get_name(bufnr)
	if name == "" then
		return nil
	end
	return vim.fn.fnamemodify(name, ":p")
end

---@param bufnr integer|nil
---@return boolean
function M.is_pengu(bufnr)
	local path = M.buffer_path(bufnr)
	return path ~= nil and path:sub(-6) == ".pengu"
end

---Guarda el buffer si está modificado.  `callback` recibe true/false.
---@param bufnr integer|nil
---@param callback fun(ok: boolean)
function M.ensure_saved(bufnr, callback)
	bufnr = bufnr or 0
	if not vim.api.nvim_buf_is_valid(bufnr) then
		callback(false)
		return
	end
	if not vim.bo[bufnr].modified then
		callback(true)
		return
	end
	if vim.api.nvim_buf_get_name(bufnr) == "" then
		M.notify("El buffer no tiene nombre; guárdalo antes de ejecutar PenguScript.", vim.log.levels.WARN)
		callback(false)
		return
	end
	vim.ui.select({ "Guardar y continuar", "Cancelar" }, {
		prompt = "El buffer tiene cambios sin guardar:",
	}, function(choice)
		if choice ~= "Guardar y continuar" then
			callback(false)
			return
		end
		local ok, err = pcall(vim.api.nvim_buf_call, bufnr, function()
			vim.cmd("silent write")
		end)
		if not ok then
			M.notify("No se pudo guardar: " .. tostring(err), vim.log.levels.ERROR)
			callback(false)
			return
		end
		callback(true)
	end)
end

---Abre una terminal con el comando dado.
---@param cmd string[]
---@param opts { cwd?: string, on_exit?: fun(code: integer) }|nil
---@return integer|nil bufnr
function M.termopen(cmd, opts)
	opts = opts or {}
	if #cmd == 0 then
		return nil
	end
	vim.cmd("botright new")
	local bufnr = vim.api.nvim_get_current_buf()
	vim.bo[bufnr].bufhidden = "hide"
	local job = vim.fn.termopen(cmd, {
		cwd = opts.cwd,
		on_exit = function(_, code)
			if opts.on_exit then
				vim.schedule(function()
					opts.on_exit(code)
				end)
			end
		end,
	})
	if job <= 0 then
		M.notify("No se pudo abrir la terminal para: " .. table.concat(cmd, " "), vim.log.levels.ERROR)
		return nil
	end
	vim.cmd("startinsert")
	return bufnr
end

---Ejecuta un proceso asíncrono y llama a `on_exit` en el hilo principal.
---@param cmd string[]
---@param opts { cwd?: string, timeout?: integer }|nil
---@param on_exit fun(result: table)
function M.system(cmd, opts, on_exit)
	opts = opts or {}
	local result = vim.system(cmd, {
		cwd = opts.cwd,
		text = true,
		timeout = opts.timeout,
	}, function(out)
		vim.schedule(function()
			on_exit(out)
		end)
	end)
	return result
end

---@param items table[]
---@param opts { open?: boolean, title?: string }|nil
function M.setqflist(items, opts)
	opts = opts or {}
	if #items == 0 then
		if opts.open == false then
			return
		end
		M.notify("Sin diagnósticos.", vim.log.levels.INFO)
		return
	end
	vim.fn.setqflist({}, "r", {
		title = opts.title or "pengu",
		items = items,
	})
	if opts.open ~= false then
		vim.cmd("botright copen")
	else
		M.notify(("%d diagnóstico(s) en la lista rápida."):format(#items), vim.log.levels.INFO)
	end
end

---@param text string
---@return string
function M.trim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

---Clientes LSP con compatibilidad para Neovim 0.10.
---@param filter table|nil
---@return table[]
function M.lsp_clients(filter)
	if type(vim.lsp.get_clients) == "function" then
		return vim.lsp.get_clients(filter or {})
	end
	if type(vim.lsp.get_active_clients) == "function" then
		return vim.lsp.get_active_clients(filter or {})
	end
	return {}
end

return M
