-- solver.lua — constraint solver v1.
--
-- Pipeline (per (job, set_type, profile)):
--   1. filter      candidates per slot by job/level/set-relevance
--   2. dominate    drop strictly-worse items for this profile
--   3. greedy      pick top-scoring item per slot (rings/earrings = top-2 pair)
--   4. repair      iteratively swap to satisfy violated hard constraints
--   5. polish      1-opt local search for objective improvement
--
-- Input:
--   ctx = {
--     job, level,
--     items_db,       -- data/items.lua table
--     stats_keys,     -- data/stats.lua module
--     scan,           -- list of OwnedItem records from scanner.lua
--     overlay,        -- lib/stat_overlay module
--   }
--   profile = { set_type, constraints, objective, locks, excludes }
--
-- Output:
--   { assignment = { slot_name = OwnedItem }, relaxations = {...}, iters = N }

local jobs_enum = require('data/jobs_enum')

local M = {}

-- Set-type → activated tagged-latent tags map. Profiles can override this
-- by setting profile.latent_tags = { 'TAG1', 'TAG2', ... }.
local SET_TYPE_LATENT_TAGS = {
  engaged       = { WEAPON_DRAWN = true },
  ranged_tp     = { WEAPON_DRAWN = true },
  precast_ws    = { WEAPON_DRAWN = true, DURING_WS = true, TP_OVER = true },
  precast_fc    = { WEAPON_DRAWN = true },
  midcast       = { WEAPON_DRAWN = true },
  ja            = { WEAPON_DRAWN = true },
  idle          = { WEAPON_SHEATHED = true },
  dt            = { },
}

-- AutoGear does NOT swap main/sub/ranged in generated sets.
-- Reason: weapon swap resets TP, so swapping these slots on engaged/precast
-- would destroy TP arriving at a WS. The user manages weapon choice via
-- their own hotkey/macro workflow. Ammo CAN swap (no TP cost) and is
-- worth optimizing per set.
local SLOT_ORDER = {
  'ammo',
  'head','neck','ear1','ear2',
  'body','hands','ring1','ring2',
  'back','waist','legs','feet',
}

local PAIRED_SLOTS = { ear1=true, ear2=true, ring1=true, ring2=true }

-- Slot pairs (left, right) — used for slot2-only pool construction and
-- for paired-slot repair swaps.
local SLOT_PAIRS = {
  ring = { 'ring1', 'ring2' },
  ear  = { 'ear1', 'ear2' },
}

-- Per-stat aggregator. Default: 'sum' (FFXI norm — additive across slots).
-- 'max' = highest single source wins (no stacking). MOVE_SPEED is the
-- canonical max-wins stat in FFXI.
local STAT_AGGREGATOR = {
  MOVE_SPEED = 'max',
}

-- Tiebreak per-stat contribution soft-cap. Prevents a cursed-large stat
-- value (e.g. STR=2000 on a useless filler item) from dominating a true
-- objective tie. Cap is intentionally generous: any reasonable item under
-- this threshold contributes its full weighted value.
local TIEBREAK_PER_STAT_CAP = 5.0

-- ── Helpers ────────────────────────────────────────────────────────────────

local function lookup_db(ctx, owned_item)
  local db_t = ctx.items_db
  if db_t.lookup then return db_t.lookup(owned_item.name) end
  return db_t[(owned_item.name or ''):lower()]
end

-- Jobs with innate Dual Wield support as main job.
local INNATE_DW_MAIN = { NIN=true, DNC=true, THF=true, BLU=true }
-- Subjobs that grant Dual Wield to ANY main.
local DW_GRANTING_SUB = { NIN=true, DNC=true }

local function can_dual_wield(ctx)
  if INNATE_DW_MAIN[ctx.job] then return true end
  if DW_GRANTING_SUB[ctx.sub_job] then return true end
  return false
end

