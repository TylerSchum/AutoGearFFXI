-- test_subjob_spells.lua — verify the sub-job spell merge contract:
--   * each spell listed for the sub-job becomes a sets.midcast['<spell>']
--     entry pointing at a `sub.*` profile
--   * main-job spell sets win over sub-job sets for the same spell name
--   * `None` / empty sub-job yields no extra entries
--   * pure-JA subs (THF/COR/etc) yield no extra entries
--   * every sub.* profile referenced exists in profiles.lua

local h         = require('tests/harness')
local merge     = require('addon/AutoGear/lib/subjob_merge')
local sub_data  = require('addon/AutoGear/data/subjob_spells')
local profiles  = require('addon/AutoGear/lib/profiles')
local jobs      = require('addon/AutoGear/lib/jobs')

h.group('subjob spells')

local function has_path(entries, path)
  for _, e in ipairs(entries) do
    if e.path == path then return e end
  end
  return nil
end

local function count_with_profile(entries, profile_name)
  local n = 0
  for _, e in ipairs(entries) do
    if e.profile == profile_name then n = n + 1 end
  end
  return n
end

-- ── 1. /WHM injects Cure I-IV with sub.cure profile ────────────────────────
h.test('/WHM injects Cure I-IV with sub.cure', function()
  local war_spec = jobs.spec('WAR')
  local entries = merge.build_entries(war_spec, 'WHM')
  for _, name in ipairs({'Cure','Cure II','Cure III','Cure IV'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, 'missing midcast set for '..name)
    h.assert_eq(e.profile, 'sub.cure', name..' must map to sub.cure')
  end
end)

-- ── 2. /NIN injects Utsusemi: Ichi/Ni ──────────────────────────────────────
h.test('/NIN injects Utsusemi: Ichi and Ni', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'NIN')
  local ichi = has_path(entries, "sets.midcast['Utsusemi: Ichi']")
  local ni   = has_path(entries, "sets.midcast['Utsusemi: Ni']")
  h.assert_truthy(ichi, 'Utsusemi: Ichi missing')
  h.assert_truthy(ni,   'Utsusemi: Ni missing')
  h.assert_eq(ichi.profile, 'sub.utsusemi')
  h.assert_eq(ni.profile,   'sub.utsusemi')
end)

