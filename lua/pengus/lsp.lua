--- pengus.lsp
-- Configuración del servidor LSP de PenguScript:
--   * registra el servidor `pengus` en lspconfig.configs (si nvim-lspconfig
--     está instalado) para integración con `:LspInfo` y flujos gestionados
--     por lspconfig;
--   * arranca el cliente por su cuenta (`psc lsp --stdio`) usando la raíz
--     del proyecto detectada con root_pattern, sin depender de ningún plugin
--     externo (compatible con Neovim 0.8+, con `vim.lsp.start` en 0.11+).
local M = {}

local config = require("pengus.config")
local util = require("pengus.util")

local function cfg()
  return config.get()
end

--- Nombre del servidor LSP.
function M.server_name()
  return cfg().lsp.name or "pengus"
end

--- Lista de argumentos que convierten el binario en servidor LSP.
function M.get_cmd()
  local c = cfg()
  local cmd = { util.resolve_bin(c) }
  local args = c.lsp.args or { "lsp", "--stdio" }
  for _, a in ipairs(args) do
    table.insert(cmd, a)
  end
  return cmd
end

--------------------------------------------------------------------------------
-- Raíz del proyecto (root_pattern)
--------------------------------------------------------------------------------

--- Busca la raíz del proyecto a partir de una ruta de archivo.
function M.root_for(fname)
  local c = cfg()
  return util.root_pattern(fname, c.root_markers or {})
end

--- Busca la raíz del proyecto para un buffer (usa el cwd si no tiene nombre).
function M.find_root(bufnr)
  local path = util.buffer_path(bufnr)
  if path then
    local root = M.root_for(path)
    if root then
      return root
    end
    -- Sin marcadores: usamos el directorio del propio archivo.
    return vim.fn.fnamemodify(path, ":p:h")
  end
  local uv = vim.uv or vim.loop
  local cwd = uv.cwd() or vim.fn.getcwd()
  local root = M.root_for(cwd .. "/__pengus__.pengu")
  return root or cwd
end

--------------------------------------------------------------------------------
-- Clientes activos
--------------------------------------------------------------------------------

--- Clientes `pengus` (opcionalmente solo los adjuntos a `bufnr`).
function M.active_clients(bufnr)
  local name = M.server_name()
  local get_clients = vim.lsp.get_clients or vim.lsp.get_active_clients
  local clients = get_clients()
  local out = {}
  for _, cl in ipairs(clients) do
    if cl.name == name then
      local attached = false
      if bufnr ~= nil then
        local ab = cl.attached_buffers
        if type(ab) == "table" then
          if ab[bufnr] then
            attached = true
          elseif vim.tbl_contains(ab, bufnr) then
            attached = true -- versiones antiguas guardaban una lista
          end
        end
      else
        attached = true
      end
      if attached then
        table.insert(out, cl)
      end
    end
  end
  return out
end

--------------------------------------------------------------------------------
-- Capacidades del cliente
--------------------------------------------------------------------------------

local function make_capabilities(user_caps)
  if user_caps then
    return user_caps
  end
  local caps = vim.lsp.protocol.make_client_capabilities()
  -- Soporte prioritario para blink.cmp (estándar moderno en LazyVim)
  local ok_blink, blink = pcall(require, "blink.cmp")
  if ok_blink and type(blink.get_lsp_capabilities) == "function" then
    return blink.get_lsp_capabilities(caps)
  end
  -- Respaldo para cmp-nvim-lsp
  local ok_cmp, cmp = pcall(require, "cmp_nvim_lsp")
  if ok_cmp and type(cmp.default_capabilities) == "function" then
    caps = cmp.default_capabilities(caps)
  end
  return caps
end

--- Capacidades del cliente (público para el puente de clangd).
function M.make_capabilities(user_caps)
  return make_capabilities(user_caps)
end

--------------------------------------------------------------------------------
-- initializationOptions / settings
--------------------------------------------------------------------------------

