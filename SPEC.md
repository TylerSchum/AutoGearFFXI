AutoGear — Acceptance Criteria
Goal

Provide a low-friction system for automatically generating and maintaining GearSwap-compatible equipment sets based on a player’s currently owned gear, augments, and configurable combat assumptions.

The system should eliminate most manual Lua maintenance while remaining transparent, deterministic, and non-automated with respect to gameplay actions.

Core Outcomes
Inventory Awareness

The system shall:

Detect and parse all accessible equipped and stored gear
Detect augments and stat variations
Support live rescanning on:
login
job change
inventory changes
manual rebuild command

The system shall maintain an accurate representation of currently owned usable equipment.

Automatic Set Generation

The system shall automatically generate valid sets for supported jobs and actions.

At minimum, support:

Idle
DT/PDT/MDT
TP/engaged
Fast Cast
Weapon Skills
Midcast
Job Abilities

Generated sets must be GearSwap-compatible.

Constraint-Aware Optimization

Set generation shall account for:

Stat caps
Thresholds
Tiered mechanics
Required minimums

Examples include:

Accuracy targets
Haste caps
Dual Wield thresholds
Damage Taken caps
Fast Cast caps
Snapshot caps
Store TP breakpoints

The optimizer must prioritize satisfying constraints before maximizing secondary value.

Contextual Profiles

The system shall support configurable optimization contexts.

Examples:

Attack capped
Uncapped attack
High accuracy content
Defensive hybrid
Low-man
Specific endgame content assumptions

Different contexts must produce different generated sets where appropriate.

Deterministic Behavior

Given identical:

inventory
augments
configuration
context

the system shall produce identical results.

Behavior must be predictable and reproducible.

Minimal User Maintenance

The user shall not be required to:

manually edit Lua for normal upgrades
manually update item names
manually rebuild sets after gear acquisition
manually track wardrobe location changes

The system should automatically adapt to inventory changes.

Override Support

Users shall be able to:

lock specific items
exclude items
define minimum stat requirements
prioritize preferred stats or playstyles

User overrides must persist across rebuilds.

Safety and Scope

The system shall:

generate equipment configurations only
not automate combat decisions
not automate movement or gameplay
remain within the scope of UI/configuration assistance
Output Requirements

The system shall produce:

valid GearSwap-compatible set definitions
readable generated output
reload-safe updates
incremental updates where possible

Generated output should be human-readable and editable.

Performance Expectations

Typical rebuild operations should complete within a reasonable interactive timeframe during gameplay.

Inventory rescanning and set regeneration should not meaningfully interrupt gameplay or client responsiveness.

UX Expectations

The experience should feel:

automatic
low-maintenance
transparent
reliable
minimally intrusive

A successful implementation should allow a player to acquire new gear and immediately benefit from improved sets without manual Lua maintenance.

Live Debug and Diff Visibility

The system shall provide an optional live debug mode that surfaces real-time set activity and change notifications.

Live Set Inspection

While debug mode is active, the system shall:

display the currently equipped set name as GearSwap action events fire
show per-slot equipped items for the active set
show aggregated stat totals for the active set
identify the trigger source (precast, midcast, aftercast, status change, manual)

Set Change Diff Popup

When inventory changes cause one or more generated sets to be rebuilt, the system shall:

display a popup or chat notification listing which sets changed
show a per-slot diff (previous item -> new item) for each changed set
show the delta in optimized stats for each changed set
indicate which sets were unaffected
allow the user to dismiss, accept, or revert the change

Controls

The user shall be able to:

toggle debug mode on or off via command
recall the most recent diff
filter diff output by set type (idle, TP, WS, etc.)

Non-Intrusiveness

Debug and diff features must:

be opt-in
not affect set generation or game behavior when disabled
not meaningfully impact performance when enabled

Bank Upgrade Suggestions

The system shall scan non-equipped storage on job-relevant events and surface gear that would improve current sets.

Trigger Events

The system shall evaluate bank contents on:

job change
subjob change
level up
manual trigger command

Scan Scope

The system shall inspect all accessible non-active storages, including:

Mog Safe / Safe 2
Storage
Locker
Mog Satchel
Mog Sack
Mog Case

Items unusable by current main/sub job and level shall be excluded.

Upgrade Detection

For each candidate item, the system shall:

evaluate it against generated sets for the active job and context
identify which sets would change if the item were moved to an active wardrobe
compute the stat delta versus the item it would replace
ignore items that yield no improvement

Suggestion Window

The system shall display a compact window listing:

item name and current storage location
which set(s) it would improve
slot it would occupy
stat delta summary
required action (e.g. move from Storage to Wardrobe)

Dismissal and Persistence

The user shall be able to:

dismiss individual suggestions
suppress an item from future suggestions
re-trigger the scan manually

Suppressed items must persist across sessions until cleared.