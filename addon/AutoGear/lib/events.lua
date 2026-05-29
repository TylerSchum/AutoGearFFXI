-- events.lua — debounced event-driven regeneration.
--
-- Watches for: login, job change, inventory changes. Fires a debounced
-- rebuild so a burst of inventory events (NPC trades, vendor purchases)
-- coalesces into one scan + one set regen.

local build  = require('lib/build')
local scanner = require('lib/scanner')
local logmsg = require('lib/logmsg')

local M = {}

local DEBOUNCE_MS = 250

local pending = false
local last_kick = 0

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
