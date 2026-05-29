-- test_spec_minimum_entries.lua
-- EXPECTED TO FAIL until MED-5 fix lands.
--
-- WAR / THF / COR / DRG / SAM each have ~30+ set entries covering precast,
-- midcast, JA, and weapon-skill profiles. BLM, RDM, and NIN are stub-thin:
--   BLM = 7 entries  (only Fire/Blizzard/Thunder V midcast — no other tiers)
--   RDM = 7 entries  (no enhancing, no per-cure tiers, no JA buffs)
--   NIN = 11 entries (no midcast.ninjutsu*, no JA set)
--
-- A useful job spec should declare at least ~20 sets so the user gets:
--   * precast.FC + midcast for the spell families that job actually casts
--   * per-spell tier overrides for high-power nukes (BLM V tier minimum)
--   * weapon-skill entries for the job's main WS choices
--   * JA-augmented action sets for the job's signature abilities
--
-- This test asserts each of those three jobs has >= 20 entries. The fix
-- is to populate the specs with the same fidelity WAR/THF already have.

local h    = require('tests/harness')
local jobs = require('addon/AutoGear/lib/jobs')

h.group('med-5-spec-minimum-entries')

local MIN_ENTRIES = 20

local function spec_size(job_short)
  local spec = jobs.spec(job_short)
  if not spec or not spec.sets then return 0 end
  return #spec.sets
end

h.test('BLM spec has at least '..MIN_ENTRIES..' set entries', function()
  local n = spec_size('BLM')
  h.assert_truthy(n >= MIN_ENTRIES,
    ('BLM spec has %d entries, expected >= %d'):format(n, MIN_ENTRIES))
end)

h.test('RDM spec has at least '..MIN_ENTRIES..' set entries', function()
  local n = spec_size('RDM')
  h.assert_truthy(n >= MIN_ENTRIES,
    ('RDM spec has %d entries, expected >= %d'):format(n, MIN_ENTRIES))
end)

h.test('NIN spec has at least '..MIN_ENTRIES..' set entries', function()
  local n = spec_size('NIN')
  h.assert_truthy(n >= MIN_ENTRIES,
    ('NIN spec has %d entries, expected >= %d'):format(n, MIN_ENTRIES))
end)
