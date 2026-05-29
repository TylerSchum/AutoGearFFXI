-- test_augment_parser_coverage.lua
-- Test for task CRIT-1 — current solver does NOT pass these. Implementation in task #1.
--
-- EXPECTED TO FAIL until CRIT-1 fix lands.
--
-- The augment parser silently drops common label forms found on real items
-- (Mag. Acc. with the trailing period, ROV/Empy/Reisenjima augments with
-- abbreviated punctuation, "Crit. Hit Rate", compact "C.HitRate"). Each
-- failed parse becomes a zero-weight stat the solver never sees, so items
-- ranked correctly on paper score 0 in practice.
--
-- These tests assert the parser produces non-empty deltas keyed on the
-- canonical stat name for each documented real-item augment string.

local h       = require('tests/harness')
local overlay = require('addon/AutoGear/lib/stat_overlay')

h.group('crit-1-augment-parser-coverage')

-- ── Magic Accuracy variants ─────────────────────────────────────────────────
h.test('parses "Magic Acc.+20" with period+space label', function()
  local r = overlay.parse_aug('Magic Acc.+20')
  h.assert_eq(r.MACC, 20, 'Magic Acc. should map to MACC')
end)

-- ── Magic Damage variant ────────────────────────────────────────────────────
h.test('parses "Mag. Damage+10"', function()
  local r = overlay.parse_aug('Mag. Damage+10')
  h.assert_eq(r.MDMG, 10, 'Mag. Damage should map to MDMG')
end)

-- ── Magic Attack Bonus full form ────────────────────────────────────────────
h.test('parses "Magic Atk. Bonus+15"', function()
  local r = overlay.parse_aug('Magic Atk. Bonus+15')
  h.assert_eq(r.MAB, 15, 'Magic Atk. Bonus should map to MAB')
end)

-- ── Critical Hit Rate variants ──────────────────────────────────────────────
h.test('parses "Critical Hit Rate+5"', function()
  local r = overlay.parse_aug('Critical Hit Rate+5')
  h.assert_near(r.CRIT_RATE, 0.05, 1e-6,
    'Critical Hit Rate should map to CRIT_RATE as percent')
end)

h.test('parses "Crit. Hit Rate+5"', function()
  local r = overlay.parse_aug('Crit. Hit Rate+5')
  h.assert_near(r.CRIT_RATE, 0.05, 1e-6,
    'Crit. Hit Rate should map to CRIT_RATE as percent')
end)

h.test('parses "C.HitRate+5"', function()
  local r = overlay.parse_aug('C.HitRate+5')
  h.assert_near(r.CRIT_RATE, 0.05, 1e-6,
    'C.HitRate compact form should map to CRIT_RATE')
end)

-- ── Weapon-Skill Damage with percent suffix ─────────────────────────────────
h.test('parses "WS Damage+10%"', function()
  local r = overlay.parse_aug('WS Damage+10%')
  h.assert_near(r.WSD, 0.10, 1e-6, 'WS Damage should map to WSD as percent')
end)

-- ── Compound: "Mag.Acc+20 \"Mag.Atk.Bns.\"+15" (no period after Acc) ────────
-- Real Herculean / Reisenjima augment string. Both must parse.
h.test('parses compound "Mag.Acc+20 \\"Mag.Atk.Bns.\\"+15"', function()
  local r = overlay.parse_aug('Mag.Acc+20 "Mag.Atk.Bns."+15')
  h.assert_eq(r.MACC, 20, 'Mag.Acc (no period after Acc) should map to MACC')
  h.assert_eq(r.MAB,  15, 'Mag.Atk.Bns. should map to MAB in the same chunk')
end)

-- ── Magic Burst Damage II (limitation: II/non-II conflated) ─────────────────
-- KNOWN LIMITATION: parser treats "Magic Burst Damage II" the same as
-- "Magic Burst Damage" (both → MB_DMG). FFXI distinguishes MB_DMG and
-- MB_DMG_II in some gear; we accept the merge for now.
h.test('parses "Magic Burst Damage II+5" (merged into MB_DMG)', function()
  local r = overlay.parse_aug('Magic Burst Damage II+5')
  -- For now we accept either MB_DMG OR MB_DMG_II — the test passes as long
  -- as ONE of them is set. Documenting the conflation; fix to split is TBD.
  local got = r.MB_DMG or r.MB_DMG_II
  h.assert_near(got or 0, 0.05, 1e-6,
    'Magic Burst Damage II should map to MB_DMG (conflated for now)')
end)

-- ── Cure Potency II separate from Cure Potency ──────────────────────────────
h.test('parses "Cure Potency II+5"', function()
  local r = overlay.parse_aug('Cure Potency II+5')
  h.assert_near(r.CURE_POT_II, 0.05, 1e-6,
    'Cure Potency II must distinguish from Cure Potency')
end)

-- ── Mag. Crit. Hit Dmg.+5 ───────────────────────────────────────────────────
-- TODO: stats.lua does NOT define MAG_CRIT_DMG; for now this label is
-- expected to fold into CRIT_DMG (magic crit shares the crit-dmg axis).
-- Mark TODO and split when stats schema gains MAG_CRIT_DMG.
h.test('parses "Mag. Crit. Hit Dmg.+5" (folded into CRIT_DMG, TODO split)', function()
  local r = overlay.parse_aug('Mag. Crit. Hit Dmg.+5')
  h.assert_near(r.CRIT_DMG or 0, 0.05, 1e-6,
    'Mag. Crit. Hit Dmg. expected to fold into CRIT_DMG until schema split')
end)
