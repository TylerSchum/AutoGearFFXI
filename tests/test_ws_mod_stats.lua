-- test_ws_mod_stats.lua
-- EXPECTED TO FAIL until CRIT-8 fix lands.
--
-- Per BG-Wiki / Wings of the Goddess weapon-skill formula reference:
--
--   Mordant Rime (BRD)   — mod stats are CHR (50%) + DEX (50%)
--                          The profile currently lists MND/STR which is
--                          wrong: Mordant Rime is a CHR/DEX scaler.
--   Leaden Salute (COR)  — 100% AGI (high fTP magical ranged WS)
--   Wildfire (COR)       —  60% AGI (the other COR magical ranged WS)
--
-- profiles.lua hardcodes these scaler weights into the objective table for
-- the relevant precast_ws profile. Wrong stats mean the solver picks WS
-- gear scoring on the wrong attribute.

local h        = require('tests/harness')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('crit-8-ws-mod-stats')

-- ── Mordant Rime → CHR + DEX (NOT STR/MND) ─────────────────────────────────
h.test('brd.ws.mordant_rime objective includes CHR', function()
  local p = profiles.get('brd.ws.mordant_rime')
  h.assert_truthy(p, 'profile brd.ws.mordant_rime must exist')
  h.assert_truthy(p.objective and p.objective.CHR and p.objective.CHR > 0,
    'Mordant Rime is CHR-modded; CHR must appear in objective with weight > 0')
end)

h.test('brd.ws.mordant_rime objective includes DEX', function()
  local p = profiles.get('brd.ws.mordant_rime')
  h.assert_truthy(p.objective and p.objective.DEX and p.objective.DEX > 0,
    'Mordant Rime is DEX-modded; DEX must appear in objective with weight > 0')
end)

h.test('brd.ws.mordant_rime objective does NOT carry STR weight', function()
  local p = profiles.get('brd.ws.mordant_rime')
  local w = p.objective and p.objective.STR or 0
  h.assert_eq(w, 0,
    'Mordant Rime is CHR/DEX-modded — STR should not appear with non-zero weight')
end)

h.test('brd.ws.mordant_rime objective does NOT carry MND weight', function()
  local p = profiles.get('brd.ws.mordant_rime')
  local w = p.objective and p.objective.MND or 0
  h.assert_eq(w, 0,
    'Mordant Rime is CHR/DEX-modded — MND should not appear with non-zero weight')
end)

-- ── Leaden Salute → 100% AGI (heaviest AGI WS in the game) ──────────────────
h.test('cor.ws.leaden_salute (or cor.ws.magical) carries strong AGI weight', function()
  -- Allow either a dedicated leaden_salute profile or the shared magical profile.
  local p = profiles.get('cor.ws.leaden_salute') or profiles.get('cor.ws.magical')
  h.assert_truthy(p, 'Leaden Salute profile (cor.ws.leaden_salute or cor.ws.magical) must exist')
  local w_agi = p.objective and p.objective.AGI or 0
  -- AGI weight should be at LEAST as high as INT weight (Leaden is AGI-dominant).
  local w_int = p.objective and p.objective.INT or 0
  h.assert_truthy(w_agi > 0,
    'Leaden Salute objective must include positive AGI weight')
  h.assert_truthy(w_agi >= w_int,
    string.format('AGI weight (%s) should be >= INT weight (%s) for Leaden Salute', w_agi, w_int))
end)

-- ── Wildfire → 60% AGI ──────────────────────────────────────────────────────
h.test('cor.ws.wildfire (or cor.ws.magical) carries AGI weight', function()
  local p = profiles.get('cor.ws.wildfire') or profiles.get('cor.ws.magical')
  h.assert_truthy(p, 'Wildfire profile must exist')
  local w_agi = p.objective and p.objective.AGI or 0
  h.assert_truthy(w_agi > 0,
    'Wildfire objective must include positive AGI weight')
end)
