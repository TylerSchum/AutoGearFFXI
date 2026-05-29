return {
  last_scan = nil,
  inventory_hash = nil,
  scan_count = 0,
  auto_regen = true,
  last_zone = nil,
  last_status_id = nil,
  in_combat = false,
  settings = nil,   -- populated at addon load via settings.load()
  last_diff = nil,       -- diff.diff_sets result from the most recent build
  last_emit_sets = nil,  -- previous build's emit_spec.sets (for next diff)
  last_suggestions = nil,     -- most recent bank-upgrade suggestions
  dismissed_suggestions = nil, -- session-only hidden suggestion item names
}
