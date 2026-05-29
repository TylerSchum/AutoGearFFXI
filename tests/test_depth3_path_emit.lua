-- test_depth3_path_emit.lua
--
-- EXPECTED TO FAIL until LOW-1 fix lands.
--
-- SMN avatar Blood Pact (BP) paths can be three levels deep:
--   sets.midcast.pet.bp['Astral Flow']['Earthen Armor']
-- emitter.format() walks the dotted/bracketed path via a regex that only
-- splits on `.` and `[` — it does not properly track multiple bracketed
-- segments at the same depth, so the depth-3 parent chain is malformed
-- (or some intermediate `sets.midcast.pet.bp['Astral Flow']` parent is
-- never emitted as a `... or {}` initializer).
--
-- This test feeds emit_spec a depth-3 BP path and asserts:
--   1. The leaf assignment line `sets.midcast.pet.bp['Astral Flow']['Earthen Armor'] = { ... }`
--      appears in the output.
--   2. The depth-3 parent chain is properly initialized: the immediate
--      parent `sets.midcast.pet.bp['Astral Flow']` is emitted as
--      `... = ... or {}` before the leaf assignment.

local h       = require('tests/harness')
local emitter = require('addon/AutoGear/lib/emitter')

h.group('emitter-depth3-bp-path')

local sample_assignment = {
  head = { id = 28395, name = 'Convoker\'s Horn +3', augments = {} },
  body = { id = 28489, name = 'Convoker\'s Doublet +3', augments = {} },
}

h.test('format emits leaf at depth-3 BP path', function()
  local body = emitter.format({
    job = 'SMN', autogear_version = '0.1.0',
    sets = {
      { path = "sets.midcast.pet.bp['Astral Flow']['Earthen Armor']",
        assignment = sample_assignment },
    },
  })
  h.assert_contains(body,
    "sets.midcast.pet.bp['Astral Flow']['Earthen Armor'] = {",
    'depth-3 leaf assignment must appear in output')
end)

h.test('format initializes the depth-3 parent chain', function()
  local body = emitter.format({
    job = 'SMN', autogear_version = '0.1.0',
    sets = {
      { path = "sets.midcast.pet.bp['Astral Flow']['Earthen Armor']",
        assignment = sample_assignment },
    },
  })
  -- All intermediate parents must be initialized:
  --   sets.midcast            = sets.midcast            or {}
  --   sets.midcast.pet        = sets.midcast.pet        or {}
  --   sets.midcast.pet.bp     = sets.midcast.pet.bp     or {}
  --   sets.midcast.pet.bp['Astral Flow'] = sets.midcast.pet.bp['Astral Flow'] or {}
  h.assert_contains(body,
    'sets.midcast = sets.midcast or {}',
    'depth-1 parent must be initialized')
  h.assert_contains(body,
    'sets.midcast.pet = sets.midcast.pet or {}',
    'depth-2 parent must be initialized')
  h.assert_contains(body,
    'sets.midcast.pet.bp = sets.midcast.pet.bp or {}',
    'depth-3 parent must be initialized')
  h.assert_contains(body,
    "sets.midcast.pet.bp['Astral Flow'] = sets.midcast.pet.bp['Astral Flow'] or {}",
    'depth-3 bracketed parent must be initialized')
end)

h.test('writing depth-3 BP path to disk produces well-formed Lua', function()
  -- Use os.tmpname() and append .lua for a unique, well-located temp file.
  local tmp = os.tmpname()
  -- Some platforms (Windows POSIX wrappers) return a path with no extension
  -- — append .lua so loadfile is unambiguous.
  if not tmp:lower():match('%.lua$') then tmp = tmp .. '.lua' end

  local _, body = emitter.write({
    job = 'SMN', autogear_version = '0.1.0',
    sets = {
      { path = "sets.midcast.pet.bp['Astral Flow']['Earthen Armor']",
        assignment = sample_assignment },
    },
  }, tmp)

  -- Confirm leaf + parent chain are in the on-disk body, identical to format().
  h.assert_truthy(body, 'emitter.write must return body for inspection')
  h.assert_contains(body,
    "sets.midcast.pet.bp['Astral Flow']['Earthen Armor'] = {",
    'leaf assignment present in written file')
  h.assert_contains(body,
    "sets.midcast.pet.bp['Astral Flow'] = sets.midcast.pet.bp['Astral Flow'] or {}",
    'depth-3 bracketed parent initializer present in written file')

  -- Confirm the generated Lua actually parses (catches malformed brackets).
  local chunk, perr = loadfile(tmp)
  if not chunk then
    error('emitted file fails to parse as Lua: '..tostring(perr), 2)
  end
  os.remove(tmp)
end)
