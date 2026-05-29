-- test_move_speed_max_not_sum.lua
--
-- EXPECTED TO FAIL until MED-9 fix lands.
--
-- MOVE_SPEED in FFXI is a "highest single source wins" stat. Gear granting
-- +12% and +10% MOVE_SPEED does NOT sum to 22% — only the +12% applies (and
-- the +10% piece contributes nothing toward movement). The solver currently
-- treats MOVE_SPEED as additive in sum_assignment / totals, which inflates
-- objective scores and rewards stacking dud MS pieces.
--
-- These tests build a pool with two MOVE_SPEED items in different slots and
-- assert the solver's evaluation uses MAX(move_speed_items), not SUM.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('move_speed-max-not-sum')

-- Build a pool: two distinct slot pieces each with MOVE_SPEED, plus filler.
-- A profile that ONLY values MOVE_SPEED. The solver picks both; we then
-- assert the reported totals/score treat MS as a max-wins stat.
local function build_ctx()
  local defs = {
    -- head: +12% MS  (e.g. Jute Boots-like in a head slot for the test)
    { name='HeadHighMS', slots={'head'}, stats={ MOVE_SPEED = 0.12 } },
    -- feet: +10% MS  (lower-tier MS shoes)
    { name='FeetLowMS',  slots={'feet'}, stats={ MOVE_SPEED = 0.10 } },
    -- Plain filler items in other slots so the solver doesn't error out.
    { name='FillerBody', slots={'body'}, stats={ DEF = 50 } },
  }
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    scan[#scan+1] = fs.owned(d.name)
    db_defs[d.name] = fs.entry(d.slots, d.stats)
  end
  return fs.ctx{
    items_db = fs.mock_db(db_defs),
    scan = scan,
    job = 'WAR',
    level = 99,
  }
end

local function ms_profile()
  return {
    set_type    = 'idle',
    constraints = {},
    objective   = { MOVE_SPEED = 50.0 },
  }
end

h.test('totals report MOVE_SPEED as max(items), not sum', function()
  local ctx = build_ctx()
  local r = solver.build_set(ctx, ms_profile())
  -- Solver picks the +12% head and +10% feet (both score > 0 on MS objective).
  -- Sanity: confirm both got equipped (precondition for testing the bug).
  h.assert_truthy(r.assignment.head, 'precondition: head equipped')
  h.assert_truthy(r.assignment.feet, 'precondition: feet equipped')
  -- Correct behavior: r.totals.MOVE_SPEED should be 0.12 (the max),
  -- NOT 0.22 (the sum). Currently the solver sums → 0.22.
  h.assert_near(r.totals.MOVE_SPEED or 0, 0.12, 1e-6,
    'MOVE_SPEED total must be max of equipped pieces (FFXI: highest source wins)')
end)

h.test('objective score uses max(MOVE_SPEED), not sum', function()
  local ctx = build_ctx()
  local p = ms_profile()
  local r = solver.build_set(ctx, p)
  -- Compute objective from totals as the solver would.
  -- If totals.MS is sum (0.22), score = 0.22 * 50 = 11.0.
  -- If totals.MS is max (0.12), score = 0.12 * 50 = 6.0.
  local ms = r.totals.MOVE_SPEED or 0
  local score = ms * (p.objective.MOVE_SPEED or 0)
  -- Correct: cap at the max single-source contribution (12 * 50 = 6.0).
  h.assert_truthy(score <= 6.0 + 1e-6,
    ('objective score for MS must reflect max-wins, got %.3f (expect ≤6.0)'):format(score))
end)

h.test('solver does not double-count MS when the highest tier is met', function()
  -- Build a pool where one piece already grants the highest MS tier
  -- and a second piece grants a lower tier in another slot. The solver
  -- should NOT see the second piece as adding value (under max-wins semantics).
  local defs = {
    { name='HeadMax',    slots={'head'}, stats={ MOVE_SPEED = 0.12 } },
    { name='FeetLower',  slots={'feet'}, stats={ MOVE_SPEED = 0.08 } },
    { name='FeetHaste',  slots={'feet'}, stats={ HASTE = 0.04 } },   -- alternative feet
    { name='FillerBody', slots={'body'}, stats={ DEF = 50 } },
  }
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    scan[#scan+1] = fs.owned(d.name)
    db_defs[d.name] = fs.entry(d.slots, d.stats)
  end
  local ctx = fs.ctx{ items_db=fs.mock_db(db_defs), scan=scan, job='WAR' }

  -- Profile values both MS and HASTE. With correct max-wins MS semantics,
  -- equipping FeetLower (8% MS) adds 0 marginal MS (head already 12% > 8%),
  -- so FeetHaste (HASTE 0.04) should win the feet slot.
  local p = {
    set_type    = 'idle',
    constraints = {},
    objective   = { MOVE_SPEED = 50.0, HASTE = 3.0 },
  }
  local r = solver.build_set(ctx, p)
  h.assert_eq(r.assignment.feet and r.assignment.feet.name, 'FeetHaste',
    'solver should pick HASTE feet over redundant lower-tier MS feet (max-wins semantics)')
end)
