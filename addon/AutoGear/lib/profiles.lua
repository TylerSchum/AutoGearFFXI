-- profiles.lua — named profile registry + loader.
--
-- A profile is a (set_type, constraints, objective, locks, excludes) bundle.
-- Profiles compose: a user profile inherits a default and overrides fields.
--
-- ── Stat weighting theory ─────────────────────────────────────────────────
--
-- Weights are normalized around "1.0 = ~1% DPS gain per unit of the stat
-- after scaling" so different stats are comparable. AutoGear stats follow
-- the schema in data/stats.lua: percent stats stored as floats (0.04 = 4%).
--
-- Reference values (per 1% of stat, melee TP context, attack-capped):
--   HASTE          ≈ 1.0  (until 25% gear cap → 0)
--   DA / TA / QA   ≈ 1.0  (each + chance ≈ +1% attacks)
--   STP            ≈ 0.5  (shapes hit count of WS, indirect TP value)
--   ATT            ≈ 0.05 (when uncapped; 0 above pdif cap)
--   ACC            constraint-only below cap; 0 in objective when capped
--   WSD            high in WS sets only (5+) since it's a 1:1 dmg mult
--   MAB / MDMG     high in magical WS / midcast (1.0-1.5)
--   MB_DMG         tagged-only (only matters mid-burst); 1.0-1.5
--   DT/PDT/MDT     -3.0 in idle/DT (each 1% = 1% less damage taken)
--   MEVA           0.05 (Magic Evasion in idle, mild)
--   REFRESH        5.0 (1 refresh ≈ 1 MP/tick → multi-pull mage value)
--   MOVE_SPEED     50  (rare; cap is 12% from gear)
--   FC             2.0  (until 80% cap)
--   QM             5.0  (each % is a chance to instant-cast)
--   SNAPSHOT       2.0  (1% = 1% faster RA ready)
--   RAPID_SHOT     1.5  (1% = 1% chance to halve recast)

local stats = require('data/stats')

local M = {}

local registry = {}
local loaded = false

-- Built-in defaults ─────────────────────────────────────────────────────────

