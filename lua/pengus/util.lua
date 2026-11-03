--- pengus.util
-- Utilidades internas compartidas: notificaciones, resolución del binario,
-- búsqueda de la raíz del proyecto, ejecución de trabajos y lectura/escritura
-- de archivos. No forma parte de la API pública del plugin.
local M = {}

local uv = vim.uv or vim.loop -- vim.uv existe desde 0.10; vim.loop en 0.8/0.9
local is_win = vim.fn.has("win32") == 1

M.is_win = is_win

--------------------------------------------------------------------------------
-- Notificaciones
--------------------------------------------------------------------------------

local function notify_raw(msg, level)
  vim.notify("[pengus] " .. msg, level, { title = "PenguScript" })
end

--- Notifica si la configuración lo permite.
function M.notify(msg, level)
  local cfg = require("pengus.config").get()
  if cfg.notify == false then
    return
  end
  notify_raw(msg, level or vim.log.levels.INFO)
end

--- Notifica una única vez por `key` (evita repetir avisos de binario ausente).
local notified_keys = {}

function M.notify_once(key, msg, level)
  if notified_keys[key] then
    return
  end
  notified_keys[key] = true
  M.notify(msg, level or vim.log.levels.WARN)
end

--------------------------------------------------------------------------------
-- Binario del toolchain (`psc`)
--------------------------------------------------------------------------------

local function path_exists(p)
  return uv.fs_stat(p) ~= nil
end

--- Resuelve la ruta efectiva del binario del toolchain.
-- Orden de preferencia (el primero disponible gana):
--   1. cfg.bin_path (configuración del plugin)
--   2. vim.g.pengus_bin_path / vim.g.psc_bin_path
--   3. $PSC_BIN_PATH (nombre actual del toolchain)
--   4. $PENGU_BIN_PATH (compatibilidad con versiones anteriores)
--   5. "psc" en $PATH (nombre actual)
--   6. "pengu" en $PATH (compatibilidad)
function M.resolve_bin(cfg)
  cfg = cfg or require("pengus.config").get()
  local candidates = {}
  local function add(v)
    if type(v) == "string" and v ~= "" then
      table.insert(candidates, v)
    end
  end
  add(cfg.bin_path)
  add(vim.g.pengus_bin_path)
  add(vim.g.psc_bin_path)
  add(vim.env.PSC_BIN_PATH)
  add(vim.env.PENGU_BIN_PATH)
  add("psc")
  add("pengu")
  if #candidates == 0 then
    candidates = { "psc" }
  end
  for _, cand in ipairs(candidates) do
    local bin = vim.fn.expand(cand)
    if is_win and not bin:match("%.([%w]+)$") then
      if not M.bin_available(bin) and M.bin_available(bin .. ".exe") then
        bin = bin .. ".exe"
      end
    end
    if M.bin_available(bin) then
      return bin
    end
  end
  -- Ninguno disponible: devolvemos el primero para que el mensaje de error
  -- nombre el binario recomendado y no una ruta vacía.
  return vim.fn.expand(candidates[1])
end

--- Lista ordenada de fuentes de las que se puede resolver el binario.
-- Se usa en mensajes de error y en `:checkhealth pengus`.
function M.bin_sources(cfg)
  cfg = cfg or require("pengus.config").get()
  local out = {}
  local function add(label, v)
    if type(v) == "string" and v ~= "" then
      table.insert(out, ("%s=%s"):format(label, v))
    end
  end
  add("config.bin_path", cfg.bin_path)
  add("vim.g.pengus_bin_path", vim.g.pengus_bin_path)
  add("vim.g.psc_bin_path", vim.g.psc_bin_path)
  add("$PSC_BIN_PATH", vim.env.PSC_BIN_PATH)
  add("$PENGU_BIN_PATH", vim.env.PENGU_BIN_PATH)
  table.insert(out, "PATH:psc")
  table.insert(out, "PATH:pengu")
  return out
end

--- ¿Existe el binario indicado (ruta absoluta o ejecutable en el PATH)?
function M.bin_available(bin)
  if not bin or bin == "" then
    return false
  end
  if bin:find("[/\\]") then
    return path_exists(bin)
  end
  if vim.fn.executable(bin) == 1 then
    return true
  end
  if is_win then
    return vim.fn.executable(bin .. ".exe") == 1
  end
  return false
end

--------------------------------------------------------------------------------
-- Rutas y raíz del proyecto
--------------------------------------------------------------------------------

