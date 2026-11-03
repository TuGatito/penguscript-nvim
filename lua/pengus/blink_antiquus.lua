-- Fuente de completado de blink.cmp para el C de los cuerpos `antiquus`.
--
-- blink.cmp registra esta fuente desde `pengus.antiquus` (ver
-- `patch_blink`): las sugerencias de clangd se suman a las de PenguScript
-- cuando el cursor está dentro de un cuerpo C.

local M = {}

function M.new(opts)
  return setmetatable({ opts = opts or {} }, { __index = M })
end

--- Caracteres que disparan el completado dentro de un cuerpo C.
function M:get_trigger_characters()
  return { ".", ">", "(", "," }
end

function M:get_completions(ctx, callback)
  local empty = { items = {}, is_incomplete_forward = false, is_incomplete_backward = false }
  local ok, antiquus = pcall(require, "pengus.antiquus")
  if not ok or not antiquus.available() or not antiquus.enabled() then
    return callback(empty)
  end
  local bufnr = ctx.bufnr
  if not antiquus.in_block(bufnr) then
    return callback(empty)
  end
  local items = antiquus.completion_items(bufnr)
  local out = {}
  for _, item in ipairs(items) do
    table.insert(out, {
      label = item.label,
      kind = item.kind,
      detail = item.detail,
      documentation = item.documentation,
      insertText = item.text,
      filterText = item.label,
      sortText = item.sortText,
      source_id = "antiquus",
    })
  end
  callback({
    items = out,
    is_incomplete_forward = true,
    is_incomplete_backward = true,
  })
end

return M