--- Opciones que el servidor `psc lsp` lee al inicializar.
function M.initialization_options()
  local c = cfg()
  local hints = c.inlay_hints or {}
  local exe = util.resolve_bin(c)
  local std = c.lsp.std_dir or vim.env.PSC_STD_DIR or vim.env.PENGU_STD_DIR or ""
  if std == "" and exe:find("[/\\]") then
    local cand = vim.fn.fnamemodify(exe, ":h") .. "/../std"
    if vim.fn.isdirectory(cand) == 1 then
      std = vim.fn.fnamemodify(cand, ":p"):gsub("[/\\]+$", "")
    end
  end
  return {
    stdDir = std,
    executablePath = util.resolve_bin(c),
    profile = c.lsp.profile,
    target = c.target,
    inlayHints = hints.enabled ~= false,
    inlayHintOptions = {
      sizes = hints.sizes ~= false,
      types = hints.types ~= false,
    },
    semanticHighlighting = true,
    settings = c.lsp.settings or {},
  }
end

--- Settings que se envían en `workspace/didChangeConfiguration`.
function M.settings()
  local c = cfg()
  return {
    pengus = vim.tbl_deep_extend("force", {
      inlayHints = c.inlay_hints or {},
      semanticHighlighting = true,
    }, c.lsp.settings or {}),
  }
end

--------------------------------------------------------------------------------
-- Inlay Hints y diagnósticos por buffer
--------------------------------------------------------------------------------

local function inlay_supported(client)
  local sc = client and client.server_capabilities or {}
  return sc.inlayHintProvider ~= nil and sc.inlayHintProvider ~= false
end

--- Activa los Inlay Hints del buffer si el servidor los soporta.
function M.enable_inlay(bufnr)
  local c = cfg()
  if not (c.inlay_hints or {}).enabled then
    return
  end
  if not (vim.lsp.inlay_hint and vim.lsp.inlay_hint.enable) then
    return -- Neovim < 0.10: no hay API de inlay hints
  end
  for _, cl in ipairs(M.active_clients(bufnr)) do
    if inlay_supported(cl) then
      pcall(vim.lsp.inlay_hint.enable, true, { bufnr = bufnr })
      return
    end
  end
end

