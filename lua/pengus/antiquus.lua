-- Soporte de C para los cuerpos `antiquus` mediante clangd.
--
-- Un `antiquus` contiene C literal entre `r"""` y `"""`:
--
--     antiquus suma_c with a as int, b as int into int:
--         r"""
--         return a + b;
--         """
--
-- clangd trabaja sobre ficheros C reales, así que el plugin mantiene un
-- «espejo» por bloque en el directorio de caché (`.../pengus/antiquus/...`)
-- y le pasa el contenido del buffer a través de buffers ocultos. Las
-- posiciones se traducen en ambos sentidos para que hover, firmas,
-- definiciones, referencias, diagnósticos, renombrado y autocompletado
-- funcionen como si el C fuera un fichero aparte.
--
-- El espejo conserva la indentación original (sólo se desplaza el número de
-- línea), de modo que la traducción de columnas es la identidad.

local M = {}

-- Estado por buffer de origen: bloques detectados y su buffer espejo.
local source_state = {}
-- Estado por buffer espejo: { source = bufnr, block = { ... } }.
local mirror_state = {}
local client_id = nil
local client_root = nil
local timers = {}
local augroup = nil
local ns = nil

local function cfg()
  return require("pengus.config").get()
end

local function util()
  return require("pengus.util")
end

local function notify(msg, level)
  util().notify(msg, level)
end

--------------------------------------------------------------------------------
-- Detección de bloques
--------------------------------------------------------------------------------

