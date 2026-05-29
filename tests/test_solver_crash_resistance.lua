-- test_solver_crash_resistance.lua — CRIT-6
--
-- EXPECTED TO FAIL until CRIT-6 fix lands.
--
-- solver.build_set currently crashes (raises) on several malformed inputs
-- where it should either:
--   (a) return a result with an empty .assignment table, or
--   (b) raise a CLEAN error message naming the missing field (caught by
--       pcall) — never produce silent nils or stack traces with internal
--       Lua arithmetic errors.

local h       = require('tests/harness')
local solver  = require('addon/AutoGear/lib/solver')
local overlay = require('addon/AutoGear/lib/stat_overlay')
local stats   = require('addon/AutoGear/data/stats')

h.group('solver crash resistance (CRIT-6)')

local function make_min_ctx(overrides)
  local ctx = {
    job        = 'WAR',
    level      = 99,
    items_db   = {},   -- empty db (no items resolvable)
    stats_keys = stats,
    scan       = {},   -- empty pool
    overlay    = overlay,
  }
  for k, v in pairs(overrides or {}) do ctx[k] = v end
  return ctx
end

-- ── 1. Empty pool: profile asks for HASTE but no items exist. ──────────────
h.test('empty scan + objective={HASTE=1} returns assignment table', function()
  local ctx = make_min_ctx()
  local profile = {
    set_type    = 'engaged',
    objective   = { HASTE = 1 },
    constraints = {},
  }
  local ok, result = pcall(solver.build_set, ctx, profile)
  h.assert_truthy(ok, 'solver crashed on empty pool: '..tostring(result))
  h.assert_truthy(result, 'no result returned')
  h.assert_truthy(type(result.assignment) == 'table',
    'result.assignment must be a table (even if empty)')
end)

-- ── 2. Empty objective: still must produce assignment table. ───────────────
h.test('empty objective + empty constraints + empty scan does not crash', function()
  local ctx = make_min_ctx()
  local profile = {
    set_type    = 'engaged',
    objective   = {},
    constraints = {},
  }
  local ok, result = pcall(solver.build_set, ctx, profile)
  h.assert_truthy(ok, 'solver crashed on empty objective: '..tostring(result))
  h.assert_truthy(result, 'no result returned')
  h.assert_truthy(type(result.assignment) == 'table',
    'result.assignment must be a table')
end)

-- ── 3. nil profile: must raise a CLEAN error, never silently succeed. ──────
h.test('nil profile raises a clean error (caught by pcall)', function()
  local ctx = make_min_ctx()
  local ok, err = pcall(solver.build_set, ctx, nil)
  h.assert_falsy(ok, 'nil profile must raise — silent success is a bug')
  -- Error should be a string mentioning profile (helpful, not garbled).
  h.assert_truthy(type(err) == 'string',
    'error must be a string, got '..type(err))
  h.assert_truthy(err:lower():find('profile'),
    'error message should mention "profile", got: '..tostring(err))
end)

-- ── 4. nil items_db: must raise a clean error naming items_db. ─────────────
h.test('nil items_db raises a clean error mentioning items_db', function()
  local ctx = {
    job        = 'WAR',
    level      = 99,
    items_db   = nil,    -- the bug condition
    stats_keys = stats,
    scan       = {},
    overlay    = overlay,
  }
  local profile = {
    set_type    = 'engaged',
    objective   = { HASTE = 1 },
    constraints = {},
  }
  local ok, err = pcall(solver.build_set, ctx, profile)
  h.assert_falsy(ok, 'nil items_db must raise')
  h.assert_truthy(type(err) == 'string',
    'error must be a string, got '..type(err))
  h.assert_truthy(err:lower():find('items_db'),
    'error message must mention "items_db" (got: '..tostring(err)..')')
end)

-- ── 5. nil scan: solver should give a clean error mentioning scan. ─────────
h.test('nil scan raises a clean error mentioning scan', function()
  local ctx = {
    job        = 'WAR',
    level      = 99,
    items_db   = {},
    stats_keys = stats,
    scan       = nil,
    overlay    = overlay,
  }
  local profile = {
    set_type    = 'engaged',
    objective   = { HASTE = 1 },
    constraints = {},
  }
  local ok, err = pcall(solver.build_set, ctx, profile)
  h.assert_falsy(ok, 'nil scan must raise')
  h.assert_truthy(type(err) == 'string',
    'error must be a string, got '..type(err))
  h.assert_truthy(err:lower():find('scan'),
    'error message must mention "scan" (got: '..tostring(err)..')')
end)

-- ── 6. Malformed profile (missing set_type): clean error. ──────────────────
h.test('profile missing set_type raises mentioning set_type', function()
  local ctx = make_min_ctx()
  local profile = {
    -- set_type intentionally absent
    objective   = { HASTE = 1 },
    constraints = {},
  }
  local ok, err = pcall(solver.build_set, ctx, profile)
  h.assert_falsy(ok, 'profile w/o set_type must raise')
  h.assert_truthy(type(err) == 'string',
    'error must be a string, got '..type(err))
  h.assert_truthy(err:lower():find('set_type'),
    'error must mention "set_type" (got: '..tostring(err)..')')
end)
