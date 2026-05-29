-- test_diff.lua — set-change diff engine (pure core of the Set Change Diff
-- Popup feature). The on-screen popup is in-game-only and OUT OF SCOPE; these
-- tests cover the pure diff computation + the build-time wiring that stores it.

local h       = require('tests/harness')
local diff    = require('addon/AutoGear/lib/diff')
local overlay = require('addon/AutoGear/lib/stat_overlay')
local fs      = require('tests/fixtures_synthetic')

-- ── aggregate_stats ─────────────────────────────────────────────────────────

h.group('diff.aggregate_stats')

local function agg_db()
  return fs.mock_db{
    ['Head A'] = fs.entry({'head'}, { ACC = 10, STR = 5 }),
    ['Body B'] = fs.entry({'body'}, { ACC = 20, ATT = 30 }),
    -- 'Augmented C' has base + an augment that adds ACC+15
    ['Augmented C'] = fs.entry({'hands'}, { ACC = 5 }),
  }
end

h.test('sums overlaid stats across multiple slots', function()
  local db = agg_db()
  local assignment = {
    head = fs.owned('Head A'),
    body = fs.owned('Body B'),
  }
  local totals = diff.aggregate_stats(assignment, db, overlay)
  h.assert_eq(totals.ACC, 30, 'ACC = 10 + 20')
  h.assert_eq(totals.STR, 5,  'STR from head only')
  h.assert_eq(totals.ATT, 30, 'ATT from body only')
end)

h.test('applies augments via overlay when summing', function()
  local db = agg_db()
  local assignment = {
    hands = fs.owned('Augmented C', { 'Accuracy+15' }),
  }
  local totals = diff.aggregate_stats(assignment, db, overlay)
  h.assert_eq(totals.ACC, 20, 'base 5 + augment 15')
end)

h.test('skips items not present in the db (no crash)', function()
  local db = agg_db()
  local assignment = {
    head = fs.owned('Head A'),
    feet = fs.owned('Totally Unknown Boots'),
  }
  local totals = diff.aggregate_stats(assignment, db, overlay)
  h.assert_eq(totals.ACC, 10, 'only known head counted')
  h.assert_falsy(totals.NOPE, 'no phantom stats')
end)

-- ── diff_assignment ──────────────────────────────────────────────────────────

h.group('diff.diff_assignment')

h.test('detects added (nil → item), removed (item → nil), name change, augment-only change', function()
  local old = {
    head = fs.owned('Old Head'),                 -- → name change
    body = fs.owned('Body', { 'Accuracy+10' }),  -- → augment-only change
    legs = fs.owned('Legs Stay'),                -- identical (NOT listed)
    feet = fs.owned('Removed Feet'),             -- → removed
  }
  local new = {
    head = fs.owned('New Head'),                 -- name change
    body = fs.owned('Body', { 'Accuracy+20' }),  -- augment-only change
    legs = fs.owned('Legs Stay'),                -- identical
    hands = fs.owned('Added Hands'),             -- → added
  }
  local changes = diff.diff_assignment(old, new)

  local byslot = {}
  for _, c in ipairs(changes) do byslot[c.slot] = c end

  h.assert_truthy(byslot.head, 'head listed (name change)')
  h.assert_eq(byslot.head.from.name, 'Old Head')
  h.assert_eq(byslot.head.to.name, 'New Head')

  h.assert_truthy(byslot.body, 'body listed (augment-only change)')
  h.assert_eq(byslot.body.from.augments[1], 'Accuracy+10')
  h.assert_eq(byslot.body.to.augments[1], 'Accuracy+20')

  h.assert_truthy(byslot.hands, 'hands listed (added)')
  h.assert_falsy(byslot.hands.from, 'added: from is nil')
  h.assert_eq(byslot.hands.to.name, 'Added Hands')

  h.assert_truthy(byslot.feet, 'feet listed (removed)')
  h.assert_eq(byslot.feet.from.name, 'Removed Feet')
  h.assert_falsy(byslot.feet.to, 'removed: to is nil')

  h.assert_falsy(byslot.legs, 'identical legs slot must NOT be listed')
end)

