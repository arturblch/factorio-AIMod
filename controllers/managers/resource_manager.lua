require 'util/logger'
require 'util/unreachable'
require 'util/inventories'
require 'controllers/rules'

require 'ground_resource_source'
require 'tree_resource_source'
require 'craft_resource_source'
require 'research_resource_source'
require 'hand_smelt_resource_source'

--[[
  ResourceManager decides where an item comes from:
   1. a built blueprint that has the item ready in its output,
   2. the nearest thing on the map that drops it when mined by hand
      (ore, trees, rocks),
   3. hand-crafting,
   4. a built blueprint that first needs fuel / time to produce it,
   5. researching the technology that unlocks its recipe, when research
      triggers do it (make 50 iron plates for pipes),
   6. smelting it by hand.
  5 and 6 not for optional gathers: fetching things early must not start
  a project. Blueprints are built by the build order only.
  Natural sources are looked up on demand, so depleted ore and felled trees
  never linger in a list.
]]
ResourceManager = {}
function ResourceManager:new (o)
  o = o or {}
  setmetatable(o, self)
  self.__index = self
  o.sources = {}; -- blueprint sources, registered when a blueprint gets built
  return o
end

local log = Logger.makeLogger("ResourceManager");

local SEARCH_RADII = {32, 100, 250};

-- item name -> names of entities that drop it when mined by hand. Derived
-- from prototypes only, so it is safe to keep outside of storage.
local natural_sources;
local function natural_sources_for(item)
  if(not natural_sources) then
    natural_sources = {};
    local candidates = prototypes.get_entity_filtered{
      {filter="type", type={"resource", "tree", "simple-entity"}}
    };
    for name, prototype in pairs(candidates) do
      local mineable = prototype.mineable_properties;
      if(mineable.minable and not mineable.required_fluid and mineable.products) then
        for i, product in pairs(mineable.products) do
          if(product.type == "item") then
            natural_sources[product.name] = natural_sources[product.name] or {};
            table.insert(natural_sources[product.name], name);
          end
        end
      end
    end
  end
  return natural_sources[item];
end

-- Ore under one of our own buildings can't be mined by hand: selecting that
-- spot would pick up the building instead.
local function is_covered(player, entity)
  if(entity.type ~= "resource") then
    return false;
  end
  for i, other in pairs(player.surface.find_entities_filtered{position=entity.position, force=player.force}) do
    if(other.type ~= "character") then
      return true;
    end
  end
  return false;
end

-- Whether something on the map drops `item` when mined by hand.
function ResourceManager.drops(item)
  return natural_sources_for(item) ~= nil;
end

