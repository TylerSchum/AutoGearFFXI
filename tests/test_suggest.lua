-- test_suggest.lua — Bank Upgrade Suggestions engine (lib/suggest), the
-- scanner bank-scan extension, and the shared build.prepared_entries helper.
--
-- Drives the REAL solver via fixtures_synthetic (like test_overrides /
-- test_solver_context) so suggestions reflect actual generated sets.

local h        = require('tests/harness')
local fs       = require('tests/fixtures_synthetic')
local suggest  = require('addon/AutoGear/lib/suggest')
local solver   = require('addon/AutoGear/lib/solver')

-- ── helpers ──────────────────────────────────────────────────────────────────

-- Build a single prepared-entry list ({ path, profile }) for one profile.
local function entries(path, profile)
  return { { path = path, profile = profile } }
end

-- A minimal engaged profile keyed on one stat.
local function profile_obj(stat, w)
  return {
    set_type = 'engaged', constraints = {}, objective = { [stat] = w or 1.0 },
    locks = {}, excludes = {},
  }
end

-- ── core engine ───────────────────────────────────────────────────────────────

h.group('suggest.find_upgrades — core')

h.test('bank item strictly better than equipped → suggested with slot/path/replaces/score', function()
  local equipped = fs.owned('Equipped Head', nil, 'wardrobe')
  local bankbest = fs.owned('Bank Head',     nil, 'storage')
  local db = fs.mock_db{
    ['Equipped Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
    ['Bank Head']     = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local prof = profile_obj('HASTE', 3.0)

  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', prof), { bankbest }, {})
  h.assert_eq(#sugg, 1, 'one suggestion expected')
  local s = sugg[1]
  h.assert_eq(s.name, 'Bank Head', 'suggestion carries item name')
  h.assert_eq(s.bag, 'storage', 'suggestion carries storage location')
  h.assert_eq(#s.improves, 1, 'improves one set')
  local imp = s.improves[1]
  h.assert_eq(imp.slot, 'head', 'correct slot')
  h.assert_eq(imp.set_path, 'sets.engaged', 'correct set path')
  h.assert_truthy(imp.replaces, 'replaces the displaced active item')
  h.assert_eq(imp.replaces.name, 'Equipped Head', 'replaces == previously equipped item')
  h.assert_truthy(imp.score_delta > 0, 'positive score_delta')
  h.assert_truthy(s.score_delta > 0, 'aggregate score_delta positive')
  -- stat delta over union: bank +0.10 vs equipped +0.04 = +0.06
  h.assert_near(imp.delta.HASTE, 0.06, 1e-9, 'stat delta HASTE = 0.06')
end)

h.test('bank item worse than equipped → NOT suggested', function()
  local equipped = fs.owned('Good Head', nil, 'wardrobe')
  local bankworse = fs.owned('Weak Head', nil, 'storage')
  local db = fs.mock_db{
    ['Good Head'] = fs.entry({'head'}, { HASTE = 0.10 }),
    ['Weak Head'] = fs.entry({'head'}, { HASTE = 0.02 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)), { bankworse }, {})
  h.assert_eq(#sugg, 0, 'worse bank item must not be suggested')
end)

h.test('bank item for an empty slot → suggested with replaces = nil', function()
  -- No active item in the head slot at all.
  local bankitem = fs.owned('Lone Head', nil, 'safe')
  local db = fs.mock_db{
    ['Lone Head'] = fs.entry({'head'}, { HASTE = 0.08 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={} }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)), { bankitem }, {})
  h.assert_eq(#sugg, 1, 'empty-slot fill suggested')
  local imp = sugg[1].improves[1]
  h.assert_eq(imp.slot, 'head')
  h.assert_falsy(imp.replaces, 'replaces is nil for an empty slot')
  h.assert_near(imp.delta.HASTE, 0.08, 1e-9, 'delta vs empty = full value')
end)

h.test('item unusable by current job/level (db level gate) → NOT suggested', function()
  -- Bank item is much better, but level=99 exceeds player level 50, so the
  -- solver legality filter excludes it → no improvement found.
  local equipped = fs.owned('Low Head', nil, 'wardrobe')
  local bankhi   = fs.owned('High Head', nil, 'storage')
  local db = fs.mock_db{
    ['Low Head']  = { slots={'head'}, stats={ HASTE = 0.04 } },
    ['High Head'] = { slots={'head'}, stats={ HASTE = 0.20 }, level = 99 },
  }
  local ctx = fs.ctx{ job='WAR', level=50, items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)), { bankhi }, {})
  h.assert_eq(#sugg, 0, 'over-level bank item excluded by solver legality')
end)

h.test('item unusable by current job (jobs_mask) → NOT suggested', function()
  local equipped = fs.owned('Generic Head', nil, 'wardrobe')
  local bluonly  = fs.owned('BLU Head', nil, 'storage')
  bluonly.jobs_mask = 2 ^ 16   -- BLU only
  local db = fs.mock_db{
    ['Generic Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
    ['BLU Head']     = fs.entry({'head'}, { HASTE = 0.20 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)), { bluonly }, {})
  h.assert_eq(#sugg, 0, 'wrong-job bank item excluded by solver legality')
end)

h.test('suppressed item filtered out even if strictly better', function()
  local equipped = fs.owned('Equipped Head', nil, 'wardrobe')
  local bankbest = fs.owned('Bank Head',     nil, 'storage')
  local db = fs.mock_db{
    ['Equipped Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
    ['Bank Head']     = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)),
    { bankbest }, { suppressed = { 'bank head' } })
  h.assert_eq(#sugg, 0, 'suppressed item must be dropped')
end)

h.test('dismissed item (session-only) filtered out like suppressed', function()
  local equipped = fs.owned('Equipped Head', nil, 'wardrobe')
  local bankbest = fs.owned('Bank Head',     nil, 'storage')
  local db = fs.mock_db{
    ['Equipped Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
    ['Bank Head']     = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)),
    { bankbest }, { dismissed = { 'bank head' } })
  h.assert_eq(#sugg, 0, 'dismissed item must be dropped')
end)

h.test('suppressed and dismissed are unioned (either hides the item)', function()
  -- Distinct slots so both bank items can independently be suggested; the
  -- filter (not slot competition) is what must drop them.
  local eqHead  = fs.owned('Eq Head',  nil, 'wardrobe')
  local eqHands = fs.owned('Eq Hands', nil, 'wardrobe')
  local bankA   = fs.owned('Bank A', nil, 'storage')  -- head upgrade
  local bankB   = fs.owned('Bank B', nil, 'safe')     -- hands upgrade
  local db = fs.mock_db{
    ['Eq Head']  = fs.entry({'head'},  { HASTE = 0.04 }),
    ['Eq Hands'] = fs.entry({'hands'}, { HASTE = 0.04 }),
    ['Bank A']   = fs.entry({'head'},  { HASTE = 0.10 }),
    ['Bank B']   = fs.entry({'hands'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ eqHead, eqHands } }
  local prof = profile_obj('HASTE', 3.0)
  -- Sanity: with no filtering both are suggested.
  local base = suggest.find_upgrades(ctx, entries('sets.engaged', prof), { bankA, bankB }, {})
  h.assert_eq(#base, 2, 'fixture: both bank items are upgrades in distinct slots')
  -- A suppressed (persisted), B dismissed (session) → both hidden.
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', prof),
    { bankA, bankB }, { suppressed = { 'bank a' }, dismissed = { ['bank b'] = true } })
  h.assert_eq(#sugg, 0, 'both suppressed and dismissed items dropped')
end)

h.test('item that improves multiple sets → single aggregated suggestion', function()
  local eq_head = fs.owned('Equipped Head', nil, 'wardrobe')
  local bankbest = fs.owned('Bank Head', nil, 'storage')
  local db = fs.mock_db{
    ['Equipped Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
    ['Bank Head']     = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ eq_head } }
  local prof = profile_obj('HASTE', 3.0)
  -- Two distinct set entries, both scored on HASTE → bank head improves both.
  local prepared = {
    { path = 'sets.engaged',     profile = prof },
    { path = 'sets.engaged.Acc', profile = prof },
  }
  local sugg = suggest.find_upgrades(ctx, prepared, { bankbest }, {})
  h.assert_eq(#sugg, 1, 'one aggregated suggestion across both sets')
  h.assert_eq(#sugg[1].improves, 2, 'lists both improved sets')
  local paths = {}
  for _, imp in ipairs(sugg[1].improves) do paths[imp.set_path] = true end
  h.assert_truthy(paths['sets.engaged'] and paths['sets.engaged.Acc'], 'both set paths present')
end)

h.test('no bank items → empty result', function()
  local equipped = fs.owned('Equipped Head', nil, 'wardrobe')
  local db = fs.mock_db{ ['Equipped Head'] = fs.entry({'head'}, { HASTE = 0.04 }) }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)), {}, {})
  h.assert_eq(#sugg, 0, 'empty bank yields no suggestions')
end)

h.test('none better → empty result', function()
  local equipped = fs.owned('Best Head', nil, 'wardrobe')
  local b1 = fs.owned('Mid Head', nil, 'storage')
  local b2 = fs.owned('Low Head', nil, 'safe')
  local db = fs.mock_db{
    ['Best Head'] = fs.entry({'head'}, { HASTE = 0.10 }),
    ['Mid Head']  = fs.entry({'head'}, { HASTE = 0.05 }),
    ['Low Head']  = fs.entry({'head'}, { HASTE = 0.02 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)), { b1, b2 }, {})
  h.assert_eq(#sugg, 0, 'no better bank item yields no suggestions')
end)

h.test('results sorted by score_delta descending, deterministic across calls', function()
  -- Two slots, two bank upgrades of different magnitude.
  local eq_head = fs.owned('Eq Head', nil, 'wardrobe')
  local eq_body = fs.owned('Eq Body', nil, 'wardrobe')
  local big = fs.owned('Big Body', nil, 'storage')   -- larger delta
  local small = fs.owned('Small Head', nil, 'safe')  -- smaller delta
  local db = fs.mock_db{
    ['Eq Head']    = fs.entry({'head'}, { HASTE = 0.04 }),
    ['Eq Body']    = fs.entry({'body'}, { HASTE = 0.04 }),
    ['Small Head'] = fs.entry({'head'}, { HASTE = 0.06 }),  -- +0.02
    ['Big Body']   = fs.entry({'body'}, { HASTE = 0.20 }),  -- +0.16
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ eq_head, eq_body } }
  local prof = profile_obj('HASTE', 3.0)
  local s1 = suggest.find_upgrades(ctx, entries('sets.engaged', prof), { small, big }, {})
  h.assert_eq(#s1, 2, 'two suggestions')
  h.assert_eq(s1[1].name, 'Big Body', 'highest score_delta first')
  h.assert_eq(s1[2].name, 'Small Head', 'lower score_delta second')
  -- determinism: identical ordered output on a second call
  local s2 = suggest.find_upgrades(ctx, entries('sets.engaged', prof), { small, big }, {})
  for i = 1, #s1 do
    h.assert_eq(s1[i].name, s2[i].name, 'deterministic order at index '..i)
    h.assert_near(s1[i].score_delta, s2[i].score_delta, 1e-12, 'deterministic score_delta')
  end
end)

h.test('opts.suppressed accepts a set (name=true) as well as a list', function()
  local equipped = fs.owned('Equipped Head', nil, 'wardrobe')
  local bankbest = fs.owned('Bank Head',     nil, 'storage')
  local db = fs.mock_db{
    ['Equipped Head'] = fs.entry({'head'}, { HASTE = 0.04 }),
    ['Bank Head']     = fs.entry({'head'}, { HASTE = 0.10 }),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={ equipped } }
  local sugg = suggest.find_upgrades(ctx, entries('sets.engaged', profile_obj('HASTE', 3.0)),
    { bankbest }, { suppressed = { ['bank head'] = true } })
  h.assert_eq(#sugg, 0, 'set-form suppressed map honored')
end)

-- ── scanner bank scan ─────────────────────────────────────────────────────────

h.group('scanner.scan_bank — bank storage scan')

h.test('scan_bank returns bank items tagged with bag; scan() ignores them', function()
  -- Stub windower headlessly. res.items entries supply name/slots/level/jobs.
  local prev_windower = _G.windower
  _G.windower = _G.windower or {}
  _G.windower.ffxi = _G.windower.ffxi or {}
  _G.windower.ffxi.get_items = function()
    return {
      inventory = { { id = 100, count = 1 } },
      storage   = { { id = 200, count = 1 } },
      safe      = { { id = 201, count = 1 } },
    }
  end

  -- Reload scanner fresh so it picks up the stubbed windower / res. Stub the
  -- Windower-only modules scanner requires (resources/extdata/files) so the
  -- module loads headlessly.
  local prev_res = package.loaded['resources']
  local prev_ext = package.loaded['extdata']
  local prev_files = package.loaded['files']
  package.loaded['resources'] = {
    items = setmetatable({}, { __index = function(_, id)
      return { en = 'item_'..tostring(id), slots = 0, level = 0, jobs = 0 }
    end }),
  }
  package.loaded['extdata'] = { decode = function() return {} end }
  package.loaded['files'] = {}

  package.loaded['lib/scanner'] = nil
  package.loaded['addon/AutoGear/lib/scanner'] = nil
  local scanner = require('addon/AutoGear/lib/scanner')

  local bank = scanner.scan_bank()
  h.assert_truthy(bank, 'scan_bank returned a result')
  local by_id = {}
  for _, it in ipairs(bank.items) do by_id[it.id] = it end
  h.assert_truthy(by_id[200], 'storage item present')
  h.assert_eq(by_id[200].bag, 'storage', 'storage item tagged with bag=storage')
  h.assert_truthy(by_id[201], 'safe item present')
  h.assert_eq(by_id[201].bag, 'safe', 'safe item tagged with bag=safe')
  h.assert_falsy(by_id[100], 'inventory item NOT in bank scan')

  -- The equippable-only scan() must still ignore bank bags.
  local s = scanner.scan()
  local seen = {}
  for _, it in ipairs(s.items) do seen[it.id] = it.bag end
  h.assert_eq(seen[100], 'inventory', 'inventory item in equippable scan')
  h.assert_falsy(seen[200], 'storage item NOT in equippable scan()')
  h.assert_falsy(seen[201], 'safe item NOT in equippable scan()')

  package.loaded['lib/scanner'] = nil
  package.loaded['addon/AutoGear/lib/scanner'] = nil
  package.loaded['resources'] = prev_res
  package.loaded['extdata'] = prev_ext
  package.loaded['files'] = prev_files
  _G.windower = prev_windower
end)

-- ── build.prepared_entries shared helper ──────────────────────────────────────

h.group('build.prepared_entries — shared prep (dw-resolved + override-applied)')

h.test('prepared_entries returns dw-resolved + override-applied profiles', function()
  local prev_windower = _G.windower
  _G.windower = _G.windower or {}
  _G.windower.ffxi = _G.windower.ffxi or {}
  _G.windower.ffxi.get_player = function()
    return { name='Tester', main_job='WAR', main_job_level=99, sub_job='NIN', sub_job_level=49 }
  end
  _G.windower.send_command = function(_) end
  _G.windower.add_to_chat  = function(_, _) end
  _G._addon = _G._addon or { version = 'test' }

  package.loaded['lib/scanner'] = {
    scan = function() return { items = {}, hash = 'feed' }, nil end,
  }
  package.loaded['addon/AutoGear/lib/build'] = nil
  package.loaded['lib/build'] = nil
  local build = require('addon/AutoGear/lib/build')

  -- Build a ctx + pinfo the same way build does, then ask for prepared entries.
  local items_db = require('data/items_merged')
  local pinfo = { char='Tester', job='WAR', level=99, sub_job='NIN', sub_level=49 }
  local jobs = require('lib/jobs')
  local spec = jobs.spec('WAR')
  local ctx = { job='WAR', level=99, sub_job='NIN', sub_level=49,
                items_db=items_db, scan={}, overlay=require('lib/stat_overlay') }

  -- Add an exclude override; assert it propagates into the prepared profiles.
  local state = { settings = { overrides = { exclude = { 'okuthroth' } } } }
  local prepared = build.prepared_entries(state, pinfo, spec, ctx)
  h.assert_truthy(#prepared > 0, 'prepared entries returned')
  for _, e in ipairs(prepared) do
    h.assert_truthy(e.path, 'entry has path')
    h.assert_truthy(type(e.profile) == 'table', 'entry has a profile table')
  end
  -- Find an engaged DW-relevant set and confirm override applied (exclude present).
  local found_exclude = false
  for _, e in ipairs(prepared) do
    for _, n in ipairs(e.profile.excludes or {}) do
      if n == 'okuthroth' then found_exclude = true end
    end
  end
  h.assert_truthy(found_exclude, 'exclude override applied to prepared profiles')

  -- build.build still works end-to-end with the shared helper in place.
  package.loaded['lib/emitter'] = {
    write = function(_, out_path) return out_path or '/tmp/test_out.lua' end,
    default_path = function(c, j) return ('/tmp/AG_%s_%s.lua'):format(c or 'X', j or 'X') end,
  }
  local ok = build.build(state, { job='WAR', out_path='/tmp/test_out.lua', reload=false })
  h.assert_truthy(ok, 'build.build still succeeds with shared prepared_entries')

  package.loaded['lib/scanner'] = nil
  package.loaded['lib/emitter'] = nil
  package.loaded['addon/AutoGear/lib/build'] = nil
  package.loaded['lib/build'] = nil
  _G.windower = prev_windower
end)