h.test('name comparison is case-insensitive (same name diff case = unchanged)', function()
  local old = { head = fs.owned('Twilight Helm') }
  local new = { head = fs.owned('twilight helm') }
  local changes = diff.diff_assignment(old, new)
  h.assert_eq(#changes, 0, 'case-only name diff is not a change')
end)

h.test('output ordered by SLOT_ORDER', function()
  -- Put changes in slots that span SLOT_ORDER; assert emitted order matches.
  local old = {}
  local new = {
    feet = fs.owned('F'),   -- last-ish
    main = fs.owned('M'),   -- first
    body = fs.owned('Bo'),  -- middle
  }
  local changes = diff.diff_assignment(old, new)
  local order = {}
  for _, c in ipairs(changes) do order[#order+1] = c.slot end
  h.assert_eq(order[1], 'main', 'main first per SLOT_ORDER')
  h.assert_eq(order[2], 'body', 'body before feet per SLOT_ORDER')
  h.assert_eq(order[3], 'feet', 'feet last')
end)

-- ── diff_sets ────────────────────────────────────────────────────────────────

h.group('diff.diff_sets')

local function sets_db()
  return fs.mock_db{
    ['Worse Head'] = fs.entry({'head'}, { ACC = 5 }),
    ['Better Head'] = fs.entry({'head'}, { ACC = 25 }),
    ['Fixed Body'] = fs.entry({'body'}, { ATT = 10 }),
  }
end

local function mk_sets(spec)
  -- spec: list of { path, assignment }
  return spec
end

h.test('classifies changed / unchanged / added / removed correctly', function()
  local db = sets_db()
  local old = {
    { path = 'sets.engaged', assignment = { head = fs.owned('Worse Head'), body = fs.owned('Fixed Body') } },
    { path = 'sets.idle',    assignment = { body = fs.owned('Fixed Body') } },        -- unchanged
    { path = 'sets.gone',    assignment = { head = fs.owned('Worse Head') } },        -- removed
  }
  local new = {
    { path = 'sets.engaged', assignment = { head = fs.owned('Better Head'), body = fs.owned('Fixed Body') } }, -- changed
    { path = 'sets.idle',    assignment = { body = fs.owned('Fixed Body') } },        -- unchanged
    { path = 'sets.fresh',   assignment = { head = fs.owned('Better Head') } },       -- added
  }
  local d = diff.diff_sets(old, new, db, overlay)

  h.assert_eq(#d.changed, 1, 'one changed set')
  h.assert_eq(d.changed[1].path, 'sets.engaged')
  -- changed set carries slot_changes (head only) and stat_delta
  h.assert_eq(#d.changed[1].slot_changes, 1, 'only head slot changed')
  h.assert_eq(d.changed[1].slot_changes[1].slot, 'head')
  h.assert_eq(d.changed[1].stat_delta.ACC, 20, 'ACC delta 25-5 = +20')
  h.assert_falsy(d.changed[1].stat_delta.ATT, 'unchanged body ATT not in delta (zero)')

  h.assert_contains(d.unchanged, 'sets.idle')
  h.assert_contains(d.added, 'sets.fresh')
  h.assert_contains(d.removed, 'sets.gone')
end)

h.test('stat_delta sign & magnitude correct (downgrade is negative)', function()
  local db = sets_db()
  local old = { { path = 'sets.x', assignment = { head = fs.owned('Better Head') } } }
  local new = { { path = 'sets.x', assignment = { head = fs.owned('Worse Head') } } }
  local d = diff.diff_sets(old, new, db, overlay)
  h.assert_eq(#d.changed, 1)
  h.assert_eq(d.changed[1].stat_delta.ACC, -20, 'ACC delta 5-25 = -20 (negative)')
end)

h.test('old_sets = nil ⇒ every new set classified as added', function()
  local db = sets_db()
  local new = {
    { path = 'sets.engaged', assignment = { head = fs.owned('Better Head') } },
    { path = 'sets.idle',    assignment = { body = fs.owned('Fixed Body') } },
  }
  local d = diff.diff_sets(nil, new, db, overlay)
  h.assert_eq(#d.added, 2, 'all new sets added on first build')
  h.assert_eq(#d.changed, 0)
  h.assert_eq(#d.unchanged, 0)
  h.assert_eq(#d.removed, 0)
end)

h.test('all output lists sorted by path (deterministic across calls)', function()
  local db = sets_db()
  local old = {
    { path = 'sets.zulu',  assignment = { head = fs.owned('Worse Head') } },
    { path = 'sets.alpha', assignment = { head = fs.owned('Worse Head') } },
  }
  local new = {
    { path = 'sets.zulu',  assignment = { head = fs.owned('Better Head') } }, -- changed
    { path = 'sets.alpha', assignment = { head = fs.owned('Better Head') } }, -- changed
    { path = 'sets.mid',   assignment = { head = fs.owned('Worse Head') } },  -- added
    { path = 'sets.aaa',   assignment = { head = fs.owned('Worse Head') } },  -- added
  }
  local d1 = diff.diff_sets(old, new, db, overlay)
  local d2 = diff.diff_sets(old, new, db, overlay)

  -- changed sorted by path
  h.assert_eq(d1.changed[1].path, 'sets.alpha')
  h.assert_eq(d1.changed[2].path, 'sets.zulu')
  -- added sorted by path
  h.assert_eq(d1.added[1], 'sets.aaa')
  h.assert_eq(d1.added[2], 'sets.mid')

  -- determinism: identical output across two calls
  local function flatten(d)
    local parts = {}
    for _, c in ipairs(d.changed) do parts[#parts+1] = 'C:'..c.path end
    for _, p in ipairs(d.unchanged) do parts[#parts+1] = 'U:'..p end
    for _, p in ipairs(d.added) do parts[#parts+1] = 'A:'..p end
    for _, p in ipairs(d.removed) do parts[#parts+1] = 'R:'..p end
    return table.concat(parts, '|')
  end
  h.assert_eq(flatten(d1), flatten(d2), 'diff output must be deterministic')
end)

h.test('describe returns deterministic human-readable lines', function()
  local db = sets_db()
  local old = { { path = 'sets.engaged', assignment = { head = fs.owned('Worse Head') } } }
  local new = { { path = 'sets.engaged', assignment = { head = fs.owned('Better Head') } } }
  local d = diff.diff_sets(old, new, db, overlay)
  local lines = diff.describe(d)
  h.assert_truthy(type(lines) == 'table' and #lines > 0, 'describe returns a non-empty list of lines')
  local blob = table.concat(lines, '\n')
  h.assert_contains(blob, 'sets.engaged', 'mentions the changed set path')
end)

-- ── Build integration ────────────────────────────────────────────────────────

h.group('diff — build integration (state.last_diff populated)')

h.test('two builds with a changed scan populate state.last_diff with the swapped slot + nonzero delta', function()
  -- Stub windower + deps headlessly (mirrors test_overrides build test).
  _G.windower = _G.windower or {}
  _G.windower.ffxi = _G.windower.ffxi or {}
  _G.windower.ffxi.get_player = function()
    return { name='Tester', main_job='WAR', main_job_level=99, sub_job='NIN', sub_job_level=49 }
  end
  _G.windower.send_command = function(_) end
  _G.windower.add_to_chat  = function(_, _) end
  _G._addon = _G._addon or { version = 'test' }

  -- Two head items: a worse and a better. First build sees only the worse one;
  -- second build sees both (better one available), so the engaged head swaps.
  local worse  = fs.owned('Worse War Head')
  local better = fs.owned('Better War Head')

  local scan_items = { worse }
  package.loaded['lib/scanner'] = {
    scan = function() return { items = scan_items, hash = 'hash1' }, nil end,
  }
  package.loaded['lib/emitter'] = {
    write = function(spec, out_path) return out_path or '/tmp/test_out.lua', 'body' end,
    default_path = function(c, j) return ('/tmp/AG_%s_%s.lua'):format(c or 'X', j or 'X') end,
    -- diff.lua sources SLOT_ORDER from the emitter; the real module exposes it.
    SLOT_ORDER = {
      'main','sub','ranged','ammo','head','neck','ear1','ear2',
      'body','hands','ring1','ring2','back','waist','legs','feet',
    },
  }
  package.loaded['data/items_merged'] = fs.mock_db{
    ['Worse War Head']  = fs.entry({'head'}, { ACC = 5,  ATT = 10 }),
    ['Better War Head'] = fs.entry({'head'}, { ACC = 50, ATT = 60 }),
  }
  package.loaded['addon/AutoGear/lib/build'] = nil
  package.loaded['lib/build'] = nil
  package.loaded['addon/AutoGear/lib/diff'] = nil
  package.loaded['lib/diff'] = nil
  local build = require('addon/AutoGear/lib/build')

  local state = {}

  -- First build (only worse head present). state.last_diff: all added.
  local ok1 = build.build(state, { job = 'WAR', out_path = '/tmp/o.lua', reload = false })
  h.assert_truthy(ok1, 'first build ok')
  h.assert_truthy(state.last_diff, 'first build stores last_diff')
  h.assert_truthy(#state.last_diff.added > 0, 'first build: sets are added (no prior)')
  h.assert_truthy(state.last_emit_sets, 'last_emit_sets stored after first build')

  -- Swap in the better head (do NOT re-scan: clear cached scan so build rescans).
  scan_items = { worse, better }
  state.last_scan = nil  -- force fresh scan picking up the better item

  local ok2 = build.build(state, { job = 'WAR', out_path = '/tmp/o.lua', reload = false })
  h.assert_truthy(ok2, 'second build ok')
  h.assert_truthy(state.last_diff, 'second build stores last_diff')

  -- At least one set changed, the head slot swapped Worse → Better with a
  -- nonzero stat delta.
  h.assert_truthy(#state.last_diff.changed > 0, 'second build records changed sets')
  local found_head = false
  for _, cs in ipairs(state.last_diff.changed) do
    for _, sc in ipairs(cs.slot_changes) do
      if sc.slot == 'head' then
        found_head = true
        h.assert_eq(sc.from.name, 'Worse War Head', 'head from = worse')
        h.assert_eq(sc.to.name, 'Better War Head', 'head to = better')
        h.assert_truthy(cs.stat_delta.ACC and cs.stat_delta.ACC > 0, 'nonzero positive ACC delta')
      end
    end
  end
  h.assert_truthy(found_head, 'head slot swap recorded in last_diff')

  -- last_emit_sets updated to the new build.
  h.assert_truthy(state.last_emit_sets, 'last_emit_sets updated after second build')

  -- Clean up overridden package.loaded entries so other tests are unaffected.
  package.loaded['data/items_merged'] = nil
  package.loaded['lib/scanner'] = nil
  package.loaded['lib/emitter'] = nil
  package.loaded['addon/AutoGear/lib/build'] = nil
  package.loaded['lib/build'] = nil
  package.loaded['addon/AutoGear/lib/diff'] = nil
  package.loaded['lib/diff'] = nil
end)