local function join(dir, name)
  if dir:sub(-1) == "/" or dir:sub(-1) == "\\" then
    return dir .. name
  end
  return dir .. "/" .. name
end

--- Busca `markers` hacia arriba desde el directorio de `fname`.
-- Devuelve el directorio que contiene el primer marcador encontrado o nil.
function M.root_pattern(fname, markers)
  markers = markers or {}
  if #markers == 0 then
    return nil
  end
  local dir = vim.fn.fnamemodify(fname, ":p:h")
  if dir == "" or vim.fn.isdirectory(dir) == 0 then
    dir = uv.cwd()
  end
  if not dir then
    return nil
  end
  local steps = 0
  while true do
    for _, m in ipairs(markers) do
      if path_exists(join(dir, m)) then
        return dir
      end
    end
    local parent = vim.fn.fnamemodify(dir, ":h")
    if parent == dir then
      break -- llegamos a la raíz del sistema de archivos
    end
    dir = parent
    steps = steps + 1
    if steps > 100 then
      break
    end
  end
  return nil
end

--- Directorio del buffer (o el cwd si el buffer no tiene nombre).
function M.buffer_dir(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name ~= "" then
    return vim.fn.fnamemodify(name, ":p:h")
  end
  return uv.cwd() or vim.fn.getcwd()
end

--- Devuelve la ruta absoluta del buffer o nil.
function M.buffer_path(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then
    return nil
  end
  return vim.fn.fnamemodify(name, ":p")
end

--------------------------------------------------------------------------------
-- Archivos
--------------------------------------------------------------------------------

--- Lee un archivo y devuelve sus líneas (sin el separador de fin de línea).
-- Devuelve nil si no se puede leer. Normaliza CRLF.
function M.read_file_lines(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  content = content:gsub("\r\n", "\n"):gsub("\r", "\n")
  local lines = vim.split(content, "\n")
  if lines[#lines] == "" then
    lines[#lines] = nil -- quitar la línea vacía que deja el \n final
  end
  return lines
end

--- Escribe `lines` en un archivo (unión con \n). Devuelve true/false.
function M.write_file_lines(path, lines)
  local content = table.concat(lines, "\n")
  if #lines > 0 then
    content = content .. "\n"
  end
  local f = io.open(path, "wb")
  if not f then
    return false
  end
  f:write(content)
  f:close()
  return true
end

--------------------------------------------------------------------------------
-- Ejecución de trabajos
--------------------------------------------------------------------------------

--- Ejecuta `cmd` (lista) recogiendo stdout+stderr en `lines`.
-- Devuelve el job id (nil si no pudo arrancar). `on_exit(lines, code)` se
-- invoca al terminar; `on_error(job_id)` si el arranque falló.
function M.job(cmd, opts)
  opts = opts or {}
  local lines = {}
  local function collect(_, data)
    if not data then
      return
    end
    for _, l in ipairs(data) do
      if l ~= "" then
        table.insert(lines, l)
      end
    end
  end
  local jobopts = {
    cwd = opts.cwd,
    env = opts.env,
    on_stdout = collect,
    on_stderr = collect,
    on_exit = function(job_id, code)
      if opts.on_exit then
        opts.on_exit(lines, code, job_id)
      end
    end,
  }
  local jid = vim.fn.jobstart(cmd, jobopts)
  if jid <= 0 then
    if opts.on_error then
      opts.on_error(jid)
    end
    return nil
  end
  return jid
end

--- Espera (bloqueando el flujo) a que termine un job.
-- Devuelve el código de salida; -1 si expiró el timeout.
function M.job_wait(jid, timeout_ms)
  local res = vim.fn.jobwait({ jid }, timeout_ms or 30000)
  return res[1]
end

--- Ejecuta `cmd` de forma síncrona y devuelve stdout+stderr combinados.
-- `nil` si el proceso no pudo arrancar. Pensado para diagnósticos
-- (`psc version`), nunca para comandos interactivos.
function M.capture(cmd, timeout_ms)
  local lines = {}
  local jid = vim.fn.jobstart(cmd, {
    stdout_buffered = true,
    stderr_buffered = true,
    on_stdout = function(_, data)
      for _, l in ipairs(data or {}) do
        lines[#lines + 1] = l
      end
    end,
    on_stderr = function(_, data)
      for _, l in ipairs(data or {}) do
        lines[#lines + 1] = l
      end
    end,
  })
  if jid <= 0 then
    return nil
  end
  vim.fn.jobwait({ jid }, timeout_ms or 5000)
  return table.concat(lines, "\n")
end

return M
