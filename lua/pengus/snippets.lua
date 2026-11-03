--- pengus.snippets
-- Integración de los snippets de PenguScript (`snippets/pengus.json`, formato
-- VS Code) con el motor de snippets que esté disponible.
--
-- `snippets/pengus.json` es la **única fuente de verdad**, compartida con la
-- extensión de VS Code. Este módulo no redefine el catálogo, sólo lo conecta:
--
--   1. **blink.cmp (recomendado, el que usa LazyVim).** Su proveedor de
--      snippets con preset `default` sólo escanea `stdpath("config")/snippets`
--      y los paquetes `friendly-snippets`; nunca la raíz de un plugin. Aquí se
--      añade la raíz de este plugin a `search_paths` del registro, tanto si el
--      proveedor ya se creó como si se crea después.
--
--   2. **LuaSnip (vía oficial).** `luasnip.loaders.from_vscode.lazy_load`
--      respeta el `package.json` del plugin y aplica la semántica completa de
--      VS Code (placeholders, mirrors, choices, escapes, indentación). Como
--      con lazy.nvim LuaSnip puede cargarse *después* que este plugin, el
--      registro se reintenta en `User LazyLoad` (data "luasnip").
--
--   3. **Respaldo sin motor.** `:PenguSnippets install` copia el catálogo a
--      `stdpath("config")/snippets/pengus.json`, que es la ruta que escanea
--      blink por defecto y también `vim.snippet` con el preset "default".
--
-- El módulo es idempotente: `setup()` puede llamarse varias veces.
local M = {}

--- Estado de cada proveedor: { ok = bool, detail = string }
local state = {
  blink = { ok = false, detail = "no cargado" },
  luasnip = { ok = false, detail = "no cargado" },
  fallback = { ok = false, detail = "no instalado" },
}

--- Ruta raíz del plugin (este archivo vive en lua/pengus/snippets.lua).
local function get_plugin_root()
  local src = debug.getinfo(1, "S").source
  if src:sub(1, 1) == "@" then
    src = src:sub(2)
  end
  return vim.fn.fnamemodify(src, ":h:h:h")
end

M.plugin_root = get_plugin_root

--- Ruta del catálogo de snippets del plugin.
local function catalog_path()
  return get_plugin_root() .. "/snippets/pengus.json"
end

--- Ruta de la copia de respaldo en la configuración del usuario.
local function fallback_path()
  return vim.fn.stdpath("config") .. "/snippets/pengus.json"
end

--- Lee y decodifica el catálogo. Devuelve nil si no se puede.
local function read_catalog(path)
  path = path or catalog_path()
  if vim.fn.filereadable(path) ~= 1 then
    return nil
  end
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= "table" then
    return nil
  end
  return data
end

--- Número de snippets del catálogo del plugin.
function M.catalog_count()
  local data = read_catalog()
  if not data then
    return 0
  end
  local n = 0
  for _, spec in pairs(data) do
    if type(spec) == "table" and spec.prefix then
      n = n + 1
    end
  end
  return n
end

--------------------------------------------------------------------------------
-- blink.cmp
--------------------------------------------------------------------------------

--- Añade `root` a `search_paths` de un registro de blink.
local function add_path_to_registry(reg, root)
  if type(reg) ~= "table" or type(reg.config) ~= "table" then
    return false
  end
  local paths = reg.config.search_paths or {}
  if vim.tbl_contains(paths, root) then
    return false
  end
  table.insert(paths, root)
  reg.config.search_paths = paths
  return true
end

--- Añade la raíz del plugin al proveedor de snippets de blink ya creado.
-- Devuelve true si había un proveedor vivo y se parcheó.
local function patch_live_blink_provider(root)
  local ok_lib, lib = pcall(require, "blink.cmp.sources.lib")
  if not ok_lib or type(lib) ~= "table" then
    return false
  end
  local provider = lib.providers and lib.providers.snippets
  if not provider then
    return false
  end
  local module = provider.module
  local reg = module and module.registry
  if not reg then
    return false
  end
  if not add_path_to_registry(reg, root) then
    return true -- ya estaba: el proveedor está parcheado
  end
  -- Reconstruir el registro (el escaneo se hace en el constructor) y vaciar
  -- la caché de completado por filetype.
  local ok_scan, new_reg = pcall(function()
    return require("blink.cmp.sources.snippets.default.registry").new(reg.config)
  end)
  if ok_scan then
    module.registry = new_reg
    module.cache = {}
  end
  return true
end

--- Parchea el constructor del proveedor de snippets de blink para que todo
-- registro que se cree a partir de ahora incluya la raíz del plugin.
local function patch_blink_module(root)
  local ok, snippets = pcall(require, "blink.cmp.sources.snippets")
  if not ok or type(snippets) ~= "table" then
    return false
  end
  if not snippets.__pengus_patched then
    local orig_new = snippets.new
    if type(orig_new) ~= "function" then
      return false
    end
    snippets.new = function(opts)
      opts = opts or {}
      local preset = opts.preset
      if preset == nil then
        local ok_cfg, bcfg = pcall(function()
          return require("blink.cmp.config")
        end)
        preset = ok_cfg and bcfg.snippets and bcfg.snippets.preset or "default"
      end
      -- Sólo el preset "default" (registry propio) acepta `search_paths`.
      if preset == "default" then
        opts.search_paths = opts.search_paths or {}
        local repo = M.plugin_root()
        if not vim.tbl_contains(opts.search_paths, repo) then
          table.insert(opts.search_paths, repo)
        end
      end
      return orig_new(opts)
    end
    snippets.__pengus_patched = true
  end
  local patched_live = patch_live_blink_provider(root)
  state.blink.ok = true
  state.blink.detail = patched_live
      and "raíz del plugin añadida al registro activo"
    or "constructor parcheado (se aplicará al primer uso)"
  return true
