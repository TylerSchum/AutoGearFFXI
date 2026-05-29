-- fixtures_synthetic.lua — helpers for building inline synthetic items + mock DB.
--
-- Use these instead of curated fixtures when the test cares about solver
-- behavior in the abstract (e.g. constraint math, domination, monotonicity).
-- Synthetic items have unique IDs by name and stay independent of LSB DB
-- changes.

local M = {}

-- Auto-incrementing id pool so synthetic items never collide.
local next_id = 90000

-- Build a synthetic OwnedItem (scan record) — what the solver sees in ctx.scan.
function M.owned(name, augments, bag)
  next_id = next_id + 1
  return {
    id        = next_id,
    name      = name,
    slot_mask = 0,
    level     = 1,
    jobs_mask = 0,    -- 0 = unknown, solver permissive
    bag       = bag or 'wardrobe',
    bag_slot  = next_id % 80,
    count     = 1,
    augments  = augments or {},
  }
end

-- Build a synthetic items-DB entry — what items_db[name:lower()] returns.
-- `slots` = list of slot names; `stats` = stat map; `opts` = {unique, blocks, latents}.
function M.entry(slots, stats, opts)
  opts = opts or {}
  return {
    slots   = slots,
    stats   = stats or {},
    unique  = opts.unique or false,
    blocks  = opts.blocks,
    latents = opts.latents,
  }
end

-- Build a mock items_db (a name→entry map with a lookup() method).
-- `defs` is a list of { owned, entry } pairs OR a name→entry map directly.
function M.mock_db(defs)
  local db = {}
  for k, v in pairs(defs) do
    if type(k) == 'string' then
      db[k:lower()] = v
    elseif type(k) == 'number' and type(v) == 'table' and v[1] and v[2] then
      -- list form: { {owned, entry}, ... }
      db[v[1].name:lower()] = v[2]
    end
  end
  function db.lookup(name)
    if not name then return nil end
    return db[name:lower()]
  end
  return db
end

-- Convenience: build a ctx ready for solver.build_set().
function M.ctx(opts)
  opts = opts or {}
  local overlay = require('addon/AutoGear/lib/stat_overlay')
  local stats   = require('addon/AutoGear/data/stats')
  return {
    job         = opts.job or 'WAR',
    level       = opts.level or 99,
    sub_job     = opts.sub_job,
    sub_level   = opts.sub_level or 0,
    items_db    = assert(opts.items_db, 'ctx needs items_db'),
    stats_keys  = stats,
    scan        = opts.scan or {},
    overlay     = overlay,
  }
end

-- Helper: total objective score for an assignment given a profile.
function M.objective_score(ctx, assignment, profile)
  local overlay = require('addon/AutoGear/lib/stat_overlay')
  local total = 0
  for _, owned in pairs(assignment) do
    local db = ctx.items_db.lookup and ctx.items_db.lookup(owned.name)
              or ctx.items_db[owned.name:lower()]
    local base = db and db.stats or {}
    local merged = overlay.overlay(base, owned.augments or {})
    for k, w in pairs(profile.objective or {}) do
      if merged[k] then total = total + merged[k] * w end
    end
  end
  return total
end

-- Helper: compute stat total across an assignment.
function M.stat_total(ctx, assignment, stat_key)
  local overlay = require('addon/AutoGear/lib/stat_overlay')
  local total = 0
  for _, owned in pairs(assignment) do
    local db = ctx.items_db.lookup and ctx.items_db.lookup(owned.name)
              or ctx.items_db[owned.name:lower()]
    local base = db and db.stats or {}
    local merged = overlay.overlay(base, owned.augments or {})
    if merged[stat_key] then total = total + merged[stat_key] end
  end
  return total
end

-- Monotonicity helper: solve baseline, then solve with new_owned added,
-- assert that objective score does NOT decrease.
function M.assert_upgrade_monotonic(h, solver, ctx, profile, new_owned)
  local r0 = solver.build_set(ctx, profile)
  local s0 = M.objective_score(ctx, r0.assignment, profile)

  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new_owned
  local new_ctx = {}
  for k, v in pairs(ctx) do new_ctx[k] = v end
  new_ctx.scan = new_scan

  local r1 = solver.build_set(new_ctx, profile)
  local s1 = M.objective_score(new_ctx, r1.assignment, profile)

  if s1 < s0 - 1e-6 then
    error(string.format(
      'monotonicity violated: adding %s dropped score %.4f → %.4f',
      new_owned.name, s0, s1
    ), 2)
  end
end

return M
