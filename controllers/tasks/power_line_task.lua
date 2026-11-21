require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/recipes'
require 'controllers/tasks/build_building_task'
require 'controllers/tasks/craftRecipeTask'

--[[
  PowerLineTask (plan PR 12, step b)
  Wires a module that runs on our power (an electric smelting lane on its
  ore patch) to our network: a line of poles from the module's poles to the
  nearest pole of ours on a network with a generator, one pole at a time,
  each within wire reach of the one before (the game wires a pole placed in
  reach). A pole's spot is the tile in reach that gets nearest the network
  where the game would take a pole; failing that, one with only trees or
  rocks in the way (BuildBuildingTask clears them).
   - module: BaseModule; a built module with poles of its own
  Done once the module's poles are on a network with a generator; also when
  there is no such network (nothing to wire to), when the module has no
  pole, or after MAX_FAILURES spots that couldn't be built on.
]]
PowerLineTask = Task:new()
local log = Logger.makeLogger("PowerLineTask");

local MAX_POLES = 40;    -- a line longer than this (about 280 tiles) isn't worth it
local MAX_FAILURES = 5;
local PAIRS_TRIED = 20;  -- pole pairs, closest first, to look for the next spot between
local COPPER = defines.wire_connector_id.pole_copper;

function PowerLineTask:toString()
  return "PowerLineTask - " .. (self.module and self.module.name or "?") .. ", " .. #(self.line or {}) .. " poles so far";
end

