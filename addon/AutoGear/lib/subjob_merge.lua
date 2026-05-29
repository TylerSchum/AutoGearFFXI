-- subjob_merge.lua — pure helpers for injecting sub-job spells into a
-- job spec at build time. Factored out of build.lua for testability.

local sub_spells = require('data/subjob_spells')

local M = {}

-- Extract the spell name from a set path. Returns nil if path isn't a
-- midcast set with either a [bracketed] name or a dot-form name.
-- Used to de-dupe sub-job entries against main-job entries.
function M.path_spell_name(path)
  -- Bracketed form: sets.midcast['Cure'] (supports spaces, punctuation)
  local n = path:match("sets%.midcast%['([^']+)'%]")
  if n then return n end
  -- Dot form: sets.midcast.Cure (identifier-safe names only)
  return path:match("^sets%.midcast%.([%w_]+)$")
end

-- Build the list of sub-spell entries to inject for the given sub-job.
-- De-dupes against the main spec by spell name. Returns {} if no sub
-- given or sub has no spell list.
function M.build_entries(main_spec, sub_job)
  if not sub_job or sub_job == 'None' or sub_job == '' then return {} end
  local list = sub_spells[sub_job:upper()]
  if not list or #list == 0 then return {} end

  local main_spells = {}
  for _, entry in ipairs(main_spec.sets or {}) do
    local sn = M.path_spell_name(entry.path)
    if sn then main_spells[sn] = true end
  end

  local out = {}
  for _, sp in ipairs(list) do
    if not main_spells[sp.spell] then
      out[#out+1] = {
        path    = "sets.midcast['"..sp.spell.."']",
        profile = sp.profile,
      }
    end
  end
  return out
end

return M
