-- test_sub_dw_level_scaling.lua
--
-- EXPECTED TO FAIL until LOW-3 fix lands.
--
-- /NIN at level 30 grants 0% sub-job Dual Wield (the innate tier kicks in at
-- level 25, granting only 10% to a sub-NIN at L25-44; at L45 it becomes
-- 15%, and at lvl 49+ it caps). dw.lua's SUB_DW_BONUS is a flat table:
--   { NIN = 0.15, DNC = 0.10 }
-- — no sub_level lookup at all. A WAR/NIN at level 30 receives the same
-- 15% bonus as a WAR/NIN at level 99, which inflates innate and shrinks the
-- gear-DW floor below what real gameplay requires.
--
-- The fix should accept a `sub_level` parameter on dw.resolve and consult
-- caps.sub_dw[<sub>][<lvl>] (already present in data/caps.lua) to scale.
-- Tests assert the gear_floor differs at sub_level=30 vs sub_level=49.

local h        = require('tests/harness')
local dw       = require('addon/AutoGear/lib/dw')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('sub-dw-level-scaling')

local function get(name)
  -- Fresh clone so tests can't mutate the registered profile.
  local p = profiles.get(name)
  local out = {}
  for k, v in pairs(p) do out[k] = v end
  out.constraints = {}
  for k, v in pairs(p.constraints) do out.constraints[k] = v end
  return out
end

h.test('WAR/NIN sub_level=30 has a HIGHER gear-DW floor than sub_level=49', function()
  -- At sub level 30, /NIN should grant LESS than 15% (around 10% per caps).
  -- That means the gear-DW floor (cap_total - main_innate - sub_innate)
  -- must be HIGHER at sub_level=30 than at sub_level=49.
  local p30 = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'NIN', 30)
  local p49 = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'NIN', 49)
  h.assert_truthy(p30 and p30.constraints and p30.constraints.DW,
    'resolve must return DW constraint at sub_level=30')
  h.assert_truthy(p49 and p49.constraints and p49.constraints.DW,
    'resolve must return DW constraint at sub_level=49')
  h.assert_truthy(p30.constraints.DW.min > p49.constraints.DW.min + 1e-6,
    ('sub_level=30 gear-DW floor (%s) must exceed sub_level=49 floor (%s)'):format(
      tostring(p30.constraints.DW.min), tostring(p49.constraints.DW.min)))
end)

h.test('WAR/NIN sub_level=49 matches current "WAR/NIN no_march → 58%" reference', function()
  -- At sub_level=49+, /NIN provides 15%, so the no_march floor is 73-15 = 58%.
  -- This pins the high end of the scaling so the fix doesn't regress the
  -- existing pass case (tests/test_dw.lua: 'WAR/NIN no_march → gear floor 58%').
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'NIN', 49)
  h.assert_near(p.constraints.DW.min, 0.58, 1e-6,
    'WAR/NIN sub_level=49 should keep the 58% floor for backwards-compat')
end)

h.test('WAR/DNC sub_level=20 differs from sub_level=40 (DNC tier scaling)', function()
  -- /DNC ramps 5% (L20) → 10% (L40+).
  local p20 = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'DNC', 20)
  local p40 = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'DNC', 40)
  h.assert_truthy(p20.constraints.DW.min > p40.constraints.DW.min + 1e-6,
    ('DNC sub_level=20 floor (%s) should exceed DNC sub_level=40 floor (%s)'):format(
      tostring(p20.constraints.DW.min), tostring(p40.constraints.DW.min)))
end)
