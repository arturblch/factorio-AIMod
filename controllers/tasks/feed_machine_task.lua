require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/unreachable'
require 'controllers/tasks/moveToPointTask'
require 'controllers/tasks/gatherResourcesTask'

--[[
  FeedMachineTask
  Walks to an assembling machine of ours and puts the items it works from into
  it, from the inventory (gathered first when it has too few).
   - building: table; a blueprint building definition, its `entity` is the
               machine (resolved when the task runs)
   - item: string; what it works from
   - amount: number; how much the machine holds when done
   - at_hand_only: boolean; (Optional) with none left in the inventory it is
                   done, instead of gathering more
]]
FeedMachineTask = Task:new()
local log = Logger.makeLogger("FeedMachineTask");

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
  return "FeedMachineTask - " .. self.amount .. " " .. self.item .. " into " ..
    (entity and (entity.name .. " (" .. entity.position.x .. ", " .. entity.position.y .. ")") or "?");
end

function FeedMachineTask:needs (args)
  if(self.done) then
    return nil;
  end
  return {[self.item] = self.amount};
end

function FeedMachineTask:tick (args)
  local player = args.player;
  local entity = target(self);
  local missing = self.amount - entity.get_item_count(self.item);
  if(missing <= 0) then
    self.done = true;
    return;
  end
  local have = Inventories.total_craftable_count(player, self.item);
  if(have == 0) then
    if(self.at_hand_only) then
      self.done = true;
      return;
    end
    args.machine:pushSingle(GatherResourceTask:new{type=self.item, qty=missing});
    return;
  end
  if(not player.can_reach_entity(entity)) then
    if(self.approached and Unreachable.is(entity, Unreachable.BUILDING_TICKS)) then
      log("Can't get to " .. entity.name .. " to feed it, skipping it", "WARN");
      self.done = true;
      return;
    end
    self.approached = true;
    args.machine:pushSingle(MoveToPointTask.next_to(entity));
    return;
  end
  local inserted = entity.insert{name=self.item, count=math.min(missing, have)};
  if(inserted > 0) then
    player.get_main_inventory().remove{name=self.item, count=inserted};
  end
  log("Put " .. inserted .. " " .. self.item .. " into " .. entity.name, "INFO");
  self.done = true;
end
