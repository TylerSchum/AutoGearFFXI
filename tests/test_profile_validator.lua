-- test_profile_validator.lua
--
-- EXPECTED TO FAIL until MED-10 fix lands.
--
-- profiles.validate() is too permissive: it accepts scalar constraint values
-- (HASTE=0.2 instead of HASTE={min=0.2}), unsatisfiable bounds (min > max),
-- and unknown set_type strings. The validator should reject these at load
-- time so authors of user profiles get an immediate failure instead of
-- silent constraint corruption inside the solver.

local h        = require('tests/harness')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('profile-validator-shape-checks')

h.test('validate exists as a function', function()
  h.assert_eq(type(profiles.validate), 'function',
    'profiles.validate must be available for shape-checking profiles')
end)

-- ── Scalar constraint (should be {min=..., max=...}, not raw number) ───────
h.test('rejects scalar constraint value (HASTE=0.2 instead of {min=0.2})', function()
  local ok, err = profiles.validate({
    set_type    = 'engaged',
    objective   = { HASTE = 1 },
    constraints = { HASTE = 0.2 },  -- BUG: scalar, not {min/max} table
  })
  h.assert_falsy(ok,
    'scalar constraint values must be rejected (need {min=,max=} table form)')
  h.assert_truthy(err, 'expect an error message for the scalar constraint')
end)

-- ── Unsatisfiable bounds: min > max ────────────────────────────────────────
h.test('rejects unsatisfiable bound (min > max)', function()
  local ok, err = profiles.validate({
    set_type    = 'engaged',
    objective   = { HASTE = 1 },
    constraints = { HASTE = { min = 0.5, max = 0.2 } },
  })
  h.assert_falsy(ok, 'min > max must be rejected as unsatisfiable')
  h.assert_truthy(err, 'expect an error message describing the min>max conflict')
end)

-- ── Bogus set_type ─────────────────────────────────────────────────────────
h.test('rejects unknown set_type string', function()
  local ok, err = profiles.validate({
    set_type    = 'nonsense',
    objective   = { HASTE = 1 },
    constraints = {},
  })
  h.assert_falsy(ok, 'unknown set_type must be rejected')
  h.assert_truthy(err, 'expect an error message naming the bogus set_type')
end)

-- ── Valid profile passes ───────────────────────────────────────────────────
h.test('accepts a well-formed profile', function()
  local ok = profiles.validate({
    set_type    = 'engaged',
    objective   = { HASTE = 1.0, DA = 1.0 },
    constraints = { HASTE = { max = 0.25 }, ACC = { min = 250 } },
  })
  h.assert_truthy(ok, 'well-formed profile must validate')
end)
