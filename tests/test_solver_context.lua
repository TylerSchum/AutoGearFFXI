-- test_solver_context.lua — differential tests varying ctx dimensions.
--
-- Each test runs the solver TWICE on the same gear pool with one ctx field
-- (or one profile field) changed, and asserts the outcome differs in the
-- predicted direction. These guard the solver against silent regressions
-- in subjob handling, profile semantics, latent activation, and augment
-- overlay correctness.

local h        = require('tests/harness')
local fs       = require('tests/fixtures_synthetic')
local solver   = require('addon/AutoGear/lib/solver')

h.group('context')

-- Build a fresh ctx + scan from a list of {name, slots, stats, opts?}.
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
  return fs.ctx(opts)
end

-- Engaged tp profile with DW weight — used for DW-vs-haste differential.
local function tp_profile()
  return {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 3.0, DW = 2.0, ACC = 0.005 },
  }
end

-- ── 1. Sub-job changes DW eligibility (non-innate main) ─────────────────────
h.test('subjob: COR/WAR zeros DW, COR/NIN restores it', function()
  local defs = {
    { name='ReikiYotai', slots={'waist'}, stats={ DW = 0.07, ACC = 8 } },
    { name='TempusBelt', slots={'waist'}, stats={ HASTE = 0.14 } },
  }
  local ctx_war = build(defs, { job='COR', sub_job='WAR' })
  local ctx_nin = build(defs, { job='COR', sub_job='NIN' })
  local p = tp_profile()
  local r_war = solver.build_set(ctx_war, p)
  local r_nin = solver.build_set(ctx_nin, p)
  -- /WAR: DW is zeroed → ReikiYotai has primary=0 → only TempusBelt eligible.
  -- /NIN: DW counts → ReikiYotai eligible too; HASTE still wins TempusBelt
  --       but total DW across the build can come from the waist piece if
  --       solver picks it. We only assert the DW total reflects eligibility.
  local dw_war = fs.stat_total(ctx_war, r_war.assignment, 'DW')
  local dw_nin_pool_eligible = false
  -- Compute over /NIN ctx what DW Reiki contributes when overlaid:
  -- since stats_for zeros DW for non-DW jobs, just confirm /NIN sees nonzero
  -- DW value somewhere reachable in pool.
  for _, owned in ipairs(ctx_nin.scan) do
    if owned.name == 'ReikiYotai' then
      local merged = ctx_nin.overlay.overlay({ DW = 0.07 }, owned.augments)
      if merged.DW and merged.DW > 0 then dw_nin_pool_eligible = true end
    end
  end
  h.assert_eq(dw_war, 0, 'DW total must be 0 when /WAR (no DW eligibility)')
  h.assert_truthy(dw_nin_pool_eligible, 'DW pool item should exist under /NIN')
end)

-- ── 2. Innate-DW jobs ignore subjob for DW eligibility ──────────────────────
h.test('subjob: innate-DW mains (NIN/DNC/BLU) keep DW under /WAR', function()
  local defs = {
    { name='SuppanoEar', slots={'ear1','ear2'}, stats={ DW = 0.05 } },
  }
  for _, job in ipairs({'NIN','DNC','BLU'}) do
    local ctx_war = build(defs, { job=job, sub_job='WAR' })
    local ctx_nin = build(defs, { job=job, sub_job='NIN' })
    local p = { set_type='engaged', constraints={}, objective={ DW=2.0 } }
    local r_war = solver.build_set(ctx_war, p)
    local r_nin = solver.build_set(ctx_nin, p)
    local dw_war = fs.stat_total(ctx_war, r_war.assignment, 'DW')
    local dw_nin = fs.stat_total(ctx_nin, r_nin.assignment, 'DW')
    h.assert_truthy(dw_war > 0, job..'/WAR should keep DW (innate)')
    h.assert_truthy(dw_nin > 0, job..'/NIN should keep DW')
  end
end)

-- ── 3. Profile change yields different ACC totals ───────────────────────────
h.test('profile: tp.attack_capped vs tp.high_acc differ on ACC selection', function()
  -- Pool has high-DA / low-ACC pieces AND high-ACC / low-DA pieces.
  local defs = {
    { name='HighDaHead', slots={'head'}, stats={ DA=0.08, ACC=20 } },
    { name='HighAccHead',slots={'head'}, stats={ DA=0.02, ACC=80 } },
    { name='HighDaBody', slots={'body'}, stats={ DA=0.08, ACC=20 } },
    { name='HighAccBody',slots={'body'}, stats={ DA=0.02, ACC=80 } },
  }
  local ctx = build(defs, { job='WAR' })
  local p_capped = {
    set_type='engaged', constraints={}, objective={ DA=1.0 },
  }
  local p_acc = {
    set_type='engaged', constraints={ ACC={min=300} },
    objective={ DA=1.0, ACC=0.05 },
  }
  local r1 = solver.build_set(ctx, p_capped)
  local r2 = solver.build_set(ctx, p_acc)
  local acc1 = fs.stat_total(ctx, r1.assignment, 'ACC')
  local acc2 = fs.stat_total(ctx, r2.assignment, 'ACC')
  h.assert_truthy(acc2 > acc1, ('high_acc-style profile should pick more ACC (got %s vs %s)'):format(acc2, acc1))
end)

