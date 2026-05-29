-- test_sa_ta_weights.lua
--
-- EXPECTED TO FAIL until LOW-5 fix lands.
--
-- THF's Sneak Attack and Trick Attack JA profiles weight DEX / AGI as if
-- those mod stats apply to the FULL WS damage string. In practice SA/TA
-- only add their mod-stat-as-multiplier to the FIRST HIT (the SA/TA hit),
-- not the full multi-hit WS. So weighting DEX in `thf.sneak_attack` as if
-- it were the WS profile's mod stat overstates the gear value.
--
-- Current state (lib/profiles.lua):
--   thf.sneak_attack    → DEX = 0.10
--   thf.trick_attack    → AGI = 0.10
-- Baseline DEX-mod WS profile:
--   ws.physical_dex_crit → DEX = 0.02
--
-- 0.10 / 0.02 = 5x baseline. That's too high — the right ballpark is "a bit
-- more than baseline" because SA/TA contribute only on the bonus hit.
-- Reasonable rule of thumb: SA/TA DEX/AGI weight ≤ ~2x baseline.

local h        = require('tests/harness')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('sa-ta-weights-not-overstated')

-- The baseline DEX weight on a DEX-mod physical WS profile.
-- This is the comparator: we expect SA's DEX weight to be at most ~2x this.
local BASELINE_DEX = (profiles.get('ws.physical_dex_crit') or {}).objective
                     and profiles.get('ws.physical_dex_crit').objective.DEX
                     or 0.02

-- Baseline AGI weight on a ranged-WS-style AGI-mod profile. THF's TA mirrors
-- the ranged AGI mod. cor.ws.last_stand uses AGI=0.02.
local BASELINE_AGI = (profiles.get('cor.ws.last_stand') or {}).objective
                     and profiles.get('cor.ws.last_stand').objective.AGI
                     or 0.02

h.test('thf.sneak_attack DEX weight is not >2x baseline DEX-WS', function()
  local p = profiles.get('thf.sneak_attack')
  h.assert_truthy(p and p.objective and p.objective.DEX,
    'precondition: thf.sneak_attack must weight DEX')
  local dex = p.objective.DEX
  h.assert_truthy(dex <= 2.0 * BASELINE_DEX + 1e-9,
    ('thf.sneak_attack DEX weight (%s) should be ≤ ~2x baseline (%s). '
    ..'SA contributes only on the bonus hit, not the full WS — current value overstates.'):format(
      dex, 2.0 * BASELINE_DEX))
end)

h.test('thf.trick_attack AGI weight is not >2x baseline AGI-mod', function()
  local p = profiles.get('thf.trick_attack')
  h.assert_truthy(p and p.objective and p.objective.AGI,
    'precondition: thf.trick_attack must weight AGI')
  local agi = p.objective.AGI
  h.assert_truthy(agi <= 2.0 * BASELINE_AGI + 1e-9,
    ('thf.trick_attack AGI weight (%s) should be ≤ ~2x baseline (%s). '
    ..'TA contributes only on the bonus hit, not the full WS — current value overstates.'):format(
      agi, 2.0 * BASELINE_AGI))
end)

h.test('thf.sneak_attack DEX weight is still ABOVE baseline (some boost is correct)', function()
  -- Negative-space check: the fix shouldn't drop DEX below baseline. SA/TA
  -- gear DOES want more DEX than vanilla WS gear because the bonus hit is
  -- DEX-modded — just not 5x more.
  local p = profiles.get('thf.sneak_attack')
  local dex = p.objective.DEX
  h.assert_truthy(dex >= BASELINE_DEX,
    ('thf.sneak_attack DEX weight (%s) must remain ≥ baseline (%s) — SA still cares about DEX'):format(
      dex, BASELINE_DEX))
end)
