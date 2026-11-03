--- pengus.commands
-- Implementación de los comandos del plugin. Todos giran alrededor del
-- toolchain unificado `psc` (PenguScript 0.21):
--
--   proyecto:  init, add, update, clean, doctor
--   build:     build, check, run, watch, expand, time, eval, test
--   calidad:   fmt, doc, bind, assets, benchmark, gc
--
-- Las funciones aceptan varargs (igual que `<f-args>` de Vim) o una única
-- tabla de argumentos cuando se llaman por la API Lua.
local M = {}

local config = require("pengus.config")
local util = require("pengus.util")

local function cfg()
  return config.get()
end

local function notify(msg, level)
  return util.notify(msg, level)
end

--- Normaliza los argumentos: variádicos o una sola tabla.
local function normalize_args(...)
  local n = select("#", ...)
  if n == 1 and type(select(1, ...)) == "table" then
    return select(1, ...)
  end
  local out = {}
  for i = 1, n do
    out[i] = select(i, ...)
  end
  return out
end

--- Añade `tail` al final de `head` (devuelve una lista nueva).
local function append(head, tail)
  local out = {}
  for _, v in ipairs(head or {}) do
    table.insert(out, v)
  end
  for _, v in ipairs(tail or {}) do
    table.insert(out, v)
  end
  return out
end

--- Argumentos por defecto configurados para un subcomando (`commands.<sub>`).
local function default_args(sub)
  local c = cfg()
  local entry = c.commands and c.commands[sub]
  return type(entry) == "table" and entry.args or nil
end

--- Directorio de trabajo según `commands.cwd` (project|buffer|cwd).
local function work_dir(bufnr)
  local c = cfg()
  local mode = (c.commands and c.commands.cwd) or "cwd"
  if mode == "project" then
    return require("pengus.lsp").find_root(bufnr)
  elseif mode == "buffer" then
    return util.buffer_dir(bufnr)
  end
  return vim.fn.getcwd()
end

--- Resuelve y valida el binario del toolchain; notifica y devuelve nil si falta.
local function get_bin()
  local c = cfg()
  local bin = util.resolve_bin(c)
  if not util.bin_available(bin) then
    notify(
      "Binario `" .. bin
        .. "` no encontrado. Instala PenguScript o configura vim.g.pengus_bin_path "
        .. "(o $PSC_BIN_PATH / $PENGU_BIN_PATH).",
      vim.log.levels.ERROR
    )
    return nil
  end
  return bin
end

--------------------------------------------------------------------------------
-- Ventana quickfix (con análisis de diagnósticos del compilador pengu)
--------------------------------------------------------------------------------

--- Parsea una línea de salida de psc para extraer archivo, línea, columna y mensaje.
local function parse_qf_line(l)
  if not l or l == "" then
    return nil
  end

  -- Diagnóstico de PenguScript: "   /ruta/archivo.pengu:8:5 [E0005] Mensaje de error"
  local file, lnum, col, code, msg = l:match("^%s*([^:\r\n]+):(%d+):(%d+)%s*%[([EW]%d+)%]%s*(.*)$")
  if file and lnum and col then
    local err_type = code and code:sub(1, 1) or "E"
    local text = ("[%s] %s"):format(code or "ERR", msg or "")
    return {
      filename = file,
      lnum = tonumber(lnum),
      col = tonumber(col),
      text = text,
      type = err_type,
    }
  end

  -- Error genérico de compilador C o toolchain: "archivo.c:8:5: error: Mensaje"
  local file2, lnum2, col2, msg2 = l:match("^%s*([^:\r\n]+):(%d+):(%d+):?%s*(.*)$")
  if file2 and lnum2 and col2 and tonumber(lnum2) and tonumber(col2) then
    local err_type = "E"
    if msg2:lower():match("^warn") then
      err_type = "W"
    end
    return {
      filename = file2,
      lnum = tonumber(lnum2),
      col = tonumber(col2),
      text = msg2 ~= "" and msg2 or l,
      type = err_type,
    }
  end

  return { text = l }
