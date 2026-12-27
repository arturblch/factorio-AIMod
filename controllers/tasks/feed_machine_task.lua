require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/unreachable'
require 'controllers/tasks/moveToPointTask'
require 'controllers/tasks/gatherResourcesTask'

--[[
  FeedMachineTask
  Walks to a machine of ours (a chest, a lab) and puts items from the inventory into it, gathered first when the
  inventory has none.
   - building: table; a blueprint building definition, its `entity` is the machine (resolved when the task runs)
   - item: string; what to put in
   - amount: number; how much it holds when done
   - at_hand_only: boolean; (Optional) with none left in the inventory it is done, instead of gathering more
  FuelBuildingTask: the same for the fuel slot of a burner, with `fuel` in place of `item`.
]]
FeedMachineTask = Task:new{class="FeedMachineTask", verb="feed"}
FuelBuildingTask = FeedMachineTask:new{class="FuelBuildingTask", verb="fuel"}
local MAX_WALKS = 5;

local function log(self, message, level) Logger.makeLogger(self.class)(message, level); end

local function target(self)
  local entity = self.building and self.building.entity;
  if(entity and entity.valid) then
    return entity;
  end
  return nil;
end

function FeedMachineTask:achieved (args)
  return self.done or target(self) == nil;
end

function FeedMachineTask:toString()
  local entity = target(self);
  return self.class .. " - " .. self.amount .. " " .. (self.item or self.fuel) .. " into " ..
    (entity and (entity.name .. " (" .. entity.position.x .. ", " .. entity.position.y .. ")") or "?");
end

function FeedMachineTask:needs (args)
  if(self.done) then
    return nil;
  end
  return {[self.item or self.fuel] = self.amount};
end

function FeedMachineTask:tick (args)
  local player, item = args.player, self.item or self.fuel;
  local entity = target(self);
  local slot = self.fuel and entity.get_fuel_inventory() or entity;
  local missing = self.amount - slot.get_item_count(item);
  local have = Inventories.total_craftable_count(player, item);
  if(missing <= 0 or (have == 0 and self.at_hand_only)) then
    self.done = true;
  elseif(have == 0) then
    args.machine:pushSingle(GatherResourceTask:new{type=item, qty=missing});
  elseif(not player.can_reach_entity(entity)) then
    -- the walk there gave up (MoveToPointTask marks the entity), or ends out of reach again and again (the character
    -- moved off by a belt): skipped, the next round tries again; asking again at once kept the bot asking for a route
    -- to it for the rest of a run
    self.walks = (self.walks or 0) + 1;
    if((self.walks > 1 and Unreachable.is(entity, Unreachable.BUILDING_TICKS)) or self.walks > MAX_WALKS) then
      log(self, "Can't get to " .. entity.name .. " at " .. entity.position.x .. ", " .. entity.position.y ..
        " to " .. self.verb .. " it, skipping it", "WARN");
      self.done = true;
    else
      args.machine:pushSingle(MoveToPointTask.next_to(entity));
    end
  else
    local inserted = slot.insert{name=item, count=math.min(missing, have)};
    if(inserted > 0) then
      player.get_main_inventory().remove{name=item, count=inserted};
    end
    log(self, "Put " .. inserted .. " " .. item .. " into " .. entity.name, "INFO");
    self.done = true;
  end
end
