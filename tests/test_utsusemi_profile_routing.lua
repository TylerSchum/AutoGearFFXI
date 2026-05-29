-- test_utsusemi_profile_routing.lua
-- EXPECTED TO FAIL until MED-1 fix lands.
--
-- Utsusemi: Ichi/Ni (the shadow-creation ninjutsu) should be routed to a
-- dedicated Utsusemi profile (FC + ENMITY-tier weights — sub.utsusemi),
-- NOT to the generic midcast.enfeebling profile.
--
-- The current routing bug: several main-job specs (THF/SAM/MNK/DRG/BST) carry
-- a stub entry `sets.midcast.Utsusemi` → profile `midcast.enfeebling`. That
-- stub catches ALL Utsusemi casts at runtime and assigns a profile tuned for
-- enfeebling-skill / MACC, not for fast cast — costing the player real
-- shadow-creation speed.
--
-- After the fix the main spec entry should disappear (so subjob_merge
-- injects sub.utsusemi instead) OR be re-pointed to a Utsusemi profile.

local h     = require('tests/harness')
local jobs  = require('addon/AutoGear/lib/jobs')
local merge = require('addon/AutoGear/lib/subjob_merge')

h.group('med-1-utsusemi-profile-routing')

-- Collect every entry the build pipeline will solve for a (main, sub) pair:
-- main spec sets + sub-job merged sets.
local function all_entries(main_job, sub_job)
  local spec = jobs.spec(main_job)
  if not spec then return {} end
  local sub_entries = merge.build_entries(spec, sub_job)
  local out = {}
  for _, e in ipairs(spec.sets)    do out[#out+1] = e end
  for _, e in ipairs(sub_entries)  do out[#out+1] = e end
  return out
end

local function is_utsusemi_path(path)
  return path:find('Utsusemi', 1, true) ~= nil
end

local function profile_is_utsusemi(profile_name)
  if not profile_name then return false end
  return profile_name:lower():find('utsusemi', 1, true) ~= nil
end

-- Find at least one Utsusemi entry across (main, /NIN) and assert it routes
-- to a dedicated Utsusemi profile, not midcast.enfeebling.
local function assert_utsusemi_routed(main_job)
  local entries = all_entries(main_job, 'NIN')
  local found_any = false
  for _, e in ipairs(entries) do
    if is_utsusemi_path(e.path) then
      found_any = true
      h.assert_truthy(
        profile_is_utsusemi(e.profile),
        ('%s/NIN: %s routed to %q (expected sub.utsusemi or *utsusemi*)'):format(
          main_job, e.path, tostring(e.profile)))
      h.assert_truthy(
        e.profile ~= 'midcast.enfeebling',
        ('%s/NIN: %s wrongly routed to midcast.enfeebling'):format(
          main_job, e.path))
    end
  end
  h.assert_truthy(found_any,
    ('%s/NIN should produce at least one Utsusemi entry'):format(main_job))
end

h.test('THF/NIN Utsusemi entries route to sub.utsusemi', function()
  assert_utsusemi_routed('THF')
end)

h.test('SAM/NIN Utsusemi entries route to sub.utsusemi', function()
  assert_utsusemi_routed('SAM')
end)

h.test('MNK/NIN Utsusemi entries route to sub.utsusemi', function()
  assert_utsusemi_routed('MNK')
end)

h.test('DRG/NIN Utsusemi entries route to sub.utsusemi', function()
  assert_utsusemi_routed('DRG')
end)

h.test('BST/NIN Utsusemi entries route to sub.utsusemi', function()
  assert_utsusemi_routed('BST')
end)

-- And no Utsusemi entry anywhere may map to midcast.enfeebling.
h.test('no main spec routes Utsusemi to midcast.enfeebling', function()
  for _, job in ipairs(jobs.supported()) do
    local spec = jobs.spec(job)
    for _, entry in ipairs(spec.sets) do
      if is_utsusemi_path(entry.path) then
        h.assert_truthy(entry.profile ~= 'midcast.enfeebling',
          ('%s: %s routes to midcast.enfeebling'):format(job, entry.path))
      end
    end
  end
end)
