-- build.lua — orchestrates a full regeneration cycle.
-- scan → solve per (set, profile) → emit sidecar file → //gs reload.

local scanner      = require('lib/scanner')
local solver       = require('lib/solver')
local emitter      = require('lib/emitter')
local profiles     = require('lib/profiles')
local jobs         = require('lib/jobs')
local overlay      = require('lib/stat_overlay')
local items_db     = require('data/items_merged')
local stats        = require('data/stats')
local subjob_merge = require('lib/subjob_merge')
local dw           = require('lib/dw')
local logmsg       = require('lib/logmsg')

local M = {}

local function get_player_info()
  local p = windower.ffxi.get_player()
  if not p then return nil, 'no player' end
  return {
    char     = p.name,
    job      = p.main_job,
    level    = p.main_job_level or 99,
    sub_job  = p.sub_job,
    sub_level = p.sub_job_level or 0,
  }
end

function M.build(state, opts)
  opts = opts or {}
  local pinfo, err = get_player_info()
  if not pinfo then return false, err end

  local job_short = opts.job or pinfo.job
  local spec = jobs.spec(job_short)
  if not spec then
    return false, ('job %s not yet supported — see lib/jobs.lua'):format(job_short)
  end

  -- Fresh scan if none cached or inventory changed.
  if not state.last_scan then
    local scan, scan_err = scanner.scan()
    if not scan then return false, 'scan failed: '..(scan_err or '?') end
    state.last_scan = scan
    state.inventory_hash = scan.hash
  end

  local ctx = {
    job          = job_short,
    level        = pinfo.level,
    sub_job      = pinfo.sub_job,
    sub_level    = pinfo.sub_level,
    items_db     = items_db,
    stats_keys   = stats,
    scan         = state.last_scan.items,
    overlay      = overlay,
    debug_repair = state.debug_repair,
  }

  -- Solve each set in the job spec.
  local emit_spec = {
    job              = job_short,
    char             = pinfo.char,
    inventory_hash   = state.inventory_hash,
    autogear_version = _addon and _addon.version or '?',
    sets             = {},
  }

  -- Merge sub-job spell entries (de-duped against main).
  local sub_entries = subjob_merge.build_entries(spec, pinfo.sub_job)
  local all_entries = {}
  for _, e in ipairs(spec.sets) do all_entries[#all_entries+1] = e end
  for _, e in ipairs(sub_entries) do all_entries[#all_entries+1] = e end

  local relax_report = {}
  local t0 = os.clock()

  for _, entry in ipairs(all_entries) do
    local profile = profiles.get(entry.profile)
    if not profile then
      logmsg.warn('profile %q not found (path %s) — skipping', entry.profile, entry.path)
    else
      -- DW resolver: rewrite gear-DW min for tp.dw_* profiles based on
      -- player's actual job/sub innate (NIN/DNC/THF/BLU have JP innate).
      profile = dw.resolve(profile, entry.profile, pinfo.job, pinfo.sub_job, pinfo.sub_level)
      local result = solver.build_set(ctx, profile)
      emit_spec.sets[#emit_spec.sets + 1] = {
        path       = entry.path,
        assignment = result.assignment,
      }
      if result.relaxations and #result.relaxations > 0 then
        relax_report[#relax_report+1] = { path = entry.path, violations = result.relaxations }
      end
    end
  end

  local elapsed = os.clock() - t0

  -- Emit
  local out_path = opts.out_path or emitter.default_path(pinfo.char, job_short)
  local final_path, write_err = emitter.write(emit_spec, out_path)
  if not final_path then
    return false, ('write failed: %s'):format(write_err or '?')
  end

  logmsg.info('built %d sets for %s in %.0fms → %s', #emit_spec.sets, job_short, elapsed * 1000, final_path)

  -- Transparency: report any constraints we couldn't satisfy.
  for _, r in ipairs(relax_report) do
    for _, v in ipairs(r.violations) do
      logmsg.warn('  %s: %s %s (got %.2f, bound %.2f)', r.path, v.stat, v.kind, v.current, v.bound)
    end
  end

  -- Reload GearSwap if requested. AC line 124: reload-safe updates.
  if opts.reload ~= false then
    windower.send_command('gs reload')
  end

  return true, final_path
end

return M
