-- test_lock_blocks_conflict.lua
--
-- EXPECTED TO FAIL until MED-11 fix lands.
--
-- When a profile pins a slot to item X via `locks` AND that same item appears
-- in the profile's `blocks`/`excludes` list, the two directives conflict.
-- The solver currently picks one or the other silently — the user has no
-- way to discover the mistake. The fix should either:
--   (a) emit a clear relaxation/warning entry naming the conflict, or
--   (b) raise an error with a useful message.
--
-- This test exercises (a) by inspecting `result.relaxations` for an entry
-- referencing the conflicting slot/item, and accepts (b) if build_set
-- throws an error that mentions the conflict.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('lock-blocks-silent-conflict')

local function build_ctx()
  local defs = {
    { name='Foo',     slots={'head'}, stats={ HASTE = 0.04 } },
    { name='OtherHd', slots={'head'}, stats={ HASTE = 0.03 } },
    { name='Body',    slots={'body'}, stats={ HASTE = 0.04 } },
  }
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    scan[#scan+1] = fs.owned(d.name)
    db_defs[d.name] = fs.entry(d.slots, d.stats)
  end
  return fs.ctx{
    items_db = fs.mock_db(db_defs),
    scan     = scan,
    job      = 'WAR',
  }, scan
end

-- Locate the owned record for the named item in the scan.
local function find_owned(scan, name)
  for _, o in ipairs(scan) do
    if o.name == name then return o end
  end
end

h.test('lock + excludes on same item is reported as a relaxation/warning', function()
  local ctx, scan = build_ctx()
  local foo = find_owned(scan, 'Foo')
  h.assert_truthy(foo, 'precondition: Foo present in scan')

  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 3.0 },
    locks       = { head = foo },
    excludes    = { 'Foo' },   -- conflicts with the lock above
  }

  local ok, result = pcall(solver.build_set, ctx, profile)

  if not ok then
    -- Acceptable fix path: solver errors with a clear message naming Foo.
    local err = tostring(result)
    h.assert_truthy(err:find('Foo', 1, true) or err:find('lock', 1, true)
                  or err:find('conflict', 1, true) or err:find('exclude', 1, true)
                  or err:find('block', 1, true),
      'error message should mention the conflicting item/lock/exclude')
    return
  end

  -- Otherwise, expect a structured warning in the result.
  local relaxations = result.relaxations or {}
  local warnings    = result.warnings    or {}
  local conflicts   = result.conflicts   or {}

  local function mentions_conflict(list)
    for _, entry in ipairs(list) do
      local s = ''
      if type(entry) == 'string' then s = entry
      elseif type(entry) == 'table' then
        for k, v in pairs(entry) do
          s = s..tostring(k)..'='..tostring(v)..' '
        end
      end
      s = s:lower()
      if (s:find('foo', 1, true) or s:find('head', 1, true))
         and (s:find('lock', 1, true) or s:find('exclude', 1, true)
              or s:find('block', 1, true) or s:find('conflict', 1, true))
      then
        return true
      end
    end
    return false
  end

  local any = mentions_conflict(relaxations)
              or mentions_conflict(warnings)
              or mentions_conflict(conflicts)
  h.assert_truthy(any,
    'expected a relaxations/warnings/conflicts entry naming the Foo lock-vs-exclude conflict')
end)

h.test('lock + blocks (item-level db.blocks override) names the conflict', function()
  -- Variant where the conflict comes from an items_db `blocks` field rather
  -- than the profile's `excludes`. Same outcome expected: a structured
  -- warning or an error mentioning the conflict.
  local foo_owned = fs.owned('FooBlock')
  local body_owned = fs.owned('BodyPlain')
  local ctx = fs.ctx{
    items_db = fs.mock_db{
      FooBlock  = fs.entry({'head'}, { HASTE = 0.04 }, { blocks = {'head'} }),
      BodyPlain = fs.entry({'body'}, { HASTE = 0.04 }),
    },
    scan = { foo_owned, body_owned },
    job  = 'WAR',
  }
  local profile = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { HASTE = 3.0 },
    locks       = { head = foo_owned },
  }
  local ok, result = pcall(solver.build_set, ctx, profile)
  if not ok then
    local err = tostring(result)
    h.assert_truthy(
      err:find('FooBlock', 1, true) or err:find('block', 1, true)
        or err:find('lock', 1, true) or err:find('conflict', 1, true),
      'error message should mention the lock/block conflict')
    return
  end
  local relaxations = result.relaxations or {}
  local warnings    = result.warnings    or {}
  local conflicts   = result.conflicts   or {}
  local function any_mentions(list, needle)
    for _, e in ipairs(list) do
      local s = type(e) == 'string' and e or ''
      if type(e) == 'table' then
        for k, v in pairs(e) do s = s..tostring(k)..'='..tostring(v)..' ' end
      end
      if s:lower():find(needle, 1, true) then return true end
    end
    return false
  end
  local mentioned =
       any_mentions(relaxations, 'block')
    or any_mentions(warnings,    'block')
    or any_mentions(conflicts,   'block')
    or any_mentions(relaxations, 'fooblock')
    or any_mentions(warnings,    'fooblock')
    or any_mentions(conflicts,   'fooblock')
  h.assert_truthy(mentioned,
    'expected a relaxation/warning naming the FooBlock self-block conflict with lock')
end)
