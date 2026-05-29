-- test_dw.lua — verify dw.resolve() rewrites gear-DW floor per job innate.

local h        = require('tests/harness')
local dw       = require('addon/AutoGear/lib/dw')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('dw resolver')

local function get(name)
  -- Return a fresh clone so tests don't mutate the registered profile.
  local p = profiles.get(name)
  local out = {}
  for k, v in pairs(p) do out[k] = v end
  out.constraints = {}
  for k, v in pairs(p.constraints) do out.constraints[k] = v end
  return out
end

h.test('NIN main no_march → gear floor 38%', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'NIN', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.38, 1e-6)
end)

h.test('DNC main no_march → gear floor 38%', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'DNC', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.38, 1e-6)
end)

h.test('THF main no_march → gear floor 43%', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'THF', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.43, 1e-6)
end)

h.test('BLU main no_march → gear floor 33%', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'BLU', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.33, 1e-6)
end)

h.test('WAR/NIN no_march → gear floor 58%', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.58, 1e-6)
end)

h.test('WAR/DNC no_march → gear floor 63%', function()
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'WAR', 'DNC')
  h.assert_near(p.constraints.DW.min, 0.63, 1e-6)
end)

h.test('NIN/NIN no_march → gear floor 38%', function()
  -- updated for CRIT-10: max(main, sub) not sum
  -- 0.73 - max(0.35, 0.15) = 0.38
  local p = dw.resolve(get('tp.dw_no_march'), 'tp.dw_no_march', 'NIN', 'NIN')
  h.assert_near(p.constraints.DW.min, 0.38, 1e-6)
end)

h.test('NIN main capped tier → gear floor 1%', function()
  local p = dw.resolve(get('tp.dw_capped'), 'tp.dw_capped', 'NIN', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.01, 1e-6)
end)

h.test('BLU/NIN capped tier → gear floor clamped to 0', function()
  local p = dw.resolve(get('tp.dw_capped'), 'tp.dw_capped', 'BLU', 'NIN')
  h.assert_near(p.constraints.DW.min, 0, 1e-6)
end)

h.test('non-DW profile passes through unchanged', function()
  local original = get('tp.attack_capped')
  h.assert_falsy(original.constraints.DW, 'precondition: no DW constraint')
  local p = dw.resolve(original, 'tp.attack_capped', 'NIN', 'WAR')
  h.assert_falsy(p.constraints.DW, 'should remain without DW constraint')
end)

h.test('unknown profile name → DW constraint unchanged', function()
  local p_in = {
    constraints = { DW = { min = 0.99 } },
    objective   = { HASTE = 3.0 },
  }
  local p_out = dw.resolve(p_in, 'something.weird', 'NIN', 'WAR')
  h.assert_near(p_out.constraints.DW.min, 0.99, 1e-6)
end)

h.test('nil profile returns nil cleanly', function()
  local p = dw.resolve(nil, 'tp.dw_capped', 'NIN', 'WAR')
  h.assert_falsy(p)
end)

h.test('NIN main march_x1 → gear floor 32%', function()
  local p = dw.resolve(get('tp.dw_march1'), 'tp.dw_march1', 'NIN', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.32, 1e-6)
end)

h.test('NIN main march_x2 → gear floor 22%', function()
  local p = dw.resolve(get('tp.dw_march2'), 'tp.dw_march2', 'NIN', 'WAR')
  h.assert_near(p.constraints.DW.min, 0.22, 1e-6)
end)
