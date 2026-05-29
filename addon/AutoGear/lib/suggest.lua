-- suggest.lua — Bank Upgrade Suggestions engine (PURE, fully testable).
--
-- Scans bank (non-active) storage gear against the generated sets for the
-- active job+context and reports items that would improve those sets if
-- moved into an active wardrobe.
--
-- Strategy: solver-diff. We do NOT reimplement scoring. For each prepared
-- set entry we solve twice with the REAL solver:
--   baseline  = solve(active-only scan)
--   improved  = solve(active ++ bank scan)
-- Any slot whose improved pick is a BANK item that differs from baseline is
-- a genuine upgrade — the solver's legality/score logic gives us the
-- "exclude unusable by job/level" and "ignore non-improvements" rules for
-- free.
--
-- M.find_upgrades(ctx, prepared_entries, bank_items, opts) → suggestions list.
--   ctx              build ctx; ctx.scan = ACTIVE/equippable owned items.
--   prepared_entries list of { path, profile } (dw-resolved + override-applied;
--                    see build.prepared_entries).
--   bank_items       list of owned records from bank bags.
--   opts.suppressed  list of lowercased names OR a set { name=true } to ignore
--                    (persisted across sessions).
--   opts.dismissed   same forms; session-only "hide for now" — unioned with
--                    suppressed (either one hides the item).
--
-- Result: one suggestion per bank item that improves >= 1 set:
--   {
--     name, bag, id, augments,         -- the bank item
--     score_delta,                     -- best score_delta across its sets (rank key)
--     improves = {                     -- one per (set, slot) it improves
--       { set_path, slot, replaces, delta, score_delta }, ...
--     },
--   }
-- `replaces` is the baseline item displaced (an owned record) or nil (empty slot).
-- `delta` is a per-stat map = overlay(bank) - overlay(replaced) over the union.
-- Sorted by score_delta desc; stable tiebreak by name then bag.

local M = {}

-- Identity key for an owned record (id + bag uniquely identifies a scan rec).
local function rec_key(o)
  return tostring(o.id) .. '|' .. tostring(o.bag)
end

-- Effective stat vector of an owned item under a profile. Mirrors the
-- solver's base+augment overlay (latents are conditional and not needed for
-- a slot-swap delta — the displaced and replacement items share the context,
-- so base+augment captures the comparable difference).
local function stats_of(ctx, owned)
  if not owned then return {} end
  local db = ctx.items_db.lookup and ctx.items_db.lookup(owned.name)
            or ctx.items_db[(owned.name or ''):lower()]
  local base = db and db.stats or {}
  return ctx.overlay.overlay(base, owned.augments or {})
end

-- Per-stat delta over the union of two stat vectors: bank - replaced.
local function stat_delta(bank_stats, replaced_stats)
  local out = {}
  for k, v in pairs(bank_stats) do
    local d = v - (replaced_stats[k] or 0)
    if d ~= 0 then out[k] = d end
  end
  for k, v in pairs(replaced_stats) do
    if bank_stats[k] == nil and v ~= 0 then out[k] = -v end
  end
  return out
end

-- Weighted score delta under the profile's objective: sum w * (bank - replaced).
local function score_delta(objective, bank_stats, replaced_stats)
  local s = 0
  for stat, w in pairs(objective or {}) do
    local b = bank_stats[stat] or 0
    local r = replaced_stats[stat] or 0
    s = s + w * (b - r)
  end
  return s
end

-- Build a hidden-name set (lowercased) from one or more list/map sources.
-- Accepts list form { 'name', ... } and map form { ['name'] = true }.
local function build_hidden(...)
  local set = {}
  -- select() (not {...}/ipairs) so a nil source between non-nil ones is
  -- tolerated rather than truncating iteration.
  for i = 1, select('#', ...) do
    local src = select(i, ...)
    if type(src) == 'table' then
      for _, n in ipairs(src) do
        if type(n) == 'string' then set[n:lower()] = true end
      end
      for k, v in pairs(src) do
        if type(k) == 'string' and v then set[k:lower()] = true end
      end
    end
  end
  return set
