-- overrides.lua — pure, testable merge of user overrides onto a profile.
--
-- A profile is { set_type, constraints, objective, locks, excludes, ... }.
-- The user-overrides table (persisted at settings.overrides) is:
--   {
--     exclude = { "okuthroth", ... },           -- lowercased item names
--     lock    = { ring1 = "stikini ring +1" },  -- slot -> item name
--     min     = { ACC = 250, ... },             -- STAT -> constraint floor
--     prefer  = { STP = 0.5, ... },             -- STAT -> added objective weight
--   }
--
-- M.apply(profile, overrides) returns a NEW deep-copied profile with the
-- overrides merged in. It NEVER mutates the input profile (profiles come from
-- a shared registry — see test_profile_immutability).

local M = {}

-- Deep copy (plain-table recursion; scalars copied by value).
local function deep_copy(t)
  if type(t) ~= 'table' then return t end
  local out = {}
  for k, v in pairs(t) do
    if type(v) == 'table' then
      out[k] = deep_copy(v)
    else
      out[k] = v
    end
  end
  return out
end

-- Apply user overrides onto a fresh deep copy of `profile`.
-- `overrides` may be nil/empty → returns the unchanged deep copy.
-- `scan` (optional) is the list of owned items (state.last_scan.items). When
-- given, a lock resolves to the matching owned record so its augments/id/bag
-- flow into the emitted set (the emitter reads owned.augments); without it,
-- locks fall back to a name-only record.
function M.apply(profile, overrides, scan)
  local p = deep_copy(profile)
  if type(overrides) ~= 'table' then return p end

  -- ── exclude: union with existing excludes, dedupe, lowercase ──────────────
  if overrides.exclude then
    p.excludes = p.excludes or {}
    local seen = {}
    local merged = {}
    for _, name in ipairs(p.excludes) do
      local lower = tostring(name):lower()
      if not seen[lower] then
        seen[lower] = true
        merged[#merged + 1] = lower
      end
    end
    for _, name in ipairs(overrides.exclude) do
      local lower = tostring(name):lower()
      if not seen[lower] then
        seen[lower] = true
        merged[#merged + 1] = lower
      end
    end
    p.excludes = merged
  end

  -- ── lock: slot -> OwnedItem-shaped record ─────────────────────────────────
  -- The solver reads locked.name (db lookup + conflict checks) and uses
  -- locked.id/.bag for paired-slot collision; the emitter reads .augments.
  -- Resolve to the real owned record (carrying augments/id/bag) when a scan is
  -- provided; otherwise fall back to the minimal name-only record the solver
  -- still accepts.
  if overrides.lock then
    p.locks = p.locks or {}
    -- Build a name→owned lookup once (lowercased) for resolution.
    local owned_by_name
    if type(scan) == 'table' then
      owned_by_name = {}
      for _, owned in ipairs(scan) do
        if owned and owned.name then
          owned_by_name[tostring(owned.name):lower()] = owned
        end
      end
    end
    for slot, name in pairs(overrides.lock) do
      local match = owned_by_name and owned_by_name[tostring(name):lower()]
      if match then
        p.locks[slot] = deep_copy(match)
      else
        p.locks[slot] = { name = name }
      end
    end
  end

  -- ── min: create/set constraints[STAT].min, preserve existing max ──────────
  if overrides.min then
    p.constraints = p.constraints or {}
    for stat, value in pairs(overrides.min) do
      local c = p.constraints[stat]
      if not c then
        c = {}
        p.constraints[stat] = c
      end
      c.min = value
    end
  end

  -- ── prefer: ADD to objective[STAT] (sum, not replace) ─────────────────────
  if overrides.prefer then
    p.objective = p.objective or {}
    for stat, weight in pairs(overrides.prefer) do
      p.objective[stat] = (p.objective[stat] or 0) + weight
    end
  end

  return p
end

return M
