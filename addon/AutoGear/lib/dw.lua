-- dw.lua — Dual-Wield resolver.
--
-- DW profiles (`tp.dw_no_march`, `tp.dw_march1`, etc.) ship with constraint
-- minima calibrated for NIN main (innate 35%). Real builds run THF/BLU/DNC
-- or any /NIN-/DNC-sub combination — each has a different innate DW.
--
-- This module resolves the actual gear-DW floor for the player's job + sub:
--    gear_floor = max(0, cap_total - innate_main - innate_sub)
--
-- Call resolve(profile, job, sub_job) → returns a shallow profile clone
-- with profile.constraints.DW.min adjusted. Leaves all other fields alone.

local caps = require('data/caps')

local M = {}

-- Maps a profile name to its haste-tier key in caps.dw_cap_total.
local TIER_FOR_PROFILE = {
  ['tp.dw_no_march'] = 'no_magic_haste',
  ['tp.dw_march1']   = 'march_x1',
  ['tp.dw_march2']   = 'march_x2',
  ['tp.dw_capped']   = 'capped',
}

-- Return per-job innate DW for level 99 with modern JP.
local function innate_for(job)
  return (caps.dw_innate99 or {})[job] or 0
end

-- Look up sub-job DW bonus at a given sub-job level using the floored
-- threshold table in caps.sub_dw. Returns 0 if the sub job has no DW tier
-- or the level is below the lowest threshold.
local function sub_innate_for(sub_job, sub_level)
  local table_for_sub = (caps.sub_dw or {})[sub_job]
  if not table_for_sub then return 0 end
  sub_level = sub_level or 99
  local best = 0
  for lvl, val in pairs(table_for_sub) do
    if sub_level >= lvl and val > best then best = val end
  end
  return best
end

-- Profile must be a tp.dw_* profile name OR a table with constraints.DW.
-- profile_name is optional but lets resolver pick the cap_total tier.
-- sub_level optional; defaults to 99 for backwards compat (assumes a sub
-- already capped at its innate tier).
function M.resolve(profile, profile_name, job, sub_job, sub_level)
  if not profile then return profile end
  if not (profile.constraints and profile.constraints.DW) then return profile end

  local tier = TIER_FOR_PROFILE[profile_name]
  local cap_total = caps.dw_cap_total and tier and caps.dw_cap_total[tier]
  if not cap_total then return profile end   -- not a known DW tier; leave alone

  -- CRIT-10: do NOT sum main+sub innate. When the main job has innate DW
  -- (NIN/DNC/THF/BLU), the sub /NIN or /DNC bonus does NOT stack on top.
  -- Use max(main_innate, sub_innate); when main is 0, this is sub-only.
  local main_innate = innate_for(job)
  local sub_innate  = sub_innate_for(sub_job, sub_level)
  local innate      = math.max(main_innate, sub_innate)
  local gear_floor  = math.max(0, cap_total - innate)

  -- Shallow-clone so callers can compare or stash original.
  local out = {}
  for k, v in pairs(profile) do out[k] = v end
  out.constraints = {}
  for k, v in pairs(profile.constraints) do out.constraints[k] = v end
  out.constraints.DW = { min = gear_floor }
  return out
end

return M
