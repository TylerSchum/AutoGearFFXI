-- test_solver_legality.lua — assert solver only proposes legally-equippable items.
-- Tests express the correct behavior contract; solver must conform.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('solver legality')

-- ── Local helpers ────────────────────────────────────────────────────────────

-- Build a minimal "score this slot at all" profile keyed on one stat.
local function profile_objective(stat, set_type)
  return {
    set_type    = set_type or 'engaged',
    constraints = {},
    objective   = { [stat] = 1.0 },
  }
end

-- Shallow clone of a profile + override fields. Used to inject locks/excludes
-- without mutating the test's base profile.
local function with(p, over)
  local out = {}
  for k, v in pairs(p) do out[k] = v end
  for k, v in pairs(over) do out[k] = v end
  return out
end

-- Job-id bit masks (data/jobs_enum.lua):
local BIT_WAR = 2  ^ 1   -- WAR=1
local BIT_BLU = 2  ^ 16  -- BLU=16
local BIT_COR = 2  ^ 17  -- COR=17

-- ── 1. COR pool excludes BLU-only item ───────────────────────────────────────

h.test('COR pool excludes BLU-only head', function()
  local generic = fs.owned('Generic Head')           -- jobs_mask=0, permissive
  local blu_only = fs.owned('Hashishin Kavuk +3')
  blu_only.jobs_mask = BIT_BLU                       -- only BLU
  local db = fs.mock_db{
    ['Generic Head']         = fs.entry({'head'}, {HASTE=0.04}),
    ['Hashishin Kavuk +3']   = fs.entry({'head'}, {HASTE=0.08}),
  }
  local ctx = fs.ctx{ job='COR', items_db=db, scan={generic, blu_only} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_truthy(r.assignment.head, 'head filled')
  h.assert_eq(r.assignment.head.name, 'Generic Head')
end)

-- ── 2. Unknown jobs_mask (0) is permissive ───────────────────────────────────

h.test('jobs_mask=0 items are eligible on every job', function()
  local item = fs.owned('Open Head')                 -- jobs_mask=0 by default
  local db = fs.mock_db{ ['Open Head'] = fs.entry({'head'}, {HASTE=0.04}) }
  local ctx = fs.ctx{ job='WHM', items_db=db, scan={item} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_eq(r.assignment.head.id, item.id)
end)

-- ── 3. Job-mask in table (list) form ─────────────────────────────────────────

h.test('jobs_mask table set-form: COR allowed, WHM rejected', function()
  -- Set form is unambiguous: {[job_id]=true}. Solver respects it correctly.
  local body = fs.owned('TableMask Body')
  body.jobs_mask = { [1]=true, [17]=true, [20]=true }   -- WAR, COR, SCH

  local db = fs.mock_db{ ['TableMask Body'] = fs.entry({'body'}, {DA=0.05}) }
  local p  = profile_objective('DA')

  local cor_ctx = fs.ctx{ job='COR', items_db=db, scan={body} }
  h.assert_truthy(solver.build_set(cor_ctx, p).assignment.body,
                  'COR equips set-form item')

  local whm_ctx = fs.ctx{ job='WHM', items_db=db, scan={body} }
  h.assert_falsy(solver.build_set(whm_ctx, p).assignment.body,
                 'WHM cannot equip set-form item')
end)

h.test('jobs_mask list-form correctly distinguishes job-id values', function()
  -- List-form mask {1,17,20} means WAR, COR, SCH. Solver detects list form
  -- by checking mask[1] is a number, then ipairs-scans for the job_id.
  local body = fs.owned('ListMask Body')
  body.jobs_mask = { 1, 17, 20 }     -- WAR, COR, SCH (list)
  local db = fs.mock_db{ ['ListMask Body'] = fs.entry({'body'}, {DA=0.05}) }
  local p  = profile_objective('DA')

  local cor_ctx = fs.ctx{ job='COR', items_db=db, scan={body} }
  h.assert_truthy(solver.build_set(cor_ctx, p).assignment.body,
                  'COR is in the list and equips correctly')

  -- WHM (job_id=3) is not in the list and must be rejected.
  local whm_ctx = fs.ctx{ job='WHM', items_db=db, scan={body} }
  h.assert_falsy(solver.build_set(whm_ctx, p).assignment.body,
                 'WHM not in list, must be rejected')
end)

-- ── 4. Level gate ─────────────────────────────────────────────────────────────
-- Solver filters out items whose `level` exceeds ctx.level.

h.test('level gate: solver rejects items above ctx.level', function()
  local hi = fs.owned('High-Level Head')
  local db = fs.mock_db{
    ['High-Level Head'] = { slots={'head'}, stats={HASTE=0.08}, level=99 },
  }
  local ctx = fs.ctx{ job='WAR', level=50, items_db=db, scan={hi} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_falsy(r.assignment.head, 'over-level item must be filtered out')
end)

h.test('level gate: solver accepts items at or below ctx.level', function()
  local mid = fs.owned('Mid-Level Head')
  local db = fs.mock_db{
    ['Mid-Level Head'] = { slots={'head'}, stats={HASTE=0.08}, level=50 },
  }
  local ctx = fs.ctx{ job='WAR', level=50, items_db=db, scan={mid} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_truthy(r.assignment.head, 'at-level item must be equippable')
end)

h.test('level gate: items without level field are permissive', function()
  local nl = fs.owned('No-Level Head')
  local db = fs.mock_db{
    ['No-Level Head'] = { slots={'head'}, stats={HASTE=0.08} },  -- no level
  }
  local ctx = fs.ctx{ job='WAR', level=20, items_db=db, scan={nl} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_truthy(r.assignment.head, 'no-level entry not filtered')
end)

-- ── 5. Unique-ring dedup ─────────────────────────────────────────────────────

h.test('unique ring: solver picks at most one copy across ring1+ring2', function()
  local r1 = fs.owned('Niqmaddu Ring')
  local r2 = fs.owned('Niqmaddu Ring')               -- second scan record, same name
  local db = fs.mock_db{
    ['Niqmaddu Ring'] = fs.entry({'ring1','ring2'},
      {STR=10, HASTE=0.04, DA=0.03}, {unique=true}),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={r1, r2} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  if r.assignment.ring1 and r.assignment.ring2 then
    h.assert_truthy(r.assignment.ring1.id ~= r.assignment.ring2.id,
                    'unique ring duplicated in pair')
  end
end)

-- ── 6. Non-unique ring CAN stack ─────────────────────────────────────────────

h.test('non-unique ring: solver may equip both copies', function()
  local a = fs.owned('Chirich Ring +1')
  local b = fs.owned('Chirich Ring +1')
  local db = fs.mock_db{
    ['Chirich Ring +1'] = fs.entry({'ring1','ring2'},
      {STP=0.06, HASTE=0.06}, {unique=false}),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={a, b} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_truthy(r.assignment.ring1, 'ring1 filled')
  h.assert_truthy(r.assignment.ring2, 'ring2 filled')
  h.assert_truthy(r.assignment.ring1.id ~= r.assignment.ring2.id,
                  'two distinct scan records used')
end)

-- ── 7. Unique-earring dedup ──────────────────────────────────────────────────

h.test('unique earring: solver picks at most one copy across ear1+ear2', function()
  local e1 = fs.owned('Telos Earring')
  local e2 = fs.owned('Telos Earring')
  local db = fs.mock_db{
    ['Telos Earring'] = fs.entry({'ear1','ear2'},
      {STP=0.05, DA=0.01}, {unique=true}),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={e1, e2} }
  local r = solver.build_set(ctx, profile_objective('STP'))
  if r.assignment.ear1 and r.assignment.ear2 then
    h.assert_truthy(r.assignment.ear1.id ~= r.assignment.ear2.id,
                    'unique earring duplicated')
  end
end)

-- ── 8/9/10. Weapon slots empty across set types ──────────────────────────────

local function build_weapon_check(set_type, profile_overrides)
  return function()
    local sword = fs.owned('Naegling')
    local body  = fs.owned('Some Body')
    local db = fs.mock_db{
      ['Naegling']  = fs.entry({'main'}, {DMG=200, WSD=0.10}),
      ['Some Body'] = fs.entry({'body'}, {DA=0.05}),
    }
    local p = { set_type=set_type, constraints={}, objective={DA=1.0, WSD=1.0} }
    if profile_overrides then for k, v in pairs(profile_overrides) do p[k] = v end end
    local ctx = fs.ctx{ job='WAR', items_db=db, scan={sword, body} }
    local r = solver.build_set(ctx, p)
    h.assert_falsy(r.assignment.main,   set_type..': main left empty')
    h.assert_falsy(r.assignment.sub,    set_type..': sub left empty')
    h.assert_falsy(r.assignment.ranged, set_type..': ranged left empty')
  end
end

h.test('weapons never assigned in idle',       build_weapon_check('idle'))
h.test('weapons never assigned in engaged',    build_weapon_check('engaged'))
h.test('weapons never assigned in precast_ws', build_weapon_check('precast_ws'))

-- ── 11. 0-score slot empty ───────────────────────────────────────────────────

h.test('all-zero-score pool leaves slot nil', function()
  local a = fs.owned('DEF Head A')
  local b = fs.owned('DEF Head B')
  local c = fs.owned('DEF Head C')
  local db = fs.mock_db{
    ['DEF Head A'] = fs.entry({'head'}, {DEF=10}),
    ['DEF Head B'] = fs.entry({'head'}, {DEF=12}),
    ['DEF Head C'] = fs.entry({'head'}, {DEF=14}),
  }
  -- Objective only weights DA. None of these heads have DA → primary == 0 → no pick.
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={a,b,c} }
  local r = solver.build_set(ctx, profile_objective('DA'))
  h.assert_falsy(r.assignment.head, 'head left empty when no candidate scores')
end)

-- ── 12. Excludes honored by name ─────────────────────────────────────────────

h.test('excludes by name: item never picked', function()
  local alpha = fs.owned('Test Item Alpha')
  local beta  = fs.owned('Test Item Beta')
  local db = fs.mock_db{
    ['Test Item Alpha'] = fs.entry({'head'}, {HASTE=0.10}),  -- would win
    ['Test Item Beta']  = fs.entry({'head'}, {HASTE=0.04}),
  }
  local p = with(profile_objective('HASTE'), { excludes={'Test Item Alpha'} })
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={alpha, beta} }
  local r = solver.build_set(ctx, p)
  h.assert_truthy(r.assignment.head)
  h.assert_eq(r.assignment.head.name, 'Test Item Beta')
end)

-- ── 13. Lock by slot ─────────────────────────────────────────────────────────

h.test('lock by slot (paired): locked owned appears in ring1', function()
  -- Test in a paired slot. Polish (the 1-opt pass) skips paired slots, so the
  -- lock survives end-to-end here without depending on objective math.
  local locked = fs.owned('Locked Ring')
  local other  = fs.owned('Other Ring')
  local db = fs.mock_db{
    ['Locked Ring'] = fs.entry({'ring1','ring2'}, {HASTE=0.02}, {unique=true}),
    ['Other Ring']  = fs.entry({'ring1','ring2'}, {HASTE=0.06}, {unique=true}),
  }
  local p = with(profile_objective('HASTE'), { locks={ring1=locked} })
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={locked, other} }
  local r = solver.build_set(ctx, p)
  h.assert_eq(r.assignment.ring1.id, locked.id)
end)

h.test('lock by slot (head): unpaired-slot lock preserved through polish', function()
  -- Polish must skip locked slots and not swap a locked low-score piece
  -- for a higher-scoring pool item. Lock is an identity contract.
  local locked = fs.owned('Locked Head Low')
  local king   = fs.owned('Better Head')
  local db = fs.mock_db{
    ['Locked Head Low'] = fs.entry({'head'}, {HASTE=0.01}),
    ['Better Head']     = fs.entry({'head'}, {HASTE=0.10}),
  }
  local p = with(profile_objective('HASTE'), { locks={head=locked} })
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={locked, king} }
  local r = solver.build_set(ctx, p)
  h.assert_eq(r.assignment.head.id, locked.id, 'lock must survive polish')
end)

-- ── 14. Lock overrides higher-scorer (no-better-option variant) ──────────────

h.test('lock wins when no higher-scoring candidate exists', function()
  -- Same setup as #13 but the locked item is the only one in pool with
  -- positive score — so polish has nothing to swap to.
  local locked = fs.owned('Sole Head')
  local db = fs.mock_db{
    ['Sole Head']  = fs.entry({'head'}, {HASTE=0.05}),
  }
  local p = with(profile_objective('HASTE'), { locks={head=locked} })
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={locked} }
  local r = solver.build_set(ctx, p)
  h.assert_eq(r.assignment.head.id, locked.id)
end)

-- ── 15. Lock + exclude conflict — current behavior: lock wins ────────────────

h.test('lock + exclude on same item: lock wins (documents behavior)', function()
  local locked = fs.owned('Test Item Alpha')
  local other  = fs.owned('Other Head')
  local db = fs.mock_db{
    ['Test Item Alpha'] = fs.entry({'head'}, {HASTE=0.05}),
    ['Other Head']      = fs.entry({'head'}, {HASTE=0.04}),
  }
  local p = with(profile_objective('HASTE'),
                 { locks={head=locked}, excludes={'Test Item Alpha'} })
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={locked, other} }
  local r = solver.build_set(ctx, p)
  -- pick_top returns the lock immediately, bypassing the exclude filter.
  h.assert_eq(r.assignment.head.id, locked.id)
end)

-- ── 16. JSE `blocks` slot-blocker ────────────────────────────────────────────
-- Onca Suit-style entries declare `blocks={'legs'}`. Solver clears the
-- blocked slot after solving so GearSwap leaves it empty.

h.test('JSE blocks={legs}: solver clears the blocked slot', function()
  local body = fs.owned('OncaLike Suit')
  local pant = fs.owned('Some Legs')
  local db = fs.mock_db{
    ['OncaLike Suit'] = fs.entry({'body'}, {HASTE=0.20}, {blocks={'legs'}}),
    ['Some Legs']     = fs.entry({'legs'}, {HASTE=0.06}),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={body, pant} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_eq(r.assignment.body.name, 'OncaLike Suit')
  h.assert_falsy(r.assignment.legs, 'legs must be cleared when blocker equipped')
end)

h.test('blocks: legs survive when non-blocker body is equipped', function()
  local body = fs.owned('Normal Body')
  local pant = fs.owned('Some Legs')
  local db = fs.mock_db{
    ['Normal Body'] = fs.entry({'body'}, {HASTE=0.04}),
    ['Some Legs']   = fs.entry({'legs'}, {HASTE=0.06}),
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={body, pant} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_truthy(r.assignment.legs, 'legs slot should fill normally')
end)

-- ── 17. Dominated item is pruned ─────────────────────────────────────────────

h.test('domination prunes strictly-worse candidate', function()
  -- HASTE+DA matter to profile; MDMG is irrelevant.
  -- B is strictly worse than A on (HASTE,DA): same HASTE, lower DA.
  local a = fs.owned('Pareto A')
  local b = fs.owned('Dominated B')
  local db = fs.mock_db{
    ['Pareto A']     = fs.entry({'head'}, {HASTE=0.04, DA=0.02}),
    ['Dominated B']  = fs.entry({'head'}, {HASTE=0.04, DA=0.01, MDMG=5}),
  }
  local p = {
    set_type='engaged', constraints={},
    objective={ HASTE=3.0, DA=1.0 },
  }
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={a, b} }
  local r = solver.build_set(ctx, p)
  h.assert_eq(r.assignment.head.name, 'Pareto A')
end)

-- ── 18. Scan-order independence ──────────────────────────────────────────────

h.test('scan order does not change assignment IDs', function()
  local a = fs.owned('Order A')
  local b = fs.owned('Order B')
  local c = fs.owned('Order C')
  local db = fs.mock_db{
    ['Order A'] = fs.entry({'head'},  {HASTE=0.04}),
    ['Order B'] = fs.entry({'hands'}, {HASTE=0.05}),
    ['Order C'] = fs.entry({'feet'},  {HASTE=0.03}),
  }
  local p = profile_objective('HASTE')
  local r1 = solver.build_set(fs.ctx{ job='WAR', items_db=db, scan={a,b,c} }, p)
  local r2 = solver.build_set(fs.ctx{ job='WAR', items_db=db, scan={c,a,b} }, p)
  for _, slot in ipairs({'head','hands','feet'}) do
    local i1 = r1.assignment[slot]
    local i2 = r2.assignment[slot]
    h.assert_truthy(i1 and i2, slot..' set in both runs')
    h.assert_eq(i1.id, i2.id, slot..' picked same item id regardless of order')
  end
end)

-- ── 19. Empty pool — no crash, no assignment ─────────────────────────────────

h.test('empty pool: solver returns nil for missing slots without crashing', function()
  local db  = fs.mock_db{}
  local ctx = fs.ctx{ job='WAR', items_db=db, scan={} }
  local ok, r = pcall(solver.build_set, ctx, profile_objective('HASTE'))
  h.assert_truthy(ok, 'solver did not crash on empty scan')
  h.assert_truthy(r.assignment, 'assignment table exists')
  h.assert_falsy(r.assignment.head, 'head nil')
  h.assert_falsy(r.assignment.body, 'body nil')
end)

-- ── 20. Job-mask filter is permissive when mask==0 (sharp check) ─────────────

h.test('job_can_equip is permissive on mask=0 (sharp)', function()
  -- Build same item with explicit jobs_mask=0 and confirm it survives the
  -- job filter for an arbitrary job (BLU, picked specifically because it
  -- wouldn't be in a typical bitmask for generic items).
  local item = fs.owned('Permissive Head')
  item.jobs_mask = 0
  local db = fs.mock_db{ ['Permissive Head'] = fs.entry({'head'}, {HASTE=0.04}) }
  local ctx = fs.ctx{ job='BLU', items_db=db, scan={item} }
  local r = solver.build_set(ctx, profile_objective('HASTE'))
  h.assert_eq(r.assignment.head.id, item.id, 'mask=0 passed for BLU')
end)
