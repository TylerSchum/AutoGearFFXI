local h = require('tests/harness')
local settings = require('addon/AutoGear/lib/settings')

h.group('settings')

-- Deep-equality helper (order-independent).
local function deep_eq(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= 'table' then return a == b end
  for k, v in pairs(a) do
    if not deep_eq(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end

h.test('defaults() returns independent copies', function()
  local a = settings.defaults()
  local b = settings.defaults()
  a.flags.auto_regen = false
  a.overrides.foo = 'bar'
  a.version = 99
  -- mutating `a` must not affect `b`
  h.assert_eq(b.flags.auto_regen, true)
  h.assert_eq(b.overrides.foo, nil)
  h.assert_eq(b.version, 1)
end)

h.test('defaults() schema skeleton present', function()
  local d = settings.defaults()
  h.assert_eq(d.version, 1)
  h.assert_eq(d.flags.auto_regen, true)
  h.assert_eq(d.flags.debug, false)
  h.assert_eq(type(d.overrides), 'table')
  h.assert_eq(type(d.contexts), 'table')
  h.assert_eq(type(d.suppressed), 'table')
end)

h.test('serialize → deserialize round-trips nested table', function()
  local t = {
    version = 1,
    flags = { auto_regen = true, debug = false },
    list = { 'a', 'b', 'c' },
    nested = { deep = { n = 42, pi = 3.5, ['weird key'] = 'val' } },
    nums = { 0, -7, 100000 },
    truth = true,
    falsey = false,
  }
  local s = settings.serialize(t)
  local r, err = settings.deserialize(s)
  h.assert_truthy(r, err)
  h.assert_truthy(deep_eq(t, r), 'round-trip mismatch')
  h.assert_truthy(deep_eq(r, t), 'round-trip mismatch (reverse)')
end)

h.test('serialize escapes quotes, backslashes, newlines', function()
  local t = {
    q = 'has "double" quotes',
    sq = "has 'single' quotes",
    bs = 'back\\slash',
    nl = 'line1\nline2',
    tab = 'a\tb',
    cr = 'a\rb',
  }
  local s = settings.serialize(t)
  local r, err = settings.deserialize(s)
  h.assert_truthy(r, err)
  h.assert_eq(r.q, 'has "double" quotes')
  h.assert_eq(r.sq, "has 'single' quotes")
  h.assert_eq(r.bs, 'back\\slash')
  h.assert_eq(r.nl, 'line1\nline2')
  h.assert_eq(r.tab, 'a\tb')
  h.assert_eq(r.cr, 'a\rb')
end)

h.test('serialize output is deterministic (byte-identical, sorted keys)', function()
  local t = {
    zebra = 1, apple = 2, mango = 3,
    nested = { z = 1, a = 2, m = 3 },
    arr = { 10, 20, 30 },
  }
  local s1 = settings.serialize(t)
  local s2 = settings.serialize(t)
  h.assert_eq(s1, s2, 'serialize not deterministic')
  -- sorted: apple before mango before zebra at top level
  local ia = s1:find('apple', 1, true)
  local im = s1:find('mango', 1, true)
  local iz = s1:find('zebra', 1, true)
  h.assert_truthy(ia < im and im < iz, 'keys not sorted alphabetically')
end)

h.test('serialize skips non-serializable values gracefully', function()
  local t = { keep = 1, fn = function() end, ud = io.stdout }
  local s = settings.serialize(t)  -- must not crash
  local r, err = settings.deserialize(s)
  h.assert_truthy(r, err)
  h.assert_eq(r.keep, 1)
  h.assert_eq(r.fn, nil)
  h.assert_eq(r.ud, nil)
end)

h.test('serialize emits return { ... } form', function()
  local s = settings.serialize(settings.defaults())
  h.assert_truthy(s:match('^return%s*{'), 'missing return { prefix')
end)

h.test('deserialize of corrupt string returns nil,err and does not raise', function()
  local r, err = settings.deserialize('this is not lua ){')
  h.assert_falsy(r)
  h.assert_truthy(err)
end)

h.test('deserialize of non-table source returns nil,err', function()
  local r, err = settings.deserialize('return 42')
  h.assert_falsy(r)
  h.assert_truthy(err)
end)

h.test('deserialize sandbox has no global access', function()
  -- Referencing a global resolves to nil in the empty env; calling it errors,
  -- which pcall must catch → nil,err (no raise).
  local r, err = settings.deserialize('return os.time()')
  h.assert_falsy(r)
  h.assert_truthy(err)
end)

h.test('load() with non-existent path returns defaults', function()
  local r = settings.load('Z:/definitely/not/a/real/path/nope.lua')
  h.assert_truthy(deep_eq(r, settings.defaults()), 'did not fall back to defaults')
end)

h.test('merge backfills missing sections onto defaults', function()
  -- Simulate an old file missing the `suppressed` section.
  local partial = settings.deserialize(settings.serialize({
    version = 1,
    flags = { auto_regen = false },  -- partial flags too
    overrides = { locked = { 'ring1' } },
  }))
  local merged = settings.merge(partial)
  h.assert_eq(merged.version, 1)
  h.assert_eq(merged.flags.auto_regen, false)  -- src wins
  h.assert_eq(merged.flags.debug, false)       -- backfilled from defaults
  h.assert_eq(type(merged.suppressed), 'table')  -- backfilled section
  h.assert_eq(type(merged.contexts), 'table')    -- backfilled section
  h.assert_eq(merged.overrides.locked[1], 'ring1')
end)

h.test('path() returns nil when windower absent', function()
  local saved = _G.windower
  _G.windower = nil
  local ok, p = pcall(settings.path)
  _G.windower = saved
  h.assert_truthy(ok, 'path() raised when windower absent')
  h.assert_eq(p, nil)
end)

h.test('save() returns false,no path when no path available', function()
  local saved = _G.windower
  _G.windower = nil
  local ok, err = settings.save(settings.defaults())  -- no windower, no path arg
  _G.windower = saved
  h.assert_falsy(ok)
  h.assert_eq(err, 'no path')
end)

-- ── windower-stubbed file IO round-trip (like test_emitter stubs) ───────────--
h.test('save → load round-trips via real file IO and merges', function()
  -- Stub a minimal windower so path() resolves under a writable temp dir.
  local tmpdir = os.getenv('TEMP') or os.getenv('TMP') or '.'
  tmpdir = tmpdir:gsub('\\', '/')
  local stub_addon_path = tmpdir .. '/autogear_settings_test/'
  -- ensure dir exists
  if package.config:sub(1,1) == '\\' then
    os.execute(('cmd /c mkdir "%s" 2>nul'):format((stub_addon_path .. 'data'):gsub('/', '\\')))
  else
    os.execute(('mkdir -p "%s" 2>/dev/null'):format(stub_addon_path .. 'data'))
  end

  local saved_windower = _G.windower
  _G.windower = { addon_path = stub_addon_path, add_to_chat = function() end }

  local ok_path = pcall(function()
    local p = settings.path()
    h.assert_truthy(p)
    h.assert_contains(p, 'data/user_settings.lua')

    local cfg = settings.defaults()
    cfg.flags.debug = true
    cfg.suppressed = { 'Annoying Drop', 'Other Item' }

    local ok, err = settings.save(cfg)
    h.assert_truthy(ok, tostring(err))

    local loaded = settings.load()
    h.assert_eq(loaded.flags.debug, true)
    h.assert_eq(loaded.flags.auto_regen, true)  -- preserved/backfilled
    h.assert_eq(loaded.suppressed[1], 'Annoying Drop')
    h.assert_eq(loaded.suppressed[2], 'Other Item')

    -- clean up
    os.remove(p)
  end)

  _G.windower = saved_windower
  h.assert_truthy(ok_path, 'windower-stubbed IO block raised')
end)

h.test('load() on corrupt file returns defaults without raising (warn)', function()
  local tmpdir = os.getenv('TEMP') or os.getenv('TMP') or '.'
  tmpdir = tmpdir:gsub('\\', '/')
  local p = tmpdir .. '/autogear_corrupt_settings.lua'
  local fh = io.open(p, 'w')
  fh:write('return ){ not lua at all')
  fh:close()

  -- logmsg.warn needs windower.add_to_chat; stub it.
  local saved_windower = _G.windower
  _G.windower = { add_to_chat = function() end }

  local ok = pcall(function()
    local r = settings.load(p)
    h.assert_truthy(deep_eq(r, settings.defaults()), 'corrupt file did not fall back to defaults')
  end)

  _G.windower = saved_windower
  os.remove(p)
  h.assert_truthy(ok, 'load() on corrupt file raised')
end)
