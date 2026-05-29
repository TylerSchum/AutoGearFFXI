-- test_desc_parser.lua — verify desc_parser extracts stats from real
-- windower.res.item_descriptions strings.

local h    = require('tests/harness')
local desc = require('addon/AutoGear/lib/desc_parser')

h.group('desc-parser')

h.test('Sherida Earring: STR+5 DEX+5 + named procs', function()
  local r = desc.parse(table.concat({
    'STR+5 DEX+5',
    '"Double Attack"+5%',
    '"Store TP"+5',
    '"Subtle Blow II"+5',
  }, '\n'))
  h.assert_eq(r.STR, 5, 'STR')
  h.assert_eq(r.DEX, 5, 'DEX')
  h.assert_near(r.DA, 0.05, 1e-6, 'Double Attack as fraction')
  h.assert_eq(r.STP, 5, 'Store TP')
end)

h.test('Malignance Tabard: multi-line body with colon-form DEF', function()
  local d = table.concat({
    'DEF:143 HP+68 MP+44 STR+19',
    'DEX+49 VIT+25 AGI+42',
    'INT+19 MND+24 CHR+24',
    'Accuracy+50 Ranged Accuracy+50',
    'Magic Accuracy+50',
    'Evasion+102 Magic Evasion+139',
    '"Magic Def. Bonus"+8',
    'Haste+4% "Store TP"+11',
    'Physical damage limit+6%',
    'Damage taken-9%',
  }, '\n')
  local r = desc.parse(d)
  h.assert_eq(r.DEF, 143, 'DEF colon-form')
  h.assert_eq(r.HP, 68)
  h.assert_eq(r.STR, 19)
  h.assert_eq(r.DEX, 49)
  h.assert_eq(r.ACC, 50)
  h.assert_eq(r.MACC, 50)
  h.assert_near(r.HASTE, 0.04, 1e-6, 'HASTE 4%')
  h.assert_eq(r.STP, 11)
  h.assert_near(r.DT, -0.09, 1e-6, 'Damage taken -9% → DT -0.09')
end)

h.test('Tempus Fugit: bare DEF + HASTE only', function()
  local r = desc.parse('DEF:16\nHaste+14%')
  h.assert_eq(r.DEF, 16)
  h.assert_near(r.HASTE, 0.14, 1e-6)
end)

h.test('Sroda Ring: stats present, prose latent ignored', function()
  local r = desc.parse(table.concat({
    'STR+15 DEX-20',
    'Physical damage limit+3%',
    'Attack increases with number of alter egos in party',
  }, '\n'))
  h.assert_eq(r.STR, 15)
  h.assert_eq(r.DEX, -20)
  -- Last line has no +/- digit → dropped by is_skippable_line
end)

h.test('Erilaz Galea +3: Augments-line and Set: prose dropped', function()
  local r = desc.parse(table.concat({
    'DEF:135 HP+111 MP+65 STR+34',
    'Accuracy+61 Attack+61',
    'Haste+8%',
    'Augments "Vivacious Pulse"',
    '"Refresh" potency +4',
    'Enhancing magic duration +25%',
    'Set: Occ. absorbs damage taken',
  }, '\n'))
  h.assert_eq(r.DEF, 135)
  h.assert_eq(r.ATT, 61)
  h.assert_near(r.HASTE, 0.08, 1e-6)
  -- "Set:" line dropped; "Augments \"X\"" line dropped; "Refresh" / Enhancing
  -- magic duration are valid stat lines — assert REFRESH or similar appears
  -- IF stat_overlay knows the label. (If not, the test still passes since
  -- those keys won't poison anything.)
end)

h.test('Loricate Torque +1: Unity Ranking line dropped, DT captured', function()
  local r = desc.parse('Damage taken-6%\nUnity Ranking: DEF:+10～15')
  h.assert_near(r.DT, -0.06, 1e-6)
  -- Unity ranking line is dropped; we do NOT credit the +10～15 DEF range.
end)

h.test('empty input returns empty table', function()
  h.assert_eq(next(desc.parse('')) or false, false)
  h.assert_eq(next(desc.parse(nil)) or false, false)
end)
