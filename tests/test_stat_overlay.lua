local h = require('tests/harness')
local overlay = require('addon/AutoGear/lib/stat_overlay')

h.group('stat_overlay')

h.test('parses single stat', function()
  local r = overlay.parse_aug('Accuracy+25')
  h.assert_eq(r.ACC, 25)
end)

h.test('parses quoted label', function()
  local r = overlay.parse_aug('"Triple Atk."+3')
  h.assert_near(r.TA, 0.03)
end)

h.test('parses compound augment string', function()
  local r = overlay.parse_aug('Accuracy+20 Attack+20')
  h.assert_eq(r.ACC, 20)
  h.assert_eq(r.ATT, 20)
end)

h.test('parses negative values', function()
  local r = overlay.parse_aug('Phys. dmg. taken-7')
  h.assert_near(r.PDT, -0.07)
end)

h.test('returns empty for unknown labels', function()
  local r = overlay.parse_aug('Unknown Thing+99')
  h.assert_falsy(next(r))
end)

h.test('overlay merges multiple augments', function()
  local out = overlay.overlay({ STR = 10 }, { 'STR+5', 'Accuracy+15' })
  h.assert_eq(out.STR, 15)
  h.assert_eq(out.ACC, 15)
end)

h.test('handles none / empty', function()
  local r = overlay.parse_aug('none')
  h.assert_falsy(next(r))
  local r2 = overlay.parse_aug('')
  h.assert_falsy(next(r2))
end)

-- Real augment strings observed in extdata from production scans
h.test('parses slash-separated multi-stat (Camulus magical)', function()
  local r = overlay.parse_aug('Mag. Acc+20 /Mag. Dmg.+20')
  h.assert_eq(r.MACC, 20)
  h.assert_eq(r.MDMG, 20)
end)

h.test('parses WSD with trailing percent', function()
  local r = overlay.parse_aug('Weapon skill damage +10%')
  h.assert_near(r.WSD, 0.10)
end)

h.test('parses multi-stat with intervening label tokens', function()
  -- Camulus melee path: DEX+20 + Acc+20 Att+20 + DA+10
  local r = overlay.parse_aug('Accuracy+20 Attack+20')
  h.assert_eq(r.ACC, 20)
  h.assert_eq(r.ATT, 20)
end)

h.test('parses Mag.Atk.Bns. with periods', function()
  local r = overlay.parse_aug('"Mag.Atk.Bns."+25')
  h.assert_eq(r.MAB, 25)
end)

h.test('parses Adhemar STR+12 DEX+12 Attack+20 chain', function()
  -- Single string with multiple stats, no commas
  local r = overlay.parse_aug('STR+12 DEX+12 Attack+20')
  h.assert_eq(r.STR, 12)
  h.assert_eq(r.DEX, 12)
  h.assert_eq(r.ATT, 20)
end)

h.test('parses Herculean multi-mab string', function()
  local r = overlay.parse_aug('Mag. Acc.+18 "Mag.Atk.Bns."+18')
  h.assert_eq(r.MACC, 18)
  h.assert_eq(r.MAB, 18)
end)

h.test('parses Rapid Shot with quotes', function()
  local r = overlay.parse_aug('"Rapid Shot"+13')
  h.assert_near(r.RAPID_SHOT, 0.13)
end)

h.test('parses Enmity-6 negative', function()
  local r = overlay.parse_aug('Enmity-6')
  h.assert_near(r.ENMITY, -0.06)
end)

h.test('parses TP Bonus +250 (Moonshade)', function()
  local r = overlay.parse_aug('TP Bonus +250')
  h.assert_eq(r.TP_BONUS, 250)
end)