--- Alterna los Inlay Hints del buffer actual.
function M.toggle_inlay(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not (vim.lsp.inlay_hint and vim.lsp.inlay_hint.enable) then
    util.notify("Este Neovim no soporta Inlay Hints LSP.", vim.log.levels.WARN)
    return
  end
  local enabled = true
  if vim.lsp.inlay_hint.is_enabled then
    enabled = vim.lsp.inlay_hint.is_enabled({ bufnr = bufnr })
  end
  pcall(vim.lsp.inlay_hint.enable, not enabled, { bufnr = bufnr })
  util.notify("Inlay Hints " .. (enabled and "desactivados" or "activados") .. ".")
end

--- Activa los code lens del buffer si el servidor los soporta (0.10+).
function M.enable_code_lens(bufnr)
  if not cfg().code_lens then
    return false
  end
  if not (vim.lsp.codelens and vim.lsp.codelens.enable) then
    return false
  end
  for _, cl in ipairs(M.active_clients(bufnr)) do
    local caps = cl.server_capabilities or {}
    if caps.codeLensProvider then
      pcall(vim.lsp.codelens.enable, true, { bufnr = bufnr })
      return true
    end
  end
  return false
end

--- Refresca los code lens del buffer (al guardar, cambiar de foco, etc.).
function M.refresh_code_lens(bufnr)
  if not (vim.lsp.codelens and vim.lsp.codelens.enable) then
    return
  end
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if vim.fn.has("nvim-0.12") == 1 then
    -- En 0.12 `refresh()` quedó obsoleto: `enable(true)` vuelve a pedirlos.
    pcall(vim.lsp.codelens.enable, true, { bufnr = bufnr })
  elseif vim.lsp.codelens.refresh then
    pcall(vim.lsp.codelens.refresh, { bufnr = bufnr })
  end
end

--- Plegado con `textDocument/foldingRange` (Neovim 0.10+).
function M.enable_folding(bufnr)
  if cfg().folding == false then
    return false
  end
  if not (vim.lsp.foldexpr and vim.fn.has("nvim-0.10") == 1) then
    return false
  end
  local supported = false
  for _, cl in ipairs(M.active_clients(bufnr)) do
    local caps = cl.server_capabilities or {}
    if caps.foldingRangeProvider then
      supported = true
      break
    end
  end
  if not supported then
    return false
  end
  vim.b[bufnr].pengus_lsp_folds = true
  -- Las opciones son de ventana: en headless/`nofile` puede no haber ninguna
  -- todavía, así que se aplican a las ventanas actuales y `BufWinEnter`
  -- completa el resto.
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    pcall(function()
      vim.wo[win].foldmethod = "expr"
      vim.wo[win].foldexpr = "v:lua.vim.lsp.foldexpr()"
    end)
  end
  return true
end

--- Resalta las referencias del símbolo bajo el cursor (0.10+).
-- Neovim no trae un módulo `vim.lsp.document_highlight`: la forma oficial es
-- `vim.lsp.buf.document_highlight()` en CursorHold y limpiar al moverse.
function M.enable_document_highlight(bufnr)
  if cfg().document_highlight == false then
    return false
  end
  if not (vim.lsp.buf and vim.lsp.buf.document_highlight and vim.lsp.buf.clear_references) then
    return false
  end
  local supported = false
  for _, cl in ipairs(M.active_clients(bufnr)) do
    local caps = cl.server_capabilities or {}
    if caps.documentHighlightProvider then
      supported = true
      break
    end
  end
  if not supported or vim.b[bufnr].pengus_doc_highlight then
    return supported
  end
  vim.b[bufnr].pengus_doc_highlight = true
  local group = vim.api.nvim_create_augroup("pengus_document_highlight", { clear = false })
  vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
    group = group,
    buffer = bufnr,
    callback = function()
      pcall(vim.lsp.buf.document_highlight)
    end,
  })
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "InsertEnter", "InsertLeave" }, {
    group = group,
    buffer = bufnr,
    callback = function()
      pcall(vim.lsp.buf.clear_references)
    end,
  })
  return true
end

local function setup_diagnostics(bufnr)
  local c = cfg()
  local d = c.diagnostics or {}
  if d.enabled == false then
    return
  end
  vim.diagnostic.config({
    signs = d.signs ~= false,
    virtual_text = d.virtual_text == true,
    float = d.float ~= false and { source = "psc" } or false,
    severity_sort = d.severity_sort ~= false,
  }, bufnr)
end

--------------------------------------------------------------------------------
-- Keymaps LSP por buffer
--------------------------------------------------------------------------------

local function buffer_map(bufnr, lhs, rhs, desc)
  if not lhs or lhs == "" then
    return
  end
  local existing = vim.fn.maparg(lhs, "n", false, true)
  if type(existing) == "table" and next(existing) ~= nil then
    return -- respeta el mapping del usuario
  end
  vim.keymap.set("n", lhs, rhs, { buffer = bufnr, desc = desc, silent = true })
end

