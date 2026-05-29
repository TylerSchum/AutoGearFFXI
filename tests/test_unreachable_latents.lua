-- test_unreachable_latents.lua
--
-- EXPECTED TO FAIL until LOW-2 fix lands.
--
-- The latent activation system supports HP_UNDER_PERCENT and MP_UNDER_PERCENT
-- tagged latents (see items_lsb.lua entries for Amakura, Carapace Helm,
-- Bedivere's Hose, etc.). The solver, however, never sets the runtime
-- context flags that would make these tags fire — so the latent stats are
-- never applied to item scores, and HP-thresholded gear is silently mis-ranked.
--
-- Test: build a ctx with player.hp_pct = 50 and an item with a
-- HP_UNDER_PERCENT(param=75) latent. The solver should apply that latent's
-- stat when the player's HP is below the threshold.

local h      = require('tests/harness')
local fs     = require('tests/fixtures_synthetic')
local solver = require('addon/AutoGear/lib/solver')

h.group('hp-under-latent-activation')

-- Build a ctx with an HP_UNDER_PERCENT latent on a head piece.
-- The latent adds ATT=50 only when player HP% < 75.
local function build(hp_pct)
  local defs = {
    { name='LatentHead', slots={'head'},
      stats={ ACC=10 },   -- base ACC so item is eligible (primary>0)
      opts={ latents={
        { kind='tagged', tag='HP_UNDER_PERCENT', param=75, stat='ATT', value=50 }
      } } },
    { name='Filler', slots={'body'}, stats={ ACC=5 } },
  }
  local scan, db_defs = {}, {}
  for _, d in ipairs(defs) do
    scan[#scan+1] = fs.owned(d.name)
    db_defs[d.name] = fs.entry(d.slots, d.stats, d.opts)
  end
  local ctx = fs.ctx{
    items_db = fs.mock_db(db_defs),
    scan     = scan,
    job      = 'WAR',
  }
  ctx.player = ctx.player or {}
  ctx.player.hp_pct = hp_pct
  return ctx
end

h.test('HP_UNDER_PERCENT latent fires when player.hp_pct < param', function()
  local ctx = build(50)   -- player HP at 50% < latent threshold 75 → should fire
  local p = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { ACC = 0.05 },   -- score ACC so head piece equips
  }
  local r = solver.build_set(ctx, p)
  h.assert_truthy(r.assignment.head, 'precondition: head equipped')
  local att = (r.totals or {}).ATT or 0
  h.assert_truthy(att >= 50,
    ('HP_UNDER_PERCENT(75) latent must apply ATT=50 when hp_pct=50 (got ATT=%s)'):format(att))
end)

h.test('HP_UNDER_PERCENT latent does NOT fire when hp_pct >= param', function()
  local ctx = build(80)   -- player HP 80% > 75 → must NOT fire
  local p = {
    set_type    = 'engaged',
    constraints = {},
    objective   = { ACC = 0.05 },
  }
  local r = solver.build_set(ctx, p)
  h.assert_truthy(r.assignment.head, 'precondition: head equipped')
  local att = (r.totals or {}).ATT or 0
  h.assert_eq(att, 0,
    'HP_UNDER_PERCENT latent must NOT fire when hp_pct exceeds the threshold')
end)
