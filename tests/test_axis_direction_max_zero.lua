-- test_axis_direction_max_zero.lua
-- EXPECTED TO FAIL until CRIT-7 fix lands.
--
-- solver.axis_direction returns the "better" direction for a stat axis:
--   +1 = higher is better (HASTE, DA, ENMITY for tanks)
--   -1 = lower is better  (PDT, MDT — more-negative = more mitigation)
--
-- The current implementation walks objective first (sign of weight wins),
-- then falls back to constraints (a bound < 0 → -1, else 1). The bug:
-- when a constraint uses `max = 0` (e.g. PDT must not be positive), the
-- bound is exactly 0, so the `c.max < 0` test is FALSE → axis_direction
-- returns +1 ("higher is better"). For PDT/MDT this inverts the correct
-- direction, so domination pruning drops items with PDT=-10 in favor of
-- PDT=0 items.
--
-- Tests assert build_set behavior: an item with NEGATIVE PDT should
-- out-rank an item with PDT=0 under a max=0 PDT constraint, regardless
-- of whether the profile spells out a PDT objective weight or not.

local h        = require('tests/harness')
local solver   = require('addon/AutoGear/lib/solver')
local f        = require('tests/fixtures_synthetic')

h.group('crit-7-axis-direction-max-zero')

-- Helper: build a tiny one-slot scan & DB with two competing items.
local function two_item_ctx(stat_a, stat_b)
  local owned_a = f.owned('GoodItem')
  local owned_b = f.owned('NeutralItem')
  local db = f.mock_db({
    ['GoodItem']    = f.entry({'head'}, stat_a),
    ['NeutralItem'] = f.entry({'head'}, stat_b),
  })
  return f.ctx({ items_db = db, scan = { owned_a, owned_b }, job = 'WAR' })
end

-- ── Domination test: with NO objective weight on PDT, axis_direction must
-- still treat lower-as-better for a max=0 constraint, otherwise the better
-- item (PDT=-0.1) gets dominated by the neutral one (PDT=0) and pruned.
h.test('PDT max=0, NO PDT in objective: PDT=-0.10+HASTE item not pruned by PDT=0+HASTE item', function()
  -- Two items, same HASTE so neither dominates on objective axis;
  -- they differ only on PDT (constraint-only stat).
  local owned_a = f.owned('PdtGoodItem')   -- PDT=-0.10, HASTE=0.05
  local owned_b = f.owned('PdtFlatItem')   -- PDT= 0.00, HASTE=0.05
  local db = f.mock_db({
    ['PdtGoodItem'] = f.entry({'head'}, { PDT = -0.10, HASTE = 0.05 }),
    ['PdtFlatItem'] = f.entry({'head'}, { PDT =  0.00, HASTE = 0.05 }),
  })
  local ctx = f.ctx({ items_db = db, scan = { owned_a, owned_b }, job = 'WAR' })
  local profile = {
    set_type    = 'engaged',
    constraints = { PDT = { max = 0 } },
    objective   = { HASTE = 1.0 },   -- NO PDT term; PDT is constraint-only.
  }
  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'solver should equip something in head')
  h.assert_eq(r.assignment.head.name, 'PdtGoodItem',
    'PDT=-0.10 must NOT be dominated by PDT=0 when constraint is max=0 (lower=better)')
end)

h.test('PDT max=0 with PDT objective weight: item with PDT=-0.1 picked over PDT=0', function()
  local ctx = two_item_ctx({ PDT = -0.10 }, { PDT = 0 })
  local profile = {
    set_type    = 'dt',
    constraints = { PDT = { max = 0 } },
    objective   = { PDT = -1.0 },   -- weight is negative → lower is better
  }
  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'solver should equip something in head')
  h.assert_eq(r.assignment.head.name, 'GoodItem',
    'PDT=-0.10 item should out-rank PDT=0 item under max=0 constraint')
end)

h.test('MDT max=0, NO MDT in objective: MDT=-0.05+HASTE item not pruned by MDT=0+HASTE', function()
  local owned_a = f.owned('MdtGoodItem')
  local owned_b = f.owned('MdtFlatItem')
  local db = f.mock_db({
    ['MdtGoodItem'] = f.entry({'head'}, { MDT = -0.05, HASTE = 0.05 }),
    ['MdtFlatItem'] = f.entry({'head'}, { MDT =  0.00, HASTE = 0.05 }),
  })
  local ctx = f.ctx({ items_db = db, scan = { owned_a, owned_b }, job = 'WAR' })
  local profile = {
    set_type    = 'engaged',
    constraints = { MDT = { max = 0 } },
    objective   = { HASTE = 1.0 },   -- NO MDT term; MDT is constraint-only.
  }
  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'solver should equip something in head')
  h.assert_eq(r.assignment.head.name, 'MdtGoodItem',
    'MDT=-0.05 must NOT be dominated by MDT=0 when constraint is max=0 (lower=better)')
end)

h.test('ENMITY objective: higher enmity beats lower (tank profile)', function()
  local owned_a = f.owned('HighEnmityItem')
  local owned_b = f.owned('LowEnmityItem')
  local db = f.mock_db({
    ['HighEnmityItem'] = f.entry({'head'}, { ENMITY = 10 }),
    ['LowEnmityItem']  = f.entry({'head'}, { ENMITY = 5 }),
  })
  local ctx = f.ctx({ items_db = db, scan = { owned_a, owned_b }, job = 'PLD' })
  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { ENMITY = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'solver should equip something in head')
  h.assert_eq(r.assignment.head.name, 'HighEnmityItem',
    'ENMITY=10 should beat ENMITY=5 under positive objective weight')
end)

-- Lower-level assertion: axis_direction on a profile whose only PDT
-- statement is `max = 0` must return -1 (lower is better).
-- Skip silently if solver does not export axis_direction (private).
h.test('axis_direction(PDT) under {max=0} only returns -1', function()
  if not solver.axis_direction then
    -- Function is module-local; this is OK — behavioral tests above
    -- already pin the bug. Mark as passing with a note.
    return
  end
  local profile = {
    set_type    = 'dt',
    constraints = { PDT = { max = 0 } },
    objective   = {},
  }
  local dir = solver.axis_direction(profile, 'PDT')
  h.assert_eq(dir, -1, 'PDT axis must be lower-is-better when max=0 is the only bound')
end)
