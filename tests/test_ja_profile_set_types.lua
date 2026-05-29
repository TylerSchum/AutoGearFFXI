-- test_ja_profile_set_types.lua — CRIT-3
--
-- EXPECTED TO FAIL until CRIT-3 fix lands.
--
-- Several job specs route JA paths (precast.JA[...]) at the wrong profile.
-- The most common offender is `tp.attack_capped`, which is the engaged-melee
-- TP profile (objective: HASTE/DA/TA/QA/STP, constraint HASTE=0.25/ACC=250).
-- A JA precast slot should never use a TP-engagement profile; JA contexts
-- want enmity, JA-duration, or AGI/CHR-type buff modifiers.
--
-- Acceptance rule: a precast.JA[...] entry's profile name MUST satisfy ONE of:
--   * starts with 'ja.'
--   * does NOT start with 'tp.'
--   * does NOT start with 'ws.'

local h    = require('tests/harness')
local jobs = require('addon/AutoGear/lib/jobs')

h.group('JA profile set-types (CRIT-3)')

local function is_ja_path(path)
  -- Match precast.JA[...] in either dot-bracketed or full-bracketed forms.
  return path:find('precast%.JA%[', 1) ~= nil
      or path:find("precast%['JA'%]%[", 1) ~= nil
end

local function profile_is_acceptable_for_ja(profile_name)
  if not profile_name then return false end
  if profile_name:sub(1, 3) == 'ja.' then return true end
  -- JA-namespace job profiles like 'war.berserk', 'thf.steal' etc. are fine.
  -- Forbidden: anything in the tp.* or ws.* namespaces.
  if profile_name:sub(1, 3) == 'tp.' then return false end
  if profile_name:sub(1, 3) == 'ws.' then return false end
  return true
end

local SUPPORTED = jobs.supported()

h.test('no precast.JA[...] uses tp.* or ws.* profile', function()
  local offenders = {}
  for _, job_short in ipairs(SUPPORTED) do
    local spec = jobs.spec(job_short)
    if spec and spec.sets then
      for _, entry in ipairs(spec.sets) do
        if is_ja_path(entry.path) then
          if not profile_is_acceptable_for_ja(entry.profile) then
            offenders[#offenders+1] =
              ('%s: %s -> %s'):format(job_short, entry.path, tostring(entry.profile))
          end
        end
      end
    end
  end
  if #offenders > 0 then
    error('JA paths with non-JA profile (first 8 shown):\n  '
          ..table.concat(offenders, '\n  ', 1, math.min(#offenders, 8))
          ..('\n[total offenders: %d]'):format(#offenders), 2)
  end
end)

-- Spot check: WAR Berserk MUST NOT be tp.attack_capped (this is the
-- canonical broken case if the WAR spec uses 'war.berserk' fine, but
-- a regression where someone re-points it back to tp.attack_capped would
-- fail this).
h.test('WAR Berserk JA profile is not tp.attack_capped', function()
  local spec = jobs.spec('WAR')
  for _, entry in ipairs(spec.sets) do
    if entry.path == "sets.precast.JA['Berserk']" then
      h.assert_truthy(profile_is_acceptable_for_ja(entry.profile),
        'WAR Berserk has profile '..tostring(entry.profile)..' which is not JA-suitable')
      return
    end
  end
  error('WAR spec has no Berserk JA entry — fixture invariant broken', 2)
end)

-- Spot check: THF Assassin's Charge / Feint currently route to
-- tp.attack_capped — those are JA buffs, not TP swaps.
h.test("THF Assassin's Charge / Feint not tp.attack_capped", function()
  local spec = jobs.spec('THF')
  for _, entry in ipairs(spec.sets) do
    if entry.path == "sets.precast.JA['Assassin\\'s Charge']"
       or entry.path == "sets.precast.JA['Feint']" then
      h.assert_truthy(profile_is_acceptable_for_ja(entry.profile),
        ('THF %s has profile %s which is not JA-suitable')
          :format(entry.path, tostring(entry.profile)))
    end
  end
end)
