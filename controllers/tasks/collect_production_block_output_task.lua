require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/pickup'
require 'controllers/tasks/moveToPointTask'

--[[
  CollectProductionBlockOutputTask
  Takes a production block's product into the inventory.
   - production block: ProductionBlock
   - type: string; the product to collect
   - qty: number; how many the inventory should hold when done (a total)
   - all: boolean; (optional) take all there is instead (the refuel round
          takes all the coal of the coal production blocks in one trip), as long as
          Pickup.FREE_SLOTS slots stay empty
  Once it has what it came for it also takes what else the outputs within
  reach hold (Pickup.sweep): the next craft finds it on hand. With no room
  even after a MakeRoomTask it ends with what it has.
]]
CollectProductionBlockOutputTask = Task:new()
local log = Logger.makeLogger("CollectProductionBlockOutputTask");

function CollectProductionBlockOutputTask:achieved (args)
  return self.done;
end

function CollectProductionBlockOutputTask:toString()
  return "CollectProductionBlockOutputTask - " .. self.type .. " up to " .. self.qty;
end

function CollectProductionBlockOutputTask:needs (args)
  return {[self.type] = self.qty};
end

function CollectProductionBlockOutputTask:tick (args)
  local player = args.player;
  for i, output in ipairs(self.production_block:outputsForProduct(self.type)) do
    local wanted = self.all and Inventories.spare_room(player, self.type, Pickup.FREE_SLOTS) or
      (self.qty - Inventories.total_craftable_count(player, self.type));
    if(wanted <= 0) then
      break;
    end
    -- one the bot just failed to walk to: skipped, the gather task above looks elsewhere
    if(output.available > 0 and not Unreachable.is(output.entity, Unreachable.BUILDING_TICKS)) then
      if(not player.can_reach_entity(output.entity)) then
        args.machine:pushSingle(MoveToPointTask.next_to(output.entity));
        return;
      end
      if(not Inventories.has_room_for(player, self.type)) then
        if(self.made_room) then
          -- nothing to put away (the inventory is full of what is still
          -- needed): asking again every tick would never end
          break;
        end
        self.made_room = true;
        args.machine:pushSingle(MakeRoomTask:new{item=self.type}); -- a global, see MineResourceTask:tick
        return;
      end
      local count = math.min(output.available, wanted);
      local inserted = player.insert{name=self.type, count=count};
      if(inserted > 0) then
        output.inventory.remove{name=self.type, count=inserted};
      end
      log("Collected " .. inserted .. " " .. self.type .. " from " .. output.entity.name, "INFO");
    end
  end
  -- whatever is still missing is the caller's (GatherResourceTask's) problem
  Pickup.sweep(player);
  self.done = true;
end