function ResourceManager:register_source(source)
  self.sources[#self.sources + 1] = source;
end

function ResourceManager:unregister_source(source)
  for i = #self.sources, 1, -1 do
    if(self.sources[i] == source) then
      table.remove(self.sources, i);
    end
  end
end

function ResourceManager:find_natural_source(player, type)
  local names = natural_sources_for(type);
  if(not names) then
    return nil;
  end
  local position = player.position;
  for i, radius in ipairs(SEARCH_RADII) do
    local found = player.surface.find_entities_filtered{name=names, position=position, radius=radius};
    if(#found > 0) then
      table.sort(found, function(a, b)
        return util.distance(position, a.position) < util.distance(position, b.position);
      end);
      for j, entity in ipairs(found) do
        if(not is_covered(player, entity) and not Unreachable.is(entity) and
           not (entity.type == "resource" and Floorplan.far(player, entity.position.x, entity.position.y))) then
          if(entity.type == "resource") then
            return GroundResourceSource:new{entity=entity};
          end
          return TreeResourceSource:new{entity=entity};
        end
      end
    end
  end
  return nil;
end

-- A blueprint with a building the bot just failed to walk to.
local function out_of_reach(source)
  for i, building in ipairs(source.blueprint and source.blueprint.buildings or {}) do
    if(building.entity and building.entity.valid and Unreachable.is(building.entity, Unreachable.BUILDING_TICKS)) then
      return true;
    end
  end
  return false;
end

-- How much of `type` `source` holds ready, and how far it is from `player`.
local function ready_count(source, type)
  if(source.blueprint and source.blueprint.outputCount) then return source.blueprint:outputCount(type); end
  return source:has_output(type) and 1 or 0;
end

local function distance_to(source, player)
  local entity = source.blueprint and source.blueprint.entity and source.blueprint:entity(1);
  if(not (entity and player)) then return 0; end
  local dx, dy = entity.position.x - player.position.x, entity.position.y - player.position.y;
  return math.sqrt(dx * dx + dy * dy);
end

-- A blueprint source of `type`: the first registered one; with `ready_only`,
-- one with some of it in its outputs. Given `player` as well, the ready one
-- is the nearest holding `wanted` or more, else the one holding the most
-- (with plates left in the furnaces, the first one with a plate
-- or two had the bot waiting there while other furnaces held hundreds).
function ResourceManager:blueprint_source(type, ready_only, player, wanted)
  local best;
  for i, source in ipairs(self.sources) do
    if(source:is_valid() and source:provides_type(type) and not out_of_reach(source)) then
      -- (a line's furnaces are no source to wait at, only to take from)
      if((not ready_only and not (source.only_stock and source:only_stock(type))) or
          (ready_only and source:has_output(type) and not player)) then
        return source;
      end
      if(source:has_output(type)) then
        local count = ready_count(source, type);
        local this = {source=source, count=count, enough=count >= (wanted or 1), distance=distance_to(source, player)};
        local better = not best;
        if(best and this.enough ~= best.enough) then
          better = this.enough;
        elseif(best and this.enough) then
          better = this.distance < best.distance;
        elseif(best and this.count ~= best.count) then
          better = this.count > best.count;
        elseif(best) then
          better = this.distance < best.distance;
        end
        if(better) then best = this; end
      end
    end
  end
  return best and best.source or nil;
end

-- `optional`: only what is there already (no research, no hand smelting).
-- `wanted`: how many more the inventory should get, to pick the blueprint that
-- has them. Second result: true when the blueprint holds only part of it and
-- the gather is to take that much and not wait there (take_automated).
function ResourceManager:best_resource_source(player, type, optional, wanted)
  local craft_source = CraftResourceSource:new{player=player}
  local source = self:blueprint_source(type, true, player, wanted);
  -- what the bot can hand-craft comes from a blueprint only when it holds all
  -- that is lacking, rather than have the bot wait there for the rest; with
  -- take_automated what it holds is taken, and the rest crafted afterwards
  local partial = false;
  if(source and player and ready_count(source, type) < (wanted or 1) and craft_source:provides_type(type)) then
    if(Rules.on(player, "take_automated") and ready_count(source, type) >= TakeAutomated.levels.least) then
      partial = true;
    else
      source = nil;
    end
  end
  if(source) then
    return source, partial;
  end
  source = self:find_natural_source(player, type);
  if(source) then
    return source;
  end
  if(craft_source:provides_type(type)) then
    return craft_source;
  end
  source = self:blueprint_source(type, false);
  if(source or optional) then
    return source;
  end
  local research = ResearchResourceSource:new{player=player};
  if(research:provides_type(type)) then
    return research;
  end
  if(Rules.on(player, "hand_smelt") and HandSmeltTask.recipe(player, type)) then
    return HandSmeltResourceSource:new{item=type};
  end
  return nil;
end

-- Pushes the tasks to get `qty` of `type` in the inventory onto `machine`.
-- Returns false when nothing known can provide the item. `optional`: see
-- best_resource_source.
function ResourceManager:get_resources(player, type, qty, machine, optional)
  local wanted = qty - Inventories.total_craftable_count(player, type);
  local source, ready_only = self:best_resource_source(player, type, optional, wanted);
  if(not source) then
    return false;
  end
  source:gather{type=type, qty=qty, player=player, machine=machine, ready_only=ready_only}
  return true, source;
end
