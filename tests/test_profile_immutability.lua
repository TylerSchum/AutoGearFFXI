-- test_profile_immutability.lua
-- EXPECTED TO FAIL until MED-4 fix lands.
--
-- profiles.get(name) returns the registry's table object directly. Any caller
-- that mutates the returned table (e.g. dw.resolve rewriting constraints, a
-- test cloning fields, a future plugin tweaking objective weights) corrupts
-- the registry for ALL subsequent calls in the same process. This silently
-- breaks reproducibility — two `profiles.get(name)` calls in the same run
-- can return different objective/constraint values.
--
-- After the fix, profiles.get must return a fresh deep copy each call (or
-- at minimum a defensively-cloned table with cloned nested constraint/
-- objective/tiebreak sub-tables).

local h        = require('tests/harness')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('med-4-profile-immutability')

h.test('mutating objective on a get() does not poison subsequent gets', function()
  local p1 = profiles.get('tp.attack_capped')
  h.assert_truthy(p1, 'fixture: tp.attack_capped must exist')
  h.assert_truthy(p1.objective, 'precondition: profile must have objective')
  -- Record original value so we can assert restoration.
  local original_str = p1.objective.STR
  p1.objective.STR = 999

  local p2 = profiles.get('tp.attack_capped')
  h.assert_truthy(p2.objective.STR ~= 999,
    'second get() returned poisoned objective.STR=999 (registry leaked)')
  -- And the original value (nil OR whatever was set) must be intact.
  h.assert_eq(p2.objective.STR, original_str,
    'second get() objective.STR should match original value')
end)

h.test('mutating constraints on a get() does not poison subsequent gets', function()
  local p1 = profiles.get('tp.attack_capped')
  h.assert_truthy(p1.constraints, 'precondition: profile must have constraints')
  h.assert_truthy(p1.constraints.HASTE, 'precondition: HASTE constraint present')
  local original_max = p1.constraints.HASTE.max

  p1.constraints.HASTE.min = -1
  p1.constraints.HASTE.max = -999

  local p2 = profiles.get('tp.attack_capped')
  h.assert_truthy(p2.constraints.HASTE.min ~= -1,
    'second get() leaked constraints.HASTE.min mutation')
  h.assert_eq(p2.constraints.HASTE.max, original_max,
    'second get() constraints.HASTE.max not restored to original')
end)

h.test('mutating tiebreak on a get() does not poison subsequent gets', function()
  -- tp.dw_no_march has a tiebreak table.
  local p1 = profiles.get('tp.dw_no_march')
  h.assert_truthy(p1, 'fixture: tp.dw_no_march must exist')
  h.assert_truthy(p1.tiebreak, 'precondition: tiebreak table present')
  local original_acc = p1.tiebreak.ACC

  p1.tiebreak.ACC = 999
  p1.tiebreak.NEW_KEY = 'leak'

  local p2 = profiles.get('tp.dw_no_march')
  h.assert_eq(p2.tiebreak.ACC, original_acc,
    'second get() tiebreak.ACC leaked')
  h.assert_falsy(p2.tiebreak.NEW_KEY,
    'second get() tiebreak inherited NEW_KEY=leak from prior mutation')
end)
