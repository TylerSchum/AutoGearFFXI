-- items_merged.lua — lazy item DB.
--
-- Layered lookup:
--   1. items_overrides.lua — curated bedrock. Full schema with slots/stats/
--      unique/blocks/aug_slots; also hidden-stat deltas for REMA/relics.
--   2. Runtime parse (when windower is loaded):
--        - slots/level/jobs decoded from windower.res.items[id]
--        - stats parsed from windower.res.item_descriptions[id].en via
--          lib/desc_parser, then overlaid with the override deltas.
--
-- When windower is not present (pure-Lua tests, REPL), only entries that
-- live in items_overrides.lua are resolvable; everything else returns nil.
--
-- Lookup interface (mirrors the prior items_merged.lua so call sites in
-- solver.lua / build.lua / AutoGear.lua don't change):
--   db.lookup(name)  -> entry or nil
--   db[name_lower]   -> entry or nil  (via metatable)
--
-- Returned entry shape:
--   {
--     stats   = { KEY = value, ... },     -- merged stats
--     slots   = { 'head', ... },          -- equippable slot names
--     level   = N or nil,                 -- min level (item-side)
--     jobs    = bitmask | table | nil,    -- raw res.items.jobs
--     unique  = bool or nil,
--     blocks  = { 'legs', ... } or nil,
--     aug_slots = { ... } or nil,
--     latents = { ... } or nil,
--   }
--
-- A session cache is kept so repeated lookups are O(1). Negative results
-- (name not found anywhere) are cached as the sentinel `false` so we don't
-- re-parse on every poll.

local overrides    = require('data/items_overrides')
local desc_parser  = require('lib/desc_parser')
local stats_module = require('data/stats')

local M = {}

-- Session cache. Keys are lowercase names; values are entries or `false`
-- for known-missing names.
local cache = {}

-- Reverse map: lowercase item name -> id, built once from windower.res.items.
local name_to_id = nil

local function build_name_to_id()
  if name_to_id ~= nil then return end
  name_to_id = {}
  if not (windower and windower.res and windower.res.items) then return end
  for id, row in pairs(windower.res.items) do
    if type(row) == 'table' and row.en then
      name_to_id[row.en:lower()] = id
    end
  end
end

-- Decode windower.res.items slot bitmask into a list of slot names. The
-- bitmask convention is M.slot_bit from data/stats.lua. Some items (rings,
-- earrings) occupy both pair slots — we surface both.
local function decode_slots(slot_mask)
  if not slot_mask or slot_mask == 0 then return nil end
  local out = {}
  for name, bit in pairs(stats_module.slot_bit) do
    local b = 2 ^ bit
    -- bitwise AND via mod / floor
    if math.floor(slot_mask / b) % 2 == 1 then
      out[#out+1] = name
    end
  end
  if #out == 0 then return nil end
  return out
end

-- Merge two stat tables. `add` keys win per-key.
local function merge_stats(base, add)
  if not add then return base end
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(add) do out[k] = v end
  return out
end

-- Attempt to enrich an entry from windower.res. Safe to call when windower
-- is nil — returns nil in that case.
local function from_windower(name_lower)
  if not (windower and windower.res and windower.res.items) then return nil end
  build_name_to_id()
  local id = name_to_id[name_lower]
  if not id then return nil end
  local row = windower.res.items[id]
  if type(row) ~= 'table' then return nil end

  local entry = {
    stats = desc_parser.parse_id(id) or {},
    slots = decode_slots(row.slots),
    level = row.level,
    jobs  = row.jobs,
  }
  return entry
end

-- Resolve one item name into an entry (or nil if nothing has data for it).
local function resolve(name)
  if not name then return nil end
  local k = name:lower()

  local cached = cache[k]
  if cached ~= nil then
    if cached == false then return nil end
    return cached
  end

  local ov = overrides[k]
  local runtime = from_windower(k)

  -- Neither source has any data → cache as miss.
  if not ov and not runtime then
    cache[k] = false
    return nil
  end

  local entry
  if ov and not runtime then
    -- Pure-override entry. Shallow-copy so callers cannot mutate the
    -- shared module table accidentally.
    entry = {
      stats     = ov.stats and merge_stats(ov.stats, nil) or {},
      slots     = ov.slots,
      level     = ov.level,
      jobs      = ov.jobs,
      unique    = ov.unique,
      blocks    = ov.blocks,
      aug_slots = ov.aug_slots,
      latents   = ov.latents,
    }
  elseif runtime and not ov then
    entry = runtime
  else
    -- Both present: runtime is the base (parsed from tooltip), override
    -- stats win per-key. Override slots/level/jobs/etc. take precedence
    -- when set; otherwise fall back to the runtime-decoded version.
    entry = {
      stats     = merge_stats(runtime.stats or {}, ov.stats),
      slots     = ov.slots     or runtime.slots,
      level     = ov.level     or runtime.level,
      jobs      = ov.jobs      or runtime.jobs,
      unique    = ov.unique,
      blocks    = ov.blocks,
      aug_slots = ov.aug_slots,
      latents   = ov.latents,
    }
  end

  cache[k] = entry
  return entry
end

-- Explicit API used by solver.lua (lookup_db) and build.lua etc.
function M.lookup(name)
  return resolve(name)
end

-- Indexed access — solver / debug code does `db_t[name:lower()]`. Surface
-- that via a metatable so existing call sites keep working.
setmetatable(M, {
  __index = function(_, key)
    if type(key) ~= 'string' then return nil end
    return resolve(key)
  end,
})

-- Reset the session cache. Useful for tests that mutate the overrides table
-- in-place; not called by the addon itself.
function M.reset_cache()
  cache = {}
  name_to_id = nil
end

return M