local function setup_keymaps(bufnr)
  local c = cfg()
  local km = c.keymaps
  if km == false or (type(km) == "table" and km.enabled == false) then
    return
  end
  km = type(km) == "table" and km or {}
  -- Dentro de un cuerpo `antiquus` el C lo atiende clangd; fuera, el LSP de
  -- PenguScript. Las funciones de `pengus.antiquus` devuelven `false` cuando
  -- la posición no es C, así que el fallback es transparente.
  local antiquus = require("pengus.antiquus")
  buffer_map(bufnr, km.hover or "K", function()
    if antiquus.enabled() and antiquus.hover(bufnr) then
      return
    end
    vim.lsp.buf.hover()
  end, "PenguScript: hover")
  buffer_map(bufnr, km.definition or "gd", function()
    if antiquus.enabled() and antiquus.definition(bufnr) then
      return
    end
    vim.lsp.buf.definition()
  end, "PenguScript: definición")
  buffer_map(bufnr, km.declaration or "gD", vim.lsp.buf.declaration, "PenguScript: declaración")
  buffer_map(bufnr, km.references or "gr", function()
    if antiquus.enabled() and antiquus.definition(bufnr, "references") then
      return
    end
    vim.lsp.buf.references()
  end, "PenguScript: referencias")
  buffer_map(bufnr, km.rename or "<leader>rn", function()
    if antiquus.enabled() and antiquus.in_block(bufnr) then
      local name = vim.fn.input("Nuevo nombre (C): ", vim.fn.expand("<cword>"))
      if name == "" then
        return
      end
      if antiquus.rename(bufnr, name) then
        return
      end
    end
    vim.lsp.buf.rename()
  end, "PenguScript: renombrar")
  buffer_map(bufnr, km.code_action or "<leader>ca", vim.lsp.buf.code_action, "PenguScript: code action")
  buffer_map(bufnr, km.signature_help or "<C-k>", function()
    if antiquus.enabled() and antiquus.signature_help(bufnr) then
      return
    end
    vim.lsp.buf.signature_help()
  end, "PenguScript: firma")
  buffer_map(bufnr, km.inlay_toggle or "<leader>ih", function()
    M.toggle_inlay(bufnr)
  end, "PenguScript: toggle Inlay Hints")
end

--------------------------------------------------------------------------------
-- Comandos LSP (code lens)
--------------------------------------------------------------------------------

