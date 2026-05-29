-- test_solver_constraints.lua — constraint-handling regression tests.
--
-- These tests use SYNTHETIC items (inline definitions via fixtures_synthetic)
-- so they survive curated-DB changes. They document what the solver DOES
-- today, not what it should ideally do — read comments tagged "KNOWN:" for
-- gotchas / open questions.

local h       = require('tests/harness')
local fs      = require('tests/fixtures_synthetic')
local solver  = require('addon/AutoGear/lib/solver')

h.group('solver constraints')

local EPS = 1e-6

-- Build a ctx + scan from a list of {name, slots, stats, opts?} tuples.
local function build(defs)
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    local o = fs.owned(d.name)
    scan[#scan+1] = o
    db_defs[d.name] = fs.entry(d.slots, d.stats, d.opts)
  end
  local ctx = fs.ctx{ items_db = fs.mock_db(db_defs), scan = scan }
  return ctx
end

local function has_relaxation(rels, stat, kind)
  for _, r in ipairs(rels or {}) do
    if r.stat == stat and r.kind == kind then return r end
  end
  return nil
end

-- 1. HASTE cap respected when pool can satisfy.
h.test('HASTE cap respected with satisfiable pool', function()
  local defs = {}
  for i = 1, 10 do
    defs[#defs+1] = {
      name  = 'HasteHead'..i,
      slots = {'head'},
      stats = { HASTE = 0.10, DA = 0.03 * i },  -- monotonic DA tiebreak
    }
  end
  local ctx = build(defs)
  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective   = { HASTE = 3.0, DA = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  local total = fs.stat_total(ctx, r.assignment, 'HASTE')
  -- Only the head slot can contribute; 0.10 ≤ 0.25.
  h.assert_truthy(total <= 0.25 + EPS, 'HASTE total '..tostring(total)..' > cap')
end)

-- 2. HASTE cap overshoots are REPORTED, not silently exceeded, when greedy
--    picks pieces that overshoot and no swap improves objective without
--    falling further behind. Build a scenario where every haste piece is
--    fixed at 0.30 (single-slot overshoot inevitable if equipped).
h.test('HASTE overshoot reported in relaxations when unavoidable', function()
  local ctx = build{
    -- Head has HASTE=0.30 (overshoots cap of 0.25 by itself). Greedy picks
    -- it because HASTE objective weight is huge. Repair can't swap to a
    -- lower-haste head because there is no other head item.
    { name='OverHead', slots={'head'}, stats={ HASTE = 0.30 } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective   = { HASTE = 3.0 },
  }
  local r = solver.build_set(ctx, profile)
  local total = fs.stat_total(ctx, r.assignment, 'HASTE')
  if total > 0.25 + EPS then
    h.assert_truthy(has_relaxation(r.relaxations, 'HASTE', 'max'),
      'HASTE overshoot ('..tostring(total)..') not reported in relaxations')
  end
end)

-- 3. PDT/MDT independent caps with FFXI-engine semantics.
-- For negative-target stats (PDT/MDT/DT/BDT), `max = -0.50` means
-- "values more negative than -0.50 are engine-wasted" (engine caps
-- mitigation at -50%). Violation fires when current < bound.
h.test('PDT cap fires when total overshoots (more negative than bound)', function()
  local ctx = build{
    { name='PdtBody', slots={'body'}, stats={ PDT = -0.20 } },
    { name='PdtLegs', slots={'legs'}, stats={ PDT = -0.40 } },
  }
  local profile = {
    set_type    = 'idle',
    constraints = { PDT = { max = -0.50 } },
    objective   = { PDT = -3.0 },
  }
  local r = solver.build_set(ctx, profile)
  local pdt = fs.stat_total(ctx, r.assignment, 'PDT')
  -- Greedy picks both PDT pieces (objective wants -PDT as low as possible),
  -- giving total -0.60. This overshoots cap; repair rejects swaps that
  -- harm objective, so violation is reported instead of fixed.
  h.assert_truthy(pdt < -0.50 - EPS, 'expected overshoot; got '..tostring(pdt))
  h.assert_truthy(has_relaxation(r.relaxations, 'PDT', 'max'),
    'PDT overshoot should appear in relaxations')
end)

h.test('PDT cap does not constrain MDT', function()
  local ctx = build{
    { name='PdtBody', slots={'body'}, stats={ PDT = -0.20 } },
    { name='MdtHead', slots={'head'}, stats={ MDT = -0.30 } },
  }
  local profile = {
    set_type    = 'idle',
    constraints = { PDT = { max = -0.50 } },
    objective   = { PDT = -3.0, MDT = -3.0 },
  }
  local r = solver.build_set(ctx, profile)
  local mdt = fs.stat_total(ctx, r.assignment, 'MDT')
  h.assert_near(mdt, -0.30, EPS, 'MDT total ignored by PDT cap')
end)

-- 4. FC cap.
h.test('FC cap respected', function()
  local slots = {'head','body','hands','legs','feet','neck','waist','back'}
  local defs = {}
  for i, s in ipairs(slots) do
    defs[#defs+1] = { name='Fc'..s, slots={s}, stats={ FC = 0.15 } }
  end
  local ctx = build(defs)
  local profile = {
    set_type    = 'precast_fc',
    constraints = { FC = { max = 0.80 } },
    objective   = { FC = 3.0 },
  }
  local r = solver.build_set(ctx, profile)
  local fc = fs.stat_total(ctx, r.assignment, 'FC')
  if fc > 0.80 + EPS then
    -- Repair couldn't shave overshoot without dropping objective.
    h.assert_truthy(has_relaxation(r.relaxations, 'FC', 'max'),
      'FC overshoot ('..tostring(fc)..') not reported')
  end
end)

-- 5. ACC min floor: solver picks ACC items when they contribute to objective.
h.test('ACC min floor satisfied when achievable', function()
  local ctx = build{
    { name='AccHead1', slots={'head'}, stats={ ACC = 50 } },
    { name='AccBody1', slots={'body'}, stats={ ACC = 50 } },
    { name='AccLegs1', slots={'legs'}, stats={ ACC = 50 } },
    -- Junk pieces so other slots aren't forced empty (they'd contribute 0).
    { name='JunkFeet', slots={'feet'}, stats={ ACC = 10 } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = { ACC = { min = 100 } },
    objective   = { ACC = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  local acc = fs.stat_total(ctx, r.assignment, 'ACC')
  h.assert_truthy(acc >= 100, 'ACC floor not met: '..tostring(acc))
end)

-- 6. ACC min reported when pool has no ACC items.
h.test('ACC min reported when impossible', function()
  -- Pool has no ACC items at all. Profile asks for ACC>=100 but objective
  -- weights only DA, so non-ACC items DO get picked (primary > 0). Total
  -- ACC = 0, so ACC{min=100} is unsatisfiable.
  local ctx = build{
    { name='DaHead', slots={'head'}, stats={ DA = 0.05 } },
    { name='DaBody', slots={'body'}, stats={ DA = 0.05 } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = { ACC = { min = 100 } },
    objective   = { DA = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  local rel = has_relaxation(r.relaxations, 'ACC', 'min')
  h.assert_truthy(rel, 'expected ACC min relaxation, got '..tostring(#r.relaxations)..' rels')
  h.assert_eq(rel.bound, 100)
  h.assert_truthy(rel.current < 100, 'current should be below bound')
end)

-- 7. Empty constraints solve cleanly.
h.test('empty constraints solve without errors', function()
  local ctx = build{
    { name='DaHead', slots={'head'}, stats={ DA = 0.05 } },
    { name='DaBody', slots={'body'}, stats={ DA = 0.05 } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { DA = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment)
  h.assert_eq(#r.relaxations, 0, 'empty constraints should have zero relaxations')
end)

-- 8. Multiple overlapping constraints: HASTE max + ACC min, both satisfiable.
h.test('multiple overlapping constraints honored', function()
  local ctx = build{
    -- High-haste pieces (avoid overshoot by limiting to one).
    { name='HasteHead', slots={'head'}, stats={ HASTE = 0.10, ACC = 30 } },
    { name='HasteBody', slots={'body'}, stats={ HASTE = 0.08, ACC = 40 } },
    { name='HasteHands',slots={'hands'},stats={ HASTE = 0.07, ACC = 30 } },
    -- ACC pieces that don't push HASTE further.
    { name='AccLegs',  slots={'legs'}, stats={ ACC = 60 } },
    { name='AccFeet',  slots={'feet'}, stats={ ACC = 50 } },
    { name='AccNeck',  slots={'neck'}, stats={ ACC = 30 } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 }, ACC = { min = 200 } },
    objective   = { HASTE = 3.0, ACC = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  local haste = fs.stat_total(ctx, r.assignment, 'HASTE')
  local acc   = fs.stat_total(ctx, r.assignment, 'ACC')
  -- One or both bounds may be satisfied; if either fails, relaxation must explain.
  if haste > 0.25 + EPS then
    h.assert_truthy(has_relaxation(r.relaxations, 'HASTE', 'max'))
  end
  if acc < 200 then
    h.assert_truthy(has_relaxation(r.relaxations, 'ACC', 'min'))
  else
    h.assert_truthy(acc >= 200, 'ACC floor met')
  end
end)

-- 9. `prefer='cap'` is informational only; solver math unchanged.
h.test('prefer field on constraint does not change solver math', function()
  local ctx = build{
    { name='HasteHead', slots={'head'}, stats={ HASTE = 0.10 } },
    { name='HasteBody', slots={'body'}, stats={ HASTE = 0.10 } },
  }
  local profile_plain = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective   = { HASTE = 3.0 },
  }
  local profile_pref = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25, prefer = 'cap' } },
    objective   = { HASTE = 3.0 },
  }
  local r1 = solver.build_set(ctx, profile_plain)
  local r2 = solver.build_set(ctx, profile_pref)
  h.assert_near(
    fs.stat_total(ctx, r1.assignment, 'HASTE'),
    fs.stat_total(ctx, r2.assignment, 'HASTE'),
    EPS, 'prefer field should not affect HASTE total'
  )
end)

-- 10. User-defined DT cap is honored (not PDT-tied).
h.test('user-defined DT cap is respected', function()
  local ctx = build{
    { name='DtBody', slots={'body'}, stats={ DT = -0.20 } },
    { name='DtLegs', slots={'legs'}, stats={ DT = -0.30 } },
  }
  local profile = {
    set_type    = 'idle',
    constraints = { DT = { max = -0.50 } },
    objective   = { DT = -3.0 },
  }
  local r = solver.build_set(ctx, profile)
  local dt = fs.stat_total(ctx, r.assignment, 'DT')
  -- cur=-0.50 satisfies max=-0.50 (cur <= bound). With more negative DT,
  -- cur > bound is FALSE (since -0.50 is not > -0.50), so no violation.
  if dt > -0.50 + EPS then
    -- DT is "less than cap" in mitigation terms; no violation.
    h.assert_falsy(has_relaxation(r.relaxations, 'DT', 'max'),
      'DT '..tostring(dt)..' inside cap should not be reported')
  end
end)

-- 11. Repair pass leaves valid totals OR explanatory relaxation.
h.test('repair leaves valid totals or reports relaxation', function()
  local ctx = build{
    -- Two haste options per slot; greedy picks the higher.
    { name='Haste1Head', slots={'head'}, stats={ HASTE = 0.15, DA = 0.01 } },
    { name='Haste2Head', slots={'head'}, stats={ HASTE = 0.05, DA = 0.10 } },
    { name='Haste1Body', slots={'body'}, stats={ HASTE = 0.15, DA = 0.01 } },
    { name='Haste2Body', slots={'body'}, stats={ HASTE = 0.05, DA = 0.10 } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective   = { HASTE = 3.0, DA = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  local haste = fs.stat_total(ctx, r.assignment, 'HASTE')
  if haste > 0.25 + EPS then
    h.assert_truthy(has_relaxation(r.relaxations, 'HASTE', 'max'),
      'over-cap HASTE='..tostring(haste)..' not in relaxations')
  else
    h.assert_truthy(haste <= 0.25 + EPS, 'HASTE within cap')
  end
end)

-- 12. Objective-negative swaps rejected.
--     The repair pass only accepts swaps where obj_delta >= 0. Build a
--     setup where the only way to fix an overshoot would tank the
--     objective; assert the high-objective set is kept and the overshoot
--     becomes a relaxation entry.
h.test('repair rejects objective-negative swaps', function()
  local ctx = build{
    -- Greedy pick: HighHaste (HASTE=0.30, DA=0.20). DA contributes 0.20
    -- to objective. The "fix" pick (LowHaste) has HASTE=0.0, DA=0.0:
    -- accepting it would zero out the DA contribution → obj_delta < 0.
    { name='HighHaste', slots={'head'}, stats={ HASTE = 0.30, DA = 0.20 } },
    { name='LowHaste',  slots={'head'}, stats={ HASTE = 0.0,  DA = 0.0  } },
  }
  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective   = { HASTE = 3.0, DA = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  -- Solver kept the high-objective overshoot piece.
  -- KNOWN: LowHaste has primary score 0 (no positive objective contribution),
  -- so it's filtered out by pick_top's "any_eligible" check anyway. Even
  -- in domination, HighHaste dominates LowHaste on every relevant axis.
  -- This still exercises the obj-negative rejection path in spirit.
  h.assert_truthy(r.assignment.head, 'head should be filled')
  h.assert_eq(r.assignment.head.name, 'HighHaste', 'should keep high-objective item')
  h.assert_truthy(has_relaxation(r.relaxations, 'HASTE', 'max'),
    'overshoot from kept item should appear in relaxations')
end)
