require 'util'
require 'util/logger'
require 'util/pickup'
require 'util/orientation'
require 'controllers/tasks/gatherResourcesTask'
require 'controllers/tasks/placeBuildingTask'
require 'controllers/tasks/craftRecipeTask'
require 'controllers/tasks/moveToPointTask'
require 'controllers/tasks/build_blueprint_task'
require 'controllers/tasks/mine_entity_task'
require 'controllers/tasks/clear_area_task'
require 'controllers/tasks/build_building_task'
require 'controllers/tasks/fuel_building_task'
require 'controllers/tasks/feed_machine_task'
require 'controllers/tasks/wait_for_output_task'
require 'controllers/tasks/hand_smelt_task'
require 'controllers/tasks/collect_blueprint_output_task'
require 'controllers/tasks/take_from_chest_task'
require 'controllers/tasks/make_room_task'
require 'controllers/tasks/research_trigger_task'
require 'controllers/tasks/research_task'
require 'controllers/tasks/stage_task'
require 'controllers/tasks/lay_belt_task'
require 'controllers/tasks/milestone_goal_task'
require 'controllers/tasks/rebuild_blueprint_task'
require 'controllers/managers/chest_resource_source'
require 'controllers/managers/research_resource_source'
require 'controllers/blueprints/library'
require 'controllers/managers/resource_manager'
require 'controllers/milestone'
require 'controllers/splits_gui'
require 'controllers/goalMachine'

-- Every class whose instances end up in `storage` must be registered, otherwise
-- they come back from a save as plain tables without methods and the bot
-- crashes on the first tick after loading. `__index` is set up front because
-- `Class:new()` only sets it lazily, and that may not have happened yet in a
-- freshly loaded game.
local persistent_classes = {
  Task = Task,
  GoalMachine = GoalMachine,
  ResourceManager = ResourceManager,
  ResourceSource = ResourceSource,
  GroundResourceSource = GroundResourceSource,
  TreeResourceSource = TreeResourceSource,
  CraftResourceSource = CraftResourceSource,
  BlueprintResourceSource = BlueprintResourceSource,
  ChestResourceSource = ChestResourceSource,
  ResearchResourceSource = ResearchResourceSource,
  HandSmeltResourceSource = HandSmeltResourceSource,
  Blueprint = Blueprint,
  GatherResourceTask = GatherResourceTask,
  PlaceBuildingTask = PlaceBuildingTask,
  CraftRecipeTask = CraftRecipeTask,
  MoveToPointTask = MoveToPointTask,
  BuildBlueprintTask = BuildBlueprintTask,
  MineEntityTask = MineEntityTask,
  MineResourceTask = MineResourceTask,
  ClearAreaTask = ClearAreaTask,
  BuildBuildingTask = BuildBuildingTask,
  FuelBuildingTask = FuelBuildingTask,
  FeedMachineTask = FeedMachineTask,
  WaitForOutputTask = WaitForOutputTask,
  HandSmeltTask = HandSmeltTask,
  ResearchTriggerTask = ResearchTriggerTask,
  ResearchTask = ResearchTask,
  MilestoneGoalTask = MilestoneGoalTask,
  StageTask = StageTask,
  LayBeltTask = LayBeltTask,
  LayPolesTask = LayPolesTask,
  ConnectPowerTask = ConnectPowerTask,
  CollectBlueprintOutputTask = CollectBlueprintOutputTask,
  TakeFromChestTask = TakeFromChestTask,
  MakeRoomTask = MakeRoomTask,
  RebuildBlueprintTask = RebuildBlueprintTask,
}
for name, class in pairs(persistent_classes) do
  class.__index = class
  script.register_metatable(name, class)
end

-- Entry points shared by the event handlers below and by the tests.
AIMod = { classes = persistent_classes }

-- The plan whose build order (blueprints/orders.lua) a new bot follows, and the
-- milestone it researches up to.
AIMod.DEFAULT_ORDER = "base";
AIMod.DEFAULT_MILESTONE = "oil-gathering";

