-- test_orphan_profiles.lua
-- EXPECTED TO FAIL until CRIT-4 fix lands.
--
-- jobs.lua maps job-set paths to named profiles. Every profile referenced
-- must exist in profiles.lua, otherwise the emitter produces an empty
-- (no-objective) set or crashes when fetching constraints.
--
-- Known suspected orphans (verify against current state):
--   blu.tp           — BLU.engaged variants used to reference this
--   dnc.tp           — DNC.engaged variants used to reference this
--   brd.song_potency — soul-voice-tagged song profile
--   tp.uncapped_atk  — alternate engaged profile for low-buff scenarios
--
-- This test exhaustively scans every job spec and asserts that every
-- profile name referenced resolves through profiles.get(name).

local h        = require('tests/harness')
local jobs     = require('addon/AutoGear/lib/jobs')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('crit-4-orphan-profiles')

h.test('every profile referenced by every job spec resolves', function()
  local orphans = {}
  local seen = {}
  for _, job_short in ipairs(jobs.supported()) do
    local spec = jobs.spec(job_short)
    if spec and spec.sets then
      for _, entry in ipairs(spec.sets) do
        local pname = entry.profile
        if pname and not seen[pname] then
          seen[pname] = true
          if profiles.get(pname) == nil then
            orphans[#orphans+1] = string.format('%s -> %s', job_short, pname)
          end
        end
      end
    end
  end
  if #orphans > 0 then
    error('orphan profile references: '..table.concat(orphans, ', '), 2)
  end
end)

-- Explicit asserts for the four known suspects so the failure message
-- pinpoints exactly which names need adding to profiles.lua.
h.test('profile blu.tp is defined', function()
  h.assert_truthy(profiles.get('blu.tp'), 'profiles.lua missing blu.tp')
end)

h.test('profile dnc.tp is defined', function()
  h.assert_truthy(profiles.get('dnc.tp'), 'profiles.lua missing dnc.tp')
end)

h.test('profile brd.song_potency is defined', function()
  h.assert_truthy(profiles.get('brd.song_potency'),
    'profiles.lua missing brd.song_potency')
end)

h.test('profile tp.uncapped_atk is defined', function()
  h.assert_truthy(profiles.get('tp.uncapped_atk'),
    'profiles.lua missing tp.uncapped_atk')
end)
