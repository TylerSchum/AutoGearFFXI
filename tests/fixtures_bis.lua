-- fixtures_bis.lua — curated mini-fixtures for BIS solver tests.
--
-- Each function returns a fixture for one named BIS scenario:
--   { scan, slot_focus, profile, job, sub_job }
-- The scan list contains real curated-DB item names (or synthetic items via
-- fs.owned helper, which produces unique ids and permissive job masks).
-- Tests pair these with the merged items_db and the solver.

local fs = require('tests/fixtures_synthetic')

local M = {}

-- 1. Leaden Salute head pool (pure MAB picks Pixie Hairpin +1).
function M.leaden_head()
  return {
    scan = {
      fs.owned('Pixie Hairpin +1'),
      fs.owned('Malignance Chapeau'),
      fs.owned('Carmine Mask +1'),
      fs.owned('Mummu Bonnet +2'),
    },
    slot_focus = 'head',
    profile    = 'cor.ws.magical',
    job        = 'COR',
    sub_job    = 'WHM',
  }
end

-- 2. Last Stand head pool (AGI/RATT/CRIT scoring).
function M.last_stand_head()
  return {
    scan = {
      fs.owned('Lanun Tricorne +3'),
      fs.owned('Malignance Chapeau'),
      fs.owned('Mummu Bonnet +2'),
      fs.owned('Meghanada Visor +2'),
    },
    slot_focus = 'head',
    profile    = 'cor.ws.last_stand',
    job        = 'COR',
    sub_job    = 'WAR',
  }
end

-- 3. Engaged TP waist for WAR — Tempus Fugit wins on HASTE.
function M.engaged_waist_war()
  return {
    scan = {
      fs.owned('Tempus Fugit'),
      fs.owned('Reiki Yotai'),
      fs.owned('K. Kachina Belt +1'),
      fs.owned('Windbuffet Belt +1'),
      fs.owned('Sailfi Belt +1'),
    },
    slot_focus = 'waist',
    profile    = 'tp.attack_capped',
    job        = 'WAR',
    sub_job    = 'NIN',  -- DW grant via sub
  }
end

-- 4a. Same waist pool, NIN main. Reiki Yotai's DW becomes live.
function M.dw_waist_nin()
  return {
    scan = {
      fs.owned('Tempus Fugit'),
      fs.owned('Reiki Yotai'),
      fs.owned('K. Kachina Belt +1'),
      fs.owned('Windbuffet Belt +1'),
      fs.owned('Sailfi Belt +1'),
    },
    slot_focus = 'waist',
    profile    = 'dnc.tp',     -- DW weighted in objective
    job        = 'NIN',
    sub_job    = 'WAR',
  }
end

-- 4b. Same pool, WAR/THF — no DW source, Reiki's DW zeroed.
function M.dw_waist_war_thf()
  return {
    scan = {
      fs.owned('Tempus Fugit'),
      fs.owned('Reiki Yotai'),
      fs.owned('K. Kachina Belt +1'),
      fs.owned('Windbuffet Belt +1'),
      fs.owned('Sailfi Belt +1'),
    },
    slot_focus = 'waist',
    profile    = 'dnc.tp',
    job        = 'WAR',
    sub_job    = 'THF',
  }
end

-- 5. Idle DT body — Malignance Tabard or Meg. Cuirie +2 win.
function M.idle_body()
  return {
    scan = {
      fs.owned('Malignance Tabard'),
      fs.owned('Adhemar Jacket +1'),
      fs.owned('Meg. Cuirie +2'),
    },
    slot_focus = 'body',
    profile    = 'idle.default',
    job        = 'COR',
    sub_job    = 'DNC',
  }
end

-- 6. COR JA roll head (CHR scaler) — Lanun Tricorne +3 wins on CHR=26.
function M.roll_head()
  return {
    scan = {
      fs.owned('Lanun Tricorne +3'),
      fs.owned('Malignance Chapeau'),
      fs.owned('Carmine Mask +1'),
    },
    slot_focus = 'head',
    profile    = 'cor.roll',
    job        = 'COR',
    sub_job    = 'WHM',
  }
end

-- 7. Camulus path differentiation (two augment variants of the same back).
-- Copy A: DEX/Acc/Atk/DA  — favoured by melee TP.
-- Copy B: AGI/MACC/MDMG/WSD — favoured by magical / last-stand WS.
function M.camulus_pair()
  return {
    -- Copy A
    copy_a = fs.owned("Camulus's Mantle", {
      'DEX+20',
      'Accuracy+20 Attack+20',
      '"Dbl.Atk."+10',
    }),
    -- Copy B
    copy_b = fs.owned("Camulus's Mantle", {
      'AGI+20',
      'Mag. Acc+20 /Mag. Dmg.+20',
      'Weapon skill damage +10%',
    }),
  }
end

-- 8. Quick Draw hands — Herculean Gloves with MAB+WSD augments wins.
function M.quick_draw_hands()
  return {
    scan = {
      fs.owned('Lanun Gants +3'),
      fs.owned('Herculean Gloves', {
        '"Mag. Atk. Bns."+21',
        'Weapon skill damage +5%',
        'AGI+10',
      }),
      fs.owned('Malignance Gloves'),
    },
    slot_focus = 'hands',
    profile    = 'cor.quick_draw',
    job        = 'COR',
    sub_job    = 'WHM',
  }
end

-- 9. Savage Blade head — Adhemar shouldn't trump higher STR/MND/WSD/ATT.
function M.savage_head()
  return {
    scan = {
      fs.owned('Adhemar Bonnet +1'),
      fs.owned('Malignance Chapeau'),
      fs.owned('Meghanada Visor +2'),
    },
    slot_focus = 'head',
    profile    = 'cor.ws.savage_blade',
    job        = 'COR',
    sub_job    = 'WAR',
  }
end

-- 10. Stardiver-style crit head — Adhemar Bonnet's CRIT_DMG=0.06 paid out.
function M.stardiver_head()
  return {
    scan = {
      fs.owned('Adhemar Bonnet +1'),
      fs.owned('Malignance Chapeau'),
      fs.owned('Meghanada Visor +2'),
    },
    slot_focus = 'head',
    profile    = 'ws.physical_str_crit',
    job        = 'DRG',
    sub_job    = 'WAR',
  }
end

return M
