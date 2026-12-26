require 'task'
require 'util'
require 'util/inventories'
require 'util/logger'
require 'util/blueprint_string'
require 'controllers/tasks/moveToPointTask'

--[[
  PlaceBuildingTask moves to a location within range of building stuff and
  places the item from your inventory on the ground.
  Obstacles are not cleared in order to build the entity.
   - type: string; The kind of building to build
   - building: table; (Optional) The buidling table in the blueprint to connect
                      the placed entity with
   - position: {x=number,y=number}; the location to build the building
   - direction: defines.direction; The orientation for the building
   - outside: {x0=, y0=, x1=, y1=}; (Optional) build from outside this area,
                      left or right of it, else past its ends: the drills of a column close cells
                      between them, and the character in one stays there
   - replaces: {x=, y=}; (Optional) a tile's centre: a transport belt of ours
                      there is mined to make room (a splitter put into a line)
]]--
PlaceBuildingTask = Task:new()
local log = Logger.makeLogger("PlaceBuildingTask");
--[[
  How far from the character a building is placed: the character's
  build_distance (10, base/prototypes/entity/entities.lua) less a tile. The
  bot used 6 and walked up to nearly every building (2026-12-05: on seed
  950356627 it placed 8 buildings per 100 tiles walked, the speedrunner 80).
  A walk to place one ends as soon as the spot is within NEAR (it was 2 tiles
  beside it): the next buildings, in BuildBlueprintTask's nearest-first
  order, are then mostly within reach as well.
]]
local BUILD_DISTANCE = 10;
local NEAR = 6;
function PlaceBuildingTask.reach(player)
  local distance = player.build_distance;
  if(type(distance) ~= "number" or distance > 100) then
    distance = BUILD_DISTANCE; -- not a character (max uint), or a fake one
  end
  return distance - 1;
end

local MAX_WALK_ATTEMPTS = 5;
local BLOCKED_TICKS = 300; -- 5 s next to a spot that stays blocked (cliff, unreachable tree)

function PlaceBuildingTask:achieved (args)
  return self.placed ~= nil or self.failed;
end

-- Whether the character stands by the spot and waits for the building to
-- come out of the hand-craft queue (CraftWait).
function PlaceBuildingTask:waitsForCraft(args)
  return self.waits_for_craft == true and not self.placed and not self.failed;
end

function PlaceBuildingTask:toString()
  return "PlaceBuildingTask - type: " .. self.type .. " position: (" .. self.position.x .. ", " .. self.position.y .. ")";
end

function PlaceBuildingTask:needs (args)
  return {[self.type] = 1};
end

-- Whether position `p` is in the area `outside` keeps the character out of.
local function inside(outside, p)
  return outside ~= nil and p.x > outside.x0 - 0.3 and p.x < outside.x1 + 0.3 and
    p.y > outside.y0 - 0.3 and p.y < outside.y1 + 0.3;
end

