require 'blueprint'
require 'util/blueprint_string'
require 'util/orientation'

--[[
  BlueprintLibrary: every blueprint the bot knows how to build, made from the
  blueprints listed in blueprints/library.lua (util/blueprint_string.lua) while
  control.lua loads; a build order (blueprints/orders.lua) names them. A listed
  blueprint whose string can't be read is left out, with a line in the game's
  log.
]]
BlueprintLibrary = {};

local LIBRARY = require 'blueprints/library';

local listed = {};  -- every blueprint in the list, in order
local by_name = {};
local variants = {}; -- name -> every layout of an entry with several (blueprint = {a, b})
local checks = {};  -- name -> {errors=, warnings=, flows=} from BlueprintString.parse

-- An entry with `shared` (an ore) stands against the burner buildings of
-- another blueprint mining that ore (RedScienceAtColumn at an IronColumn4's
-- furnaces): those of its own are that one's, so they are neither built,
-- counted nor supplied by it. They stand last in its string and leave
-- `buildings` for `shared_buildings` ({type=, position=}); their tiles stay in
-- the geometry, where BuildBlueprintTask:findAtColumn wants them to be ours.
local function share(data, ore)
  data.shared = ore;
  data.shared_buildings = {};
  local first;
  for i, building in ipairs(data.buildings) do
    if(prototypes.entity[building.type].burner_prototype) then
      first = first or i;
      data.shared_buildings[#data.shared_buildings + 1] = {type=building.type, position=building.position};
    elseif(first) then
      return "the shared buildings must come last";
    end
  end
  if(not first) then
    return "nothing to share";
  end
  for i = #data.buildings, first, -1 do
    table.remove(data.buildings, i);
  end
  for i, list in ipairs({"inputs", "outputs"}) do
    local kept = {};
    for j, entry in ipairs(data[list] or {}) do
      if(entry.building < first) then kept[#kept + 1] = entry; end
    end
    data[list] = data[list] and kept;
  end
  return nil;
end

-- An entry with `anchor` = n carries on a standing row (a power tail): its last n buildings are the end of that
-- row, which stands already. They leave `buildings` for `anchors` ({type=, position=, direction=}); their tiles
-- stay in the geometry, where BuildBlueprintTask:findAtTail wants them to be ours.
local function anchor(data, n)
  local first = #data.buildings - n + 1;
  if(first < 2) then
    return "nothing but anchors";
  end
  data.anchors = {};
  for i = first, #data.buildings do
    data.anchors[#data.anchors + 1] = data.buildings[i];
  end
  for i = #data.buildings, first, -1 do
    table.remove(data.buildings, i);
  end
  for i, list in ipairs({"inputs", "outputs"}) do
    local kept = {};
    for j, entry in ipairs(data[list] or {}) do
      if(entry.building < first) then kept[#kept + 1] = entry; end
    end
    data[list] = data[list] and kept;
  end
  return nil;
end

-- One layout of `entry` made in orientation `orientation`: the blueprint, or nil and why not
-- (and the checks).
local function make(entry, layout, orientation)
  local data, problem, check = BlueprintString.parse{
    name=entry.name,
    blueprint=LIBRARY.blueprints[layout] or layout,
    resource=entry.resource,
    far=entry.far,
    port_of=entry.port_of,
    fluid_in=entry.fluid_in,
    fluid_in_at=entry.fluid_in_at,
    fluid_out=entry.fluid_out,
    product=entry.product,
    partial=entry.partial,
    sends=entry.sends,
    takes=entry.takes,
    carries=entry.carries,
    fed_by=entry.fed_by,
    lanes=entry.lanes,
    shared=entry.shared,
    tail=entry.tail,
    carried=entry.carried,
    anchor=entry.anchor,
    turns=orientation.turns,
    mirror=orientation.mirror,
  };
  if(data and entry.shared and #check.errors == 0) then
    local wrong = share(data, entry.shared);
    if(wrong) then check.errors[#check.errors + 1] = wrong; end
  end
  if(data and entry.anchor and #check.errors == 0) then
    local wrong = anchor(data, entry.anchor);
    if(wrong) then check.errors[#check.errors + 1] = wrong; end
  end
  if(data and #check.errors == 0) then
    return Blueprint:new(data), nil, check;
  end
  return nil, problem or table.concat(check.errors, "; "), check;
end

local entries = {}; -- name -> the entry of the library list
local STRAIGHT = Orientation.normal(nil);

-- Puts `entry` (as in blueprints/library.lua) into the library.
local function add(entry)
  entries[entry.name] = entry;
  local layouts = type(entry.blueprint) == "table" and entry.blueprint or {entry.blueprint};
  for k, layout in ipairs(layouts) do
    local blueprint, problem, check = make(entry, layout, STRAIGHT);
    if(blueprint) then
      if(k == 1) then
        listed[#listed + 1] = blueprint;
        by_name[entry.name] = blueprint;
        checks[entry.name] = check;
      end
      variants[entry.name] = variants[entry.name] or {};
      table.insert(variants[entry.name], blueprint);
    else
      log("AIMod: blueprint " .. tostring(entry.name) .. " (" .. tostring(layout) .. ") left out of the library: " .. problem);
    end
  end
end

for i, entry in ipairs(LIBRARY.entries) do
  add(entry);
end

-- The library turned and mirrored: orientation key -> {by_name=, variants=, listed=}, made when asked for.
local turned = {};
local oriented_library;
function oriented_library(orientation)
  local key = Orientation.key(orientation);
  if(Orientation.is_identity(orientation)) then
    return {by_name=by_name, variants=variants, listed=listed};
  end
  if(not turned[key]) then
    local library = {by_name={}, variants={}, listed={}};
    for i, canonical in ipairs(listed) do
      local entry = entries[canonical.name];
      local layouts = type(entry.blueprint) == "table" and entry.blueprint or {entry.blueprint};
      for k, layout in ipairs(layouts) do
        local blueprint, problem = make(entry, layout, orientation);
        if(blueprint) then
          if(k == 1) then
            library.listed[#library.listed + 1] = blueprint;
            library.by_name[entry.name] = blueprint;
          end
          library.variants[entry.name] = library.variants[entry.name] or {};
          table.insert(library.variants[entry.name], blueprint);
        else
          log("AIMod: blueprint " .. tostring(entry.name) .. " (" .. tostring(layout) .. ") can't be made in orientation " .. key .. ": " .. problem);
        end
      end
    end
    -- A mirror turns the way an entity faces but not where a burner drill drops (to the left of its
    -- front, whichever way it faces): a layout with one has no mirrored form, and is made turned only.
    if(orientation.mirror) then
      local straight = oriented_library{turns=orientation.turns, mirror=false};
      for i, canonical in ipairs(listed) do
        local name = canonical.name;
        if(not library.by_name[name]) then
          library.by_name[name] = straight.by_name[name];
          library.variants[name] = straight.variants[name];
          table.insert(library.listed, i, straight.by_name[name]);
        end
      end
    end
    turned[key] = library;
  end
  return turned[key];
end

-- the one code and tests refer to by name
BurnerToFurnaceBlueprint = by_name.BurnerToFurnace;

-- One more blueprint, as in the list (the tests' own: tests/lib/fixtures.lua).
function BlueprintLibrary.add(entry)
  add(entry);
  turned = {};
end

-- The blueprint `name` in orientation `orientation` ({turns=, mirror=}; default: the base's, see
-- util/orientation.lua): every layout turned and mirrored as asked, made once. The canonical one
-- (turns 0, no mirror) is the library's own.
function BlueprintLibrary.get(name, orientation)
  return oriented_library(orientation or Orientation.base()).by_name[name];
end

-- Every layout of the blueprint `name` (one but for an entry with several), in the orientation.
function BlueprintLibrary.variants(name, orientation)
  return oriented_library(orientation or Orientation.base()).variants[name] or {};
end

-- Every blueprint of the library, in its order, in the orientation.
function BlueprintLibrary.listed(orientation)
  return oriented_library(orientation or Orientation.base()).listed;
end

-- The checks of a listed blueprint: {errors=, warnings=, flows=} (of the canonical layout).
function BlueprintLibrary.checks(name)
  return checks[name];
end
