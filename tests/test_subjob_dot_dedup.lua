-- test_subjob_dot_dedup.lua — CRIT-2
--
-- EXPECTED TO FAIL until CRIT-2 fix lands.
--
-- subjob_merge.path_spell_name() only matches sets.midcast['Cure'] (bracketed
-- string form), not sets.midcast.Cure (dot form). A main-job spec that
-- declares 'sets.midcast.Cure' as a path therefore does NOT register the
-- spell name into the dedupe set, so when the sub-job spell list also
-- contains Cure (e.g. /WHM, /RDM, /PLD subs that publish Cure), the sub
-- spell injection wins and overwrites the main's Cure midcast set.

local h     = require('tests/harness')
local merge = require('addon/AutoGear/lib/subjob_merge')

h.group('subjob dot-form dedupe (CRIT-2)')

local function has_cure_entry(entries)
  for _, e in ipairs(entries) do
    -- Match either bracketed or dot form of the Cure midcast path.
    if e.path == "sets.midcast['Cure']"
       or e.path == 'sets.midcast.Cure'
       or e.path:match("sets%.midcast%['Cure'%]$")
       or e.path:match("sets%.midcast%.Cure$") then
      return e
    end
  end
  return nil
end

-- ── 1. main spec has midcast.Cure (dot form) — sub /WHM must NOT inject Cure
h.test('main midcast.Cure (dot form) blocks /WHM Cure injection', function()
  local fake_spec = {
    sets = {
      { path = 'sets.midcast.Cure', profile = 'midcast.cure' },
    },
  }
  local entries = merge.build_entries(fake_spec, 'WHM')
  local dup = has_cure_entry(entries)
  h.assert_falsy(dup,
    'sub-job Cure must be de-duped against main midcast.Cure (dot form), '
    ..'but got injected entry: '..(dup and dup.path or 'nil'))
end)

-- ── 2. path_spell_name extracts the spell name from the dot form
h.test('path_spell_name("sets.midcast.Cure") returns "Cure"', function()
  local name = merge.path_spell_name('sets.midcast.Cure')
  h.assert_eq(name, 'Cure',
    'path_spell_name should accept dot-syntax midcast paths')
end)

-- ── 3. control: bracketed form still works (regression guard)
h.test('path_spell_name("sets.midcast[\'Cure\']") returns "Cure"', function()
  local name = merge.path_spell_name("sets.midcast['Cure']")
  h.assert_eq(name, 'Cure')
end)

-- ── 4. mixed main spec (some dot, some bracketed) blocks both sub-side
h.test('main with both dot and bracketed midcast paths dedupes both', function()
  local fake_spec = {
    sets = {
      { path = 'sets.midcast.Cure',          profile = 'midcast.cure' },
      { path = "sets.midcast['Refresh']",    profile = 'midcast.enfeebling' },
    },
  }
  -- /RDM publishes Cure + Refresh (among others).
  local entries = merge.build_entries(fake_spec, 'RDM')
  for _, e in ipairs(entries) do
    h.assert_falsy(
      e.path == "sets.midcast['Cure']" or e.path == 'sets.midcast.Cure',
      'Cure must be deduped, but sub-injected: '..e.path)
    h.assert_falsy(
      e.path == "sets.midcast['Refresh']" or e.path == 'sets.midcast.Refresh',
      'Refresh must be deduped, but sub-injected: '..e.path)
  end
end)
