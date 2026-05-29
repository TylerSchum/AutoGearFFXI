-- items_overrides.lua — curated item DB.
--
-- This is now the SOLE authoritative source of static item data for AutoGear.
-- items_merged.lua merges these entries with runtime desc_parser output from
-- windower.res.item_descriptions at lookup time. Items not listed here are
-- still discoverable at runtime via Windower's resources (slots/level/jobs
-- decoded from windower.res.items, stats parsed from the tooltip text).
--
-- Three classes of entries live here:
--
--   1. CURATED-WITH-SLOTS: full schema {slots, stats, unique?, blocks?,
--      aug_slots?}. Used for items the test suite needs available without
--      windower (pure-Lua test env has no res), and for items whose curated
--      stats supersede whatever desc_parser would extract (REMA, JSE +3,
--      multi-skill folding, etc.).
--
--   2. HIDDEN-STAT DELTAS: {stats={KEY=value, ...}} only. Layered ON TOP of
--      desc_parser output by items_merged.lookup(). Use for items whose
--      tooltip text omits stats (REMA mythics show bare DMG/Delay; relics
--      show base value with afterglow doubling the real value; "All magic
--      skills +N" fans out per-skill).
--
--   3. AUGMENT-CAPE PATHS: {slots, stats={}, aug_slots={...}}. The augments
--      are parsed at scan time via lib/stat_overlay, so the base stats are
--      empty here.
--
-- Schema: { ['item name lower'] = { stats = { KEY = value, ... }, ... } }
--
-- PERCENT-STAT CONVENTION (matches desc_parser output):
--   HASTE, FC, QM, SNAPSHOT, RAPID_SHOT,
--   DA, TA, QA, CRIT_RATE, CRIT_DMG,
--   DT, PDT, MDT, BDT, WSD, CURE_POT, CURE_POT_II,
--   MB_DMG, MB_BONUS, MOVE_SPEED, ENMITY
--   --> stored as floats (0.05 = 5%).
-- INTEGER STATS: everything else — STR, ACC, MEVA, REFRESH, REGEN, all
--   *_SKILL bonuses, and SUBTLE_BLOW.
-- Note: STP / SAVE_TP — desc_parser emits flat integers (per tooltip).
--   LSB-sourced entries below store STP as a FRACTION (lsb bug; values like
--   STP=0.11 mean "+11 STP" not "+11%"). Solver treats them as the same axis
--   so the magnitudes balance out for relative ranking.

local M = {}

-- ═══════════════════════════════════════════════════════════════════════════
-- WEAPONS — main/sub
-- ═══════════════════════════════════════════════════════════════════════════

M['naegling']    = { slots = {'main','sub'}, stats = { ACC=40, ATT=30, DEX=15, INT=16, MAB=16, MACC=40, MDMG=217, MND=17 } }
M['tauret']      = { slots = {'main','sub'}, stats = { ACC=40, ATT=30, DEX=15, INT=15, MAB=16, MACC=40, MDMG=217, MND=15 } }
M['aeneas']      = { slots = {'main','sub'}, stats = { MDMG=155, STP=0.1 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- MYTHIC WEAPONS — completely bare desc text (DMG/Delay only).
-- Numbers from BG-Wiki Mythic-99 entries. Stats here MERGE with desc_parser.
-- ═══════════════════════════════════════════════════════════════════════════

M['almace']         = { stats = { DEX=50 } }                      -- RDM/PLD sword
M['caladbolg']      = { stats = { VIT=50 } }                      -- DRK GS
M['farsha']         = { stats = { MND=35, STR=35 } }              -- BST axe
M['gambanteinn']    = { stats = { HP=135, MP=135 } }              -- SMN/BLM staff
M['hvergelmir']     = { stats = { FC=0.50, MP=230 } }             -- BLM staff
M['kannagi']        = { stats = { AGI=50 } }                      -- NIN katana
M['laevateinn']     = { stats = { ACC=30, MAB=70, MACC=30 } }     -- SCH club
M['redemption']     = { stats = { MND=35, STR=35 } }              -- DRK scythe
M['rhongomiant']    = { stats = { VIT=50 } }                      -- DRG polearm
M['tupsimati']      = { stats = { ACC=40, MAB=50, MACC=40 } }     -- SCH staff
M['twashtar']       = { stats = { DEX=50 } }                      -- DNC dagger
M['yagrush']        = { stats = { MACC=40 } }                     -- WHM club — flagship!
M['ukonvasara']     = { stats = { STR=50 } }                      -- WAR axe

-- ═══════════════════════════════════════════════════════════════════════════
-- MYTHIC RANGED — bare desc, big hidden stats
-- ═══════════════════════════════════════════════════════════════════════════

M['armageddon']     = { stats = { AGI=40 } }                      -- COR gun (desc=10, lsb=50)
M['gandiva']        = { stats = { DEX=30 } }                      -- RNG bow (desc=20, lsb=50)

-- ═══════════════════════════════════════════════════════════════════════════
-- RELIC / EMPYREAN AFTERMATH / AFTERGLOW DELTAS
-- Tooltip shows the *base* number; the override is the AFTERGLOW DELTA so
-- desc_parser's base + this delta = the real value.
-- ═══════════════════════════════════════════════════════════════════════════

M['apocalypse']     = { stats = { ACC=25 } }                      -- DRK scythe (desc=35, lsb=60)
M['bravura']        = { stats = { ACC=25 } }                      -- WAR great axe (desc=35, lsb=60)
M['claustrum']      = { stats = { ACC=20 } }                      -- BLM staff (desc=40, lsb=60)
M['excalibur']      = { stats = { ATT=20 } }                      -- PLD sword (desc=40, lsb=60)
M['gungnir']        = { stats = { ACC=40 } }                      -- DRG polearm (desc=20, lsb=60)
M['guttler']        = { stats = { ATT=25 } }                      -- BST axe
M['kikoku']         = { stats = { ATT=30 } }                      -- NIN katana
M['mandau']         = { stats = { ATT=40 } }                      -- THF dagger (desc=20, lsb=60)
M['mjollnir']       = { stats = { ATT=25 } }                      -- WHM hammer
M['ragnarok']       = { stats = { ACC=25, CRIT_RATE=0.14 } }      -- DRK GS
M['spharai']        = { stats = { ATT=40 } }                      -- MNK H2H (desc=20, lsb=60)
M['verethragna']    = { stats = { STR=40 } }                      -- MNK H2H (desc=10, lsb=50)

-- Empyrean Relic ranged delta
M['annihilator']    = { stats = { RACC=25, RATT=20 } }            -- RNG gun (desc=35/25, lsb=60/45)
M['yoichinoyumi']   = { stats = { RACC=20, RATT=15 } }            -- RNG bow (desc=40/30, lsb=60/45)

-- Empyrean melee deltas
M['liberator']      = { stats = { MACC=25 } }                     -- DRK scythe (desc=25, lsb=50)
M['twilight knife'] = { stats = { QA=0.10 } }                     -- THF dagger (no QA in desc)
M['carnwenhan']     = { stats = { MACC=20 } }                     -- BRD club (desc=20, lsb=40)
M['nagi']           = { stats = { ENMITY=0.15, MACC=15 } }        -- NIN tank

-- ═══════════════════════════════════════════════════════════════════════════
-- AEONIC / ARTIFACT items with prose-only hidden bonuses
-- ═══════════════════════════════════════════════════════════════════════════

M['castigation']    = { stats = { ATT=10, DA=0.03, MAB=10, REFRESH=3, REGEN=3, TA=0.03 } } -- DRK AF GS
M['jushimatsu']     = { stats = { ATT=10, DA=0.03, DEX=12, MAB=10, REFRESH=3, REGEN=3, TA=0.03 } }
M['tunglmyrkvi']    = { stats = { ATT=10, DA=0.03, MAB=10, REFRESH=3, REGEN=3, TA=0.03 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- MULTI-SKILL ITEMS — "All magic skills +N" in tooltip fans out per-skill.
-- ═══════════════════════════════════════════════════════════════════════════

M['stikini ring']     = { slots = {'ring1','ring2'}, stats = {
  BLUE_SKILL=5, DARK_SKILL=5, DIVINE_SKILL=5, ELEMENTAL_SKILL=5,
  ENFEEBLE_SKILL=5, ENHANCE_SKILL=5, HEALING_SKILL=5,
  NINJUTSU_SKILL=5, SINGING_SKILL=5, STRING_SKILL=5,
  SUMMON_SKILL=5, WIND_SKILL=5,
} }

M['stikini ring +1']  = { slots = {'ring1','ring2'}, stats = {
  BLUE_SKILL=8, DARK_SKILL=8, DIVINE_SKILL=8, ELEMENTAL_SKILL=8,
  ENFEEBLE_SKILL=8, ENHANCE_SKILL=8, HEALING_SKILL=8,
  NINJUTSU_SKILL=8, SINGING_SKILL=8, STRING_SKILL=8,
  SUMMON_SKILL=8, WIND_SKILL=8,
} }

M["incanter's torque"] = { slots = {'neck'}, stats = {
  BLUE_SKILL=10, DARK_SKILL=10, DIVINE_SKILL=10, ELEMENTAL_SKILL=10,
  ENFEEBLE_SKILL=10, ENHANCE_SKILL=10, HEALING_SKILL=10, SUMMON_SKILL=10,
} }

M['inyanga dastanas']    = { slots = {'hands'}, stats = {
  BLUE_SKILL=15, DARK_SKILL=15, DIVINE_SKILL=15, ELEMENTAL_SKILL=15,
  ENFEEBLE_SKILL=15, ENHANCE_SKILL=15, HEALING_SKILL=15,
  NINJUTSU_SKILL=15, SINGING_SKILL=15, STRING_SKILL=15,
  SUMMON_SKILL=15, WIND_SKILL=15,
} }

-- ═══════════════════════════════════════════════════════════════════════════
-- DIVINE_SKILL items
-- ═══════════════════════════════════════════════════════════════════════════

M['hauteclaire']           = { stats = { DIVINE_SKILL=8 } }
M['holy wand']             = { stats = { DIVINE_SKILL=4 } }
M['holy wand +1']          = { stats = { DIVINE_SKILL=5 } }
M['honorbound']            = { stats = { DIVINE_SKILL=7, HP=20 } }
M["mes'yohi rod"]          = { stats = { DIVINE_SKILL=10 } }
M["neptune's staff"]       = { stats = { DIVINE_SKILL=10 } }
M['sacred wand']           = { stats = { DIVINE_SKILL=4 } }
M['sealed mace']           = { stats = { DIVINE_SKILL=1 } }
M["skirnir's wand"]        = { stats = { DIVINE_SKILL=3 } }
M['water staff']           = { stats = { DIVINE_SKILL=10 } }
M['divinus grip']          = { stats = { DIVINE_SKILL=3 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- PROSE-ONLY EFFECTS — "Adds Regen/Refresh", "Enhances X" — desc has no number.
-- ═══════════════════════════════════════════════════════════════════════════

M['gram']                  = { stats = { REFRESH=1 } }
M['flanged mace']          = { stats = { REGEN=1 } }
M['flanged mace +1']       = { stats = { REGEN=1 } }
M['bloom buckler']         = { stats = { REGEN=1 } }
M['oneiros grip']          = { stats = { REGEN=1 } }
M['blood mask']            = { stats = { REGEN=1 } }
M['crimson mask']          = { stats = { REGEN=1 } }
M["caller's horn +1"]      = { stats = { REFRESH=1 } }
M["caller's horn +2"]      = { stats = { REFRESH=2 } }
M['black cloak']           = { stats = { REFRESH=1 } }
M['bokwus robe']           = { stats = { REFRESH=2, ACC=17 } }
M["academic's gown"]       = { stats = { REFRESH=2 } }

M['hochomasamune']         = { stats = { FC=0.10 } }
M['isador']                = { stats = { FC=0.05 } }
M['sortilege scythe']      = { stats = { FC=0.10 } }
M['vivid strap']           = { stats = { FC=0.01 } }
M['vivid strap +1']        = { stats = { FC=0.01 } }
M['winged wand']           = { stats = { FC=0.02 } }
M['chelona boots']         = { stats = { FC=0.04 } }
M['chelona boots +1']      = { stats = { FC=0.05 } }

M['auric dagger']          = { stats = { DW=0.05 } }
M['uguisu']                = { stats = { DW=0.03 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- TRIAL OF THE MAGIANS WEAPONS — Latent HP+20 always-on bonus
-- ═══════════════════════════════════════════════════════════════════════════

M['axe of trials']         = { stats = { HP=20 } }
M['club of trials']        = { stats = { HP=10 } }
M['dagger of trials']      = { stats = { HP=20 } }
M['knuckles of trials']    = { stats = { HP=20 } }
M['kodachi of trials']     = { stats = { HP=20 } }
M['pick of trials']        = { stats = { HP=20 } }
M['pole of trials']        = { stats = { HP=10 } }
M['sapara of trials']      = { stats = { HP=20 } }
M['scythe of trials']      = { stats = { HP=20 } }
M['spear of trials']       = { stats = { HP=20 } }
M['sword of trials']       = { stats = { HP=20 } }
M['tachi of trials']       = { stats = { HP=20 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- EARRINGS
-- ═══════════════════════════════════════════════════════════════════════════

M['telos earring']         = { slots = {'ear1','ear2'}, stats = { ACC=10, ATT=10, RACC=10, RATT=10, DA=0.01, STP=0.05 }, unique = true }
M['moonshade earring']     = { slots = {'ear1','ear2'}, stats = { HP=25, MP=25 }, aug_slots = {'TP Bonus +250', 'Mag Damage path', 'Crit Rate path', 'Attack path'}, unique = true }
M['cessance earring']      = { slots = {'ear1','ear2'}, stats = { ACC=6, DA=0.03, STP=0.03 }, unique = true }
M['sherida earring']       = { slots = {'ear1','ear2'}, stats = { STR=5, DEX=5, DA=0.05, STP=0.05, SUBTLE_BLOW=5 }, unique = true }
M['friomisi earring']      = { slots = {'ear1','ear2'}, stats = { MAB=10, ENMITY=0.02 }, unique = true }
M['crepuscular earring']   = { slots = {'ear1','ear2'}, stats = { ACC=10, RACC=10, MACC=10, STP=0.05 }, unique = true }
M["dignitary's earring"]   = { slots = {'ear1','ear2'}, stats = { ACC=10, MACC=10, SUBTLE_BLOW=5, STP=0.03 }, unique = true }
M['mache earring +1']      = { slots = {'ear1','ear2'}, stats = { DEX=8, ACC=10, DA=0.02 }, unique = true }
M['eabani earring']        = { slots = {'ear1','ear2'}, stats = { HP=45, EVA=15, MEVA=8, DW=0.04 }, unique = true }
M['hearty earring']        = { slots = {'ear1','ear2'}, stats = {}, unique = true }
M['etiolation earring']    = { slots = {'ear1','ear2'}, stats = { HP=50, MP=50, FC=0.01, MDT=-0.03 }, unique = true }
M['genmei earring']        = { slots = {'ear1','ear2'}, stats = { VIT=2, PDT=-0.02 }, unique = true }
M['odnowa earring +1']     = { slots = {'ear1','ear2'}, stats = { STR=3, VIT=3, MDT=-0.02 }, unique = true }
M['tati earring']          = { slots = {'ear1','ear2'}, stats = { ACC=5, ATT=15, EVA=-7 }, unique = true }
M['tuisto earring']        = { slots = {'ear1','ear2'}, stats = { VIT=10 }, unique = true }
M['loquac. earring']       = { slots = {'ear1','ear2'}, stats = { MP=30, FC=0.02 }, unique = true }
M['halasz earring']        = { slots = {'ear1','ear2'}, stats = { MP=45, ENMITY=-0.03 }, unique = true }
M['hermetic earring']      = { slots = {'ear1','ear2'}, stats = { MACC=7, MAB=3 }, unique = true }
M['bloodgem earring']      = { slots = {'ear1','ear2'}, stats = { HP=35, MP=15 }, unique = true }
M['malignance earring']    = { slots = {'ear1','ear2'}, stats = { ACC=10, MACC=10, HASTE=0.02, FC=0.02, DT=-0.02 }, unique = true }
M['forte earring']         = { slots = {'ear1','ear2'}, stats = { ENHANCE_SKILL=15, ENFEEBLE_SKILL=10 }, unique = true }
M['suppanomimi']           = { slots = {'ear1','ear2'}, stats = { AGI=2, DW=0.05 }, unique = true }
M['brutal earring']        = { slots = {'ear1','ear2'}, stats = { DA=0.05, STP=0.01 }, unique = true }

-- ═══════════════════════════════════════════════════════════════════════════
-- Lanun +3 (COR JSE)
-- ═══════════════════════════════════════════════════════════════════════════

M['lanun tricorne +3']     = { slots = {'head'}, stats = { HP=80, STR=35, DEX=29, VIT=22, AGI=41, INT=25, MND=25, CHR=26, RACC=37, RATT=87, MACC=37, EVA=64, MEVA=73, HASTE=0.08 } }
M['lanun frac +3']         = { slots = {'body'}, stats = { HP=79, MP=64, STR=37, DEX=39, VIT=31, AGI=43, INT=36, MND=33, CHR=33, ACC=49, RATT=83, MACC=40, MAB=61, EVA=69, MEVA=84, PDT=-0.06, HASTE=0.04 } }
M['lanun gants +3']        = { slots = {'hands'}, stats = { HP=65, STR=26, DEX=45, VIT=39, AGI=22, INT=22, MND=40, CHR=27, RACC=44, RATT=76, MACC=38, EVA=44, MEVA=57, HASTE=0.05, SNAPSHOT=0.13 } }
M['lanun culottes +3']     = { slots = {'legs'}, stats = { HP=90, MP=43, STR=42, VIT=24, AGI=36, INT=40, MND=27, CHR=21, ATT=78, RACC=46, RATT=78, MACC=39, EVA=72, MEVA=89, HASTE=0.06, SNAPSHOT=0.10 } }
M['lanun bottes +3']       = { slots = {'feet'}, stats = { HP=58, STR=22, DEX=34, VIT=20, AGI=49, INT=19, MND=22, CHR=40, ACC=43, RATT=61, MACC=36, EVA=92, MEVA=89, MAB=55, HASTE=0.04, WSD=0.10, PDT=-0.06 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- Hashishin +3 (BLU JSE)
-- ═══════════════════════════════════════════════════════════════════════════

M['hashishin kavuk +3']    = { slots = {'head'}, stats = { HP=66, MP=65, STR=28, DEX=29, VIT=28, AGI=28, INT=34, MND=35, CHR=30, ACC=61, ATT=61, MACC=61, MAB=51, EVA=88, MEVA=125, HASTE=0.08, WSD=0.12 } }
M['hashishin mintan +3']   = { slots = {'body'}, stats = { HP=87, MP=91, STR=34, DEX=34, VIT=30, AGI=30, INT=45, MND=45, CHR=35, ACC=64, ATT=64, MACC=64, MAB=54, EVA=91, MEVA=136, HASTE=0.04, REFRESH=4, DT=-0.13 } }
M['hashishin bazu. +3']    = { slots = {'hands'}, stats = { HP=55, MP=47, STR=16, DEX=43, VIT=39, AGI=15, INT=33, MND=50, CHR=29, ACC=62, ATT=62, MACC=62, MAB=57, EVA=74, MEVA=87, HASTE=0.03, ENMITY=-0.06, DT=-0.10 } }
M['hashishin tayt +3']     = { slots = {'legs'}, stats = { HP=75, MP=62, STR=42, DEX=20, VIT=20, AGI=30, INT=48, MND=43, CHR=30, ACC=63, ATT=63, MACC=63, MAB=53, EVA=77, MEVA=162, BLUE_SKILL=33, HASTE=0.05, DT=-0.12 } }
M['hashishin basmak +3']   = { slots = {'feet'}, stats = { HP=45, MP=47, STR=22, DEX=30, VIT=22, AGI=43, INT=39, MND=32, CHR=43, ACC=60, ATT=60, MACC=60, MAB=55, EVA=110, MEVA=157, HASTE=0.03, ENMITY=-0.10, MB_DMG=0.15 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- Mummu +2 (THF/COR Empyrean)
-- ═══════════════════════════════════════════════════════════════════════════

M['mummu bonnet +2']       = { slots = {'head'}, stats = { HP=37, MP=20, STR=20, DEX=39, VIT=16, AGI=34, INT=15, MND=14, CHR=17, ACC=44, RACC=44, MACC=44, CRIT_RATE=0.05, EVA=63, MEVA=75, HASTE=0.08 } }
M['mummu jacket +2']       = { slots = {'body'}, stats = { HP=60, MP=35, STR=28, DEX=48, VIT=24, AGI=44, INT=21, MND=20, CHR=24, ACC=46, RACC=46, MACC=46, EVA=69, MEVA=80, HASTE=0.04, STP=0.06, CRIT_RATE=0.09 } }
M['mummu wrists +2']       = { slots = {'hands'}, stats = { HP=45, MP=15, STR=16, DEX=53, VIT=30, AGI=22, INT=14, MND=26, CHR=21, ACC=43, RACC=43, MACC=43, EVA=49, MEVA=43, DA=0.06, CRIT_RATE=0.06, HASTE=0.05 } }
M['mummu kecks +2']        = { slots = {'legs'}, stats = { HP=52, MP=25, STR=33, DEX=11, VIT=16, AGI=45, INT=29, MND=15, CHR=12, DT=-0.05 } }
M['mummu gamash. +2']      = { slots = {'feet'}, stats = { HP=30, MP=10, STR=16, DEX=37, VIT=10, AGI=57, MND=11, CHR=29, ACC=42, RACC=42, MACC=42, EVA=88, MEVA=107, HASTE=0.04, SUBTLE_BLOW=9, CRIT_RATE=0.05 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- Adhemar +1 (DEX-mod multi-job)
-- ═══════════════════════════════════════════════════════════════════════════

M['adhemar bonnet +1']     = { slots = {'head'}, stats = { HP=41, STR=19, DEX=21, VIT=15, AGI=19, INT=14, MND=14, CHR=14, ATT=36, RATT=36, EVA=49, MEVA=59, HASTE=0.08, TA=0.04, SUBTLE_BLOW=8, CRIT_DMG=0.06 } }
M['adhemar jacket +1']     = { slots = {'body'}, stats = { HP=63, STR=26, DEX=33, VIT=23, AGI=29, INT=20, MND=20, CHR=20, ACC=35, ATT=35, RACC=35, RATT=35, EVA=55, MEVA=69, HASTE=0.04, TA=0.04, ENMITY=-0.08, DW=0.06 } }
M['adhemar wrist. +1']     = { slots = {'hands'}, stats = { HP=22, STR=15, DEX=44, VIT=29, AGI=7, INT=12, MND=30, CHR=17, ACC=32, RACC=32, EVA=36, MEVA=43, HASTE=0.05, TA=0.04, STP=0.07 } }
M['adhemar kecks +1']      = { slots = {'legs'}, stats = { HP=41, STR=32, VIT=15, AGI=30, INT=28, MND=16, CHR=8, ACC=34, RACC=34, EVA=41, MEVA=75, HASTE=0.06, SNAPSHOT=0.10, STP=0.08 } }
M['adhe. gamashes +1']     = { slots = {'feet'}, stats = { HP=11, STR=15, DEX=23, VIT=8, AGI=42, MND=11, CHR=25, ATT=34, RATT=34, MAB=35, EVA=74, MEVA=75, HASTE=0.04, CRIT_RATE=0.04 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- Carmine +1 (multi-purpose)
-- ═══════════════════════════════════════════════════════════════════════════

M['carmine mask +1']       = { slots = {'head'}, stats = { HP=38, STR=25, DEX=25, VIT=25, AGI=21, INT=26, MND=21, CHR=21, ACC=38, MACC=38, EVA=36, MEVA=53, ENHANCE_SKILL=11, ENFEEBLE_SKILL=11, HASTE=0.08, FC=0.10 } }
M['carmine scale mail +1'] = { slots = {'body'}, stats = { HP=96, MP=35, STR=29, DEX=28, VIT=25, AGI=23, INT=26, MND=26, CHR=26, MACC=38, MAB=30, EVA=44, MEVA=64, ELEMENTAL_SKILL=16, DARK_SKILL=16, HASTE=0.04, MDT=-0.04 } }
M['carmine fin. ga. +1']   = { slots = {'hands'}, stats = { HP=27, STR=10, DEX=33, VIT=32, AGI=12, INT=14, MND=32, CHR=23, RATT=38, EVA=22, MEVA=43, MAB=30, HASTE=0.05, RAPID_SHOT=0.11, SNAPSHOT=0.08 } }
M['carmine cuisses +1']    = { slots = {'legs'}, stats = { HP=50, STR=30, VIT=17, AGI=17, INT=29, MND=16, CHR=16, ACC=35, ATT=35, EVA=27, MEVA=80, HEALING_SKILL=18, ENHANCE_SKILL=18, MOVE_SPEED=0.18, HASTE=0.06 } }
M['carmine greaves +1']    = { slots = {'feet'}, stats = { HP=15, STR=14, DEX=16, VIT=15, AGI=33, MND=11, CHR=28, EVA=52, MEVA=80, HASTE=0.04, DA=0.04, FC=0.08, STP=0.08, CONSERVE_MP=8 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- Meghanada +2 (RNG/COR Empyrean)
-- ═══════════════════════════════════════════════════════════════════════════

M['meghanada visor +2']    = { slots = {'head'}, stats = { HP=25, STR=27, DEX=33, VIT=15, AGI=31, INT=12, MND=22, CHR=23, ACC=48, ATT=44, RACC=48, RATT=44, EVA=49, MEVA=53, HASTE=0.04, PDT=-0.05 } }
M['meg. cuirie +2']        = { slots = {'body'}, stats = { HP=40, STR=34, DEX=45, VIT=23, AGI=41, INT=19, MND=28, CHR=29, ACC=50, ATT=46, RACC=50, RATT=46, EVA=55, MEVA=64, HASTE=0.02, CRIT_DMG=0.06, PDT=-0.08 } }
M['meg. gloves +2']        = { slots = {'hands'}, stats = { HP=30, STR=23, DEX=50, VIT=29, AGI=19, INT=11, MND=34, CHR=27, ACC=47, ATT=43, RACC=47, RATT=43, EVA=36, MEVA=37, HASTE=0.04, WSD=0.07, PDT=-0.04 } }
M['meg. chausses +1']      = { slots = {'legs'}, stats = { HP=35, STR=37, VIT=15, AGI=39, INT=26, MND=20, CHR=15, ACC=43, ATT=39, RACC=43, RATT=39, EVA=41, MEVA=69, PDT=-0.05, HASTE=0.04, TA=0.04 } }
M['meg. jam. +2']          = { slots = {'feet'}, stats = { HP=20, STR=23, DEX=34, VIT=8, AGI=54, MND=19, CHR=34, ACC=46, ATT=42, RACC=46, RATT=42, EVA=74, MEVA=69, HASTE=0.02, SNAPSHOT=0.10, PDT=-0.03 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- RINGS
-- ═══════════════════════════════════════════════════════════════════════════

M['karieyh ring']          = { slots = {'ring1','ring2'}, stats = { WS_ACC=5, WSD=0.03 }, unique = true }
M["cornelia's ring"]       = { slots = {'ring1','ring2'}, stats = { WS_ACC=20, WSD=0.10 }, unique = true }
M["epaminondas's ring"]    = { slots = {'ring1','ring2'}, stats = { STP=-0.10, WSD=0.05 }, unique = true }
M['apate ring']            = { slots = {'ring1','ring2'}, stats = { STR=6, DEX=6, AGI=6, STP=0.03, SUBTLE_BLOW=5 }, unique = true }
M['beithir ring']          = { slots = {'ring1','ring2'}, stats = { STR=3, DEX=3, VIT=3, AGI=3, WSD=0.02 }, unique = true }
M["ephramad's ring"]       = { slots = {'ring1','ring2'}, stats = { STR=10, DEX=10, AGI=10, ACC=20, ATT=20, RACC=20, RATT=20 }, unique = true }
M['sroda ring']            = { slots = {'ring1','ring2'}, stats = { STR=15, DEX=-20 }, unique = true }
M['metamor. ring +1']      = { slots = {'ring1','ring2'}, stats = { INT=6, MND=6, CHR=6 }, unique = true }

M['petrov ring']           = { slots = {'ring1','ring2'}, stats = { AGI=3, DA=0.01, DEX=3, ENMITY=0.04, STP=0.05, STR=3, VIT=3 } }
M['hetairoi ring']         = { slots = {'ring1','ring2'}, stats = { CRIT_RATE=0.01, TA=0.02 } }
M['chirich ring +1']       = { slots = {'ring1','ring2'}, stats = { ACC=10, REGEN=2, STP=0.06, SUBTLE_BLOW=10 } }
M['defending ring']        = { slots = {'ring1','ring2'}, stats = { DT=-0.1 } }
M['niqmaddu ring']         = { slots = {'ring1','ring2'}, stats = { DEX=10, QA=0.03, STR=10, VIT=10 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- Subs / Trinkets
-- ═══════════════════════════════════════════════════════════════════════════

M['aurgelmir orb +1']      = { slots = {'sub'}, stats = { STR=7, DEX=7, VIT=7, ATT=10, STP=0.05 } }
M['crepuscular pebble']    = { slots = {'sub'}, stats = { STR=3, VIT=3, DT=-0.03 } }
M['yamarang']              = { slots = {'sub'}, stats = { ACC=15, MACC=15, EVA=15, MEVA=15, STP=0.03 } }
M['seething bomblet +1']   = { slots = {'sub'}, stats = { ACC=13, ATT=13, MAB=7 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- COR Ammo
-- ═══════════════════════════════════════════════════════════════════════════

M['living bullet']     = { slots = {'ammo'}, stats = { RACC=15, RATT=15 } }
M['fullmetal bullet']  = { slots = {'ammo'}, stats = { RACC=20, RATT=20 } }
M['hauksbok bullet']   = { slots = {'ammo'}, stats = { RACC=30, RATT=30, AGI=8 } }
M['chrono bullet']     = { slots = {'ammo'}, stats = { RATT=18, MDMG=20, AGI=5 } }
M['orichalc. bullet']  = { slots = {'ammo'}, stats = { RACC=15, RATT=20 } }
M['trump card']        = { slots = {'ammo'}, stats = { RACC=15, MAB=4 } }
M['p. cor card']       = { slots = {'ammo'}, stats = { RACC=10, MAB=8 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- JSE Ambuscade capes (augment-only; stats overlay at scan time)
-- ═══════════════════════════════════════════════════════════════════════════

M["rosmerta's cape"]  = { slots = {'back'}, stats = {}, aug_slots = { 'STR/DEX path', 'ACC/ATT/DA path', 'WSD/MND path' } }
M["camulus's mantle"] = { slots = {'back'}, stats = {}, aug_slots = { 'AGI/RACC/RATT path', 'AGI/MACC/MDMG path', 'WSD/Snapshot path' } }

-- ═══════════════════════════════════════════════════════════════════════════
-- HEAD / BODY / HANDS / LEGS / FEET — Malignance + misc non-curated items
-- (mirrored from LSB so tests can rely on these without a windower env).
-- ═══════════════════════════════════════════════════════════════════════════

M['malignance chapeau']    = { slots = {'head'}, stats = { ACC=50, AGI=33, BDT=-0.06, CHR=17, DEF=121, DEX=40, HASTE=0.06, HP=45, INT=25, MACC=50, MDEF=5, MEVA=123, MND=16, MP=25, PDT=-0.06, RACC=50, STP=0.08, STR=11, VIT=19 } }
M['malignance tabard']     = { slots = {'body'}, stats = { ACC=50, AGI=42, BDT=-0.09, CHR=24, DEF=143, DEX=49, HASTE=0.04, HP=68, INT=19, MACC=50, MDEF=8, MEVA=139, MND=25, MP=44, PDT=-0.09, RACC=50, STP=0.11, STR=19, VIT=25 } }
M['malignance gloves']     = { slots = {'hands'}, stats = { ACC=50, AGI=24, BDT=-0.05, CHR=21, DEF=108, DEX=56, HASTE=0.04, HP=57, INT=11, MACC=50, MDEF=4, MEVA=112, MND=42, MP=36, PDT=-0.05, RACC=50, STP=0.12, STR=25, VIT=32 } }
M['malignance tights']     = { slots = {'legs'}, stats = { ACC=50, AGI=42, BDT=-0.07, CHR=12, DEF=125, DEX=17, HASTE=0.09, HP=45, INT=26, MACC=50, MDEF=7, MEVA=150, MND=19, MP=29, PDT=-0.07, RACC=50, STP=0.1, STR=28, VIT=17 } }
M['malignance boots']      = { slots = {'feet'}, stats = { ACC=50, AGI=49, BDT=-0.07, CHR=40, DEF=88, DEX=40, HASTE=0.03, HP=34, INT=4, MACC=50, MDEF=7, MEVA=150, MND=15, MP=22, PDT=-0.07, RACC=50, STP=0.1, STR=6, VIT=12 } }

M['samnuha tights']        = { slots = {'legs'}, stats = { ACC=15, AGI=30, CHR=8, DEF=116, DEX=6, HASTE=0.06, HP=41, INT=28, MDEF=6, MEVA=75, MND=16, RACC=15, STP=0.07, STR=38, VIT=15 } }
M['herculean gloves']      = { slots = {'hands'}, stats = { ACC=12, AGI=8, BDT=-0.02, CHR=19, DEF=97, DEX=39, HASTE=0.05, HP=20, INT=14, MDEF=2, MEVA=43, MND=26, PDT=-0.02, RACC=12, STR=16, SUBTLE_BLOW=5, TA=0.02, VIT=30 } }
M['pixie hairpin +1']      = { slots = {'head'}, stats = { HP=-35, INT=27, MAB=28, MP=120 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- NECK
-- ═══════════════════════════════════════════════════════════════════════════

M['anu torque']            = { slots = {'neck'}, stats = { ATT=20, DEF=10, STP=0.07 } }
M['loricate torque +1']    = { slots = {'neck'}, stats = { DT=-0.06 } }

-- ═══════════════════════════════════════════════════════════════════════════
-- WAIST
-- ═══════════════════════════════════════════════════════════════════════════

M['tempus fugit']          = { slots = {'waist'}, stats = { HASTE=0.14 } }
M['windbuffet belt +1']    = { slots = {'waist'}, stats = { ACC=2, DEF=9, QA=0.02, TA=0.02 } }
M['reiki yotai']           = { slots = {'waist'}, stats = { ACC=10, DEF=10, DW=0.07, ENMITY=-0.02, RACC=10, STP=0.04 } }
M['k. kachina belt +1']    = { slots = {'waist'}, stats = { AGI=8, CRIT_RATE=0.05, DEF=17, MACC=20, RACC=20 } }
M['sailfi belt +1']        = { slots = {'waist'}, stats = { HASTE=0.09, TA=0.02 } }

-- ── Lookup helpers ──────────────────────────────────────────────────────────

function M.lookup(name)
  if not name then return nil end
  return M[name:lower()]
end

return M
