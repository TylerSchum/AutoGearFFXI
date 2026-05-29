-- test_engaged_tier_coverage.lua
--
-- Completes the engaged "context" tier coverage. The optimizer emits
-- accuracy-tier variants of the melee TP set in the Mote OffenseMode
-- convention:
--   sets.engaged        → Normal tier (tp.attack_capped, ACC min 250)
--   sets.engaged.Acc    → Acc tier    (tp.high_acc,      ACC min 400)
--   sets.engaged.AccMax → AccMax tier (tp.acc_max,       ACC min ~550)  ← NEW
--   sets.engaged.DT     → Defensive hybrid (tp.hybrid)                  ← NEW
--
-- tp.hybrid is a TRUE hybrid: it keeps offensive objective weights (still
-- fights) but adds a damage-taken FLOOR (survivability) — distinct from
-- both tp.attack_capped (no DT) and dt.default (no offense).
--
-- Contract:
--   * Every job that has sets.engaged.Acc ALSO has sets.engaged.AccMax →
--     tp.acc_max and sets.engaged.DT → tp.hybrid.
--   * tp.acc_max & tp.hybrid exist, validate, and are engaged set_type.
--   * Floor ordering: acc_max ACC min > high_acc > attack_capped.
--   * tp.hybrid has a PDT (and/or DT/MDT) floor AND offensive weights.
--   * Behavioral: on a mixed pool, tp.hybrid meets the PDT floor where
--     tp.attack_capped does not; tp.acc_max forces more ACC than tp.high_acc.

local h        = require('tests/harness')
local jobs     = require('addon/AutoGear/lib/jobs')
local profiles = require('addon/AutoGear/lib/profiles')
local fs       = require('tests/fixtures_synthetic')
local solver   = require('addon/AutoGear/lib/solver')

h.group('engaged-tier-coverage')

-- ── Helper: index a job spec's set entries by path → profile ────────────────
local function entries_by_path(job_short)
  local spec = jobs.spec(job_short)
  local out = {}
  if spec and spec.sets then
    for _, e in ipairs(spec.sets) do
      out[e.path] = e.profile
    end
  end
  return out
end

-- ── A. Structural coverage: every job with engaged.Acc gets AccMax + DT ─────
h.test('every job with sets.engaged.Acc also has AccMax→tp.acc_max and DT→tp.hybrid', function()
  local missing = {}
  local checked = 0
  for _, job in ipairs(jobs.supported()) do
    local e = entries_by_path(job)
    if e['sets.engaged.Acc'] then
      checked = checked + 1
      if e['sets.engaged.AccMax'] ~= 'tp.acc_max' then
        missing[#missing+1] = string.format(
          '%s sets.engaged.AccMax = %s (want tp.acc_max)', job, tostring(e['sets.engaged.AccMax']))
      end
      if e['sets.engaged.DT'] ~= 'tp.hybrid' then
        missing[#missing+1] = string.format(
          '%s sets.engaged.DT = %s (want tp.hybrid)', job, tostring(e['sets.engaged.DT']))
      end
    end
  end
  h.assert_truthy(checked > 0, 'expected at least one job with sets.engaged.Acc')
  if #missing > 0 then
    error('tier coverage gaps: '..table.concat(missing, '; '), 2)
  end
end)

-- ── B. Profiles exist + validate ────────────────────────────────────────────
h.test('tp.acc_max is retrievable and valid', function()
  local p = profiles.get('tp.acc_max')
  h.assert_truthy(p, 'tp.acc_max must exist')
  h.assert_truthy(profiles.validate(p), 'tp.acc_max must pass validate()')
  h.assert_eq(p.set_type, 'engaged', 'tp.acc_max must be engaged set_type')
end)

h.test('tp.hybrid is retrievable and valid', function()
  local p = profiles.get('tp.hybrid')
  h.assert_truthy(p, 'tp.hybrid must exist')
  h.assert_truthy(profiles.validate(p), 'tp.hybrid must pass validate()')
  h.assert_eq(p.set_type, 'engaged', 'tp.hybrid must be engaged set_type')
end)

