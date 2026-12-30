--[[
  Runs the unit tests in tests/unit/ inside Factorio. Not loaded by the mod
  itself: `tools/run-headless.ps1 -Unit` copies the mod to a temp folder,
  appends `require 'tests/unit_runner'` to the copy's control.lua and starts
  `factorio --test-scenario AIMod/AIPlay`. The bot is switched off, the tests
  run on the first tick and script.finish_test reports the result.

  To add a test file: create tests/unit/<name>_test.lua and list it below
  (Factorio's require can't list directories).
]]
local T = require 'tests/lib/testing'
require 'tests/lib/fixtures'

require 'tests/unit/goal_machine_test'
require 'tests/unit/recipes_test'
require 'tests/unit/pipes_test'
require 'tests/unit/refinery_advanced_test'
require 'tests/unit/lubricant_test'
require 'tests/unit/gather_craft_test'
require 'tests/unit/resource_manager_test'
require 'tests/unit/blueprint_library_test'
require 'tests/unit/build_test'
require 'tests/unit/movement_test'
require 'tests/unit/inventory_test'
require 'tests/unit/mine_entity_test'
require 'tests/unit/waiting_test'
require 'tests/unit/hand_smelt_test'
require 'tests/unit/production_test'
require 'tests/unit/blueprint_source_test'
require 'tests/unit/research_test'
require 'tests/unit/build_order_test'
require 'tests/unit/pickup_test'
require 'tests/unit/blueprint_string_test'
require 'tests/unit/power_test'
require 'tests/unit/science_test'
require 'tests/unit/green_science_test'
require 'tests/unit/stages_test'
require 'tests/unit/milestone_test'
require 'tests/unit/stage_task_test'
require 'tests/unit/belt_test'
require 'tests/unit/rules_test'
require 'tests/unit/feed_assemblers_test'
require 'tests/unit/stack_rules_test'
require 'tests/unit/partial_blueprint_test'
require 'tests/unit/connect_belts_test'
require 'tests/unit/precraft_test'
require 'tests/unit/craft_wait_test'
require 'tests/unit/splits_gui_test'
require 'tests/unit/ratios_test'
require 'tests/unit/capacity_test'
require 'tests/unit/wall_hold_test'
require 'tests/unit/lab_plan_test'
require 'tests/unit/orientation_test'
require 'tests/unit/mini_mall_test'
require 'tests/unit/router_test'
require 'tests/unit/floorplan_test'
require 'tests/unit/smelter_pair_test'
require 'tests/unit/replace_burners_test'
require 'tests/unit/refuse_test'
require 'tests/unit/held_test'
require 'tests/unit/read_base_test'
require 'tests/unit/upkeep_queue_test'
require 'tests/unit/red_line_test'
require 'tests/unit/blue_science_test'
require 'tests/unit/utility_science_test'
require 'tests/unit/production_science_test'
require 'tests/unit/rocket_test'
require 'tests/unit/coal_line_test'
require 'tests/unit/expedition_test'
require 'tests/unit/coal_bus_test'
require 'tests/unit/chests_test'
require 'tests/unit/chips_test'
require 'tests/unit/recorder_test'
require 'tests/unit/saver_test'

-- shared state every test starts without
T.global_before[#T.global_before + 1] = function()
  storage.resource_managers = {}
  storage.goal_machines = {}
  storage.unreachable = nil
  storage.path_results = nil
  storage.failed_goals = nil
  storage.not_built = nil
  storage.room_failed_at = nil
  storage.hand_furnaces = nil
  storage.hand_furnace_builds = nil
  storage.goals_done = {}
  storage.rules_off = nil
  storage.ore_depleted = nil
  storage.wire_poles_check = nil
  storage.milestone_ticks = nil
end

-- the bot must not play while the tests poke at the game
script.on_event(defines.events.on_tick, function(event)
  script.on_event(defines.events.on_tick, nil)
  local passed = T.run(function(line) log("[unit] " .. line) end)
  script.finish_test(passed)
end)
