-- settings.lua — persistent user-settings layer.
--
-- Persists user configuration to a Lua source file so it survives addon
-- reloads/sessions. Other features (gear locks/excludes/min-stats,
-- optimization-context selection, suppressed bank-suggestion items) store
-- their data here.
--
-- Output shape (deterministic, sorted keys for stable git diffs):
--   return { contexts = {}, flags = { auto_regen = true, debug = false },
--            overrides = {}, suppressed = {}, version = 1 }
--
-- NOTE: must require cleanly with NO windower present (tests are headless).
-- All windower.* access is guarded inside functions.

local logmsg = require('addon/AutoGear/lib/logmsg')

local M = {}

-- 5.1/5.2+ compat.
local loadstring = loadstring or load
local setfenv = setfenv  -- nil on 5.2+, handled below.

-- ── defaults ────────────────────────────────────────────────────────────────

-- Fresh default settings table. Deep-copied each call so callers never share
-- mutable state.
function M.defaults()
  return {
    version   = 1,
    flags     = { auto_regen = true, debug = false },
    overrides = {},   -- reserved: gear locks/excludes/min-stats/preferences
    contexts  = {},   -- reserved: per-job optimization-context selection
    suppressed = {},  -- reserved: suppressed bank-suggestion item names
  }
end

-- ── serialization ─────────────────────────────────────────────────────────--

-- A valid Lua identifier (for unquoted table keys).
local function is_ident(k)
  return type(k) == 'string' and k:match('^[%a_][%w_]*$') ~= nil
end

-- Quote+escape a string as a double-quoted Lua literal. Handles quotes,
-- backslashes and newlines (and other control chars) so the result is a
-- single-line, round-trippable literal.
local function quote_string(s)
  s = s:gsub('\\', '\\\\')
       :gsub('"', '\\"')
       :gsub('\n', '\\n')
       :gsub('\r', '\\r')
       :gsub('\t', '\\t')
  return '"' .. s .. '"'
end

-- Format a number deterministically. Integers without trailing ".0";
-- floats via %.17g (round-trippable double precision).
local function format_number(n)
  if n ~= n then return '0/0' end           -- NaN (degenerate; avoid in settings)
  if n == math.huge then return '1/0' end
  if n == -math.huge then return '-1/0' end
  if n == math.floor(n) and math.abs(n) < 1e15 then
    return ('%d'):format(n)
  end
  return ('%.17g'):format(n)
end

-- Is this value serializable on its own? (functions/userdata/threads are not)
local function is_serializable_value(v)
  local t = type(v)
  return t == 'table' or t == 'string' or t == 'number' or t == 'boolean'
end

