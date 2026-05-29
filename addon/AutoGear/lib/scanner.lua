local res     = require('resources')
local extdata = require('extdata')
local files   = require('files')

local M = {}

local EQUIPPABLE_BAGS = {
  inventory  = true,
  wardrobe   = true,
  wardrobe2  = true,
  wardrobe3  = true,
  wardrobe4  = true,
  wardrobe5  = true,
  wardrobe6  = true,
  wardrobe7  = true,
  wardrobe8  = true,
}

-- Non-active storages scanned for Bank Upgrade Suggestions. These are NOT
-- read by the hot-path M.scan() (equippable-only); only M.scan_bank() reads
-- them. Keys match Windower's windower.ffxi.get_items() table keys.
local BANK_BAGS = {
  safe    = true,
  safe2   = true,
  storage = true,
  locker  = true,
  satchel = true,
  sack    = true,
  case    = true,
}

local function decode_augments(item)
  if not item or not item.extdata then return {} end
  local ok, decoded = pcall(extdata.decode, item)
  if not ok or not decoded then return {} end
  local out = {}
  if decoded.augments then
    for _, a in ipairs(decoded.augments) do
      if type(a) == 'string' and a ~= 'none' and a ~= '' then
        out[#out+1] = a
      end
    end
  end
  return out
end

local function hash_string(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return ('%08x'):format(h)
end

-- Build the owned-item record for a single get_items() bag slot. Shared by
-- the equippable scan and the bank scan so both emit the SAME record shape.
local function make_record(it, bag_name, i)
  local rec = res.items[it.id]
  local augments = decode_augments(it)
  return {
    id        = it.id,
    name      = rec and (rec.en or rec.name) or ('item_'..tostring(it.id)),
    slot_mask = rec and rec.slots or 0,
    level     = rec and rec.level or 0,
    jobs_mask = rec and rec.jobs or 0,
    bag       = bag_name,
    bag_slot  = it.slot or i,
    count     = it.count or 1,
    augments  = augments,
  }, augments
end

-- Scan an arbitrary set of bags (a name→true map) from a get_items() result.
-- Returns a scan result table { items, equippable_count, bag_count, hash,
-- scanned_at }. `equippable_count` is just the item count for whichever bag
-- set was scanned (kept named for backward compatibility).
local function scan_bags(bag_set)
  local items = windower.ffxi.get_items()
  if not items then return nil, 'get_items returned nil' end

  local owned = {}
  local count = 0
  local bag_count = 0
  local hash_parts = {}

  for bag_name, _ in pairs(bag_set) do
    local bag = items[bag_name]
    if bag and type(bag) == 'table' then
      bag_count = bag_count + 1
      for i = 1, 80 do
        local it = bag[i]
        if it and type(it) == 'table' and it.id and it.id ~= 0 then
          local record, augments = make_record(it, bag_name, i)
          owned[#owned+1] = record
          count = count + 1
          hash_parts[#hash_parts+1] = ('%d:%s:%s'):format(it.id, bag_name, table.concat(augments, '|'))
        end
      end
    end
  end

  table.sort(hash_parts)
  local hash = hash_string(table.concat(hash_parts, ';'))

  return {
    items = owned,
    equippable_count = count,
    bag_count = bag_count,
    hash = hash,
    scanned_at = os.time(),
  }
end

-- Hot path: equippable bags only (inventory + wardrobe1-8). Used by the
-- set-regeneration pipeline. Bank bags are intentionally NOT scanned here.
function M.scan()
  return scan_bags(EQUIPPABLE_BAGS)
end

-- Bank Upgrade Suggestions: scan non-active storages (safe, safe2, storage,
-- locker, satchel, sack, case). Same record shape as M.scan(), with `bag`
-- tagged to the storage name. Off the hot path — only run on suggest events.
function M.scan_bank()
  return scan_bags(BANK_BAGS)
end

function M.dump(scan, path)
  if not scan then return false, 'no scan' end
  local lines = {}
  lines[#lines+1] = '-- AutoGear scan dump'
  lines[#lines+1] = ('-- scanned_at = %d'):format(scan.scanned_at or 0)
  lines[#lines+1] = ('-- count = %d'):format(scan.equippable_count)
  lines[#lines+1] = ('-- hash = %s'):format(scan.hash)
  lines[#lines+1] = 'return {'
  for _, it in ipairs(scan.items) do
    local aug = ''
    if #it.augments > 0 then
      local parts = {}
      for _, a in ipairs(it.augments) do parts[#parts+1] = ('%q'):format(a) end
      aug = (', augments={%s}'):format(table.concat(parts, ', '))
    end
    lines[#lines+1] = ('  { id=%d, name=%q, bag=%q%s },'):format(it.id, it.name, it.bag, aug)
  end
  lines[#lines+1] = '}'

  local fh, err = io.open(path, 'w')
  if not fh then return false, err or 'open failed' end
  fh:write(table.concat(lines, '\n'))
  fh:close()
  return true, path
end

return M
