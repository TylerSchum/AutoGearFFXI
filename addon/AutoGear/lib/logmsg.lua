local M = {}

local function emit(color, prefix, fmt, ...)
  local msg = select('#', ...) > 0 and fmt:format(...) or fmt
  windower.add_to_chat(color, ('[AutoGear] '..prefix..msg))
end

function M.info(fmt, ...)  emit(8,   '', fmt, ...) end
function M.warn(fmt, ...)  emit(123, 'WARN: ', fmt, ...) end
function M.error(fmt, ...) emit(28,  'ERROR: ', fmt, ...) end
function M.debug(fmt, ...) emit(207, 'dbg: ', fmt, ...) end

return M
