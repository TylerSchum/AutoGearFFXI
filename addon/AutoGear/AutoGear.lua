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
local settings = require('lib/settings')
local logmsg   = require('lib/logmsg')

-- Load persisted user settings (gear locks/excludes/min/prefer overrides).
state.settings = settings.load()
state.settings.overrides = state.settings.overrides or {}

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

-- ── Override commands ──────────────────────────────────────────────────────
-- Each mutates state.settings.overrides then persists via settings.save().

local function ov()
  state.settings.overrides = state.settings.overrides or {}
  return state.settings.overrides
end

local function save_overrides()
  local ok, err = settings.save(state.settings)
  if not ok then logmsg.warn('settings save failed: %s', tostring(err)) end
end

-- //ag lock <slot> <item name...>
local function cmd_lock(slot, ...)
  local name = table.concat({...}, ' ')
  if not slot or name == '' then
    logmsg.info('usage: //ag lock <slot> <item name>'); return
  end
  local o = ov()
  o.lock = o.lock or {}
  o.lock[slot:lower()] = name:lower()
  save_overrides()
  logmsg.info('locked %s = %s', slot:lower(), name:lower())
end

-- //ag unlock <slot>
local function cmd_unlock(slot)
  if not slot then logmsg.info('usage: //ag unlock <slot>'); return end
  local o = ov()
  if o.lock then o.lock[slot:lower()] = nil end
  save_overrides()
  logmsg.info('unlocked %s', slot:lower())
end

