local h = require('tests/harness')
local solver   = require('addon/AutoGear/lib/solver')
local overlay  = require('addon/AutoGear/lib/stat_overlay')
local items_db = require('addon/AutoGear/data/items_merged')
local stats    = require('addon/AutoGear/data/stats')
local profiles = require('addon/AutoGear/lib/profiles')
local fixtures = require('tests/fixtures')

h.group('solver')

local function make_ctx(scan)
  return {
    job        = 'WAR',
    level      = 99,
    items_db   = items_db,
    stats_keys = stats,
    scan       = scan,
    overlay    = overlay,
  }
end

h.test('returns assignment for engaged set', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local result = solver.build_set(ctx, profiles.get('tp.attack_capped'))
  h.assert_truthy(result.assignment)
  h.assert_truthy(result.assignment.head or result.assignment.body, 'some armor slots filled')
end)

h.test('rings are distinct items (unique flag respected)', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local result = solver.build_set(ctx, profiles.get('tp.attack_capped'))
  local r1, r2 = result.assignment.ring1, result.assignment.ring2
  if r1 and r2 then
    local db1 = items_db[r1.id]
    if db1 and db1.unique then
      h.assert_truthy(r1.id ~= r2.id, 'unique rings must not duplicate')
    end
  end
end)

h.test('earrings are distinct items (unique flag respected)', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local result = solver.build_set(ctx, profiles.get('tp.attack_capped'))
  local e1, e2 = result.assignment.ear1, result.assignment.ear2
  if e1 and e2 then
    local db1 = items_db[e1.id]
    if db1 and db1.unique then
      h.assert_truthy(e1.id ~= e2.id, 'unique earrings must not duplicate')
    end
  end
end)

h.test('deterministic across runs (same input → same output)', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local r1 = solver.build_set(ctx, profiles.get('tp.attack_capped'))
  local r2 = solver.build_set(ctx, profiles.get('tp.attack_capped'))
  for slot, item in pairs(r1.assignment) do
    h.assert_truthy(r2.assignment[slot], 'slot '..slot..' present in second run')
    h.assert_eq(r2.assignment[slot].id, item.id, 'slot '..slot..' same item id')
  end
end)

h.test('respects excludes', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local p = profiles.get('tp.attack_capped')
  -- Clone with exclude
  local p2 = { set_type = p.set_type, constraints = p.constraints, objective = p.objective,
               excludes = { 'Petrov Ring' }, locks = p.locks }
  local r = solver.build_set(ctx, p2)
  for _, item in pairs(r.assignment) do
    h.assert_truthy(item.name ~= 'Petrov Ring', 'excluded item appeared in set')
  end
end)

h.test('respects locks', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local p = profiles.get('tp.attack_capped')
  -- Find a ring fixture
  local locked_ring
  for _, owned in ipairs(fixtures.basic_wardrobe) do
    if owned.name == 'Defending Ring' then locked_ring = owned end
  end
  h.assert_truthy(locked_ring, 'fixture missing Defending Ring')
  local p2 = { set_type = p.set_type, constraints = p.constraints, objective = p.objective,
               excludes = {}, locks = { ring1 = locked_ring } }
  local r = solver.build_set(ctx, p2)
  h.assert_eq(r.assignment.ring1.id, locked_ring.id)
end)

h.test('idle profile assigns DT items', function()
  local ctx = make_ctx(fixtures.basic_wardrobe)
  local r = solver.build_set(ctx, profiles.get('idle.default'))
  -- Body should be Malignance Tabard (highest DT contribution available)
  h.assert_truthy(r.assignment.body)
  h.assert_eq(r.assignment.body.name, 'Malignance Tabard')
end)
