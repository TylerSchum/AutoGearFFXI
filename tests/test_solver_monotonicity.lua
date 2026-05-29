-- test_solver_monotonicity.lua — gear-acquisition monotonicity tests.
--
-- Property under test: adding an item to the player's gear pool can NEVER
-- decrease the solver's objective score for any profile. A user who farms
-- a new piece should always be at least as well off afterward. Violations
-- of this property indicate solver pathologies (over-aggressive repair,
-- non-monotone domination, etc.).

local h        = require('tests/harness')
local fs       = require('tests/fixtures_synthetic')
local solver   = require('addon/AutoGear/lib/solver')

h.group('monotonicity')

-- Construct ctx + scan + db from defs (same shape as constraint tests).
local function build(defs, ctx_opts)
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    local o = fs.owned(d.name, d.augments)
    scan[#scan+1] = o
    db_defs[d.name] = fs.entry(d.slots, d.stats, d.opts)
  end
  local opts = {}
  for k, v in pairs(ctx_opts or {}) do opts[k] = v end
  opts.items_db = fs.mock_db(db_defs)
  opts.scan = scan
  return fs.ctx(opts), db_defs
end

-- Add a synthetic item to an existing ctx (extends both scan and items_db).
-- Returns the new owned record so callers can pass it to the helper.
local function inject(ctx, name, slots, stats, opts)
  local owned = fs.owned(name)
  -- Extend the mock DB in place. mock_db keys are lowercase.
  local db = ctx.items_db
  db[name:lower()] = fs.entry(slots, stats, opts)
  return owned
end

-- Common engaged objective for melee TP tests.
local function tp_objective()
  return {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 3.0, DA = 1.0, TA = 1.0, ACC = 0.005 },
  }
end

-- ── 1. Strictly-better head doesn't lower score ────────────────────────────
h.test('strict head upgrade does not lower score', function()
  local ctx = build({
    { name='OldHead', slots={'head'}, stats={ HASTE=0.04, DA=0.04 } },
    { name='OldBody', slots={'body'}, stats={ HASTE=0.05, DA=0.03 } },
  }, { job='WAR' })
  local p = tp_objective()
  local new = inject(ctx, 'BetterHead', {'head'}, { HASTE=0.10, DA=0.10 })
  fs.assert_upgrade_monotonic(h, solver, ctx, p, new)
end)

-- ── 2. Adding a worse item is a no-op (score unchanged) ────────────────────
h.test('worse item never hurts score', function()
  local ctx = build({
    { name='GoodHead', slots={'head'}, stats={ HASTE=0.08, DA=0.05 } },
  }, { job='WAR' })
  local p = tp_objective()
  local new = inject(ctx, 'WeakHead', {'head'}, { HASTE=0.01 })
  fs.assert_upgrade_monotonic(h, solver, ctx, p, new)
end)

-- ── 3. Equal-stats clone doesn't reduce score ──────────────────────────────
h.test('identical-stats clone preserves score', function()
  local ctx = build({
    { name='ClonedHead', slots={'head'}, stats={ HASTE=0.08, DA=0.05 } },
  }, { job='WAR' })
  local p = tp_objective()
  local new = inject(ctx, 'ClonedHeadCopy', {'head'}, { HASTE=0.08, DA=0.05 })
  fs.assert_upgrade_monotonic(h, solver, ctx, p, new)
end)

-- ── 4. Same-slot upgrade replaces and raises score ─────────────────────────
h.test('better same-slot item replaces and lifts score', function()
  local ctx = build({
    { name='WeakHead', slots={'head'}, stats={ HASTE=0.04, DA=0.02 } },
  }, { job='WAR' })
  local p = tp_objective()
  -- Baseline score first.
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)
  h.assert_eq(r0.assignment.head and r0.assignment.head.name, 'WeakHead')

  local new = inject(ctx, 'StrongHead', {'head'}, { HASTE=0.10, DA=0.10 })
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)

  h.assert_eq(r1.assignment.head and r1.assignment.head.name, 'StrongHead',
    'better head must replace weaker one')
  h.assert_truthy(s1 > s0, ('score must rise (%s -> %s)'):format(s0, s1))
end)

-- ── 5. Adding into an empty slot fills it and raises score ─────────────────
h.test('upgrade into empty slot fills the slot', function()
  -- Baseline has no neck — pool literally lacks any neck-slot item.
  local ctx = build({
    { name='SomeHead', slots={'head'}, stats={ HASTE=0.04 } },
  }, { job='WAR' })
  local p = { set_type='engaged', constraints={}, objective={ STP=0.5, HASTE=3.0 } }
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)
  h.assert_falsy(r0.assignment.neck, 'baseline neck must be empty')

  local new = inject(ctx, 'AnuTorque', {'neck'}, { STP=0.10 })
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)

  h.assert_truthy(r1.assignment.neck, 'empty neck slot should now be filled')
  h.assert_truthy(s1 > s0, ('score must rise filling neck (%s -> %s)'):format(s0, s1))
end)

-- ── 6. Strictly-dominated added item is dropped ────────────────────────────
h.test('strictly-dominated new body stays unequipped, score unchanged', function()
  local ctx = build({
    { name='Malignance', slots={'body'}, stats={ HASTE=0.07, DA=0.06 } },
  }, { job='WAR' })
  local p = tp_objective()
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)

  -- Strictly worse on EVERY relevant axis.
  local new = inject(ctx, 'TrashBody', {'body'}, { HASTE=0.01, DA=0.01 })
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)

  h.assert_eq(r1.assignment.body and r1.assignment.body.name, 'Malignance',
    'dominated item must not replace incumbent')
  h.assert_near(s0, s1, 1e-6, 'score must be unchanged when worse item ignored')