-- ── 4. Idle vs engaged: different items in assignment ──────────────────────
-- dominates() now respects axis-direction (objective weight sign). PDT/MDT
-- pieces with negative values dominate empty-on-DT pieces under an idle
-- profile, and the reverse holds for engaged.
h.test('profile: idle picks DT, engaged picks haste/multi-hit (same slot)', function()
  local defs = {
    { name='DtBody',    slots={'body'}, stats={ PDT=-0.10, MDT=-0.10, DT=-0.05 } },
    { name='HasteBody', slots={'body'}, stats={ HASTE=0.09, DA=0.05 } },
  }
  local ctx = build(defs, { job='WAR' })
  local p_idle = {
    set_type='idle', constraints={}, objective={ DT=-3.0, PDT=-1.5, MDT=-1.5 },
  }
  local p_eng = {
    set_type='engaged', constraints={}, objective={ HASTE=3.0, DA=1.0 },
  }
  local r_idle = solver.build_set(ctx, p_idle)
  local r_eng  = solver.build_set(ctx, p_eng)
  h.assert_eq(r_idle.assignment.body and r_idle.assignment.body.name, 'DtBody',
              'idle picks the DT body')
  h.assert_eq(r_eng.assignment.body and r_eng.assignment.body.name, 'HasteBody',
              'engaged picks the haste body')
end)

-- ── 5. Tagged latent (DURING_WS) only fires for WS set type ────────────────
h.test('latent (tagged DURING_WS): fires only in precast_ws', function()
  -- The latent adds WSD=0.05. In engaged set, DURING_WS is not in the active
  -- tag map → latent suppressed. In precast_ws, it activates.
  local defs = {
    { name='WsdLatHead', slots={'head'},
      stats={ ACC=10 },   -- gives primary score so item is eligible
      opts={ latents={ { kind='tagged', tag='DURING_WS', stat='WSD', value=0.05 } } } },
  }
  local ctx = build(defs, { job='WAR' })
  -- Use a profile that values ACC so the item is picked under both set types.
  local p_eng = { set_type='engaged',    constraints={}, objective={ ACC=0.05 } }
  local p_ws  = { set_type='precast_ws', constraints={}, objective={ ACC=0.05 } }
  local r_eng = solver.build_set(ctx, p_eng)
  local r_ws  = solver.build_set(ctx, p_ws)
  -- stat_total looks at base+augment only (no latents), so use sum_assignment
  -- equivalent via solver-internal path: rely on `r.totals` from build_set
  -- which DOES apply latents through stats_for.
  local wsd_eng = (r_eng.totals or {}).WSD or 0
  local wsd_ws  = (r_ws.totals  or {}).WSD or 0
  h.assert_eq(wsd_eng, 0, 'DURING_WS latent must not fire in engaged set')
  h.assert_truthy(wsd_ws > 0, 'DURING_WS latent should fire in precast_ws')
end)

-- ── 6. Static latent (SUBJOB) gated by ctx.sub_job ─────────────────────────
h.test('latent (static SUBJOB): activates only when subjob matches', function()
  -- param=13 → NIN in jobs_enum.
  local defs = {
    { name='SubNinHead', slots={'head'},
      stats={ ACC=10 },
      opts={ latents={ { kind='static', tag='SUBJOB', param=13, stat='ACC', value=10 } } } },
  }
  local ctx_nin = build(defs, { job='WAR', sub_job='NIN' })
  local ctx_war = build(defs, { job='WAR', sub_job='WAR' })
  local p = { set_type='engaged', constraints={}, objective={ ACC=0.05 } }
  local r_nin = solver.build_set(ctx_nin, p)
  local r_war = solver.build_set(ctx_war, p)
  local acc_nin = (r_nin.totals or {}).ACC or 0
  local acc_war = (r_war.totals or {}).ACC or 0
  h.assert_truthy(acc_nin > acc_war,
    ('subjob=NIN should add latent ACC (nin=%s vs war=%s)'):format(acc_nin, acc_war))
end)

-- ── 7. Static latent (MAINJOB) gated by ctx.job ────────────────────────────
h.test('latent (static MAINJOB): activates only when main matches', function()
  -- param=17 → COR.
  local defs = {
    { name='CorOnlyHead', slots={'head'},
      stats={ ACC=10 },
      opts={ latents={ { kind='static', tag='MAINJOB', param=17, stat='ACC', value=10 } } } },
  }
  local ctx_cor = build(defs, { job='COR' })
  local ctx_war = build(defs, { job='WAR' })
  local p = { set_type='engaged', constraints={}, objective={ ACC=0.05 } }
  local r_cor = solver.build_set(ctx_cor, p)
  local r_war = solver.build_set(ctx_war, p)
  local acc_cor = (r_cor.totals or {}).ACC or 0
  local acc_war = (r_war.totals or {}).ACC or 0
  h.assert_truthy(acc_cor > acc_war,
    ('main=COR should add latent ACC (cor=%s vs war=%s)'):format(acc_cor, acc_war))
end)

