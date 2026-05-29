-- test_cure_potency_separation.lua
-- EXPECTED TO FAIL until CRIT-9 fix lands.
--
-- FFXI Cure Potency math (BG-Wiki Cure):
--   final = base * (1 + CURE_POT) * (1 + CURE_POT_II)
--   CURE_POT    caps at +50%
--   CURE_POT_II caps at +30%
--
-- The two caps are INDEPENDENT, not additive. Gear that grants only
-- CURE_POT_II ("Cure Potency II +X%") should be capped on its own axis,
-- not lumped into CURE_POT's 50% cap.
--
-- Profile-level bug: midcast.cure declares only `CURE_POT = { max=0.50 }`,
-- so the solver treats CURE_POT_II as unconstrained (or worse, merges it
-- onto CURE_POT and over-caps). Tests below assert:
--   1. Profile schema declares BOTH caps separately.
--   2. Solver respects the two independent caps when picking items.

local h        = require('tests/harness')
local solver   = require('addon/AutoGear/lib/solver')
local profiles = require('addon/AutoGear/lib/profiles')
local f        = require('tests/fixtures_synthetic')

h.group('crit-9-cure-potency-separation')

-- ── Schema-level: midcast.cure should declare CURE_POT_II separately ────────
h.test('midcast.cure declares separate CURE_POT_II constraint with max 0.30', function()
  local p = profiles.get('midcast.cure')
  h.assert_truthy(p, 'midcast.cure must exist')
  h.assert_truthy(p.constraints and p.constraints.CURE_POT_II,
    'midcast.cure.constraints must include CURE_POT_II separately')
  h.assert_near(p.constraints.CURE_POT_II.max, 0.30, 1e-6,
    'CURE_POT_II cap should be 0.30 (30%)')
end)

h.test('midcast.cure keeps CURE_POT cap at 0.50 (unchanged by fix)', function()
  local p = profiles.get('midcast.cure')
  h.assert_truthy(p.constraints and p.constraints.CURE_POT,
    'midcast.cure must still constrain CURE_POT at 0.50')
  h.assert_near(p.constraints.CURE_POT.max, 0.50, 1e-6)
end)

-- ── Behavioral: solver must accept BOTH a CURE_POT=0.50 and a CURE_POT_II=0.30
-- piece in the same set — they live on independent axes so neither violates
-- the other's cap.
h.test('solver permits CURE_POT=0.50 + CURE_POT_II=0.30 together', function()
  local pot_head  = f.owned('PotencyHat')      -- 50% CURE_POT
  local pot2_neck = f.owned('PotencyIINeck')   -- 30% CURE_POT_II
  local db = f.mock_db({
    ['PotencyHat']    = f.entry({'head'}, { CURE_POT    = 0.50 }),
    ['PotencyIINeck'] = f.entry({'neck'}, { CURE_POT_II = 0.30 }),
  })
  local ctx = f.ctx({
    items_db = db,
    scan     = { pot_head, pot2_neck },
    job      = 'WHM',
  })
  local profile = {
    set_type    = 'midcast',
    constraints = {
      CURE_POT    = { max = 0.50 },
      CURE_POT_II = { max = 0.30 },
    },
    objective = { CURE_POT = 1.0, CURE_POT_II = 1.0 },
  }
  local r = solver.build_set(ctx, profile)
  -- Both pieces should equip — they touch different stat axes.
  h.assert_truthy(r.assignment.head, 'PotencyHat should equip in head')
  h.assert_eq(r.assignment.head.name, 'PotencyHat')
  h.assert_truthy(r.assignment.neck, 'PotencyIINeck should equip in neck')
  h.assert_eq(r.assignment.neck.name, 'PotencyIINeck')
  -- No residual violations.
  local pot_violation, pot2_violation
  for _, v in ipairs(r.relaxations or {}) do
    if v.stat == 'CURE_POT'    then pot_violation  = v end
    if v.stat == 'CURE_POT_II' then pot2_violation = v end
  end
  h.assert_falsy(pot_violation,
    'CURE_POT=0.50 should NOT violate max=0.50 (boundary inclusive)')
  h.assert_falsy(pot2_violation,
    'CURE_POT_II=0.30 should NOT violate max=0.30 on its independent axis')
end)
