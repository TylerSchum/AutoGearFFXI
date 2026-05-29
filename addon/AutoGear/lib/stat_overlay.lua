-- stat_overlay.lua — parse augment strings into stat deltas.
--
-- Augment strings from extdata look like:
--   'Accuracy+25'
--   '"Triple Atk."+3'
--   'Pet: STR+10 Pet: DEX+10'
--   '"Mag.Atk.Bns."+25'
--   'Mag. Acc+20 /Mag. Dmg.+20'    <- slash-separated multi-stat
--   'Weapon skill damage +10%'      <- trailing %
--   'Accuracy+20 Attack+20'         <- space-separated multi-stat
--
-- We pattern-match the common forms and emit { stat_key = value } deltas.
-- The emitter NEVER reconstructs strings from these — it writes the original
-- augment strings verbatim. Parsing is for solver scoring only.

local M = {}

-- Map normalized label → AutoGear stat key. Lookup is case+punctuation
-- insensitive (see normalize_label below).
local LABEL_TO_STAT_RAW = {
  -- Base attributes
  ['str'] = 'STR',
  ['dex'] = 'DEX',
  ['vit'] = 'VIT',
  ['agi'] = 'AGI',
  ['int'] = 'INT',
  ['mnd'] = 'MND',
  ['chr'] = 'CHR',
  ['hp']  = 'HP',
  ['mp']  = 'MP',

  -- Accuracy / attack family
  ['accuracy']        = 'ACC',
  ['acc']             = 'ACC',
  ['attack']          = 'ATT',
  ['atk']             = 'ATT',
  ['ranged accuracy'] = 'RACC',
  ['rng acc']         = 'RACC',
  ['rangedacc']       = 'RACC',
  ['ranged attack']   = 'RATT',
  ['rng att']         = 'RATT',
  ['magic accuracy']  = 'MACC',
  ['magic acc']       = 'MACC',
  ['mag acc']         = 'MACC',
  ['magacc']          = 'MACC',
  ['magicacc']        = 'MACC',
  ['magic atk bns']     = 'MAB',
  ['mag atk bns']       = 'MAB',
  ['magatkbns']         = 'MAB',
  ['mab']               = 'MAB',
  ['magic atk bonus']   = 'MAB',
  ['magic attack bonus']= 'MAB',
  ['mag atk bonus']     = 'MAB',
  ['magic damage']    = 'MDMG',
  ['mag damage']      = 'MDMG',
  ['mag dmg']         = 'MDMG',
  ['magic def bonus'] = 'MDEF',

  -- Speed
  ['haste']         = 'HASTE',
  ['dual wield']    = 'DW',
  ['dw']            = 'DW',
  ['fast cast']     = 'FC',
  ['quick magic']   = 'QM',
  ['snapshot']      = 'SNAPSHOT',
  ['rapid shot']    = 'RAPID_SHOT',

  -- Multi-hit / crit
  ['double atk']     = 'DA',
  ['dbl atk']        = 'DA',
  ['double attack']  = 'DA',
  ['triple atk']     = 'TA',
  ['trpl atk']       = 'TA',
  ['triple attack']  = 'TA',
  ['quad atk']       = 'QA',
  ['quad attack']    = 'QA',
  ['crit hit rate']    = 'CRIT_RATE',
  ['crit rate']        = 'CRIT_RATE',
  ['critical hit rate']= 'CRIT_RATE',
  ['c hitrate']        = 'CRIT_RATE',  -- "C.HitRate+5" → "c hitrate" after normalize
  ['chitrate']         = 'CRIT_RATE',
  ['crit hit dmg']   = 'CRIT_DMG',
  ['crithitdmg']     = 'CRIT_DMG',
  ['crit dmg']       = 'CRIT_DMG',
  ['critical hit dmg']     = 'CRIT_DMG',
  ['critical hit damage']  = 'CRIT_DMG',
  -- Magic crit damage — schema has MAG_CRIT_DMG but per CRIT-1 tests we fold
  -- into CRIT_DMG until the solver/profile axis gains an independent
  -- MAG_CRIT_DMG entry. TODO: split when ready.
  ['mag crit hit dmg']      = 'CRIT_DMG',
  ['mag crit hit damage']   = 'CRIT_DMG',
  ['magic crit hit dmg']    = 'CRIT_DMG',
  ['magic crit hit damage'] = 'CRIT_DMG',

  -- Resource / TP
  ['store tp']     = 'STP',
  ['storetp']      = 'STP',
  ['save tp']      = 'SAVE_TP',
  ['savetp']       = 'SAVE_TP',
  ['subtle blow']  = 'SUBTLE_BLOW',
  ['subtle blow ii']= 'SUBTLE_BLOW_II',
  ['refresh']      = 'REFRESH',
  ['regen']        = 'REGEN',
  ['conserve mp']  = 'CONSERVE_MP',
  -- NOTE: "slow" augment lines (e.g. '"Slow"+10%') would conceptually be
  -- negative HASTE, but the sign would need special handling. Leave it
  -- unmapped for now — such lines parse to nothing (no harm done).

  -- Spell Interruption Rate Down (caster gear)
  ['spell interruption rate down'] = 'SIRD',
  ['spell interruption rate']      = 'SIRD',

  -- Defense family (description-form: "DEF:143", "Evasion+102")
  ['def']           = 'DEF',
  ['evasion']       = 'EVA',
  ['magic evasion'] = 'MEVA',
  ['mag evasion']   = 'MEVA',

  -- Magic skills (caster gear)
  ['enfeebling magic skill'] = 'ENFEEBLE_SKILL',
  ['enhancing magic skill']  = 'ENHANCE_SKILL',
  ['healing magic skill']    = 'HEALING_SKILL',
  ['elemental magic skill']  = 'ELEMENTAL_SKILL',
  ['dark magic skill']       = 'DARK_SKILL',
  -- TODO: split DIVINE_SKILL from DARK_SKILL once profile/solver schema gains
  -- a dedicated DIVINE_SKILL axis. For now fold so items still credit a skill.
  ['divine magic skill']     = 'DARK_SKILL',
  ['summoning magic skill']  = 'SUMMON_SKILL',
  ['blue magic skill']       = 'BLUE_SKILL',
  ['singing skill']          = 'SINGING_SKILL',
  ['string instrument skill']= 'STRING_SKILL',
  ['wind instrument skill']  = 'WIND_SKILL',
  -- Handbell is a string-instrument variant per spec. TODO: split if a real
  -- mechanical difference shows up.
  ['handbell skill']         = 'STRING_SKILL',
  ['ninjutsu skill']         = 'NINJUTSU_SKILL',
  ['geomancy skill']         = 'GEO_SKILL',

  -- Blood Pact delay (SMN) — maps to QM axis (quick magic family).
  ['blood pact ability delay']      = 'QM',
  ['b pact ability delay']          = 'QM',
  ['blood pact rage ability delay'] = 'QM',

  -- WS / spell
  ['weapon skill damage'] = 'WSD',
  ['wsd']                 = 'WSD',
  ['ws damage']           = 'WSD',
  ['cure potency']        = 'CURE_POT',
  ['cure potency ii']     = 'CURE_POT_II',
  ['magic burst dmg']     = 'MB_DMG',
  ['magic burst damage']  = 'MB_DMG',
  ['mag burst dmg']       = 'MB_DMG',
  -- Magic Burst Damage II — schema has MB_DMG_II but CRIT-1 tests accept
  -- either MB_DMG or MB_DMG_II; fold into MB_DMG to match current solver
  -- weights. TODO: split when profile schema gains MB_DMG_II.
  ['magic burst damage ii']= 'MB_DMG',
  ['magic burst dmg ii']   = 'MB_DMG',
  ['mag burst dmg ii']     = 'MB_DMG',
  ['magic burst bonus']   = 'MB_BONUS',

  -- Mitigation (FFXI: stored negative; "PDT -5%" → -0.05)
  ['phys dmg taken']  = 'PDT',
  ['physical damage taken'] = 'PDT',
  ['phys dmg taken-'] = 'PDT',
  ['mag dmg taken']   = 'MDT',
  ['magic damage taken'] = 'MDT',
  ['damage taken']    = 'DT',
  ['breath dmg taken']= 'BDT',

  -- Misc
  ['treasure hunter']= 'TH',
  ['th']             = 'TH',
  ['movement speed'] = 'MOVE_SPEED',
  ['enmity']         = 'ENMITY',

  -- TP Bonus (Moonshade augment) — special stat for WS gear
  ['tp bonus']       = 'TP_BONUS',

  -- Pet augments (BST/SMN/PUP). The "pet" prefix is stripped by the
  -- normalize_label colon-handling, then the residual label looks up here.
  -- Keys are listed in normalize-stripped form ("pet " + base label).
  ['pet attack']             = 'PET_ATK',
  ['pet atk']                = 'PET_ATK',
  ['pet magic attack bonus'] = 'PET_MAB',
  ['pet magic atk bonus']    = 'PET_MAB',
  ['pet magic atk bns']      = 'PET_MAB',
  ['pet mag atk bns']        = 'PET_MAB',
  ['pet mab']                = 'PET_MAB',
  ['pet haste']              = 'PET_HASTE',
}

