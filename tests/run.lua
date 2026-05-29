#!/usr/bin/env lua
-- Test entry. Run from repo root:  luajit tests/run.lua

-- Make module paths resolve relative to repo root AND relative to addon dir
-- (so internal `require('data/stats')` inside profiles.lua etc. works).
package.path = table.concat({
  './?.lua',
  './?/init.lua',
  './addon/AutoGear/?.lua',
  './addon/AutoGear/?/init.lua',
}, ';') .. ';' .. package.path

local h = require('tests/harness')

require('tests/test_stat_overlay')
require('tests/test_profiles')
require('tests/test_solver')
require('tests/test_solver_constraints')
require('tests/test_solver_legality')
require('tests/test_solver_bis')
require('tests/test_solver_context')
require('tests/test_solver_monotonicity')
require('tests/test_subjob_spells')
require('tests/test_subjob_dot_dedup')
require('tests/test_ja_profile_set_types')
require('tests/test_build_orchestration')
require('tests/test_solver_crash_resistance')
require('tests/test_dw')
require('tests/test_emitter')
require('tests/test_settings')
require('tests/test_orphan_profiles')
require('tests/test_axis_direction_max_zero')
require('tests/test_ws_mod_stats')
require('tests/test_cure_potency_separation')
require('tests/test_dw_max_innate')
require('tests/test_utsusemi_profile_routing')
require('tests/test_domination_tiebreak')
require('tests/test_repair_paired_slots')
require('tests/test_profile_immutability')
require('tests/test_spec_minimum_entries')
require('tests/test_unique_dedup_by_name')
require('tests/test_slot2_only_items')
require('tests/test_empty_objective')
require('tests/test_overrides')
require('tests/test_suggest')

-- MED-9..LOW-5 failing-tests-first
require('tests/test_move_speed_max_not_sum')
require('tests/test_profile_validator')
require('tests/test_lock_blocks_conflict')
require('tests/test_pet_augments')
require('tests/test_depth3_path_emit')
require('tests/test_unreachable_latents')
require('tests/test_sub_dw_level_scaling')
require('tests/test_tiebreak_no_gaming')
require('tests/test_sa_ta_weights')
require('tests/test_desc_parser')
require('tests/test_engaged_tier_coverage')
require('tests/test_diff')

local ok = h.summary()
os.exit(ok and 0 or 1)
