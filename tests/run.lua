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