-- Stats stored as floats in items DB but printed as integer-percent in augments.
-- NOTE: Store TP / Save TP / Subtle Blow are FLAT integer stats, not percents
-- (despite some sources showing a "%" suffix). Keep them OUT of this list.
local PERCENT_STATS = {
  HASTE=true, MAGIC_HASTE=true, JA_HASTE=true,
  DW=true, FC=true, QM=true,
  DA=true, TA=true, QA=true,
  CRIT_RATE=true, CRIT_DMG=true, MAG_CRIT_DMG=true,
  DT=true, PDT=true, MDT=true, BDT=true,
  WSD=true, CURE_POT=true, CURE_POT_II=true,
  MB_DMG=true, MB_DMG_II=true, MB_BONUS=true,
  SNAPSHOT=true, RAPID_SHOT=true,
  MOVE_SPEED=true, ENMITY=true,
  PET_HASTE=true,
}

-- Build a lookup keyed on normalized label.
local LABEL_TO_STAT = {}
for k, v in pairs(LABEL_TO_STAT_RAW) do
  LABEL_TO_STAT[k] = v
end

-- Normalize a label fragment for lookup:
--   - lowercase
--   - strip quotes / leading/trailing whitespace / trailing periods
--   - collapse internal whitespace runs (incl. tabs) to single space
--   - drop "all" intra-word periods (Mag.Acc → magacc, Mag. Acc. → mag acc)
--     we try BOTH forms because the source data is inconsistent
--   - strip colons (so "Pet: Attack" → "pet attack" — BST/SMN/PUP augments)
local function normalize_label(s)
  if not s then return '' end
  s = s:lower():gsub('"', ''):gsub('^%s+', ''):gsub('%s+$', '')
  s = s:gsub('%s+', ' ')
  s = s:gsub(':', ' ')
  s = s:gsub('%.', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
  return s
end

-- Parse one stat token of the form "LABEL[space]+/-N[%]"
-- Returns stat_key, value (or nil, nil if unrecognized).
local function parse_token(token)
  local label, sign, num = token:match('^(.-)%s*([%+%-])(%d+)%s*%%?%s*$')
  if not label then return nil end
  local key = normalize_label(label)
  local stat = LABEL_TO_STAT[key]
  if not stat then return nil end
  local n = tonumber(sign..num)
  if PERCENT_STATS[stat] then n = n / 100 end
  return stat, n
end

-- Parse one augment string. Augments can be:
--   single:  "Accuracy+25"
--   space-multi: "Accuracy+20 Attack+20"
--   slash-multi: "Mag. Acc+20 /Mag. Dmg.+20"
--   compound:    "DEX+12 AGI+12 Accuracy+20"
--   percent:     "Weapon skill damage +10%"
function M.parse_aug(aug)
  if not aug or aug == '' or aug == 'none' then return {} end
  local out = {}

  -- Split on slash boundaries first.
  for slash_chunk in (aug..'/'):gmatch('([^/]+)/') do
    -- Then on space-separated tokens. Tokens are "Label+/-N" possibly with
    -- internal spaces (e.g. "Magic Acc+20"). We scan for sign+digits to
    -- locate token boundaries; everything between two such markers is one
    -- label+value.
    --
    -- Approach: find positions of `[+-]%d+%%?`. Each match is a value;
    -- the label is the text since the previous match.
    local last_end = 1
    local label_start = 1
    local positions = {}
    local s = slash_chunk
    local pos = 1
    while true do
      local i, j = s:find('[%+%-]%d+%%?', pos)
      if not i then break end
      positions[#positions+1] = { i = i, j = j }
      pos = j + 1
    end
    for idx, p in ipairs(positions) do
      local label = s:sub(label_start, p.i - 1)
      local value = s:sub(p.i, p.j)
      local token = label .. value
      local stat, n = parse_token(token)
      if stat and n then
        out[stat] = (out[stat] or 0) + n
      end
      label_start = p.j + 1
    end
  end

  return out
end

function M.overlay(base_stats, augments)
  local out = {}
  for k, v in pairs(base_stats or {}) do out[k] = v end
  for _, a in ipairs(augments or {}) do
    local delta = M.parse_aug(a)
    for k, v in pairs(delta) do out[k] = (out[k] or 0) + v end
  end
  return out
end

return M
