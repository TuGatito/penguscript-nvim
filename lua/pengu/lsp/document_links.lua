-- Enlaces `invoke "..."` publicados por el LSP.
-- Neovim no muestra document links por defecto, así que exponemos
-- :PenguGotoModule y :PenguLinks.

local M = {}

local function request(bufnr, callback)
	local params = vim.lsp.util.make_text_document_params(bufnr)
	vim.lsp.buf_request(bufnr, "textDocument/documentLink", params, function(err, result)
		if err then
			callback(err, nil)
			return
		end
		callback(nil, result)
	end)
end

local function position_in_range(pos, range)
	if not range or not range.start or not range["end"] then
		return false
	end
	local line, character = pos[1] - 1, pos[2]
	local start_line, end_line = range.start.line, range["end"].line
	if line < start_line or line > end_line then
		return false
	end
	if line == start_line and character < range.start.character then
		return false
	end
	if line == end_line and character > range["end"].character then
		return false
	end
	return true
end

local function open(link)
	local target = link and link.target
	if type(target) ~= "string" or target == "" then
		return
	end
	local path = target:match("^file://") and vim.uri_to_fname(target) or target
	if path == "" then
		return
	end
	vim.cmd("edit " .. vim.fn.fnameescape(path))
end

local function links_for(bufnr, callback)
	request(bufnr, function(err, links)
		if err then
			require("pengu.util").notify(
				"No se pudieron obtener enlaces: " .. (err.message or err),
				vim.log.levels.WARN
			)
			callback({})
			return
		end
		callback(links or {})
	end)
end

--- Abre el módulo enlazado bajo el cursor o deja elegir entre todos.
---@param bufnr integer
function M.goto_module(bufnr)
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(0)
	links_for(bufnr, function(links)
		local at_cursor = {}
		for _, link in ipairs(links) do
			if position_in_range(cursor, link.range) then
				table.insert(at_cursor, link)
			end
		end

		if #at_cursor == 1 then
			open(at_cursor[1])
			return
		end
		if #at_cursor > 1 then
			vim.ui.select(at_cursor, {
				prompt = "Módulo enlazado",
				format_item = function(link)
					return link.target or "?"
				end,
			}, function(link)
				if link then
					open(link)
				end
			end)
			return
		end

		if #links == 0 then
			require("pengu.util").notify("No hay enlaces de módulo en este archivo", vim.log.levels.INFO)
			return
		end
		vim.ui.select(links, {
			prompt = "Módulo",
			format_item = function(link)
				return link.target or "?"
			end,
		}, function(link)
			if link then
				open(link)
			end
		end)
	end)
end

--- Lista todos los enlaces del buffer en la lista rápida.
---@param bufnr integer
function M.list(bufnr)
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	links_for(bufnr, function(links)
		local items = {}
		for _, link in ipairs(links) do
			local line = (link.range and link.range.start and link.range.start.line or 0) + 1
			table.insert(items, {
				bufnr = bufnr,
				lnum = line,
				col = (link.range and link.range.start and link.range.start.character or 0) + 1,
				text = link.target or "?",
			})
		end
		if #items == 0 then
			require("pengu.util").notify("No hay enlaces de módulo en este archivo", vim.log.levels.INFO)
			return
		end
		vim.fn.setqflist(items, "r")
		vim.cmd("copen")
	end)
end

return M