-- Where to stand to build at `position` from outside `outside` on the `attempt`th walk there ({x=, y=, accuracy=}):
-- the side nearer to it, past the nearer end, past the other end, the other side - those the character can stand at
-- and reach it from, in turn. A side is often not one: another column stands right against it, and the bot asked for a
-- way into its drills for 26 minutes (seed 4, R44, 2026-12-15). The plan keeps no lane there: it would cost the
-- pairs of R44 on seeds 1 and 4. The walk ends within accuracy * sqrt 2 of the spot, so outside the area.
local SIDE, SIDE_ACCURACY = 1, 0.5;
local END, END_ACCURACY = 0.7, 0.2;   -- (nearer: a pair of 16 rows is built up to its middle from each end)
function PlaceBuildingTask.sideSpot(player, position, outside, attempt)
  local left = {x=outside.x0 - SIDE, y=position.y, accuracy=SIDE_ACCURACY};
  local right = {x=outside.x1 + SIDE, y=position.y, accuracy=SIDE_ACCURACY};
  local top = {x=position.x, y=outside.y0 - END, accuracy=END_ACCURACY};
  local bottom = {x=position.x, y=outside.y1 + END, accuracy=END_ACCURACY};
  if(position.x > (outside.x0 + outside.x1) / 2) then left, right = right, left; end
  if(position.y > (outside.y0 + outside.y1) / 2) then top, bottom = bottom, top; end
  local reach = PlaceBuildingTask.reach(player);
  local character = player.character and player.character.name or "character";
  local spots = {};
  for i, spot in ipairs({left, top, bottom, right}) do
    if(util.distance(spot, position) + spot.accuracy * 2 ^ 0.5 <= reach and
        player.surface.can_place_entity{name=character, position={x=spot.x, y=spot.y}}) then
      spots[#spots + 1] = spot;
    end
  end
  if(#spots == 0) then return left; end
  return spots[(attempt - 1) % #spots + 1];
end

--[[
  Where to stand to build at `position` on the `attempt`th walk there: just
  above the building, else below, left, right - whichever side is land (an
  offshore pump has water on one side) - and on later walks the next of
  those, then a little further out: among packed buildings one side can have
  no way to it. 2 tiles of clearance because MoveToPointTask stops anywhere
  within ~1.4 tiles of its target.
]]
function PlaceBuildingTask.standSpot(surface, position, box, attempt)
  local spots = {};
  for i, out in ipairs({2, 3.5}) do
    for j, side in ipairs({
      {x=position.x, y=position.y + box.left_top.y - out},
      {x=position.x, y=position.y + box.right_bottom.y + out},
      {x=position.x + box.left_top.x - out, y=position.y},
      {x=position.x + box.right_bottom.x + out, y=position.y},
    }) do
      if(not surface.get_tile(side.x, side.y).collides_with("water_tile")) then
        spots[#spots + 1] = side;
      end
    end
  end
  if(#spots == 0) then
    return {x=position.x, y=position.y + box.left_top.y - 2};
  end
  return spots[(attempt - 1) % #spots + 1];
end

-- The collision box of `prototype` as it stands turned to `direction` (a boiler facing east is 2 x 3, not 3 x 2:
-- unturned, the character was taken to be off the spot it stood on, and the building never went in).
function PlaceBuildingTask.box(prototype, direction)
  local box = prototype.collision_box;
  local a = BlueprintString.rotate(box.left_top, direction);
  local b = BlueprintString.rotate(box.right_bottom, direction);
  return {left_top={x=math.min(a.x, b.x), y=math.min(a.y, b.y)}, right_bottom={x=math.max(a.x, b.x), y=math.max(a.y, b.y)}};
end

-- Mines the belt at self.replaces, once nothing else of the spot is in the way (else the belt stays and the
-- placing finds it blocked). False when the belt could not be taken up.
function PlaceBuildingTask:makeWay(player, box)
  local at = self.replaces;
  local old = player.surface.find_entities_filtered{name="transport-belt", force=player.force,
    area={{at.x - 0.1, at.y - 0.1}, {at.x + 0.1, at.y + 0.1}}}[1];
  if(not old) then return true; end
  for i, entity in pairs(player.surface.find_entities_filtered{area={
      {self.position.x + box.left_top.x, self.position.y + box.left_top.y},
      {self.position.x + box.right_bottom.x, self.position.y + box.right_bottom.y}}}) do
    if(entity ~= old and entity.type ~= "resource" and entity.type ~= "character") then return true; end
  end
  return player.mine_entity(old, true) == true;
end

function PlaceBuildingTask:tick (args)
  local player = args.player;
  local prototype = prototypes.entity[self.type];
  local box = PlaceBuildingTask.box(prototype, self.direction);
  local p = player.position;
  -- the character's own body blocks placement, so it must not stand on the spot
  local margin = 0.5;
  local standing_on_spot =
    p.x > self.position.x + box.left_top.x - margin and p.x < self.position.x + box.right_bottom.x + margin and
    p.y > self.position.y + box.left_top.y - margin and p.y < self.position.y + box.right_bottom.y + margin;
  self.waits_for_craft = nil;
  if(standing_on_spot or inside(self.outside, p) or util.distance(p, self.position) > PlaceBuildingTask.reach(player)) then
    self.walk_attempts = (self.walk_attempts or 0) + 1;
    if(self.walk_attempts > MAX_WALK_ATTEMPTS) then
      log("Can't get to " .. self.position.x .. ", " .. self.position.y .. " to place " .. self.type .. ", giving up", "WARN");
      self.failed = true;
      return;
    end
    local stand = self.outside and PlaceBuildingTask.sideSpot(player, self.position, self.outside, self.walk_attempts)
      or PlaceBuildingTask.standSpot(player.surface, self.position, box, self.walk_attempts);
    -- off the spot or out of the area first: the walk goes all the way
    local near = not (standing_on_spot or self.outside) and {x=self.position.x, y=self.position.y, distance=NEAR,
      reach=PlaceBuildingTask.reach(player)} or nil;
    args.machine:pushSingle(MoveToPointTask:new{x=stand.x, y=stand.y, accuracy=stand.accuracy,
      near=near})
  else
    if(Inventories.total_craftable_count(player, self.type) == 0) then
      if(Inventories.count_with_queue(player, self.type) > 0) then
        -- still being hand-crafted: wait for it here (CraftWait does the
        -- upkeep meanwhile). A finished craft only comes out when there is a
        -- slot for it.
        self.waits_for_craft = true;
        if(not Inventories.has_room_for(player, self.type)) then
          args.machine:pushSingle(MakeRoomTask:new{item=self.type}); -- a global, see MineResourceTask:tick
        end
        return;
      end
      log("No " .. self.type .. " in the inventory to place, giving up", "WARN");
      self.failed = true;
      return;
    end
    -- items lying there (coal spilled when a coal ring was taken down) block
    -- the placing: pick them up first, as a player does
    for i, item in pairs(player.surface.find_entities_filtered{type="item-entity", area={
        {self.position.x + box.left_top.x, self.position.y + box.left_top.y},
        {self.position.x + box.right_bottom.x, self.position.y + box.right_bottom.y}}}) do
      local name = item.stack.name;
      if(not player.mine_entity(item)) then
        if(not self.made_room) then
          self.made_room = true;
          args.machine:pushSingle(MakeRoomTask:new{item=name});
          return;
        end
        break; -- no room even so: the spot stays blocked
      end
    end
    if(self.replaces and not self:makeWay(player, box)) then
      if(not self.made_room) then
        self.made_room = true;
        args.machine:pushSingle(MakeRoomTask:new{item="transport-belt"});
      else
        self.failed = true;
      end
      return;
    end
    if(player.surface.can_place_entity{name=self.type, position=self.position, direction=self.direction, force=player.force}) then
      local inventories = Inventories.get_all_inventories(player);
      for i, inv in ipairs(inventories) do
        if(inv.get_item_count(self.type) > 0) then
          -- create first, so a failed placement doesn't eat the item
          -- an assembling machine starts on its blueprint's recipe
          local entity = player.surface.create_entity{
            name=self.type,
            position=self.position,
            direction=self.direction,
            force=player.force,
            recipe=self.building and self.building.recipe or nil,
            -- an underground belt's entrance or exit
            type=self.building and self.building.belt_end or nil
          };
          if(entity) then
            local bar = self.building and self.building.bar;
            if(bar and entity.type == "container") then
              -- the blueprint's open slots: a chest limited to a stack
              entity.get_inventory(defines.inventory.chest).set_bar(bar + 1);
            end
            inv.remove({name=self.type, count=1});
            self.placed = entity;
            if(entity.type == "electric-pole") then WirePoles.changed(); end
            if(self.building ~= nil) then
              self.building.entity = entity;
            end
            break;
          end
        end
      end
    else
      self.blocked_since = self.blocked_since or game.tick;
      if(not self.reported) then
        self.reported = true;
        local there = {};
        for i, entity in ipairs(player.surface.find_entities_filtered{area={
            {self.position.x + box.left_top.x, self.position.y + box.left_top.y},
            {self.position.x + box.right_bottom.x, self.position.y + box.right_bottom.y}}}) do
          if(entity.type ~= "resource") then
            there[#there + 1] = entity.name;
          end
        end
        log("Unable to place " .. self.type .. " at " .. self.position.x .. ", " .. self.position.y ..
          (#there > 0 and (": " .. table.concat(there, ", ")) or ""), "WARN");
        player.print("Unable to place building")
      end
      if(game.tick - self.blocked_since >= BLOCKED_TICKS) then
        log("The spot for " .. self.type .. " stays blocked, giving up", "WARN");
        self.failed = true;
      end
    end
  end
end