-- Decide if a latent record applies given the player context + set type.
-- Returns true if the latent's stat should be added to the item's effective
-- stat vector; false otherwise.
local function latent_applies(ctx, profile, lat)
  -- STATIC latents depend only on player constants.
  if lat.kind == 'static' then
    if lat.tag == 'JOB_LEVEL_BELOW' then
      return (ctx.level or 0) < lat.param
    elseif lat.tag == 'JOB_LEVEL_ABOVE' then
      return (ctx.level or 0) > lat.param
    elseif lat.tag == 'MAINJOB' then
      return jobs_enum.id(ctx.job) == lat.param
    elseif lat.tag == 'SUBJOB' then
      return jobs_enum.id(ctx.sub_job) == lat.param
    elseif lat.tag == 'NATION_CITIZEN' then
      -- ctx.nation not yet tracked; treat as off to avoid false positives.
      return false
    end
    return false
  end

  -- TAGGED latents depend on set type / runtime activation.
  if lat.kind == 'tagged' then
    -- LOW-2: HP/MP threshold latents are tagged but parameter-driven.
    -- They fire when the live HP/MP percentage is below the threshold the
    -- LSB data declares for the item.
    if lat.tag == 'HP_UNDER_PERCENT' then
      local pct = (ctx.player and ctx.player.hp_pct) or ctx.hp_pct
      if pct == nil then return false end
      return pct < (lat.param or 0)
    elseif lat.tag == 'MP_UNDER_PERCENT' then
      local pct = (ctx.player and ctx.player.mp_pct) or ctx.mp_pct
      if pct == nil then return false end
      return pct < (lat.param or 0)
    end
    -- Profile-level override wins
    local tag_map = profile and profile.latent_tags
    if tag_map and tag_map[lat.tag] then return true end
    -- Otherwise consult set-type default map
    local defaults = SET_TYPE_LATENT_TAGS[profile and profile.set_type] or {}
    return defaults[lat.tag] == true
  end

  return false
end

local function stats_for(ctx, owned_item, profile)
  local db = lookup_db(ctx, owned_item)
  local base = db and db.stats or {}
  local merged = ctx.overlay.overlay(base, owned_item.augments)

  -- Latent overlays (LSB-sourced conditional bonuses).
  if db and db.latents then
    for _, lat in ipairs(db.latents) do
      if latent_applies(ctx, profile, lat) then
        merged[lat.stat] = (merged[lat.stat] or 0) + lat.value
      end
    end
  end

  -- Zero out DW if the job/sub combo can't dual wield — prevents solver
  -- from picking Suppanomimi / Reiki Yotai when DW is useless.
  if merged.DW and not can_dual_wield(ctx) then
    merged.DW = nil
  end
  return merged
end

local function slots_of(ctx, owned_item)
  local db = lookup_db(ctx, owned_item)
  if db and db.slots then return db.slots end
  return {}
end

-- Score one item by profile objective.
local function score_item(item_stats, objective)
  local s = 0
  for k, w in pairs(objective) do
    local v = item_stats[k]
    if v then s = s + v * w end
  end
  return s
end

-- LOW-4: tiebreak score with per-stat soft cap. Prevents a single huge stat
-- value (e.g. STR=2000 on an otherwise useless item) from flipping a
-- legitimate primary tie by orders of magnitude.
local function tiebreak_score(item_stats, tiebreak)
  local s = 0
  for k, w in pairs(tiebreak) do
    local v = item_stats[k]
    if v then
      local contrib = v * w
      -- Symmetric soft cap: clamp absolute value into [-CAP, +CAP].
      if contrib > TIEBREAK_PER_STAT_CAP then
        contrib = TIEBREAK_PER_STAT_CAP
      elseif contrib < -TIEBREAK_PER_STAT_CAP then
        contrib = -TIEBREAK_PER_STAT_CAP
      end
      s = s + contrib
    end
  end
  return s
end

-- MED-8 helper: when objective is empty, fall back to a per-constraint
-- "how much does this item help reach the floor / stay under the cap" score
-- so the solver still chooses sensibly instead of returning empty slots.
-- For a `min` constraint we reward positive contribution; for a `max` we
-- reward staying ≤ 0 (and never penalize an item for lacking the stat —
-- absence is just 0).
local function constraint_fallback_score(item_stats, constraints)
  if not constraints then return 0 end
  local s = 0
  for stat, c in pairs(constraints) do
    local v = item_stats[stat] or 0
    if c.min ~= nil then
      -- reward items that contribute toward a positive floor; for a
      -- negative-min (rare) reward more-negative contributions.
      if c.min >= 0 then
        if v > 0 then s = s + v end
      else
        if v < 0 then s = s - v end
      end
    end
    if c.max ~= nil then
      -- reward items that stay under a positive cap or, for a negative-max
      -- (DT family), reward more-negative contributions toward the cap.
      if c.max < 0 then
        if v < 0 then s = s - v end
      end
    end
  end
  return s
end

-- Are all weights in the objective zero / table empty?
local function objective_is_empty(objective)
  if not objective then return true end
  for _, w in pairs(objective) do
    if w ~= 0 then return false end
  end
  return true
end