-- ── C. Floor ordering ───────────────────────────────────────────────────────
h.test('ACC floor ordering: acc_max > high_acc > attack_capped', function()
  local capped = profiles.get('tp.attack_capped')
  local high   = profiles.get('tp.high_acc')
  local maxp   = profiles.get('tp.acc_max')
  local c = capped.constraints.ACC.min
  local hi = high.constraints.ACC.min
  local mx = maxp.constraints.ACC.min
  h.assert_truthy(hi > c,  ('high_acc ACC min (%s) must exceed attack_capped (%s)'):format(hi, c))
  h.assert_truthy(mx > hi, ('acc_max ACC min (%s) must exceed high_acc (%s)'):format(mx, hi))
end)

-- ── D. Hybrid semantics: DT floor + retained offense, NOT dt.default ────────
h.test('tp.hybrid has a damage-taken floor AND retains offensive weights', function()
  local p = profiles.get('tp.hybrid')
  -- A damage-taken floor present (stored NEGATIVE as a max bound).
  local c = p.constraints or {}
  local has_dt_floor =
    (c.PDT and c.PDT.max ~= nil) or
    (c.MDT and c.MDT.max ~= nil) or
    (c.DT  and c.DT.max  ~= nil)
  h.assert_truthy(has_dt_floor, 'tp.hybrid must define a PDT/MDT/DT floor')
  if c.PDT and c.PDT.max ~= nil then
    h.assert_truthy(c.PDT.max < 0, 'PDT floor stored as a negative max bound')
  end
  -- Offensive objective weights retained (still fights).
  local o = p.objective or {}
  h.assert_truthy((o.HASTE or 0) > 0, 'tp.hybrid keeps HASTE objective')
  local multi = (o.DA or 0) + (o.TA or 0) + (o.QA or 0) + (o.STP or 0)
  h.assert_truthy(multi > 0, 'tp.hybrid keeps multi-attack / STP objective')
  -- Still ACC floor (keeps fighting, not pure tank).
  h.assert_truthy(c.ACC and c.ACC.min and c.ACC.min > 0, 'tp.hybrid keeps an ACC floor')
end)

h.test('tp.hybrid is distinct from dt.default', function()
  local hyb = profiles.get('tp.hybrid')
  local dt  = profiles.get('dt.default')
  h.assert_truthy(hyb.set_type ~= dt.set_type,
    'tp.hybrid (engaged) must not share dt.default set_type (dt)')
  -- dt.default has no HASTE objective; tp.hybrid does.
  h.assert_truthy((hyb.objective.HASTE or 0) > 0 and (dt.objective.HASTE or 0) == 0,
    'tp.hybrid keeps offense that dt.default lacks')
end)

-- ── E. dt.default still referenced (not orphaned) ───────────────────────────
h.test('dt.default still referenced by at least one job set', function()
  local found = false
  for _, job in ipairs(jobs.supported()) do
    local spec = jobs.spec(job)
    if spec and spec.sets then
      for _, e in ipairs(spec.sets) do
        if e.profile == 'dt.default' then found = true break end
      end
    end
    if found then break end
  end
  h.assert_truthy(found, 'dt.default must remain referenced (idle/DT/Tank set)')
end)

-- ── F. Behavioral differential: tp.hybrid meets PDT floor, attack_capped not ─
-- Build per-slot choices: each slot offers a pure-offense piece (no DT) and a
-- DT piece (PDT). attack_capped (no floor) takes pure offense; hybrid must
-- satisfy the PDT floor.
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

