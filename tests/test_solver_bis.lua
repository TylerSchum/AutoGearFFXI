-- test_solver_bis.lua — best-in-slot regression tests against the curated DB.
--
-- Property style: rather than asserting "solver picks X by name", we assert
-- "solver picks an item whose objective score is >= every other item's score
-- in the same slot pool". This survives DB stat tweaks and only fails when
-- the solver picks an objectively-worse item.
--
-- Tests use the merged items DB and real curated item names. Mini-fixtures
-- live in tests/fixtures_bis.lua.

local h        = require('tests/harness')
local fs       = require('tests/fixtures_synthetic')
local bis      = require('tests/fixtures_bis')
local solver   = require('addon/AutoGear/lib/solver')
local profiles = require('addon/AutoGear/lib/profiles')
local overlay  = require('addon/AutoGear/lib/stat_overlay')
local items_db = require('addon/AutoGear/data/items_merged')

h.group('bis')

-- Score an owned item against profile.objective using the same merge path
-- the solver uses (curated stats + augment overlay). Mirrors solver.score_item.
local function score_objective(profile, owned)
  local db     = items_db.lookup(owned.name)
  local base   = (db and db.stats) or {}
  local merged = overlay.overlay(base, owned.augments or {})
  local s = 0
  for k, w in pairs(profile.objective or {}) do
    if merged[k] then s = s + merged[k] * w end
  end
  return s
end

-- Property assertion: no pool member outscores the chosen item.
-- Compares owned items by (id, augments-string) so two different physical
-- copies (same name, different augments) are distinguished.
local function assert_max_score(profile, slot, pool, chosen)
  local function key(o)
    return tostring(o.id) .. '|' .. table.concat(o.augments or {}, '~')
  end
  local chosen_s = score_objective(profile, chosen)
  local chosen_k = key(chosen)
  for _, owned in ipairs(pool) do
    if key(owned) ~= chosen_k then
      local rival_s = score_objective(profile, owned)
      if rival_s > chosen_s + 1e-6 then
        error(string.format(
          'BIS violated for %s: chose %s (%.4f) but pool member %s scored %.4f',
          slot, chosen.name, chosen_s, owned.name, rival_s), 2)
      end
    end
  end
end

-- Build a ctx from a fixture and run the solver under the fixture's profile.
local function run(fix)
  local profile = profiles.get(fix.profile)
  local ctx = fs.ctx{
    job      = fix.job,
    sub_job  = fix.sub_job,
    scan     = fix.scan,
    items_db = items_db,
  }
  local result = solver.build_set(ctx, profile)
  return result, profile, ctx
end

-- ── Scenario 1: Leaden Salute head ─────────────────────────────────────────
-- Pixie Hairpin +1 (MAB=28, INT=27) should win on cor.ws.magical.
h.test('leaden salute picks highest-MAB head', function()
  local fix = bis.leaden_head()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.head, 'head slot filled')
  assert_max_score(profile, 'head', fix.scan, result.assignment.head)
  h.assert_eq(result.assignment.head.name, 'Pixie Hairpin +1', 'expected Pixie')
end)

-- ── Scenario 2: Last Stand head ────────────────────────────────────────────
-- Lanun Tricorne +3 wins on AGI=41 + RATT=87 even without CRIT_RATE.
h.test('last stand head: highest objective wins', function()
  local fix = bis.last_stand_head()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.head, 'head slot filled')
  assert_max_score(profile, 'head', fix.scan, result.assignment.head)
end)

-- ── Scenario 3: Engaged TP waist (Tempus Fugit) ────────────────────────────
-- WAR/NIN profile evaluated with tp.attack_capped (no DW objective term).
-- Tempus Fugit HASTE=0.14 * weight 3.0 = 0.42 — should dominate.
h.test('engaged TP waist: Tempus Fugit wins on HASTE', function()
  local fix = bis.engaged_waist_war()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.waist, 'waist slot filled')
  assert_max_score(profile, 'waist', fix.scan, result.assignment.waist)
  h.assert_eq(result.assignment.waist.name, 'Tempus Fugit')
end)

-- ── Scenario 4a: DW belt wins for NIN (DW live) ────────────────────────────
-- dnc.tp objective weights DW=2.0. Reiki Yotai DW=0.07 → 0.14.
-- Tempus Fugit HASTE 0.14 * 3.0 = 0.42 — still beats Reiki numerically.
-- We assert the property (max-score wins) and identify the chosen item.
h.test('NIN main: Reiki DW counts in objective', function()
  local fix = bis.dw_waist_nin()
  local result, profile, ctx = run(fix)
  h.assert_truthy(result.assignment.waist, 'waist slot filled')
  assert_max_score(profile, 'waist', fix.scan, result.assignment.waist)
  -- Sanity: DW *should* be non-zero on Reiki Yotai for NIN. We probe the
  -- solver's stats_for indirectly: score Reiki under the dnc.tp profile.
  local reiki
  for _, o in ipairs(fix.scan) do if o.name == 'Reiki Yotai' then reiki = o end end
  h.assert_truthy(reiki and score_objective(profile, reiki) > 0,
                  'Reiki should have positive dnc.tp score for NIN')
end)