-- Aggregate stat vector of an assignment. Per-stat aggregator from
-- STAT_AGGREGATOR (default 'sum'; MOVE_SPEED uses 'max' — highest single
-- source wins in the FFXI engine).
local function sum_assignment(ctx, assignment, profile)
  local totals = {}
  for _, owned in pairs(assignment) do
    local sv = stats_for(ctx, owned, profile)
    for k, v in pairs(sv) do
      if STAT_AGGREGATOR[k] == 'max' then
        if totals[k] == nil or v > totals[k] then totals[k] = v end
      else
        totals[k] = (totals[k] or 0) + v
      end
    end
  end
  return totals
end

-- Constraint check. Returns list of violations { stat, kind, current, bound }.
--
-- `min`/`max` are interpreted by SIGN of the bound, not raw comparison:
--   * positive bound (HASTE max=0.25): `max` means "value beyond +0.25 is
--     wasted" — violation when current > bound.
--   * negative bound (PDT max=-0.50): the FFXI engine caps mitigation at
--     -50% reduction, so a value MORE negative than -0.50 is wasted —
--     violation when current < bound (e.g. -0.60 < -0.50).
--   * min works symmetrically: positive bound (ACC min=250) → fire when
--     current is below; negative bound is unusual but handled.
local function check_constraints(totals, constraints)
  local violations = {}
  for stat, c in pairs(constraints) do
    local cur = totals[stat] or 0
    if c.max ~= nil then
      local overshoot = (c.max >= 0 and cur > c.max) or (c.max < 0 and cur < c.max)
      if overshoot then
        violations[#violations+1] = { stat=stat, kind='max', current=cur, bound=c.max }
      end
    end
    if c.min ~= nil then
      local deficit = (c.min >= 0 and cur < c.min) or (c.min < 0 and cur > c.min)
      if deficit then
        violations[#violations+1] = { stat=stat, kind='min', current=cur, bound=c.min }
      end
    end
  end
  return violations
end

-- Item A dominates B on the profile's relevant stat axes?
-- Per-axis "better" direction. For most stats higher = better; for the
-- damage-taken family lower = better (more negative = more mitigation).
-- We use the sign of the profile's objective weight as the source of truth:
--   weight > 0 → higher is better (HASTE, DA, WSD, ACC)
--   weight < 0 → lower is better  (DT, PDT, MDT, BDT, ENMITY-when-DD)
-- Stats only in constraints (no objective weight) use the bound sign:
--   max=-0.50 → lower is "more constrained", higher = better-within-cap
-- Returns +1 if higher-is-better on this axis, -1 otherwise.
-- *DT family: lower (more-negative) values are always better — they encode
-- damage taken, so a max=0 PDT constraint still means "less is better".
-- ENMITY is intentionally NOT in this set: its direction is profile-dependent
-- (DDs minimize it, tanks maximize) and the objective-weight branch already
-- captures the tank case.
local LOWER_IS_BETTER_STATS = {
  PDT = true, MDT = true, DT = true, BDT = true,
}

M.axis_direction = function(profile, stat)
  local w = (profile.objective or {})[stat]
  if w then
    return w >= 0 and 1 or -1
  end
  local c = (profile.constraints or {})[stat]
  if c then
    local bound = c.max or c.min
    if bound and bound < 0 then return -1 end
    -- CRIT-7: max=0 (or any non-negative bound) on a *DT-family stat still
    -- means lower is better — the constraint caps overshoot at the engine
    -- cap, but per-axis ranking is unambiguous: more negative = more mitigation.
    if LOWER_IS_BETTER_STATS[stat] then return -1 end
  end
  return 1
end
local axis_direction = M.axis_direction

local function dominates(a_stats, b_stats, profile)
  -- MED-2: tiebreak axes participate in dominance — they can BLOCK
  -- domination (so a primary tie + tiebreak win is not lost to the prune)
  -- but they do NOT drive domination by themselves. Strictness is only
  -- earned on objective/constraint axes; tiebreak axes only need to be
  -- at-least-as-good.
  local primary_axes, all_axes = {}, {}
  for k in pairs(profile.constraints or {}) do
    primary_axes[k] = true; all_axes[k] = true
  end
  for k in pairs(profile.objective  or {}) do
    primary_axes[k] = true; all_axes[k] = true
  end
  for k in pairs(profile.tiebreak   or {}) do
    all_axes[k] = true
  end

  local strict = false
  for k in pairs(all_axes) do
    local av = a_stats[k] or 0
    local bv = b_stats[k] or 0
    local dir = axis_direction(profile, k)
    -- For a to dominate b on this axis, a must be >= b in the "better"
    -- direction. dir=1 → a >= b; dir=-1 → a <= b.
    if dir == 1 then
      if av < bv then return false end
      if av > bv and primary_axes[k] then strict = true end
    else
      if av > bv then return false end
      if av < bv and primary_axes[k] then strict = true end
    end
  end
  return strict
end

-- ── Stage 1: filter ─────────────────────────────────────────────────────────

-- True if owned_item is equippable by the player's main job.
-- windower.res.items[id].jobs is one of:
--   - integer bitmask (job_id 1=WAR bit, etc.)
--   - table of job-id → true (modern res versions)
--   - table list of job-ids
-- Handle all forms. Empty/missing = permissive.
local function job_can_equip(ctx, owned)
  local mask = owned.jobs_mask
  if mask == nil or mask == 0 then return true end
  local job_id = jobs_enum.id(ctx.job)
  if not job_id then return true end

  if type(mask) == 'table' then
    -- Disambiguate: list-form (values are job-id numbers) vs set-form
    -- (values are booleans keyed by job-id). Check element 1: if it's a
    -- number, it's the list form. If it's nil/boolean, treat as set.
    if type(mask[1]) == 'number' then
      for _, v in ipairs(mask) do
        if v == job_id then return true end
      end
      return false
    end
    -- Set form: {[1]=true, [11]=true, ...}
    return mask[job_id] == true
  end

  if type(mask) == 'number' then
    local bit = 2 ^ job_id
    local masked = mask % (bit * 2)
    return masked >= bit
  end

  return true   -- unknown shape; don't filter
end

-- Item-level gate: items_db entry may carry a `level` field (LSB-sourced
-- gear has it). Player can't equip an item whose level exceeds their job
-- level. Items missing a level entry are permissive.
local function level_ok(ctx, owned)
  local db = lookup_db(ctx, owned)
  if not db then return true end
  local req = db.level
  if not req or req == 0 then return true end
  return req <= (ctx.level or 99)
end

local function filter_for_slot(ctx, profile, slot_name)
  local pool = {}
  local excludes = profile.excludes or {}
  local exclude_set = {}
  for _, name in ipairs(excludes) do exclude_set[name:lower()] = true end

  for _, owned in ipairs(ctx.scan) do
    if not exclude_set[owned.name:lower()]
       and job_can_equip(ctx, owned)
       and level_ok(ctx, owned)
    then
      local slots = slots_of(ctx, owned)
      for _, s in ipairs(slots) do
        if s == slot_name then
          pool[#pool+1] = owned
          break
        end
      end
    end
  end
  return pool
end

-- ── Stage 2: domination prune ───────────────────────────────────────────────

local function prune_dominated(pool, profile, ctx)
  if #pool < 2 then return pool end
  local with_stats = {}
  for _, item in ipairs(pool) do
    with_stats[#with_stats+1] = { item = item, stats = stats_for(ctx, item, profile) }
  end

  local survivors = {}
  for i, a in ipairs(with_stats) do
    local dominated = false
    for j, b in ipairs(with_stats) do
      if i ~= j and dominates(b.stats, a.stats, profile) then
        dominated = true
        break
      end
    end
    if not dominated then survivors[#survivors+1] = a.item end
  end
  return survivors
end

-- MED-7: build the candidate pool for a paired slot (ring/ear). Items can
-- legally declare slots {'ring1'}, {'ring2'}, OR {'ring1','ring2'}; the old
-- code only filtered for slot1 and silently dropped slot2-only items.
-- Union the two slot pools and dedup by scan-record identity (id+bag).
local function paired_pool(ctx, profile, slot1, slot2)
  local pool1 = filter_for_slot(ctx, profile, slot1)
  local pool2 = filter_for_slot(ctx, profile, slot2)
  local seen = {}
  local merged = {}
  for _, o in ipairs(pool1) do
    local k = tostring(o.id) .. '|' .. tostring(o.bag)
    if not seen[k] then seen[k] = true; merged[#merged+1] = o end
  end
  for _, o in ipairs(pool2) do
    local k = tostring(o.id) .. '|' .. tostring(o.bag)
    if not seen[k] then seen[k] = true; merged[#merged+1] = o end
  end
  local pruned = prune_dominated(merged, profile, ctx)
  -- MED-6: pruning can drop the only non-colliding sibling for a unique-by-name
  -- top pick. Re-add one representative per distinct NAME (lowest-id) from the
  -- raw merged list so pick_pair has fallback options to fill the second slot.
  local present = {}
  for _, o in ipairs(pruned) do
    present[(o.name or '') .. '|' .. tostring(o.id) .. '|' .. tostring(o.bag)] = true
  end
  local name_seen = {}
  for _, o in ipairs(pruned) do name_seen[o.name or ''] = true end
  for _, o in ipairs(merged) do
    local nm = o.name or ''
    if not name_seen[nm] then
      name_seen[nm] = true
      pruned[#pruned+1] = o
    end
  end
  return pruned
end

-- ── Stage 3: greedy pick ────────────────────────────────────────────────────

-- Two-pass scoring:
--   1. Compute primary score against profile.objective.
--   2. An item is "eligible" if primary > 0. If no item is eligible, the
--      slot is left empty (returns nil) — better than equipping junk.
--   3. Among eligible items, add tiebreak score (profile.tiebreak) and
--      pick the highest combined score.
local function pick_top(pool, profile, ctx, locked)
  if locked then return locked end
  if #pool == 0 then return nil end
  local objective  = profile.objective  or {}
  local tiebreak   = profile.tiebreak   or {}
  local constraints = profile.constraints or {}
  -- MED-8: empty objective → fall back to constraint-distance scoring so
  -- the solver still picks items that satisfy floors / caps.
  local use_fallback = objective_is_empty(objective)

  local best, best_total = nil, -math.huge
  local any_eligible = false
  for _, owned in ipairs(pool) do
    local sv = stats_for(ctx, owned, profile)
    local primary
    if use_fallback then
      primary = constraint_fallback_score(sv, constraints)
    else
      primary = score_item(sv, objective)
    end
    if primary > 0 then
      any_eligible = true
      local total = primary + tiebreak_score(sv, tiebreak)
      if total > best_total or (total == best_total and best and owned.id < best.id) then
        best, best_total = owned, total
      end
    end
  end
  -- MED-8: empty-objective + already-satisfied constraints → no item scores
  -- positive, but the user has items available; pick the lowest-id pool entry
  -- so the slot is filled deterministically rather than left nil.
  if not any_eligible and use_fallback then
    local pick
    for _, owned in ipairs(pool) do
      if not pick or owned.id < pick.id then pick = owned end
    end
    return pick
  end
  if not any_eligible then return nil end
  return best
end

-- For paired slots (rings, earrings): pick the top-2 unordered pair respecting
-- the "unique" flag (most augmented/JSE rings and earrings can only equip in
-- one slot at a time, so two copies of the same id are illegal).
local function pick_pair(pool, profile, ctx, locked1, locked2)
  if #pool == 0 then return locked1, locked2 end

  -- Pre-score with two-pass (primary > 0 to be eligible, tiebreak for ranking).
  local objective  = profile.objective  or {}
  local tiebreak   = profile.tiebreak   or {}
  local constraints = profile.constraints or {}
  local use_fallback = objective_is_empty(objective)
  local scored = {}
  for _, owned in ipairs(pool) do
    local sv = stats_for(ctx, owned, profile)
    local primary
    if use_fallback then
      primary = constraint_fallback_score(sv, constraints)
    else
      primary = score_item(sv, objective)
    end
    if primary > 0 then
      local total = primary + tiebreak_score(sv, tiebreak)
      scored[#scored+1] = { item = owned, stats = sv, score = total }
    end
  end
  table.sort(scored, function(a, b)
    if a.score == b.score then return a.item.id < b.item.id end
    return a.score > b.score
  end)

  local function is_unique(owned)
    local db = lookup_db(ctx, owned)
    return db and db.unique
  end

  -- MED-6: two owned records may share a NAME but have different IDs
  -- (HQ/NQ misclass, augmented duplicates). If the db entry is unique,
  -- the player still owns only one physical copy — block by name OR id.
  local function collides(a, b)
    if not (a and b) then return false end
    if a.id == b.id and a.bag == b.bag then return true end
    if is_unique(a) and a.name == b.name then return true end
    if is_unique(b) and a.name == b.name then return true end
    return false
  end

  if locked1 and locked2 then return locked1, locked2 end

  if locked1 then
    for _, e in ipairs(scored) do
      if not collides(locked1, e.item) then
        return locked1, e.item
      end
    end
    return locked1, nil
  end

  if locked2 then
    for _, e in ipairs(scored) do
      if not collides(locked2, e.item) then
        return e.item, locked2
      end
    end
    return nil, locked2
  end

  local first = scored[1] and scored[1].item or nil
  if not first then return nil, nil end
  -- Pass 1: prefer a positive-score sibling that doesn't collide.
  for i = 2, #scored do
    local cand = scored[i].item
    if not collides(first, cand) and scored[i].score > 0 then
      return first, cand
    end
  end
  -- Pass 2: if the top pick has a unique-by-name twin, the SECOND-best slot is
  -- still better filled than empty — fall back to any non-colliding candidate
  -- even if its primary score is 0 (MED-6 edge case: only same-named duplicates
  -- ranked high; junk alternatives lose on primary but still beat empty).
  for i = 2, #scored do
    local cand = scored[i].item
    if not collides(first, cand) then
      return first, cand
    end
  end
  return first, nil
end

-- ── Stage 4: repair pass ────────────────────────────────────────────────────

-- Repair pass: find a swap that resolves a violation while not making
-- things worse overall.
--
-- For "min" violations (deficit): need MORE of the stat. Look for swaps
-- that ADD the stat without unacceptable objective loss.
-- For "max" violations (overshoot): need LESS of the stat. Prefer the
-- swap that overshoots by the SMALLEST amount (minimal disruption) and
-- doesn't tank the objective.
--
-- Rejection: never take a swap whose objective drop exceeds a tolerance
-- proportional to the gain from removing the violation. This prevents
-- stripping out high-value pieces (e.g. Tempus Fugit 14% haste) just to
-- shave a tiny overshoot.
-- Sibling slot for paired-slot swap legality. ring1 ↔ ring2, ear1 ↔ ear2.
local PAIR_SIBLING = {
  ring1 = 'ring2', ring2 = 'ring1',
  ear1  = 'ear2',  ear2  = 'ear1',
}

local function repair(ctx, profile, assignment, slot_pools)
  local MAX_ITERS = 8
  for iter = 1, MAX_ITERS do
    local totals = sum_assignment(ctx, assignment, profile)
    local violations = check_constraints(totals, profile.constraints or {})
    if #violations == 0 then return iter - 1 end

    local cur_total_obj = 0
    for k, w in pairs(profile.objective or {}) do
      cur_total_obj = cur_total_obj + (totals[k] or 0) * w
    end

    local best_swap, best_metric = nil, -math.huge

    for _, v in ipairs(violations) do
      local target_stat = v.stat
      local is_min = v.kind == 'min'
      local overshoot = is_min and (v.bound - v.current) or (v.current - v.bound)
      -- overshoot > 0 = deficit. We want a swap that fixes it.

      for slot, current_item in pairs(assignment) do
        -- MED-3: paired slots (ring1/ring2/ear1/ear2) MUST be eligible for
        -- swap-out. Old code skipped them, so HASTE-cap overshoots driven
        -- by rings/earrings never got repaired.
        local pool = slot_pools[slot] or {}
        local cur_stats = stats_for(ctx, current_item, profile)
        -- For paired slots, the candidate must not collide with the sibling
        -- (unique-by-id check, mirroring pick_pair's contract).
        local sibling_slot = PAIR_SIBLING[slot]
        local sibling_item = sibling_slot and assignment[sibling_slot] or nil

        for _, cand in ipairs(pool) do
          local sibling_blocks = false
          if sibling_item then
            local db = lookup_db(ctx, cand)
            if db and db.unique and cand.id == sibling_item.id then
              sibling_blocks = true
            end
          end
          if not sibling_blocks
             and (cand.id ~= current_item.id or cand.bag ~= current_item.bag)
          then
            local cs = stats_for(ctx, cand, profile)
            -- For max-aggregated stats (e.g. MOVE_SPEED) the swap delta is
            -- not simply cand - current; we recompute totals authoritatively.
            local new_totals_pre = {}
            for k, val in pairs(assignment) do
              if k ~= slot then
                local sv2 = stats_for(ctx, val, profile)
                for sk, sv in pairs(sv2) do
                  if STAT_AGGREGATOR[sk] == 'max' then
                    if new_totals_pre[sk] == nil or sv > new_totals_pre[sk] then
                      new_totals_pre[sk] = sv
                    end
                  else
                    new_totals_pre[sk] = (new_totals_pre[sk] or 0) + sv
                  end
                end
              end
            end
            local new_totals = {}
            for k, val in pairs(new_totals_pre) do new_totals[k] = val end
            for sk, sv in pairs(cs) do
              if STAT_AGGREGATOR[sk] == 'max' then
                if new_totals[sk] == nil or sv > new_totals[sk] then
                  new_totals[sk] = sv
                end
              else
                new_totals[sk] = (new_totals[sk] or 0) + sv
              end
            end
            local new_val = new_totals[target_stat] or 0

            local helps, new_overshoot
            if is_min then
              helps = new_val > v.current
              new_overshoot = math.max(0, v.bound - new_val)
            else
              -- For max-violations, "less of the stat" means new_val should
              -- be closer to (or under) the bound.
              if v.bound >= 0 then
                helps = new_val < v.current
                new_overshoot = math.max(0, new_val - v.bound)
              else
                helps = new_val > v.current
                new_overshoot = math.max(0, v.bound - new_val)
              end
            end

            if helps then
              local new_obj = 0
              for k, w in pairs(profile.objective or {}) do
                new_obj = new_obj + (new_totals[k] or 0) * w
              end
              local obj_delta = new_obj - cur_total_obj

              -- Reject obj-negative swaps. The constraint thresholds
              -- (ACC, RACC, HASTE) are advisory floors/caps; if the gear
              -- pool can't satisfy them without sacrificing the objective,
              -- emit a warning and stay with the better-DPS set.
              -- A swap is acceptable only if it improves objective OR
              -- breaks even (obj_delta >= 0).
              -- MED-3 carve-out: if the swap FULLY pays down the violation
              -- (new_overshoot == 0) and makes positive violation progress,
              -- accept it even at modest objective cost. The cap is a hard
              -- engine limit; per-point HASTE beyond cap has zero real value,
              -- so the nominal obj_delta overstates the actual loss.
              local accept = (obj_delta >= 0)
                or (overshoot - new_overshoot > 0 and new_overshoot <= 1e-9)
              if accept then
                local violation_progress = overshoot - new_overshoot
                local metric = violation_progress + obj_delta
                if metric > best_metric then
                  best_metric = metric
                  best_swap = { slot = slot, item = cand }
                end
              end
            end
          end
        end
      end
    end

    if not best_swap then return iter end
    if ctx.debug_repair and windower then
      windower.add_to_chat(207, ('[AG repair %d] %s: %s -> %s (viol: %s %s)'):format(
        iter, best_swap.slot,
        assignment[best_swap.slot] and assignment[best_swap.slot].name or 'nil',
        best_swap.item.name,
        violations[1] and violations[1].stat or '?',
        violations[1] and violations[1].kind or '?'))
    end
    assignment[best_swap.slot] = best_swap.item
  end
  return MAX_ITERS
end

-- ── Stage 5: 1-opt polish ───────────────────────────────────────────────────

-- Compute the polish-comparable objective: primary objective dot product PLUS
-- per-stat soft-capped tiebreak. MED-2 / LOW-4: tiebreak must participate in
-- polish ranking, otherwise polish reverses a tiebreak-driven pick_top choice
-- by silently preferring the higher primary item.
local function polish_score(ctx, assignment, profile)
  local totals = sum_assignment(ctx, assignment, profile)
  local obj = 0
  for k, w in pairs(profile.objective or {}) do
    obj = obj + (totals[k] or 0) * w
  end
  -- Tiebreak contributes a soft-capped term per assigned item (not per
  -- aggregated total) to mirror pick_top's behavior — otherwise stacking
  -- two tiebreak-bearing items would multiply the cap.
  for _, owned in pairs(assignment) do
    local sv = stats_for(ctx, owned, profile)
    obj = obj + tiebreak_score(sv, profile.tiebreak or {})
  end
  return obj
end

local function polish(ctx, profile, assignment, slot_pools)
  local locks = profile.locks or {}
  local changed = true
  local passes = 0
  while changed and passes < 3 do
    changed = false
    passes = passes + 1
    local obj_before = polish_score(ctx, assignment, profile)

    for slot, current_item in pairs(assignment) do
      -- Skip paired slots (rings/earrings handled separately) and skip
      -- slots that are user-locked — polish must respect locks.
      if not PAIRED_SLOTS[slot] and not locks[slot] then
        local pool = slot_pools[slot] or {}
        for _, cand in ipairs(pool) do
          if cand.id ~= current_item.id then
            local saved = assignment[slot]
            assignment[slot] = cand
            local totals_after = sum_assignment(ctx, assignment, profile)
            local viols = check_constraints(totals_after, profile.constraints or {})
            if #viols == 0 then
              local obj_after = polish_score(ctx, assignment, profile)
              if obj_after > obj_before then
                if ctx.debug_repair and windower then
                  windower.add_to_chat(207, ('[AG polish] %s: %s -> %s  (obj %.3f -> %.3f)'):format(
                    slot, saved and saved.name or 'nil', cand.name, obj_before, obj_after))
                end
                obj_before = obj_after
                changed = true
              else
                assignment[slot] = saved
              end
            else
              assignment[slot] = saved
            end
          end
        end
      end
    end
  end
end

-- ── Public entry ────────────────────────────────────────────────────────────

function M.build_set(ctx, profile)
  -- CRIT-6: clean errors for malformed input — each assert names the missing
  -- field so callers (and tests) can pcall and inspect the message.
  assert(ctx, 'solver requires ctx (got nil)')
  assert(profile ~= nil, 'solver requires a profile (got nil)')
  assert(type(profile) == 'table', 'solver requires profile to be a table')
  assert(ctx.items_db ~= nil, 'solver requires ctx.items_db (got nil)')
  assert(type(ctx.items_db) == 'table',
    'solver requires ctx.items_db to be a table')
  assert(ctx.scan ~= nil, 'solver requires ctx.scan (got nil)')
  assert(type(ctx.scan) == 'table', 'solver requires ctx.scan to be a table')
  assert(profile.set_type, 'solver requires profile.set_type')

  local locks = profile.locks or {}

  -- MED-11: surface lock-vs-exclude and lock-vs-db.blocks conflicts as
  -- structured warnings so they show up in result.relaxations / .warnings.
  local lock_conflicts = {}
  local exclude_set = {}
  for _, n in ipairs(profile.excludes or {}) do exclude_set[n:lower()] = true end
  for slot, locked in pairs(locks) do
    if locked and locked.name and exclude_set[locked.name:lower()] then
      lock_conflicts[#lock_conflicts+1] = {
        slot = slot, item = locked.name, kind = 'lock_vs_exclude',
        message = ('lock conflict: %s is both locked to %s and in excludes'):format(locked.name, slot),
      }
    end
    if locked then
      local db = lookup_db(ctx, locked)
      if db and db.blocks then
        for _, b in ipairs(db.blocks) do
          if b == slot then
            lock_conflicts[#lock_conflicts+1] = {
              slot = slot, item = locked.name, kind = 'lock_vs_block',
              message = ('lock conflict: %s locked to %s but db.blocks lists %s (self-block)'):format(locked.name, slot, b),
            }
          end
        end
      end
    end
  end

  -- 1+2: build per-slot pools
  local slot_pools = {}
  for _, slot in ipairs(SLOT_ORDER) do
    local pool = filter_for_slot(ctx, profile, slot)
    pool = prune_dominated(pool, profile, ctx)
    slot_pools[slot] = pool
  end

  -- 3: greedy pick
  local assignment = {}
  for _, slot in ipairs(SLOT_ORDER) do
    if not PAIRED_SLOTS[slot] then
      local locked = locks[slot]
      assignment[slot] = pick_top(slot_pools[slot], profile, ctx, locked)
    end
  end

  -- Pair selection for rings + earrings.
  -- MED-7: items whose slots list ONLY contains 'ear2' (or only 'ring2') must
  -- still be candidates for the pair. We union slot1 and slot2 pools, dedup
  -- by scan-record identity (id+bag), and let pick_pair sort them out.
  do
    local ear_pool = paired_pool(ctx, profile, 'ear1', 'ear2')
    local e1, e2 = pick_pair(ear_pool, profile, ctx, locks.ear1, locks.ear2)
    assignment.ear1, assignment.ear2 = e1, e2
    -- MED-3: repair needs the paired pool for both ear1 and ear2 so it can
    -- consider candidate swaps on either side of the pair.
    slot_pools.ear1, slot_pools.ear2 = ear_pool, ear_pool

    local ring_pool = paired_pool(ctx, profile, 'ring1', 'ring2')
    local r1, r2 = pick_pair(ring_pool, profile, ctx, locks.ring1, locks.ring2)
    assignment.ring1, assignment.ring2 = r1, r2
    slot_pools.ring1, slot_pools.ring2 = ring_pool, ring_pool
  end

  -- 4: repair pass
  local iters = repair(ctx, profile, assignment, slot_pools)

  -- 5: 1-opt polish
  polish(ctx, profile, assignment, slot_pools)

  -- Slot-block pass: when an equipped item declares `blocks={'legs', ...}`,
  -- clear those slots (e.g. Onca Suit occupies body AND blocks legs).
  for _, owned in pairs(assignment) do
    local db = lookup_db(ctx, owned)
    if db and db.blocks then
      for _, blocked_slot in ipairs(db.blocks) do
        assignment[blocked_slot] = nil
      end
    end
  end

  -- Final violations report (transparency per AC line 141 "transparent")
  local final_totals = sum_assignment(ctx, assignment, profile)
  local final_violations = check_constraints(final_totals, profile.constraints or {})

  -- MED-11: surface lock conflicts in the relaxations stream so callers
  -- can see them in the standard violations report. Also expose under
  -- .warnings for callers that distinguish hard violations from advisories.
  for _, c in ipairs(lock_conflicts) do
    final_violations[#final_violations+1] = c
  end

  return {
    assignment    = assignment,
    totals        = final_totals,
    relaxations   = final_violations,
    warnings      = lock_conflicts,
    repair_iters  = iters,
  }
end

return M