local defaults = {

  -- ── Idle ────────────────────────────────────────────────────────────────
  -- Profiles have two weight tables:
  --   objective  — primary stats that justify equipping an item at all.
  --                An item must score > 0 against these to enter the pool.
  --   tiebreak   — small-weight stats used only to rank items already
  --                eligible. Prevents junk (Forban Cape +1 DEF=30) from
  --                winning slots where the only "value" is a tiebreak.
  ['idle.default'] = {
    set_type    = 'idle',
    constraints = {
      PDT        = { max = -0.50 },
      MDT        = { max = -0.50 },
      MOVE_SPEED = { max = 0.12 },
    },
    objective = {
      DT         = -3.0,
      PDT        = -1.5,
      MDT        = -1.5,
      MOVE_SPEED = 50.0,
      REFRESH    = 5.0,
      REGEN      = 1.0,
      MEVA       = 0.05,
    },
    tiebreak = {
      DEF = 0.005,
      HP  = 0.001,
      MP  = 0.001,
    },
  },

  ['dt.default'] = {
    set_type    = 'dt',
    constraints = {
      PDT = { max = -0.50 },
      MDT = { max = -0.50 },
    },
    objective = {
      DT      = -3.0,
      PDT     = -2.0,
      MDT     = -2.0,
      MEVA    = 0.05,
      REFRESH = 0.5,
    },
    tiebreak = {
      DEF = 0.005,
      HP  = 0.001,
    },
  },

  -- ── TP / engaged (default attack-capped) ────────────────────────────────
  -- HASTE in objective so it rewards filling toward cap.
  -- DA/TA/QA each 1% ≈ 1 weight. STP 0.5 (less direct, shapes WS cadence).
  -- WSD low because melee TP fires WS occasionally.
  -- ── TP / engaged (attack capped, default melee TP) ─────────────────────
  -- Treat HASTE / DA / TA / QA / STP as the primary objective.
  -- ACC/ATT are constraints (floor) — not objective weight, because
  -- linear stats stack into hundreds and would dominate everything else.
  ['tp.attack_capped'] = {
    set_type    = 'engaged',
    constraints = {
      HASTE = { max = 0.25 },
      ACC   = { min = 250 },
    },
    objective = {
      HASTE = 3.0,
      DA    = 1.0,
      TA    = 1.0,
      QA    = 1.0,
      STP   = 0.5,
      WSD   = 0.2,
    },
  },

  ['tp.high_acc'] = {
    set_type    = 'engaged',
    constraints = {
      HASTE = { max = 0.25 },
      ACC   = { min = 400 },
    },
    objective = {
      HASTE = 3.0,
      ACC   = 0.005,   -- tiny tiebreak when multi-hit ties
      DA    = 1.0,
      TA    = 1.0,
      STP   = 0.5,
    },
  },

  -- Highest accuracy tier ("AccMax"). Same offensive objective as high_acc
  -- but a much higher ACC floor for heavily-evasive / capped-DEF targets.
  ['tp.acc_max'] = {
    set_type    = 'engaged',
    constraints = {
      HASTE = { max = 0.25 },
      ACC   = { min = 550 },
    },
    objective = {
      HASTE = 3.0,
      ACC   = 0.005,   -- tiny tiebreak when multi-hit ties
      DA    = 1.0,
      TA    = 1.0,
      STP   = 0.5,
    },
  },

  -- Defensive hybrid engaged set. Keeps fighting (haste/multi-attack/acc
  -- floor like attack_capped) but GUARANTEES a survivability floor via a
  -- damage-taken constraint (PDT/MDT). Distinct from tp.attack_capped (no
  -- DT) and from dt.default (full mitigation, zero offense). The small
  -- negative DT/PDT objective weights bias toward DT gear among offensive
  -- ties without letting mitigation override the offensive picks.
  ['tp.hybrid'] = {
    set_type    = 'engaged',
    constraints = {
      HASTE = { max = 0.25 },
      ACC   = { min = 250 },
      PDT   = { max = -0.25 },   -- at least 25% phys damage taken reduction
      MDT   = { max = -0.10 },   -- at least 10% magic damage taken reduction
    },
    objective = {
      HASTE = 3.0,
      DA    = 1.0,
      TA    = 1.0,
      QA    = 1.0,
      STP   = 0.5,
      WSD   = 0.2,
      DT    = -0.5,   -- mild defensive bias among offensive ties
      PDT   = -0.3,
    },
  },

  -- Use this when attack is genuinely uncapped (low buff, low food).
  -- Most endgame players are above pdif cap so ATT is dead weight; this
  -- profile is for solo/no-food/early-content scenarios.
  ['tp.uncapped_atk'] = {
    set_type    = 'engaged',
    constraints = {
      HASTE = { max = 0.25 },
      ACC   = { min = 250 },
    },
    objective = {
      HASTE = 3.0,
      ATT   = 0.02,    -- below pdif cap; ~2% DPS per 100 atk
      DA    = 1.0,
      TA    = 1.0,
      STP   = 0.5,
    },
  },

  -- ── DW tiered TP profiles ───────────────────────────────────────────────
  -- For NIN/DNC/THF/BLU (and any main with /NIN or /DNC sub). The player
  -- toggles between these as incoming haste buffs change. DW objective
  -- weight scales INVERSE to the gear-DW need: when buffs cover it,
  -- multi-hit dominates.
  --
  -- DW={min=X} is the gear-DW floor for NIN (innate 35%). lib/dw resolves
  -- per-job innate at build time and rewrites the floor — a THF/NIN using
  -- 'tp.dw_no_march' ends up with 73-30-15 = 28% gear-DW target instead.

  ['tp.dw_no_march'] = {
    set_type    = 'engaged',
    constraints = { HASTE={max=0.25}, DW={min=0.38}, ACC={min=250} },
    objective   = { HASTE=3.0, DW=4.0, DA=0.6, TA=0.6, QA=0.6, STP=0.3, WSD=0.1 },
    tiebreak    = { ACC=0.005 },
  },

  ['tp.dw_march1'] = {
    set_type    = 'engaged',
    constraints = { HASTE={max=0.25}, DW={min=0.32}, ACC={min=250} },
    objective   = { HASTE=3.0, DW=2.5, DA=0.9, TA=0.9, QA=0.9, STP=0.4, WSD=0.15 },
    tiebreak    = { ACC=0.005 },
  },

  ['tp.dw_march2'] = {
    set_type    = 'engaged',
    constraints = { HASTE={max=0.25}, DW={min=0.22}, ACC={min=250} },
    objective   = { HASTE=3.0, DW=1.5, DA=1.0, TA=1.0, QA=1.0, STP=0.5, WSD=0.2 },
    tiebreak    = { ACC=0.005 },
  },

  ['tp.dw_capped'] = {
    -- Capped magic haste + JA haste. Multi-hit / STP are the DPS levers;
    -- DW overshoot is wasted, so DW weight is tiebreak-tier.
    set_type    = 'engaged',
    constraints = { HASTE={max=0.25}, DW={min=0.05}, ACC={min=250} },
    objective   = { HASTE=3.0, DW=0.5, DA=1.2, TA=1.2, QA=1.2, STP=0.6, WSD=0.25 },
    tiebreak    = { ACC=0.005 },
  },

  -- ── Fast Cast ───────────────────────────────────────────────────────────
  ['fc.default'] = {
    set_type    = 'precast_fc',
    constraints = {
      FC = { max = 0.80 },
    },
    objective = {
      FC = 2.0,
      QM = 5.0,
    },
  },

  -- ── Weapon Skill (physical, STR-mod, NON-crit) ─────────────────────────
  -- For Savage Blade, Upheaval, Ukko's Fury (no crit modifier), Vorpal Blade,
  -- King's Justice, Hexa Strike (mnd-mod), Resolution, Realmrazer, Quietus,
  -- Torcleaver, Insurgency, Cataclysm (magical actually). Most STR-modded
  -- physical WS fall here.
  ['ws.physical_str'] = {
    set_type    = 'precast_ws',
    constraints = {
      ACC = { min = 250 },
    },
    objective = {
      WSD     = 5.0,
      STR     = 0.02,
      ATT     = 0.02,
      WS_ATT  = 0.05,
    },
  },

  -- ── Weapon Skill (physical, STR-mod, CRIT-friendly) ────────────────────
  -- For Stardiver (DRG/SAM), Camlann's Torment, Rudra's Storm (STR/DEX),
  -- Mandalic Stab (DEX), Shark Bite, Mercy Stroke, Evisceration. Anything
  -- the engine applies +crit-rate to or that scales crits hard.
  ['ws.physical_str_crit'] = {
    set_type    = 'precast_ws',
    constraints = {
      ACC = { min = 250 },
    },
    objective = {
      WSD       = 5.0,
      STR       = 0.02,
      ATT       = 0.02,
      WS_ATT    = 0.05,
      CRIT_RATE = 1.0,
      CRIT_DMG  = 1.0,
    },
  },

  -- ── Weapon Skill (physical, DEX-mod, CRIT-friendly) ────────────────────
  -- For THF Rudra's Storm / Mandalic Stab / Evisceration, COR Last Stand,
  -- NIN Blade: Shun, BLU Sanguine Blade (mixed).
  ['ws.physical_dex_crit'] = {
    set_type    = 'precast_ws',
    constraints = {
      ACC = { min = 250 },
    },
    objective = {
      WSD       = 5.0,
      DEX       = 0.02,
      ATT       = 0.02,
      WS_ATT    = 0.05,
      CRIT_RATE = 1.0,
      CRIT_DMG  = 1.0,
    },
  },

  -- ── Weapon Skill (hybrid physical+magical: Sanguine Blade, Death Blossom) ─
  ['ws.physical_hybrid'] = {
    set_type    = 'precast_ws',
    constraints = {},
    objective = {
      WSD     = 5.0,
      MAB     = 1.0,
      MDMG    = 0.05,
      INT     = 0.02,
      STR     = 0.01,
      MACC    = 0.005,
    },
  },

  -- ── Weapon Skill (pure magical: Aeolian Edge, Leaden, Wildfire, Cataclysm) ─
  ['ws.magical'] = {
    set_type    = 'precast_ws',
    constraints = {},
    objective = {
      WSD     = 4.0,
      MAB     = 1.0,
      MDMG    = 0.05,
      INT     = 0.02,
      MACC    = 0.005,
      MB_DMG  = 1.0,
    },
  },

  -- ── Midcast: cure ───────────────────────────────────────────────────────
  ['midcast.cure'] = {
    set_type    = 'midcast',
    constraints = {
      CURE_POT    = { max = 0.50 },
      CURE_POT_II = { max = 0.30 },
    },
    objective = {
      CURE_POT      = 2.0,
      CURE_POT_II   = 2.0,
      MND           = 0.20,
      VIT           = 0.10,
      HEALING_SKILL = 0.30,
    },
  },

  -- ── Midcast: nuke ───────────────────────────────────────────────────────
  ['midcast.nuke'] = {
    set_type    = 'midcast',
    constraints = {
      MACC = { min = 200 },
    },
    objective = {
      MAB              = 1.5,
      INT              = 0.20,
      MDMG             = 1.0,
      ELEMENTAL_SKILL  = 0.30,
      MB_DMG           = 1.5,
      MB_BONUS         = 1.5,
    },
  },

  -- ── Midcast: enfeebling ─────────────────────────────────────────────────
  ['midcast.enfeebling'] = {
    set_type    = 'midcast',
    constraints = {},
    objective = {
      ENFEEBLE_SKILL = 1.0,
      MACC           = 0.30,
      MND            = 0.15,
      INT            = 0.15,
    },
  },

  -- ── COR: Ranged TP (shooting) ──────────────────────────────────────────
  -- Snapshot caps total RA ready time. STP shapes hit cadence on COR's TP
  -- bonus weapons. Rapid Shot procs are bonus shots — high value.
  ['cor.ranged_tp'] = {
    set_type    = 'ranged_tp',
    constraints = {
      SNAPSHOT = { max = 0.70 },
      RACC     = { min = 300 },
    },
    objective = {
      SNAPSHOT   = 2.0,
      HASTE      = 2.0,
      STP        = 0.7,
      RAPID_SHOT = 1.5,
      DA         = 0.8,
      AGI        = 0.05,
    },
  },

  ['cor.ranged_tp_acc'] = {
    set_type    = 'ranged_tp',
    constraints = {
      SNAPSHOT = { max = 0.70 },
      RACC     = { min = 450 },
    },
    objective = {
      SNAPSHOT   = 2.0,
      HASTE      = 2.0,
      RACC       = 0.005,
      STP        = 0.5,
      RAPID_SHOT = 1.5,
    },
  },

  -- ── COR: Quick Draw (magical ranged ability) ────────────────────────────
  -- AGI-mod magical proc. Wants MAB + AGI + MACC + Quick Draw augments
  -- (latents on Lanun set, captured via latent records).
  ['cor.quick_draw'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      MAB    = 1.5,
      AGI    = 0.02,
      MACC   = 0.005,
      MDMG   = 0.05,
      WSD    = 1.0,
    },
  },

  -- ── COR: Phantom Roll / Crooked Cards ──────────────────────────────────
  -- Roll value scales off CHR + Lanun set-bonus. Solver should prefer all
  -- Lanun +3 pieces (their JA-augment latents activate as bonuses).
  ['cor.roll'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CHR = 0.20,
      -- The Lanun JA-augment latent values are pre-baked into stats by the
      -- latent overlay, so the solver picks the +3 pieces automatically.
    },
  },

  -- ── COR: Random Deal (resets a party member's ability recast) ──────────
  -- Lanun Frac +3 ("Loaded Deck" augment) is BiS body. JSE-augment latents
  -- drive the pick. CHR is also a soft scaler.
  ['cor.random_deal'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CHR = 0.20,
    },
  },

  -- ── COR: Wild Card (party MP/TP/recast reset) ──────────────────────────
  -- Lanun Bottes +3 ("Wild Card" augment) is BiS feet.
  ['cor.wild_card'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CHR = 0.20,
    },
  },

  -- ── COR: Fold (move debuff to next position) ───────────────────────────
  -- Lanun Gants +3 ("Fold" augment) is BiS hands.
  ['cor.fold'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CHR = 0.20,
    },
  },

  -- ── COR: Triple Shot (next 3 ranged attacks fire 3 bullets) ────────────
  -- Triple Shot rate is augmented by Oshosi Vest +1 body and Triple Shot
  -- Damage augments. No real-stat objective; latent layer drives pick.
  ['cor.triple_shot'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      AGI = 0.02,
    },
  },

  -- ── THF: Sneak Attack (DEX-mod single-hit bonus damage on next attack) ─
  -- Wants DEX heavily. SA-DEX gear: AF +3 head (Plunderer's Bonnet +3),
  -- specific augmentable pieces. Latent layer captures SA-specific augments.
  -- SA/TA mod stats apply ONLY to the bonus first-hit, not the full WS, so
  -- the weight is a small premium over the baseline DEX/AGI-WS profile —
  -- not the 5x overestimate it used to be.
  ['thf.sneak_attack'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      DEX = 0.04,
    },
  },

  -- ── THF: Trick Attack (AGI-mod, transfers enmity) ──────────────────────
  ['thf.trick_attack'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      AGI = 0.04,
    },
  },

  -- ── THF: Treasure Hunter application ───────────────────────────────────
  -- TH+ stacks on first hit and bumps TH tier on damage. Equipped ONLY on
  -- pull/first-hit, not in regular TP. The job spec maps this to a
  -- dedicated set the user toggles. Heavy TH weight, almost nothing else.
  ['thf.treasure_hunter'] = {
    set_type    = 'engaged',
    constraints = {},
    objective = {
      TH = 5.0,
    },
    tiebreak = {
      ACC = 0.01,
      HASTE = 0.5,
    },
  },

  -- ── THF: Steal / Mug (CHR/DEX, JA-augment latents on Plunderer's set) ──
  ['thf.steal'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      DEX = 0.05,
      AGI = 0.05,
      TH  = 1.0,
    },
  },

  -- ── THF: Hide (movement/evasion) ───────────────────────────────────────
  ['thf.hide'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      MOVE_SPEED = 50.0,
      EVA        = 0.05,
    },
  },

  -- ── THF: Conspirator / Accomplice (party-utility) ──────────────────────
  ['thf.conspirator'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CHR = 0.10,
    },
  },

  -- ── WAR: Berserk / Aggressor / Warcry / Tomahawk / Mighty Strikes ──────
  -- Most WAR JAs are stat buffs; the precast set is for JA-augment latents
  -- from JSE+3 gear (Pummeler / Boii sets).
  ['war.berserk'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      ATT = 0.05,
    },
  },

  ['war.defender'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      DEF = 0.005,
      ENMITY = 1.0,
    },
  },

  ['war.warcry'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CHR = 0.10,
    },
  },

  -- ── WAR: Mighty Strikes (next attacks guaranteed crits) ────────────────
  ['war.mighty_strikes'] = {
    set_type    = 'ja',
    constraints = {},
    objective = {
      CRIT_DMG = 1.0,
    },
  },

  -- ── COR: WS Last Stand (ranged AGI/STR) ────────────────────────────────
  ['cor.ws.last_stand'] = {
    set_type    = 'precast_ws',
    constraints = {
      RACC = { min = 300 },
    },
    objective = {
      WSD       = 5.0,
      AGI       = 0.02,
      RATT      = 0.02,
      WS_ATT    = 0.05,
      CRIT_RATE = 1.0,
      CRIT_DMG  = 1.0,
    },
  },

  -- ── COR: WS Leaden Salute / Wildfire (magical ranged) ──────────────────
  -- Leaden Salute is 100% AGI; Wildfire is 60% AGI. Both are AGI-dominant,
  -- so AGI weight must lead INT in the objective.
  ['cor.ws.magical'] = {
    set_type    = 'precast_ws',
    constraints = {},
    objective = {
      WSD     = 4.0,
      MAB     = 1.5,
      MDMG    = 0.05,
      AGI     = 0.03,
      INT     = 0.01,
      MB_DMG  = 1.0,
    },
  },

  -- ── COR: WS Savage Blade (melee, when running Naegling) ────────────────
  ['cor.ws.savage_blade'] = {
    set_type    = 'precast_ws',
    constraints = {
      ACC = { min = 250 },
    },
    objective = {
      WSD     = 5.0,
      STR     = 0.02,
      MND     = 0.02,
      ATT     = 0.02,
      WS_ATT  = 0.05,
    },
  },

  -- ══════════════════════════════════════════════════════════════════════
  -- All-jobs profile expansion (MNK/SAM/DRG/BST/PLD/DRK/RUN/PUP/
  -- WHM/SCH/GEO/SMN/RNG/BRD/DNC/BLU)
  -- ══════════════════════════════════════════════════════════════════════

  -- ── MNK ─────────────────────────────────────────────────────────────────
  ['mnk.boost']           = { set_type='ja', constraints={}, objective={STR=0.20} },
  ['mnk.chakra']          = { set_type='ja', constraints={}, objective={VIT=0.20, MND=0.10, CURE_POT=1.0} },
  ['mnk.focus']           = { set_type='ja', constraints={}, objective={ACC=0.005, DEX=0.05} },
  ['mnk.dodge']           = { set_type='ja', constraints={}, objective={AGI=0.10, EVA=0.01} },
  ['mnk.counterstance']   = { set_type='ja', constraints={}, objective={AGI=0.05, DEF=0.005} },
  ['mnk.footwork']        = { set_type='ja', constraints={}, objective={STR=0.10, DEX=0.05, ATT=0.02} },
  ['mnk.hundred_fists']   = { set_type='ja', constraints={HASTE={max=0.25}}, objective={HASTE=3.0, STR=0.05} },
  ['mnk.inner_strength']  = { set_type='ja', constraints={}, objective={DT=-1.0, VIT=0.05, HP=0.005} },
  ['mnk.impetus']         = { set_type='ja', constraints={}, objective={STR=0.10, CRIT_RATE=0.5} },
  ['mnk.mantra']          = { set_type='ja', constraints={}, objective={HP=0.005} },

  -- ── SAM ─────────────────────────────────────────────────────────────────
  ['sam.hasso']           = { set_type='ja', constraints={}, objective={STR=0.10, HASTE=0.5} },
  ['sam.seigan']          = { set_type='ja', constraints={}, objective={VIT=0.10, DEF=0.005} },
  ['sam.third_eye']       = { set_type='ja', constraints={}, objective={EVA=0.01, AGI=0.05} },
  ['sam.meditate']        = { set_type='ja', constraints={}, objective={STP=1.0, STR=0.02} },
  ['sam.sekkanoki']       = { set_type='ja', constraints={}, objective={STR=0.05, WSD=1.0} },
  ['sam.meikyo_shisui']   = { set_type='ja', constraints={}, objective={WSD=2.0, STR=0.05} },
  ['sam.konzen_ittai']    = { set_type='ja', constraints={}, objective={STP=1.0} },
  ['sam.warding_circle']  = { set_type='ja', constraints={}, objective={MEVA=0.05} },
  ['sam.hagakure']        = { set_type='ja', constraints={}, objective={STP=0.5, WSD=1.0} },
  ['sam.shikikoyo']       = { set_type='ja', constraints={}, objective={STP=1.0} },
  ['sam.blade_bash']      = { set_type='ja', constraints={}, objective={STR=0.05, ACC=0.005} },
  ['sam.yaegasumi']       = { set_type='ja', constraints={}, objective={WSD=2.0, STR=0.05} },

  -- ── DRG ─────────────────────────────────────────────────────────────────
  ['drg.jump']            = { set_type='ja', constraints={ACC={min=250}}, objective={STR=0.05, ATT=0.02, WSD=2.0, WS_ATT=0.02} },
  ['drg.super_jump']      = { set_type='ja', constraints={}, objective={ENMITY=-1.0} },
  ['drg.spirit_link']     = { set_type='ja', constraints={}, objective={VIT=0.10, HP=0.005} },
  ['drg.ancient_circle']  = { set_type='ja', constraints={}, objective={DEF=0.005} },
  ['drg.call_wyvern']     = { set_type='ja', constraints={}, objective={HP=0.005} },
  ['drg.angon']           = { set_type='ja', constraints={}, objective={RACC=0.005, ATT=0.01} },
  ['drg.deep_breathing']  = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['drg.fly_high']        = { set_type='ja', constraints={}, objective={ATT=0.02, STR=0.05} },
  ['drg.wyvern_buff']     = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['drg.empathy']         = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['drg.strafe']          = { set_type='ja', constraints={}, objective={RACC=0.005} },

  -- ── BST ─────────────────────────────────────────────────────────────────
  ['bst.call_beast']      = { set_type='ja', constraints={}, objective={HP=0.005} },
  ['bst.reward']          = { set_type='ja', constraints={}, objective={CURE_POT=1.0, HEALING_SKILL=0.20, VIT=0.05} },
  ['bst.sic']             = { set_type='ja', constraints={}, objective={CHR=0.05} },
  ['bst.charm']           = { set_type='ja', constraints={}, objective={CHR=0.25, ENHANCE_SKILL=0.05} },
  ['bst.tame']            = { set_type='ja', constraints={}, objective={CHR=0.20} },
  ['bst.spur']            = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['bst.run_wild']        = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['bst.killer_instinct'] = { set_type='ja', constraints={}, objective={MEVA=0.02} },
  ['bst.beast_affinity']  = { set_type='ja', constraints={}, objective={CHR=0.05} },
  ['bst.familiar']        = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['bst.unleash']         = { set_type='ja', constraints={}, objective={HP=0.001} },
  ['bst.feral_howl']      = { set_type='ja', constraints={}, objective={CHR=0.10, ENFEEBLE_SKILL=0.10, MACC=0.005} },

  -- ── PLD ─────────────────────────────────────────────────────────────────
  ['pld.tank'] = {
    set_type='engaged',
    constraints={ PDT={max=-0.50}, MDT={max=-0.25}, HASTE={max=0.25}, ACC={min=250} },
    objective={ ENMITY=3.0, DT=-3.0, PDT=-1.5, MDT=-1.0, HASTE=3.0, DA=0.5, MEVA=0.05 },
    tiebreak={ ACC=0.005, DEF=0.005, VIT=0.01, HP=0.001 },
  },
  ['pld.cure'] = {
    set_type='midcast',
    constraints={ CURE_POT={max=0.30} },
    objective={ CURE_POT=2.0, CURE_POT_II=2.0, MND=0.10, VIT=0.05, HEALING_SKILL=0.15, ENMITY=1.5 },
    tiebreak={ HP=0.002 },
  },
  ['pld.enmity_ja'] = {
    set_type='ja', constraints={}, objective={ENMITY=5.0}, tiebreak={VIT=0.01, HP=0.001},
  },
  ['pld.ws.atonement'] = {
    set_type='precast_ws', constraints={ACC={min=250}},
    objective={ENMITY=3.0, VIT=0.10, WSD=2.0, WS_ATT=0.05, ATT=0.02},
  },
  ['pld.ws.requiescat'] = {
    set_type='precast_ws', constraints={ACC={min=300}},
    objective={WSD=5.0, MND=0.05, STR=0.02, ATT=0.02, WS_ATT=0.05},
  },

  -- ── DRK ─────────────────────────────────────────────────────────────────
  ['drk.ws.dark'] = {
    set_type='precast_ws', constraints={ACC={min=250}},
    objective={WSD=5.0, STR=0.02, MAB=0.5, INT=0.01, ATT=0.02, WS_ATT=0.05},
  },
  ['drk.absorb'] = {
    set_type='midcast', constraints={},
    objective={DARK_SKILL=1.0, MACC=0.30, INT=0.10}, tiebreak={MND=0.005},
  },
  ['drk.drain'] = {
    set_type='midcast', constraints={MACC={min=200}},
    objective={DARK_SKILL=1.0, MAB=1.5, INT=0.15, MACC=0.30, MDMG=0.05},
  },
  ['drk.stun'] = {
    set_type='precast_fc', constraints={FC={max=0.80}},
    objective={QM=6.0, FC=2.0}, tiebreak={MACC=0.005},
  },
  ['drk.weapon_bash']   = { set_type='ja', constraints={}, objective={STR=0.02, VIT=0.01} },
  ['drk.damage_ja']     = { set_type='ja', constraints={}, objective={STR=0.02, DA=0.5} },
  ['drk.arcane_circle'] = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.5} },

  -- ── RUN ─────────────────────────────────────────────────────────────────
  ['run.tank'] = {
    set_type='engaged',
    constraints={ PDT={max=-0.40}, MDT={max=-0.25}, HASTE={max=0.25}, ACC={min=250} },
    objective={ ENMITY=3.0, DT=-3.0, PDT=-1.5, MDT=-1.0, MEVA=0.10, HASTE=3.0, DA=0.5 },
    tiebreak={ ACC=0.005, DEF=0.005, HP=0.001 },
  },
  ['run.rune_ja'] = {
    set_type='ja', constraints={},
    objective={ENMITY=5.0, ENHANCE_SKILL=1.0, MEVA=0.10}, tiebreak={VIT=0.01},
  },
  ['run.lunge'] = {
    set_type='ja', constraints={},
    objective={MAB=2.0, INT=0.10, MDMG=0.10, MACC=0.30, MB_DMG=1.0},
  },
  ['run.gambit']           = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.5, MACC=0.005} },
  ['run.embolden']         = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=1.0} },
  ['run.vivacious_pulse']  = { set_type='ja', constraints={}, objective={MND=0.20, HEALING_SKILL=0.30, ENHANCE_SKILL=0.30} },

  -- ── PUP ─────────────────────────────────────────────────────────────────
  ['pup.melee'] = {
    set_type='engaged',
    constraints={HASTE={max=0.25}, ACC={min=250}},
    objective={HASTE=3.0, DA=1.0, TA=1.0, QA=1.0, STP=0.5}, tiebreak={ACC=0.005},
  },
  ['pup.maneuver']        = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.5}, tiebreak={AGI=0.005} },
  ['pup.repair']          = { set_type='ja', constraints={}, objective={MP=0.005, ENHANCE_SKILL=0.3}, tiebreak={MND=0.005} },
  ['pup.activate']        = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.3} },
  ['pup.cooldown']        = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.3} },
  ['pup.heady_artifice']  = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.5} },
  ['pup.ventriloquy']     = { set_type='ja', constraints={}, objective={ENHANCE_SKILL=0.3} },

  -- ── WHM ─────────────────────────────────────────────────────────────────
  ['whm.cure_solace'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={CURE_POT=2.0, CURE_POT_II=1.0, HEALING_SKILL=0.30, MND=0.02, FC=1.0, MP=0.001},
    tiebreak={VIT=0.005, REFRESH=0.5, MDT=-0.2},
  },
  ['whm.curaga'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={CURE_POT=2.0, CURE_POT_II=1.0, HEALING_SKILL=0.35, MND=0.025, FC=0.8},
    tiebreak={VIT=0.005, REFRESH=0.5},
  },
  ['whm.regen'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={HEALING_SKILL=0.40, ENHANCE_SKILL=0.30, MND=0.02, FC=0.5},
    tiebreak={DEF=0.005, HP=0.001},
  },
  ['whm.enhancing'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={ENHANCE_SKILL=0.40, MND=0.015, FC=0.5},
    tiebreak={DEF=0.005, MP=0.001},
  },
  ['whm.status_removal'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={HEALING_SKILL=0.40, MND=0.02, FC=1.5},
    tiebreak={DEF=0.005},
  },
  ['whm.divine'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={MAB=1.5, MACC=0.5, MDMG=1.0, MND=0.03, INT=0.01},
    tiebreak={MB_DMG=0.5, MB_BONUS=0.3},
  },
  ['whm.raise'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={FC=3.0, HEALING_SKILL=0.10},
    tiebreak={DEF=0.005, HP=0.001},
  },
  ['whm.ja_generic'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={DT=-1.0, REFRESH=0.5},
    tiebreak={DEF=0.005, HP=0.001},
  },

  -- ── SCH ─────────────────────────────────────────────────────────────────
  ['sch.helix'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={MAB=1.5, MDMG=1.5, MB_DMG=1.5, MB_BONUS=0.8, INT=0.03, ELEMENTAL_SKILL=0.20, DARK_SKILL=0.10, MACC=0.3},
    tiebreak={MP=0.001},
  },
  ['sch.storm'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={ENHANCE_SKILL=0.35, ELEMENTAL_SKILL=0.10, MND=0.01, INT=0.01, FC=0.5},
    tiebreak={DEF=0.005},
  },
  ['sch.klimaform'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={ENHANCE_SKILL=0.40, FC=0.5},
    tiebreak={DEF=0.005},
  },
  ['sch.dark_drain'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={DARK_SKILL=0.30, MAB=1.0, MACC=0.8, INT=0.03, MDMG=0.5},
    tiebreak={MP=0.001},
  },
  ['sch.stratagem'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={DT=-1.0, JA_HASTE=1.0, REFRESH=0.5},
    tiebreak={DEF=0.005},
  },

  -- ── GEO ─────────────────────────────────────────────────────────────────
  ['geo.indi'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={GEO_SKILL=0.50, MND=0.015, INT=0.015, FC=0.5},
    tiebreak={DEF=0.005, HP=0.001},
  },
  ['geo.geo'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={GEO_SKILL=0.60, MND=0.02, INT=0.02, FC=0.5},
    tiebreak={DEF=0.005},
  },
  ['geo.entrust'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={GEO_SKILL=0.30, DT=-1.0},
    tiebreak={DEF=0.005},
  },
  ['geo.bog'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={GEO_SKILL=0.40, MND=0.015, INT=0.015, DT=-1.0},
    tiebreak={DEF=0.005},
  },
  ['geo.ja_generic'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={DT=-1.0, JA_HASTE=0.5},
    tiebreak={DEF=0.005},
  },

  -- ── SMN ─────────────────────────────────────────────────────────────────
  ['smn.bp_rage'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.0, MDMG=0.8, MB_DMG=1.0, INT=0.015, MACC=0.3},
    tiebreak={MP=0.001},
  },
  ['smn.bp_ward'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.50, MND=0.015, INT=0.015},
    tiebreak={DEF=0.005, HP=0.001},
  },
  ['smn.summon'] = {
    set_type='precast_fc', constraints={FC={max=0.80}},
    objective={FC=2.0, REFRESH=5.0, MP=0.002},
    tiebreak={DEF=0.005},
  },
  ['smn.astral_flow'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={DT=-1.0, JA_HASTE=1.0},
    tiebreak={DEF=0.005},
  },
  ['smn.siphon'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={SUMMON_SKILL=0.60, DT=-0.5},
    tiebreak={MP=0.001},
  },
  ['smn.apogee'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={DT=-1.0, JA_HASTE=0.5},
    tiebreak={DEF=0.005},
  },
  ['smn.favor'] = {
    set_type='ja', constraints={MDT={max=-0.30}},
    objective={SUMMON_SKILL=0.50, DT=-1.0},
    tiebreak={DEF=0.005},
  },
  ['smn.ws_magical_mnd'] = {
    set_type='precast_ws', constraints={},
    objective={WSD=5.0, MAB=1.5, MDMG=1.5, MB_DMG=1.0, MND=0.04, STR=0.015, WS_ACC=0.3},
    tiebreak={MP=0.001},
  },
  ['smn.ws_myrkr'] = {
    set_type='precast_ws', constraints={},
    objective={MP=0.10, INT=0.01},
    tiebreak={DEF=0.005},
  },

  -- ── Shared mage WS (used by WHM/SCH/GEO/SMN) ───────────────────────────
  ['mage.ws_mnd_blunt'] = {
    set_type='precast_ws', constraints={},
    objective={WSD=5.0, ATT=0.05, STR=0.03, MND=0.03, WS_ATT=0.5, WS_ACC=0.3, DA=1.0, TA=1.0, QA=1.0},
    tiebreak={DEF=0.005},
  },
  ['mage.ws_cataclysm'] = {
    set_type='precast_ws', constraints={},
    objective={WSD=5.0, MAB=1.5, MDMG=1.5, MB_DMG=1.0, INT=0.03, STR=0.015, WS_ACC=0.3},
    tiebreak={MP=0.001},
  },

  -- ── RNG ─────────────────────────────────────────────────────────────────
  ['rng.ranged_tp'] = {
    set_type='ranged_tp', constraints={SNAPSHOT={max=0.70}, RACC={min=300}},
    objective={SNAPSHOT=2.0, HASTE=2.0, STP=0.7, RAPID_SHOT=1.5, DA=1.0, AGI=0.05},
  },
  ['rng.ranged_tp_acc'] = {
    set_type='ranged_tp', constraints={SNAPSHOT={max=0.70}, RACC={min=500}},
    objective={SNAPSHOT=2.0, HASTE=2.0, RACC=0.005, STP=0.5, RAPID_SHOT=1.5},
  },
  ['rng.ws.AGI_crit'] = {
    set_type='precast_ws', constraints={RACC={min=300}},
    objective={WSD=5.0, AGI=0.02, RATT=0.02, WS_ATT=0.05, CRIT_RATE=1.0, CRIT_DMG=1.0},
  },
  ['rng.ws.AGI'] = {
    set_type='precast_ws', constraints={RACC={min=300}},
    objective={WSD=5.0, AGI=0.02, RATT=0.02, WS_ATT=0.05},
  },
  ['rng.ws.magical'] = {
    set_type='precast_ws', constraints={},
    objective={WSD=4.0, MAB=1.5, MDMG=0.05, INT=0.02, AGI=0.02, MB_DMG=1.0},
  },
  ['rng.ja_buff']      = { set_type='ja', constraints={}, objective={AGI=0.02} },
  ['rng.barrage']      = { set_type='ja', constraints={}, objective={AGI=0.02} },
  ['rng.double_shot']  = { set_type='ja', constraints={}, objective={AGI=0.02} },
  ['rng.bounty_shot']  = { set_type='ja', constraints={}, objective={TH=5.0, AGI=0.02} },
  ['rng.enmity_shot']  = { set_type='ja', constraints={}, objective={AGI=0.02} },
  ['rng.eagle_eye_shot'] = {
    set_type='precast_ws', constraints={RACC={min=300}},
    objective={WSD=5.0, AGI=0.05, RATT=0.02, WS_ATT=0.05, CRIT_RATE=0.5, CRIT_DMG=0.5},
  },
  ['rng.ammo_ja']      = { set_type='ja', constraints={}, objective={AGI=0.01} },
  ['rng.scavenge']     = { set_type='ja', constraints={}, objective={AGI=0.02} },
  ['rng.camouflage']   = { set_type='ja', constraints={}, objective={AGI=0.02, EVA=0.01, MOVE_SPEED=5.0} },
  ['rng.recover']      = { set_type='ja', constraints={}, objective={HP=0.005} },

  -- ── BRD ─────────────────────────────────────────────────────────────────
  -- Song potency = singing skill + instrument skill of the equipped main/range.
  -- BRD switches instruments per song-type: Carnwenhan (string) for buffs that
  -- scale on string + singing, Gjallarhorn/Marsyas/Linos (wind) for songs that
  -- scale on wind + singing, Daurdabla / Terpander (dummy) for re-cast cycles
  -- where only Singing Skill bonus matters since song re-applies.

  -- Generic song fallback (used when no instrument-specific variant matches)
  ['brd.song'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=1.0, STRING_SKILL=0.8, WIND_SKILL=0.8, CHR=0.05},
  },
  -- String-instrument bias: Carnwenhan / Daurdabla. Scales string songs.
  ['brd.song_string'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=1.0, STRING_SKILL=1.2, WIND_SKILL=0.1, CHR=0.05},
  },
  -- Wind-instrument bias: Gjallarhorn / Marsyas / Linos. Scales wind songs.
  ['brd.song_wind'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=1.0, STRING_SKILL=0.1, WIND_SKILL=1.2, CHR=0.05},
  },
  -- Dummy-song cycling (Terpander / Daurdabla); use for placeholder casts
  -- where instrument doesn't matter, only the +song-bonus latents do.
  ['brd.dummy_song'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=0.5, CHR=0.02},
    tiebreak={DEF=0.005},
  },
  -- Generic song-potency boost window (Soul Voice / Marcato active)
  ['brd.song_potency'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=1.0, STRING_SKILL=0.8, WIND_SKILL=0.8, CHR=0.05},
  },
  -- Lullaby: scales on enfeebling-magic skill too for the sleep land-rate
  ['brd.lullaby'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=1.0, STRING_SKILL=0.5, WIND_SKILL=0.5, ENFEEBLE_SKILL=0.5, MACC=0.01, CHR=0.05},
  },
  -- BRD song precast (cast-time reduction; instrument matters less, FC and
  -- Songflorish-augment carriers dominate)
  ['brd.song_precast'] = {
    set_type='precast_fc', constraints={FC={max=0.80}},
    objective={FC=2.0, SINGING_SKILL=0.2},
  },
  ['brd.song_ja'] = {
    set_type='ja', constraints={}, objective={CHR=0.05},
  },
  -- Mordant Rime is CHR (50%) + DEX (50%) modded per BG-Wiki.
  ['brd.ws.mordant_rime'] = {
    set_type='precast_ws', constraints={ACC={min=250}},
    objective={WSD=5.0, CHR=0.02, DEX=0.02, ATT=0.02, WS_ATT=0.05},
  },

  -- ── DNC ─────────────────────────────────────────────────────────────────
  ['dnc.waltz'] = {
    set_type='ja', constraints={CURE_POT={max=0.50}},
    objective={CURE_POT=2.0, CURE_POT_II=2.0, CHR=0.10, VIT=0.05},
  },
  ['dnc.steps'] = {
    set_type='ja', constraints={},
    objective={WS_ACC=1.0, ACC=0.01, CHR=0.05, DEX=0.02},
  },
  ['dnc.samba']     = { set_type='ja', constraints={}, objective={CHR=0.05} },
  ['dnc.flourish']  = { set_type='ja', constraints={}, objective={DEX=0.05, CHR=0.05} },
  ['dnc.jig']       = { set_type='ja', constraints={}, objective={MOVE_SPEED=10.0, CHR=0.02} },
  ['dnc.self_buff'] = { set_type='ja', constraints={}, objective={CHR=0.02, DEX=0.02} },
  ['dnc.tp'] = {
    set_type='engaged',
    constraints={HASTE={max=0.25}, ACC={min=250}},
    objective={HASTE=3.0, DW=2.0, DA=1.0, TA=1.0, QA=1.0, STP=0.5, WSD=0.2},
  },
  ['dnc.tp_acc'] = {
    set_type='engaged',
    constraints={HASTE={max=0.25}, ACC={min=400}},
    objective={HASTE=3.0, DW=2.0, DA=1.0, TA=1.0, ACC=0.005, STP=0.5},
  },

  -- ── BLU ─────────────────────────────────────────────────────────────────
  ['blu.physical'] = {
    set_type='midcast', constraints={ACC={min=250}},
    objective={WSD=5.0, BLUE_SKILL=1.0, STR=0.02, DEX=0.01, ATT=0.02, WS_ATT=0.05},
  },
  ['blu.magical'] = {
    set_type='midcast', constraints={MACC={min=200}},
    objective={MAB=1.5, BLUE_SKILL=1.0, INT=0.20, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5},
  },
  ['blu.breath'] = {
    set_type='midcast', constraints={MACC={min=100}},
    objective={HP=0.05, MAB=1.0, BLUE_SKILL=1.0, MDMG=0.5},
    tiebreak={INT=0.005},
  },
  ['blu.buff'] = {
    set_type='midcast', constraints={},
    objective={BLUE_SKILL=1.0, ENHANCE_SKILL=0.5, MND=0.02},
  },
  ['blu.heal'] = {
    set_type='midcast', constraints={CURE_POT={max=0.50}},
    objective={CURE_POT=2.0, CURE_POT_II=2.0, MND=0.20, HEALING_SKILL=0.30, BLUE_SKILL=0.30},
  },
  ['blu.tp'] = {
    set_type='engaged',
    constraints={HASTE={max=0.25}, ACC={min=250}},
    objective={HASTE=3.0, DW=2.0, DA=1.0, TA=1.0, QA=1.0, STP=0.5, WSD=0.2},
  },
  ['blu.tp_acc'] = {
    set_type='engaged',
    constraints={HASTE={max=0.25}, ACC={min=400}},
    objective={HASTE=3.0, DW=2.0, DA=1.0, TA=1.0, ACC=0.005, STP=0.5},
  },
  ['blu.ja'] = {
    set_type='ja', constraints={}, objective={INT=0.02, STR=0.02},
  },

  -- ══════════════════════════════════════════════════════════════════════
  -- SMN per-avatar Blood Pacts.
  -- Rage = offensive BP (varies heavily by avatar element/mod stat).
  -- Ward = defensive/buff BP (mostly SUMMON_SKILL + FC, light flavor).
  -- "MAB" weight represents pet:MAB latent gear (Convoker/Beckoner/Glyphic/Apogee).
  -- ══════════════════════════════════════════════════════════════════════

  ['smn.bp.rage.ifrit'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, STR=0.02, INT=0.02, ATT=0.02, ACC=0.005},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.ifrit'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, STR=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.shiva'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, INT=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.shiva'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, INT=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.garuda'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, AGI=0.02, ATT=0.02, ACC=0.005},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.garuda'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, AGI=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.titan'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, VIT=0.02, STR=0.02, ATT=0.02, ACC=0.005},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.titan'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, VIT=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.leviathan'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, MND=0.02, STR=0.02, ATT=0.02, ACC=0.005},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.leviathan'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, MND=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.ramuh'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, INT=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.ramuh'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, INT=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.fenrir'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, AGI=0.02, DEX=0.02, ATT=0.02, ACC=0.005,
               CRIT_RATE=1.0, CRIT_DMG=1.0},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.fenrir'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, AGI=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.carbuncle'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, CURE_POT=1.5, HASTE=3.0, MND=0.02, MP=0.01},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.carbuncle'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, MND=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.diabolos'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, INT=0.02, ATT=0.02, ACC=0.005},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.diabolos'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, INT=0.02},
    tiebreak={MP=0.001},
  },
  ['smn.bp.rage.caitsith'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, MAB=1.5, MDMG=1.0, MB_DMG=1.5, MB_BONUS=1.5,
               WSD=1.0, HASTE=3.0, MND=0.02, ATT=0.02, ACC=0.005},
    tiebreak={MP=0.001},
  },
  ['smn.bp.ward.caitsith'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={SUMMON_SKILL=0.40, HASTE=3.0, MND=0.02},
    tiebreak={MP=0.001},
  },

  -- ══════════════════════════════════════════════════════════════════════
  -- Sub-job spell profiles. Lighter weights than mage-main equivalents
  -- because sub-job magic skill caps are much lower.
  -- ══════════════════════════════════════════════════════════════════════

  ['sub.cure'] = {
    set_type='midcast', constraints={FC={max=0.80}, CURE_POT={max=0.50}},
    objective={CURE_POT=2.0, CURE_POT_II=2.0, MND=0.05, HEALING_SKILL=0.20, FC=1.0},
  },
  ['sub.regen'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={HEALING_SKILL=0.20, ENHANCE_SKILL=0.20, FC=0.5},
  },
  ['sub.enhancing'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={ENHANCE_SKILL=0.30, MND=0.02, FC=0.5},
    tiebreak={DEF=0.005},
  },
  ['sub.status_removal'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={HEALING_SKILL=0.30, MND=0.02, FC=1.5},
  },
  ['sub.divine'] = {
    set_type='midcast', constraints={FC={max=0.80}, MACC={min=100}},
    objective={MAB=1.0, MACC=0.3, MND=0.02, MDMG=0.5},
  },
  ['sub.raise'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={FC=3.0, HEALING_SKILL=0.10},
  },
  ['sub.nuke'] = {
    set_type='midcast', constraints={FC={max=0.80}, MACC={min=100}},
    objective={MAB=1.2, INT=0.02, MDMG=0.5, ELEMENTAL_SKILL=0.20, MB_DMG=1.0, MB_BONUS=1.0},
  },
  ['sub.enfeebling'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={ENFEEBLE_SKILL=0.8, MACC=0.30, MND=0.02, INT=0.02},
  },
  ['sub.dark'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={DARK_SKILL=0.5, MAB=1.0, MACC=0.30, INT=0.05, MDMG=0.3},
  },
  ['sub.stun'] = {
    set_type='precast_fc', constraints={FC={max=0.80}},
    objective={QM=6.0, FC=2.0}, tiebreak={MACC=0.005},
  },
  ['sub.utsusemi'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={FC=2.0, NINJUTSU_SKILL=0.30},
    tiebreak={MP=0.001},
  },
  ['sub.ninjutsu_atk'] = {
    set_type='midcast', constraints={FC={max=0.80}, MACC={min=100}},
    objective={MAB=1.0, INT=0.02, MDMG=0.5, NINJUTSU_SKILL=0.40, MB_DMG=1.0},
  },
  ['sub.ninjutsu_enf'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={ENFEEBLE_SKILL=0.5, NINJUTSU_SKILL=0.50, MACC=0.30},
  },
  ['sub.song'] = {
    set_type='midcast', constraints={},
    objective={SINGING_SKILL=0.5, STRING_SKILL=0.4, WIND_SKILL=0.4, CHR=0.02},
  },
  ['sub.summon'] = {
    set_type='precast_fc', constraints={FC={max=0.80}},
    objective={FC=2.0, REFRESH=5.0, MP=0.002},
  },
  ['sub.indi'] = {
    set_type='midcast', constraints={FC={max=0.80}},
    objective={GEO_SKILL=0.30, MND=0.01, FC=0.5},
  },
  ['sub.blu_physical'] = {
    set_type='midcast', constraints={ACC={min=200}},
    objective={WSD=3.0, BLUE_SKILL=0.5, STR=0.02, ATT=0.02},
  },
  ['sub.blu_magical'] = {
    set_type='midcast', constraints={MACC={min=100}},
    objective={MAB=1.2, BLUE_SKILL=0.5, INT=0.02, MDMG=0.5, MB_DMG=1.0},
  },
  ['sub.blu_buff'] = {
    set_type='midcast', constraints={},
    objective={BLUE_SKILL=0.5, ENHANCE_SKILL=0.30, MND=0.02},
  },
  ['sub.blu_heal'] = {
    set_type='midcast', constraints={CURE_POT={max=0.50}},
    objective={CURE_POT=2.0, MND=0.05, HEALING_SKILL=0.20, BLUE_SKILL=0.20},
  },
}

