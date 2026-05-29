-- test_empty_objective.lua
-- EXPECTED TO FAIL until MED-8 fix lands.
--
-- pick_top's eligibility gate is `primary > 0`, where primary is the dot
-- product of item stats and profile.objective. When profile.objective is
-- empty (or all weights happen to be zero), EVERY item scores 0 and is
-- declared ineligible, so the solver returns an empty assignment.
--
-- This is wrong for constraint-only profiles (e.g. "I just want HASTE >=
-- 10% for this enhancing precast, no other priorities"). The expected
-- behavior is to fall back to constraint-satisfaction picking: choose items
-- that contribute toward the constraint floor / cap, even if objective is
-- empty.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('med-8-empty-objective')

h.test('empty objective + HASTE min: solver still picks HASTE pieces', function()
  -- The pool has HASTE pieces in head, body, hands so the floor 0.10 is
  -- trivially achievable. Objective is intentionally empty.
  local db = fs.mock_db{
    ['HasteHead'] = fs.entry({'head'},  { HASTE = 0.10 }),
    ['HasteBody'] = fs.entry({'body'},  { HASTE = 0.10 }),
    ['HasteHands']= fs.entry({'hands'}, { HASTE = 0.10 }),
    ['JunkLegs']  = fs.entry({'legs'},  { DEF = 50 }),
  }
  local scan = {
    fs.owned('HasteHead'),
    fs.owned('HasteBody'),
    fs.owned('HasteHands'),
    fs.owned('JunkLegs'),
  }
  local ctx = fs.ctx{ items_db = db, scan = scan }

  local profile = {
    set_type    = 'precast_fc',
    constraints = { HASTE = { min = 0.10 } },
    objective   = {},
  }

  local r = solver.build_set(ctx, profile)
  local haste = fs.stat_total(ctx, r.assignment, 'HASTE')
  h.assert_truthy(haste >= 0.10 - 1e-6,
    'empty-objective profile failed to satisfy HASTE min: got '..tostring(haste)..
    ' (assignment likely empty due to primary>0 eligibility gate)')
end)

h.test('empty objective: at least one slot is filled when items exist', function()
  -- Same idea, but loosen the assertion to "some slot filled". Even a
  -- constraint-free empty-objective should not silently produce an empty
  -- assignment when the player owns matching items.
  local db = fs.mock_db{
    ['Plain1'] = fs.entry({'head'}, { DEF = 10 }),
    ['Plain2'] = fs.entry({'body'}, { DEF = 10 }),
  }
  local scan = {
    fs.owned('Plain1'),
    fs.owned('Plain2'),
  }
  local ctx = fs.ctx{ items_db = db, scan = scan }

  local profile = {
    set_type    = 'precast_fc',
    constraints = { HASTE = { min = 0.0 } },   -- trivially satisfied
    objective   = {},
  }

  local r = solver.build_set(ctx, profile)
  local filled = 0
  for _, item in pairs(r.assignment) do
    if item then filled = filled + 1 end
  end
  h.assert_truthy(filled > 0,
    'empty-objective profile returned an empty assignment despite available items')
end)
