-- caps.lua — FFXI stat caps and constants
-- Sources: BG-Wiki (Attack_Speed, Dual_Wield, Fast_Cast, Snapshot, Damage_Taken, Cure)
-- All percentages stored as floats (0.25 = 25%). Engine math is 1024-based internally;
-- we round at emit time, not in the solver.

local M = {}

-- Haste (delay reduction). Sources stack additively within each category; categories then sum.
M.haste = {
  gear_cap   = 0.25,    -- 256/1024
  magic_cap  = 0.4375,  -- 448/1024  (Haste II / March x2 / Embrava etc.)
  ja_cap     = 0.25,    -- 256/1024  (Hasso, Last Resort, Berserk haste, etc.)
  total_cap  = 0.80,    -- 819/1024  (overall delay reduction ceiling)
}

-- Damage Taken. PDT/MDT each contribute to a combined cap.
-- Aegis bypasses MDT cap; Burtgang bypasses PDT cap. Solver flags those items.
M.damage_taken = {
  pdt_cap        = -0.50,
  mdt_cap        = -0.50,
  combined_cap   = -0.50,   -- DT+ PDT/MDT cannot push past this without exceptions
  overall_floor  = -0.875,  -- with shadows/buffs etc.
}

-- Spell casting speed.
M.casting = {
  fast_cast_cap        = 0.80,   -- total cast-time reduction cap from FC + Haste
  fast_cast_gear_cap   = 0.80,   -- gear FC alone caps at 80% (Quick Magic is separate proc)
  haste_contrib_to_fc  = 0.40,   -- Haste contributes up to 40% to recast reduction
}

-- Snapshot (ranged-attack ready time reduction).
M.snapshot = {
  cap = 0.70,
}

-- Cure Potency. I and II combine additively up to a single cap.
M.cure = {
  potency_cap = 0.50,
}

-- PDIF (physical damage ratio) — informational; not enforced by solver but used by WS scoring.
M.pdif = {
  melee_cap_unbuffed = 2.4,
  melee_cap_buffed   = 4.0,  -- with Berserk/Souleater/Migawari etc.
}

-- Magic Burst Damage / Bonus — no hard cap in practical gear; informational.
M.magic = {
  burst_dmg_soft_max = 0.40,  -- typical realistic ceiling, not engine cap
}

-- Job-default innate Dual Wield (DW already on the job, before gear).
-- Lvl-99 values assume modern fully-fed Job Points / Job Gift unlocks.
-- See M.dw_innate99 for the modern reference; this table preserves
-- level-scaling for sub-99 use.
M.innate_dw = {
  NIN = {[10]=0.10, [25]=0.15, [45]=0.25, [65]=0.30, [85]=0.35, [99]=0.35},
  DNC = {[20]=0.10, [40]=0.15, [60]=0.25, [80]=0.30, [99]=0.35},
  THF = {[30]=0.10, [60]=0.15, [99]=0.30},   -- updated: 550 JP Job Point tier
  BLU = {[40]=0.05, [60]=0.10, [99]=0.40},   -- updated: 1200 JP Job Gift
  -- All others rely on /NIN or /DNC sub.
}

-- Sub-job DW (when /NIN or /DNC).
M.sub_dw = {
  NIN = {[10]=0.05, [25]=0.10, [45]=0.15},  -- sub maxes at sub level
  DNC = {[20]=0.05, [40]=0.10},
}

-- Dual Wield breakpoints to reach the 80% total delay-reduction cap.
-- The cap math is delay-INDEPENDENT: (1 - DW)*(1 - Haste_total) <= 0.20.
-- Source: BG-Wiki Dual Wield, verified 2026-05.
--
-- Values below are gear-DW% needed AFTER subtracting NIN's 35% innate at 99
-- (the most common reference job). lib/dw.lua resolves per-job innate at
-- build time and rewrites the floor.
--
-- Tiers (assume capped equipment haste 25% = 256/1024):
--   no_magic_haste : 0% magic haste (solo/no buffs)
--   march_x1       : ~14% (one March)
--   march_x2       : ~28% (two Marches)
--   march_x2_haste : ~35% (2x March + Honor March, or Haste II + 1 March)
--   capped         : 43.75% magic haste capped + JA haste available
local _dw_cap_nin = {
  no_magic_haste = 0.38,   -- 73% total needed → 73-35 = 38
  march_x1       = 0.32,   -- 67% total → 32
  march_x2       = 0.22,   -- 57% total → 22
  march_x2_haste = 0.15,   -- 50% total → 15
  capped         = 0.01,   -- 36% total → 1
}

-- Per-offhand-delay lookup. Values are identical (cap is delay-independent)
-- but the table is keyed by delay so the solver can do a single dict lookup.
M.dw_breakpoints = {
  [188] = _dw_cap_nin,  -- Centovente
  [192] = _dw_cap_nin,  -- Atoyac, Demers. Sword
  [200] = _dw_cap_nin,  -- Tauret, Aeneas, Twashtar
  [216] = _dw_cap_nin,  -- Crocea Mors, Sequence
  [224] = _dw_cap_nin,  -- Naegling, Loxotic Mace +1
  [240] = _dw_cap_nin,  -- Almace, Tizona
  [264] = _dw_cap_nin,
  [272] = _dw_cap_nin,  -- Carnwenhan
  [288] = _dw_cap_nin,
  [304] = _dw_cap_nin,
  [528] = _dw_cap_nin,  -- great-katana
}

-- Cap-total DW% required by haste tier (pre-innate). lib/dw.lua subtracts
-- the player's job innate (and /NIN-or-/DNC sub bonus) to get the actual
-- gear-DW floor used as a constraint min.
M.dw_cap_total = {
  no_magic_haste = 0.73,
  march_x1       = 0.67,
  march_x2       = 0.57,
  march_x2_haste = 0.50,
  capped         = 0.36,
}

-- Innate DW at level 99 with fully-fed Job Points / Job Gifts.
-- Source: BG-Wiki Dual Wield (Job Points / Job Gift tiers).
M.dw_innate99 = {
  NIN = 0.35,
  DNC = 0.35,
  THF = 0.30,    -- requires 550 JP "Dual Wield Effect"
  BLU = 0.40,    -- requires 1200 JP Job Gift
}

-- Store TP n-hit build targets. Per-weapon delay tables get TP-per-hit values
-- from BG-Wiki; this table gives STP needed for the listed hit count assuming
-- 5 fTP-bearing main weapon. Solver consumes these as min-threshold constraints
-- when the profile selects an n-hit target.
M.stp_targets = {
  -- main_delay = { n_hit = stp_needed_percent }
  -- Sample entries; full table populated as weapons are added.
  [240]  = { ['4hit'] = 0.40, ['5hit'] = 0.16 },   -- e.g. Naegling 240 delay
  [288]  = { ['4hit'] = 0.30, ['5hit'] = 0.08 },
  [450]  = { ['4hit'] = 0.16, ['5hit'] = 0.00 },   -- great-axe / scythe class
}

return M
