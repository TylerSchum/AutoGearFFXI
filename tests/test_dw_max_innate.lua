-- test_dw_max_innate.lua
-- EXPECTED TO FAIL until CRIT-10 fix lands.
--
-- FFXI Dual Wield innate stacking (BG-Wiki Dual Wield, verified 2026-05):
--
--   When the MAIN job has innate Dual Wield (NIN/DNC/THF/BLU), the sub-job
--   /NIN or /DNC innate DW DOES NOT add on top. Only the main innate
--   applies. The sub innate is "free" only when the main job has zero
--   innate DW (e.g. WAR/NIN, MNK/DNC).
--
--   Correct formula:
--     innate = max(main_innate, sub_innate_if_main_innate == 0)
--   simplified:
--     innate = (main_has_dw) ? main_innate : sub_innate
--
-- Current dw.lua line 45:
--     local innate = innate_for(job) + (SUB_DW_BONUS[sub_job] or 0)
-- This unconditionally ADDS sub-bonus, double-counting the /NIN bonus when
-- the main is already NIN. For NIN/NIN at the no_march tier:
--   buggy:   gear_floor = 0.73 - (0.35 + 0.15) = 0.23
--   correct: gear_floor = 0.73 - 0.35           = 0.38
--
-- Crucially, the existing test_dw.lua test "NIN/NIN no_march → gear floor 23%"
-- encodes the BUGGY math. That test should fail / be updated when this fix
-- lands. This file asserts the CORRECT semantics.

local h        = require('tests/harness')
local dw       = require('addon/AutoGear/lib/dw')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('crit-10-dw-max-innate')

local function get(name)
  local p = profiles.get(name)
  local out = {}
  for k, v in pairs(p) do out[k] = v end
  out.constraints = {}
  for k, v in pairs(p.constraints) do out.constraints[k] = v end
  return out
end

-- ── Main-has-DW + DW sub: sub bonus must NOT stack ──────────────────────────
h.test('NIN/NIN no_march → gear floor 38% (max, not sum)', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'NIN', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.38, 1e-6,
    'NIN main innate (0.35) already applies; /NIN sub bonus must NOT add')
end)

h.test('DNC/NIN no_march → gear floor 38% (max, not sum)', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'DNC', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.38, 1e-6,
    'DNC main innate (0.35) already applies; /NIN sub bonus must NOT add')
end)

h.test('THF/NIN no_march → gear floor 43% (max, not sum)', function()
  -- THF innate 0.30; 0.73 - 0.30 = 0.43.
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'THF', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.43, 1e-6,
    'THF main innate (0.30) already applies; /NIN sub bonus must NOT add')
end)

h.test('BLU/NIN no_march → gear floor 33% (max, not sum)', function()
  -- BLU innate 0.40; 0.73 - 0.40 = 0.33.
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'BLU', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.33, 1e-6,
    'BLU main innate (0.40) already applies; /NIN sub bonus must NOT add')
end)

h.test('NIN/DNC no_march → gear floor 38% (max, not sum)', function()
  -- NIN innate 0.35; /DNC sub bonus 0.10 must NOT stack.
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'NIN', 'DNC')
  h.assert_near(p.constraints.DW.min, 0.38, 1e-6,
    'NIN main innate already applies; /DNC sub bonus must NOT add')
end)

-- ── Main-has-NO-DW + DW sub: sub bonus IS the only innate (unchanged) ──────
h.test('WAR/NIN no_march → gear floor 58% (sub-only innate)', function()
  -- WAR has no main innate, /NIN gives 0.15 only; 0.73 - 0.15 = 0.58.
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.58, 1e-6,
    'WAR has no innate DW; /NIN sub bonus applies in full')
end)

h.test('WAR/DNC no_march → gear floor 63% (sub-only innate)', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'DNC')
  h.assert_near(p.constraints.DW.min, 0.63, 1e-6,
    'WAR has no innate DW; /DNC sub bonus (0.10) applies in full')
end)
