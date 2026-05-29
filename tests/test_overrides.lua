-- test_overrides.lua — contract + behavioral tests for lib/overrides.
--
-- overrides.apply(profile, overrides) must return a NEW (deep-copied) profile
-- with user overrides merged in, never mutating the input. The overrides
-- schema (lives at settings.overrides):
--   { exclude = {names...}, lock = {slot=name}, min = {STAT=val}, prefer = {STAT=w} }

local h         = require('tests/harness')
local overrides = require('addon/AutoGear/lib/overrides')
local solver    = require('addon/AutoGear/lib/solver')
local fs        = require('tests/fixtures_synthetic')

h.group('overrides.apply — contract')

local function base_profile()
  return {
    set_type    = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective   = { HASTE = 3.0, DA = 1.0 },
    locks       = {},
    excludes    = { 'existing item' },
  }
end

h.test('exclude merges into excludes, dedupes + lowercases, leaves original untouched', function()
  local p = base_profile()
  local orig_excludes = p.excludes
  local r = overrides.apply(p, { exclude = { 'Okuthroth', 'existing item', 'NEW THING' } })

  -- result has the union, lowercased + deduped
  local set = {}
  for _, n in ipairs(r.excludes) do set[n] = true end
  h.assert_truthy(set['okuthroth'], 'okuthroth present (lowercased)')
  h.assert_truthy(set['existing item'], 'existing item retained')
  h.assert_truthy(set['new thing'], 'new thing present (lowercased)')
  h.assert_eq(#r.excludes, 3, 'no duplicate of existing item')

  -- original profile untouched
  h.assert_eq(#orig_excludes, 1, 'original excludes list mutated!')
  h.assert_eq(orig_excludes[1], 'existing item', 'original exclude value changed')
end)

h.test('lock sets profile.locks[slot] in the form the solver expects (record with .name)', function()
  local p = base_profile()
  local r = overrides.apply(p, { lock = { ring1 = 'stikini ring +1' } })
  h.assert_truthy(r.locks.ring1, 'ring1 lock set')
  h.assert_truthy(type(r.locks.ring1) == 'table', 'lock must be an OwnedItem-shaped record (table), not a bare string')
  h.assert_eq(r.locks.ring1.name, 'stikini ring +1', 'lock record carries .name (solver reads locked.name)')
  -- original untouched
  h.assert_falsy(p.locks.ring1, 'original profile.locks mutated!')
end)

h.test('lock resolves to the owned scan record (carries augments) when scan is provided', function()
  local p = base_profile()
  local owned = fs.owned('Moonlight Ring', { 'Path A' })  -- augmented copy
  local r = overrides.apply(p, { lock = { ring1 = 'Moonlight Ring' } }, { owned })
  h.assert_truthy(type(r.locks.ring1) == 'table', 'lock is a record')
  h.assert_eq(r.locks.ring1.name, 'Moonlight Ring', 'resolved record name')
  h.assert_truthy(r.locks.ring1.augments and #r.locks.ring1.augments == 1,
    'resolved lock must carry augments from the owned record (emitter needs them)')
  h.assert_eq(r.locks.ring1.augments[1], 'Path A', 'augment value carried through')
  h.assert_truthy(r.locks.ring1.id, 'resolved lock carries owned id')
end)

h.test('lock name match against scan is case-insensitive', function()
  local p = base_profile()
  local owned = fs.owned('Stikini Ring +1')
  local r = overrides.apply(p, { lock = { ring1 = 'stikini ring +1' } }, { owned })
  h.assert_eq(r.locks.ring1.name, 'Stikini Ring +1', 'matched owned record despite case difference')
  h.assert_eq(r.locks.ring1.id, owned.id, 'same owned record returned')
end)

h.test('lock falls back to {name=...} when item is not in scan (or no scan given)', function()
  local p = base_profile()
  -- scan present but item absent
  local r1 = overrides.apply(p, { lock = { ring1 = 'Unowned Ring' } }, { fs.owned('Something Else') })
  h.assert_eq(r1.locks.ring1.name, 'Unowned Ring', 'name-only fallback when not owned')
  h.assert_falsy(r1.locks.ring1.id, 'no id when unresolved')
  -- no scan at all → name-only record (backward compatible)
  local r2 = overrides.apply(p, { lock = { ring1 = 'Whatever' } })
  h.assert_eq(r2.locks.ring1.name, 'Whatever', 'name-only fallback when no scan')
end)

h.test('min creates constraints[STAT].min without clobbering existing max', function()
  local p = base_profile()  -- HASTE has max=0.25
  local r = overrides.apply(p, { min = { ACC = 250, HASTE = 0.10 } })
  -- new constraint created
  h.assert_truthy(r.constraints.ACC, 'ACC constraint created')
  h.assert_eq(r.constraints.ACC.min, 250, 'ACC.min set')
  -- existing max preserved alongside new min
  h.assert_eq(r.constraints.HASTE.max, 0.25, 'HASTE.max preserved')
  h.assert_eq(r.constraints.HASTE.min, 0.10, 'HASTE.min set')
  -- original untouched
  h.assert_falsy(p.constraints.ACC, 'original constraints mutated (ACC leaked)')
  h.assert_falsy(p.constraints.HASTE.min, 'original HASTE.min leaked')
end)

h.test('prefer ADDS to objective[STAT] (sum), creates it if absent', function()
  local p = base_profile()  -- HASTE=3.0
  local r = overrides.apply(p, { prefer = { HASTE = 0.5, STP = 0.5 } })
  h.assert_eq(r.objective.HASTE, 3.5, 'prefer added to existing weight (3.0 + 0.5)')
  h.assert_eq(r.objective.STP, 0.5, 'prefer created absent stat at weight')
  -- original untouched
  h.assert_eq(p.objective.HASTE, 3.0, 'original objective.HASTE mutated')
  h.assert_falsy(p.objective.STP, 'original objective.STP leaked')
end)

h.test('apply does NOT mutate input profile (deep-copy: mutate result, original unchanged)', function()
  local p = base_profile()
  local r = overrides.apply(p, { prefer = { HASTE = 1.0 } })
  -- mutate the result aggressively
  r.objective.HASTE = -999
  r.constraints.HASTE.max = -999
  r.excludes[#r.excludes + 1] = 'poison'
  r.locks.head = { name = 'poison' }
  -- original is intact
  h.assert_eq(p.objective.HASTE, 3.0, 'original objective leaked from result mutation')
  h.assert_eq(p.constraints.HASTE.max, 0.25, 'original constraints leaked')
  h.assert_eq(#p.excludes, 1, 'original excludes leaked')
  h.assert_falsy(p.locks.head, 'original locks leaked')
end)

h.test('apply(profile, nil) returns an unchanged deep copy', function()
  local p = base_profile()
  local r = overrides.apply(p, nil)
  h.assert_truthy(r ~= p, 'must return a NEW table (deep copy)')
  h.assert_eq(r.objective.HASTE, 3.0, 'copy preserves objective')
  h.assert_eq(#r.excludes, 1, 'copy preserves excludes')
  -- deep copy: mutating result does not touch original
  r.objective.HASTE = 0
  h.assert_eq(p.objective.HASTE, 3.0, 'nil-overrides copy shares table with original')
end)

h.test('apply(profile, {}) returns an unchanged deep copy', function()
  local p = base_profile()
  local r = overrides.apply(p, {})
  h.assert_truthy(r ~= p, 'must return a NEW table')
  h.assert_eq(r.objective.HASTE, 3.0)
  h.assert_eq(r.objective.DA, 1.0)
  h.assert_eq(#r.excludes, 1)
end)

-- ── Behavioral tests via the real solver ────────────────────────────────────

h.group('overrides.apply — solver behavior')

h.test('excluded item that would otherwise win a slot is NOT selected after apply', function()
  local winner = fs.owned('Winner Head')
  local runner = fs.owned('Runner Head')
  local db = fs.mock_db{
    ['Winner Head'] = fs.entry({'head'}, { HASTE = 0.10 }),
    ['Runner Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
  }
  local ctx = fs.ctx{ job = 'WAR', items_db = db, scan = { winner, runner } }
  local profile = {
    set_type = 'engaged', constraints = {}, objective = { HASTE = 3.0 },
    locks = {}, excludes = {},
  }
  -- Sanity: without override Winner wins.
  local r0 = solver.build_set(ctx, profile)
  h.assert_eq(r0.assignment.head.name, 'Winner Head', 'fixture: winner should win baseline')

  local p2 = overrides.apply(profile, { exclude = { 'winner head' } })
  local r1 = solver.build_set(ctx, p2)
  h.assert_eq(r1.assignment.head.name, 'Runner Head', 'excluded winner must not be selected')
end)

h.test('lock forces the locked item into its slot', function()
  local lowval = fs.owned('Low Head')
  local better = fs.owned('Better Head')
  local db = fs.mock_db{
    ['Low Head']    = fs.entry({'head'}, { HASTE = 0.01 }),
    ['Better Head'] = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job = 'WAR', items_db = db, scan = { lowval, better } }
  local profile = {
    set_type = 'engaged', constraints = {}, objective = { HASTE = 3.0 },
    locks = {}, excludes = {},
  }
  local p2 = overrides.apply(profile, { lock = { head = 'Low Head' } })
  local r = solver.build_set(ctx, p2)
  h.assert_eq(r.assignment.head.name, 'Low Head', 'locked item must occupy slot despite worse score')
end)

h.test('prefer weight shifts which item wins a slot (differential)', function()
  -- Two body pieces: one HASTE-heavy, one STP-heavy. Baseline objective only
  -- weights HASTE so the HASTE piece wins. Adding a strong STP prefer flips it.
  local hpiece = fs.owned('Haste Body')
  local spiece = fs.owned('STP Body')
  local db = fs.mock_db{
    ['Haste Body'] = fs.entry({'body'}, { HASTE = 0.06 }),
    ['STP Body']   = fs.entry({'body'}, { STP   = 10  }),
  }
  local ctx = fs.ctx{ job = 'WAR', items_db = db, scan = { hpiece, spiece } }
  local profile = {
    set_type = 'engaged', constraints = {}, objective = { HASTE = 3.0 },
    locks = {}, excludes = {},
  }
  local r0 = solver.build_set(ctx, profile)
  h.assert_eq(r0.assignment.body.name, 'Haste Body', 'baseline: haste piece wins')

  local p2 = overrides.apply(profile, { prefer = { STP = 1.0 } })
  local r1 = solver.build_set(ctx, p2)
  h.assert_eq(r1.assignment.body.name, 'STP Body', 'prefer STP must flip the winner')
end)

-- ── Build integration: overrides flow through build.build ───────────────────

h.group('overrides — build integration')

h.test('build.build runs with state.settings.overrides present (exclude takes effect)', function()
  -- Stub windower + deps headlessly (mirrors test_build_orchestration).
  _G.windower = _G.windower or {}
  _G.windower.ffxi = _G.windower.ffxi or {}
  _G.windower.ffxi.get_player = function()
    return { name='Tester', main_job='WAR', main_job_level=99, sub_job='NIN', sub_job_level=49 }
  end
  _G.windower.send_command = function(_) end
  _G.windower.add_to_chat  = function(_, _) end
  _G._addon = _G._addon or { version = 'test' }

  -- Scan with a single excluded head item. We capture emitted assignments to
  -- assert the excluded item never appears.
  local excluded = fs.owned('Excluded Head')
  package.loaded['lib/scanner'] = {
    scan = function() return { items = { excluded }, hash = 'feedface' }, nil end,
  }
  local emitted = {}
  package.loaded['lib/emitter'] = {
    write = function(spec, out_path)
      emitted = spec
      return out_path or '/tmp/test_out.lua'
    end,
    default_path = function(c, j) return ('/tmp/AG_%s_%s.lua'):format(c or 'X', j or 'X') end,
  }
  -- Force items_db to recognize the excluded item as a head piece.
  package.loaded['data/items_merged'] = fs.mock_db{
    ['Excluded Head'] = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  package.loaded['addon/AutoGear/lib/build'] = nil
  package.loaded['lib/build'] = nil
  local build = require('addon/AutoGear/lib/build')

  local state = { settings = { overrides = { exclude = { 'excluded head' } } } }
  local ok, info = build.build(state, { job = 'WAR', out_path = '/tmp/test_out.lua', reload = false })
  h.assert_truthy(ok ~= nil, 'build returned nil')
  h.assert_truthy(ok, 'build failed: '..tostring(info))

  -- Excluded item must not appear in any emitted assignment.
  for _, s in ipairs(emitted.sets or {}) do
    for _, owned in pairs(s.assignment or {}) do
      h.assert_truthy(owned.name ~= 'Excluded Head',
        'excluded item leaked into emitted set '..tostring(s.path))
    end
  end

  -- Clean up overridden package.loaded entries so other tests are unaffected.
  package.loaded['data/items_merged'] = nil
  package.loaded['lib/scanner'] = nil
  package.loaded['lib/emitter'] = nil
  package.loaded['addon/AutoGear/lib/build'] = nil
  package.loaded['lib/build'] = nil
end)
