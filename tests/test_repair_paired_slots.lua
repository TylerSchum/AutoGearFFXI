-- test_repair_paired_slots.lua
-- EXPECTED TO FAIL until MED-3 fix lands.
--
-- The repair pass iterates `for slot, current_item in pairs(assignment)` but
-- explicitly skips paired slots (`if not PAIRED_SLOTS[slot]`). When the
-- overshoot is caused by ring1+ring2 (or ear1+ear2), repair has no path to
-- swap a paired-slot item out — so HASTE-cap overshoots driven by rings
-- never get repaired.
--
-- This test gives the solver only ring items (no other slots contributing
-- HASTE) with a 0.20 HASTE cap. Greedy fills both ring slots with HASTE
-- pieces and overshoots. Repair MUST swap one ring out to bring totals
-- within 0.20.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('med-3-repair-paired-slots')

h.test('repair swaps a ring to respect HASTE max from ring1+ring2', function()
  local defs = {
    -- Two rings that do NOT dominate each other (A wins DA, B wins TA),
    -- so both survive the prune. Each carries HASTE = 0.12; combined =
    -- 0.24 > cap = 0.20. Greedy picks both into ring1+ring2.
    ['RingHasteDA'] = fs.entry({'ring1','ring2'}, { HASTE = 0.12, DA = 0.10, TA = 0.00 }, { unique = true }),
    ['RingHasteTA'] = fs.entry({'ring1','ring2'}, { HASTE = 0.12, DA = 0.00, TA = 0.10 }, { unique = true }),
    -- A clearly weaker alternative that still has positive objective so
    -- it's eligible. Swapping in here drops HASTE under the cap.
    ['RingClean']   = fs.entry({'ring1','ring2'}, { HASTE = 0.00, DA = 0.05, TA = 0.05 }, { unique = true }),
  }
  local scan = {
    fs.owned('RingHasteDA'),
    fs.owned('RingHasteTA'),
    fs.owned('RingClean'),
  }
  local ctx = fs.ctx{ items_db = fs.mock_db(defs), scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.20 } },
    objective   = { HASTE = 1.0, DA = 1.0, TA = 1.0 },
  }

  local r = solver.build_set(ctx, profile)
  local haste = fs.stat_total(ctx, r.assignment, 'HASTE')
  h.assert_truthy(haste <= 0.20 + 1e-6,
    'HASTE total '..tostring(haste)..' overshoots cap 0.20; repair did not swap a paired-slot ring')
end)

h.test('repair swaps an earring to respect HASTE max from ear1+ear2', function()
  local defs = {
    ['EarHasteDA']  = fs.entry({'ear1','ear2'}, { HASTE = 0.12, DA = 0.08, TA = 0.00 }, { unique = true }),
    ['EarHasteTA']  = fs.entry({'ear1','ear2'}, { HASTE = 0.12, DA = 0.00, TA = 0.08 }, { unique = true }),
    ['EarClean']    = fs.entry({'ear1','ear2'}, { HASTE = 0.00, DA = 0.04, TA = 0.04 }, { unique = true }),
  }
  local scan = {
    fs.owned('EarHasteDA'),
    fs.owned('EarHasteTA'),
    fs.owned('EarClean'),
  }
  local ctx = fs.ctx{ items_db = fs.mock_db(defs), scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.20 } },
    objective   = { HASTE = 1.0, DA = 1.0, TA = 1.0 },
  }

  local r = solver.build_set(ctx, profile)
  local haste = fs.stat_total(ctx, r.assignment, 'HASTE')
  h.assert_truthy(haste <= 0.20 + 1e-6,
    'HASTE total '..tostring(haste)..' overshoots cap 0.20; repair did not swap a paired-slot earring')
end)
