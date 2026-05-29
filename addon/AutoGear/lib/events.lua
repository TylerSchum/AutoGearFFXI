-- events.lua — debounced event-driven regeneration.
--
-- Watches for: login, job change, inventory changes. Fires a debounced
-- rebuild so a burst of inventory events (NPC trades, vendor purchases)
-- coalesces into one scan + one set regen.

local build  = require('lib/build')
local scanner = require('lib/scanner')
local suggest = require('lib/suggest')
local logmsg = require('lib/logmsg')

local M = {}

local DEBOUNCE_MS = 250

local pending = false
local last_kick = 0

-- Bank-suggestion debounce state (separate from the regen debounce so a job
-- change can regen sets AND scan the bank without one starving the other).
local sugg_pending = false
local sugg_last_kick = 0

local function ms_now()
  return os.clock() * 1000
end

local function kick(state, reason)
  if state.auto_regen == false then return end
  last_kick = ms_now()
  if pending then return end
  pending = true

  -- windower.send_command supports `wait <seconds>;` for delayed dispatch,
  -- and we can target our own addon via `lua i <addon> <cmd>`. But the
  -- cleanest pure-Lua approach uses prerender to poll.
  local function check()
    if ms_now() - last_kick < DEBOUNCE_MS then return false end
    pending = false
    logmsg.info('regen (%s)', reason)
    local scan, err = scanner.scan()
    if not scan then logmsg.warn('rescan failed: %s', err); return true end
    state.last_scan = scan
    state.inventory_hash = scan.hash
    local ok, info = build.build(state, { reload = true })
    if not ok then logmsg.warn('build failed: %s', info) end
    return true
  end

  -- Register a self-cancelling prerender handler.
  local handler_id
  handler_id = windower.register_event('prerender', function()
    if check() then
      windower.unregister_event(handler_id)
    end
  end)
end

-- Bank-suggestion kicker. On job/subjob/level events, debounce then scan the
-- bank, run find_upgrades against the current job's prepared sets, store the
-- structured result in state.last_suggestions, and surface a SHORT chat
-- notification ("N bank upgrades found — //ag suggest"). Guards so it no-ops
-- without windower/settings. The fancy clickable on-screen overlay is a
-- follow-up in-game-only layer (NOT built here).
local function run_bank_suggestions(state, reason)
  if not (_G.windower and windower.ffxi and windower.ffxi.get_player) then return end
  local pinfo = build.get_player_info()
  if not pinfo then return end
  local jobs = require('lib/jobs')
  local spec = jobs.spec(pinfo.job)
  if not spec then return end

  local bank, berr = scanner.scan_bank()
  if not bank then logmsg.warn('bank scan failed: %s', tostring(berr)); return end

  -- Active scan: use cached if present, else fresh.
  local active = state.last_scan
  if not active then
    local s = scanner.scan()
    if not s then return end
    active = s
    state.last_scan = s
    state.inventory_hash = s.hash
  end

  local items_db = require('data/items_merged')
  local stats    = require('data/stats')
  local overlay  = require('lib/stat_overlay')
  local ctx = {
    job = pinfo.job, level = pinfo.level,
    sub_job = pinfo.sub_job, sub_level = pinfo.sub_level,
    items_db = items_db, stats_keys = stats,
    scan = active.items, overlay = overlay,
  }
  local prepared = build.prepared_entries(state, pinfo, spec, ctx)
  local suppressed = state.settings and state.settings.suppressed or {}
  local sugg = suggest.find_upgrades(ctx, prepared, bank.items, { suppressed = suppressed })
  state.last_suggestions = sugg
  if #sugg > 0 then
    logmsg.info('%d bank upgrade%s found (%s) — //ag suggest', #sugg, #sugg == 1 and '' or 's', reason)
  end
end

local function suggest_kick(state, reason)
  sugg_last_kick = ms_now()
  if sugg_pending then return end
  sugg_pending = true
  local handler_id
  handler_id = windower.register_event('prerender', function()
    if ms_now() - sugg_last_kick < DEBOUNCE_MS then return end
    sugg_pending = false
    windower.unregister_event(handler_id)
    local ok, err = pcall(run_bank_suggestions, state, reason)
    if not ok then logmsg.warn('bank suggestions failed: %s', tostring(err)) end
  end)
end

local function safe_register(event_name, handler)
  local ok, err = pcall(windower.register_event, event_name, handler)
  if not ok then
    logmsg.warn('register_event(%q) failed: %s', event_name, tostring(err))
  end
end

function M.install(state, opts)
  opts = opts or {}
  local enabled = opts.enabled ~= false

  if not enabled then return end

  safe_register('login', function(name)
    kick(state, 'login:'..tostring(name))
  end)

  safe_register('job change', function(main_job, main_lvl)
    kick(state, ('job:%s'):format(tostring(main_job)))
    suggest_kick(state, 'job change')
  end)

  -- Sub-job change. Windower fires 'job change' for both main and sub on most
  -- versions, but register a dedicated handler too for versions that split
  -- them. Both feed the debounced suggestion kicker (deduped by debounce).
  safe_register('sub job change', function(sub_job, sub_lvl)
    suggest_kick(state, 'subjob change')
  end)

  -- Level up: a higher level unlocks gear that was previously level-gated, so
  -- re-scan the bank for newly-usable upgrades.
  safe_register('level up', function(new_level)
    suggest_kick(state, 'level up')
  end)

  -- Zone change: log and update state.last_zone. Future use: city/field
  -- idle variants, zone-conditional latent activation.
  safe_register('zone change', function(new_zone, old_zone)
    state.last_zone = new_zone
    logmsg.info('zone change: %s → %s', tostring(old_zone), tostring(new_zone))
    -- No regen on zone change by default; gear is the same.
    -- Future: trigger if user has profile variants tagged by zone type.
  end)

  -- Status change: track engaged/disengaged. Used by solver indirectly via
  -- the set_type passed to build (engaged vs idle). For now we just record.
  safe_register('status change', function(new_status_id, old_status_id)
    -- Windower status IDs: 0=idle, 1=engaged, 2=dead, etc.
    state.last_status_id = new_status_id
    if new_status_id == 1 then
      state.in_combat = true
    elseif new_status_id == 0 then
      state.in_combat = false
    end
  end)

  -- Inventory deltas: Windower 4 doesn't expose 'add item' / 'remove item'
  -- as high-level events. Use a coarse poll: rescan when the player swaps
  -- bags or the inventory hash changes via manual //ag scan. v2 hooks
  -- packet 0x01F (item update).
end

return M
