-- harness.lua — minimal test runner. Pure Lua 5.1.
-- Usage:  lua tests/run.lua

local M = {}

local total, passed, failed = 0, 0, 0
local current_group

function M.group(name)
  current_group = name
  io.write(('\n# %s\n'):format(name))
end

function M.test(name, fn)
  total = total + 1
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    io.write(('  pass  %s\n'):format(name))
  else
    failed = failed + 1
    io.write(('  FAIL  %s — %s\n'):format(name, tostring(err)))
  end
end

function M.assert_eq(a, b, msg)
  if a ~= b then
    error(('assert_eq: %s ~= %s%s'):format(tostring(a), tostring(b), msg and ('  ('..msg..')') or ''), 2)
  end
end

function M.assert_near(a, b, eps, msg)
  eps = eps or 1e-6
  if math.abs(a - b) > eps then
    error(('assert_near: %s ~= %s (eps %s)%s'):format(a, b, eps, msg and ('  ('..msg..')') or ''), 2)
  end
end

function M.assert_truthy(v, msg)
  if not v then error('assert_truthy failed'..(msg and (': '..msg) or ''), 2) end
end

function M.assert_falsy(v, msg)
  if v then error('assert_falsy failed'..(msg and (': '..msg) or ''), 2) end
end

function M.assert_contains(haystack, needle, msg)
  if type(haystack) == 'string' then
    if not haystack:find(needle, 1, true) then
      error(('assert_contains: %q does not contain %q%s'):format(haystack, needle, msg and ('  ('..msg..')') or ''), 2)
    end
  elseif type(haystack) == 'table' then
    for _, v in pairs(haystack) do
      if v == needle then return end
    end
    error('assert_contains: needle not in table'..(msg and ('  ('..msg..')') or ''), 2)
  else
    error('assert_contains: unsupported haystack type', 2)
  end
end

function M.summary()
  io.write(('\n%d tests | %d pass | %d fail\n'):format(total, passed, failed))
  return failed == 0
end

return M