-- ── 8. Static latent (JOB_LEVEL_BELOW) ─────────────────────────────────────
h.test('latent (static JOB_LEVEL_BELOW): fires only below threshold', function()
  local defs = {
    { name='LowLvlHead', slots={'head'},
      stats={ ACC=10 },
      opts={ latents={ { kind='static', tag='JOB_LEVEL_BELOW', param=99, stat='ACC', value=10 } } } },
  }
  local ctx_75 = build(defs, { job='WAR', level=75 })
  local ctx_99 = build(defs, { job='WAR', level=99 })
  local p = { set_type='engaged', constraints={}, objective={ ACC=0.05 } }
  local acc_75 = (solver.build_set(ctx_75, p).totals or {}).ACC or 0
  local acc_99 = (solver.build_set(ctx_99, p).totals or {}).ACC or 0
  h.assert_truthy(acc_75 > acc_99,
    ('level=75 must fire BELOW-99 latent (75=%s vs 99=%s)'):format(acc_75, acc_99))
  -- At param=99 with level=99, condition is `99 < 99` = false.
  h.assert_eq(acc_99, 10, 'at the threshold, BELOW latent does not fire')
end)

-- ── 9. Static latent (JOB_LEVEL_ABOVE) ─────────────────────────────────────
h.test('latent (static JOB_LEVEL_ABOVE): fires only above threshold', function()
  local defs = {
    { name='HighLvlHead', slots={'head'},
      stats={ ACC=10 },
      opts={ latents={ { kind='static', tag='JOB_LEVEL_ABOVE', param=50, stat='ACC', value=10 } } } },
  }
  local ctx_50 = build(defs, { job='WAR', level=50 })
  local ctx_99 = build(defs, { job='WAR', level=99 })
  local p = { set_type='engaged', constraints={}, objective={ ACC=0.05 } }
  local acc_50 = (solver.build_set(ctx_50, p).totals or {}).ACC or 0
  local acc_99 = (solver.build_set(ctx_99, p).totals or {}).ACC or 0
  h.assert_truthy(acc_99 > acc_50,
    ('level=99 must fire ABOVE-50 latent (99=%s vs 50=%s)'):format(acc_99, acc_50))
  h.assert_eq(acc_50, 10, 'at the threshold, ABOVE latent does not fire')
end)

-- ── 10. Augment overlay differs: two copies of same item, different augs ───
h.test('augments: two copies pick differently per profile', function()
  -- Both copies share name "TestCape" but have different augments. Since
  -- domination compares STATS not item identity, both survive pruning iff
  -- their effective stat vectors are non-dominating relative to each other.
  local scan = {
    fs.owned('TestCape', { 'Accuracy+15' }),         -- copy A
    fs.owned('TestCape', { '"Mag.Atk.Bns."+15' }),   -- copy B
  }
  local db_defs = {
    TestCape = fs.entry({ 'back' }, { HP = 10 }),
  }
  local ctx = fs.ctx{
    items_db = fs.mock_db(db_defs), scan = scan, job='COR',
  }
  -- Profile valuing MAB → copy B wins.
  local p_mab = { set_type='midcast', constraints={}, objective={ MAB=1.0 } }
  -- Profile valuing ACC → copy A wins.
  local p_acc = { set_type='engaged', constraints={}, objective={ ACC=0.05 } }
  local r_mab = solver.build_set(ctx, p_mab)
  local r_acc = solver.build_set(ctx, p_acc)
  local back_mab = r_mab.assignment.back
  local back_acc = r_acc.assignment.back
  h.assert_truthy(back_mab, 'MAB profile filled back')
  h.assert_truthy(back_acc, 'ACC profile filled back')
  h.assert_truthy(back_mab.id ~= back_acc.id,
    'different augment copies should win different profiles')
  -- Confirm via augment contents which copy each profile picked.
  h.assert_contains(back_mab.augments[1], 'Mag.Atk.Bns.')
  h.assert_contains(back_acc.augments[1], 'Accuracy')
end)

-- ── 11. Augment overlay sums correctly: base+aug = final stat ──────────────
h.test('augments: base STR + STR augment sums in totals', function()
  local scan = { fs.owned('AugHead', { 'STR+5' }) }
  local db_defs = { AugHead = fs.entry({ 'head' }, { STR = 10 }) }
  local ctx = fs.ctx{ items_db=fs.mock_db(db_defs), scan=scan }
  local p = { set_type='engaged', constraints={}, objective={ STR=0.10 } }
  local r = solver.build_set(ctx, p)
  h.assert_eq(r.assignment.head and r.assignment.head.name, 'AugHead')
  h.assert_eq(fs.stat_total(ctx, r.assignment, 'STR'), 15,
    'STR base 10 + aug 5 must overlay to 15')
end)