end

function M.find_upgrades(ctx, prepared_entries, bank_items, opts)
  assert(ctx, 'suggest requires ctx')
  assert(ctx.scan, 'suggest requires ctx.scan (active owned items)')
  opts = opts or {}
  prepared_entries = prepared_entries or {}
  bank_items = bank_items or {}

  local solver = require('lib/solver')

  local hidden = build_hidden(opts.suppressed, opts.dismissed)

  -- Set of bank-record identity keys, so we can tell whether an improved
  -- slot pick came from the bank pool vs the active pool.
  local bank_set = {}
  for _, b in ipairs(bank_items) do bank_set[rec_key(b)] = b end

  -- Combined ctx (active ++ bank) for the "improved" solve. Shallow-copy ctx,
  -- swap only .scan so we never mutate the caller's ctx.
  local active_scan = ctx.scan
  local full_scan = {}
  for _, o in ipairs(active_scan) do full_scan[#full_scan+1] = o end
  for _, o in ipairs(bank_items) do full_scan[#full_scan+1] = o end

  local ctx_full = {}
  for k, v in pairs(ctx) do ctx_full[k] = v end
  ctx_full.scan = full_scan

  -- Aggregate suggestions keyed by bank-record identity.
  local agg = {}        -- key -> suggestion
  local order = {}      -- insertion order of keys (for stable build)

  for _, entry in ipairs(prepared_entries) do
    local profile = entry.profile
    local baseline = solver.build_set(ctx, profile).assignment
    local improved = solver.build_set(ctx_full, profile).assignment

    for slot, imp_item in pairs(improved) do
      local key = rec_key(imp_item)
      local bank_item = bank_set[key]
      if bank_item then
        local base_item = baseline[slot]
        -- A real upgrade: improved slot is a bank item AND it differs from
        -- the baseline pick (different record or baseline empty).
        local differs = not base_item
          or base_item.id ~= imp_item.id or base_item.bag ~= imp_item.bag
        if differs and not hidden[(bank_item.name or ''):lower()] then
          local bstats = stats_of(ctx, bank_item)
          local rstats = stats_of(ctx, base_item)   -- {} when base_item nil
          local sd = score_delta(profile.objective, bstats, rstats)
          -- Only record genuine improvements (positive weighted delta).
          if sd > 0 then
            local sug = agg[key]
            if not sug then
              sug = {
                name      = bank_item.name,
                bag       = bank_item.bag,
                id        = bank_item.id,
                augments  = bank_item.augments,
                score_delta = sd,
                improves  = {},
              }
              agg[key] = sug
              order[#order+1] = key
            end
            sug.improves[#sug.improves+1] = {
              set_path    = entry.path,
              slot        = slot,
              replaces    = base_item,   -- may be nil
              delta       = stat_delta(bstats, rstats),
              score_delta = sd,
            }
            if sd > sug.score_delta then sug.score_delta = sd end
          end
        end
      end
    end
  end

  -- Collect, then sort each suggestion's `improves` deterministically
  -- (by set_path then slot) and the suggestion list by score_delta desc with
  -- stable tiebreak (name, bag).
  local out = {}
  for _, key in ipairs(order) do
    local sug = agg[key]
    table.sort(sug.improves, function(a, b)
      if a.set_path ~= b.set_path then return a.set_path < b.set_path end
      return a.slot < b.slot
    end)
    out[#out+1] = sug
  end

  table.sort(out, function(a, b)
    if a.score_delta ~= b.score_delta then return a.score_delta > b.score_delta end
    if a.name ~= b.name then return a.name < b.name end
    return tostring(a.bag) < tostring(b.bag)
  end)

  return out
end

return M