-- Shallow merge with override semantics. Used for user overlays.
local function merge(base, over)
  if not over then return base end
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(over) do
    if type(v) == 'table' and type(out[k]) == 'table' then
      out[k] = merge(out[k], v)
    else
      out[k] = v
    end
  end
  return out
end

local function load_user_profiles()
  return {}
end

local function ensure_loaded()
  if loaded then return end
  for name, p in pairs(defaults) do registry[name] = p end
  for name, p in pairs(load_user_profiles()) do
    registry[name] = merge(registry[name] or {}, p)
  end
  loaded = true
end

-- Deep copy of plain Lua tables. Used to defensively clone profile shapes
-- so callers can mutate without poisoning the registry (MED-4).
-- Only recurses through plain tables — strings/numbers/booleans are values.
local function deep_copy(t)
  if type(t) ~= 'table' then return t end
  local out = {}
  for k, v in pairs(t) do
    if type(v) == 'table' then
      out[k] = deep_copy(v)
    else
      out[k] = v
    end
  end
  return out
end

function M.get(name)
  ensure_loaded()
  local p = registry[name]
  if not p then return nil end
  -- Return a deep clone so caller mutations don't leak back into the registry.
  return deep_copy(p)
end

function M.list()
  ensure_loaded()
  local out = {}
  for k in pairs(registry) do out[#out+1] = k end
  table.sort(out)
  return out
end

-- Canonical set_type strings the rest of the codebase recognizes. New
-- profile authors must use one of these — anything else is a typo or a
-- new set type that needs hooking into the emitter first.
local KNOWN_SET_TYPES = {
  idle        = true,
  dt          = true,
  engaged     = true,
  precast_fc  = true,
  precast_ws  = true,
  midcast     = true,
  ranged_tp   = true,
  ja          = true,
}

function M.validate(profile)
  if type(profile) ~= 'table' then return false, 'not a table' end
  if not profile.set_type then return false, 'missing set_type' end
  if type(profile.set_type) ~= 'string' or not KNOWN_SET_TYPES[profile.set_type] then
    return false, 'unknown set_type: '..tostring(profile.set_type)
  end
  local known_stat = function(k) return stats.id[k] ~= nil end

  for k, v in pairs(profile.constraints or {}) do
    if not known_stat(k) then return false, 'unknown constraint stat: '..k end
    -- Constraint values must be {min=..., max=...} tables, not raw scalars.
    if type(v) ~= 'table' then
      return false,
        'constraint '..k..' must be a {min=..,max=..} table, got '..type(v)
    end
    if v.min == nil and v.max == nil then
      return false, 'constraint '..k..' must define at least one of min/max'
    end
    if v.min ~= nil and type(v.min) ~= 'number' then
      return false, 'constraint '..k..'.min must be a number'
    end
    if v.max ~= nil and type(v.max) ~= 'number' then
      return false, 'constraint '..k..'.max must be a number'
    end
    if v.min ~= nil and v.max ~= nil and v.min > v.max then
      return false,
        ('constraint %s unsatisfiable: min (%s) > max (%s)'):format(k, v.min, v.max)
    end
  end

  for k, _ in pairs(profile.objective or {}) do
    if not known_stat(k) then return false, 'unknown objective stat: '..k end
  end
  for k, _ in pairs(profile.tiebreak or {}) do
    if not known_stat(k) then return false, 'unknown tiebreak stat: '..k end
  end
  return true
end

return M
