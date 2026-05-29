-- test_unique_dedup_by_name.lua
-- EXPECTED TO FAIL until MED-6 fix lands.
--
-- The solver's pair selection only treats two items as duplicates when their
-- IDs match (`cand.id == first.id`). In real scans, the same physical item
-- can appear with two DIFFERENT IDs:
--   * augmented vs non-augmented variants (different IDs for HQ vs NQ)
--   * same-name items mis-cataloged across bags
--   * augment-stamped duplicates from extdata vs base
--
-- When that happens the solver will happily equip "Sherida Earring" into
-- BOTH ear1 and ear2, even though the player owns only one physical copy.
-- The fix is to also de-dupe by NAME (or by the items_db unique flag keyed
-- on name) across the assignment.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('med-6-unique-dedup-by-name')

h.test('paired earring: same NAME at two different IDs is not equipped twice', function()
  -- Two OwnedItem records with identical NAME but different auto-incremented
  -- IDs (fs.owned bumps next_id). Both map to the same DB entry (unique=true).
  -- Without name-level dedup, the solver picks both into ear1 and ear2.
  local db = fs.mock_db{
    ['SheridaEarring'] = fs.entry({'ear1','ear2'},
      { STR = 5, DEX = 5, DA = 0.05, STP = 0.05 },
      { unique = true }),
    -- A worse alternative so the solver has SOMETHING to put in the other
    -- earring slot once dedup kicks in.
    ['JunkEarring'] = fs.entry({'ear1','ear2'},
      { DEX = 1, DA = 0.01 },
      { unique = true }),
  }
  local scan = {
    fs.owned('SheridaEarring'),   -- first physical copy
    fs.owned('SheridaEarring'),   -- "second" copy — same NAME, different id
    fs.owned('JunkEarring'),
  }
  local ctx = fs.ctx{ items_db = db, scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { DA = 1.0, STP = 1.0, STR = 0.1, DEX = 0.1 },
  }

  local r = solver.build_set(ctx, profile)
  local e1, e2 = r.assignment.ear1, r.assignment.ear2
  h.assert_truthy(e1, 'ear1 should be filled')
  h.assert_truthy(e2, 'ear2 should be filled')
  h.assert_truthy(e1.name ~= e2.name,
    'unique-by-name violated: both earrings are "'..e1.name..'"')
end)

h.test('paired ring: same NAME at two different IDs is not equipped twice', function()
  local db = fs.mock_db{
    ['NiqmadduRing'] = fs.entry({'ring1','ring2'},
      { STR = 10, VIT = 10, DA = 0.03, QA = 0.03 },
      { unique = true }),
    ['JunkRing'] = fs.entry({'ring1','ring2'},
      { STR = 1, DA = 0.01 },
      { unique = true }),
  }
  local scan = {
    fs.owned('NiqmadduRing'),
    fs.owned('NiqmadduRing'),   -- duplicate name, different id
    fs.owned('JunkRing'),
  }
  local ctx = fs.ctx{ items_db = db, scan = scan }

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { DA = 1.0, QA = 1.0, STR = 0.1 },
  }

  local r = solver.build_set(ctx, profile)
  local r1, r2 = r.assignment.ring1, r.assignment.ring2
  h.assert_truthy(r1, 'ring1 should be filled')
  h.assert_truthy(r2, 'ring2 should be filled')
  h.assert_truthy(r1.name ~= r2.name,
    'unique-by-name violated: both rings are "'..r1.name..'"')
end)
