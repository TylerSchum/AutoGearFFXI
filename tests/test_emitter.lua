local h = require('tests/harness')
local emitter = require('addon/AutoGear/lib/emitter')

h.group('emitter')

local sample_assignment = {
  head = { id = 28395, name = 'Malignance Chapeau', augments = {} },
  body = { id = 28543, name = "Rosmerta's Cape",    augments = { 'DEX+20', 'Accuracy+20 Attack+20' } },
  ring1 = { id = 28546, name = 'Defending Ring', augments = {} },
}

h.test('format emits return function header', function()
  local body = emitter.format({
    job = 'WAR', char = 'Test', inventory_hash = 'abc',
    autogear_version = '0.1.0',
    sets = { { path = 'sets.engaged', assignment = sample_assignment } },
  })
  h.assert_contains(body, 'return function(sets, set_combine)')
  h.assert_contains(body, 'end')
end)

h.test('format emits set path', function()
  local body = emitter.format({
    job = 'WAR',
    sets = { { path = 'sets.engaged', assignment = sample_assignment } },
  })
  h.assert_contains(body, 'sets.engaged = {')
end)

h.test('format quotes plain item names', function()
  local body = emitter.format({
    job = 'WAR',
    sets = { { path = 'sets.idle', assignment = { head = { name = 'Malignance Chapeau', augments = {} } } } },
  })
  h.assert_contains(body, "head='Malignance Chapeau'")
end)

h.test('format emits augment table verbatim', function()
  local body = emitter.format({
    job = 'WAR',
    sets = { { path = 'sets.idle', assignment = sample_assignment } },
  })
  h.assert_contains(body, "name='Rosmerta\\'s Cape'")
  h.assert_contains(body, "'DEX+20'")
  h.assert_contains(body, "'Accuracy+20 Attack+20'")
end)

h.test('format ensures parent namespaces', function()
  local body = emitter.format({
    job = 'WAR',
    sets = {
      { path = "sets.precast.WS['Savage Blade']", assignment = sample_assignment },
    },
  })
  h.assert_contains(body, 'sets.precast = sets.precast or {}')
end)

h.test('parent namespace emitted once per chain', function()
  local body = emitter.format({
    job = 'WAR',
    sets = {
      { path = "sets.precast.WS['Savage Blade']", assignment = sample_assignment },
      { path = "sets.precast.WS['Aeolian Edge']", assignment = sample_assignment },
    },
  })
  local count = 0
  for _ in body:gmatch('sets%.precast = sets%.precast or {}') do count = count + 1 end
  h.assert_eq(count, 1, 'parent namespace duplicated')
end)