end)

-- ── 7. WSD upgrade for WS profile raises score ─────────────────────────────
h.test('WSD upgrade lifts ws profile score', function()
  local ctx = build({
    { name='WeakWsBody', slots={'body'}, stats={ WSD=0.05, STR=10 } },
  }, { job='WAR' })
  local p = { set_type='precast_ws', constraints={},
              objective={ WSD=5.0, STR=0.02 } }
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)

  local new = inject(ctx, 'StrongWsBody', {'body'}, { WSD=0.12, STR=10 })
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)

  h.assert_truthy(s1 > s0, ('WSD upgrade must raise score (%s -> %s)'):format(s0, s1))
end)

-- ── 8. DT upgrade for idle profile raises score ────────────────────────────
-- dominates() now uses axis_direction() driven by objective weight sign,
-- so a strictly-stronger PDT piece is correctly recognized as dominant
-- over a weaker one. Test asserts the natural-acquisition case without
-- needing an HP differentiator workaround.
h.test('PDT upgrade lifts idle profile score', function()
  local ctx = build({
    { name='WeakDtBody', slots={'body'}, stats={ PDT=-0.05 } },
  }, { job='WAR' })
  local p = { set_type='idle', constraints={},
              objective={ DT=-3.0, PDT=-1.5, MDT=-1.5 } }
  local new = inject(ctx, 'StrongDtBody', {'body'}, { PDT=-0.10 })
  fs.assert_upgrade_monotonic(h, solver, ctx, p, new)
  -- Also assert score strictly rose (helper only checks >=).
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)
  h.assert_truthy(s1 > s0, ('PDT upgrade must raise idle score (%s -> %s)'):format(s0, s1))
end)

-- ── 9. Ammo upgrade for ranged_tp profile raises score ─────────────────────
h.test('ammo upgrade lifts ranged_tp score', function()
  -- Baseline pool has no ammo at all.
  local ctx = build({
    { name='SomeHead', slots={'head'}, stats={ RACC=20 } },
  }, { job='COR' })
  local p = { set_type='ranged_tp', constraints={},
              objective={ RACC=0.005, RATT=0.005 } }
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)
  h.assert_falsy(r0.assignment.ammo, 'baseline ammo must be empty')

  local new = inject(ctx, 'Chrono', {'ammo'}, { RACC=15, RATT=15 })
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)

  h.assert_truthy(r1.assignment.ammo, 'ammo slot should be filled after acquiring item')
  h.assert_truthy(s1 > s0, ('ammo upgrade must lift score (%s -> %s)'):format(s0, s1))
end)

-- ── 10. JSE same-set bonus: adding body raises CHR-driven score ────────────
h.test('JSE set companion (Lanun body) raises cor.roll score', function()
  -- Lanun set: head already owned (CHR contribution). Adding the body adds
  -- more CHR and triggers JSE-augment latents (encoded but not load-bearing;
  -- the CHR base stat alone suffices to raise the score under fs's helper).
  local ctx = build({
    { name='LanunTricorne+3', slots={'head'}, stats={ CHR=10 },
      opts={ latents={ { kind='tagged', tag='WEAPON_SHEATHED', stat='CHR', value=5 } } } },
  }, { job='COR' })
  local p = { set_type='ja', constraints={}, objective={ CHR=0.20 } }
  local new = inject(ctx, 'LanunFrac+3', {'body'}, { CHR=15 },
    { latents={ { kind='tagged', tag='WEAPON_SHEATHED', stat='CHR', value=5 } } })
  fs.assert_upgrade_monotonic(h, solver, ctx, p, new)
  -- Assert score strictly rose.
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  new_scan[#new_scan+1] = new
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)
  h.assert_truthy(s1 > s0, ('adding Lanun body must raise CHR-objective score (%s -> %s)'):format(s0, s1))
end)

-- ── 11. Adding 5 random items never decreases score ────────────────────────
h.test('adding 5 misc items never reduces baseline score', function()
  local ctx = build({
    { name='BaseHead', slots={'head'}, stats={ HASTE=0.06, DA=0.04 } },
    { name='BaseBody', slots={'body'}, stats={ HASTE=0.04, DA=0.05 } },
  }, { job='WAR' })
  local p = tp_objective()
  local r0 = solver.build_set(ctx, p)
  local s0 = fs.objective_score(ctx, r0.assignment, p)

  -- 5 varied junk-ish items across different slots.
  local additions = {
    { name='X1', slots={'hands'}, stats={ HASTE=0.02, DA=0.01 } },
    { name='X2', slots={'legs'},  stats={ TA=0.03, ACC=10 } },
    { name='X3', slots={'feet'},  stats={ HASTE=0.01 } },
    { name='X4', slots={'neck'},  stats={ DA=0.01 } },
    { name='X5', slots={'waist'}, stats={ STP=0.05, ACC=15 } },
  }
  local new_scan = {}
  for _, o in ipairs(ctx.scan) do new_scan[#new_scan+1] = o end
  for _, d in ipairs(additions) do
    new_scan[#new_scan+1] = inject(ctx, d.name, d.slots, d.stats)
  end
  local ctx2 = {}
  for k, v in pairs(ctx) do ctx2[k] = v end
  ctx2.scan = new_scan
  local r1 = solver.build_set(ctx2, p)
  local s1 = fs.objective_score(ctx2, r1.assignment, p)

  h.assert_truthy(s1 >= s0 - 1e-6,
    ('5 random additions must not drop score (%s -> %s)'):format(s0, s1))
end)
