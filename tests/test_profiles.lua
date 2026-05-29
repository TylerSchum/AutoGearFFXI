local h = require('tests/harness')
local profiles = require('addon/AutoGear/lib/profiles')

h.group('profiles')

h.test('defaults are loaded', function()
  local p = profiles.get('tp.attack_capped')
  h.assert_truthy(p)
  h.assert_eq(p.set_type, 'engaged')
end)

h.test('idle profile caps PDT and MDT', function()
  local p = profiles.get('idle.default')
  h.assert_truthy(p.constraints.PDT)
  h.assert_near(p.constraints.PDT.max, -0.50)
  h.assert_truthy(p.constraints.MDT)
  h.assert_near(p.constraints.MDT.max, -0.50)
end)

h.test('fc profile has FC cap', function()
  local p = profiles.get('fc.default')
  h.assert_near(p.constraints.FC.max, 0.80)
end)

h.test('list returns sorted profile names', function()
  local list = profiles.list()
  h.assert_truthy(#list > 5)
  for i = 2, #list do
    h.assert_truthy(list[i-1] < list[i], 'profiles must be sorted')
  end
end)

h.test('validate accepts known stat keys', function()
  local ok = profiles.validate({
    set_type = 'engaged',
    constraints = { HASTE = { max = 0.25 } },
    objective = { DA = 1.0 },
  })
  h.assert_truthy(ok)
end)

h.test('validate rejects unknown stat keys', function()
  local ok, err = profiles.validate({
    set_type = 'engaged',
    constraints = { BOGUS = { max = 1 } },
  })
  h.assert_falsy(ok)
  h.assert_contains(err, 'BOGUS')
end)