local function uri_to_path(uri)
  if type(uri) ~= "string" then
    return nil
  end
  if vim.uri_to_fname then
    return vim.uri_to_fname(uri)
  end
  local path = uri:gsub("^file://", "")
  return (path:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

--- Registra los comandos que emiten los code lens del servidor.
function M.register_commands()
  if not vim.lsp.commands then
    return
  end
  vim.lsp.commands["pengus.run"] = function(_, args)
    local file = uri_to_path(args and args[1])
    local commands = require("pengus.commands")
    if file then
      commands.run(file)
    else
      commands.run()
    end
  end
  vim.lsp.commands["pengus.test"] = function(_, args)
    local file = uri_to_path(args and args[1])
    local commands = require("pengus.commands")
    if file then
      commands.test(file)
    else
      commands.test()
    end
  end
end

--------------------------------------------------------------------------------
-- Arranque del cliente
--------------------------------------------------------------------------------

local function build_config(bufnr, root)
  local c = cfg()
  local hints = c.inlay_hints or {}
  return {
    name = M.server_name(),
    cmd = M.get_cmd(),
    root_dir = root,
    root_markers = c.root_markers,
    filetypes = c.filetypes or { "pengus" },
    cmd_cwd = root,
    capabilities = make_capabilities(c.lsp.capabilities),
    settings = c.lsp.settings or {},
    init_options = M.initialization_options(),
    flags = c.lsp.flags or (vim.fn.has("nvim-0.10") == 1 and {} or { debounce_text_changes = 150 }),
    env = c.lsp.env,
    handlers = c.lsp.handlers,
    on_attach = function(client, b)
      -- Utilidades por buffer cuando el servidor las anuncia.
      local caps = client.server_capabilities or {}
      if caps.completionProvider then
        vim.bo[b].omnifunc = "v:lua.require'pengus.antiquus'.omnifunc"
      end
      if caps.hoverProvider and vim.bo[b].tagfunc == "" then
        vim.bo[b].tagfunc = "v:lua.vim.lsp.tagfunc"
      end
      setup_diagnostics(b)
      setup_keymaps(b)
      M.enable_code_lens(b)
      M.enable_folding(b)
      M.enable_document_highlight(b)
      if hints.enabled ~= false then
        M.enable_inlay(b)
      end
      -- Avisa al servidor de la configuración efectiva (recarga en caliente).
      pcall(function()
        client:notify("workspace/didChangeConfiguration", { settings = M.settings() })
      end)
      -- Callback del usuario.
      if type(c.lsp.on_attach) == "function" then
        local ok, err = pcall(c.lsp.on_attach, client, b)
        if not ok then
          util.notify("error en on_attach: " .. tostring(err), vim.log.levels.ERROR)
        end
      end
    end,
  }
end

--------------------------------------------------------------------------------
-- Saneamiento de la configuración del cliente
--------------------------------------------------------------------------------

--- Comprueba si un `cmd` (string | tabla | función) es ejecutable.
local function cmd_is_executable(cmd)
  if type(cmd) == "function" or type(cmd) == "string" then
    return type(cmd) == "function" or vim.fn.executable(cmd) == 1
  end
  if type(cmd) == "table" and type(cmd[1]) == "string" then
    return vim.fn.executable(cmd[1]) == 1
  end
  return false
end

--- Sanea `vim.lsp.config[<pengus>]` (Neovim ≥ 0.11) para que el autocmd de
-- `vim.lsp.enable` no desadjunte el cliente que arranca este plugin.
--
-- Antecedente: si el usuario declara el servidor con un `cmd` inválido
-- (p. ej. `{ "pengu", "lsp", "--stdio" }` mientras el binario real es `psc`),
-- `can_start()` devuelve false en `lsp_enable_callback()` y Neovim **detacha**
-- el cliente sano. El usuario no ve ningún error: sólo queda en lsp.log.
--
-- Devuelve `true` si hubo que corregir algo, más un mensaje descriptivo.
function M.sanitize_lsp_config()
  if not (vim.lsp and vim.lsp.config) then
    return false, nil
  end
  local name = M.server_name()
  local ok, entry = pcall(function()
    return vim.lsp.config[name]
  end)
  if not ok or type(entry) ~= "table" then
    return false, nil
  end
  local cmd = entry.cmd
  if cmd ~= nil and cmd_is_executable(cmd) then
    return false, nil
  end
  local wanted = M.get_cmd()
  local patch = { cmd = wanted }
  -- Los `filetypes` incompletos también hacen que `can_start()` falle.
  local fts = {}
  for _, f in ipairs(cfg().filetypes or { "pengus" }) do
    table.insert(fts, f)
  end
  if type(entry.filetypes) ~= "table" or #entry.filetypes == 0 then
    patch.filetypes = fts
  end
  local ok_set = pcall(vim.lsp.config, name, patch)
  if not ok_set then
    return false, nil
  end
  local when = tostring(cmd and cmd[1] or cmd)
  return true, string.format(
    "config LSP `%s` inválida (cmd=%s no ejecutable); corregida a `%s`. "
      .. "Revisa tu configuración de LazyVim/lspconfig.",
    name,
    when,
    wanted[1]
  )
end

--- Detiene clientes `pengus` duplicados u obsoletos.
--
-- Escenario real: LazyVim arranca un cliente propio (root_dir=nil, porque su
-- entrada de lspconfig no define root_markers) y el plugin arranca otro con la
-- raíz correcta; ambos emiten diagnósticos y peticiones duplicadas. Aquí
-- conservamos el cliente con raíz (y el adjunto al buffer actual) y paramos
-- los que no tienen raíz o no están adjuntos a ningún buffer.
function M.dedupe(bufnr)
  local name = M.server_name()
  local get_clients = vim.lsp.get_clients or vim.lsp.get_active_clients
  local clients = get_clients({ name = name })
  if #clients <= 1 then
    return 0
  end
  local keep = {}
  -- 1) el adjunto al buffer actual y con raíz;
  for _, cl in ipairs(clients) do
    local ab = cl.attached_buffers or {}
    local attached = bufnr ~= nil and (ab[bufnr] == true or vim.tbl_contains(ab, bufnr))
    if attached and cl.root_dir ~= nil then
      keep[cl.id] = true
      break
    end
  end
  -- 2) si no, el primero con raíz;
  if next(keep) == nil then
    for _, cl in ipairs(clients) do
      if cl.root_dir ~= nil then
        keep[cl.id] = true
        break
      end
    end
  end
  local stopped = 0
  for _, cl in ipairs(clients) do
    if not keep[cl.id] then
      pcall(vim.lsp.stop_client, cl.id)
      stopped = stopped + 1
    end
  end
  return stopped
