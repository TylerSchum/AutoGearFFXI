-- test_domination_tiebreak.lua
-- EXPECTED TO FAIL until MED-2 fix lands.
--
-- The domination prune (solver.dominates) compares two items only on the
-- union of profile.constraints and profile.objective axes. Tiebreak stats
-- are ignored. Result: when two items TIE on every primary axis but one
-- strictly wins on a tiebreak axis, the tiebreak winner is incorrectly
-- declared "dominated" and dropped from the pool — so greedy never sees it.
--
-- This test builds two head items with identical primary stats (HASTE=0.10)
-- but different ACC (tiebreak axis only). The ACC=20 item should survive
-- and be selected.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('med-2-domination-tiebreak')

-- The bug: dominates() considers only profile.constraints ∪ profile.objective
-- axes. A heavily-weighted tiebreak axis is ignored. An item that loses a
-- tiny amount of primary weight but carries a huge tiebreak bonus is wrongly
-- dropped because the dominator never sees the tiebreak compensation.
h.test('tiebreak axis prevents wrongful domination', function()
  local defs = {
    -- HeadStrong wins HASTE by 0.01 (tiny primary lead).
    -- HeadTiebreak ties closely on HASTE but has ACC=50 (huge tiebreak).
    -- With objective {HASTE=1} and tiebreak {ACC=1}:
    --   HeadStrong total   = 0.10*1 + 0*1   = 0.10
    --   HeadTiebreak total = 0.09*1 + 50*1  = 50.09
    -- So HeadTiebreak should be selected. But the dominator only sees the
    -- HASTE axis; it concludes HeadStrong dominates HeadTiebreak (HASTE
    -- 0.10 > 0.09, no other axes), prunes HeadTiebreak, and picks HeadStrong.
    ['HeadStrong']   = fs.entry({'head'}, { HASTE = 0.10, ACC = 0  }),
    ['HeadTiebreak'] = fs.entry({'head'}, { HASTE = 0.09, ACC = 50 }),
  }
  local scan = {
    fs.owned('HeadStrong'),
    fs.owned('HeadTiebreak'),
  }
  local ctx = fs.ctx{ items_db = fs.mock_db(defs), scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 1.0 },
    tiebreak    = { ACC   = 1.0 },
  }

  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'head slot should be filled')
  h.assert_eq(r.assignment.head.name, 'HeadTiebreak',
    'tiebreak ACC=50 should beat tiny primary lead — dominator pruned it')
end)

-- A second variant: when two head items have identical primary stats and
-- differ only on tiebreak. The lower-tiebreak item must not dominate the
-- higher-tiebreak item.
h.test('identical primary stats: tiebreak winner is selected', function()
  local defs = {
    ['HeadTiePoor'] = fs.entry({'head'}, { HASTE = 0.10, ACC = 0  }),
    ['HeadTieRich'] = fs.entry({'head'}, { HASTE = 0.10, ACC = 20 }),
  }
  local scan = {
    fs.owned('HeadTiePoor'),
    fs.owned('HeadTieRich'),
  }
  local ctx = fs.ctx{ items_db = fs.mock_db(defs), scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 1.0 },
    tiebreak    = { ACC   = 1.0 },
  }

  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'head slot should be filled')
  h.assert_eq(r.assignment.head.name, 'HeadTieRich',
    'tie on HASTE → tiebreak ACC must select HeadTieRich')
end)
