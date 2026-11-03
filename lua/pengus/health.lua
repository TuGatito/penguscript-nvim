--- pengus.health
-- Chequeo de salud del plugin para `:checkhealth pengus`.
--
-- Verifica, en este orden:
--   1. versión de Neovim y binario del toolchain (resolución + ejecutabilidad);
--   2. registro del servidor en `vim.lsp.config` / lspconfig y validez de su `cmd`;
--   3. clientes `pengus` activos y si están adjuntos al buffer actual;
--   4. proveedores de snippets (blink.cmp / LuaSnip) y rutas escaneadas;
--   5. clangd para los bloques `antiquus`.
local M = {}

local config = require("pengus.config")
local util = require("pengus.util")

local function cfg()
  return config.get()
end

--- Ejecuta todas las comprobaciones (también usado por `:PenguLspInfo`).
-- Devuelve una lista de entradas {level, title, lines}.
function M.report()
  local out = {}
  local function add(level, title, lines)
    table.insert(out, { level = level, title = title, lines = lines or {} })
  end

  -- 1. Entorno ---------------------------------------------------------------
  add("ok", "Neovim " .. tostring(vim.version()), {
    "runtime: " .. tostring(vim.env.NVIM),
    "executable: " .. vim.v.progpath,
  })

  local c = cfg()
  local bin = util.resolve_bin(c)
  local avail = util.bin_available(bin)
  if avail then
    local version = util.capture({ bin, "version" })
    add("ok", "Binario de PenguScript: `" .. bin .. "`", {
      "resuelto desde: " .. table.concat(util.bin_sources(c), " → "),
      "versión: " .. tostring(version and version:gsub("%s+$", "") or "(desconocida)"),
    })
  else
    add("error", "Binario de PenguScript no encontrado: `" .. bin .. "`", {
      "Se buscó, en orden: " .. table.concat(util.bin_sources(c), ", "),
      "Instala PenguScript o define `vim.g.pengus_bin_path` / `$PSC_BIN_PATH`.",
    })
  end

  -- 2. Configuración LSP registrada -----------------------------------------
  local name = cfg().lsp.name or "pengus"
  local expected = require("pengus.lsp").get_cmd()
  if vim.lsp and vim.lsp.config then
    local ok, entry = pcall(function()
      return vim.lsp.config[name]
    end)
    if ok and type(entry) == "table" and entry.cmd ~= nil then
      local cmd = entry.cmd
      local exe = type(cmd) == "table" and cmd[1] or cmd
      local valid = type(exe) == "function" or (type(exe) == "string" and vim.fn.executable(exe) == 1)
      if valid then
        add("ok", "`vim.lsp.config[\"" .. name .. "\"]` es válida", {
          "cmd: " .. vim.inspect(cmd),
        })
      else
        add("error", "`vim.lsp.config[\"" .. name .. "\"]` apunta a un binario inexistente", {
          "cmd: " .. vim.inspect(cmd),
          "esperado: " .. vim.inspect(expected),
          "El plugin sanea esta entrada al arrancar, pero conviene corregir la "
            .. "configuración del usuario (p. ej. `opts.servers." .. name .. "` en LazyVim).",
        })
      end
    else
      add("ok", "El plugin gestiona el servidor `" .. name .. "` directamente", {
        "cmd: " .. vim.inspect(expected),
      })
    end
  else
    add("warn", "Neovim < 0.11: `vim.lsp.config` no existe", {
      "El plugin arranca el cliente con `vim.lsp.start_client`.",
    })
  end

  local lspconfig_ok, configs = pcall(require, "lspconfig.configs")
  if lspconfig_ok and type(configs) == "table" then
    if configs[name] then
      add("ok", "Servidor registrado en nvim-lspconfig", {
        "`:LspInfo` debería mostrarlo (la entrada la crea el plugin).",
      })
    else
      add("warn", "Servidor no registrado en nvim-lspconfig", {
        "No es necesario si usas `vim.lsp.config` (Neovim ≥ 0.11).",
      })
    end
  end

  -- 3. Clientes activos ------------------------------------------------------
  local buf = vim.api.nvim_get_current_buf()
  local ctx = (vim.bo[buf].filetype == "pengus") and " (buffer actual)" or ""
  local clients = vim.lsp.get_clients and vim.lsp.get_clients() or vim.lsp.get_active_clients()
  local ours = {}
  for _, cl in ipairs(clients) do
    if cl.name == name then
      table.insert(ours, cl)
    end
  end
  if #ours == 0 then
    add("warn", "Ningún cliente `" .. name .. "` activo", {
      "Abre un archivo `.pengu` para que arranque (o `:PenguLspStart`).",
    })
  else
    local attached_now = 0
    for _, cl in ipairs(ours) do
      local ab = cl.attached_buffers or {}
      if ab[buf] then
        attached_now = attached_now + 1
      end
    end
    local lines = {
      ("clientes activos: %d, adjuntos al buffer actual%s: %d"):format(#ours, ctx, attached_now),
    }
    for _, cl in ipairs(ours) do
      table.insert(lines, ("  id=%s root=%s initialized=%s"):format(
        cl.id,
        tostring(cl.root_dir),
        tostring(cl.initialized)
      ))
    end
    if #ours > 1 then
      table.insert(lines, "Hay más de un cliente: `:PenguLspRestart` los deja en uno (el plugin deduplica).")
    end
    if vim.bo[buf].filetype == "pengus" and attached_now == 0 then
      add("error", "El cliente existe pero NO está adjunto al buffer", lines)
      table.insert(out[#out].lines,
        "Síntoma típico de una config inválida desadjuntada por `vim.lsp.enable`. "
          .. "Ejecuta `:PenguLspRestart` y revisa tus `opts.servers`.")
    else
      add("ok", "Clientes `" .. name .. "`", lines)
    end
  end

  -- 4. Snippets -------------------------------------------------------------
  local ok_sn, sn = pcall(require, "pengus.snippets")
  if ok_sn and sn.status then
    local st = sn.status()
    local level = (st.top_provider and st.count > 0) and "ok" or "warn"
    local lines = {
      "proveedor efectivo: " .. tostring(st.top_provider or "(ninguno)"),
      "snippets para `pengus`: " .. tostring(st.count or 0),
    }
    if st.providers then
      for provider, info in pairs(st.providers) do
        table.insert(lines, ("  %s: %s"):format(provider, info and tostring(info) or "no disponible"))
      end
    end
    if st.search_paths then
      table.insert(lines, "rutas: " .. table.concat(st.search_paths, ", "))
    end
    add(level, "Snippets", lines)
  else
    add("warn", "No se pudo cargar `pengus.snippets`", {})
  end

  -- 5. clangd (antiquus) ----------------------------------------------------
  local ok_aq, aq = pcall(require, "pengus.antiquus")
  if ok_aq and aq.status then
    local st = aq.status()
    if st.clangd then
      add("ok", "clangd para bloques `antiquus`: `" .. st.clangd .. "`", {
        "bloques en el buffer actual: " .. tostring(st.blocks or 0),
        #(st.bridges or {}) > 0 and ("puentes activos: " .. tostring(#st.bridges)) or "sin puentes activos",
      })
    else
      add("warn", "clangd no encontrado en el PATH", {
        "Los bloques `antiquus` tendrán resaltado, pero no LSP de C.",
        "Instala clangd (`apt install clangd`) o define `antiquus.clangd_path`.",
      })
    end
  end

  return out
end

--- Entry point para `:checkhealth pengus`.
function M.check()
  vim.health.start("pengus")
  for _, item in ipairs(M.report()) do
    local fn = vim.health[item.level] or vim.health.info
    fn(item.title, item.lines)
  end
end

--- Formatea el informe como texto (para `:PenguLspInfo`).
function M.text()
  local lines = {}
  local tag = { ok = "OK", warn = "WARN", error = "ERROR", info = "INFO" }
  for _, item in ipairs(M.report()) do
    table.insert(lines, ("[%s] %s"):format(tag[item.level] or "?", item.title))
    for _, l in ipairs(item.lines or {}) do
      table.insert(lines, "    " .. l)
    end
  end
  return lines
end

return M
