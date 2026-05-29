-- test_tiebreak_no_gaming.lua
--
-- EXPECTED TO FAIL until LOW-4 fix lands.
--
-- The solver's pick_top adds tiebreak score as `primary + tiebreak` with no
-- cap or normalization. A "cursed" item with a huge raw STR value (200, 2000)
-- can flip a primary tie by tiebreak alone, even when the bulk STR is
-- objectively useless for the profile (e.g. an idle/dt set valuing STR=0.01
-- as tiebreak shouldn't be swung by a 2000-STR item that's otherwise garbage).
--
-- Accepted fix: a soft cap or per-item normalization on the tiebreak
-- contribution so a single item can't dominate the tie by orders of magnitude.
--
-- Test: two items with identical HASTE (the primary). A has STR=10; B has
-- STR=2000. Profile objective={HASTE=1}, tiebreak={STR=1}. Expect the
-- ordering to be sane — B should not win by a huge margin.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('tiebreak-no-gaming')

h.test('cursed-large-stat does not flip a primary tie by tiebreak alone', function()
  -- Two head items, identical HASTE primary score, divergent STR.
  local defs = {
    { name='HeadA', slots={'head'}, stats={ HASTE = 0.05, STR = 10 } },
    { name='HeadB', slots={'head'}, stats={ HASTE = 0.05, STR = 2000 } },  -- "cursed"
    { name='Body',  slots={'body'}, stats={ HASTE = 0.04 } },
  }
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    scan[#scan+1] = fs.owned(d.name)
    db_defs[d.name] = fs.entry(d.slots, d.stats)
  end
  local ctx = fs.ctx{ items_db=fs.mock_db(db_defs), scan=scan, job='WAR' }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 1.0 },
    tiebreak    = { STR   = 1.0 },
  }

  local r = solver.build_set(ctx, profile)
  h.assert_truthy(r.assignment.head, 'precondition: head equipped')

  -- Acceptable outcomes (any of these counts as sane):
  --   * HeadA wins (smaller STR, but tiebreak shouldn't flip on extreme value)
  --   * HeadB wins but the tiebreak contribution is CAPPED so the effective
  --     differential between A and B is small (e.g. ≤ a few units)
  -- Currently HeadB wins by a margin of ~1990 in tiebreak, which is the bug.
  local head = r.assignment.head
  if head.name == 'HeadA' then
    -- A wins → tiebreak is capped/normalized so cursed B did not dominate. Done.
    return
  end

  -- B won. Confirm tiebreak gaming via differential score: the effective
  -- tiebreak gap shouldn't be allowed to exceed a reasonable cap (here ≤ 10
  -- — generous: any sane normalization keeps it well under 50).
  --
  -- We reconstruct the per-item scores the way pick_top does. The bug is
  -- that the bare value 2000 gets added; the fix would cap/normalize it.
  local function score_item(stats_tbl, weights)
    local s = 0
    for k, w in pairs(weights) do
      if stats_tbl[k] then s = s + stats_tbl[k] * w end
    end
    return s
  end
  local sa = score_item(defs[1].stats, profile.tiebreak)   -- A: STR*1=10
  local sb = score_item(defs[2].stats, profile.tiebreak)   -- B: STR*1=2000
  local gap = sb - sa
  h.assert_truthy(gap <= 10,
    ('tiebreak gap between cursed B and reasonable A should be capped (got gap=%s)'):format(gap))
end)
