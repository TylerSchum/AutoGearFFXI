-- diff.lua — pure set-change diff engine.
--
-- Computes the difference between two builds' emitted sets: per-slot item
-- changes and aggregated stat deltas. This is the testable core of the
-- "Set Change Diff Popup" / live-debug stat-totals feature. The on-screen
-- popup + interactive accept/revert UI is an in-game-only FUTURE layer and is
-- explicitly OUT OF SCOPE here — this module only computes/describes the diff.
--
-- PURE: no windower, no filesystem. All inputs are passed in (items_db,
-- overlay) so the engine is fully unit-testable.

local emitter = require('lib/emitter')

local M = {}

-- Canonical slot iteration order — sourced from the emitter so diffs and
-- emitted output stay in lockstep (single source of truth).
local SLOT_ORDER = emitter.SLOT_ORDER

-- Look up an item's base stats in the db (handles both the real db with a
-- .lookup() method and a bare name→entry map). Returns the stats table or nil.
local function base_stats(items_db, name)
  if not items_db or not name then return nil end
  local entry = items_db.lookup and items_db.lookup(name)
              or items_db[name:lower()]
  return entry and entry.stats or nil
end

-- aggregate_stats(assignment, items_db, overlay) → { STAT = total }
-- For each non-nil slot, look up base stats, overlay augments, and SUM into
-- the totals. Items not present in the db are skipped (no crash). Deterministic
-- (summation order does not affect the integer/float totals).
function M.aggregate_stats(assignment, items_db, overlay)
  local totals = {}
  for _, slot in ipairs(SLOT_ORDER) do
    local owned = assignment and assignment[slot]
    if owned then
      local base = base_stats(items_db, owned.name)
      if base then
        local merged = overlay.overlay(base, owned.augments or {})
        for k, v in pairs(merged) do
          totals[k] = (totals[k] or 0) + v
        end
      end
    end
  end
  return totals
end

-- Compact item descriptor for diff output: { name, augments } or nil.
local function descriptor(owned)
  if not owned then return nil end
  return { name = owned.name, augments = owned.augments or {} }
end

-- Order-sensitive augment-list equality.
local function augments_equal(a, b)
  a = a or {}
  b = b or {}
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

-- True if two owned records represent the "same" equipped item (same name,
-- case-insensitive, AND identical augment list, order-sensitive).
local function same_item(old, new)
  if old == nil and new == nil then return true end
  if old == nil or new == nil then return false end
  if (old.name or ''):lower() ~= (new.name or ''):lower() then return false end
  return augments_equal(old.augments, new.augments)
end

-- diff_assignment(old_assignment, new_assignment) → ordered list of
-- { slot, from, to } where from/to are compact descriptors or nil. A slot is
-- included ONLY if it changed (added / removed / name change / augment change).
-- Iterates SLOT_ORDER for deterministic output.
function M.diff_assignment(old_assignment, new_assignment)
  old_assignment = old_assignment or {}
  new_assignment = new_assignment or {}
  local changes = {}
  for _, slot in ipairs(SLOT_ORDER) do
    local o = old_assignment[slot]
    local n = new_assignment[slot]
    if not same_item(o, n) then
      changes[#changes + 1] = {
        slot = slot,
        from = descriptor(o),
        to   = descriptor(n),
      }
    end
  end
  return changes
end

-- subtract(new_totals, old_totals) over the union of keys, keeping only
-- nonzero deltas. Deterministic.
local function stat_delta(new_totals, old_totals)
  local delta = {}
  for k, v in pairs(new_totals) do
    local d = v - (old_totals[k] or 0)
    if d ~= 0 then delta[k] = d end
  end
  for k, v in pairs(old_totals) do
    if new_totals[k] == nil and v ~= 0 then
      delta[k] = -v
    end
  end
  return delta
end

-- Index a set list by path → { path, assignment }.
local function index_by_path(sets)
  local idx = {}
  for _, s in ipairs(sets or {}) do
    idx[s.path] = s
  end
  return idx
end

-- diff_sets(old_sets, new_sets, items_db, overlay) → classification table.
-- old_sets may be nil (first build) ⇒ every new set is `added`.
-- Returns:
--   { changed   = { { path, slot_changes, stat_delta }, ... },
--     unchanged = { path, ... },
--     added     = { path, ... },
--     removed   = { path, ... } }
-- Every list is sorted by path for determinism.
function M.diff_sets(old_sets, new_sets, items_db, overlay)
  local result = { changed = {}, unchanged = {}, added = {}, removed = {} }

  local old_idx = index_by_path(old_sets)  -- empty when old_sets is nil
  local new_idx = index_by_path(new_sets)

  -- Walk new sets: added (not in old) or compare (in both).
  for _, ns in ipairs(new_sets or {}) do
    local os = old_idx[ns.path]
    if not os then
      result.added[#result.added + 1] = ns.path
    else
      local slot_changes = M.diff_assignment(os.assignment, ns.assignment)
      if #slot_changes == 0 then
        result.unchanged[#result.unchanged + 1] = ns.path
      else
        local old_totals = M.aggregate_stats(os.assignment, items_db, overlay)
        local new_totals = M.aggregate_stats(ns.assignment, items_db, overlay)
        result.changed[#result.changed + 1] = {
          path         = ns.path,
          slot_changes = slot_changes,
          stat_delta   = stat_delta(new_totals, old_totals),
        }
      end
    end
  end

  -- Walk old sets: removed (not in new).
  for _, os in ipairs(old_sets or {}) do
    if not new_idx[os.path] then
      result.removed[#result.removed + 1] = os.path
    end
  end

  -- Sort everything by path for determinism.
  table.sort(result.changed, function(a, b) return a.path < b.path end)
  table.sort(result.unchanged)
  table.sort(result.added)
  table.sort(result.removed)

  return result
end

-- Format a compact item descriptor for human-readable output.
local function fmt_item(d)
  if not d then return '(empty)' end
  if d.augments and #d.augments > 0 then
    return ('%s {%s}'):format(d.name, table.concat(d.augments, ', '))
  end
  return d.name
end

-- Format a stat-delta map: sorted "STAT+N" / "STAT-N" tokens.
local function fmt_delta(delta)
  local parts = {}
  for k, v in pairs(delta or {}) do
    parts[#parts + 1] = ('%s%+g'):format(k, v)
  end
  table.sort(parts)
  return #parts > 0 and table.concat(parts, ' ') or '(no stat change)'
end

-- describe(diff) → list of deterministic, human-readable summary lines.
-- Used by the //ag diff chat command.
function M.describe(diff)
  local lines = {}
  if not diff then
    lines[#lines + 1] = 'no diff available'
    return lines
  end

  local n_changed = #diff.changed
  local n_unchanged = #diff.unchanged
  local n_added = #diff.added
  local n_removed = #diff.removed

  lines[#lines + 1] = ('set diff: %d changed, %d added, %d removed, %d unchanged')
    :format(n_changed, n_added, n_removed, n_unchanged)

  for _, cs in ipairs(diff.changed) do
    lines[#lines + 1] = ('~ %s  [%s]'):format(cs.path, fmt_delta(cs.stat_delta))
    for _, sc in ipairs(cs.slot_changes) do
      lines[#lines + 1] = ('    %-6s %s -> %s')
        :format(sc.slot, fmt_item(sc.from), fmt_item(sc.to))
    end
  end

  for _, p in ipairs(diff.added) do
    lines[#lines + 1] = ('+ %s (new set)'):format(p)
  end
  for _, p in ipairs(diff.removed) do
    lines[#lines + 1] = ('- %s (removed)'):format(p)
  end

  return lines
end

return M
