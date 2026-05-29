-- emitter.lua — write GearSwap-compatible sets Lua to disk.
--
-- Output shape:
--   return function(sets, set_combine)
--     sets.idle              = { main='...', head='...', ... }
--     sets.engaged           = { ... }
--     sets.precast.FC        = { ... }
--     sets.precast.WS['Savage Blade'] = { ... }
--     sets.midcast           = { ... }
--   end
--
-- User's hand-edited <Char>_<JOB>.lua includes this sidecar inside
-- init_gear_sets():
--   local apply = include('AutoGear_<JOB>_sets.lua')
--   apply(sets, set_combine)
--
-- All hand-written hooks (precast/midcast/job_state_change/etc.) are
-- preserved untouched across regenerations.

local M = {}

-- GearSwap slot keys we emit (in canonical order for stable diffs).
local SLOT_ORDER = {
  'main','sub','ranged','ammo',
  'head','neck','ear1','ear2',
  'body','hands','ring1','ring2',
  'back','waist','legs','feet',
}

-- Exposed so the diff engine (lib/diff) can iterate slots in the same
-- canonical order for deterministic per-slot diffs without re-declaring it.
M.SLOT_ORDER = SLOT_ORDER

-- ── Lua-literal formatting ──────────────────────────────────────────────────

local function quote_string(s)
  -- Single quotes; escape internal single quotes and backslashes.
  s = s:gsub('\\', '\\\\'):gsub("'", "\\'")
  return "'"..s.."'"
end

