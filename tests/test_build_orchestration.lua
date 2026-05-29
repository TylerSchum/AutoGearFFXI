-- test_build_orchestration.lua — CRIT-5
--
-- EXPECTED TO FAIL until CRIT-5 fix lands.
--
-- build.lua has zero tests. We need to make sure end-to-end orchestration
-- (player info → spec lookup → scan → per-set solve → emit) does not
-- crash when given a minimal stubbed environment. The current state may
-- well crash because:
--   * `windower` global is nil under luajit
--   * `_addon` global is nil
--   * `windower.send_command('gs reload')` will explode unless reload=false
--   * `emitter.write` expects an output path it can actually write to
--
-- We stub all of these and confirm M.build(state, opts) returns truthy or
-- at minimum does not raise an error.

local h = require('tests/harness')

h.group('build orchestration smoke (CRIT-5)')

-- ── 1. Stub windower BEFORE requiring build (build's deps read it). ────────
_G.windower = _G.windower or {}
_G.windower.ffxi = _G.windower.ffxi or {}
_G.windower.ffxi.get_player = function()
  return {
    name           = 'Tester',
    main_job       = 'WAR',
    main_job_level = 99,
    sub_job        = 'NIN',
    sub_job_level  = 49,
  }
end
_G.windower.send_command = function(_) end
_G.windower.add_to_chat  = function(_, _) end

_G._addon = _G._addon or { version = 'test' }

-- ── 2. Stub scanner before build.lua require()s it. ────────────────────────
package.loaded['lib/scanner'] = {
  scan = function()
    return { items = {}, hash = 'deadbeef' }, nil
  end,
}

-- ── 3. Stub emitter to skip filesystem writes. ─────────────────────────────
package.loaded['lib/emitter'] = {
  write = function(_, out_path)
    return out_path or '/tmp/test_out.lua'
  end,
  default_path = function(char, job)
    return ('/tmp/AutoGear_%s_%s.lua'):format(char or 'X', job or 'X')
  end,
}

-- Now require build (it pulls in the stubbed modules above).
local build = require('addon/AutoGear/lib/build')

h.test('M.build smokes through with stubs (no crash, returns truthy)', function()
  local ok, err = pcall(function()
    local state = {}
    local opts  = {
      job      = 'WAR',
      out_path = '/tmp/test_out.lua',
      reload   = false,
    }
    local result, info = build.build(state, opts)
    -- Either path is acceptable as long as it didn't raise:
    --   * (true, '/tmp/...')   — full happy path
    --   * (false, 'reason')    — graceful failure
    -- We assert NON-NIL return so an accidental `return nil` is caught.
    h.assert_truthy(result ~= nil,
      'build.build returned nil — should be true/false')
    -- If the orchestration succeeded, info should be a path-like string.
    if result == true then
      h.assert_truthy(type(info) == 'string', 'success path returns out_path string')
    end
  end)
  h.assert_truthy(ok, 'build.build raised: '..tostring(err))
end)

h.test('M.build does not invoke gs reload when opts.reload=false', function()
  local reload_called = false
  local prev_send = _G.windower.send_command
  _G.windower.send_command = function(cmd)
    if type(cmd) == 'string' and cmd:find('gs reload', 1, true) then
      reload_called = true
    end
  end
  pcall(function()
    build.build({}, { job='WAR', out_path='/tmp/test_out.lua', reload=false })
  end)
  _G.windower.send_command = prev_send
  h.assert_falsy(reload_called,
    'opts.reload=false must suppress send_command("gs reload")')
end)

h.test('M.build with unsupported job returns false + error message', function()
  local ok, err = pcall(function()
    local result, info = build.build({},
      { job='XYZ', out_path='/tmp/test_out.lua', reload=false })
    h.assert_eq(result, false, 'unsupported job must return false')
    h.assert_truthy(type(info) == 'string', 'must return an error message')
  end)
  h.assert_truthy(ok, 'build.build crashed on unsupported job: '..tostring(err))
end)
