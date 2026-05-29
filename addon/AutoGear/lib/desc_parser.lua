-- desc_parser.lua — extract stat deltas from windower.res.item_descriptions[].en
--
-- Equipment descriptions ship with the in-game tooltip text, which already
-- contains every numeric stat the player sees on the item. Format is the same
-- surface format the augment parser handles (LABEL+/-N[%]), with two wrinkles:
--   1. colon-form values:  "DEF:143"  /  "DMG:48"  /  "Delay:240"
--   2. multi-line: stats span multiple lines separated by \n
--
-- We normalize colon-form to plus-form ("DEF:143" → "DEF+143"), join the
-- lines, and hand the resulting string to stat_overlay.parse_aug.
--
-- Lines that are clearly NOT stats are dropped:
--   - Equipment-type header  ("Earring")
--   - Race/level/job line    ("All Races / Lv.99 / WAR DRK ...")
--   - Set bonus prose        ("Set: Occ. absorbs damage taken")
--   - Latent prose w/o value ("Attack increases with number of alter egos")
--   - Augments line          ('Augments "Vivacious Pulse"')
--   - Unity ranking line     ("Unity Ranking: ...")
--
-- The parser is intentionally tolerant: unknown labels fall through to
-- stat_overlay's LABEL_TO_STAT lookup and are silently dropped. Callers can
-- layer items/items_overrides.lua on top for set bonuses / hidden latents.

local overlay = require('lib/stat_overlay')

local M = {}

-- Colon-form → plus-form rewrite. "DEF:143" → "DEF+143". Match a word made
-- of letters/dots followed by ':' and a bare number. Preserve "%" suffix.
local function colon_to_plus(line)
  return (line:gsub('([%a][%a%.]*)%s*:%s*(%d+%%?)', '%1+%2'))
end

-- Strip common prose prefixes that prepend stat tokens on the same line.
-- The audit turned up ~120 items with lines like:
--   "Cannot Equip Headgear DEF:38"  → "DEF:38"
--   "Cannot Equip Handgear DEF:2"   → "DEF:2"
-- The "Cannot Equip <word>" carries no numeric value, but the rest of the
-- line often does. Without this pre-pass, is_skippable_line would still
-- accept the line (because of the `:%d`), but the prose prefix doesn't hurt
-- the tokenizer — what hurts is when the prefix matches a label our
-- tokenizer would otherwise try to grab. Strip it pre-emptively to keep
-- the parsable stats intact.
local function strip_prose_prefixes(line)
  -- "Cannot Equip <Word>" — case-insensitive, optional trailing space.
  line = line:gsub('^[Cc]annot [Ee]quip%s+%w+%s*', '')
  return line
end

-- Lines we discard wholesale.
local function is_skippable_line(line)
  local l = line:lower()
  if l:match('^%s*$') then return true end
  if l:match('^%s*set%s*:') then return true end          -- set bonus prose
  if l:match('^%s*augments%s+["\']') then return true end -- 'Augments "X"'
  if l:match('^%s*unity ranking') then return true end
  if l:match('^%s*lv%.%s*%d') then return true end        -- Lv. line
  if l:match('^%s*all races') then return true end
  if l:match('races?%s*:') then return true end
  -- Prose latent ("Attack increases with ..."): no +/- digit pattern at all
  if not l:match('[%+%-:]%d') then return true end
  return false
end

-- Parse a raw description string into a stat-delta table.
-- Returns: { STR=12, DEF=143, HASTE=0.04, ... }
function M.parse(desc)
  if not desc or desc == '' then return {} end

  local kept = {}
  for raw_line in desc:gmatch('[^\r\n]+') do
    -- Strip prose prefixes BEFORE the skippable check. Lines like
    -- "Cannot Equip Handgear DEF:2" should not be dropped, and once the
    -- prefix is gone the tokenizer can find "DEF:2".
    local stripped = strip_prose_prefixes(raw_line)
    if not is_skippable_line(stripped) then
      kept[#kept+1] = colon_to_plus(stripped)
    end
  end

  if #kept == 0 then return {} end
  local joined = table.concat(kept, ' ')
  return overlay.parse_aug(joined)
end

-- Convenience: parse via res_id by reading windower.res.item_descriptions.
-- Only call this when running inside Windower (or when caller stubs
-- _G.windower.res.item_descriptions).
function M.parse_id(id)
  if not (windower and windower.res and windower.res.item_descriptions) then
    return {}
  end
  local entry = windower.res.item_descriptions[id]
  if not entry or not entry.en then return {} end
  return M.parse(entry.en)
end

return M
