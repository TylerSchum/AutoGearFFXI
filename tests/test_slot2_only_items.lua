-- test_slot2_only_items.lua
-- EXPECTED TO FAIL until MED-7 fix lands.
--
-- The solver builds paired-slot pools by calling filter_for_slot(..., 'ear1')
-- once and using the survivors for BOTH earrings. An item whose `slots` list
-- declares only 'ear2' (or only 'ring2') never enters the pool because
-- filter_for_slot('ear1') doesn't match it.
--
-- Real items use the ear2-only / ring2-only slot encoding (e.g. some JSE
-- earrings and PvP-augment rings are coded as right-side only). Those items
-- silently disappear from solver consideration.
--
-- The fix: pair-slot pool construction must union items legal in either
-- position OR be done per-slot and merged.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('med-7-slot2-only-items')

h.test('ear2-only item is picked when it dominates', function()
  -- Ear2-only item with strong stats vs an ear1-or-ear2 weak alternative.
  -- Without the bug fix, the ear2-only item is filtered out (filter looks
  -- for slot 'ear1' in slots list, doesn't find it on ear2-only items).
  local db = fs.mock_db{
    ['Ear2Only']    = fs.entry({'ear2'},          { DA = 0.10, STP = 0.10 }, { unique = true }),
    ['WeakBothEar'] = fs.entry({'ear1','ear2'},   { DA = 0.01, STP = 0.01 }, { unique = true }),
  }
  local scan = {
    fs.owned('Ear2Only'),
    fs.owned('WeakBothEar'),
  }
  local ctx = fs.ctx{ items_db = db, scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { DA = 1.0, STP = 1.0 },
  }

  local r = solver.build_set(ctx, profile)
  -- The ear2-only item must appear in one of the earring slots (the solver
  -- can put it in ear2 specifically, but at minimum it must be selected).
  local equipped_names = {}
  if r.assignment.ear1 then equipped_names[r.assignment.ear1.name] = true end
  if r.assignment.ear2 then equipped_names[r.assignment.ear2.name] = true end
  h.assert_truthy(equipped_names['Ear2Only'],
    'ear2-only high-stat item was never selected (got: '..
    (r.assignment.ear1 and r.assignment.ear1.name or 'nil')..' / '..
    (r.assignment.ear2 and r.assignment.ear2.name or 'nil')..')')
end)

h.test('ring2-only item is picked when it dominates', function()
  local db = fs.mock_db{
    ['Ring2Only']    = fs.entry({'ring2'},           { DA = 0.10, STR = 15 }, { unique = true }),
    ['WeakBothRing'] = fs.entry({'ring1','ring2'},   { DA = 0.01, STR = 1 },  { unique = true }),
  }
  local scan = {
    fs.owned('Ring2Only'),
    fs.owned('WeakBothRing'),
  }
  local ctx = fs.ctx{ items_db = db, scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { DA = 1.0, STR = 0.1 },
  }

  local r = solver.build_set(ctx, profile)
  local equipped_names = {}
  if r.assignment.ring1 then equipped_names[r.assignment.ring1.name] = true end
  if r.assignment.ring2 then equipped_names[r.assignment.ring2.name] = true end
  h.assert_truthy(equipped_names['Ring2Only'],
    'ring2-only high-stat item was never selected (got: '..
    (r.assignment.ring1 and r.assignment.ring1.name or 'nil')..' / '..
    (r.assignment.ring2 and r.assignment.ring2.name or 'nil')..')')
end)