end

--- Verifica (de forma diferida) que el cliente siga adjunto al buffer.
-- Si no lo está, reintenta el arranque una vez por buffer.
local retried = {}
local function verify_attach(bufnr, attempt)
  vim.defer_fn(function()
    if not vim.api.nvim_buf_is_valid(bufnr) then
      return
    end
    if #M.active_clients(bufnr) > 0 then
      return
    end
    -- Hay un cliente con nuestro nombre pero no está adjunto: el
    -- autocmd de `vim.lsp.enable` lo desadjuntó. Saneamos y reintentamos.
    attempt = (attempt or 1)
    if attempt > 3 or retried[bufnr] then
      return
    end
    retried[bufnr] = true
    local fixed, msg = M.sanitize_lsp_config()
    if fixed and msg then
      util.notify_once("config-lsp", msg, vim.log.levels.WARN)
    end
    vim.defer_fn(function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        M.maybe_start(bufnr)
        verify_attach(bufnr, attempt + 1)
      end
    end, 100 * attempt)
  end, 60)
end

--- Arranca el LSP para `bufnr` si procede (filetype correcto, auto_attach,
-- binario disponible y ningún cliente `pengus` ya adjunto).
-- Devuelve el id del cliente o nil.
function M.maybe_start(bufnr)
  local c = cfg()
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  if not c.auto_attach then
    return nil
  end
  local ft = vim.bo[bufnr].filetype
  if not vim.tbl_contains(c.filetypes or { "pengus" }, ft) then
    return nil
  end
  -- Si `vim.lsp.config` ya tiene una entrada, nos aseguramos de que sea
  -- utilizable ANTES de arrancar (evita el detach silencioso).
  local fixed, msg = M.sanitize_lsp_config()
  if fixed and msg then
    util.notify_once("config-lsp", msg, vim.log.levels.WARN)
  end
  if #M.active_clients(bufnr) > 0 then
    return nil -- ya hay un servidor adjunto a este buffer
  end

  local bin = util.resolve_bin(c)
  if not util.bin_available(bin) then
    util.notify_once(
      "binario",
      "Binario `" .. bin .. "` no encontrado. Instala PenguScript o configura "
        .. "vim.g.pengus_bin_path (o $PENGU_BIN_PATH).",
      vim.log.levels.ERROR
    )
    return nil
  end

  local root = M.find_root(bufnr)
  local client_config = build_config(bufnr, root)
  local client_id

  if vim.lsp.start then
    -- Neovim 0.11+: vim.lsp.start adjunta automáticamente al buffer.
    local ok, id = pcall(vim.lsp.start, client_config, { bufnr = bufnr })
    if not ok then
      util.notify("No se pudo arrancar el LSP: " .. tostring(id), vim.log.levels.ERROR)
      return nil
    end
    client_id = id
  else
    -- Neovim 0.8–0.10: arranque + adjuntado manual.
    client_id = vim.lsp.start_client(client_config)
    if client_id and client_id > 0 then
      local ok, err = pcall(vim.lsp.buf_attach_client, bufnr, client_id)
      if not ok then
        util.notify(
          "No se pudo adjuntar el cliente LSP: " .. tostring(err),
          vim.log.levels.ERROR
        )
        pcall(vim.lsp.stop_client, client_id)
        return nil
      end
    end
  end

  M.dedupe(bufnr)
  verify_attach(bufnr, 1)
  return client_id
