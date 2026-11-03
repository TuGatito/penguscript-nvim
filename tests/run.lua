-- Tests headless del plugin penguscript-nvim.
--
-- Uso:
--   nvim --headless --clean -u tests/minimal_init.lua \
--     tests/fixtures/project/src/main.pengu -c 'luafile tests/run.lua'
--
-- Salida: una línea por comprobación. Código de salida 0 si todo pasa, 1 si
-- algo falla (apto para CI). No depende de LazyVim, blink.cmp ni LuaSnip.

local results = { pass = 0, fail = 0, messages = {} }

local function report(ok, name, detail)
  if ok then
    results.pass = results.pass + 1
    print(("ok   - %s"):format(name))
  else
    results.fail = results.fail + 1
    local msg = detail and (" :: " .. tostring(detail)) or ""
    print(("FAIL - %s%s"):format(name, msg))
    table.insert(results.messages, name .. msg)
  end
  return ok
end

local function eq(name, got, want)
  return report(got == want, name, ("esperado %s, obtenido %s"):format(vim.inspect(want), vim.inspect(got)))
end

local function truthy(name, v, detail)
  return report(v ~= nil and v ~= false, name, detail)
end

--- Espera hasta que `fn()` devuelva un valor truthy.
local function wait_for(fn, timeout)
  local ok, value = pcall(vim.wait, timeout or 3000, fn, 25)
  return ok and value
end

--- Petición LSP síncrona al primer cliente del buffer.
local function request(buf, method, params, timeout)
  buf = buf or vim.api.nvim_get_current_buf()
  local res = vim.lsp.buf_request_sync(buf, method, params, timeout or 3000)
  local _, r = next(res or {})
  if not r then
    return nil
  end
  return r.result
end

local function uri(buf)
  return vim.uri_from_bufnr(buf or vim.api.nvim_get_current_buf())
end

local function buf_position(line, character)
  return { line = line, character = character }
end