-- ── 3. /NIN damage-ninjutsu injected ──────────────────────────────────────
h.test('/NIN injects all six Ichi damage ninjutsu', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'NIN')
  for _, name in ipairs({'Katon: Ichi','Hyoton: Ichi','Huton: Ichi',
                         'Doton: Ichi','Raiton: Ichi','Suiton: Ichi'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.ninjutsu_atk', name..' must be ninjutsu_atk')
  end
end)

-- ── 4. /RDM injects Refresh, Phalanx, Stoneskin, Haste ─────────────────────
h.test('/RDM injects core enhancing utility', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'RDM')
  for _, name in ipairs({'Refresh','Phalanx','Stoneskin','Haste'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.enhancing', name..' must be sub.enhancing')
  end
end)

-- ── 5. /DRK injects Stun with sub.stun profile ────────────────────────────
h.test('/DRK injects Stun mapped to sub.stun', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'DRK')
  local e = has_path(entries, "sets.midcast['Stun']")
  h.assert_truthy(e, 'Stun missing')
  h.assert_eq(e.profile, 'sub.stun')
end)

-- ── 6. /DRK injects Drain/Aspir/Absorb-* ──────────────────────────────────
h.test('/DRK injects Drain/Aspir/Absorb suite', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'DRK')
  for _, name in ipairs({'Drain','Aspir','Absorb-STR','Absorb-DEX','Absorb-VIT'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.dark', name..' must be sub.dark')
  end
end)

-- ── 7. /BLM injects nukes through tier IV ─────────────────────────────────
h.test('/BLM injects tier I–IV nukes with sub.nuke', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'BLM')
  for _, name in ipairs({'Fire','Fire II','Fire III','Fire IV',
                         'Blizzard IV','Aero IV','Stone IV','Thunder IV','Water IV'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.nuke', name..' must be sub.nuke')
  end
end)

-- ── 8. /BLU injects physical/magical/buff/heal spells ─────────────────────
h.test('/BLU injects BLU spells categorized correctly', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'BLU')
  -- Physical
  local foot_kick = has_path(entries, "sets.midcast['Foot Kick']")
  h.assert_truthy(foot_kick, 'Foot Kick missing')
  h.assert_eq(foot_kick.profile, 'sub.blu_physical')
  -- Magical
  local sandspin = has_path(entries, "sets.midcast['Sandspin']")
  h.assert_truthy(sandspin, 'Sandspin missing')
  h.assert_eq(sandspin.profile, 'sub.blu_magical')
  -- Buff
  local cocoon = has_path(entries, "sets.midcast['Cocoon']")
  h.assert_truthy(cocoon, 'Cocoon missing')
  h.assert_eq(cocoon.profile, 'sub.blu_buff')
  -- Heal
  local pollen = has_path(entries, "sets.midcast['Pollen']")
  h.assert_truthy(pollen, 'Pollen missing')
  h.assert_eq(pollen.profile, 'sub.blu_heal')
end)

-- ── 9. Pure-JA sub yields no entries ──────────────────────────────────────
h.test('/THF /COR /WAR yield no sub-spell entries', function()
  for _, sub in ipairs({'THF','COR','WAR','MNK','RNG','SAM','DRG','BST','PUP','DNC'}) do
    local entries = merge.build_entries(jobs.spec('WAR'), sub)
    h.assert_eq(#entries, 0, '/'..sub..' should inject no spells')
  end
end)

-- ── 10. nil / empty / 'None' sub-job yields no entries ────────────────────
h.test('absent sub-job yields no entries', function()
  h.assert_eq(#merge.build_entries(jobs.spec('WAR'), nil), 0)
  h.assert_eq(#merge.build_entries(jobs.spec('WAR'), ''), 0)
  h.assert_eq(#merge.build_entries(jobs.spec('WAR'), 'None'), 0)
end)

-- ── 11. Main-job spell takes precedence over sub-job ──────────────────────
-- WHM main already has Cure midcast entries; /RDM should NOT inject them.
h.test('WHM/RDM does not overwrite WHM Cure sets', function()
  local entries = merge.build_entries(jobs.spec('WHM'), 'RDM')
  for _, name in ipairs({'Cure','Cure II','Cure III','Cure IV'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_falsy(e, 'WHM main owns '..name..', sub must skip')
  end
end)

-- ── 12. Sub-job spell appears when main doesn't already have it ───────────
-- WAR main has no Refresh; WAR/RDM should inject Refresh.
h.test('WAR/RDM injects Refresh (main has no Refresh set)', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'RDM')
  local e = has_path(entries, "sets.midcast['Refresh']")
  h.assert_truthy(e, 'Refresh should be injected')
end)

-- ── 13. Sub-job spell list case-insensitive on input ──────────────────────
h.test('sub-job code is case-insensitive', function()
  local upper = merge.build_entries(jobs.spec('WAR'), 'WHM')
  local lower = merge.build_entries(jobs.spec('WAR'), 'whm')
  local mixed = merge.build_entries(jobs.spec('WAR'), 'Whm')
  h.assert_eq(#upper, #lower)
  h.assert_eq(#upper, #mixed)
  h.assert_truthy(#upper > 10, 'WHM should have many spells injected')
end)

-- ── 14. Unknown sub-job yields no entries (no crash) ──────────────────────
h.test('unknown sub-job code yields no entries', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'XYZ')
  h.assert_eq(#entries, 0)
end)

-- ── 15. /SMN injects summon spells with sub.summon ────────────────────────
h.test('/SMN injects summon spells', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'SMN')
  for _, name in ipairs({'Carbuncle','Ifrit','Garuda','Shiva','Diabolos'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.summon')
  end
end)

-- ── 16. /GEO injects Indi-spells with sub.indi ────────────────────────────
h.test('/GEO injects Indi-spells with sub.indi', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'GEO')
  for _, name in ipairs({'Indi-Frailty','Indi-Acumen','Indi-Refresh'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.indi')
  end
end)

-- ── 17. Every sub.* profile referenced exists in profiles.lua ────────────
h.test('all sub.* profile references resolve to a defined profile', function()
  local referenced = {}
  for job, list in pairs(sub_data) do
    if type(list) == 'table' then
      for _, sp in ipairs(list) do
        referenced[sp.profile] = true
      end
    end
  end
  for prof_name, _ in pairs(referenced) do
    local msg = ('profile %q referenced by subjob_spells but not defined'):format(prof_name)
    h.assert_truthy(profiles.get(prof_name), msg)
  end
end)

-- ── 18. Every sub.* profile has a valid set_type ──────────────────────────
h.test('all sub.* profiles validate against stats schema', function()
  for _, name in ipairs(profiles.list()) do
    if name:sub(1, 4) == 'sub.' then
      local p = profiles.get(name)
      local ok, err = profiles.validate(p)
      h.assert_truthy(ok, ('%s invalid: %s'):format(name, tostring(err)))
    end
  end
end)

-- ── 19. /WHM enhancing covers all Bar-spells ──────────────────────────────
h.test('/WHM injects elemental and status Bar-spells', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'WHM')
  for _, name in ipairs({'Barfire','Barblizzard','Baraero','Barstone',
                         'Barthunder','Barwater',
                         'Barsleep','Barpoison','Barparalyze'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.enhancing')
  end
end)

-- ── 20. /WHM injects all status-removal -na spells ────────────────────────
h.test('/WHM injects status-removal spells with sub.status_removal', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'WHM')
  for _, name in ipairs({'Poisona','Paralyna','Blindna','Silena',
                         'Stona','Viruna','Cursna','Erase'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.status_removal')
  end
end)

-- ── 21. /RDM En-spells routed to sub.enhancing ────────────────────────────
h.test('/RDM En-spells routed to enhancing', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'RDM')
  for _, name in ipairs({'Enfire','Enblizzard','Enaero',
                         'Enstone','Enthunder','Enwater'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.enhancing')
  end
end)

-- ── 22. /BRD injects various songs ────────────────────────────────────────
h.test('/BRD injects songs with sub.song', function()
  local entries = merge.build_entries(jobs.spec('WAR'), 'BRD')
  for _, name in ipairs({'Valor Minuet','Victory March',"Mage's Ballad",'Sinewy Etude'}) do
    local e = has_path(entries, "sets.midcast['"..name.."']")
    h.assert_truthy(e, name..' missing')
    h.assert_eq(e.profile, 'sub.song')
  end
end)