end

--------------------------------------------------------------------------------
-- Registro en lspconfig (integración opcional)
--------------------------------------------------------------------------------

local owned_entry = false

--- Registra `pengus` en lspconfig.configs cuando nvim-lspconfig existe.
-- Si el usuario (u otro plugin) ya registró el servidor, se respeta su entrada.
--
-- Nota: se importa el submódulo "lspconfig.configs" directamente. Acceder a
-- `require("lspconfig").configs` dispara la metatabla del módulo raíz, que lo
-- interpreta como un servidor desconocido y emite el aviso
-- `config "configs" not found`.
function M.register_lspconfig()
  local c = cfg()
  if c.register_lspconfig == false then
    return
  end
  local ok, lspconfig = pcall(require, "lspconfig")
  if not ok then
    return
  end
  local ok_configs, configs = pcall(require, "lspconfig.configs")
  if not ok_configs or type(configs) ~= "table" then
    return
  end
  if not owned_entry and configs.pengus then
    return -- ya registrado por el usuario/terceros: no pisamos su entrada
  end
  local fts = {}
  for _, f in ipairs(c.filetypes or { "pengus" }) do
    table.insert(fts, f)
  end
  -- Documentación generada desde los marcadores reales de la configuración.
  local marker_list = {}
  for _, m in ipairs(c.root_markers or {}) do
    table.insert(marker_list, ('"%s"'):format(m))
  end
  configs.pengus = {
    default_config = {
      name = M.server_name(),
      cmd = M.get_cmd(),
      filetypes = fts,
      root_dir = function(fname)
        return M.root_for(fname)
      end,
      settings = c.lsp.settings or {},
      flags = c.lsp.flags or (vim.fn.has("nvim-0.10") == 1 and {} or { debounce_text_changes = 150 }),
    },
    docs = {
      description = "Servidor LSP de PenguScript (`psc lsp --stdio`). "
        .. "Registrado automáticamente por penguscript-nvim.",
      default_config = {
        root_dir = ("root_pattern(%s)"):format(table.concat(marker_list, ", ")),
      },
    },
  }
  owned_entry = true
end

--------------------------------------------------------------------------------
-- setup() / comandos
--------------------------------------------------------------------------------

--- Registra los autocomandos y la entrada de lspconfig. Puede llamarse varias
-- veces (plugin/pengus.vim al cargar y `setup()` del usuario); cada llamada
-- re-lee la configuración efectiva.
--- Arranca (o reinicia) el soporte de C en `antiquus`.
function M.start_antiquus()
  local a = require("pengus.antiquus")
  if not a.available() then
    util.notify("clangd no está en el PATH", vim.log.levels.WARN)
    return false
  end
  a.ensure(vim.api.nvim_get_current_buf())
  util.notify("clangd (antiquus) activo", vim.log.levels.INFO)
  return true
end

