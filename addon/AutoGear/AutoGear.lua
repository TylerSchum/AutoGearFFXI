_addon.name    = 'AutoGear'
_addon.author  = 'TylerSchum'
_addon.version = '0.1.0'
_addon.link    = 'https://github.com/TylerSchum/AutoGearFFXI'
_addon.commands = {'autogear','ag'}

require('logger')
require('strings')
require('tables')
local res      = require('resources')

-- Clear cached modules of our own so //lua reload picks up edits to data files.
-- Windower's reload only re-runs this file; required submodules normally
-- stay in package.loaded across reloads, causing stale data/items_wiki etc.
do
  local prefixes = { 'lib/', 'data/' }
  for k in pairs(package.loaded) do
    for _, p in ipairs(prefixes) do
      if k:sub(1, #p) == p then package.loaded[k] = nil; break end
    end
  end
end

local scanner  = require('lib/scanner')
local build    = require('lib/build')
local events   = require('lib/events')
local jobs     = require('lib/jobs')
local profiles = require('lib/profiles')
local jobfile  = require('lib/jobfile')
local state    = require('lib/state')
local logmsg   = require('lib/logmsg')

local function cmd_status()
  local p = windower.ffxi.get_player()
  if not p then logmsg.warn('no player'); return end
  logmsg.info('player=%s job=%s/%s lvl=%d/%d', p.name, p.main_job, p.sub_job or '-', p.main_job_level or 0, p.sub_job_level or 0)
  logmsg.info('inv_hash=%s scans=%d auto=%s', state.inventory_hash or '-', state.scan_count or 0, tostring(state.auto_regen))
end

local function cmd_scan()
  local result, err = scanner.scan()
  if not result then logmsg.warn('scan failed: %s', err or '?'); return end
  state.last_scan = result
  state.inventory_hash = result.hash
  state.scan_count = (state.scan_count or 0) + 1
  logmsg.info('scan: %d items across %d bags (hash=%s)', result.equippable_count, result.bag_count, result.hash:sub(1,8))
end

local function cmd_dump(path)
  if not state.last_scan then logmsg.warn('no scan yet — //ag scan first'); return end
  path = path or (windower.addon_path..'data/last_scan.lua')
  local ok, info = scanner.dump(state.last_scan, path)
  if ok then logmsg.info('dumped %d items → %s', state.last_scan.equippable_count, info or path)
  else logmsg.warn('dump failed: %s', info or '?') end
end

local function cmd_build(job_arg)
  local opts = { reload = true }
  if job_arg then opts.job = job_arg:upper() end
  local ok, info = build.build(state, opts)
  if not ok then logmsg.warn('build failed: %s', info) end
end

local function cmd_buildv(job_arg)
  -- Verbose build: enables repair pass tracing via state flag.
  state.debug_repair = true
  cmd_build(job_arg)
  state.debug_repair = false
end

local function cmd_jobs()
  logmsg.info('supported jobs: %s', table.concat(jobs.supported(), ', '))
end

-- //ag augdump <item name substring>  — show augment parse for all matching scan items
local function cmd_augdump(...)
  local args = {...}
  local needle = table.concat(args, ' '):lower()
  if not needle or needle == '' then
    logmsg.info('usage: //ag augdump <name fragment>')
    return
  end
  if not state.last_scan then
    local s = scanner.scan(); state.last_scan = s
  end
  local items_db = require('data/items_merged')
  local overlay  = require('lib/stat_overlay')
  for _, owned in ipairs(state.last_scan.items) do
    if owned.name:lower():find(needle, 1, true) then
      logmsg.info('=== %s (id=%d bag=%s slot=%s) ===', owned.name, owned.id, owned.bag, tostring(owned.bag_slot))
      logmsg.info('  augments: %s', (#owned.augments > 0) and table.concat(owned.augments, ' | ') or '(none)')
      local db = items_db[owned.name:lower()]
      local base = db and db.stats or {}
      logmsg.info('  base   : %s', (function()
        local out = {} for k, v in pairs(base) do out[#out+1] = k..'='..tostring(v) end
        return #out > 0 and table.concat(out, ' ') or '(empty)'
      end)())
      local merged = overlay.overlay(base, owned.augments)
      logmsg.info('  merged : %s', (function()
        local out = {} for k, v in pairs(merged) do out[#out+1] = k..'='..tostring(v) end
        return table.concat(out, ' ')
      end)())
    end
  end
end

-- //ag debug <profile_name> <slot>  — show pool + scores for a slot
local function cmd_debug(prof_name, slot)
  if not prof_name or not slot then
    logmsg.info('usage: //ag debug <profile> <slot>')
    return
  end
  local p = profiles.get(prof_name)
  if not p then logmsg.warn('no profile %s', prof_name); return end
  if not state.last_scan then
    local s = scanner.scan(); state.last_scan = s
  end
  local pinfo = windower.ffxi.get_player()
  local items_db = require('data/items_merged')
  local stats    = require('data/stats')
  local overlay  = require('lib/stat_overlay')

  local ctx = {
    job = pinfo.main_job, sub_job = pinfo.sub_job,
    level = pinfo.main_job_level, sub_level = pinfo.sub_job_level,
    items_db = items_db, stats_keys = stats, overlay = overlay,
    scan = state.last_scan.items,
  }

  logmsg.info('=== %s / slot=%s ===', prof_name, slot)
  logmsg.info('objective: %s', (function()
    local out = {}
    for k, v in pairs(p.objective or {}) do out[#out+1] = k..'='..tostring(v) end
    return table.concat(out, ' ')
  end)())

  for _, owned in ipairs(state.last_scan.items) do
    local db = items_db[owned.name:lower()]
    if db and db.slots then
      local has_slot = false
      for _, s in ipairs(db.slots) do if s == slot then has_slot = true; break end end
      if has_slot then
        local sv = overlay.overlay(db.stats or {}, owned.augments or {})
        if sv.DW and ctx.job ~= 'NIN' and ctx.job ~= 'DNC' and ctx.job ~= 'THF' and ctx.job ~= 'BLU' and ctx.sub_job ~= 'NIN' and ctx.sub_job ~= 'DNC' then
          sv.DW = nil
        end
        local s = 0
        local parts = {}
        for k, w in pairs(p.objective or {}) do
          if sv[k] then s = s + sv[k]*w; parts[#parts+1] = string.format('%s=%g*%g', k, sv[k], w) end
        end
        logmsg.info('  %.4f  %-30s  %s', s, owned.name, table.concat(parts, ' '))
      end
    end
  end
end

local function cmd_init(job_arg)
  local p = windower.ffxi.get_player()
  if not p then logmsg.warn('no player'); return end
  local job = (job_arg and job_arg:upper()) or p.main_job
  local path, info, status = jobfile.init(p.name, job)
  if status == 'error' then
    logmsg.warn('init failed: %s', info)
  elseif info == 'exists' then
    logmsg.info('job file already exists, not overwriting: %s', path)
  else
    logmsg.info('created job file: %s', path)
    logmsg.info('run //ag build %s then //gs reload', job)
  end
end

local function cmd_profiles()
  for _, name in ipairs(profiles.list()) do
    logmsg.info('  %s', name)
  end
end

local function cmd_auto(arg)
  if arg == 'on' then state.auto_regen = true; logmsg.info('auto regen ON')
  elseif arg == 'off' then state.auto_regen = false; logmsg.info('auto regen OFF')
  else logmsg.info('auto = %s (on|off to toggle)', tostring(state.auto_regen)) end
end

local function cmd_help()
  logmsg.info('//ag status         player + scan state')
  logmsg.info('//ag scan           rescan inventory now')
  logmsg.info('//ag dump [path]    dump last scan to file')
  logmsg.info('//ag init [JOB]     create <Char>_<JOB>.lua stub for GearSwap')
  logmsg.info('//ag build [JOB]    regenerate sets (current job by default)')
  logmsg.info('//ag jobs           list supported jobs')
  logmsg.info('//ag profiles       list available profiles')
  logmsg.info('//ag auto [on|off]  toggle auto regen on inventory/job events')
  logmsg.info('//ag reload         reload this addon')
end

local dispatch = {
  status   = cmd_status,
  scan     = cmd_scan,
  dump     = cmd_dump,
  build    = cmd_build,
  buildv   = cmd_buildv,
  init     = cmd_init,
  jobs     = cmd_jobs,
  profiles = cmd_profiles,
  auto     = cmd_auto,
  debug    = cmd_debug,
  augdump  = cmd_augdump,
  help     = cmd_help,
  reload   = function() windower.send_command('lua reload AutoGear') end,
}

windower.register_event('addon command', function(cmd, ...)
  cmd = (cmd or 'help'):lower()
  local fn = dispatch[cmd]
  if fn then fn(...) else logmsg.warn('unknown command "%s" — try //ag help', cmd) end
end)

windower.register_event('load', function()
  logmsg.info('AutoGear v%s loaded — //ag help', _addon.version)
end)

-- Auto events. Each one calls build.build() through a debounced kicker;
-- if auto_regen is false at fire time the kicker is a no-op for safety.
events.install(state, { enabled = true })