h.test('behavioral: tp.hybrid prefers DT gear among offensive ties; tp.attack_capped does not', function()
  -- Each slot offers two OFFENSIVELY-IDENTICAL pieces (same HASTE/DA/ACC); the
  -- "_dt" variant additionally carries PDT/MDT. Under tp.attack_capped (no DT
  -- objective weight) the two are pure ties → no DT carried. Under tp.hybrid
  -- (mild negative DT/PDT weight) the mitigation breaks the tie in favor of
  -- the DT pieces, so the hybrid set carries real PDT reduction while staying
  -- offensively equal. This is the "still fights but adds survivability" point.
  local defs = {}
  local slots = {'head','body','hands','legs','feet','neck','waist','ear1','ear2','ring1','ring2','back'}
  for _, s in ipairs(slots) do
    defs[#defs+1] = { name='Off_'..s,    slots={s}, stats={ HASTE=0.02, ACC=40, DA=0.02 } }
    defs[#defs+1] = { name='OffDt_'..s,  slots={s}, stats={ HASTE=0.02, ACC=40, DA=0.02, PDT=-0.05, MDT=-0.03 } }
  end
  local ctx = build(defs, { job='WAR' })

  local hybrid  = profiles.get('tp.hybrid')
  local capped  = profiles.get('tp.attack_capped')

  local r_hyb = solver.build_set(ctx, hybrid)
  local r_cap = solver.build_set(ctx, capped)

  local pdt_hyb = fs.stat_total(ctx, r_hyb.assignment, 'PDT')
  local pdt_cap = fs.stat_total(ctx, r_cap.assignment, 'PDT')

  -- Hybrid carries meaningful PDT reduction (negative total).
  h.assert_truthy(pdt_hyb < 0,
    ('hybrid should carry PDT reduction, got %s'):format(pdt_hyb))
  -- attack_capped carries strictly less DT reduction than the hybrid.
  h.assert_truthy(pdt_hyb < pdt_cap - 1e-9,
    ('hybrid (%s) should carry more PDT reduction than attack_capped (%s)'):format(pdt_hyb, pdt_cap))
end)

-- ── G. Behavioral differential: acc_max forces more ACC than high_acc ───────
h.test('behavioral: tp.acc_max demands more ACC than tp.high_acc (higher binding floor)', function()
  -- The two profiles share an identical offensive objective (incl. the ACC
  -- tiebreak), so on any pool both maximize available ACC. The thing that
  -- distinguishes them is the FLOOR: acc_max's is strictly higher. We show
  -- this binds by constructing a pool whose maximum reachable ACC clears
  -- high_acc's floor (400) but NOT acc_max's (550): the same gear that is
  -- "accurate enough" for high_acc is under-floor for acc_max. Then a pool
  -- with more ACC lets acc_max reach its (higher) floor — proving the higher
  -- floor forces strictly more ACC to be satisfied.
  local slots = {'head','body','hands','legs','feet','neck','waist','ear1','ear2','ring1','ring2','back'}
  local function pool(head_acc)
    local defs = {}
    for _, s in ipairs(slots) do
      defs[#defs+1] = { name='Haste_'..s, slots={s}, stats={ HASTE=0.05, ACC=0 } }
    end
    defs[#defs+1] = { name='AccHead', slots={'head'}, stats={ ACC=head_acc, HASTE=0.05 } }
    return defs
  end

  local high = profiles.get('tp.high_acc')
  local maxp = profiles.get('tp.acc_max')

  -- Pool A: head ACC = 480. Clears high_acc (400) but not acc_max (550).
  local ctxA_hi = build(pool(480), { job='WAR' })
  local ctxA_mx = build(pool(480), { job='WAR' })
  local accA_hi = fs.stat_total(ctxA_hi, solver.build_set(ctxA_hi, high).assignment, 'ACC')
  local accA_mx = fs.stat_total(ctxA_mx, solver.build_set(ctxA_mx, maxp).assignment, 'ACC')

  h.assert_truthy(accA_hi >= high.constraints.ACC.min - 1e-9,
    ('480 ACC must satisfy high_acc floor; got %s'):format(accA_hi))
  h.assert_truthy(accA_mx < maxp.constraints.ACC.min,
    ('480 ACC must NOT satisfy acc_max floor %s; got %s'):format(maxp.constraints.ACC.min, accA_mx))

  -- Pool B: head ACC = 600. Now acc_max's higher floor is reachable, and the
  -- selection carries strictly more ACC than was needed for high_acc in A.
  local ctxB_mx = build(pool(600), { job='WAR' })
  local accB_mx = fs.stat_total(ctxB_mx, solver.build_set(ctxB_mx, maxp).assignment, 'ACC')
  h.assert_truthy(accB_mx >= maxp.constraints.ACC.min - 1e-9,
    ('acc_max should reach its floor when ACC is available; got %s'):format(accB_mx))
  h.assert_truthy(accB_mx > accA_hi,
    ('acc_max requires strictly more ACC than high_acc settles for (%s vs %s)'):format(accB_mx, accA_hi))
end)