end

--- ¿Está blink.cmp instalado? (sin cargarlo si no se ha usado aún)
local function blink_installed()
  if package.loaded["blink.cmp"] then
    return true
  end
  local ok = pcall(require, "blink.cmp.sources.snippets")
  return ok
end

--- Cuenta los snippets de `pengus` que vería blink con nuestras rutas.
local function blink_count(root)
  local ok, registry = pcall(function()
    return require("blink.cmp.sources.snippets.default.registry").new({
      search_paths = { root },
      friendly_snippets = false,
    })
  end)
  if not ok or type(registry) ~= "table" then
    return nil
  end
  local ok_get, snips = pcall(registry.get_snippets_for_ft, registry, "pengus")
  if not ok_get or type(snips) ~= "table" then
    return nil
  end
  return #snips
end

--------------------------------------------------------------------------------
-- LuaSnip
--------------------------------------------------------------------------------

--- Registra los snippets en LuaSnip si está cargado. Devuelve true si lo hizo.
local function register_luasnip()
  if not package.loaded["luasnip"] then
    state.luasnip.detail = "no cargado (se reintenta al cargarse)"
    return false
  end
  local ok, ls = pcall(require, "luasnip")
  if not ok then
    return false
  end
  local ok_vs, vs = pcall(require, "luasnip.loaders.from_vscode")
  if ok_vs and type(vs.lazy_load) == "function" and vim.fn.filereadable(catalog_path()) == 1 then
    local ok_load, err = pcall(vs.lazy_load, { paths = { get_plugin_root() } })
    if ok_load then
      state.luasnip.ok = true
      state.luasnip.detail = "cargado con luasnip.loaders.from_vscode"
      return true
    end
    state.luasnip.detail = "lazy_load falló: " .. tostring(err)
  else
    -- Sin el cargador de VS Code no hay forma fiable de leer el catálogo:
    -- avisamos en vez de marcar un éxito falso (bug de la versión 2.2.0).
    if type(ls.add_snippets) == "function" then
      state.luasnip.detail = "luasnip sin `loaders.from_vscode`; usa blink o `:PenguSnippets install`"
    end
  end
  return false
end

--------------------------------------------------------------------------------
-- Respaldo (copia del catálogo en la config del usuario)
--------------------------------------------------------------------------------

--- Instala el catálogo en `stdpath("config")/snippets/pengus.json`.
-- Útil sin blink ni LuaSnip (o como refuerzo para blink con preset default).
function M.install()
  local src = catalog_path()
  if vim.fn.filereadable(src) ~= 1 then
    return false, "no se encontró " .. src
  end
  local dest = fallback_path()
  vim.fn.mkdir(vim.fn.fnamemodify(dest, ":h"), "p")
  local ok_copy = vim.fn.writefile(vim.fn.readfile(src), dest) == 0
  if not ok_copy then
    return false, "no se pudo escribir " .. dest
  end
  state.fallback = { ok = true, detail = "copiado a " .. dest }
  return true, dest
end

--------------------------------------------------------------------------------
-- API pública
--------------------------------------------------------------------------------

--- Estado de los proveedores y del catálogo.
function M.status()
  local root = get_plugin_root()
  local providers = {}
  for name, st in pairs(state) do
    providers[name] = (st.ok and "ok" or "no") .. ": " .. st.detail
  end
  local count = blink_count(root)
  local used = "catálogo local"
  if not count or count == 0 then
    local installed = vim.fn.filereadable(fallback_path()) == 1
    if installed then
      count = blink_count(vim.fn.fnamemodify(fallback_path(), ":h"))
      used = "copia en stdpath(config)"
    end
  end
  if not count or count == 0 then
    count = M.catalog_count()
  end
  local top = nil
  if state.blink.ok then
    top = "blink.cmp"
  elseif state.luasnip.ok then
    top = "LuaSnip"
  elseif state.fallback.ok then
    top = "archivo compartido (stdpath config)"
  end
  return {
    count = count or 0,
    top_provider = top,
    providers = providers,
    search_paths = { root, vim.fn.stdpath("config") .. "/snippets" },
    catalog = catalog_path(),
    fallback = fallback_path(),
    catalog_entries = M.catalog_count(),
    used_count_from = used,
  }
end

--- Habilita la integración con todos los motores disponibles. Idempotente.
function M.setup(c)
  c = c or require("pengus.config").get()
  local opts = c.snippets
  if opts == false or (type(opts) == "table" and opts.enabled == false) then
    return
  end
  opts = type(opts) == "table" and opts or {}

  local root = get_plugin_root()
  if opts.blink ~= false and blink_installed() then
    patch_blink_module(root)
  end
  if opts.luasnip ~= false then
    register_luasnip()
  end
  if vim.fn.filereadable(fallback_path()) == 1 then
    state.fallback = { ok = true, detail = "presente en " .. fallback_path() }
  end

  if M._hooked then
    return
  end
  M._hooked = true
  local group = vim.api.nvim_create_augroup("pengus_snippets", { clear = true })
  local function retry()
    local cfg = require("pengus.config").get()
    M.setup(cfg)
  end
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "pengus",
    callback = retry,
  })
  vim.api.nvim_create_autocmd("InsertEnter", {
    group = group,
    pattern = { "*.pengu", "*.d.pengu" },
    callback = retry,
  })
  -- lazy.nvim avisa cuando carga un plugin: es el momento de registrarse si
  -- blink.cmp / LuaSnip llegaron después que nosotros.
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "LazyLoad",
    callback = function(args)
      local name = tostring(args.data or "")
      if name:find("blink") or name:find("luasnip") or name:find("LuaSnip") then
        retry()
      end
    end,
  })
end

return M
