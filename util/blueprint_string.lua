--[[
  BlueprintString: a Factorio blueprint string turned into blueprint data
  (see controllers/blueprints/blueprint.lua), so blueprints can be drawn in the
  game's own editor or taken from anywhere blueprints are shared instead of
  being written out tile by tile. blueprints/library.lua lists the ones the
  bot builds; tools/blueprint.js shows and makes strings outside the game.

  A string is "0" + base64(zlib(JSON)); helpers.decode_string and
  helpers.json_to_table read it (both work while control.lua loads).

  What the blueprint data needs and the string doesn't say is worked out
  from prototypes, by following the items:
   - a drill mines `resource` from its mining area (those tiles must be
     that ore, and only that, see 1.6) and drops it on whatever is at its
     drop position: a building, a belt, or the ground;
   - a belt carries what is on it to the belt in front (straight on or
     from the side), an underground belt to its exit, a splitter to both
     belts in front of it; a belt hands nothing to a building by itself;
   - an inserter takes from its pickup position (a belt, a furnace's
     result, a chest) and puts into its drop position; a burner inserter
     carrying fuel fuels itself from it. From a belt onto a belt it carries a
     line on (a furnace block's coal off its through belt into the ore belt's
     feeder): that feeder's head takes no line of its own;
   - a furnace smelts what it gets (fuel goes to its fuel slot);
   - an assembling machine makes its recipe (the blueprint's `recipe`) and
     an inserter can take the products; a lab takes the science packs it
     gets, and an inserter can pass them on to the next lab;
   - outputs, where the bot takes the product: a furnace result or an
     assembling machine's products no inserter takes away, a chest that gets
     something, or the fuel slots of drills fed coal by the blueprint (keeping
     a few);
   - inputs: every burner the bot keeps fueled, i.e. that gets no fuel
     from the blueprint; of those that do, the first gets fuel to start with.
     And the ingredients of an assembling machine that no inserter brings
     (slot "input"): the bot carries them; those an inserter brings only
     from the belt a line feeds (`takes`) have `line = true`: the bot
     carries them while no line does (FeedAssemblers). A burner whose fuel
     only a line brings has `line = true` and `via`, the belt its inserter
     takes from: the bot fuels it while that belt has no coal (Refuel); a
     burner inserter on the line needs nothing. And a chest that nothing fills
     but an inserter takes from (slot "chest"): the bot keeps it filled,
     and what it holds goes on from there like any other item. It holds
     what the assembling machines its inserters feed take and no building
     of the blueprint makes (the plates of a mall), else fuel - the coal of a
     smelting line, onto the belt the furnaces take from. A fuel chest's
     `burns` are the burners fed with fuel (no start fuel then: the chest
     starts them).
  It also checks the layout (BlueprintString.parse's third result): errors make
  a blueprint useless as a blueprint, warnings point at a weak layout.
]]
require 'util/orientation'

BlueprintString = {};

local FUEL = "coal";
local KEEP_FUEL = 5; -- what fuel outputs leave in a drill fed by another
local BELTS = {["transport-belt"] = true, ["underground-belt"] = true, ["splitter"] = true};

-- The blueprint table inside `text`, or nil and why not.
function BlueprintString.decode(text)
  text = (text or ""):gsub("%s", "");
  if(text:sub(1, 1) ~= "0") then
    return nil, "not a blueprint string (they start with 0)";
  end
  local json = helpers.decode_string(text:sub(2));
  local data = json and helpers.json_to_table(json);
  if(not data) then
    return nil, "can't decode it";
  end
  if(not data.blueprint) then
    return nil, "not a single blueprint (a book?)";
  end
  return data.blueprint;
end

-- `v` turned by `direction` (a defines.direction, 16 to a full turn).
local function rotate(v, direction)
  local x, y = v.x or v[1], v.y or v[2];
  for i = 1, math.floor((direction or 0) / 4) % 4 do
    x, y = -y, x;
  end
  return {x=x, y=y};
end
BlueprintString.rotate = rotate;

local function size(prototype, direction)
  local w, h = prototype.tile_width, prototype.tile_height;
  if(direction == defines.direction.east or direction == defines.direction.west) then
    w, h = h, w;
  end
  return w, h;
end

-- Tiles x0..x1, y0..y1 an entity at `position` covers.
function BlueprintString.footprint(prototype, position, direction)
  local w, h = size(prototype, direction);
  local x0 = math.floor(position.x - w / 2 + 0.5);
  local y0 = math.floor(position.y - h / 2 + 0.5);
  return {x0=x0, y0=y0, x1=x0 + w - 1, y1=y0 + h - 1};
end

local function mining_area(prototype, position)
  local r = prototype.mining_drill_radius;
  return {x0=math.floor(position.x - r), y0=math.floor(position.y - r),
          x1=math.ceil(position.x + r) - 1, y1=math.ceil(position.y + r) - 1};
end
BlueprintString.mining_area = mining_area;

-- The item mining `resource` gives.
local function mined_item(resource)
  local prototype = prototypes.entity[resource];
  for i, product in pairs(prototype and prototype.mineable_properties.products or {}) do
    if(product.type == "item") then
      return product.name;
    end
  end
  return nil;
end

-- The fluid mining `resource` gives (crude oil): its drill, a pumpjack, drops it nowhere.
local function mined_fluid(resource)
  local prototype = prototypes.entity[resource];
  for i, product in pairs(prototype and prototype.mineable_properties.products or {}) do
    if(product.type == "fluid") then
      return product.name;
    end
  end
  return nil;
end

-- What a furnace makes of `item`, or nil.
local function smelted(furnace, item)
  for name, recipe in pairs(prototypes.recipe) do
    local ingredient = recipe.ingredients[1];
    if(#recipe.ingredients == 1 and ingredient.type == "item" and ingredient.name == item) then
      for category in pairs(furnace.crafting_categories or {}) do
        if(recipe.has_category(category)) then
          for j, product in pairs(recipe.products) do
            if(product.type == "item") then
              return product.name;
            end
          end
        end
      end
    end
  end
  return nil;
end

local function is_fuel(item)
  local prototype = prototypes.item[item];
  return prototype ~= nil and prototype.fuel_value > 0;
end

-- The bounding box `area` (left_top / right_bottom, or an array of two
-- points) as numbers.
local function box(area)
  local a, b = area.left_top or area[1], area.right_bottom or area[2];
  return {x=a.x or a[1], y=a.y or a[2]}, {x=b.x or b[1], y=b.y or b[2]};
end

-- Tiles a building needs water on, as {x=, y=}: the areas of its tile
-- buildability rules that require water (an offshore pump: in front of it).
-- Without such a rule, the tile it faces.
local function water_tiles(prototype, position, direction)
  local result = {};
  for i, rule in pairs(prototype.tile_buildability_rules or {}) do
    local required = rule.required_tiles and rule.required_tiles.layers or {};
    if(required["water_tile"]) then
      local lt, rb = box(rule.area);
      local a, b = rotate(lt, direction), rotate(rb, direction);
      local x0, x1 = math.min(a.x, b.x), math.max(a.x, b.x);
      local y0, y1 = math.min(a.y, b.y), math.max(a.y, b.y);
      for x = math.floor(position.x + x0 + 0.01), math.ceil(position.x + x1 - 0.01) - 1 do
        for y = math.floor(position.y + y0 + 0.01), math.ceil(position.y + y1 - 0.01) - 1 do
          result[#result + 1] = {x=x, y=y};
        end
      end
    end
  end
  if(#result == 0) then
    local ahead = rotate({0, -1}, direction);
    result[1] = {x=math.floor(position.x + ahead.x), y=math.floor(position.y + ahead.y)};
  end
  return result;
end
BlueprintString.water_tiles = water_tiles;

-- Whether the building runs on the electric network: a consumer, or a
-- generator feeding it.
local function on_network(prototype)
  return prototype.electric_energy_source_prototype ~= nil or prototype.type == "generator";
end

-- The item products and ingredients of the recipe called `name`:
-- {name = amount} each, or nil when there is no such recipe.
local function recipe_items(name)
  local recipe = name and prototypes.recipe[name];
  if(not recipe) then
    return nil;
  end
  local products, ingredients = {}, {};
  for i, product in pairs(recipe.products) do
    if(product.type == "item") then
      products[product.name] = (products[product.name] or 0) + (product.amount or 1);
    end
  end
  for i, ingredient in pairs(recipe.ingredients) do
    if(ingredient.type == "item") then
      ingredients[ingredient.name] = (ingredients[ingredient.name] or 0) + ingredient.amount;
    end
  end
  return products, ingredients;
end

-- Whether a lab of `prototype` takes `item`.
local function lab_takes(prototype, item)
  for i, name in pairs(prototype.lab_inputs or {}) do
    if(name == item) then return true; end
  end
  return false;
end

local function names(set)
  local list = {};
  for name in pairs(set) do list[#list + 1] = name; end
  table.sort(list);
  return table.concat(list, ", ");
end

--[[
  Blueprint data from `spec`:
   - name: string; the blueprint's name
   - blueprint: string; a blueprint string
   - resource: string; what the drills mine (iron-ore, coal, stone, ...), or
     "water" for a power blueprint: an offshore pump (geometry tiles it needs
     water on are marked `tile = "water"`, its own `shore = true`), boilers
     the bot fuels, generators and consumers on poles. It makes no items
     (`power = true`, no outputs). None for a blueprint without drills.
   - product: string; (optional) checked to be among the outputs
   - partial: {min_drills=n}; (optional) the drills are built only where they
     fit, the rest of the blueprint whole (BuildBlueprintTask)
   - sends: string; (optional) the item that leaves by the open end of its
     belt, to be taken on by a line laid from there (data.port_out: the index
     of that belt, an end that carries it)
   - takes: string; (optional) the item a line laid to the head of its belt
     brings (data.port_in: a head nothing of the blueprint puts anything on).
   - passes: items; (optional) of `takes`, those a belt carries through with nothing here taking them off (the red
     packs through a green science segment, on to the labs below): its head is the first of the heads left whose
     belts no inserter takes from, in the order of the string's entities
   - carries: items; (optional) what a head brings with no line to lay (a
     tail's belt goes on from the row it carries on): not a port
   - stocks: {[n]=item}; (optional) what the chest that is the n-th building is stocked with, for a machine that takes
     two items from chests
   - joins: {[n]=fluid}; (optional) the n-th building, a pipe or a tank, is joined to the tank of ours that holds the
     fluid, besides what `fluid_in` brings (rule connect_pipes), kept as data.joins
   - keeps: items; (optional) the ends of these feed only copies of the same
     blueprint (the gears at the end of a science column), kept as
     data.keeps: no other block takes from them
   - takes_from: {item = name}; (optional) the one blueprint whose end that item comes from, kept as
     data.takes_from (the red circuits of production science: what blue science leaves)
   - fed_by: string; (optional) the name of the one blueprint whose end its
     head is joined to (a furnace line by its drills), kept as data.fed_by;
     its coal comes from any end
     A blueprint may do both, with one item (a belt past an assembling
     machine and on) or two (a furnace block: ore in, plates out).
     Either may be a list of items, a belt each (a red science unit takes
     iron plates and copper plates): `ports` lists them all, {index=, item=,
     kind="in"|"out"}; a head goes to the item an inserter from its belt puts
     into a building that uses it. port_in and port_out are the first.
   - tail: string; (optional) the name of the blueprint that carries on a standing row of this one without its
     pump, built instead where a row has room (a power row), kept as data.tail
   - carried: boolean; (optional) later rows carry this power row on, so the plan places it for the whole
     line (Plan:place_line), kept as data.carried
   - lab: boolean; (optional) labs the plan places and keeps ground for (Plan:place_lab), kept as data.lab
   - anchor: n; (optional) the last n buildings are those of the row it carries on (a tail: no pump of its own);
     BlueprintLibrary takes them out of `buildings` into `anchors`
   - lanes: {item = "left"|"right"}; (optional) the item rides that lane of its belt alone (a port's `lane`,
     half the belt's rate); without it the belt carries the item on both. A port's `carrier` is "belt"; a pipe
     port (fluids) is to be added the same way: the planner and ConnectBelts act on belt ports only.
   - shared: string; (optional) an ore: the blueprint's furnaces are those of
     another blueprint, whose drills drop that ore into them (red science at
     the furnaces of a burner iron column); they count as getting it and fuel
   - turns, mirror: (optional) the layout is made turned and mirrored (see
     util/orientation.lua): every entity's place and direction go through
     Orientation before anything is worked out, so what the blueprint takes and
     sends, where its belts lead and what its inserters reach are those of the
     layout as it stands. The data has them as `turns` and `mirror`.
  A blueprint with buildings that run on electricity and no generator of its
  own takes power from ours (`powered = true`): its poles must reach them.
  The science packs its labs get are `packs` (a list of names).
  Returns the data for Blueprint:new and the checks {errors=, warnings=,
  flows=} (lists of strings), or nil and why not.
]]
function BlueprintString.parse(spec)
  local blueprint, problem = BlueprintString.decode(spec.blueprint);
  if(not blueprint) then
    return nil, problem;
  end
  local entities = {};
  for i, entity in pairs(blueprint.entities or {}) do
    entities[#entities + 1] = entity;
  end
  table.sort(entities, function(a, b) return a.entity_number < b.entity_number; end);
  if(#entities == 0) then
    return nil, "the blueprint has no entities";
  end
  local orientation = Orientation.normal{turns=spec.turns, mirror=spec.mirror};
  if(not Orientation.is_identity(orientation)) then
    for i, entity in ipairs(entities) do
      entity.position = Orientation.point(entity.position, orientation);
      entity.direction = Orientation.direction(entity.direction, orientation);
    end
  end
  local power = spec.resource == "water";
  local ore = spec.resource and not power and mined_item(spec.resource);
  local fluid = spec.resource and not power and not ore and mined_fluid(spec.resource);
  if(spec.resource and not power and not ore and not fluid) then
    return nil, "nothing to mine in " .. tostring(spec.resource);
  end

  -- where everything is, before moving the top left tile to 0, 0
  local parts = {};
  local x0, y0 = math.huge, math.huge;
  for i, entity in ipairs(entities) do
    local prototype = prototypes.entity[entity.name];
    if(not prototype) then
      return nil, "unknown entity " .. entity.name;
    end
    local part = {prototype=prototype, kind=prototype.type, position=entity.position,
                  direction=entity.direction or defines.direction.north, belt_end=entity.type,
                  recipe=prototype.type == "assembling-machine" and entity.recipe or nil,
                  bar=prototype.type == "container" and entity.bar or nil};
    if(part.kind == "rocket-silo") then
      -- a machine whose recipe is fixed (set by nobody); what it makes, the rocket's parts, stays in it
      part.kind, part.silo = "assembling-machine", true;
    end
    part.tiles = BlueprintString.footprint(prototype, part.position, part.direction);
    if(part.kind == "mining-drill") then
      part.mines = mining_area(prototype, part.position);
    elseif(part.kind == "offshore-pump") then
      part.water = water_tiles(prototype, part.position, part.direction);
    end
    for j, area in ipairs({part.tiles, part.mines}) do
      x0, y0 = math.min(x0, area.x0), math.min(y0, area.y0);
    end
    for j, t in ipairs(part.water or {}) do
      x0, y0 = math.min(x0, t.x), math.min(y0, t.y);
    end
    parts[i] = part;
  end

  local tile_owner = {}; -- "x,y" -> index of the building on that tile
  local geometry = {};   -- "x,y" -> geometry entry
  local function key(x, y) return x .. "," .. y; end
  local function tile(x, y, resource)
    local k = key(x - x0, y - y0);
    local entry = geometry[k] or {position={x=x - x0, y=y - y0}};
    entry.resource = entry.resource or resource;
    geometry[k] = entry;
  end
  local buildings = {};
  for i, part in ipairs(parts) do
    local t = part.tiles;
    for x = t.x0, t.x1 do
      for y = t.y0, t.y1 do
        tile(x, y, nil);
        tile_owner[key(x, y)] = i;
      end
    end
    if(part.mines) then
      for x = part.mines.x0, part.mines.x1 do
        for y = part.mines.y0, part.mines.y1 do
          tile(x, y, spec.resource);
        end
      end
    end
    if(part.water) then
      -- the pump stands on the shore (its tiles may be water or land), with
      -- water in front of it
      for x = t.x0, t.x1 do
        for y = t.y0, t.y1 do
          geometry[key(x - x0, y - y0)].shore = true;
        end
      end
      for j, w in ipairs(part.water) do
        tile(w.x, w.y, nil);
        geometry[key(w.x - x0, w.y - y0)].tile = "water";
      end
    end
    local building = {type=part.prototype.name, position={x=part.position.x - x0, y=part.position.y - y0}};
    if(part.direction ~= defines.direction.north) then
      building.direction = part.direction;
    end
    if(part.belt_end) then
      building.belt_end = part.belt_end; -- underground belt: "input" or "output"
    end
    if(part.recipe) then
      building.recipe = part.recipe; -- an assembling machine's, set when it is placed
    end
    if(part.silo) then
      part.recipe = part.prototype.fixed_recipe.name;
    end
    if(part.bar) then
      building.bar = part.bar; -- a chest's open slots (the rest behind its bar), set when it is placed
    end
    buildings[i] = building;
  end
  local function at(position)
    return tile_owner[key(math.floor(position.x), math.floor(position.y))];
  end
  local function offset(part, vector)
    local v = rotate(vector, part.direction);
    return {x=part.position.x + v.x, y=part.position.y + v.y};
  end
  local function label(i)
    return parts[i].prototype.name .. " " .. i;
  end

  local errors, warnings, flows = {}, {}, {};

  -- belts: where each one hands its items on
  for i, part in ipairs(parts) do
    if(BELTS[part.kind]) then
      local ahead = rotate({0, -1}, part.direction);
      part.next = {};
      local function onto(position)
        local j = at(position);
        if(j and j ~= i and BELTS[parts[j].kind]) then
          part.next[#part.next + 1] = j;
        end
      end
      if(part.kind == "underground-belt" and part.belt_end == "input") then
        for d = 1, (part.prototype.max_underground_distance or 5) + 1 do
          local j = at({x=part.position.x + ahead.x * d, y=part.position.y + ahead.y * d});
          if(j and parts[j].kind == "underground-belt" and parts[j].belt_end == "output" and parts[j].direction == part.direction) then
            part.next[#part.next + 1] = j;
            break;
          end
        end
      elseif(part.kind == "splitter") then
        local side = rotate({1, 0}, part.direction);
        for s = -0.5, 0.5, 1 do
          onto({x=part.position.x + side.x * s + ahead.x, y=part.position.y + side.y * s + ahead.y});
        end
      else
        onto({x=part.position.x + ahead.x, y=part.position.y + ahead.y});
      end
    end
  end

  -- the heads (no belt hands on to them) and the ends (hand on to no belt) of
  -- the belts: the ports are found among them once the items are followed
  local heads, ends = {}, {};
  local handed = {};
  for i, part in ipairs(parts) do
    for k, j in ipairs(part.next or {}) do handed[j] = true; end
  end
  for i, part in ipairs(parts) do
    if(part.next) then
      if(#part.next == 0) then ends[#ends + 1] = i; end
      if(not handed[i]) then heads[#heads + 1] = i; end
    end
  end

  -- follow the items until nothing changes
  local carries = {};  -- belt index -> {item = true}
  local receives = {}; -- building index -> {item = true}
  local taken_from = {}; -- building index -> true when an inserter takes from it
  local function add(set_of, i, item)
    set_of[i] = set_of[i] or {};
    if(set_of[i][item]) then return false; end
    set_of[i][item] = true;
    return true;
  end
  -- what an inserter can take out of building i
  local function available(i)
    local part, result = parts[i], {};
    if(BELTS[part.kind]) then
      for item in pairs(carries[i] or {}) do result[item] = true; end
    elseif(part.kind == "furnace") then
      for item in pairs(receives[i] or {}) do
        local product = smelted(part.prototype, item);
        if(product) then result[product] = true; end
      end
    elseif(part.kind == "container") then
      for item in pairs(receives[i] or {}) do result[item] = true; end
    elseif(part.kind == "assembling-machine") then
      for item in pairs(recipe_items(part.recipe) or {}) do result[item] = true; end
    elseif(part.kind == "lab") then
      for item in pairs(receives[i] or {}) do result[item] = true; end
    end
    return result;
  end
  local function deliver(i, item)
    if(BELTS[parts[i].kind]) then
      return add(carries, i, item);
    end
    return add(receives, i, item);
  end

  for i, part in ipairs(parts) do
    if(part.kind == "mining-drill" and power) then
      errors[#errors + 1] = label(i) .. ": a power blueprint mines nothing";
    elseif(part.kind == "mining-drill" and not ore and not fluid) then
      errors[#errors + 1] = label(i) .. ": a drill, but the blueprint names no resource to mine";
    elseif(part.kind == "assembling-machine" and not recipe_items(part.recipe)) then
      errors[#errors + 1] = label(i) .. " has no recipe to make";
    elseif(part.kind == "mining-drill" and not fluid) then
      local j = at(offset(part, part.prototype.vector_to_place_result));
      part.drops_into = j;
      if(not j or j == i) then
        errors[#errors + 1] = label(i) .. " drops its " .. ore .. " on the ground";
      else
        flows[#flows + 1] = label(i) .. " -> " .. label(j);
      end
    elseif(part.kind == "inserter") then
      part.from = at(offset(part, part.prototype.inserter_pickup_position));
      part.to = at(offset(part, part.prototype.inserter_drop_position));
      if(not part.from or part.from == i) then
        errors[#errors + 1] = label(i) .. " has nothing to take from";
      elseif(not part.to or part.to == i) then
        errors[#errors + 1] = label(i) .. " has nowhere to put things";
      else
        taken_from[part.from] = true;
        flows[#flows + 1] = label(i) .. ": " .. label(part.from) .. " -> " .. label(part.to);
      end
    end
  end
  -- a chest nothing fills that an inserter takes from: the bot keeps it
  -- filled with what the assembling machines it feeds take and no building
  -- here makes (one item a chest), else with fuel
  local filled, stocked, fuel_chests = {}, {}, {}; -- stocked: chest index -> item
  local made_here = {};
  for i, part in ipairs(parts) do
    if(part.kind == "mining-drill" and part.drops_into) then filled[part.drops_into] = true; end
    if(part.kind == "inserter" and part.to) then filled[part.to] = true; end
    if(part.kind == "assembling-machine") then
      for item in pairs(recipe_items(part.recipe) or {}) do made_here[item] = true; end
    end
  end
  for i, part in ipairs(parts) do
    if(part.kind == "container" and taken_from[i] and not filled[i]) then
      local wanted = {};
      for j, other in ipairs(parts) do
        local target = other.kind == "inserter" and other.from == i and other.to and parts[other.to];
        if(target and target.kind == "assembling-machine") then
          for item in pairs(select(2, recipe_items(target.recipe)) or {}) do
            if(not made_here[item]) then wanted[item] = true; end
          end
        end
      end
      -- (what a belt brings the machine, `takes`, is not the chest's: engines and circuits come by belt, sulfur by the chest)
      if(next(wanted) and next(wanted, next(wanted))) then
        local by_belt = {};
        for n, item in ipairs(type(spec.takes) == "table" and spec.takes or {spec.takes}) do by_belt[item] = true; end
        local rest = {};
        for item in pairs(wanted) do
          if(not by_belt[item]) then rest[item] = true; end
        end
        if(next(rest)) then wanted = rest; end
      end
      -- (two chests at one machine, sulfur and iron at an acid plant: which holds what, the blueprint says; and of a chest
      -- whose inserter puts it on a belt, the steel of the low density line, only the blueprint can say it)
      local said = (spec.stocks or {})[i];
      if(said and (wanted[said] or not next(wanted))) then wanted = {[said]=true}; end
      local items = {};
      for item in pairs(wanted) do items[#items + 1] = item; end
      table.sort(items);
      if(#items > 1) then
        errors[#errors + 1] = label(i) .. " would have to hold " .. names(wanted) .. ": one item a chest";
      end
      stocked[i] = items[1] or FUEL;
      if(stocked[i] == FUEL) then fuel_chests[i] = true; end
      add(receives, i, stocked[i]);
    end
  end
  -- (a blueprint standing against another's furnaces, `shared`: the ore that
  -- one's drills drop into them, and their fuel)
  local shared = spec.shared and mined_item(spec.shared);
  for i, part in ipairs(parts) do
    if(shared and part.kind == "furnace") then
      add(receives, i, shared);
      add(receives, i, FUEL);
    end
  end
  local function follow()
    local changed, rounds = true, 0;
    while(changed and rounds < 100) do
      changed, rounds = false, rounds + 1;
      for i, part in ipairs(parts) do
        if(part.kind == "mining-drill" and part.drops_into and part.drops_into ~= i) then
          changed = deliver(part.drops_into, ore) or changed;
        elseif(part.kind == "inserter" and part.from and part.to and part.from ~= part.to) then
          for item in pairs(available(part.from)) do
            changed = deliver(part.to, item) or changed;
            if(is_fuel(item)) then
              changed = add(receives, i, item) or changed; -- a burner inserter fuels itself from what it carries
            end
          end
        elseif(part.next) then
          for item in pairs(carries[i] or {}) do
            for k, j in ipairs(part.next) do
              changed = add(carries, j, item) or changed;
            end
          end
        end
      end
    end
  end
  follow();
  -- a list of items, from a string or a list (`takes`, `sends`)
  local function items_of(value)
    if(type(value) == "table") then return value; end
    return value and {value} or {};
  end
  -- whether building j uses `item`
  local function consumes(j, item)
    local part = parts[j];
    if(item == FUEL and part.prototype.burner_prototype) then
      return true;
    elseif(part.kind == "assembling-machine") then
      return (select(2, recipe_items(part.recipe)) or {})[item] ~= nil;
    elseif(part.kind == "furnace") then
      return smelted(part.prototype, item) ~= nil;
    elseif(part.kind == "lab") then
      return lab_takes(part.prototype, item);
    end
    return part.kind == "container";
  end
  -- whether an inserter takes from the belts on from head h into a building using `item`
  local function line_wants(h, item)
    local seen, todo = {[h] = true}, {h};
    local function go(j)
      if(not seen[j]) then seen[j] = true; todo[#todo + 1] = j; end
    end
    while(#todo > 0) do
      local i = table.remove(todo);
      for k, j in ipairs(parts[i].next or {}) do go(j); end
      -- (and on to a belt an inserter moves it to)
      for k, other in ipairs(parts) do
        if(other.kind == "inserter" and other.from == i and other.to and parts[other.to].next) then go(other.to); end
      end
    end
    -- (a line the blueprint's own furnaces drop their plates on is theirs, not a head: the steel furnaces at the end
    -- of a plate belt burn coal, but the coal does not come in at the top of that belt. Only the belts the head's own
    -- belt runs on to count, not those an inserter moves things onto: the coal head of the steel smelter taps the plate
    -- belt with an inserter, and is a head all the same)
    local own, queue = {[h] = true}, {h};
    while(#queue > 0) do
      local i = table.remove(queue);
      for k, j in ipairs(parts[i].next or {}) do
        if(not own[j]) then own[j] = true; queue[#queue + 1] = j; end
      end
    end
    for j, other in ipairs(parts) do
      if(other.kind == "inserter" and other.to and own[other.to] and other.from and parts[other.from].kind == "furnace") then
        return false;
      end
    end
    for j, other in ipairs(parts) do
      if(other.kind == "inserter" and other.from and seen[other.from] and other.to and consumes(other.to, item)) then
        return true;
      end
    end
    return false;
  end
  -- the ports a line brings `takes` to: for each item a head that nothing here
  -- puts anything on (a furnace block's ore belt, not the belt its furnaces put
  -- their plates on) whose belt an inserter takes from into a building using it
  local ports = {};
  local taken_at = {};
  -- belts an inserter fills off another belt of ours: no line of their own comes to their head
  local tapped = {};
  for i, other in ipairs(parts) do
    if(other.kind == "inserter" and other.from and parts[other.from].next and other.to and parts[other.to].next) then
      tapped[other.to] = true;
    end
  end
  -- a head for `item` and its lane (a head takes two items when each has a lane of its own), taken for it
  -- whether nothing here takes anything off the belts on from head h (a line passing through: `passes`)
  local function line_untouched(h)
    local seen, todo = {[h] = true}, {h};
    while(#todo > 0) do
      local i = table.remove(todo);
      for k, j in ipairs(parts[i].next or {}) do
        if(not seen[j]) then seen[j] = true; todo[#todo + 1] = j; end
      end
    end
    for j, other in ipairs(parts) do
      if(other.kind == "inserter" and other.from and seen[other.from]) then return false; end
    end
    return true;
  end
  local passing = {};
  for n, item in ipairs(items_of(spec.passes)) do passing[item] = true; end
  local function head_for(item)
    local head;
    local lane = (spec.lanes or {})[item];
    for k, i in ipairs(heads) do
      local used = taken_at[i];
      if(not head and not carries[i] and not tapped[i] and (not used or (lane and not used.laneless and not used[lane])) and
          ((passing[item] and line_untouched(i)) or (not passing[item] and line_wants(i, item)))) then
        head = i;
      end
    end
    if(head) then
      taken_at[head] = taken_at[head] or {};
      if(lane) then taken_at[head][lane] = true; else taken_at[head].laneless = true; end
    else
      errors[#errors + 1] = "no head of a belt to take " .. item .. " at";
    end
    return head, lane;
  end
  -- (what passes through last: the heads of what is taken off a belt here go first)
  for pass = 1, 2 do
    for n, item in ipairs(items_of(spec.takes)) do
      if((pass == 2) == (passing[item] == true)) then
        local head, lane = head_for(item);
        if(head) then
          ports[#ports + 1] = {index=head, item=item, kind="in", carrier="belt", lane=lane};
        end
      end
    end
  end
  -- what a head brings with no line to lay (`carries`: a tail's belt goes on from the row it carries on)
  local carried = {};
  for n, item in ipairs(items_of(spec.carries)) do
    local head = head_for(item);
    if(head) then carried[#carried + 1] = {index=head, item=item}; end
  end
  -- what an assembling machine gets only by those lines: the bot carries it
  -- while no line brings it (an input with `line = true`)
  local own = {};
  for i, part in ipairs(parts) do
    if(part.kind == "assembling-machine") then
      own[i] = {};
      for item in pairs(receives[i] or {}) do own[i][item] = true; end
    end
  end
  local own_fuel = {}; -- building index -> true when the blueprint's own parts bring it fuel
  for i, part in ipairs(parts) do own_fuel[i] = (receives[i] or {})[FUEL]; end
  if(#ports > 0 or #carried > 0) then
    for k, list in ipairs({ports, carried}) do
      for j, port in ipairs(list) do
        carries[port.index] = carries[port.index] or {};
        carries[port.index][port.item] = true;
      end
    end
    follow();
  end
  -- the ports it sends from: an end carrying the item (a furnace block's plate
  -- belt, not its ore belt's end)
  -- (one end may send two items when each rides a lane of its own: `lanes`, the two lanes of one belt)
  local sent_from = {};
  for n, item in ipairs(items_of(spec.sends)) do
    local tail;
    local lane = (spec.lanes or {})[item];
    for k, i in ipairs(ends) do
      local used = sent_from[i];
      if(not tail and (carries[i] or {})[item] and
          (not used or (lane and not used.laneless and not used[lane]))) then
        tail = i;
      end
    end
    if(tail) then
      sent_from[tail] = sent_from[tail] or {};
      if(lane) then sent_from[tail][lane] = true; else sent_from[tail].laneless = true; end
      ports[#ports + 1] = {index=tail, item=item, kind="out", carrier="belt", lane=lane};
    else
      errors[#errors + 1] = "no open end of a belt to send " .. item .. " from";
    end
  end
  -- (the first of each kind, for a blueprint with one)
  local port_in, port_out;
  for k, port in ipairs(ports) do
    if(port.kind == "in") then port_in = port_in or port.index; else port_out = port_out or port.index; end
  end

  -- outputs: where the bot takes the product; packs: what the labs get; stock:
  -- the furnaces an inserter empties, taken from only while their plates pile
  -- up (Blueprint.STOCK_LEAST), never waited on
  local outputs, fed, packs, stock = {}, {}, {}, {};
  for i, part in ipairs(parts) do
    local items = receives[i] or {};
    if(part.kind == "furnace") then
      local made = {};
      for item in pairs(items) do
        local product = smelted(part.prototype, item);
        if(product) then made[product] = true; end
      end
      if(not next(made)) then
        warnings[#warnings + 1] = label(i) .. " gets nothing to smelt";
      else
        local list = taken_from[i] and stock or outputs;
        for product in pairs(made) do
          list[#list + 1] = {building=i, type=product, slot="output"};
        end
      end
    elseif(part.kind == "container" and not stocked[i]) then
      for item in pairs(items) do
        outputs[#outputs + 1] = {building=i, type=item, slot="output"};
      end
    elseif(part.kind == "assembling-machine" and not taken_from[i] and not part.silo) then
      for product in pairs(recipe_items(part.recipe) or {}) do
        outputs[#outputs + 1] = {building=i, type=product, slot="output"};
      end
    elseif(part.kind == "lab") then
      for item in pairs(items) do
        if(lab_takes(part.prototype, item)) then packs[item] = true; end
      end
    elseif(part.kind == "mining-drill" and part.prototype.burner_prototype and items[FUEL]) then
      outputs[#outputs + 1] = {building=i, type=FUEL, slot="fuel", keep=KEEP_FUEL};
    end
    if(part.prototype.burner_prototype and items[FUEL]) then
      fed[i] = true;
    end
  end
  table.sort(outputs, function(a, b)
    if(a.building ~= b.building) then return a.building < b.building; end
    return a.type < b.type;
  end);

  -- belts: carrying nothing, or ending with no one taking from them
  for i, part in ipairs(parts) do
    if(part.next) then
      if(not carries[i]) then
        warnings[#warnings + 1] = label(i) .. " carries nothing";
      elseif(#part.next == 0 and not sent_from[i]) then
        local someone = false;
        -- an inserter anywhere along the way takes from this line?
        for j, other in ipairs(parts) do
          if(other.kind == "inserter" and other.from and parts[other.from].next and carries[other.from]) then
            for item in pairs(carries[i]) do
              someone = someone or carries[other.from][item];
            end
          end
        end
        if(not someone) then
          warnings[#warnings + 1] = label(i) .. " ends with " .. names(carries[i]) .. " that no inserter takes";
        end
      end
    end
  end

  -- the belt an inserter takes building i's fuel off, or nil
  local function fuel_belt(i)
    for j, other in ipairs(parts) do
      if(other.kind == "inserter" and other.to == i and other.from and (carries[other.from] or {})[FUEL]) then
        return other.from;
      end
    end
    return nil;
  end
  local inputs = {};
  local burns = {}; -- the burners fed fuel by the blueprint, for a fuel chest
  for i, part in ipairs(parts) do
    if(fed[i]) then burns[#burns + 1] = i; end
  end
  local started = next(fuel_chests) ~= nil; -- a fuel chest starts them
  for i, part in ipairs(parts) do
    if(fuel_chests[i]) then
      inputs[#inputs + 1] = {building=i, type=FUEL, slot="chest", ongoing=true, burns=burns};
      if(#burns == 0) then
        warnings[#warnings + 1] = label(i) .. ": its " .. FUEL .. " reaches no burner";
      end
    elseif(stocked[i]) then
      inputs[#inputs + 1] = {building=i, type=stocked[i], slot="chest", ongoing=true};
    end
    if(part.prototype.burner_prototype) then
      if(fed[i] and not own_fuel[i]) then
        -- fuel a line brings: the bot fuels the building while its inserter has none to take off the belt; a
        -- burner inserter takes its own off the belt, from empty too
        if(part.kind ~= "inserter") then
          inputs[#inputs + 1] = {building=i, type=FUEL, slot="fuel", ongoing=true, line=true, via=fuel_belt(i)};
        end
      elseif(not fed[i]) then
        inputs[#inputs + 1] = {building=i, type=FUEL, slot="fuel", ongoing=true};
      elseif(part.kind == "inserter" and next(fuel_chests)) then
        -- a burner inserter fuels itself from the fuel it carries, once it
        -- moves: the chest can't start it
        inputs[#inputs + 1] = {building=i, type=FUEL, slot="fuel", ongoing=false};
      elseif(not started) then
        -- the blueprint fuels the others from it once it runs
        started = true;
        inputs[#inputs + 1] = {building=i, type=FUEL, slot="fuel", ongoing=false};
      end
    end
    if(part.kind == "assembling-machine") then
      -- what no inserter brings, the bot carries (in name order, so runs repeat)
      local wanted = {};
      local by_line = {};
      for item in pairs(select(2, recipe_items(part.recipe)) or {}) do
        if(not (receives[i] or {})[item]) then
          wanted[#wanted + 1] = item;
        elseif(not own[i][item]) then
          wanted[#wanted + 1] = item;
          by_line[item] = true;
        end
      end
      table.sort(wanted);
      for j, item in ipairs(wanted) do
        inputs[#inputs + 1] = {building=i, type=item, slot="input", line=by_line[item]};
      end
    end
  end

  local tiles = {};
  for k, entry in pairs(geometry) do
    tiles[#tiles + 1] = entry;
  end
  table.sort(tiles, function(a, b)
    if(a.position.x ~= b.position.x) then return a.position.x < b.position.x; end
    return a.position.y < b.position.y;
  end);

  local kinds, consumers = {}, false;
  for i, part in ipairs(parts) do
    kinds[part.kind] = true;
    consumers = consumers or (on_network(part.prototype) and part.kind ~= "generator");
  end
  -- runs on our power: buildings on the network and nothing making power
  local powered = not power and consumers and not kinds["generator"];
  if(powered and not kinds["electric-pole"]) then
    errors[#errors + 1] = "no pole to bring power from our network";
  end
  -- (a shore blueprint that makes power, or one that only takes the water)
  local generates;
  if(power) then generates = kinds["generator"] == true; end
  local pack_list = {};
  for item in pairs(packs) do pack_list[#pack_list + 1] = item; end
  table.sort(pack_list);

  if(power or powered) then
    -- water in, power out: a pump, something that makes power; and in
    -- either kind, poles reaching every generator and consumer
    if(power and not kinds["offshore-pump"] and not spec.anchor) then
      errors[#errors + 1] = "a power blueprint needs an offshore pump";
    end
    -- (a shore blueprint without a generator, a chemical plant on a pump, runs on our power as it takes our water; one with
    -- neither only sends the water on, `fluid_out`)
    if(power and not kinds["generator"] and not kinds["assembling-machine"] and not spec.fluid_out) then
      errors[#errors + 1] = "a power blueprint needs a generator (a steam engine)";
    end
    for i, part in ipairs(parts) do
      if(on_network(part.prototype)) then
        local covered = false;
        for j, pole in ipairs(parts) do
          if(pole.kind == "electric-pole") then
            local d = pole.prototype.get_supply_area_distance();
            covered = covered or (part.tiles.x0 < pole.position.x + d and part.tiles.x1 + 1 > pole.position.x - d and
                                  part.tiles.y0 < pole.position.y + d and part.tiles.y1 + 1 > pole.position.y - d);
          end
        end
        if(not covered) then
          warnings[#warnings + 1] = label(i) .. " is out of reach of the poles";
        end
      end
    end
  end
  -- a lab with no machine making its packs is fed them by hand (the bot carries them)
  for i, part in ipairs(parts) do kinds["rocket-silo"] = kinds["rocket-silo"] or part.silo; end -- (its rocket flies off)
  if(not power and not kinds["rocket-silo"] and not fluid and not spec.port_of and not spec.fluid_out and not spec.sends and #outputs == 0 and #pack_list == 0 and not kinds["lab"]) then
    errors[#errors + 1] = "nothing ends where the bot can take it (a furnace's result, a chest) or in a lab";
  end
  for i, fluid in pairs(spec.joins or {}) do
    local kind = parts[i] and parts[i].kind;
    if(kind ~= "pipe" and kind ~= "pipe-to-ground" and kind ~= "storage-tank") then
      errors[#errors + 1] = "no pipe or tank to join to " .. fluid .. " (" .. (parts[i] and label(i) or "building " .. i) .. ")";
    end
  end
  if(spec.product) then
    local found = false;
    for i, output in ipairs(outputs) do
      found = found or output.type == spec.product;
    end
    if(not found) then
      return nil, "it makes no " .. spec.product, {errors=errors, warnings=warnings, flows=flows};
    end
  end
  return {name=spec.name, far=spec.far, port_of=spec.port_of, fluid_in=spec.fluid_in,
    fluid_in_at=spec.fluid_in_at, joins=spec.joins,
    fluid_out=spec.fluid_out, resource=spec.resource, geometry=tiles, buildings=buildings, inputs=inputs, outputs=outputs, stock=#stock > 0 and stock or nil,
          partial=spec.partial, tail=spec.tail, carried=spec.carried, lab=spec.lab,
          sends=spec.sends, takes=spec.takes, fed_by=spec.fed_by, takes_from=spec.takes_from, keeps=spec.keeps, port_in=port_in, port_out=port_out, ports=#ports > 0 and ports or nil,
          power=power or nil, generates=generates, powered=powered or nil, packs=#pack_list > 0 and pack_list or nil,
          turns=orientation.turns, mirror=orientation.mirror,
          label=blueprint.label}, nil, {errors=errors, warnings=warnings, flows=flows};
end

return BlueprintString;