function M.setup()
  local c = cfg()
  local group = vim.api.nvim_create_augroup("pengus_lsp", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = c.filetypes or { "pengus" },
    callback = function(args)
      M.maybe_start(args.buf)
    end,
  })
  -- Si algo externo (p. ej. `vim.lsp.enable` con una config inválida) detacha
  -- nuestro cliente, lo reintentamos una vez tras sanear la configuración.
  vim.api.nvim_create_autocmd("LspDetach", {
    group = group,
    callback = function(args)
      local buf = args.buf
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      if not vim.tbl_contains(c.filetypes or { "pengus" }, vim.bo[buf].filetype) then
        return
      end
      vim.defer_fn(function()
        if not vim.api.nvim_buf_is_valid(buf) then
          return
        end
        if #M.active_clients(buf) > 0 or retried[buf] then
          return
        end
        local fixed, msg = M.sanitize_lsp_config()
        if fixed and msg then
          util.notify_once("config-lsp", msg, vim.log.levels.WARN)
        end
        retried[buf] = true
        M.maybe_start(buf)
      end, 120)
    end,
  })
  M.register_lspconfig()
  M.register_commands()
  -- Los code lens llevan el estado (▶ / ✓) del archivo: se refrescan al
  -- guardar y al volver a un buffer de PenguScript.
  vim.api.nvim_create_autocmd({ "BufWritePost", "BufEnter" }, {
    group = group,
    pattern = { "*.pengu", "*.pengus", "*.d.pengu" },
    callback = function(args)
      M.refresh_code_lens(args.buf)
    end,
  })
  -- El plegado es una opción de ventana: se aplica cuando el buffer se
  -- muestra (el on_attach puede llegar sin ventana, p. ej. en headless).
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    pattern = { "*.pengu", "*.pengus", "*.d.pengu" },
    callback = function(args)
      if vim.b[args.buf].pengus_lsp_folds then
        M.enable_folding(args.buf)
      end
    end,
  })
end

--- Estado del LSP para `:PenguDoctor` y `:checkhealth`.
function M.status(bufnr)
  local c = cfg()
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local bin = util.resolve_bin(c)
  local name = M.server_name()
  local attached = #M.active_clients(bufnr)
  local all = #M.active_clients(nil)
  local resolved = nil
  if vim.lsp and vim.lsp.config then
    local ok, entry = pcall(function()
      return vim.lsp.config[name]
    end)
    if ok and type(entry) == "table" then
      resolved = entry
    end
  end
  return {
    server = name,
    bin = bin,
    bin_available = util.bin_available(bin),
    cmd = M.get_cmd(),
    clients = all,
    attached = attached,
    root = M.find_root(bufnr),
    resolutions = resolved,
    lspconfig = (function()
      local ok, configs = pcall(require, "lspconfig.configs")
      if ok and type(configs) == "table" and configs[name] then
        return true
      end
      return false
    end)(),
    snippet_status = (function()
      local ok, sn = pcall(require, "pengus.snippets")
      return ok and sn.status and sn.status() or nil
    end)(),
  }
end

--- Arranca el LSP para el buffer actual (usado por :PenguLspStart y por el
-- reinicio manual cuando no hay ningún cliente activo).
function M.start_current()
  local buf = vim.api.nvim_get_current_buf()
  if #M.active_clients(buf) > 0 then
    return nil
  end
  -- Forzar arranque aunque auto_attach esté desactivado: temporalmente
  -- habilitamos auto_attach para esta llamada.
  local c = cfg()
  local prev = c.auto_attach
  c.auto_attach = true
  local id = M.maybe_start(buf)
  c.auto_attach = prev
  return id
end

--- Reinicia el servidor LSP del buffer actual.
function M.restart()
  local buf = vim.api.nvim_get_current_buf()
  local clients = M.active_clients(buf)
  if #clients == 0 then
    M.start_current()
    util.notify("No había servidor activo; LSP iniciado para el buffer actual.")
    return
  end
  for _, cl in ipairs(clients) do
    pcall(vim.lsp.stop_client, cl.id)
  end
  util.notify("Reiniciando servidor LSP de PenguScript…")
  -- Esperamos a que el cliente termine de pararse antes de relanzar.
  local attempts = 0
  local function try_start()
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    attempts = attempts + 1
    local ok = M.start_current()
    if not ok and attempts < 8 then
      vim.defer_fn(try_start, 150)
    end
  end
  vim.defer_fn(try_start, 150)
end

--- Abre el archivo de log del LSP (aplicando `lsp.log_level` si se configuró).
function M.open_log()
  local c = cfg()
  if c.lsp.log_level then
    vim.lsp.set_log_level(c.lsp.log_level)
  end
  local log = vim.lsp.get_log_path()
  vim.cmd("botright split")
  vim.cmd("edit " .. vim.fn.fnameescape(log))
end

return M