-- Order keys deterministically: array part (1..n integers) first in numeric
-- order, then remaining keys sorted by (type-name, stringified value).
local function sorted_keys(tbl)
  -- Determine contiguous array length.
  local n = 0
  while tbl[n + 1] ~= nil do n = n + 1 end

  local arr, rest = {}, {}
  for i = 1, n do arr[i] = i end
  for k in pairs(tbl) do
    local is_arr_idx = type(k) == 'number' and k == math.floor(k)
      and k >= 1 and k <= n
    if not is_arr_idx then rest[#rest + 1] = k end
  end
  table.sort(rest, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    if ta == 'number' then return a < b end
    return tostring(a) < tostring(b)
  end)

  local keys = {}
  for _, k in ipairs(arr) do keys[#keys + 1] = k end
  for _, k in ipairs(rest) do keys[#keys + 1] = k end
  return keys, n
end

-- Format a key as a Lua table-constructor key prefix, e.g. `foo = ` or
-- `["weird key"] = ` or `[3] = `. Returns nil for unserializable keys.
local function format_key(k)
  if is_ident(k) then
    return k .. ' = '
  elseif type(k) == 'string' then
    return '[' .. quote_string(k) .. '] = '
  elseif type(k) == 'number' then
    return '[' .. format_number(k) .. '] = '
  elseif type(k) == 'boolean' then
    return '[' .. tostring(k) .. '] = '
  end
  return nil  -- table/function/userdata keys: skip gracefully.
end

local format_value  -- forward decl

-- Serialize a table body to a Lua constructor. `seen` guards against cycles.
local function format_table(tbl, seen)
  if seen[tbl] then return '{}' end  -- break cycles gracefully
  seen[tbl] = true

  local keys, n = sorted_keys(tbl)
  local parts = {}
  for _, k in ipairs(keys) do
    local v = tbl[k]
    if is_serializable_value(v) then
      local is_array_elem = type(k) == 'number' and k >= 1 and k <= n
        and k == math.floor(k)
      local vs = format_value(v, seen)
      if vs ~= nil then
        if is_array_elem then
          parts[#parts + 1] = vs
        else
          local ks = format_key(k)
          if ks then parts[#parts + 1] = ks .. vs end
        end
      end
    end
    -- non-serializable values silently skipped
  end

  seen[tbl] = nil
  if #parts == 0 then return '{}' end
  return '{ ' .. table.concat(parts, ', ') .. ' }'
end

format_value = function(v, seen)
  local t = type(v)
  if t == 'table' then
    return format_table(v, seen)
  elseif t == 'string' then
    return quote_string(v)
  elseif t == 'number' then
    return format_number(v)
  elseif t == 'boolean' then
    return tostring(v)
  end
  return nil  -- not serializable
end

-- Deterministic Lua source: `return { ... }`. Round-trips through deserialize.
function M.serialize(tbl)
  if type(tbl) ~= 'table' then
    return 'return ' .. (format_value(tbl, {}) or 'nil')
  end
  return 'return ' .. format_table(tbl, {})
end

-- ── deserialization ───────────────────────────────────────────────────────--

-- Safely load serialized source in a sandbox with NO global access.
-- Returns table or nil,err. Never raises.
function M.deserialize(str)
  if type(str) ~= 'string' then return nil, 'not a string' end
  local chunk, err = loadstring(str, '@user_settings')
  if not chunk then return nil, err or 'parse error' end

  -- Sandbox: empty environment, no access to globals.
  if setfenv then
    setfenv(chunk, {})            -- Lua 5.1 / LuaJIT
  end
  -- (On 5.2+ a sandbox would need load(..., 't', {}); we target 5.1.)

  local ok, result = pcall(chunk)
  if not ok then return nil, tostring(result) end
  if type(result) ~= 'table' then return nil, 'not a table' end
  return result
end

-- ── path ──────────────────────────────────────────────────────────────────--

-- Default settings file path. nil when windower is absent (headless tests).
function M.path()
  if _G.windower and windower.addon_path then
    return windower.addon_path .. 'data/user_settings.lua'
  end
  return nil
end

-- ── merge ─────────────────────────────────────────────────────────────────--

-- Deep-merge `src` onto a fresh copy of `dst` (defaults), backfilling any
-- section missing from `src`. Tables recurse; scalars from src win.
local function merge_onto(dst, src)
  if type(src) ~= 'table' then return dst end
  for k, v in pairs(src) do
    if type(v) == 'table' and type(dst[k]) == 'table' then
      merge_onto(dst[k], v)
    else
      dst[k] = v
    end
  end
  return dst
end

-- Public: merge a (possibly partial) settings table onto fresh defaults.
function M.merge(partial)
  return merge_onto(M.defaults(), partial)
end

-- ── load / save ───────────────────────────────────────────────────────────--

-- Read whole file; returns contents or nil.
local function read_file(path)
  local fh = io.open(path, 'r')
  if not fh then return nil end
  local body = fh:read('*a')
  fh:close()
  return body
end

-- Load settings. Missing/unreadable/corrupt → defaults (warn on corrupt).
-- Loaded settings are merged onto defaults so new sections are backfilled.
function M.load(path)
  path = path or M.path()
  if not path then return M.defaults() end

  local body = read_file(path)
  if not body then
    return M.defaults()  -- missing/unreadable: silently use defaults
  end

  local parsed, err = M.deserialize(body)
  if not parsed then
    logmsg.warn('user settings corrupt (%s); using defaults', tostring(err))
    return M.defaults()
  end

  return M.merge(parsed)
end

-- Save settings. nil path → M.path(); no path available → false,'no path'.
-- Writes serialize(tbl) safely (temp file + rename when possible).
function M.save(tbl, path)
  path = path or M.path()
  if not path then return false, 'no path' end

  local body = M.serialize(tbl)
  local tmp = path .. '.tmp'

  local ok, err = pcall(function()
    local fh, e = io.open(tmp, 'w')
    if not fh then error(e or 'open failed', 0) end
    fh:write(body)
    fh:close()
    os.remove(path)             -- rename fails on Windows if target exists
    local rok, rerr = os.rename(tmp, path)
    if not rok then
      -- Fallback: rename failed (e.g. cross-volume tmp); write directly.
      local fh2, e2 = io.open(path, 'w')
      if not fh2 then error(rerr or e2 or 'rename failed', 0) end
      fh2:write(body)
      fh2:close()
      os.remove(tmp)
    end
  end)

  if not ok then return false, tostring(err) end
  return true, path
end

return M