-- The way the base is laid out: every blueprint is built turned that way and the lines run along it
-- (util/orientation.lua). `turns` 0..3 make the lines run south, west, north, east; `mirror` flips
-- every blueprint left-right first. Set before the first blueprint is built; nothing turned by default.
function AIMod.set_orientation(turns, mirror)
  storage.orientation = Orientation.normal{turns=turns, mirror=mirror};
end

function AIMod.init_storage()
  storage.resource_managers = storage.resource_managers or {};
  storage.goal_machines = storage.goal_machines or {};
  -- per player: "build order done" announced. Kept in storage rather than in a
  -- Lua local so every client agrees (no desyncs).
  storage.goals_done = storage.goals_done or {};
end

function AIMod.default_goals()
  return { MilestoneGoalTask:new{order=AIMod.DEFAULT_ORDER,
    milestone=AIMod.DEFAULT_MILESTONE} };
end

-- The build order is through and its research done: say so once.
function AIMod.goals_done(player)
  if(storage.goals_done[player.index]) then
    return;
  end
  storage.goals_done[player.index] = true;
  local failed = storage.failed_goals and storage.failed_goals[player.index];
  if(failed and #failed > 0) then
    player.print("Finished the build order, could not build: " .. table.concat(failed, ", "));
  else
    player.print("Completed the build order");
  end
end

function AIMod.setup_bot(player)
  local resource_manager = ResourceManager:new();

  local goal_machine = GoalMachine:new();
  goal_machine:pushStart(AIMod.default_goals());

  storage.resource_managers[player.index] = resource_manager;
  storage.goal_machines[player.index] = goal_machine;
end

function AIMod.tick_bot(player, machine)
  if(not machine:achieved{ player=player }) then
    -- the stack first: a stuck step dropped, an urgent upkeep put on top
    JamTimeout.tick(player, machine);
    Preempt.tick(player, machine);
    CraftWait.tick(player, machine);
    Pickup.tick(player);
    Precraft.tick(player, machine);
    QueueResearch.tick(player, machine);
    ReadBase.tick(player, machine);
    UpkeepQueue.tick(player, machine);
    machine:tick{ player=player }
  end
end

-- Whether the bot can walk, mine and craft: not while the player is dead, in a cutscene, in the editor or looks at
-- the map. With the map open the player still has a character but no inventory (controller "remote"), and a task
-- crashed on it (2026-12-22). The bot waits till it is closed.
function AIMod.can_act(player)
  return player.character ~= nil and player.controller_type == defines.controllers.character;
end

script.on_init(AIMod.init_storage)
script.on_configuration_changed(AIMod.init_storage)

script.on_event(defines.events.on_player_created, function(event)
  AIMod.setup_bot(game.get_player(event.player_index));
end);

-- Ore ran out somewhere: the rebuild_depleted rule looks for drills of ours
-- left without ore. Only noted here: the rule decides between the steps.
script.on_event(defines.events.on_resource_depleted, function(event)
  storage.ore_depleted = storage.ore_depleted or event.tick;
end)

-- The splits panel: the tick a milestone is reached kept, the panel brought
-- up to date once a second.
script.on_event(defines.events.on_research_finished, function(event)
  SplitsGui.research_finished(event.research.name, event.tick);
end)

script.on_nth_tick(60, function(event)
  for i, player in pairs(game.connected_players) do
    SplitsGui.update(player);
  end
end)

-- Answers to MoveToPointTask's pathfinder requests; the task picks its own up.
script.on_event(defines.events.on_script_path_request_finished, function(event)
  storage.path_results = storage.path_results or {};
  storage.path_results[event.id] = {path=event.path, try_again_later=event.try_again_later};
end)

script.on_event(defines.events.on_tick, function(event)
  for i, machine in pairs(storage.goal_machines) do
    local player = game.get_player(i);

    if(player and player.valid and AIMod.can_act(player)) then
      AIMod.tick_bot(player, machine)
    end
  end
end)