-- The module's poles that stand, and their type (the first one's).
local function module_poles(module)
  local poles, type = {}, nil;
  for i, building in ipairs(module.buildings) do
    local prototype = prototypes.entity[building.type];
    if(prototype and prototype.type == "electric-pole") then
      type = type or building.type;
      local entity = module:entity(i);
      if(entity) then poles[#poles + 1] = entity; end
    end
  end
  return poles, type;
end

-- Network ids of `player`'s networks that have a generator on them.
local function powered_networks(player)
  local ids = {};
  for i, generator in pairs(player.surface.find_entities_filtered{force=player.force, type="generator"}) do
    if(generator.electric_network_id) then ids[generator.electric_network_id] = true; end
  end
  return ids;
end

local function on(ids, pole)
  return pole.valid and pole.electric_network_id ~= nil and ids[pole.electric_network_id] == true;
end

-- Whether every pole of the module (and so the module) is on a powered network.
function PowerLineTask.connected(player, module)
  local poles = module_poles(module);
  if(#poles == 0) then
    return false;
  end
  local ids = powered_networks(player);
  for i, pole in ipairs(poles) do
    if(not on(ids, pole)) then return false; end
  end
  return true;
end

function PowerLineTask:achieved (args)
  if(self.done) then
    return true;
  end
  return PowerLineTask.connected(args.player, self.module);
end

-- What's left to place, roughly: the line's poles not made yet.
function PowerLineTask:needs (args)
  if(self.done or not self.pole_type) then
    return nil;
  end
  return {[self.pole_type] = self.estimate or 1};
end

function PowerLineTask:isBad(position)
  for i, spot in ipairs(self.bad or {}) do
    if(spot.x == position.x and spot.y == position.y) then return true; end
  end
  return false;
end

-- Only trees, rocks and other things the bot can mine stand on the tile.
local function clearable(surface, position)
  local area = {{position.x - 0.5, position.y - 0.5}, {position.x + 0.5, position.y + 0.5}};
  for i, entity in pairs(surface.find_entities_filtered{area=area}) do
    if(entity.type ~= "tree" and entity.type ~= "simple-entity" and entity.type ~= "item-entity" and
       entity.type ~= "character" and entity.type ~= "resource") then
      return false;
    end
  end
  local tile = surface.get_tile(position.x, position.y);
  return tile.valid and not tile.collides_with("water_tile");
end

-- The spot for the next pole: in reach of `from`, nearer `to` than `from`
-- is, as near `to` as can be. Free spots first, then ones to clear.
function PowerLineTask:nextSpot(player, from, to, reach)
  local surface = player.surface;
  local center = {x=math.floor(from.x) + 0.5, y=math.floor(from.y) + 0.5};
  local here = util.distance(from, to);
  local free, cleared;
  local r = math.floor(reach);
  for dx = -r, r do
    for dy = -r, r do
      local at = {x=center.x + dx, y=center.y + dy};
      local ahead = util.distance(at, to);
      if(util.distance(from, at) <= reach - 0.01 and ahead < here - 1 and not self:isBad(at)) then
        if(not free or ahead < free.ahead) then
          if(surface.can_place_entity{name=self.pole_type, position=at, force=player.force,
                                      build_check_type=defines.build_check_type.manual}) then
            free = {at=at, ahead=ahead};
          elseif(not cleared or ahead < cleared.ahead) then
            if(clearable(surface, at)) then cleared = {at=at, ahead=ahead}; end
          end
        end
      end
    end
  end
  -- a free spot unless one to clear gets a good deal further
  if(free and (not cleared or free.ahead <= cleared.ahead + 2)) then
    return free.at;
  end
  return cleared and cleared.at or (free and free.at);
end

function PowerLineTask:fail(message)
  log(message, "WARN");
  self.done = true;
end

function PowerLineTask:tick (args)
  local player = args.player;
  local poles, type = module_poles(self.module);
  self.pole_type = self.pole_type or type;
  if(not self.pole_type or #poles == 0) then
    self:fail(self.module.name .. " has no pole to wire to our network");
    return;
  end
  self.line = self.line or {};

  -- the pole placed last tick, if it stands
  if(self.pending) then
    local entity = self.pending.building.entity;
    if(entity and entity.valid) then
      self.line[#self.line + 1] = entity;
    else
      self.bad = self.bad or {};
      self.bad[#self.bad + 1] = self.pending.position;
      self.failures = (self.failures or 0) + 1;
      if(self.failures >= MAX_FAILURES) then
        self:fail("gave up wiring " .. self.module.name .. " to our network: " .. self.failures .. " spots failed");
        return;
      end
    end
    self.pending = nil;
  end

  local ids = powered_networks(player);
  local targets = {};
  for i, pole in pairs(player.surface.find_entities_filtered{force=player.force, type="electric-pole"}) do
    if(on(ids, pole)) then targets[#targets + 1] = pole; end
  end
  if(#targets == 0) then
    self:fail("no network with power to wire " .. self.module.name .. " to");
    return;
  end
  -- pairs of a pole of the module or of the line so far and a pole on the
  -- network, closest first
  local ends = {};
  for i, pole in ipairs(poles) do ends[#ends + 1] = pole; end
  for i, pole in ipairs(self.line) do
    if(pole.valid) then ends[#ends + 1] = pole; end
  end
  local pairs_ = {};
  for i, a in ipairs(ends) do
    for j, b in ipairs(targets) do
      pairs_[#pairs_ + 1] = {from=a, to=b, distance=util.distance(a.position, b.position)};
    end
  end
  table.sort(pairs_, function(a, b) return a.distance < b.distance; end);
  local from, to, best = pairs_[1].from, pairs_[1].to, pairs_[1].distance;
  local reach = math.min(from.prototype.get_max_wire_distance(), to.prototype.get_max_wire_distance());
  if(best <= reach - 0.01) then
    -- in reach: the game wires a pole it places, but make sure
    local connector = from.get_wire_connector(COPPER, true);
    connector.connect_to(to.get_wire_connector(COPPER, true));
    if(not PowerLineTask.connected(player, self.module)) then
      self:fail(self.module.name .. "'s poles are wired but not on the network");
    else
      log(self.module.name .. " is on our network with " .. #self.line .. " new poles", "INFO");
    end
    return;
  end
  if(#self.line >= MAX_POLES) then
    self:fail("gave up wiring " .. self.module.name .. ": the network is more than " .. MAX_POLES .. " poles away");
    return;
  end

  -- poles to place: as many as the distance takes, made beforehand
  self.estimate = math.ceil(best / (reach - 1));
  local have = Inventories.count_with_queue(player, self.pole_type);
  if(have < 1) then
    local recipe = prototypes.recipe[self.pole_type];
    local per_craft = recipe and Recipes.product_amount(recipe, self.pole_type) or 1;
    args.machine:pushSingle(CraftRecipeTask:new{recipe=self.pole_type, qty=math.ceil(self.estimate / math.max(per_craft, 1)),
                                                background=true});
    return;
  end
  -- the closest pair with room for a pole on the way (our modules stand
  -- in rows: the nearest pole of the line may be boxed in)
  local spot;
  for i = 1, math.min(#pairs_, PAIRS_TRIED) do
    spot = self:nextSpot(player, pairs_[i].from.position, pairs_[i].to.position, reach);
    if(spot) then break; end
  end
  if(not spot) then
    self:fail("no spot for a pole between " .. self.module.name .. " and our network");
    return;
  end
  self.pending = {building={}, position=spot};
  args.machine:pushSingle(BuildBuildingTask:new{type=self.pole_type, building=self.pending.building, position=spot,
                                                direction=defines.direction.north});
end
