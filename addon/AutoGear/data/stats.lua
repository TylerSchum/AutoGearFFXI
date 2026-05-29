-- stats.lua — canonical stat ID table.
-- Every stat AutoGear models has a stable integer ID. Items, profiles, and
-- the solver all index stat arrays by these IDs. Adding a stat = append; never
-- renumber (breaks cached scans and serialized profiles).

local M = {}

M.id = {
  -- Base attributes
  HP=1, MP=2, STR=3, DEX=4, VIT=5, AGI=6, INT=7, MND=8, CHR=9,

  -- Combat — melee/ranged
  ACC=10, ATT=11, RACC=12, RATT=13,
  -- Combat — magic
  MACC=14, MAB=15, MDMG=16,

  -- Speed
  HASTE=20, MAGIC_HASTE=21, JA_HASTE=22,
  DW=23, QM=24, FC=25, SNAPSHOT=26, RAPID_SHOT=27,

  -- Multi-hit
  DA=30, TA=31, QA=32, OCC_5X=33, MULTI_STRIKE=34,
  CRIT_RATE=35, CRIT_DMG=36,

  -- Mitigation
  DT=40, PDT=41, MDT=42, MEVA=43, EVA=44, BDT=45,
  DEF=46, MDEF=47,

  -- Resource
  REFRESH=50, REGEN=51, CONSERVE_MP=52, SAVE_TP=53, STP=54,

  -- WS / Spell
  WSD=60, WS_ACC=61, WS_ATT=62,
  MB_DMG=63, MB_BONUS=64,
  CURE_POT=65, CURE_POT_II=66,
  ENHANCE_SKILL=67, ENFEEBLE_SKILL=68, HEALING_SKILL=69,
  ELEMENTAL_SKILL=70, DARK_SKILL=71, SUMMON_SKILL=72, BLUE_SKILL=73, SINGING_SKILL=74, STRING_SKILL=75, WIND_SKILL=76, NINJUTSU_SKILL=77, GEO_SKILL=78,
  DAY_BONUS=79, WEATHER_BONUS=80,

  -- Misc
  TH=90, SUBTLE_BLOW=91, MOVE_SPEED=92, ENMITY=93,
  SUBTLE_BLOW_II=103,

  -- Magic crit damage (separate from CRIT_DMG; parser folds for now, schema split TODO)
  MAG_CRIT_DMG=94,

  -- Magic Burst Damage II (separate axis from MB_DMG; parser folds for now)
  MB_DMG_II=95,

  -- TP Bonus (Moonshade) — already used by overlay/parser; declare formally
  TP_BONUS=96,

  -- Pet stats (BST/SMN/PUP "Pet: <stat>+N" augments)
  PET_ATK=100, PET_MAB=101, PET_HASTE=102,

  -- Spell Interruption Rate Down (caster gear; descriptions print as
  -- "Spell interruption rate down +N%")
  SIRD=104,
}

-- Reverse lookup
M.name = {}
for k, v in pairs(M.id) do M.name[v] = k end

-- Slot enum — these align with GearSwap slot keys.
M.slot = {
  main=1, sub=2, ranged=3, ammo=4,
  head=5, neck=6, ear1=7, ear2=8,
  body=9, hands=10, ring1=11, ring2=12,
  back=13, waist=14, legs=15, feet=16,
}

M.slot_name = {}
for k, v in pairs(M.slot) do M.slot_name[v] = k end

-- Slot ordering for deterministic output.
M.slot_order = {
  'main','sub','ranged','ammo',
  'head','neck','ear1','ear2',
  'body','hands','ring1','ring2',
  'back','waist','legs','feet',
}

-- Slot-mask bits as used by windower.res.items.slots. Solver maps these to slot names.
-- Source: Windower resources convention. Some items occupy multiple slots (ear, ring).
M.slot_bit = {
  main=0, sub=1, ranged=2, ammo=3,
  head=4, body=5, hands=6, legs=7, feet=8,
  neck=9, waist=10, ear1=11, ear2=12,
  ring1=13, ring2=14, back=15,
}

return M