--- Devuelve los bloques `antiquus` del buffer.
-- Cada bloque: `name`, `decl_line` (1-based), `open_line` (`r"""`),
-- `body_start`/`body_end` (1-based, inclusivos) y `close_line`.
function M.blocks(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return {}
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local blocks, i = {}, 1
  while i <= #lines do
    local name = lines[i]:match("^%s*antiquus%s+([%w_]+)")
    local open = lines[i + 1]
    if name and open and open:match('^%s*r%s*"""%s*$') then
      local j = i + 2
      while j <= #lines and not lines[j]:match('^%s*"""%s*$') do
        j = j + 1
      end
      if j <= #lines then
        table.insert(blocks, {
          name = name,
          decl_line = i,
          open_line = i + 1,
          body_start = i + 2,
          body_end = j - 1,
          close_line = j,
        })
        i = j + 1
      else
        i = i + 1
      end
    else
      i = i + 1
    end
  end
  return blocks
end

--- Bloque que contiene la posición y coordenadas relativas al espejo.
-- `line`/`character` son 0-based, como en LSP.
function M.context(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local pos = vim.api.nvim_win_get_cursor(0)
  if vim.api.nvim_get_current_buf() ~= bufnr then
    pos = { 1, 0 }
  end
  local line = pos[1]
  for _, block in ipairs(M.blocks(bufnr)) do
    if line >= block.body_start and line <= block.body_end then
      return block, { line = line - block.body_start, character = pos[2] }
    end
  end
  return nil, nil
end

--- ¿Está el cursor dentro de un cuerpo `antiquus`?
function M.in_block(bufnr)
  local block = M.context(bufnr)
  return block ~= nil
end

--------------------------------------------------------------------------------
-- Espejos en disco y buffers ocultos
--------------------------------------------------------------------------------

local function mirror_path(bufnr, block)
  local source = vim.api.nvim_buf_get_name(bufnr)
  local digest = vim.fn.sha256(source):sub(1, 16)
  local dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "pengus", "antiquus", digest)
  return dir, vim.fs.joinpath(dir, ("%s.c"):format(block.name))
end

local function source_lines(bufnr, block)
  return vim.api.nvim_buf_get_lines(bufnr, block.body_start - 1, block.body_end, false)
end

--- Tipos de PenguScript → tipos de C para la firma sintética.
local C_TYPES = {
  int = "int",
  i8 = "signed char",
  i16 = "short",
  i32 = "int",
  i64 = "long long",
  u8 = "unsigned char",
  u16 = "unsigned short",
  u32 = "unsigned int",
  u64 = "unsigned long long",
  f32 = "float",
  f64 = "double",
  float = "double",
  bool = "bool",
  rune = "int",
  string = "const char*",
  bytes = "const char*",
  void = "void",
}

local function c_type(ty)
  ty = vim.trim(ty or ""):gsub("^ref%s+to%s+", ""):gsub("^ptr%s+to%s+", "")
  return C_TYPES[ty] or ty
end

--- Extrae parámetros y tipo de retorno de la línea `antiquus`.
local function decl_signature(bufnr, block)
  local line = vim.api.nvim_buf_get_lines(bufnr, block.decl_line - 1, block.decl_line, false)[1] or ""
  local params = {}
  local inner = line:match("with%s+(.-)%s+into%s+[^:]+:%s*$") or ""
  for part in inner:gmatch("[^,]+") do
    local name, ty = part:match("^%s*([%w_]+)%s+as%s+(.+)$")
    if name then
      table.insert(params, { name = name, type = c_type(ty) })
    end
  end
  local ret = line:match("into%s+([^:]+):%s*$") or "void"
  return params, c_type(ret)
end

--- Construye el contenido del espejo: incluye/preprocesador arriba y el
--- cuerpo dentro de una función con los parámetros de la declaración, para
--- que un fragmento (`return (int)strlen(s);`) sea C válido de verdad.
local function mirror_content(bufnr, block)
  local body = source_lines(bufnr, block)
  local params, ret = decl_signature(bufnr, block)
  local pre = {}
  local has_braces = false
  for _, line in ipairs(body) do
    if line:match("^%s*#") then
      table.insert(pre, line)
    end
    if line:find("{", 1, true) then
      has_braces = true
    end
  end
  local header = { ("// antiquus %s (generado por penguscript-nvim)"):format(block.name) }
  vim.list_extend(header, pre)
  -- Dos estilos de cuerpo (los dos existen en std/):
  --  * fragmento de función (`return ...;`) → se envuelve en una función con
  --    los parámetros de la declaración;
  --  * declaraciones completas (`int f(...) { … }`) → se emiten tal cual.
  if not has_braces then
    local names = {}
    for _, p in ipairs(params) do
      table.insert(names, ("%s %s"):format(p.type, p.name))
    end
    table.insert(header, ("static %s %s(%s) {"):format(ret, block.name, table.concat(names, ", ")))
  end
  local content = vim.deepcopy(header)
  -- Las líneas se conservan EN SU POSICIÓN: las de preprocesador se comentan
  -- en el cuerpo (van arriba de verdad) para que la traducción de posiciones
  -- sea exacta (`linea_espejo = offset + linea_relativa`).
  for _, line in ipairs(body) do
    if line:match("^%s*#") then
      table.insert(content, "//" .. line)
    else
      table.insert(content, line)
    end
  end
  if not has_braces then
    table.insert(content, "}")
  end
  return content, #header
end

--- Crea o actualiza el buffer espejo de un bloque. Devuelve el buffer.
local function sync_mirror(bufnr, block)
  local dir, path = mirror_path(bufnr, block)
  if vim.fn.isdirectory(dir) == 0 then
    vim.fn.mkdir(dir, "p")
  end
  local st = source_state[bufnr] or {}
  source_state[bufnr] = st
  st.mirrors = st.mirrors or {}

  local mirror = st.mirrors[block.name]
  local content, offset = mirror_content(bufnr, block)
  block.offset = offset
  block.mirror_path = path

  if mirror and vim.api.nvim_buf_is_valid(mirror.bufnr) then
    local current = vim.api.nvim_buf_get_lines(mirror.bufnr, 0, -1, false)
    if not vim.deep_equal(current, content) then
      vim.api.nvim_buf_set_lines(mirror.bufnr, 0, -1, false, content)
      vim.bo[mirror.bufnr].modified = false
      vim.fn.writefile(content, path)
    end
    mirror.block = block
    return mirror.bufnr
  end

  local m = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(m, path)
  vim.api.nvim_buf_set_lines(m, 0, -1, false, content)
  vim.bo[m].buftype = "nofile"
  vim.bo[m].bufhidden = "hide"
  vim.bo[m].swapfile = false
  vim.bo[m].undolevels = -1
  vim.bo[m].filetype = "c"
  vim.bo[m].modified = false
  vim.fn.writefile(content, path)
  mirror_state[m] = { source = bufnr, block = block, name = block.name }
  st.mirrors[block.name] = { bufnr = m, block = block, path = path }
  return m
end

local function forget(bufnr)
  local st = source_state[bufnr]
  if not st then
    return
  end
  for _, mirror in pairs(st.mirrors or {}) do
    if vim.api.nvim_buf_is_valid(mirror.bufnr) then
      mirror_state[mirror.bufnr] = nil
      pcall(vim.api.nvim_buf_delete, mirror.bufnr, { force = true })
    end
  end
  source_state[bufnr] = nil
end

--------------------------------------------------------------------------------
-- Cliente clangd
--------------------------------------------------------------------------------

local function clangd_cmd()
  local c = cfg()
  local a = type(c.antiquus) == "table" and c.antiquus or {}
  local cmd = a.cmd or { "clangd" }
  if type(cmd) == "string" then
    cmd = { cmd }
  end
  return cmd
end

--- ¿Está activado en la configuración?
function M.enabled()
  local a = type(cfg().antiquus) == "table" and cfg().antiquus or {}
  return a.enabled ~= false
end

function M.available()
  local c = cfg()
  local a = type(c.antiquus) == "table" and c.antiquus or {}
  if a.enabled == false then
    return false
  end
  return vim.fn.executable(clangd_cmd()[1]) == 1
end

function M.client()
  if client_id and vim.lsp.get_client_by_id(client_id) then
    return vim.lsp.get_client_by_id(client_id)
  end
  return nil
end

--- Arranca clangd sobre el primer espejo y adjunta el resto.
local function ensure_client(bufnr, mirror)
  if M.client() then
    return M.client()
  end
  local root = require("pengus.lsp").root_for(bufnr) or vim.fn.getcwd()
  local lsp = require("pengus.lsp")
  local caps = lsp.make_capabilities()
  local ok, id = pcall(vim.lsp.start, {
    name = "clangd-antiquus",
    cmd = clangd_cmd(),
    root_dir = root,
    capabilities = caps,
    init_options = { clangdFileStatus = true },
    flags = { debounce_text_changes = 150 },
    handlers = {
      ["textDocument/publishDiagnostics"] = function(_, result, ctx)
        M.on_diagnostics(result, ctx)
      end,
      ["window/workDoneProgress/create"] = function(_, result, ctx)
        pcall(function()
          ctx.client:notify("window/workDoneProgress/create", result)
        end)
      end,
    },
  }, { bufnr = mirror })
  if not ok or not id then
    return nil
  end
  client_id = id
  client_root = root
  return vim.lsp.get_client_by_id(id)
end

--- Sincroniza los espejos del buffer y arranca clangd si hace falta.
function M.ensure(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not M.available() then
    return nil
  end
  local blocks = M.blocks(bufnr)
  if #blocks == 0 then
    return nil
  end
  local st = source_state[bufnr] or {}
  source_state[bufnr] = st
  st.mirrors = st.mirrors or {}

  -- Reutiliza el cliente si el proyecto no cambió; si cambió, se reinicia.
  local client = M.client()
  if client and client_root and client_root ~= (require("pengus.lsp").root_for(bufnr) or client_root) then
    M.restart()
    client = nil
  end

  local first
  for _, block in ipairs(blocks) do
    local mirror = sync_mirror(bufnr, block)
    first = first or mirror
    local cl = M.client()
    if cl and not cl.attached_buffers[mirror] then
      pcall(vim.lsp.buf_attach_client, mirror, cl.id)
    end
  end
  if not M.client() and first then
    ensure_client(bufnr, first)
    for _, block in ipairs(blocks) do
      local mirror = st.mirrors[block.name]
      if mirror then
        local cl = M.client()
        if cl and not cl.attached_buffers[mirror.bufnr] then
          pcall(vim.lsp.buf_attach_client, mirror.bufnr, cl.id)
        end
      end
    end
  end
  return M.client()
end

function M.stop()
  if client_id then
    pcall(vim.lsp.stop_client, client_id)
  end
  client_id = nil
  client_root = nil
end

function M.restart()
  M.stop()
  local bufnr = vim.api.nvim_get_current_buf()
  if vim.bo[bufnr].filetype == "pengus" then
    forget(bufnr)
    vim.defer_fn(function()
      M.ensure(bufnr)
    end, 100)
  end
end

--------------------------------------------------------------------------------
-- Diagnósticos
--------------------------------------------------------------------------------

--- Traduce y publica los diagnósticos de un espejo en el buffer de origen.
function M.on_diagnostics(result, ctx)
  ns = ns or vim.api.nvim_create_namespace("pengus.antiquus")
  local client = ctx and ctx.client
  local mirror_uri = result and result.uri
  if not mirror_uri then
    return
  end
  local mirror_buf = vim.uri_to_bufnr(mirror_uri)
  local info = mirror_buf and mirror_state[mirror_buf]
  if not info then
    return
  end
  local source = info.source
  if not vim.api.nvim_buf_is_valid(source) then
    return
  end

  local mapped = {}
  for _, d in ipairs(result.diagnostics or {}) do
    local block = info.block
    local line = block.body_start - 1 + (d.range.start.line - block.offset)
    local line_end = block.body_start - 1 + (d.range["end"].line - block.offset)
    table.insert(mapped, {
      lnum = line,
      col = d.range.start.character,
      end_lnum = line_end,
      end_col = d.range["end"].character,
      message = d.message,
      severity = d.severity,
      source = "clangd (antiquus)",
      code = d.code,
    })
  end
  vim.diagnostic.set(ns, source, mapped)
end

--------------------------------------------------------------------------------
-- Peticiones traducidas
--------------------------------------------------------------------------------

local function mirror_for(bufnr, block)
  local st = source_state[bufnr]
  return st and st.mirrors and st.mirrors[block.name]
end

local function request_pos(bufnr, block, method, rel, timeout)
  local cl = M.ensure(bufnr)
  if not cl then
    return nil
  end
  local mirror = mirror_for(bufnr, block)
  if not mirror then
    return nil
  end
  local payload = {
    textDocument = { uri = vim.uri_from_bufnr(mirror.bufnr) },
    -- El espejo envuelve el cuerpo en una función: hay que sumar el offset.
    position = { line = rel.line + (mirror.block.offset or 0), character = rel.character },
  }
  local res = cl:request_sync(method, payload, timeout or 1500)
  if type(res) ~= "table" or res.err then
    return nil
  end
  return res.result
end

local function to_lines(contents)
  local out = {}
  local function add(v)
    if type(v) == "string" then
      vim.list_extend(out, vim.split(v, "\n", { plain = true }))
    elseif type(v) == "table" then
      if v.value then
        add(v.value)
      elseif v.language then
        vim.list_extend(out, { "```" .. v.language, v.value, "```" })
      elseif v.kind and v.value then
        add(v.value)
      else
        for _, item in ipairs(v) do
          add(item)
        end
      end
    end
  end
  add(contents)
  while #out > 0 and out[#out]:match("^%s*$") do
    table.remove(out)
  end
  return out
end

--- Hover del C en un cuerpo `antiquus`.
function M.hover(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block, rel = M.context(bufnr)
  if not block then
    return false
  end
  if not M.available() then
    notify("clangd no está en el PATH: no hay LSP para el C de `antiquus`", vim.log.levels.WARN)
    return false
  end
  local res = request_pos(bufnr, block, "textDocument/hover", rel)
  if not res or not res.contents then
    notify("clangd: sin información en esta posición", vim.log.levels.INFO)
    return false
  end
  local lines = to_lines(res.contents)
  if #lines == 0 then
    return false
  end
  vim.lsp.util.open_floating_preview(lines, "markdown", {
    border = "rounded",
    title = (" C en antiquus %s "):format(block.name),
    max_width = 100,
  })
  return true
end

--- Firma de la función C bajo el cursor.
function M.signature_help(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block, rel = M.context(bufnr)
  if not block then
    return false
  end
  local res = request_pos(bufnr, block, "textDocument/signatureHelp", rel)
  if not res or not res.signatures or #res.signatures == 0 then
    return false
  end
  local lines = {}
  local active = (res.activeSignature or 0) + 1
  for i, sig in ipairs(res.signatures) do
    local mark = i == active and "-> " or "   "
    local params = {}
    for _, p in ipairs(sig.parameters or {}) do
      table.insert(params, p.label)
    end
    table.insert(lines, mark .. (sig.label or ""))
    if #params > 0 then
      table.insert(lines, "    " .. table.concat(params, ", "))
    end
    if i == active and res.activeParameter and sig.parameters then
      table.insert(lines, ("    (parámetro %d)"):format(res.activeParameter + 1))
    end
  end
  vim.lsp.util.open_floating_preview(lines, "markdown", {
    border = "rounded",
    title = (" C en antiquus %s "):format(block.name),
    max_width = 100,
  })
  return true
end

--- Definición del símbolo C bajo el cursor.
function M.definition(bufnr, kind)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block, rel = M.context(bufnr)
  if not block then
    return false
  end
  local method = kind == "references" and "textDocument/references" or "textDocument/definition"
  local function do_request()
    local cl = M.ensure(bufnr)
    if not cl then
      return nil
    end
    local mirror = mirror_for(bufnr, block)
    local payload = {
      textDocument = { uri = vim.uri_from_bufnr(mirror.bufnr) },
      position = { line = rel.line + (mirror.block.offset or 0), character = rel.character },
    }
    if kind == "references" then
      payload.context = { includeDeclaration = true }
    end
    local res = cl:request_sync(method, payload, 1500)
    if type(res) ~= "table" or res.err then
      return nil
    end
    return res.result
  end
  local result = do_request()
  if not result or vim.tbl_isempty(result) then
    notify("clangd: sin resultados", vim.log.levels.INFO)
    return false
  end
  if kind == "references" then
    M.seed_references(result, bufnr)
    return true
  end
  local item = type(result) == "table" and (result[1] or result) or nil
  if not item then
    return false
  end
  return M.open_mirror_location(item)
end

--- Abre la posición de un Location de clangd en el buffer de origen.
function M.open_mirror_location(item)
  local uri = item.uri or (item.targetUri)
  local range = item.range or (item.targetSelectionRange or item.targetRange)
  if not uri or not range then
    return false
  end
  local mirror_buf = vim.uri_to_bufnr(uri)
  local info = mirror_buf and mirror_state[mirror_buf]
  if info then
    local source = info.source
    local line = info.block.body_start + (range.start.line - info.block.offset)
    local col = range.start.character
    vim.cmd("normal! m'")
    pcall(function()
      vim.api.nvim_win_set_buf(0, source)
      vim.api.nvim_win_set_cursor(0, { line, col })
    end)
    return true
  end
  -- Fichero C real: se abre tal cual.
  pcall(vim.cmd, "edit " .. vim.fn.fnameescape(vim.uri_to_fname(uri)))
  pcall(vim.api.nvim_win_set_cursor, 0, { range.start.line + 1, range.start.character })
  return true
end

function M.seed_references(result, source)
  local items = {}
  for _, loc in ipairs(result) do
    local uri = loc.uri
    local mirror_buf = vim.uri_to_bufnr(uri)
    local info = mirror_buf and mirror_state[mirror_buf]
    local line = loc.range.start.line + 1
    local col = loc.range.start.character
    if info then
      line = info.block.body_start + (loc.range.start.line - info.block.offset)
    end
    table.insert(items, {
      bufnr = info and info.source or vim.fn.bufadd(vim.uri_to_fname(uri)),
      lnum = line,
      col = col,
      text = loc.range.start.line .. ": " .. (vim.fn.getline(line) or ""),
    })
  end
  vim.fn.setqflist(items, "r")
  vim.cmd("copen")
end

--- Renombrado de un símbolo C (aplica los cambios al buffer de origen).
function M.rename(bufnr, new_name)
  if type(bufnr) == "string" then
    bufnr, new_name = vim.api.nvim_get_current_buf(), bufnr
  end
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block, rel = M.context(bufnr)
  if not block then
    return false
  end
  local cl = M.ensure(bufnr)
  if not cl then
    return false
  end
  local mirror = mirror_for(bufnr, block)
  local response = cl:request_sync("textDocument/rename", {
    textDocument = { uri = vim.uri_from_bufnr(mirror.bufnr) },
    position = { line = rel.line + (mirror.block.offset or 0), character = rel.character },
    newName = new_name,
  }, 2000)
  local edit = type(response) == "table" and not response.err and response.result or nil
  if not edit then
    return false
  end
  local changes = {}
  for _, change in ipairs(edit.documentChanges or {}) do
    local uri = change.textDocument and change.textDocument.uri
    if uri then
      changes[uri] = change.edits or {}
    end
  end
  for uri, edits in pairs(edit.changes or {}) do
    changes[uri] = edits
  end
  local applied = false
  for uri, edits in pairs(changes) do
    local mb = vim.uri_to_bufnr(uri)
    local info = mb and mirror_state[mb]
    if not info then
      -- Edición en un fichero C de verdad: se aplica tal cual.
      local ok = pcall(vim.lsp.util.apply_text_edits, edits, mb, "utf-16")
      applied = applied or ok
    else
      local mapped = {}
      for _, te in ipairs(edits) do
        table.insert(mapped, {
          range = {
            start = { line = info.block.body_start + te.range.start.line - 2, character = te.range.start.character },
            ["end"] = {
              line = info.block.body_start + te.range["end"].line - 2,
              character = te.range["end"].character,
            },
          },
          newText = te.newText,
        })
      end
      table.sort(mapped, function(a, b)
        if a.range.start.line ~= b.range.start.line then
          return a.range.start.line > b.range.start.line
        end
        return a.range.start.character > b.range.start.character
      end)
      local ok = pcall(vim.lsp.util.apply_text_edits, mapped, info.source, "utf-16")
      applied = applied or ok
    end
  end
  return applied
end

--------------------------------------------------------------------------------
-- Autocompletado (fuente para blink.cmp y omnifunc de respaldo)
--------------------------------------------------------------------------------

--- Elementos de completado de clangd para la posición actual.
-- Devuelve una lista con `label`, `kind`, `detail`, `documentation` y `textEdit`.
function M.completion_items(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block, rel = M.context(bufnr)
  if not block or not M.available() then
    return {}
  end
  local res = request_pos(bufnr, block, "textDocument/completion", rel, 1200)
  if not res then
    return {}
  end
  local items = res.items or res
  if type(items) ~= "table" then
    return {}
  end
  local out = {}
  for _, item in ipairs(items) do
    local text = item.textEdit and item.textEdit.newText or item.insertText or item.label
    table.insert(out, {
      label = item.label,
      kind = item.kind,
      detail = item.detail,
      documentation = type(item.documentation) == "table" and item.documentation.value or item.documentation,
      text = text,
      sortText = item.sortText,
    })
  end
  return out
end

--- omnifunc: usa clangd dentro de un `antiquus` y el LSP de PenguScript fuera.
function M.omnifunc(findstart, base)
  local bufnr = vim.api.nvim_get_current_buf()
  local block = M.context(bufnr)
  if findstart == 1 then
    if not block then
      return -3
    end
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local start = col
    while start > 0 and line:sub(start, start):match("[%w_]") do
      start = start - 1
    end
    return start
  end
  local items = M.completion_items(bufnr)
  local out = {}
  for _, item in ipairs(items) do
    if base == "" or item.label:lower():find(base:lower(), 1, true) then
      table.insert(out, {
        word = item.label,
        abbr = item.label,
        menu = item.detail and ("[antiquus] " .. item.detail) or "[antiquus]",
        kind = "f",
      })
    end
  end
  return out
end

--------------------------------------------------------------------------------
-- blink.cmp
--------------------------------------------------------------------------------

--- Registra la fuente de completado `antiquus` en blink.cmp.
-- Se ejecuta al cargar blink (LazyVim lo hace en `InsertEnter`), así que la
-- configuración ya existe cuando se aplica el parche.
function M.patch_blink()
  local a = type(cfg().antiquus) == "table" and cfg().antiquus or {}
  if a.blink == false then
    return false
  end
  local ok, config = pcall(require, "blink.cmp.config")
  if not ok or type(config) ~= "table" then
    return false
  end
  config.sources = config.sources or {}
  config.sources.providers = config.sources.providers or {}
  config.sources.providers.antiquus = {
    name = "antiquus",
    module = "pengus.blink_antiquus",
    score_offset = 60,
    opts = {},
  }
  local per_ft = config.sources.per_filetype or {}
  local entry = per_ft.pengus
  if entry == nil then
    entry = { inherit_defaults = true }
    per_ft.pengus = entry
  elseif type(entry) == "table" and entry.inherit_defaults == nil then
    entry.inherit_defaults = true
  end
  if type(entry) == "table" then
    local has = false
    for _, name in ipairs(entry) do
      if name == "antiquus" then
        has = true
      end
    end
    if not has then
      table.insert(entry, "antiquus")
    end
  end
  config.sources.per_filetype = per_ft
  return true
end

--------------------------------------------------------------------------------
-- Instalación
--------------------------------------------------------------------------------

--- Configura autocmds: sincroniza espejos y arranca clangd al abrir un bloque.
function M.setup(c)
  c = c or cfg()
  local a = type(c.antiquus) == "table" and c.antiquus or {}
  if a.enabled == false then
    return
  end
  augroup = vim.api.nvim_create_augroup("pengus_antiquus", { clear = true })

  local function sync_debounced(bufnr)
    if timers[bufnr] then
      timers[bufnr]:stop()
    end
    timers[bufnr] = vim.uv.new_timer()
    if not timers[bufnr] then
      return
    end
    timers[bufnr]:start(300, 0, function()
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(bufnr) then
          M.ensure(bufnr)
        end
      end)
    end)
  end

  vim.api.nvim_create_autocmd("User", {
    group = augroup,
    pattern = "LazyLoad",
    callback = function(ev)
      if ev.data == "blink.cmp" then
        M.patch_blink()
      end
    end,
  })
  M.patch_blink()

  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "TextChanged", "InsertLeave" }, {
    group = augroup,
    pattern = "*.pengu,*.d.pengu,*.pengus",
    callback = function(ev)
      if not M.available() then
        return
      end
      if ev.event == "TextChanged" or ev.event == "InsertLeave" then
        sync_debounced(ev.buf)
      else
        M.ensure(ev.buf)
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = augroup,
    callback = function(ev)
      if timers[ev.buf] then
        timers[ev.buf]:stop()
        timers[ev.buf] = nil
      end
      forget(ev.buf)
    end,
  })
end

--- Estado para `:PenguLspInfo` / `:checkhealth`.
function M.status()
  local a = type(cfg().antiquus) == "table" and cfg().antiquus or {}
  return {
    enabled = a.enabled ~= false,
    clangd = clangd_cmd()[1],
    available = M.available(),
    client = M.client() and client_id or nil,
    root = client_root,
    blocks = #M.blocks(),
  }
end

return M