-- //ag exclude <item name...>
local function cmd_exclude(...)
  local name = table.concat({...}, ' '):lower()
  if name == '' then logmsg.info('usage: //ag exclude <item name>'); return end
  local o = ov()
  o.exclude = o.exclude or {}
  for _, n in ipairs(o.exclude) do
    if n == name then logmsg.info('already excluded: %s', name); return end
  end
  o.exclude[#o.exclude + 1] = name
  save_overrides()
  logmsg.info('excluded %s', name)
end

-- //ag include <item name...>  (removes from exclude list)
local function cmd_include(...)
  local name = table.concat({...}, ' '):lower()
  if name == '' then logmsg.info('usage: //ag include <item name>'); return end
  local o = ov()
  local kept = {}
  local removed = false
  for _, n in ipairs(o.exclude or {}) do
    if n == name then removed = true else kept[#kept + 1] = n end
  end
  o.exclude = kept
  save_overrides()
  logmsg.info(removed and ('included (un-excluded) %s'):format(name)
                       or ('not in exclude list: %s'):format(name))
end

-- //ag min <STAT> <value>   |   //ag min clear <STAT>
local function cmd_min(stat, value)
  if not stat then logmsg.info('usage: //ag min <STAT> <value> | //ag min clear <STAT>'); return end
  local o = ov()
  if stat:lower() == 'clear' then
    local key = value and value:upper()
    if not key then logmsg.info('usage: //ag min clear <STAT>'); return end
    if o.min then o.min[key] = nil end
    save_overrides()
    logmsg.info('cleared min %s', key)
    return
  end
  local num = tonumber(value)
  if not num then logmsg.info('usage: //ag min <STAT> <value>'); return end
  o.min = o.min or {}
  o.min[stat:upper()] = num
  save_overrides()
  logmsg.info('min %s = %s', stat:upper(), tostring(num))
end

-- //ag prefer <STAT> <weight>   |   //ag prefer clear <STAT>
local function cmd_prefer(stat, value)
  if not stat then logmsg.info('usage: //ag prefer <STAT> <weight> | //ag prefer clear <STAT>'); return end
  local o = ov()
  if stat:lower() == 'clear' then
    local key = value and value:upper()
    if not key then logmsg.info('usage: //ag prefer clear <STAT>'); return end
    if o.prefer then o.prefer[key] = nil end
    save_overrides()
    logmsg.info('cleared prefer %s', key)
    return
  end
  local num = tonumber(value)
  if not num then logmsg.info('usage: //ag prefer <STAT> <weight>'); return end
  o.prefer = o.prefer or {}
  o.prefer[stat:upper()] = num
  save_overrides()
  logmsg.info('prefer %s += %s', stat:upper(), tostring(num))
end

-- ── Bank Upgrade Suggestions ───────────────────────────────────────────────
-- Scan non-active storage and surface gear that would improve current sets.
-- The fancy clickable on-screen window is a LATER in-game-only layer — for
-- now we produce structured state.last_suggestions data + chat output.

local suggest = require('lib/suggest')

local function suppressed_list()
  state.settings.suppressed = state.settings.suppressed or {}
  return state.settings.suppressed
end

-- Session-only "hide for now" list (NOT persisted — cleared on reload).
-- Distinct from suppress, which persists across sessions.
local function dismissed_list()
  state.dismissed_suggestions = state.dismissed_suggestions or {}
  return state.dismissed_suggestions
end

local function save_settings()
  local ok, err = settings.save(state.settings)
  if not ok then logmsg.warn('settings save failed: %s', tostring(err)) end
end

-- Compute the current job's suggestions. Returns (suggestions, err). Pure
-- aside from scanning windower; safe to call from commands and events.
local function compute_suggestions(job_arg)
  local pinfo, perr = build.get_player_info()
  if not pinfo then return nil, perr end
  local job_short = (job_arg and job_arg:upper()) or pinfo.job
  local spec = jobs.spec(job_short)
  if not spec then return nil, ('job %s not supported'):format(job_short) end

  -- Active (equippable) scan: reuse cached if present.
  if not state.last_scan then
    local scan, serr = scanner.scan()
    if not scan then return nil, 'scan failed: '..(serr or '?') end
    state.last_scan = scan
    state.inventory_hash = scan.hash
  end
  local bank, berr = scanner.scan_bank()
  if not bank then return nil, 'bank scan failed: '..(berr or '?') end

  local items_db = require('data/items_merged')
  local stats    = require('data/stats')
  local overlay  = require('lib/stat_overlay')
  local ctx = {
    job = job_short, level = pinfo.level,
    sub_job = pinfo.sub_job, sub_level = pinfo.sub_level,
    items_db = items_db, stats_keys = stats,
    scan = state.last_scan.items, overlay = overlay,
  }
  local prepared = build.prepared_entries(state, pinfo, spec, ctx)
  local sugg = suggest.find_upgrades(ctx, prepared, bank.items,
    { suppressed = suppressed_list(), dismissed = dismissed_list() })
  return sugg
end

-- Pretty-print a stat-delta map, sorted, compact.
local function fmt_delta(delta)
  local parts = {}
  for k, v in pairs(delta or {}) do
    parts[#parts + 1] = ('%s%+g'):format(k, v)
  end
  table.sort(parts)
  return #parts > 0 and table.concat(parts, ' ') or '(no stat delta)'
end

local function print_suggestions(sugg)
  if not sugg or #sugg == 0 then
    logmsg.info('no bank upgrades found')
    return
  end
  logmsg.info('=== %d bank upgrade%s ===', #sugg, #sugg == 1 and '' or 's')
  for _, s in ipairs(sugg) do
    logmsg.info('%s  [%s]  score%+.3f', s.name, s.bag, s.score_delta)
    for _, imp in ipairs(s.improves) do
      local repl = imp.replaces and imp.replaces.name or '(empty)'
      logmsg.info('   %s %s: replaces %s — %s', imp.set_path, imp.slot, repl, fmt_delta(imp.delta))
    end
    logmsg.info('   action: move from %s to Wardrobe', s.bag)
  end
end

-- //ag suggest [JOB]  (alias //ag bank) — scan bank + report upgrades.
local function cmd_suggest(job_arg)
  local sugg, err = compute_suggestions(job_arg)
  if not sugg then logmsg.warn('suggest failed: %s', tostring(err)); return end
  state.last_suggestions = sugg
  print_suggestions(sugg)
end

-- //ag suggestions  — reprint the last stored suggestions.
local function cmd_suggestions()
  if not state.last_suggestions then
    logmsg.info('no suggestions yet — //ag suggest')
    return
  end
  print_suggestions(state.last_suggestions)
end

-- //ag suppress <item name...>  |  //ag suppress clear
local function cmd_suppress(...)
  local args = {...}
  local name = table.concat(args, ' ')
  if name == '' then logmsg.info('usage: //ag suppress <item> | //ag suppress clear'); return end
  if name:lower() == 'clear' then
    state.settings.suppressed = {}
    save_settings()
    logmsg.info('cleared all suppressed items')
    return
  end
  local key = name:lower()
  local list = suppressed_list()
  for _, n in ipairs(list) do
    if n == key then logmsg.info('already suppressed: %s', key); return end
  end
  list[#list + 1] = key
  save_settings()
  logmsg.info('suppressed %s (won\'t appear in suggestions)', key)
end

-- //ag unsuppress <item name...>
local function cmd_unsuppress(...)
  local name = table.concat({...}, ' '):lower()
  if name == '' then logmsg.info('usage: //ag unsuppress <item>'); return end
  local kept, removed = {}, false
  for _, n in ipairs(suppressed_list()) do
    if n == name then removed = true else kept[#kept + 1] = n end
  end
  state.settings.suppressed = kept
  save_settings()
  logmsg.info(removed and ('unsuppressed %s'):format(name)
                       or ('not suppressed: %s'):format(name))
end

-- //ag dismiss <item name...>  |  //ag dismiss clear
-- Hide an item from suggestions for THIS session only (not persisted). For a
-- permanent hide, use //ag suppress instead.
local function cmd_dismiss(...)
  local name = table.concat({...}, ' ')
  if name == '' then logmsg.info('usage: //ag dismiss <item> | //ag dismiss clear'); return end
  if name:lower() == 'clear' then
    state.dismissed_suggestions = {}
    logmsg.info('cleared dismissed items (this session)')
    return
  end
  local key = name:lower()
  local list = dismissed_list()
  for _, n in ipairs(list) do
    if n == key then logmsg.info('already dismissed: %s', key); return end
  end
  list[#list + 1] = key
  logmsg.info('dismissed %s for this session (//ag suppress to hide permanently)', key)
end

-- //ag overrides  — print current overrides readably
local function cmd_overrides()
  local o = ov()
  logmsg.info('=== overrides ===')
  local function fmt_map(label, t, sep)
    local parts = {}
    for k, v in pairs(t or {}) do parts[#parts + 1] = k..sep..tostring(v) end
    table.sort(parts)
    logmsg.info('  %s: %s', label, #parts > 0 and table.concat(parts, ', ') or '(none)')
  end
  logmsg.info('  exclude: %s', (o.exclude and #o.exclude > 0)
                and table.concat(o.exclude, ', ') or '(none)')
  fmt_map('lock', o.lock, ' = ')
  fmt_map('min', o.min, ' = ')
  fmt_map('prefer', o.prefer, ' += ')
end

-- ── Set-change diff recall ─────────────────────────────────────────────────
-- //ag diff — print the most recent build's set-change diff (per-slot old→new
-- changes + aggregated stat deltas + a count of unaffected sets). The
-- interactive popup / accept / revert UI is a FUTURE in-game-only layer and is
-- intentionally NOT built here — this command is chat-only recall.
local diff = require('lib/diff')

local function cmd_diff()
  if not state.last_diff then
    logmsg.info('no set diff yet — run //ag build first')
    return
  end
  for _, line in ipairs(diff.describe(state.last_diff)) do
    logmsg.info('%s', line)
  end
end

local function cmd_help()
  logmsg.info('//ag status         player + scan state')
  logmsg.info('//ag scan           rescan inventory now')
  logmsg.info('//ag dump [path]    dump last scan to file')
  logmsg.info('//ag init [JOB]     create <Char>_<JOB>.lua stub for GearSwap')
  logmsg.info('//ag build [JOB]    regenerate sets (current job by default)')
  logmsg.info('//ag diff           show last build\'s set changes + stat deltas')
  logmsg.info('//ag jobs           list supported jobs')
  logmsg.info('//ag profiles       list available profiles')
  logmsg.info('//ag auto [on|off]  toggle auto regen on inventory/job events')
  logmsg.info('//ag lock <slot> <item>     force an item into a slot')
  logmsg.info('//ag unlock <slot>          remove a slot lock')
  logmsg.info('//ag exclude <item>         never equip this item')
  logmsg.info('//ag include <item>         un-exclude an item')
  logmsg.info('//ag min <STAT> <value>     set a constraint floor (min clear <STAT>)')
  logmsg.info('//ag prefer <STAT> <weight> add objective weight (prefer clear <STAT>)')
  logmsg.info('//ag overrides              show current overrides')
  logmsg.info('//ag suggest [JOB]  scan bank for gear upgrades (alias: bank)')
  logmsg.info('//ag suggestions    reprint last bank-upgrade results')
  logmsg.info('//ag suppress <item>        never suggest this bank item (suppress clear)')
  logmsg.info('//ag unsuppress <item>      re-allow a suppressed item')
  logmsg.info('//ag dismiss <item>         hide a suggestion this session only (dismiss clear)')
  logmsg.info('//ag reload         reload this addon')
end

local dispatch = {
  status   = cmd_status,
  scan     = cmd_scan,
  dump     = cmd_dump,
  build    = cmd_build,
  buildv   = cmd_buildv,
  diff     = cmd_diff,
  init     = cmd_init,
  jobs     = cmd_jobs,
  profiles = cmd_profiles,
  auto     = cmd_auto,
  debug    = cmd_debug,
  augdump  = cmd_augdump,
  lock      = cmd_lock,
  unlock    = cmd_unlock,
  exclude   = cmd_exclude,
  include   = cmd_include,
  min       = cmd_min,
  prefer    = cmd_prefer,
  overrides = cmd_overrides,
  suggest     = cmd_suggest,
  bank        = cmd_suggest,
  suggestions = cmd_suggestions,
  suppress    = cmd_suppress,
  unsuppress  = cmd_unsuppress,
  dismiss     = cmd_dismiss,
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