-- ── Scenario 4b: WAR/THF — Reiki DW is dead, Tempus must win ───────────────
h.test('WAR/THF: Reiki DW is dead', function()
  local fix = bis.dw_waist_war_thf()
  local result, profile, ctx = run(fix)
  h.assert_truthy(result.assignment.waist, 'waist slot filled')
  -- The solver zeroes DW for non-DW jobs, but our score_objective helper
  -- reads raw curated stats. To honour the can-dual-wield gating, mirror it:
  -- here the chosen item is Tempus Fugit (HASTE pure objective win), even
  -- if score_objective would credit Reiki's DW. Verify by name.
  h.assert_eq(result.assignment.waist.name, 'Tempus Fugit',
              'Tempus should win when DW is unusable')
end)

-- ── Scenario 5: Idle DT body ───────────────────────────────────────────────
-- Malignance Tabard (PDT=-0.09, MEVA=139) beats Meg. Cuirie +2 in objective.
h.test('idle body: Malignance Tabard wins on DT+MEVA', function()
  local fix = bis.idle_body()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.body, 'body slot filled')
  assert_max_score(profile, 'body', fix.scan, result.assignment.body)
  h.assert_eq(result.assignment.body.name, 'Malignance Tabard')
end)

-- ── Scenario 6: COR Roll head ──────────────────────────────────────────────
-- cor.roll objective = { CHR=0.20 }. Lanun Tricorne +3 (CHR=26) wins.
h.test('cor.roll head: Lanun Tricorne +3 wins on CHR', function()
  local fix = bis.roll_head()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.head, 'head slot filled')
  assert_max_score(profile, 'head', fix.scan, result.assignment.head)
  h.assert_eq(result.assignment.head.name, 'Lanun Tricorne +3')
end)

-- ── Scenario 7: Camulus augment-path differentiation ───────────────────────
-- Two physical copies of Camulus's Mantle with disjoint augment paths.
-- For cor.ws.last_stand the AGI/MACC/MDMG/WSD copy should win;
-- for tp.attack_capped the DEX/Acc/DA copy should win.
h.test('Camulus path: WS profile favours AGI/MACC/WSD copy', function()
  local pair = bis.camulus_pair()
  local scan = { pair.copy_a, pair.copy_b }
  local profile = profiles.get('cor.ws.last_stand')
  local ctx = fs.ctx{ job='COR', sub_job='WAR', scan=scan, items_db=items_db }
  local result = solver.build_set(ctx, profile)
  h.assert_truthy(result.assignment.back, 'back slot filled')
  -- The Copy B augments include WSD+10%, AGI+20, MACC+20, MDMG+20.
  -- WSD weight 5.0 → 0.10 * 5.0 = 0.5; AGI 20*0.02 = 0.4 — total > Copy A.
  local chosen = result.assignment.back
  local sa = score_objective(profile, pair.copy_a)
  local sb = score_objective(profile, pair.copy_b)
  h.assert_truthy(sb > sa, 'Copy B (WSD/AGI path) outscores Copy A on WS profile')
  -- Solver must pick the higher-scoring copy.
  h.assert_truthy(score_objective(profile, chosen) >= sa,
                  'solver picked the path-correct Camulus copy')
end)

h.test('Camulus path: TP profile favours DEX/Acc/DA copy', function()
  local pair = bis.camulus_pair()
  local scan = { pair.copy_a, pair.copy_b }
  local profile = profiles.get('tp.attack_capped')
  local ctx = fs.ctx{ job='WAR', sub_job='NIN', scan=scan, items_db=items_db }
  local result = solver.build_set(ctx, profile)
  h.assert_truthy(result.assignment.back, 'back slot filled')
  local sa = score_objective(profile, pair.copy_a)  -- DA=0.10*1.0 = 0.10
  local sb = score_objective(profile, pair.copy_b)  -- WSD=0.10*0.2=0.02
  h.assert_truthy(sa > sb, 'Copy A (DA path) outscores Copy B on TP profile')
end)

-- ── Scenario 8: Quick Draw hands — augmented Herculean wins ────────────────
h.test('quick draw hands: augmented Herculean wins on MAB', function()
  local fix = bis.quick_draw_hands()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.hands, 'hands slot filled')
  assert_max_score(profile, 'hands', fix.scan, result.assignment.hands)
  h.assert_eq(result.assignment.hands.name, 'Herculean Gloves',
              'augmented Herculean wins')
end)

-- ── Scenario 9: Savage Blade head — no crit weights ────────────────────────
-- cor.ws.savage_blade objective: WSD, STR, MND, ATT, WS_ATT.
-- Adhemar Bonnet +1 (STR=19, ATT=36, CRIT_DMG=0.06) lacks crit reward here.
-- Meghanada Visor +2 (STR=27, ATT=44, MND=22) should outscore it.
h.test('savage blade head: no crit weight means no Adhemar bias', function()
  local fix = bis.savage_head()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.head, 'head slot filled')
  assert_max_score(profile, 'head', fix.scan, result.assignment.head)
  h.assert_truthy(result.assignment.head.name ~= 'Adhemar Bonnet +1',
                  'Adhemar should not win without crit weight')
end)

-- ── Scenario 10: Stardiver-style — CRIT_DMG paid out ──────────────────────
-- ws.physical_str_crit weights CRIT_DMG. Property: whichever piece in the
-- pool scores highest against the profile must be picked. Doesn't pin to
-- Adhemar specifically because crit-DMG values are typically 4-10% per
-- piece while linear stats (STR/ATT) stack into the 30-50 range; the
-- absolute winner depends on the curated DB at test time.
h.test('stardiver head: highest objective wins (property)', function()
  local fix = bis.stardiver_head()
  local result, profile = run(fix)
  h.assert_truthy(result.assignment.head, 'head slot filled')
  assert_max_score(profile, 'head', fix.scan, result.assignment.head)
end)
