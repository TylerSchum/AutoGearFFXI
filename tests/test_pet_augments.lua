-- test_pet_augments.lua
--
-- EXPECTED TO FAIL until MED-12 fix lands.
--
-- BST/SMN/PUP pet gear advertises augments in the form "Pet: <stat>+N", e.g.
--   "Pet: Attack+20"
--   "Pet: Magic Attack Bonus+15"
--   "Pet: Haste+5%"
-- stat_overlay.parse_aug currently strips these (the "Pet: " prefix has no
-- handler) and returns an empty delta. That makes pet-gear scoring zero so
-- the solver never picks Convoker / Beckoner / Glyphic / Pup pieces.
--
-- The fix should at minimum emit SOME non-empty stat under a pet-prefixed
-- key (PET_ATK / PET_MAB / PET_HASTE etc., or whatever the schema settles
-- on). These tests accept any non-empty result keyed to "PET_<X>"-style
-- names; we document the schema gap if PET_ stats aren't formally added
-- to data/stats.lua yet.

local h       = require('tests/harness')
local overlay = require('addon/AutoGear/lib/stat_overlay')

h.group('pet-augment-parser')

-- Sanity: the parser must not return nil for these strings; it must produce
-- a table (possibly empty in the buggy state — but tests assert non-empty).
local function parse(s)
  local r = overlay.parse_aug(s)
  h.assert_eq(type(r), 'table', 'parse_aug must return a table')
  return r
end

local function not_empty(t)
  for _ in pairs(t) do return true end
  return false
end

h.test('parses "Pet: Attack+20" into a PET_ATK-like delta', function()
  local r = parse('Pet: Attack+20')
  h.assert_truthy(not_empty(r),
    '"Pet: Attack+20" must yield SOME non-empty delta (currently dropped)')
  -- Preferred canonical key: PET_ATK with the numeric value. If the schema
  -- has not added PET_ATK yet, fall back to accepting ANY pet-prefixed key.
  local pet_atk = r.PET_ATK or r.PET_ATTACK
  if pet_atk then
    h.assert_eq(pet_atk, 20, 'Pet: Attack+20 should map value=20 to PET_ATK')
  else
    -- Schema gap: accept any PET_-prefixed key with a numeric value.
    local found = false
    for k, v in pairs(r) do
      if type(k) == 'string' and k:sub(1, 4) == 'PET_' and type(v) == 'number' then
        found = true; break
      end
    end
    h.assert_truthy(found,
      'expected a PET_-prefixed key (PET_ATK preferred); schema gap may need PET_ stats added to data/stats.lua')
  end
end)

h.test('parses "Pet: Magic Attack Bonus+15" into a PET_MAB-like delta', function()
  local r = parse('Pet: Magic Attack Bonus+15')
  h.assert_truthy(not_empty(r),
    '"Pet: Magic Attack Bonus+15" must yield SOME non-empty delta')
  local pet_mab = r.PET_MAB or r.PET_MATT or r.PET_MAGIC_ATTACK
  if pet_mab then
    h.assert_eq(pet_mab, 15, 'Pet: Magic Attack Bonus+15 should map value=15')
  else
    local found = false
    for k, v in pairs(r) do
      if type(k) == 'string' and k:sub(1, 4) == 'PET_' and type(v) == 'number' then
        found = true; break
      end
    end
    h.assert_truthy(found,
      'expected a PET_-prefixed key (PET_MAB preferred); schema gap may need PET_ stats added')
  end
end)

h.test('parses "Pet: Haste+5%" as a percent stat under PET_HASTE-like key', function()
  local r = parse('Pet: Haste+5%')
  h.assert_truthy(not_empty(r),
    '"Pet: Haste+5%" must yield SOME non-empty delta')
  local pet_haste = r.PET_HASTE
  if pet_haste then
    h.assert_near(pet_haste, 0.05, 1e-6,
      'Pet: Haste+5% should map to PET_HASTE as a float fraction (5% → 0.05)')
  else
    -- Accept any pet-prefixed key, but its value SHOULD reflect the percent
    -- nature of HASTE (≤ 1.0). Linear scaling (=5) is a sign the percent
    -- handling didn't propagate to pet stats; warn-but-pass on schema gap.
    local found = false
    for k, v in pairs(r) do
      if type(k) == 'string' and k:sub(1, 4) == 'PET_' and type(v) == 'number' then
        found = true; break
      end
    end
    h.assert_truthy(found,
      'expected a PET_-prefixed key for Pet: Haste; schema gap may need PET_HASTE added')
  end
end)