end

local function qf_items(lines)
  local items = {}
  for _, l in ipairs(lines or {}) do
    if l ~= "" then
      local item = parse_qf_line(l)
      if item then
        table.insert(items, item)
      end
    end
  end
  return items
end

local function set_qf(title, items)
  vim.fn.setqflist({}, " ", { title = title, items = items })
end

local function open_qf_if_any(items)
  if #items == 0 then
    return
  end
  vim.cmd("botright copen " .. math.max(2, math.min(#items, 10)))
end

--------------------------------------------------------------------------------
-- Salida de jobs en la quickfix
--------------------------------------------------------------------------------

--- Ejecuta un comando y vuelca su salida en la quickfix.
-- Con `opts.quiet` no abre la quickfix si el comando termina bien (útil para
-- comandos de acción como `init`, `add` o `clean`).
local function run_to_qf(title, cmd, dir, opts)
  opts = opts or {}
  local jid = util.job(cmd, {
    cwd = dir,
    on_exit = function(lines, code)
      local items = qf_items(lines)
      set_qf(title, items)
      if code == 0 then
        if #items > 0 and not opts.quiet then
          notify(("`%s` completado con %d aviso(s)."):format(title, #items), vim.log.levels.WARN)
          open_qf_if_any(items)
        elseif #items > 0 then
          notify(("`%s` completado."):format(title))
        else
          notify(("`%s` completado correctamente."):format(title))
        end
        return
      end
      open_qf_if_any(items)
      notify(("`%s` falló (código %d). Salida en la quickfix."):format(title, code), vim.log.levels.ERROR)
      if opts.on_fail then
        opts.on_fail(code)
      end
    end,
    on_error = function()
      notify(("No se pudo ejecutar `%s`."):format(title), vim.log.levels.ERROR)
    end,
  })
  if not jid then
    notify(("No se pudo lanzar `%s`."):format(title), vim.log.levels.ERROR)
  end
  return jid
end

--------------------------------------------------------------------------------
-- Salida de jobs en un buffer de solo lectura
--------------------------------------------------------------------------------

--- Ejecuta un comando y muestra su salida en un split nuevo (código C generado
-- por `psc expand`, documentación, bindings...). `filetype` ajusta el
-- resaltado del resultado.
local function run_to_scratch(title, cmd, dir, filetype)
  local jid = util.job(cmd, {
    cwd = dir,
    on_exit = function(lines, code)
      while #lines > 0 and lines[#lines] == "" do
        table.remove(lines)
      end
      if #lines == 0 then
        notify(("`%s` no produjo salida (código %d)."):format(title, code), vim.log.levels.WARN)
        return
      end
      vim.cmd("botright new")
      local buf = vim.api.nvim_get_current_buf()
      vim.bo[buf].buftype = "nofile"
      vim.bo[buf].bufhidden = "wipe"
      vim.bo[buf].swapfile = false
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      if filetype and filetype ~= "" then
        vim.bo[buf].filetype = filetype
      end
      pcall(vim.api.nvim_buf_set_name, buf, title)
      vim.bo[buf].modifiable = false
      notify(("`%s` completado (código %d)."):format(title, code))
    end,
  })
  if not jid then
    notify(("No se pudo lanzar `%s`."):format(title), vim.log.levels.ERROR)
  end
  return jid
end

--------------------------------------------------------------------------------
-- Terminal (run / watch)
--------------------------------------------------------------------------------

local function run_in_terminal(title, cmd, dir, opts)
  opts = opts or {}
  local split = opts.split or "botright"
  local size = math.max(3, opts.size or 15)
  local vertical = split == "vnew" or split == "vsplit" or split == "vertical"
  local position = (split == "topleft" or split == "leftabove") and "topleft" or "botright"

  -- Limpiar buffer previo con el mismo título para evitar colisión de nombres E95
  local existing = vim.fn.bufnr(title)
  if existing ~= -1 and vim.api.nvim_buf_is_valid(existing) then
    pcall(vim.api.nvim_buf_delete, existing, { force = true })
  end

  vim.cmd(position .. (vertical and " vnew" or " new"))
  vim.cmd((vertical and "vertical resize " or "resize ") .. size)

  local buf = vim.api.nvim_get_current_buf()
  pcall(vim.api.nvim_buf_set_name, buf, title)
  local pid = vim.fn.termopen(cmd, { cwd = dir })
  if pid == 0 then
    vim.cmd("bwipeout!")
    notify(("No se pudo abrir la terminal para `%s`."):format(title), vim.log.levels.ERROR)
    return
  end
  vim.cmd("startinsert")
  return pid
end

--------------------------------------------------------------------------------
-- :PenguBuild / :PenguCheck / :PenguTest / :PenguDoc / ...
--------------------------------------------------------------------------------

--- Ejecuta `psc <sub> [args...]` volcando la salida en la quickfix.
local function exec_qf(sub, title, opts, ...)
  local bin = get_bin()
  if not bin then
    return
  end
  local args = append(default_args(sub), normalize_args(...))
  local cmd = append({ bin, sub }, args)
  run_to_qf(title or ("psc " .. sub), cmd, work_dir(vim.api.nvim_get_current_buf()), opts)
end

--- Comandos de diagnóstico: la quickfix se abre si hay avisos o errores.
local function diag(sub, title, ...)
  exec_qf(sub, title, nil, ...)
end

--- Comandos de acción (escriben en disco): solo se abre la quickfix al fallar.
local function action(sub, title, ...)
  exec_qf(sub, title, { quiet = true }, ...)
end

function M.build(...)
  diag("build", "psc build", ...)
end

function M.check(...)
  diag("check", "psc check", ...)
end

function M.test(...)
  diag("test", "psc test", ...)
end

--- `psc test --watch`: ejecuta los tests de forma continua ante cambios
function M.test_watch(...)
  local c = cfg()
  local bin = get_bin()
  if not bin then
    return
  end
  local topts = (c.commands and c.commands.test) or {}
  local args = append(topts.args, normalize_args(...))
  if not vim.tbl_contains(args, "--watch") then
    table.insert(args, 1, "--watch")
  end
  local cmd = append({ bin, "test" }, args)
  return run_in_terminal("psc test --watch", cmd, work_dir(vim.api.nvim_get_current_buf()), topts)
end

function M.doc(...)
  action("doc", "psc doc", ...)
end

--- `psc bind [header]`: genera un binding `.d.pengu` desde una cabecera de C.
-- Si se llama sin argumentos sobre un archivo `.h`, detecta automáticamente el buffer
-- y abre el archivo `.d.pengu` generado en un split vertical.
function M.bind(...)
  local bin = get_bin()
  if not bin then
    return
  end
  local args = append(default_args("bind"), normalize_args(...))
  if #args == 0 then
    local cur_buf = vim.api.nvim_get_current_buf()
    local path = util.buffer_path(cur_buf)
    if path and (path:match("%.h$") or path:match("%.hpp$")) then
      args = { path }
    else
      notify("Uso: :PenguBind [cabecera.h] [--prefix PREFIX] [--output FILE]", vim.log.levels.WARN)
      return
    end
  end

  local header = args[1]
  local dir = work_dir(vim.api.nvim_get_current_buf())
  local cmd = append({ bin, "bind" }, args)
  notify(("Generando binding para `%s`…"):format(vim.fn.fnamemodify(header, ":t")))

  local jid = util.job(cmd, {
    cwd = dir,
    on_exit = function(lines, code)
      if code ~= 0 then
        local items = qf_items(lines)
        set_qf("psc bind", items)
        open_qf_if_any(items)
        notify(("`psc bind` falló (código %d). Salida en la quickfix."):format(code), vim.log.levels.ERROR)
        return
      end

      -- Localizar el archivo generado
      local out_file = nil
      for i, arg in ipairs(args) do
        if (arg == "--output" or arg == "-o") and args[i + 1] then
          out_file = args[i + 1]
          break
        end
      end
      if not out_file then
        out_file = header:gsub("%.h[pp]?$", "") .. ".d.pengu"
      end

      if vim.fn.filereadable(out_file) == 1 then
        notify(("Binding generado correctamente: `%s`"):format(vim.fn.fnamemodify(out_file, ":t")))
        vim.cmd("botright vsplit " .. vim.fn.fnameescape(out_file))
      else
        notify("`psc bind` completado con éxito.")
      end
    end,
    on_error = function()
      notify("No se pudo ejecutar `psc bind`.", vim.log.levels.ERROR)
    end,
  })
  return jid
end

function M.assets(...)
  diag("assets", "psc assets", ...)
end

function M.benchmark(...)
  diag("benchmark", "psc benchmark", ...)
end

function M.time(...)
  diag("time", "psc time", ...)
end

function M.doctor(...)
  diag("doctor", "psc doctor", ...)
end

function M.init(...)
  action("init", "psc init", ...)
end

function M.add(...)
  action("add", "psc add", ...)
end

function M.update(...)
  action("update", "psc update", ...)
end

function M.clean(...)
  action("clean", "psc clean", ...)
end

function M.gc(...)
  action("gc", "psc gc", ...)
end

--------------------------------------------------------------------------------
-- :PenguRun (terminal) y :PenguWatch
--------------------------------------------------------------------------------

function M.run(...)
  local c = cfg()
  local bin = get_bin()
  if not bin then
    return
  end
  local runopts = (c.commands and c.commands.run) or {}
  local args = append(runopts.args, normalize_args(...))
  local cmd = append({ bin, "run" }, args)
  return run_in_terminal("psc run", cmd, work_dir(vim.api.nvim_get_current_buf()), runopts)
end

--- `psc watch [script]`: recompila y reejecuta al cambiar cualquier fuente.
function M.watch(...)
  local c = cfg()
  local bin = get_bin()
  if not bin then
    return
  end
  local wopts = (c.commands and c.commands.watch) or {}
  local args = append(wopts.args, normalize_args(...))
  if #args == 0 then
    -- Sin argumentos, `watch` necesita un archivo: usa el buffer actual.
    local file = util.buffer_path(vim.api.nvim_get_current_buf())
    if file then
      args = { file }
    end
  end
  local cmd = append({ bin, "watch" }, args)
  return run_in_terminal("psc watch", cmd, work_dir(vim.api.nvim_get_current_buf()), wopts)
end

--- `psc expand FILE`: imprime el `bundle.c` generado en un split.
function M.expand(...)
  local bin = get_bin()
  if not bin then
    return
  end
  local args = append(default_args("expand"), normalize_args(...))
  if #args == 0 then
    local file = util.buffer_path(vim.api.nvim_get_current_buf())
    if not file then
      notify("El buffer actual no tiene archivo asociado.", vim.log.levels.ERROR)
      return
    end
    args = { file }
  end
  local cmd = append({ bin, "expand" }, args)
  return run_to_scratch("psc expand", cmd, work_dir(vim.api.nvim_get_current_buf()), "c")
end

--- `psc eval "EXPR"`: evalúa una expresión y notifica el resultado.
-- Acepta la expresión como varargs (`:PenguEval 10 + 32`) o como tabla.
function M.eval(...)
  local bin = get_bin()
  if not bin then
    return
  end
  local raw = normalize_args(...)
  if #raw == 0 then
    notify("Uso: :PenguEval <expresión>", vim.log.levels.WARN)
    return
  end
  local expr = table.concat(raw, " ")
  local cmd = append({ bin, "eval" }, append(default_args("eval"), { expr }))
  local out = vim.fn.system(cmd)
  local code = vim.v.shell_error
  out = (out or ""):gsub("%s+$", "")
  if code ~= 0 then
    notify(("`psc eval` falló (código %d): %s"):format(code, out), vim.log.levels.ERROR)
    return
  end
  notify("psc eval → " .. out)
  return out
end

--- `psc -V`: notifica la versión del toolchain.
function M.version()
  local bin = get_bin()
  if not bin then
    return
  end
  local out = vim.fn.system({ bin, "-V" })
  out = (out or ""):gsub("%s+$", "")
  if vim.v.shell_error ~= 0 then
    notify("No se pudo obtener la versión de `pengu`.", vim.log.levels.ERROR)
    return
  end
  notify(out)
  return out
end

--- Abre un buffer de solo lectura con `lines` y cierra con `q`.
local function show_scratch(name, lines)
  vim.cmd("botright new")
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  pcall(vim.api.nvim_buf_set_name, buf, name)
  vim.bo[buf].modifiable = false
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, desc = "Cerrar" })
  return buf
end

--- Muestra el estado del plugin y del LSP en un buffer de solo lectura.
-- Es la versión en texto de `:checkhealth pengus`.
function M.lsp_info()
  local lines = require("pengus.health").text()
  show_scratch("pengus://lsp-info", lines)
  return lines
end

--- `:PenguSnippets` → estado de los snippets; `:PenguSnippets install` copia
-- el catálogo a `stdpath("config")/snippets/pengus.json` (respaldo sin motor).
function M.snippets_report(arg)
  local sn = require("pengus.snippets")
  if arg == "install" then
    local ok, dest = sn.install()
    if ok then
      notify("Catálogo de snippets instalado en " .. dest)
    else
      notify("No se pudo instalar el catálogo: " .. tostring(dest), vim.log.levels.ERROR)
    end
    return ok
  end
  local st = sn.status()
  local lines = {
    "# Snippets de PenguScript",
    "",
    ("Catálogo: %s (%d entradas)"):format(st.catalog, st.catalog_entries),
    ("Snippets disponibles para `pengus`: %d"):format(st.count),
    ("Motor principal: %s"):format(st.top_provider or "ninguno"),
    "",
    "## Proveedores",
  }
  local names = {}
  for name in pairs(st.providers) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    lines[#lines + 1] = ("- %s → %s"):format(name, st.providers[name])
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "## Rutas de búsqueda"
  for _, p in ipairs(st.search_paths) do
    lines[#lines + 1] = "- " .. p
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "## Respaldo"
  lines[#lines + 1] = ("- %s (%s)"):format(
    st.fallback,
    vim.fn.filereadable(st.fallback) == 1 and "presente" or "ausente"
  )
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Ejecuta `:PenguSnippets install` para escribir la copia de respaldo."
  show_scratch("pengus://snippets", lines)
  return st
end

--------------------------------------------------------------------------------
-- :PenguFmt (a través de `psc fmt --stdin`)
--------------------------------------------------------------------------------

--- Formatea `lines` con `psc fmt --stdin`.
-- Devuelve la lista de líneas formateadas o `nil, error`.
local function fmt_via_stdin(bin, args, lines, timeout_ms)
  local cmd = append({ bin, "fmt", "--stdin" }, args)
  local input = table.concat(lines, "\n")
  if #lines > 0 then
    input = input .. "\n"
  end

  local stdout, stderr = {}, {}
  local jid = vim.fn.jobstart(cmd, {
    stdin = "pipe",
    on_stdout = function(_, data)
      for _, l in ipairs(data or {}) do
        stdout[#stdout + 1] = l
      end
    end,
    on_stderr = function(_, data)
      for _, l in ipairs(data or {}) do
        stderr[#stderr + 1] = l
      end
    end,
  })
  if jid <= 0 then
    return nil, "No se pudo ejecutar `psc fmt`."
  end
  vim.fn.chansend(jid, input)
  vim.fn.chanclose(jid, "stdin")

  local code = vim.fn.jobwait({ jid }, timeout_ms or -1)[1]
  if code == -1 then
    pcall(vim.fn.jobstop, jid)
    return nil, "`psc fmt` excedió el tiempo de espera."
  end

  local function trim_tail(list)
    while #list > 0 and list[#list] == "" do
      table.remove(list)
    end
  end
  trim_tail(stdout)
  trim_tail(stderr)

  if code ~= 0 then
    local detail = #stderr > 0 and table.concat(stderr, "\n") or table.concat(stdout, "\n")
    return nil, ("`psc fmt` falló (código %d). %s"):format(code, detail)
  end
  return stdout
end

--- Sustituye únicamente el rango modificado en `bufnr` conservando marcas,
-- folds y la vista. Es especialmente importante en archivos de miles de líneas
-- para evitar re-renderizados costosos.
local function replace_buffer(bufnr, new_lines)
  local old_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  if vim.deep_equal(old_lines, new_lines) then
    return true
  end

  local win = vim.api.nvim_get_current_win()
  local shown = vim.api.nvim_win_get_buf(win) == bufnr
  local view = shown and vim.fn.winsaveview() or nil

  local start_idx = 1
  local old_len = #old_lines
  local new_len = #new_lines
  while start_idx <= old_len and start_idx <= new_len and old_lines[start_idx] == new_lines[start_idx] do
    start_idx = start_idx + 1
  end

  local old_end = old_len
  local new_end = new_len
  while old_end >= start_idx and new_end >= start_idx and old_lines[old_end] == new_lines[new_end] do
    old_end = old_end - 1
    new_end = new_end - 1
  end

  local replacement = {}
  for i = start_idx, new_end do
    table.insert(replacement, new_lines[i])
  end

  local ok = pcall(vim.api.nvim_buf_call, bufnr, function()
    pcall(vim.cmd, "silent undojoin")
    vim.api.nvim_buf_set_lines(bufnr, start_idx - 1, old_end, false, replacement)
    vim.bo[bufnr].modified = true
  end)

  if ok and view then
    vim.fn.winrestview(view)
  end
  return ok
end

function M.format(...)
  local buf = vim.api.nvim_get_current_buf()
  local bin = get_bin()
  if not bin then
    return
  end
  local args = append(default_args("fmt"), normalize_args(...))
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local formatted, err = fmt_via_stdin(bin, args, lines, -1)
  if not formatted then
    notify(err, vim.log.levels.ERROR)
    return
  end
  if vim.deep_equal(formatted, lines) then
    notify("El archivo ya estaba formateado.")
    return
  end
  replace_buffer(buf, formatted)
  notify("Archivo formateado con `psc fmt`.")
end

--------------------------------------------------------------------------------
-- Formateo al guardar (format_on_save)
--------------------------------------------------------------------------------

local formatting_save = false

--- Formatea el buffer durante BufWritePre. Usa `psc fmt --stdin`, así que
-- funciona con cambios sin guardar y nunca toca el archivo en disco.
function M._format_on_save(bufnr)
  if formatting_save then
    return
  end
  local c = cfg()
  if not c.format_on_save then
    return
  end
  if vim.bo[bufnr].filetype ~= "pengus" then
    return
  end
  local bin = get_bin()
  if not bin then
    return
  end

  local fos_args = type(c.format_on_save) == "table" and (c.format_on_save.args or {}) or {}
  local args = append(default_args("fmt"), fos_args)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  formatting_save = true
  local formatted, err = fmt_via_stdin(bin, args, lines, c.format_on_save_timeout or 30000)
  formatting_save = false

  if not formatted then
    util.notify_once("fmt-on-save-error", err or "`psc fmt` falló al formatear en el guardado.", vim.log.levels.ERROR)
    return
  end
  if vim.deep_equal(formatted, lines) then
    return
  end
  replace_buffer(bufnr, formatted)
  notify("Formateado con `psc fmt` antes de guardar.")
end

--------------------------------------------------------------------------------
-- setup(): autocomandos
--------------------------------------------------------------------------------

function M.setup()
  local c = cfg()
  local group = vim.api.nvim_create_augroup("pengus_commands", { clear = true })
  if c.format_on_save then
    vim.api.nvim_create_autocmd("BufWritePre", {
      group = group,
      pattern = { "*.pengu", "*.d.pengu" },
      callback = function(args)
        M._format_on_save(args.buf)
      end,
    })
  end
  return M
end

return M
