# Item DB (lazy)

## Architecture

`data/items_merged.lua` is a lazy lookup. It composes two sources at
`lookup(name)` time:

1. **`data/items_overrides.lua`** — curated bedrock. Full schema for items
   tests / endgame need without windower; hidden-stat deltas (REMA mythics,
   relics with afterglow, multi-skill expansions) for items whose tooltip
   text doesn't carry the real values.
2. **Runtime parse** — when `_G.windower` is loaded:
   - `windower.res.items[id]` supplies `slots` (bitmask), `level`, `jobs`.
   - `windower.res.item_descriptions[id].en` is parsed by `lib/desc_parser`
     into a stat table.
   - Override `stats` win per-key when both sources provide a value.

A session cache keys on lowercase item name; misses cache as `false` so
unknown items don't re-parse.

## Returned entry shape

```lua
{
  stats     = { KEY = value, ... },     -- merged
  slots     = { 'head', ... },          -- equippable slot names
  level     = N or nil,
  jobs      = bitmask | table | nil,    -- raw res.items.jobs
  unique    = bool or nil,
  blocks    = { 'legs', ... } or nil,
  aug_slots = { ... } or nil,
  latents   = { ... } or nil,
}
```

Stat keys come from `data/stats.lua`. Percentages stored as floats:
`HASTE = 0.06` means 6% (not 60).

## What to put in items_overrides.lua

Three classes of entries:

1. **Curated-with-slots** — full schema. Used for items that must be
   resolvable in pure-Lua tests (no `windower`), or whose curated stats
   should always supersede the tooltip (REMA, JSE +3 sets, multi-skill
   fans like Stikini Ring).
2. **Hidden-stat deltas** — `{stats = {KEY=value, ...}}` only. Layered on
   top of `desc_parser` output for items whose tooltip text under-reports
   stats: REMA mythics with bare DMG/Delay, relics whose afterglow doubles
   the listed value, "All magic skills +N" prose that fans out per-skill.
3. **Augment-cape paths** — `{slots, stats={}, aug_slots={...}}`. Stats come
   from the user's augments at scan time via `lib/stat_overlay`.

## Adding items

For most items you do **not** need to touch `items_overrides.lua` — the
runtime parser handles ordinary tooltips. Only add overrides when:

- The item must work in tests (synthetic items via `fixtures_synthetic` are
  preferred for solver behaviour tests; only fixture items shared across
  many tests need to live here).
- The tooltip text is incomplete (`Adds "Refresh" effect`, REMA bare DMG,
  relic afterglow, multi-skill fans).
- The item carries `unique`, `blocks`, or `aug_slots` metadata that the
  scanner can't infer.