-- Augment list → Lua array literal. Strings emitted verbatim (no reordering).
local function format_augments(augs)
  if not augs or #augs == 0 then return nil end
  local parts = {}
  for _, a in ipairs(augs) do parts[#parts+1] = quote_string(a) end
  return '{'..table.concat(parts, ', ')..'}'
end

-- One slot's right-hand-side value.
local function format_item(owned)
  if not owned then return nil end
  if owned.augments and #owned.augments > 0 then
    return ('{ name='..quote_string(owned.name)..', augments='..format_augments(owned.augments)..' }')
  else
    return quote_string(owned.name)
  end
end

-- A full slot→item table.
local function format_set(assignment, indent)
  indent = indent or '  '
  local lines = { '{' }
  for _, slot in ipairs(SLOT_ORDER) do
    local owned = assignment[slot]
    if owned then
      lines[#lines+1] = ('%s  %s=%s,'):format(indent, slot, format_item(owned))
    end
  end
  lines[#lines+1] = indent..'}'
  return table.concat(lines, '\n')
end

-- ── Public ──────────────────────────────────────────────────────────────────

-- spec = {
--   job             = 'WAR',
--   char            = 'CharName',
--   inventory_hash  = '...',
--   autogear_version = '0.1.0',
--   sets = {
--     -- path is a dotted address into GearSwap's sets namespace
--     { path = 'sets.idle',                            assignment = {...} },
--     { path = 'sets.engaged',                         assignment = {...} },
--     { path = 'sets.precast.FC',                      assignment = {...} },
--     { path = "sets.precast.WS['Savage Blade']",      assignment = {...} },
--     { path = 'sets.midcast',                         assignment = {...} },
--   },
-- }
function M.format(spec)
  local lines = {}
  local push = function(s) lines[#lines+1] = s end

  push(('-- AutoGear generated sets for %s (v%s)'):format(spec.job, spec.autogear_version or '?'))
  push(('-- char=%s  inventory_hash=%s  generated_at=%d'):format(
    spec.char or '?', spec.inventory_hash or '?', os.time()))
  push('-- DO NOT EDIT — overwritten on every //ag build.')
  push('-- User customizations belong in <Char>_<JOB>.lua outside this include.')
  push('')
  push('return function(sets, set_combine)')

  -- Ensure parent namespaces exist for nested paths.
  -- We emit `sets.precast = sets.precast or {}` etc. once per top-level.
  --
  -- Tokenize the path into segments where each segment is either:
  --   * a dotted identifier ('sets', 'midcast', 'pet', 'bp', ...), or
  --   * a bracket-quoted key   ("['Astral Flow']", "['Earthen Armor']").
  -- A bracket segment is appended to the previous prefix WITHOUT a leading
  -- dot, while identifier segments after the first one get a dot. This
  -- handles arbitrary depth and any number of bracket-keys per level
  -- (e.g. `sets.midcast.pet.bp['Astral Flow']['Earthen Armor']`).
  local function tokenize(path)
    local segs = {}
    local i = 1
    while i <= #path do
      local c = path:sub(i, i)
      if c == '[' then
        local close = path:find(']', i, true)
        if not close then break end
        segs[#segs+1] = { kind = 'bracket', text = path:sub(i, close) }
        i = close + 1
      elseif c == '.' then
        i = i + 1
      else
        local s, e = path:find('[^%.%[]+', i)
        if not s then break end
        segs[#segs+1] = { kind = 'ident', text = path:sub(s, e) }
        i = e + 1
      end
    end
    return segs
  end

  local function join(segs, n)
    local out = {}
    for i = 1, n do
      local seg = segs[i]
      if seg.kind == 'bracket' then
        out[#out+1] = seg.text
      else
        if i > 1 then out[#out+1] = '.' end
        out[#out+1] = seg.text
      end
    end
    return table.concat(out)
  end

  local emitted_parents = {}
  local function ensure_parents(path)
    local segs = tokenize(path)
    -- Emit each intermediate prefix (skip the leaf at #segs and skip the
    -- depth-1 bare 'sets' which GearSwap already provides).
    for i = 2, #segs - 1 do
      local chain = join(segs, i)
      if not emitted_parents[chain] then
        push(('  %s = %s or {}'):format(chain, chain))
        emitted_parents[chain] = true
      end
    end
  end

  for _, entry in ipairs(spec.sets or {}) do
    ensure_parents(entry.path)
    push(('  %s = %s'):format(entry.path, format_set(entry.assignment, '  ')))
  end

  push('end')
  push('')

  return table.concat(lines, '\n')
end

-- Ensure parent directory exists. Walks dotted path and mkdir's each segment.
-- Works on Windows (forward or backslash) and posix paths.
local function ensure_parent_dir(path)
  local parent = path:match('^(.*)[/\\][^/\\]+$')
  if not parent or parent == '' then return true end
  -- Try a sentinel write to detect existence; if fails, attempt mkdir.
  local probe = io.open(parent..'/.autogear_probe', 'w')
  if probe then probe:close(); os.remove(parent..'/.autogear_probe'); return true end
  -- mkdir via shell. Windows mkdir creates intermediates implicitly with cmd /c.
  local cmd
  if package.config:sub(1,1) == '\\' then
    cmd = ('cmd /c mkdir "%s" 2>nul'):format(parent:gsub('/', '\\'))
  else
    cmd = ('mkdir -p "%s" 2>/dev/null'):format(parent)
  end
  os.execute(cmd)
  return true
end

-- Atomic write: write body to disk via io.open (more reliable than Windower
-- files lib, which silently no-ops if the parent dir is missing). Caller is
-- expected to issue `//gs reload` after a successful write.
function M.write(spec, out_path)
  local body = M.format(spec)
  ensure_parent_dir(out_path)
  local fh, err = io.open(out_path, 'w')
  if not fh then return nil, err or 'open failed' end
  fh:write(body)
  fh:close()
  return out_path, body
end

-- Default destination inside GearSwap.
-- C:\Windower\addons\GearSwap\data\<char>\AutoGear_<JOB>_sets.lua
function M.default_path(char, job)
  local gs_data = windower.windower_path .. 'addons/GearSwap/data/'
  if char and char ~= '' then
    return gs_data .. char .. '/AutoGear_' .. job .. '_sets.lua'
  end
  return gs_data .. 'AutoGear_' .. job .. '_sets.lua'
end

return M