local function main()
  --------------------------------------------------------------------------------
  -- 1. Carga del plugin y resolución del binario
  --------------------------------------------------------------------------------

  local buf = vim.api.nvim_get_current_buf()
  eq("filetype del fixture", vim.bo[buf].filetype, "pengus")

  local util = require("pengus.util")
  local config = require("pengus.config")
  local bin = util.resolve_bin(config.get())
  truthy("binario del toolchain disponible (" .. bin .. ")", util.bin_available(bin))

  --------------------------------------------------------------------------------
  -- 2. El cliente LSP se adjunta al buffer
  --------------------------------------------------------------------------------

  local attached = wait_for(function()
    return #vim.lsp.get_clients({ bufnr = buf }) > 0
  end, 5000)
  report(attached, "cliente LSP adjunto al buffer de prueba")

  local clients = vim.lsp.get_clients({ bufnr = buf })
  eq("exactamente un cliente pengus por buffer", #clients, 1)
  if clients[1] then
    truthy("el cliente está inicializado", clients[1].initialized)
    truthy("el cliente conserva la raíz del proyecto", clients[1].root_dir)
  end

  -- Ningún cliente duplicado (el bug original de lspconfig).
  local all = vim.lsp.get_clients({ name = "pengus" })
  eq("sin clientes duplicados", #all, 1)

  --------------------------------------------------------------------------------
  -- 3. Capacidades básicas del LSP
  --------------------------------------------------------------------------------

  local text_document = { uri = uri(buf) }

  local hover = request(buf, "textDocument/hover", { textDocument = text_document, position = buf_position(3, 8) })
  truthy("hover sobre una función devuelve contenido", hover and hover.contents)

  local completion = request(buf, "textDocument/completion", {
    textDocument = text_document,
    position = buf_position(10, 6),
  })
  local items = completion and (completion.items or completion) or {}
  truthy("completion devuelve ítems", #items > 0, ("items=%d"):format(#items))

  local tokens = request(buf, "textDocument/semanticTokens/full", { textDocument = text_document })
  truthy("semantic tokens devuelve datos", tokens and tokens.data and #tokens.data > 0)

  local inlay = request(buf, "textDocument/inlayHint", {
    textDocument = text_document,
    range = {
      start = { line = 0, character = 0 },
      ["end"] = { line = 20, character = 0 },
    },
  })
  truthy("inlay hints devuelve ítems", type(inlay) == "table" and #inlay > 0)

  local symbols = request(buf, "textDocument/documentSymbol", { textDocument = text_document })
  truthy("documentSymbol devuelve símbolos", type(symbols) == "table" and #symbols > 0)

  local folding = request(buf, "textDocument/foldingRange", { textDocument = text_document })
  truthy("foldingRange devuelve rangos", type(folding) == "table" and #folding > 0)

  local lens = request(buf, "textDocument/codeLens", { textDocument = text_document })
  truthy("codeLens devuelve lentes", type(lens) == "table" and #lens > 0)

  local highlight = request(buf, "textDocument/documentHighlight", {
    textDocument = text_document,
    position = buf_position(3, 8),
  })
  truthy(
    "documentHighlight resalta usos",
    type(highlight) == "table" and #highlight > 0,
    vim.inspect(highlight)
  )

  --------------------------------------------------------------------------------
  -- 3b. Integraciones de cliente (code lens, plegado, resaltado)
  --------------------------------------------------------------------------------

  local lsp = require("pengus.lsp")
  report(lsp.enable_code_lens(buf) == true, "code lens habilitados en el buffer")
  report(lsp.enable_document_highlight(buf) == true, "resaltado de referencias habilitado")
  if vim.fn.win_findbuf(buf)[1] then
    report(lsp.enable_folding(buf) == true, "plegado LSP habilitado")
    eq("foldexpr usa el servidor", vim.wo.foldexpr, "v:lua.vim.lsp.foldexpr()")
  end

  --------------------------------------------------------------------------------
  -- 4. Snippets (blink.cmp / LuaSnip / catálogo propio)
  --------------------------------------------------------------------------------

  local snippets = require("pengus.snippets")
  local st = snippets.status()
  truthy("el catálogo de snippets está localizado", st and st.count and st.count > 0, vim.inspect(st))

  --------------------------------------------------------------------------------
  -- 4b. C embebido en los cuerpos `antiquus` (syntax/c.vim)
  --------------------------------------------------------------------------------

  local antiquus_buf = vim.fn.bufadd(vim.fn.fnamemodify("tests/fixtures/project/src/antiquus.pengu", ":p"))
  vim.fn.bufload(antiquus_buf)
  vim.bo[antiquus_buf].filetype = "pengus"
  vim.api.nvim_buf_call(antiquus_buf, function()
    vim.cmd("syntax sync fromstart")
  end)
  local function syn_at(lnum, col)
    return vim.api.nvim_buf_call(antiquus_buf, function()
      return vim.fn.synIDattr(vim.fn.synID(lnum, col, 1), "name")
    end)
  end
  local include_group = syn_at(3, 6)
  local return_group = syn_at(4, 6)
  truthy(
    "antiquus: el cuerpo C usa syntax/c.vim",
    include_group:match("^c") ~= nil and return_group:match("^c") ~= nil,
    ("#include -> %s, return -> %s"):format(include_group, return_group)
  )
  eq("antiquus: `int` es un tipo de C", syn_at(4, 13), "cType")
  eq("antiquus: la declaración sigue siendo PenguScript", syn_at(1, 1), "pengusKeyword")

  --------------------------------------------------------------------------------
  -- 4c. LSP de C en `antiquus` (clangd, si está instalado)
  --------------------------------------------------------------------------------

  local antiquus = require("pengus.antiquus")
  if not antiquus.available() then
    print("skip - clangd no está en el PATH")
  else
    local aq_buf = vim.fn.bufadd(vim.fn.fnamemodify("tests/fixtures/project/src/antiquus.pengu", ":p"))
    vim.fn.bufload(aq_buf)
    vim.bo[aq_buf].filetype = "pengus"
    vim.api.nvim_buf_call(aq_buf, function()
      vim.cmd("syntax sync fromstart")
    end)
    local client = antiquus.ensure(aq_buf)
    truthy("antiquus: clangd arranca", client ~= nil and not client:is_stopped())
    -- El fixture tiene `return (int)strlen(s);` en la línea 4 y el cuerpo
    -- empieza en la línea 3: la columna 17 cae sobre `strlen`.
    vim.api.nvim_win_set_buf(0, aq_buf)
    vim.api.nvim_win_set_cursor(0, { 4, 17 })
    truthy("antiquus: el cursor está en un cuerpo C", antiquus.in_block(aq_buf))
    -- clangd tarda en construir el AST: se espera y se reintenta hasta 8 s.
    vim.wait(1500)
    local hovered = false
    for _ = 1, 32 do
      hovered = antiquus.hover(aq_buf)
      if not hovered then
        local m = require("pengus.antiquus").blocks(aq_buf)
        print("dbg block=" .. vim.inspect(m[1] and m[1].offset) .. " ctx=" .. vim.inspect(select(2, antiquus.context(aq_buf))))
      end
      if hovered then
        break
      end
      vim.wait(250)
    end
    truthy("antiquus: hover de clangd", hovered)
    local items = antiquus.completion_items(aq_buf)
    truthy("antiquus: completado de clangd", #items > 0, ("%d items"):format(#items))
    local blocks = antiquus.blocks(aq_buf)
    eq("antiquus: bloques detectados", #blocks, 1)
  end

  --------------------------------------------------------------------------------
  -- 5. Health check sin errores
  --------------------------------------------------------------------------------

  local health = require("pengus.health").report()
  local errors = {}
  for _, item in ipairs(health) do
    if item.level == "error" then
      table.insert(errors, item.title)
    end
  end
  report(#errors == 0, "checkhealth sin errores", table.concat(errors, "; "))


end

--- Ejecuta el cuerpo de los tests y garantiza la salida del proceso.
local ok, err = pcall(main)
if not ok then
  print("FAIL - error inesperado en el runner: " .. tostring(err))
  results.fail = results.fail + 1
end

--------------------------------------------------------------------------------
-- Resumen
--------------------------------------------------------------------------------

print(("\n%d pasan, %d fallan"):format(results.pass, results.fail))
if results.fail > 0 then
  vim.cmd("cq")
else
  vim.cmd("qa!")
end
