-- Enlaces de los grupos de semantic tokens del LSP a grupos estándar.
--
-- Esto es lo que hace que PenguScript se vea bien con cualquier tema: el
-- servidor no impone colores, solo tipos semánticos; aquí se conectan con los
-- grupos que todos los temas ya definen.  `default = true` respeta cualquier
-- personalización previa del usuario.

local M = {}

local links = {
	namespace = "Include",
	type = "Type",
	["function"] = "Function",
	method = "Function",
	property = "Identifier",
	variable = "Identifier",
	parameter = "Identifier",
	keyword = "Keyword",
	string = "String",
	number = "Number",
	comment = "Comment",
	operator = "Operator",
	enumMember = "Constant",
}

function M.setup()
	if vim.g.pengu_highlights_loaded then
		return
	end
	vim.g.pengu_highlights_loaded = 1
	for token, group in pairs(links) do
		vim.api.nvim_set_hl(0, "@lsp.type." .. token .. ".pengu", { link = group, default = true })
		vim.api.nvim_set_hl(0, "@lsp.typemod." .. token .. ".pengu", { link = group, default = true })
	end
end

return M
