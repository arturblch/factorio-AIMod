require 'task'
require 'util'
require 'util/logger'
require 'controllers/tasks/build_building_task'
require 'controllers/tasks/craftRecipeTask'
require 'controllers/managers/blueprint_resource_source'
require 'controllers/managers/research_resource_source'
require 'controllers/tasks/research_trigger_task'
require 'util/inventories'
require 'util/recipes'
require 'util/blueprint_string'
require 'util/orientation'
require 'controllers/blueprints/library'
require 'controllers/blueprints/plan'
require 'controllers/rules'
require 'controllers/floorplan'

--[[
  BuildBlueprintTask
  Finds a spot for a blueprint (a small fixed layout of buildings), makes sure
  the buildings are in the inventory and then builds them. If a building
  couldn't be placed, the ones that were are picked up again and the blueprint
  is tried at another spot, MAX_ATTEMPTS times in all.
   - blueprint: Blueprint; the blueprint to build
   - optional: boolean; (Optional) one of as many as fit (StageTask's `fill`):
               giving up on it is not a failure, its name goes to
               storage.fill_full instead
   - slot: string; (Optional) its cell in the plan of the base (Floorplan): the
           spot is the planned one while the game takes it
   - in_plan: true while the spot looked at is the planned one (no lane kept:
              the plan placed what stands round it)
  A partial blueprint (blueprint.partial) is built whole but for its drills:
  those with no place (no ore, other ore, something in the way) are left out
  (self.skip, then building.skipped), and the spot is the one that takes most.
  So are those the bot could not put up there (leaveOut).
  Where that is too few (Floorplan.tight), burner drills of its ore may be in
  the spot (rule replace_burners): self.take_down, taken down before building.
]]
BuildBlueprintTask = Task:new()
local log = Logger.makeLogger("BuildBlueprintTask");

local MAX_ATTEMPTS = 3;
local BAD_SPOT_RADIUS = 8; -- don't retry closer than this to a spot that failed
local REPAIRS = 2; -- rounds of placing again what is missing before the blueprint is moved

-- Done once every building of the blueprint stands, or when it gave up.
-- (Only checked when this task is on top again, i.e. after the build tasks.)
function BuildBlueprintTask:achieved (args)
  if(self.failed) then
    return true;
  end
  local done = self.built ~= nil and self.built:allPlaced();
  if(done and self.plan) then
    BlueprintPlan.clear(self.plan);
    self.plan = nil;
  end
  return done;
end

-- Remembers a blueprint that couldn't be built, for the final message.
local function record_failure(player, name)
  storage.failed_goals = storage.failed_goals or {};
  local list = storage.failed_goals[player.index] or {};
  list[#list + 1] = name;
  storage.failed_goals[player.index] = list;
end

function BuildBlueprintTask:fail(player, message)
  BlueprintPlan.clear(self.plan);
  self.plan = nil;
  self.failed = true;
  -- (a tail given up on: the blueprint the order names)
  local name = (self.full or self.blueprint).name;
  if(self.optional) then
    log("No more " .. self.blueprint.name .. ": " .. message, "INFO");
    storage.fill_full = storage.fill_full or {};
    storage.fill_full[player.index] = storage.fill_full[player.index] or {};
    storage.fill_full[player.index][name] = true;
    Floorplan.release(player, self.slot);
    return;
  end
  log(message, "WARN");
  player.print("AIMod: " .. message);
  record_failure(player, name);
  Floorplan.release(player, self.slot);
end

-- Not built for want of a spot at its belts (Floorplan.replan), and why: told to the player and kept in
-- storage.not_built. Unlike fail, which gives up on every blueprint of that name, only this one (user, 2026-12-19).
function BuildBlueprintTask:refuse(player, why)
  BlueprintPlan.clear(self.plan);
  self.plan = nil;
  self.failed = true;
  local name = (self.full or self.blueprint).name;
  local message = name .. (self.slot and (" " .. self.slot) or "") .. " is not built: " .. why;
  log(message, "WARN");
  player.print("AIMod: " .. message);
  storage.not_built = storage.not_built or {};
  local list = storage.not_built[player.index] or {};
  list[#list + 1] = {name=name, slot=self.slot, why=why, tick=game.tick};
  storage.not_built[player.index] = list;
  if(self.optional) then
    -- (a stage's `fill` ends here: what the pair was to feed is not built either)
    storage.fill_full = storage.fill_full or {};
    storage.fill_full[player.index] = storage.fill_full[player.index] or {};
    storage.fill_full[player.index][name] = true;
  end
  Floorplan.release(player, self.slot);
end

-- Dropped by JamTimeout: the ghosts go. Not recorded as given up: a later
-- entry of the order with this name is still built.
function BuildBlueprintTask:abort(args)
  Task.abort(self, args);
  BlueprintPlan.clear(self.plan);
  self.plan = nil;
  log("Dropped " .. self.blueprint.name .. (self.location and (" at " .. self.location.x .. ", " .. self.location.y) or ""),
    "WARN");
end

-- The area a partial blueprint (a drill column) is built from outside of, see PlaceBuildingTask; nil for the others.
-- As wide as all of it, as high as its drills: they close the cells, and the belts that gather the ore below them
-- can be stood on. (With those in it, the middle of a pair was out of reach from both ends, seed 4, 2026-12-16.)
function BuildBlueprintTask.outside_of(blueprint, corner)
  if(not blueprint.partial) then
    return nil;
  end
  local outside = {x0=math.huge, y0=math.huge, x1=-math.huge, y1=-math.huge};
  for i, building in ipairs(blueprint.buildings) do
    local prototype = prototypes.entity[building.type];
    local area = BlueprintString.footprint(prototype,
      {x=corner.x + building.position.x, y=corner.y + building.position.y}, building.direction or defines.direction.north);
    outside.x0, outside.x1 = math.min(outside.x0, area.x0), math.max(outside.x1, area.x1 + 1);
    if(prototype.type == "mining-drill") then
      outside.y0, outside.y1 = math.min(outside.y0, area.y0), math.max(outside.y1, area.y1 + 1);
    end
  end
  return outside;
end

local function build_task(blueprint, building, outside)
  return BuildBuildingTask:new{type=building.type,
                               building=building,
                               position={x=blueprint.corner.x + building.position.x, y=blueprint.corner.y + building.position.y},
                               direction=building.direction or defines.direction.north,
                               outside=outside};
end

--[[
  A building that didn't go up (no way to its tile for the moment, something
  standing there) is placed again where the blueprint is: moved for one belt
  tile, the copper furnaces of seed 4 ended up without their lines, and red
  science stood without copper (2026-12-11).
]]
function BuildBlueprintTask:placeMissing(args)
  local player = args.player;
  local blueprint = self.built;
  local missing, counts, names = {}, {}, {};
  for i, building in ipairs(blueprint.buildings) do
    if(not building.skipped and not blueprint:entity(i)) then
      missing[#missing + 1] = building;
      counts[building.type] = (counts[building.type] or 0) + 1;
      names[#names + 1] = building.type;
    end
  end
  local crafts = {};
  for i, type in ipairs(BuildBlueprintTask.craft_order(counts)) do
    local short = counts[type] - Inventories.count_with_queue(player, type);
    local recipe = prototypes.recipe[type];
    if(short > 0 and recipe) then
      crafts[#crafts + 1] = CraftRecipeTask:new{recipe=type,
        qty=math.ceil(short / math.max(Recipes.product_amount(recipe, type) or 1, 1)), background=true};
    end
  end
  if(#crafts > 0) then
    args.machine:pushStart(crafts);
    return;
  end
  self.repairs = (self.repairs or 0) + 1;
  log(self.blueprint.name .. " at " .. self.location.x .. ", " .. self.location.y .. " is missing " ..
    table.concat(names, ", ") .. ": placing again (" .. self.repairs .. " of " .. REPAIRS .. ")", "INFO");
  local outside = BuildBlueprintTask.outside_of(blueprint, blueprint.corner);
  local tasks = {};
  for i, building in ipairs(missing) do
    tasks[#tasks + 1] = build_task(blueprint, building, outside);
  end
  args.machine:pushStart(tasks);
end

-- A partial blueprint still missing nothing but drills after that does without them, if enough stand
-- (partial.min_drills): whether it does. Moved for two drills of 13 out of reach, the pair of R44 went from
-- beside its furnaces to a patch 233 tiles off (seed 950356627, 2026-12-18).
function BuildBlueprintTask:leaveOut()
  local blueprint = self.built;
  if(not blueprint.partial) then return false; end
  local missing, standing = {}, 0;
  for i, building in ipairs(blueprint.buildings) do
    local drill = prototypes.entity[building.type].type == "mining-drill";
    if(blueprint:entity(i)) then
      if(drill) then standing = standing + 1; end
    elseif(not building.skipped) then
      if(not drill) then return false; end
      missing[#missing + 1] = building;
    end
  end
  if(standing < math.max(blueprint.partial.min_drills or 1, 1)) then return false; end
  for i, building in ipairs(missing) do building.skipped = true; end
  log(blueprint.name .. " at " .. self.location.x .. ", " .. self.location.y .. " does without " .. #missing ..
    " drills out of reach, " .. standing .. " stand", "WARN");
  return true;
end

-- Called when a building is still missing after that.
function BuildBlueprintTask:retryElsewhere(player)
  local missing = {};
  for i, building in ipairs(self.built.buildings) do
    local entity = building.entity;
    if(self.reuse and self.reuse[i]) then
      -- not ours to pick up: it belongs to another blueprint
    elseif(entity and entity.valid) then
      player.mine_entity(entity, true); -- back into the inventory, fuel included
    elseif(not building.skipped) then
      missing[#missing + 1] = building.type;
    end
  end
  WirePoles.changed(); -- (its poles with it)
  storage.resource_managers[player.index]:unregister_source(self.source);
  BlueprintPlan.clear(self.plan);
  self.plan = nil;
  self.bad_spots = self.bad_spots or {};
  self.bad_spots[#self.bad_spots + 1] = self.location;
  self.attempts = (self.attempts or 0) + 1;
  log(self.blueprint.name .. " at " .. self.location.x .. ", " .. self.location.y .. " is missing " ..
    table.concat(missing, ", ") .. " (attempt " .. self.attempts .. ")", "WARN");
  self.location, self.built, self.source, self.goal_set, self.reuse, self.skip = nil, nil, nil, false, nil, nil;
  self.repairs = nil;
  if(self.attempts >= MAX_ATTEMPTS) then
    self:fail(player, "could not build " .. self.blueprint.name .. " after " .. self.attempts .. " attempts");
  end
end

function BuildBlueprintTask:isBadSpot(position)
  for i, spot in ipairs(self.bad_spots or {}) do
    if(util.distance(spot, position) < BAD_SPOT_RADIUS) then
      return true;
    end
  end
  return false;
end

-- Until the build tasks are queued: the buildings (and what crafting the
-- missing ones takes) and the first round of fuel.
function BuildBlueprintTask:needs (args)
  if(self.failed or self.built) then
    return nil;
  end
  local player = args.player;
  local totals = {};
  local function add(name, amount)
    totals[name] = (totals[name] or 0) + amount;
  end
  local counts = {};
  for i, building in pairs(self.blueprint.buildings) do
    if(not (self.reuse and self.reuse[i]) and not (self.skip and self.skip[i])) then
      counts[building.type] = (counts[building.type] or 0) + 1;
    end
  end
  for type, count in pairs(counts) do
    add(type, count);
    local missing = count - Inventories.count_with_queue(player, type);
    local recipe = player.force.recipes[type];
    if(missing > 0 and recipe) then
      for name, amount in pairs(Recipes.needed_totals(player, recipe, missing)) do
        add(name, amount);
      end
    end
  end
  for name, amount in pairs(self.blueprint:fuelNeeds()) do
    add(name, amount);
  end
  return totals;
end

function BuildBlueprintTask:toString()
  return "BuildBlueprintTask - " .. self.blueprint.name;
end

local SEARCH_RADII = {100, 250};
-- (power by water not found within those of the character: round the start, where it does not matter where the
-- character happens to stand)
local WATER_FROM_START = {350, 600};
local FAR_FIRST = 350; -- the first step further for a blueprint with `far`
local impassibleTiles = {
  "out-of-map",
  "deepwater",
  "deepwater-green",
  "water",
  "water-green"
};
local TILE_OFFSET = 0;
local ROOM_AHEAD = 2; -- machines of a chain the first one leaves room for after it
local AROUND = 30;    -- how far from our poles a blueprint with belt ends may go when none is in reach

-- Resources a drill of `prototype` standing at `center` would mine: those in
-- its mining area (which can be larger than the drill itself) whose category
-- it can mine.
local function resources_in_mining_area(surface, prototype, center)
  local radius = prototype.get_mining_drill_radius();
  local area = {{center.x - radius, center.y - radius}, {center.x + radius, center.y + radius}};
  local categories = prototype.resource_categories or {};
  local result = {};
  for i, resource in pairs(surface.find_entities_filtered{area=area, type="resource"}) do
    if(categories[resource.prototype.resource_category]) then
      result[#result + 1] = resource;
    end
  end
  return result;
end

-- A drill mines whatever lies in its mining area, one tile after another, so
-- a second resource type would end up in whatever the drill feeds (a furnace
-- with iron ore can't take stone; a drill can't burn iron ore) and stop the
-- blueprint. Every drill of the blueprint must have its own resource (the
-- building's `resource`, or the blueprint's) under it and nothing else.
function BuildBlueprintTask:drillsMineOnlyTheirResource(surface, corner)
  for i, building in pairs(self.blueprint.buildings) do
    local prototype = prototypes.entity[building.type];
    if(prototype and prototype.type == "mining-drill") then
      local expected = building.resource or self.blueprint.resource;
      local center = {x=corner.x + building.position.x, y=corner.y + building.position.y};
      local resources = resources_in_mining_area(surface, prototype, center);
      if(#resources == 0) then
        return false;
      end
      for j, resource in ipairs(resources) do
        if(resource.name ~= expected) then
          return false;
        end
      end
    end
  end
  return true;
end

-- Whether a tile is water (or off the generated map: nothing to build on).
local function is_water(tile)
  return not tile.valid or tile.collides_with("water_tile");
end

-- Buildings of ours the character can walk over or round: the bot leaves a
-- lane only where something would wall it in.
local WALKABLE = {["character"]=true, ["entity-ghost"]=true, ["transport-belt"]=true, ["underground-belt"]=true,
  ["splitter"]=true};
local LANE = 1;

-- Whether the blueprint at `position` leaves `LANE` tiles round it free of
-- our other buildings that stop a character, so that rows of electric blueprints
-- don't wall the bot into a pocket (the furnaces of four early smelters did).
-- Only a blueprint that runs on our power, and not one built on a lab of ours.
function BuildBlueprintTask:keepsLanes(player, position)
  if(not self.blueprint.powered or self.reusing or self.in_line or self.in_plan) then
    return true;
  end
  local min_x, min_y, max_x, max_y = math.huge, math.huge, -math.huge, -math.huge;
  for i, item in pairs(self.blueprint.geometry) do
    local x, y = position.x + item.position.x + TILE_OFFSET, position.y + item.position.y + TILE_OFFSET;
    min_x, max_x = math.min(min_x, x), math.max(max_x, x);
    min_y, max_y = math.min(min_y, y), math.max(max_y, y);
  end
  local area = {{min_x - 0.5 - LANE, min_y - 0.5 - LANE}, {max_x + 0.5 + LANE, max_y + 0.5 + LANE}};
  for i, entity in pairs(player.surface.find_entities_filtered{area=area, force=player.force}) do
    if(not WALKABLE[entity.type]) then
      return false;
    end
  end
  return true;
end

-- Whether the tile at `position` is where a line of ours runs or is to run from
-- an end (ConnectBelts.port_tiles, worked out once a search: self.port_tiles);
-- in line with a sender (findInLine) its head is to stand on that one.
function BuildBlueprintTask:onPortTile(player, position)
  local tiles = self.port_tiles or ConnectBelts.port_tiles(player);
  local key = math.floor(position.x) .. "," .. math.floor(position.y);
  return tiles[key] ~= nil and not (self.in_line and self.in_line[key]);
end

--[[
  Whether pump `name` may stand at `at` facing `direction` by the game's tile
  rules (its prototype's tile_buildability_rules: land under it, water in
  front). Not surface.can_place_entity: a tree or rock on its edge makes that
  say no, and the bot clears those when it builds (what else stands there,
  ours and cliffs, canBuildAtPosition looks at tile by tile).
]]
function BuildBlueprintTask.pump_fits(surface, name, at, direction)
  local function turn(x, y)
    if(direction == defines.direction.east) then return -y, x; end
    if(direction == defines.direction.south) then return -x, -y; end
    if(direction == defines.direction.west) then return y, -x; end
    return x, y;
  end
  for i, rule in ipairs(prototypes.entity[name].tile_buildability_rules or {}) do
    local ax, ay = turn(rule.area.left_top.x, rule.area.left_top.y);
    local bx, by = turn(rule.area.right_bottom.x, rule.area.right_bottom.y);
    local l, r = at.x + math.min(ax, bx), at.x + math.max(ax, bx);
    local t, b = at.y + math.min(ay, by), at.y + math.max(ay, by);
    for x = math.floor(l), math.ceil(r) - 1 do
      for y = math.floor(t), math.ceil(b) - 1 do
        local tile = surface.get_tile(x, y);
        if(not tile.valid) then return false; end
        for layer in pairs(rule.required_tiles and rule.required_tiles.layers or {}) do
          if(not tile.collides_with(layer)) then return false; end
        end
        for layer in pairs(rule.colliding_tiles and rule.colliding_tiles.layers or {}) do
          if(tile.collides_with(layer)) then return false; end
        end
      end
    end
  end
  return true;
end

-- Whether a nest or a worm stands where the blueprint at `position` would: the game takes no building on
-- one (the oil field 275 tiles from the port, 2026-12-11: three pumpjacks failed and the rest were given up).
function BuildBlueprintTask:onNest(player, position)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge;
  for i, item in pairs(self.blueprint.geometry) do
    local x, y = position.x + item.position.x + TILE_OFFSET, position.y + item.position.y + TILE_OFFSET;
    x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y);
  end
  if(x0 > x1) then return false; end
  return player.surface.count_entities_filtered{area={{math.floor(x0), math.floor(y0)},
    {math.floor(x1) + 1, math.floor(y1) + 1}}, force="enemy", type={"unit-spawner", "turret"}, limit=1} > 0;
end

function BuildBlueprintTask:canBuildAtPosition(player, position)
  if(self:touchesPipes(player, position) or self:onNest(player, position)) then return false; end
  --for each item in the geometry, verify
  --  a) it's dry land - or water where the blueprint needs water (in front of
  --     an offshore pump), or either on the shore under the pump
  --  b) it has the resource it needs (if it need one)
  --  c) none of our buildings is already there
  --  d) no cliff runs through it (cliffs can't be cleared by hand)
  --then that no drill would mine a second kind of resource, and that the
  --game itself would take an offshore pump there
  for i, item in pairs(self.blueprint.geometry) do
    local offset = item.position;
    local offsetPosition = {x=position.x + offset.x + TILE_OFFSET, y=position.y + offset.y + TILE_OFFSET};
    local tile = player.surface.get_tile(offsetPosition.x, offsetPosition.y);
    if(not tile.valid or tile.prototype.name == impassibleTiles[1]) then
      return false;
    end
    local water = is_water(tile);
    if(item.tile == "water") then
      if(not water) then return false end
    elseif(water and not item.shore) then
      return false;
    end
    -- (the far ore is not built on yet)
    if(Floorplan.far(player, offsetPosition.x, offsetPosition.y)) then
      return false;
    end
    -- (the ground the plan of the base holds for something else: Floorplan)
    if(Floorplan.covers(player, offsetPosition.x, offsetPosition.y, self.slot, Floorplan.stage_now(player), self.in_line)) then
      return false;
    end
    if(self:onPortTile(player, offsetPosition)) then
      return false;
    end
    for i, entity in pairs(player.surface.find_entities_filtered{position=offsetPosition, force=player.force}) do
      -- (a building of ours the blueprint takes over stands where its own would)
      if(entity.type ~= "character" and not (self.reusing and self.reusing[entity.unit_number])) then
        return false;
      end
    end
    local tile_area = {{offsetPosition.x - 0.5, offsetPosition.y - 0.5}, {offsetPosition.x + 0.5, offsetPosition.y + 0.5}};
    if(player.surface.count_entities_filtered{area=tile_area, type="cliff", limit=1} > 0) then
      return false;
    end
    -- a blueprint that mines nothing keeps off ore, which later blueprints mine
    -- (but for one at a burner column's furnaces, as the replay's first red science)
    if(self.blueprint.resource == nil and not self.blueprint.shared and player.surface.count_entities_filtered{area=tile_area, type="resource", limit=1} > 0) then
      return false;
    end
    if(item.resource ~= nil) then
      local entities = player.surface.find_entities_filtered{position=offsetPosition, type="resource"}
      local foundResource = false;
      for i, entity in pairs(entities) do
        if(entity.prototype.name == item.resource) then
          foundResource = true;
          break;
        elseif(entity.prototype.type == "resource") then
          return false;
        end
      end
      if(not foundResource) then
        return false;
      end
    end
  end
  if(not self:keepsLanes(player, position)) then
    return false;
  end
  -- same corner as in tick(): position is the center of geometry tile (0, 0)
  local corner = {x=math.floor(position.x), y=math.floor(position.y)};
  if(not self:portsFree(player.surface, player.force, corner)) then
    return false;
  end
  for i, building in pairs(self.blueprint.buildings) do
    if(prototypes.entity[building.type].type == "offshore-pump") then
      local at = {x=corner.x + building.position.x, y=corner.y + building.position.y};
      if(not BuildBlueprintTask.pump_fits(player.surface, building.type, at, building.direction or defines.direction.north)) then
        return false;
      end
    end
  end
  return self:drillsMineOnlyTheirResource(player.surface, corner);
end

-- The blueprint's first ore tile (top row first), relative to geometry tile
-- (0, 0): a found ore tile is tried as this one, so only the drills have to
-- stand on ore. A blueprint whose corner is a furnace (the column FF|DDDD|FF)
-- otherwise needed ore two tiles wider than its drills.
function BuildBlueprintTask.anchor(blueprint)
  local best;
  for i, tile in ipairs(blueprint.geometry) do
    local p = tile.position;
    -- a power blueprint's anchor is the water in front of its pump
    local wanted = blueprint.power and tile.tile == "water" or (not blueprint.power and tile.resource);
    if(wanted and (not best or p.y < best.y or (p.y == best.y and p.x < best.x))) then
      best = p;
    end
  end
  return best or {x=0, y=0};
end

-- Where to look for a spot: next to the nearest blueprint of ours on the same
-- resource, so that blueprints go in rows along the patch instead of wherever
-- the player stands (shorter rounds to fuel and empty them); else around the
-- player.
function BuildBlueprintTask:searchOrigin(player)
  if(not Rules.on(player, "build_beside_own")) then
    return player.position;
  end
  local manager = storage.resource_managers[player.index];
  local best, best_distance;
  for i, source in ipairs(manager and manager.sources or {}) do
    local blueprint = source.blueprint;
    -- a power blueprint goes near the base: next to any blueprint of ours
    local entity = blueprint and (self.blueprint.power or blueprint.resource == self.blueprint.resource) and blueprint:entity(1);
    if(entity) then
      local distance = util.distance(player.position, entity.position);
      if(not best_distance or distance < best_distance) then
        best, best_distance = entity.position, distance;
      end
    end
  end
  return best or player.position;
end

-- Names of the tiles that are water.
local water_names;
local function water_tile_names()
  if(not water_names) then
    water_names = {};
    for name, tile in pairs(prototypes.tile) do
      if(tile.collision_mask.layers["water_tile"]) then
        water_names[#water_names + 1] = name;
      end
    end
  end
  return water_names;
end

-- Water tiles with land next to them, nearest `origin` first, as centers.
local function shore_tiles(surface, origin, radius)
  local result = {};
  for i, tile in pairs(surface.find_tiles_filtered{position=origin, radius=radius, name=water_tile_names()}) do
    local p = tile.position;
    for j, d in ipairs({{0, -1}, {1, 0}, {0, 1}, {-1, 0}}) do
      if(not is_water(surface.get_tile(p.x + d[1], p.y + d[2]))) then
        result[#result + 1] = {x=p.x + 0.5, y=p.y + 0.5};
        break;
      end
    end
  end
  table.sort(result, function(a, b) return util.distance(origin, a) < util.distance(origin, b); end);
  return result;
end

-- The blueprint's first electric pole: its building index and prototype.
local function first_pole(blueprint)
  for i, building in ipairs(blueprint.buildings) do
    local prototype = prototypes.entity[building.type];
    if(prototype and prototype.type == "electric-pole") then
      return i, prototype;
    end
  end
  return nil;
end

-- A science blueprint (blueprint.packs) with one lab, which can be one of ours:
-- the spot where its own lab would stand on a lab we have (the power
-- blueprint's), so the blueprint's inserter feeds that one and its lab isn't built (self.reuse:
-- building index -> entity), with the blueprint's pole in wire reach of one of
-- `poles`. Nil when no lab of ours has room around it.
function BuildBlueprintTask:findAtOurLab(player, poles, pole_offset, pole_prototype)
  if(not self.blueprint.packs) then
    return nil;
  end
  local lab_index, labs_in_blueprint = nil, 0;
  for i, building in ipairs(self.blueprint.buildings) do
    if(prototypes.entity[building.type].type == "lab") then
      lab_index, labs_in_blueprint = i, labs_in_blueprint + 1;
    end
  end
  if(labs_in_blueprint ~= 1) then
    return nil; -- a station brings labs of its own
  end
  local lab_offset = self.blueprint.buildings[lab_index].position;
  local labs = player.surface.find_entities_filtered{force=player.force, name=self.blueprint.buildings[lab_index].type};
  table.sort(labs, function(a, b)
    return util.distance(player.position, a.position) < util.distance(player.position, b.position);
  end);
  for i, lab in ipairs(labs) do
    local corner = {x=math.floor(lab.position.x - lab_offset.x + 0.5), y=math.floor(lab.position.y - lab_offset.y + 0.5)};
    local position = {x=corner.x + 0.5, y=corner.y + 0.5};
    local pole_at = {x=corner.x + pole_offset.x, y=corner.y + pole_offset.y};
    local wired = false;
    for j, pole in ipairs(poles) do
      local reach = math.min(pole.prototype.get_max_wire_distance(), pole_prototype.get_max_wire_distance());
      wired = wired or util.distance(pole.position, pole_at) <= reach - 0.01;
    end
    self.reusing = {[lab.unit_number] = true};
    local fits = wired and not self:isBadSpot(position) and self:canBuildAtPosition(player, position);
    self.reusing = nil;
    if(fits) then
      self.reuse = {[lab_index] = lab};
      return position;
    end
  end
  return nil;
end

-- Furnaces of ours a burner drill of ours fills with `ore`, nearest `from` first.
local function fed_furnaces(player, ore, from)
  local result = {};
  for i, furnace in ipairs(player.surface.find_entities_filtered{force=player.force, type="furnace"}) do
    for j, drill in ipairs(player.surface.find_entities_filtered{force=player.force, type="mining-drill",
        position=furnace.position, radius=3}) do
      -- (drop_target and mining_target are nil until the drill runs)
      local at = drill.drop_position;
      local into = player.surface.find_entities_filtered{area={{at.x - 0.01, at.y - 0.01}, {at.x + 0.01, at.y + 0.01}},
        type="furnace", limit=1}[1];
      if(into and into.unit_number == furnace.unit_number and
          player.surface.count_entities_filtered{area=drill.bounding_box, name=ore, limit=1} > 0) then
        result[#result + 1] = furnace;
        break;
      end
    end
  end
  table.sort(result, function(a, b) return util.distance(from, a.position) < util.distance(from, b.position); end);
  return result;
end

-- A blueprint whose furnaces are another's (blueprint.shared, an ore:
-- RedScienceAtColumn at a burner iron column): the spot where they are
-- furnaces of ours a burner drill of ours fills with that ore, in the first of
-- its layouts that fits there (BlueprintLibrary.variants: west of the column,
-- east of it; self.blueprint becomes that one), the furnaces nearest the
-- player first. Nil when no column has room beside it. Its poles need not
-- reach ours: the wire_poles rule joins them afterwards.
function BuildBlueprintTask:findAtColumn(player)
  local layouts = BlueprintLibrary.variants(self.blueprint.name);
  if(#layouts == 0) then layouts = {self.blueprint}; end
  local original = self.blueprint;
  for i, furnace in ipairs(fed_furnaces(player, self.blueprint.shared, player.position)) do
    for k, layout in ipairs(layouts) do
      local anchor = layout.shared_buildings[1];
      local corner = {x=math.floor(furnace.position.x - anchor.position.x + 0.5),
        y=math.floor(furnace.position.y - anchor.position.y + 0.5)};
      local reusing = {};
      for j, building in ipairs(layout.shared_buildings) do
        local at = {x=corner.x + building.position.x, y=corner.y + building.position.y};
        local entity = player.surface.find_entity(building.type, at);
        if(entity and entity.force.name == player.force.name) then
          reusing[entity.unit_number] = true;
        else
          reusing = nil;
          break;
        end
      end
      if(reusing) then
        local position = {x=corner.x + 0.5, y=corner.y + 0.5};
        self.blueprint, self.reusing = layout, reusing;
        local fits = not self:isBadSpot(position) and self:canBuildAtPosition(player, position);
        self.reusing = nil;
        if(fits) then
          return position;
        end
        self.blueprint = original;
      end
    end
  end
  return nil;
end

-- Whether `entity` is a boiler (anchor.type) of ours facing as the anchor does, or nil.
local function row_end(player, anchor, position)
  local entity = player.surface.find_entity(anchor.type, position);
  if(entity and entity.force.name == player.force.name
      and entity.direction == (anchor.direction or defines.direction.north)) then
    return entity;
  end
  return nil;
end

--[[
  A blueprint with a tail (blueprint.tail, a power row): the spot where the tail carries on a row of ours - its
  anchor on the row's last boiler, the rest on free ground past it, no pump and no new stretch of shore - while
  the row stays within Floorplan.C.ROW_BOILERS; the spot the plan has for it first. self.blueprint becomes the
  tail (self.full keeps the whole one). Nil when no row has room.
]]
function BuildBlueprintTask:findAtTail(player)
  local name = self.blueprint.tail;
  local first = BlueprintLibrary.get(name);
  local anchor = first and first.anchors and first.anchors[1];
  if(not anchor) then return nil; end
  -- the boilers of our power rows, and the plan's spot for this tail: {x, y, orient}
  local spots = {};
  local fp = Rules.on(player, "floorplan") and Floorplan.get(player);
  local cell = fp and self.slot and fp.cells[self.slot];
  if(cell and cell.tail) then
    local tail = BlueprintLibrary.get(name, cell.orient);
    local a = tail.anchors[1];
    spots[1] = {x=cell.x + a.position.x, y=cell.y + a.position.y, orient=cell.orient or Orientation.base()};
  end
  local manager = storage.resource_managers[player.index];
  for i, source in ipairs(manager and manager.sources or {}) do
    local blueprint = source.blueprint;
    for j, building in ipairs(blueprint and blueprint.power and blueprint.buildings or {}) do
      local entity = building.type == anchor.type and blueprint:entity(j);
      if(entity) then spots[#spots + 1] = {x=entity.position.x, y=entity.position.y}; end
    end
  end
  local full = self.blueprint;
  for i, spot in ipairs(spots) do
    -- (a row of ours may be turned any way: the tail turned as it is, the wrong turn finds no room)
    for k, orient in ipairs(spot.orient and {spot.orient} or Orientation.all(Orientation.base().turns)) do
      local tail = BlueprintLibrary.get(name, orient);
      anchor = tail.anchors[1];
      local entity = row_end(player, anchor, spot);
      if(entity) then
        -- from one boiler of the row to the one before it: the anchor and the tail's boiler next to it
        local back, own = nil, 0;
        for j, b in ipairs(tail.buildings) do
          if(b.type == anchor.type) then
            own = own + 1;
            local dx, dy = anchor.position.x - b.position.x, anchor.position.y - b.position.y;
            if(not back or dx * dx + dy * dy < back.x * back.x + back.y * back.y) then back = {x=dx, y=dy}; end
          end
        end
        local length, boiler = 0, entity;
        while(boiler) do
          length = length + 1;
          boiler = row_end(player, anchor, {x=spot.x + length * back.x, y=spot.y + length * back.y});
        end
        if(length + own <= Floorplan.C.ROW_BOILERS) then
          local position = {x=math.floor(spot.x - anchor.position.x + 0.5) + 0.5,
            y=math.floor(spot.y - anchor.position.y + 0.5) + 0.5};
          self.blueprint, self.reusing = tail, {[entity.unit_number]=true};
          -- (its first belt goes on the tile the row keeps past its own)
          for j, b in ipairs(tail.buildings) do
            if(prototypes.entity[b.type].type == "transport-belt") then
              self.in_line = {joint=math.floor(position.x + b.position.x - 0.5) .. "," .. math.floor(position.y + b.position.y - 0.5)};
              break;
            end
          end
          local fits = not self:isBadSpot(position) and self:canBuildAtPosition(player, position);
          if(not fits and spot.orient) then
            log("No room to carry on the row at " .. spot.x .. ", " .. spot.y .. ": " .. Floorplan.why(player, self, position), "INFO");
          end
          self.reusing, self.in_line = nil, nil;
          if(fits) then
            self.full = full;
            return position;
          end
          self.blueprint = full;
        end
      end
    end
  end
  return nil;
end

-- For a blueprint that runs on our power (blueprint.powered): the spot where its
-- first pole is as close as it can be to a pole of ours on a network, yet
-- within the wire reach of both, so the game wires them together. Our poles
-- nearest the player first.
-- For a blueprint that takes an item: the spot where the head of its belt is
-- the tile right in front of an end of ours sending that item, in line with
-- it, so the items run on with no line to lay (an assembler at the end of a
-- furnace block's plate belt, the next one after it), as the replay's
-- machines stand at the end of its smelter rows. With several heads every
-- other head that lands in front of such an end is in line too. An end whose blueprint waits for
-- its own item counts: the chain is built ahead of the furnaces. The ends nearest the player
-- first; nil when none has room.
function BuildBlueprintTask:findInLine(player)
  local heads = {};
  for i, port in ipairs(self.blueprint.ports or {}) do
    if(port.kind == "in") then heads[#heads + 1] = port; end
  end
  if(#heads == 0) then
    return nil;
  end
  -- (a block with fluid takes only an end that has the item: its pipe reaches anywhere, a belt does not.
  -- In line with the dry coal end of a furnace line the plastic plant got none, 2026-12-11)
  local senders = (ConnectBelts.open(player, not self.blueprint.fluid_in));
  table.sort(senders, function(a, b)
    return util.distance(player.position, a.entity.position) < util.distance(player.position, b.entity.position);
  end);
  -- tile key -> sender in front of which a head may go
  local fronts = {};
  for i, sender in ipairs(senders) do
    local tile = ConnectBelts.beside(sender.entity, 1);
    fronts[tile.x .. "," .. tile.y] = sender;
  end
  local function direction(building) return building.direction or defines.direction.north; end
  for i, sender in ipairs(senders) do
    for j, port in ipairs(heads) do
      local head = self.blueprint.buildings[port.index];
      if(sender.item == port.item and sender.entity.direction == direction(head)) then
        local tile = ConnectBelts.beside(sender.entity, 1);
        -- the head's tile is corner + its position, the location the center of tile (0, 0)
        local position = {x=tile.x + 0.5 - head.position.x + 0.5, y=tile.y + 0.5 - head.position.y + 0.5};
        local corner = {x=math.floor(position.x), y=math.floor(position.y)};
        -- the heads in line: no lane to keep from what they continue, and they go on those tiles
        self.in_line = {};
        for k, other in ipairs(heads) do
          local building = self.blueprint.buildings[other.index];
          local key = math.floor(corner.x + building.position.x) .. "," .. math.floor(corner.y + building.position.y);
          local front = fronts[key];
          if(front and front.item == other.item and front.entity.direction == direction(building)) then
            self.in_line[key] = other.index;
          end
        end
        local fits = not self:isBadSpot(position) and self:canBuildAtPosition(player, position);
        self.in_line = nil;
        if(fits) then
          return position;
        end
      end
    end
  end
  return nil;
end

function BuildBlueprintTask:findPoweredLocation(player)
  local index, prototype = first_pole(self.blueprint);
  if(not index) then
    return nil;
  end
  local offset = self.blueprint.buildings[index].position;
  local poles = {};
  for i, pole in pairs(player.surface.find_entities_filtered{force=player.force, type="electric-pole"}) do
    if(pole.electric_network_id) then poles[#poles + 1] = pole; end
  end
  -- a blueprint that takes a line stands as near as it can to the end it is
  -- to be fed from; the others nearest the player
  local from = player.position;
  -- one that takes a fluid stands as near as it can to the tank that holds it
  if(self.blueprint.fluid_in) then
    local tank = ConnectPipes.tank(player, self.blueprint.fluid_in);
    if(tank) then from = tank.position; end
  end
  local taken = {};
  for i, port in ipairs(self.blueprint.ports or {}) do
    if(port.kind == "in") then taken[port.item] = true; end
  end
  if(next(taken)) then
    for i, sender in ipairs((ConnectBelts.open(player))) do
      if(taken[sender.item]) then
        from = sender.entity.position;
        break;
      end
    end
  end
  table.sort(poles, function(a, b)
    return util.distance(from, a.position) < util.distance(from, b.position);
  end);
  local reused = self:findAtOurLab(player, poles, offset, prototype);
  if(reused) then
    return reused;
  end
  -- (in lines: straight after a sender's end, with a straight belt between)
  local aligned = self:findInLine(player);
  if(aligned) then
    return aligned;
  end
  -- a machine of a chain first where the next ones have room after it, else anywhere
  local passes = self:chainStep() and {ROOM_AHEAD, 0} or {0};
  for k, room in ipairs(passes) do
    local found = self:searchNearPoles(player, poles, offset, prototype, room) or
      (self.blueprint.ports and self:searchAround(player, poles[1] and poles[1].position or from, room));
    if(found) then
      return found;
    end
  end
  return nil;
end

-- For a blueprint with belt ends (a machine of a chain, a furnace block) that
-- finds no spot in wire reach of our poles: the nearest one within AROUND
-- tiles of `from`, with `room` more of it fitting in line after it; the
-- wire_poles rule joins its poles to ours afterwards.
function BuildBlueprintTask:searchAround(player, from, room)
  local center = {x=math.floor(from.x) + 0.5, y=math.floor(from.y) + 0.5};
  local candidates = {};
  for dx = -AROUND, AROUND, 2 do
    for dy = -AROUND, AROUND, 2 do
      local distance = math.sqrt(dx * dx + dy * dy);
      if(distance <= AROUND) then
        candidates[#candidates + 1] = {x=center.x + dx, y=center.y + dy, distance=distance};
      end
    end
  end
  table.sort(candidates, function(a, b)
    if(a.distance ~= b.distance) then return a.distance < b.distance; end
    if(a.y ~= b.y) then return a.y < b.y; end
    return a.x < b.x;
  end);
  for i, candidate in ipairs(candidates) do
    local position = {x=candidate.x, y=candidate.y};
    if(not self:isBadSpot(position) and self:canBuildAtPosition(player, position) and
        (room == 0 or self:roomAhead(player, position, room))) then
      return position;
    end
  end
  return nil;
end

-- The shift from a machine of a chain to the next in line under it: a
-- blueprint that sends on what it takes, as far as it reaches in the way its
-- heads face; nil for any other.
function BuildBlueprintTask:chainStep()
  local head, through = nil, false;
  for i, port in ipairs(self.blueprint.ports or {}) do
    if(port.kind == "in") then
      head = head or self.blueprint.buildings[port.index];
      for j, other in ipairs(self.blueprint.ports) do
        through = through or (other.kind == "out" and other.item == port.item);
      end
    end
  end
  if(not head or not through) then
    return nil;
  end
  local v = ({[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0},
    [defines.direction.south]={0, 1}, [defines.direction.west]={-1, 0}})[head.direction or defines.direction.north];
  local min_x, min_y, max_x, max_y = math.huge, math.huge, -math.huge, -math.huge;
  for i, item in pairs(self.blueprint.geometry) do
    min_x, max_x = math.min(min_x, item.position.x), math.max(max_x, item.position.x);
    min_y, max_y = math.min(min_y, item.position.y), math.max(max_y, item.position.y);
  end
  return {x=v[1] * (max_x - min_x + 1), y=v[2] * (max_y - min_y + 1)};
end

-- Whether `count` more of the blueprint fit in line after the one at `position`
-- (their heads on the tiles where its ends hand on).
function BuildBlueprintTask:roomAhead(player, position, count)
  local step = self:chainStep();
  for n = 1, count do
    local at = {x=position.x + step.x * n, y=position.y + step.y * n};
    local corner = {x=math.floor(at.x), y=math.floor(at.y)};
    self.in_line = {};
    for i, port in ipairs(self.blueprint.ports) do
      if(port.kind == "in") then
        local building = self.blueprint.buildings[port.index];
        self.in_line[math.floor(corner.x + building.position.x) .. "," .. math.floor(corner.y + building.position.y)] = port.index;
      end
    end
    Floorplan.carry_tiles(self.blueprint, corner, self.in_line);
    local fits = self:canBuildAtPosition(player, at);
    self.in_line = nil;
    if(not fits) then
      return false;
    end
  end
  return true;
end

-- The spot nearest our poles, in wire reach of one, with `room` more of it
-- fitting in line after it (roomAhead), or nil.
function BuildBlueprintTask:searchNearPoles(player, poles, offset, prototype, room)
  for i, pole in ipairs(poles) do
    local reach = math.min(pole.prototype.get_max_wire_distance(), prototype.get_max_wire_distance());
    local center = {x=math.floor(pole.position.x) + 0.5, y=math.floor(pole.position.y) + 0.5};
    local candidates = {};
    local r = math.floor(reach);
    for dx = -r, r do
      for dy = -r, r do
        local at = {x=center.x + dx, y=center.y + dy};
        local distance = util.distance(pole.position, at);
        if((dx ~= 0 or dy ~= 0) and distance <= reach - 0.01) then
          candidates[#candidates + 1] = {at=at, distance=distance};
        end
      end
    end
    table.sort(candidates, function(a, b)
      if(a.distance ~= b.distance) then return a.distance < b.distance; end
      if(a.at.y ~= b.at.y) then return a.at.y < b.at.y; end
      return a.at.x < b.at.x;
    end);
    for j, candidate in ipairs(candidates) do
      -- the pole's tile is corner + offset, the location the center of tile (0, 0)
      local position = {x=math.floor(candidate.at.x - offset.x) + 0.5, y=math.floor(candidate.at.y - offset.y) + 0.5};
      if(not self:isBadSpot(position) and self:canBuildAtPosition(player, position) and
          (room == 0 or self:roomAhead(player, position, room))) then
        return position;
      end
    end
  end
  return nil;
end

-- Whether the building at `at` (its center) can stand on every tile it covers:
-- dry land with no cliff and nothing of ours, and, for a partial blueprint that
-- runs on our power, no building of ours within LANE.
function BuildBlueprintTask:footprintFree(player, building, at)
  local area = BlueprintString.footprint(prototypes.entity[building.type], at, building.direction or defines.direction.north);
  local surface = player.surface;
  for x = area.x0, area.x1 do
    for y = area.y0, area.y1 do
      local tile = surface.get_tile(x, y);
      if(not tile.valid or tile.prototype.name == impassibleTiles[1] or is_water(tile)) then
        return false;
      end
      if(Floorplan.covers(player, x + 0.5, y + 0.5, self.slot, Floorplan.stage_now(player), self.in_line)) then
        return false;
      end
      if(self:onPortTile(player, {x=x + 0.5, y=y + 0.5})) then
        return false;
      end
      if(surface.count_entities_filtered{area={{x + 0.1, y + 0.1}, {x + 0.9, y + 0.9}}, type="cliff", limit=1} > 0) then
        return false;
      end
    end
  end
  -- under the building nothing of ours (a belt laid between two others either);
  -- round it, in the lane, only what the character walks over
  for i, entity in pairs(surface.find_entities_filtered{area={{area.x0 + 0.1, area.y0 + 0.1},
      {area.x1 + 0.9, area.y1 + 0.9}}, force=player.force}) do
    if(entity.type ~= "character" and not self:going(entity)) then
      return false;
    end
  end
  local margin = (self.blueprint.powered and not self.in_plan) and LANE or 0;
  local around = {{area.x0 - margin + 0.1, area.y0 - margin + 0.1}, {area.x1 + margin + 0.9, area.y1 + margin + 0.9}};
  for i, entity in pairs(surface.find_entities_filtered{area=around, force=player.force}) do
    if(margin > 0 and not WALKABLE[entity.type] and not self:going(entity)) then
      return false;
    end
  end
  return true;
end

-- Whether the tiles beside the blueprint's ports, where a line is to run
-- from or to, are free land.
function BuildBlueprintTask:portsFree(surface, force, corner)
  local in_line = {};
  for key, index in pairs(self.in_line or {}) do in_line[index] = true; end
  for i, port in ipairs(self.blueprint.ports or {}) do
    local index, ahead = port.index, port.kind == "out" and 1 or -1;
    -- (in line with a sender, behind the head is that sender's end)
    local building = not in_line[index] and self.blueprint.buildings[index];
    if(building) then
      local tile = ConnectBelts.beside({direction=building.direction or defines.direction.north,
        position={x=corner.x + building.position.x, y=corner.y + building.position.y}}, ahead);
      if(is_water(surface.get_tile(tile.x, tile.y))) then
        return false;
      end
      for i, entity in pairs(surface.find_entities_filtered{area={{tile.x + 0.1, tile.y + 0.1}, {tile.x + 0.9, tile.y + 0.9}},
          force=force}) do
        if((not WALKABLE[entity.type] or entity.type == "transport-belt") and not self:going(entity)) then
          return false;
        end
      end
    end
  end
  return true;
end

-- For a partial blueprint with its geometry tile (0, 0) at `position`: the
-- drills to leave out ({building index = true}) and how many stay, or nil when
-- the rest of it doesn't fit or fewer than partial.min_drills would stay.
function BuildBlueprintTask:partialFit(player, position)
  local corner = {x=math.floor(position.x), y=math.floor(position.y)};
  local drills = {};
  for i, building in ipairs(self.blueprint.buildings) do
    local at = {x=corner.x + building.position.x, y=corner.y + building.position.y};
    if(prototypes.entity[building.type].type == "mining-drill") then
      drills[#drills + 1] = {index=i, building=building, at=at};
    elseif(not self:footprintFree(player, building, at)) then
      return nil;
    end
  end
  if(not self:portsFree(player.surface, player.force, corner)) then
    return nil;
  end
  local skip, kept = {}, 0;
  for i, drill in ipairs(drills) do
    local expected = drill.building.resource or self.blueprint.resource;
    local resources = resources_in_mining_area(player.surface, prototypes.entity[drill.building.type], drill.at);
    local fits = #resources > 0;
    for j, resource in ipairs(resources) do
      fits = fits and resource.name == expected;
    end
    if(fits and self:footprintFree(player, drill.building, drill.at)) then
      kept = kept + 1;
    else
      skip[drill.index] = true;
    end
  end
  if(kept < math.max(self.blueprint.partial.min_drills or 1, 1)) then
    return nil;
  end
  return skip, kept;
end

-- Whether `entity` goes before this one is built (self.over: {unit_number = ...}, the spot looked at).
function BuildBlueprintTask:going(entity)
  return self.over ~= nil and entity.unit_number ~= nil and self.over[entity.unit_number] ~= nil;
end

--[[
  What of ours may be taken down for this drill column: the placed blueprints
  of burner drills on its ore, and those standing against them (`shared`: the
  red science at a burner iron column). Those out of ore too, until rebuild_depleted
  gets to them, and what stood against one it has moved away: passed by, a pole of
  such red science kept the drill pair of R44 off its spot, and the iron of the
  green science with it (seed 4, 2026-12-18: oil not reached in 150 min).
  {entities={[unit_number] = placed blueprint}, drills={[placed] = its burner drills},
   against={[placed] = {those standing against it}}, host={[one standing against] = the burner one}}
]]
function BuildBlueprintTask:burners(player)
  local resource = self.blueprint.resource;
  local manager, list = storage.resource_managers and storage.resource_managers[player.index], {};
  for i, source in ipairs(manager and manager.sources or {}) do
    -- (not Rule.blueprints: those work)
    if(source.blueprint and source.blueprint:allPlaced()) then list[#list + 1] = source.blueprint; end
  end
  local found = {entities={}, drills={}, against={}, host={}};
  local function add(placed)
    for i, building in ipairs(placed.buildings) do
      local entity = placed:entity(i);
      if(entity) then found.entities[entity.unit_number] = placed; end
    end
  end
  for i, placed in ipairs(list) do
    local drills = 0;
    for j, building in ipairs(placed.buildings) do
      if(building.type == "burner-mining-drill") then drills = drills + 1; end
    end
    if(placed.resource == resource and not placed.partial and drills > 0) then
      add(placed);
      found.drills[placed] = drills;
    end
  end
  for i, placed in ipairs(list) do
    if(placed.shared == resource) then
      local corner = BuildBlueprintTask.corner_of(placed);
      local hosts, left = {}, corner ~= nil;
      for j, building in ipairs(corner and placed.shared_buildings or {}) do
        local entity = player.surface.find_entity(building.type, {x=corner.x + building.position.x, y=corner.y + building.position.y});
        if(entity) then left = false; end
        local host = entity and found.entities[entity.unit_number];
        if(host and found.drills[host] and not hosts[host]) then
          hosts[host] = true;
          found.against[host] = found.against[host] or {};
          table.insert(found.against[host], placed);
          found.host[placed] = host;
        end
      end
      -- (left: nothing of the column it stood against is there any more)
      if(found.host[placed] or left) then add(placed); end
    end
  end
  return found;
end

-- Of `found` (burners) what lies under this blueprint at `position` (its drills of `skip` left out) or on the
-- tile beside its ports; and their burner drills. A burner column and what stands against it go together.
function BuildBlueprintTask:under(player, position, skip, found)
  local corner = {x=math.floor(position.x), y=math.floor(position.y)};
  local hit, seen, drills = {}, {}, 0;
  local function add(placed)
    if(not seen[placed]) then
      seen[placed] = true;
      hit[#hit + 1] = placed;
      drills = drills + (found.drills[placed] or 0);
      if(found.host[placed]) then add(found.host[placed]); end
      for i, other in ipairs(found.against[placed] or {}) do add(other); end
    end
  end
  local function at(x0, y0, x1, y1)
    for i, entity in pairs(player.surface.find_entities_filtered{area={{x0 + 0.1, y0 + 0.1}, {x1 + 0.9, y1 + 0.9}},
        force=player.force}) do
      local placed = entity.unit_number and found.entities[entity.unit_number];
      if(placed) then add(placed); end
    end
  end
  for i, building in ipairs(self.blueprint.buildings) do
    if(not skip[i]) then
      local area = BlueprintString.footprint(prototypes.entity[building.type],
        {x=corner.x + building.position.x, y=corner.y + building.position.y}, building.direction or defines.direction.north);
      at(area.x0, area.y0, area.x1, area.y1);
    end
  end
  for i, port in ipairs(self.blueprint.ports or {}) do
    local building = self.blueprint.buildings[port.index];
    local tile = ConnectBelts.beside({direction=building.direction or defines.direction.north,
      position={x=corner.x + building.position.x, y=corner.y + building.position.y}}, port.kind == "out" and 1 or -1);
    at(tile.x, tile.y, tile.x, tile.y);
  end
  return hit, drills;
end

-- Of the spots on `resources` where taking burners down is worth it against `free` drills (Floorplan.worth),
-- the one that gains most ore, the first among equals: position, skip, drills kept, what to take down.
function BuildBlueprintTask:replacingSpot(player, resources, drills, free, found)
  local tried, best, score = {}, nil, nil;
  self.over = found.entities;
  for i, resource in ipairs(resources) do
    for j, drill in ipairs(drills) do
      local position = {x=math.floor(resource.position.x - drill.position.x) + 0.5,
        y=math.floor(resource.position.y - drill.position.y) + 0.5};
      local key = position.x .. "," .. position.y;
      if(not tried[key] and not self:isBadSpot(position)) then
        tried[key] = true;
        local skip, kept = self:partialFit(player, position);
        if(skip and kept - free >= Floorplan.C.GAIN_MIN and (not score or kept > score)) then
          local old, burners = self:under(player, position, skip, found);
          if(Floorplan.worth(kept, free, burners) and (not score or kept - burners / 2 > score)) then
            best, score = {position=position, skip=skip, kept=kept, old=old}, kept - burners / 2;
          end
        end
      end
    end
  end
  self.over = nil;
  if(not best) then return nil; end
  return best.position, best.skip, best.kept, best.old;
end

-- The spot for a partial blueprint: of those within the first search radius
-- that has any, the one that takes the most drills, nearest the search origin
-- among equals. Sets self.skip. A spot is tried for every ore tile as the
-- center of every drill, so that it is found whichever drills are left out.
function BuildBlueprintTask:findPartialLocation(player)
  local origin = self:searchOrigin(player);
  local drills = {};
  for i, building in ipairs(self.blueprint.buildings) do
    if(prototypes.entity[building.type].type == "mining-drill") then
      drills[#drills + 1] = building;
    end
  end
  local found = Rules.on(player, "replace_burners") and self:burners(player) or nil;
  if(found and not next(found.drills)) then found = nil; end
  local tried = {};
  for i, radius in ipairs(SEARCH_RADII) do
    local resources = player.surface.find_entities_filtered{position=origin, radius=radius, name=self.blueprint.resource};
    table.sort(resources, function(a, b)
      local da, db = util.distance(origin, a.position), util.distance(origin, b.position);
      if(da ~= db) then return da < db; end
      if(a.position.y ~= b.position.y) then return a.position.y < b.position.y; end
      return a.position.x < b.position.x;
    end);
    local best, best_skip, most = nil, nil, 0;
    for j, resource in ipairs(resources) do
      for k, drill in ipairs(drills) do
        local position = {x=math.floor(resource.position.x - drill.position.x) + 0.5,
          y=math.floor(resource.position.y - drill.position.y) + 0.5};
        local key = position.x .. "," .. position.y;
        if(most < #drills and not tried[key] and not self:isBadSpot(position)) then
          tried[key] = true;
          local skip, kept = self:partialFit(player, position);
          if(skip and kept > most) then
            best, best_skip, most = position, skip, kept;
          end
        end
      end
    end
    if(found and #resources > 0 and Floorplan.tight(#drills, most)) then
      local position, skip, kept, old = self:replacingSpot(player, resources, drills, most, found);
      if(position) then
        self.skip, self.take_down = skip, old;
        log(self.blueprint.name .. ": room for " .. kept .. " of " .. #drills .. " drills where burners stand (" ..
          most .. " on free ground)", "INFO");
        return position;
      end
    end
    if(best) then
      self.skip = best_skip;
      log(self.blueprint.name .. ": room for " .. most .. " of " .. #drills .. " drills", "INFO");
      return best;
    end
  end
  return nil;
end

-- Center of the blueprint's geometry tile (0, 0), or nil: the spot nearest the
-- search origin where it fits. Sets self.refused to the reason when it is not to be built at all.
function BuildBlueprintTask:findLocation(player)
  self.refused = nil;
  -- (a spot tried before was the tail's: the whole blueprint again)
  if(self.full) then self.blueprint, self.full = self.full, nil; end
  if(self.blueprint.tail) then
    local position = self:findAtTail(player);
    if(position) then return position; end
  end
  -- seq [on]: see docs/build-order.md
  -- one fed by a blueprint of its own (fed_by) waits for one to stand with its end free
  if(self.blueprint.fed_by and #ConnectBelts.waiting_for(player, self.blueprint) == 0) then
    log(self.blueprint.name .. ": no " .. self.blueprint.fed_by .. " of ours waits for it", "WARN");
    -- (its own was refused: so is this one, not every one of its name)
    for i, entry in ipairs(storage.not_built and storage.not_built[player.index] or {}) do
      if(entry.name == self.blueprint.fed_by) then
        self.refused = "no " .. entry.name .. " feeds it (" .. (entry.slot or "one") .. " was not built)";
      end
    end
    return nil;
  end
  self.port_tiles = ConnectBelts.port_tiles(player);
  self.take_down = nil;
  -- the spot the plan of the base has for it, else the bot's own search
  local position;
  if(Rules.on(player, "floorplan")) then position, self.refused = Floorplan.spot(player, self); end
  if(not position and not self.refused) then
    self.in_plan = nil;
    position = self:searchLocation(player);
  end
  self.port_tiles = nil;
  return position;
end

-- How far after the end that feeds it a blueprint with fed_by is looked for
-- (belt tiles), and how far to the side of that end's line.
local SOURCE_FAR, SOURCE_ASIDE = 40, 6;

--[[
  The spot of a blueprint fed by one of its own (fed_by): the tile behind its
  head straight after that one's end, ORE_GAP tiles on or the first further one
  with room, so that the line is straight and turns once into the head; off
  that line by up to SOURCE_ASIDE only when nothing on it fits. nil when none.
]]
function BuildBlueprintTask:findAtSource(player)
  local port;
  for i, p in ipairs(self.blueprint.ports or {}) do
    if(p.kind == "in") then port = port or p; end
  end
  if(not port) then
    return nil;
  end
  local head = self.blueprint.buildings[port.index];
  local direction = head.direction or defines.direction.north;
  -- (the tile behind the head, from the blueprint's tile (0, 0))
  local behind = ConnectBelts.beside({direction=direction, position={x=head.position.x, y=head.position.y}}, -1);
  for i, sender in ipairs(ConnectBelts.waiting_for(player, self.blueprint)) do
    local from = ConnectBelts.beside(sender.entity, 1);
    local on = ConnectBelts.beside(sender.entity, 2);
    local vx, vy = on.x - from.x, on.y - from.y;
    for aside = 0, SOURCE_ASIDE do
      for far = Floorplan.C.ORE_GAP - 1, SOURCE_FAR do
        for side = 1, aside == 0 and 1 or 2 do
          local shift = side == 1 and aside or -aside;
          local gx, gy = from.x + vx * far - vy * shift, from.y + vy * far + vx * shift;
          local position = {x=gx - behind.x + 0.5, y=gy - behind.y + 0.5};
          if(not self:isBadSpot(position) and self:canBuildAtPosition(player, position)) then
            return position;
          end
        end
      end
    end
  end
  return nil;
end

-- The port of a fluid: by our building nearest a pumpjack of ours, so the pipe is short and the tank stays at
-- the base. Nil while no pumpjack stands.
function BuildBlueprintTask:findAtPumpjack(player)
  local pumps, others = {}, {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, building in ipairs(blueprint.buildings or {}) do
      local entity = building.entity;
      if(entity and entity.valid) then
        if(building.type == "pumpjack") then pumps[#pumps + 1] = entity;
        -- (the pumpjack's own pole is no part of the base)
        elseif(not blueprint.far) then others[#others + 1] = entity; end
      end
    end
  end
  local best, distance;
  for i, pump in ipairs(pumps) do
    for j, entity in ipairs(others) do
      local d = util.distance(pump.position, entity.position);
      if(not distance or d < distance) then best, distance = entity.position, d; end
    end
  end
  return best and self:searchAround(player, best, 0);
end

-- Whether a blueprint with fluid, put at `position`, would leave less than two tiles to a pipe or a tank of
-- ours: against one the fluids meet (a plant's gas inlet on the crude pipe), and a single tile between is the
-- joint of both, where no pipe can be led (2026-12-11).
function BuildBlueprintTask:touchesPipes(player, position)
  local blueprint = self.blueprint;
  if(not (blueprint.fluid_in or blueprint.fluid_out)) then return false; end
  for i, building in ipairs(blueprint.buildings) do
    local prototype = prototypes.entity[building.type];
    local x, y = position.x + building.position.x, position.y + building.position.y;
    local w, h = prototype.tile_width / 2 + 2, prototype.tile_height / 2 + 2;
    if(player.surface.count_entities_filtered{area={{x - w + 0.1, y - h + 0.1}, {x + w - 0.1, y + h - 0.1}},
        force=player.force, type={"pipe", "pipe-to-ground", "storage-tank"}} > 0) then
      return true;
    end
  end
  return false;
end

function BuildBlueprintTask:searchLocation(player)
  if(self.blueprint.port_of) then
    return self:findAtPumpjack(player);
  end
  -- seq [on]: its furnaces are those of a burner column, which has to stand
  if(self.blueprint.shared) then
    return self:findAtColumn(player);
  end
  if(self.blueprint.fed_by) then
    local position = self:findAtSource(player);
    if(position) then
      return position;
    end
  end
  if(self.blueprint.powered and self.blueprint.resource == nil) then
    return self:findPoweredLocation(player);
  end
  if(self.blueprint.partial) then
    return self:findPartialLocation(player);
  end
  local origin = self:searchOrigin(player);
  local anchor = BuildBlueprintTask.anchor(self.blueprint);
  if(self.blueprint.power) then
    local searches = {};
    for i, radius in ipairs(SEARCH_RADII) do searches[#searches + 1] = {origin, radius}; end
    local start = player.force.get_spawn_position(player.surface);
    for i, radius in ipairs(WATER_FROM_START) do searches[#searches + 1] = {start, radius, generate=true}; end
    for i, search in ipairs(searches) do
      if(search.generate) then
        player.surface.request_to_generate_chunks(search[1], math.ceil(search[2] / 32));
        player.surface.force_generate_chunk_requests();
      end
      for j, water in ipairs(shore_tiles(player.surface, search[1], search[2])) do
        local position = {x=water.x - anchor.x, y=water.y - anchor.y};
        if(not self:isBadSpot(position) and self:canBuildAtPosition(player, position)) then
          return position;
        end
      end
    end
    return nil;
  end
  local radii = SEARCH_RADII;
  if(self.blueprint.far) then radii = {SEARCH_RADII[1], SEARCH_RADII[2], FAR_FIRST, self.blueprint.far}; end
  -- (a well too far from the port's pipes would stop the whole network: ConnectPipes.in_extent)
  local network = self.blueprint.resource == "crude-oil" and ConnectPipes.extent(player, "crude-oil") or nil;
  local found, left_out = nil, 0;
  for i, radius in ipairs(radii) do
    if(radius > SEARCH_RADII[#SEARCH_RADII]) then
      -- (nothing near: the map that far out is generated, as the plan of the base does near the landing. In
      -- steps: with 600 tiles round at once, 3330 chunks, the whole surface's searches made the game 3 times
      -- slower, 2026-12-11)
      player.surface.request_to_generate_chunks(origin, math.ceil(radius / 32));
      player.surface.force_generate_chunk_requests();
    end
    local resources = player.surface.find_entities_filtered{position=origin, radius=radius, name=self.blueprint.resource}
    table.sort(resources, function(a, b)
      return util.distance(origin, a.position) < util.distance(origin, b.position);
    end)
    left_out = 0; -- (each radius has the wells of the one before)
    for j, resource in ipairs(resources) do
      local position = {x=resource.position.x - anchor.x, y=resource.position.y - anchor.y};
      if(not ConnectPipes.in_extent(network, resource.position)) then
        left_out = left_out + 1;
      elseif(not self:isBadSpot(position) and self:canBuildAtPosition(player, position)) then
        found = position;
        break;
      end
    end
    if(found) then break; end
  end
  if(left_out > 0) then
    log(left_out .. " wells left out: with them the crude network would be over the pipeline extent of " ..
      ConnectPipes.EXTENT .. " tiles", "INFO");
  end
  return found;
end

-- The building types of `required` ({type = count}) in the order to craft
-- them: those another of them is crafted from last. The game crafts a drill
-- out of a furnace already in the inventory, so a furnace crafted for the
-- blueprint before the drill went into the drill and was crafted again.
-- Otherwise by name, so runs repeat.
function BuildBlueprintTask.craft_order(required)
  local types = {};
  for type in pairs(required) do types[#types + 1] = type; end
  local function ingredient(type)
    for i, other in ipairs(types) do
      local recipe = prototypes.recipe[other];
      for j, item in ipairs(recipe and recipe.ingredients or {}) do
        if(item.name == type) then return true; end
      end
    end
    return false;
  end
  local last = {};
  for i, type in ipairs(types) do last[type] = ingredient(type); end
  table.sort(types, function(a, b)
    if(last[a] ~= last[b]) then return last[b]; end
    return a < b;
  end);
  return types;
end

-- `tasks` (each with a `position`) in walking order from `from`: the nearest
-- first, then always the one nearest to the last. Ties by position, so runs
-- repeat.
function BuildBlueprintTask.nearest_first(tasks, from)
  local left, result, at = {}, {}, from;
  for i, task in ipairs(tasks) do left[i] = task; end
  while(#left > 0) do
    local best, best_distance;
    for i, task in ipairs(left) do
      local distance = util.distance(at, task.position);
      local better = not best_distance or distance < best_distance - 1e-9 or
        (math.abs(distance - best_distance) <= 1e-9 and (task.position.y < left[best].position.y or
          (task.position.y == left[best].position.y and task.position.x < left[best].position.x)));
      if(better) then
        best, best_distance = i, distance;
      end
    end
    local task = table.remove(left, best);
    result[#result + 1] = task;
    at = task.position;
  end
  return result;
end

function BuildBlueprintTask:tick (args)
  local player = args.player;

  if(self.built) then
    -- the build tasks are done but achieved() said a building is missing
    if((self.repairs or 0) < REPAIRS) then
      self:placeMissing(args);
    elseif(not self:leaveOut()) then
      self:retryElsewhere(player);
    end
    return;
  end

  if(not self.location) then
    if(self.blueprint.resource == nil and not self.blueprint.powered and not self.blueprint.port_of) then
      self:fail(player, "don't know where to put " .. self.blueprint.name .. ": it needs no resource");
      return;
    end
    self.location = self:findLocation(player);
    if(self.refused) then
      self:refuse(player, self.refused);
      return;
    end
    if(not self.location) then
      local reach = self.blueprint.power and WATER_FROM_START[#WATER_FROM_START] or SEARCH_RADII[#SEARCH_RADII];
      local where = self.blueprint.resource and (self.blueprint.resource .. " spot within " .. reach .. " tiles")
        or "spot in wire reach of our poles";
      self:fail(player, "no place to build " .. self.blueprint.name .. ": no suitable " .. where);
      return;
    end
    log("Building " .. self.blueprint.name .. " at " .. self.location.x .. ", " .. self.location.y, "INFO");
    -- show the player what is about to stand there
    self.plan = BlueprintPlan.draw(self.blueprint, self.location, player.surface, nil, nil, self.skip);
  end

  -- get the buildings first, the spot is reserved in self.location
  local required_buildings = {};
  for i, building in pairs(self.blueprint.buildings) do
    -- (one of ours stands there already, or there is no place for it)
    if(not (self.reuse and self.reuse[i]) and not (self.skip and self.skip[i])) then
      required_buildings[building.type] = (required_buildings[building.type] or 0) + 1;
    end
  end
  -- what is still in the hand-craft queue counts: it is crafted on the way
  -- to the spot, and PlaceBuildingTask waits for it if need be
  local crafts = {};
  for i, type in ipairs(BuildBlueprintTask.craft_order(required_buildings)) do
    local count = required_buildings[type];
    local inv_count = Inventories.count_with_queue(player, type);
    local recipe = player.force.recipes[type];
    if(inv_count < count and recipe and not recipe.enabled) then
      -- a locked recipe (the lab and the pole wait for electronics, which 10
      -- copper plates unlock): research it first, or CraftRecipeTask would
      -- wait for ever
      local tech = ResearchResourceSource.technology_for(player.force, type);
      if(not tech) then
        self:fail(player, "can't build " .. self.blueprint.name .. ": the recipe of " .. type .. " is locked behind research");
        return;
      end
      log("Researching " .. tech .. " first: " .. self.blueprint.name .. " needs " .. type, "INFO");
      args.machine:pushSingle(ResearchTriggerTask:new{tech=tech});
      return;
    end
    if(inv_count < count) then
      local required_count = count - inv_count;
      log("We require " .. required_count .. " more " .. type .. " for this blueprint", "INFO");
      -- qty counts crafts: a belt craft makes two
      local recipe = prototypes.recipe[type];
      local per_craft = recipe and Recipes.product_amount(recipe, type) or 1;
      crafts[#crafts + 1] = CraftRecipeTask:new{recipe=type, qty=math.ceil(required_count / math.max(per_craft, 1)),
        background=true};
    end
  end
  if(#crafts > 0) then
    args.machine:pushStart(crafts);
    return;
  end
  -- the burner drills in the spot go now that the new buildings are in the inventory
  local old = self.take_down and table.remove(self.take_down, 1);
  if(old) then
    storage.replaced = storage.replaced or {};
    storage.replaced[player.index] = storage.replaced[player.index] or {};
    table.insert(storage.replaced[player.index], old.name); -- (no longer expected to stand: StageTask:expected)
    log(old.name .. " makes room for " .. self.blueprint.name, "INFO");
    args.machine:pushSingle(RebuildBlueprintTask:new{blueprint=old, for_good=true});
    return;
  end

  -- Geometry offsets are tile centers relative to tile (0, 0); building
  -- offsets are entity centers relative to that tile's top-left corner, so a
  -- 2x2 building at {x=1, y=1} covers geometry tiles 0..1 x 0..1.
  local blueprint = self.blueprint:instantiate();
  local corner = {x=math.floor(self.location.x), y=math.floor(self.location.y)};
  blueprint.corner = corner; -- (BuildBlueprintTask.corner_of)
  blueprint.slot = self.slot; -- (its cell in the plan: ConnectBelts follows the planned belts)
  -- a partial one (a drill column) is built from beside it
  local outside = BuildBlueprintTask.outside_of(blueprint, corner);
  local tasks = {};
  for i, building in pairs(blueprint.buildings) do
    local reused = self.reuse and self.reuse[i];
    if(self.skip and self.skip[i]) then
      building.skipped = true;
    elseif(reused and reused.valid) then
      building.entity = reused; -- ours already (the power blueprint's lab)
    else
      tasks[#tasks + 1] = build_task(blueprint, building, outside);
    end
  end
  -- nearest first from where the character stands, each next one nearest to
  -- the last (the blueprint string's order jumped about the layout); a
  -- partial one keeps its order, built from beside it
  if(not outside) then
    tasks = BuildBlueprintTask.nearest_first(tasks, player.position);
  end
  -- light it up right away so it produces while the bot does other things
  for i, task in ipairs(Rules.on(player, "start_fuel") and blueprint:startTasks() or {}) do
    tasks[#tasks + 1] = task;
  end
  args.machine:pushStart(tasks);
  -- not usable until every building stands (see BlueprintResourceSource:is_valid)
  self.source = BlueprintResourceSource:new{blueprint=blueprint};
  storage.resource_managers[player.index]:register_source(self.source);
  self.built = blueprint;
  self.goal_set = true;
  Floorplan.built(player, self.slot);
end

-- The corner of a blueprint of ours that stands (its geometry tile (0, 0)):
-- kept since it was built, else worked out from one of its buildings.
function BuildBlueprintTask.corner_of(blueprint)
  if(blueprint.corner) then
    return blueprint.corner;
  end
  for i, building in ipairs(blueprint.buildings) do
    local entity = blueprint:entity(i);
    if(entity) then
      return {x=math.floor(entity.position.x - building.position.x + 0.5), y=math.floor(entity.position.y - building.position.y + 0.5)};
    end
  end
  return nil;
end
