--[[
  BaseReading: what holds the next milestone, read by the mod itself from the
  machines that stand, what they were at and what feeds them. It is
  tools/read-base.js in the game (docs/reading-the-base.md): the same kinds and
  the same rules, from the labs up the chain of what is lacked to the first
  link that is short of nothing itself.

    machines  its makers work all the time, or stand without cause -> more of them
    delivery  a belt or a pipe leads there, the makers stand with full output
    supply    its makers have no ore, fuel or power
    gap       its makers have it and nothing but the bot brings it; `kept`: he
              keeps up so far, and the chain goes on to the makers
    locked    no machine can make it yet, by hand only
    research  its recipe is not researched
    nobody    nothing of ours makes it
    waits     a link on the way: short of the next one's item

  Two parts of unlike cost. `sample` notes what every machine is at and what it
  lacks (every read); `conclude` traces what feeds the machines of the chain
  and names the cause (once a window). Shares are of the reads of the window.
  It decides nothing itself: controllers/rules/read_base.lua writes the result to
  the log and keeps its `feeds` for controllers/rules/upkeep_queue.lua. State is plain data: {from=, reads=, made={item = count}, lay={item = pieces lying},
  machines={[unit_number] = {n=, work=, full=, dark=, why={status = n}, lacks={item = n}}}}.

  Not read here though read-base.js has it: what stands on a belt whose takers
  do not want it (its ЗАСОР, "foreign"), and how long the ore lasts.
]]
BaseReading = {};

-- the marks of read-base.js and flow-graph.js, the same numbers
local LIES = 5; -- minutes of the need that lie ready: more of it and the carrying is the brake
local LACKED = 0.05; -- a pack the labs lack less than this is no lack

local MACHINES = {"mining-drill", "furnace", "assembling-machine", "lab", "boiler", "generator", "offshore-pump", "rocket-silo"};
local CRAFTS = {["furnace"]=true, ["assembling-machine"]=true, ["rocket-silo"]=true};
local BELTS = {["transport-belt"]=true, ["underground-belt"]=true, ["splitter"]=true, ["loader"]=true, ["loader-1x1"]=true};
local CHESTS = {["container"]=true, ["logistic-container"]=true};
local PIPES = {["pipe"]=true, ["pipe-to-ground"]=true, ["storage-tank"]=true, ["pump"]=true};
local function set(names) local r = {}; for i, name in ipairs(names) do r[name] = true; end return r; end
local FULL = set{"full_output", "waiting_for_space_in_destination", "fluid_production_overload", "full_burnt_result_output"};
local DARK = set{"no_power", "low_power", "no_fuel", "no_minable_resources", "no_input_fluid", "disabled", "frozen"};
local STILL = set{"no_ingredients", "item_ingredient_shortage", "fluid_ingredient_shortage", "missing_science_packs"};
-- what an inserter takes from or puts into
local HOLDERS = {};
for i, types in ipairs{BELTS, CHESTS} do for type in pairs(types) do HOLDERS[#HOLDERS + 1] = type; end end
for i, type in ipairs(MACHINES) do HOLDERS[#HOLDERS + 1] = type; end
table.sort(HOLDERS);
-- what only the bot brings
BaseReading.CARRIED = set{"hand", "chest", "none"};

local status_names = {};
for name, value in pairs(defines.entity_status) do status_names[value] = name; end

-- The status of a machine by name (a function of its own, so that a test can say what a machine was at).
function BaseReading.status(entity)
  return status_names[entity.status] or "?";
end

-- The recipe a machine works by: a furnace that stands empty has none, but knows its last.
local function recipe_of(entity)
  local recipe = entity.get_recipe();
  if(recipe) then return prototypes.recipe[recipe.name]; end
  if(entity.type == "furnace") then
    local before = entity.previous_recipe;
    local name = before and before.name;
    return name and prototypes.recipe[type(name) == "string" and name or name.name];
  end
  return nil;
end

local function find(player, types)
  return player.surface.find_entities_filtered{type=types, force=player.force};
end

-- What a machine that stands still is short of: {item, ...}.
local function lacking(entity, research)
  local lacks = {};
  if(entity.type == "lab") then
    local inventory = entity.get_inventory(defines.inventory.lab_input);
    for i, ingredient in ipairs(research and research.research_unit_ingredients or {}) do
      if(inventory.get_item_count(ingredient.name) < ingredient.amount) then lacks[#lacks + 1] = ingredient.name; end
    end
  elseif(CRAFTS[entity.type]) then
    local recipe, inventory = recipe_of(entity), entity.get_inventory(defines.inventory.crafter_input);
    for i, ingredient in ipairs(recipe and recipe.ingredients or {}) do
      local has = ingredient.type == "fluid" and entity.get_fluid_count(ingredient.name)
        or ingredient.type ~= "fluid" and inventory and inventory.get_item_count(ingredient.name) or 0;
      if(has < ingredient.amount) then lacks[#lacks + 1] = ingredient.name; end
    end
  end
  return lacks;
end

-- {item = count made so far}, fluids too.
local function made_so_far(player)
  local counts = {};
  for i, statistics in ipairs{player.force.get_item_production_statistics(player.surface),
    player.force.get_fluid_production_statistics(player.surface)} do
    for name, count in pairs(statistics.input_counts) do counts[name] = count; end
  end
  return counts;
end

local function count(t, key, by) t[key] = (t[key] or 0) + (by or 1); end

-- {item = pieces that lie in chests and with the bot}.
local function lying(player)
  local pieces = {};
  local inventory = player.character and player.get_main_inventory();
  for i, stack in pairs(inventory and inventory.get_contents() or {}) do count(pieces, stack.name, stack.count); end
  for i, chest in ipairs(find(player, {"container", "logistic-container"})) do
    for j, stack in pairs(chest.get_inventory(defines.inventory.chest).get_contents()) do count(pieces, stack.name, stack.count); end
  end
  return pieces;
end

-- A window that starts now.
function BaseReading.new(player)
  return {from=game.tick, reads=0, made=made_so_far(player), lay=lying(player), machines={}};
end

-- One read: what every machine is at.
function BaseReading.sample(state, player)
  local research = player.force.current_research;
  state.reads = state.reads + 1;
  for i, entity in ipairs(find(player, MACHINES)) do
    local seen = state.machines[entity.unit_number];
    if(not seen) then
      seen = {n=0, work=0, full=0, dark=0, why={}, lacks={}};
      state.machines[entity.unit_number] = seen;
    end
    local status = BaseReading.status(entity);
    seen.n = seen.n + 1;
    if(status == "working") then seen.work = seen.work + 1;
    elseif(FULL[status]) then seen.full = seen.full + 1;
    elseif(DARK[status]) then
      seen.dark = seen.dark + 1;
      count(seen.why, status);
    elseif(STILL[status]) then
      for j, item in ipairs(lacking(entity, research)) do count(seen.lacks, item); end
    end
  end
end

-- What gives an item: of several recipes the one read-base.js takes.
local makes;
local GIVES = {["petroleum-gas"]="basic-oil-processing", ["heavy-oil"]="advanced-oil-processing",
  ["light-oil"]="advanced-oil-processing", ["solid-fuel"]="solid-fuel-from-light-oil"};
local function recipe_for(item)
  local name = GIVES[item] or item;
  local recipe = prototypes.recipe[name];
  if(not recipe) then return nil; end
  for i, product in ipairs(recipe.products) do
    if(product.name == item) then return recipe, product.amount or ((product.amount_min or 0) + (product.amount_max or 0)) / 2; end
  end
  return nil;
end

-- {item = pieces a minute} for `want`, back by the recipes to the ore.
function BaseReading.demand(want)
  local need, up = {}, {};
  local function go(item, amount)
    count(need, item, amount);
    local recipe, made = recipe_for(item);
    if(not recipe or item == "water" or item == "crude-oil" or up[item]) then return; end
    up[item] = true;
    for i, ingredient in ipairs(recipe.ingredients) do go(ingredient.name, amount * ingredient.amount / made); end
    up[item] = nil;
  end
  for item, amount in pairs(want) do go(item, amount); end
  return need;
end

-- "" when a machine can make `item`, "research" when its recipe is not researched, "locked" when no machine for it is.
function BaseReading.locked(force, item)
  local recipe = item ~= "crude-oil" and recipe_for(item);
  if(not recipe) then return ""; end
  local function open(name) return force.recipes[name] ~= nil and force.recipes[name].enabled; end
  if(not open(recipe.name)) then return "research"; end
  for i, category in ipairs(recipe.categories or {recipe.category}) do
    for name in pairs(prototypes.get_entity_filtered{{filter="crafting-category", crafting_category=category}}) do
      if(open(name)) then return ""; end
    end
  end
  return "locked";
end

local MILESTONES, BASE = require 'blueprints/milestones', require 'blueprints/base';

-- The next milestone: {tech=, rate= (packs a minute its research is to get), left={pack = pieces}, want={pack = a minute},
-- deeds={{tech=, kind=, item=}, ...} (what opens by a deed and not by packs)}, or nil when all are reached.
function BaseReading.goal(force, plan)
  local tech;
  for i, milestone in ipairs(MILESTONES) do
    local technology = force.technologies[milestone.tech];
    if(technology and not technology.researched) then tech = milestone.tech; break; end
  end
  if(not tech) then return nil; end
  local rate, last;
  for i, goal in ipairs((BASE[plan] or select(2, next(BASE))).goals) do
    if(goal.milestone == tech) then rate = goal.rate; end
    last = goal.rate or last;
  end
  local left, deeds, seen = {}, {}, {};
  local function go(name)
    local technology = force.technologies[name];
    if(seen[name] or technology.researched) then return; end
    seen[name] = true;
    local trigger = technology.prototype.research_trigger;
    if(trigger) then
      local item = trigger.item or trigger.entities and trigger.entities[1] or trigger.entity or trigger.fluid;
      deeds[#deeds + 1] = {tech=name, kind=trigger.type, item=type(item) == "table" and item.name or item};
    else
      local part = force.current_research and force.current_research.name == name and 1 - force.research_progress or 1;
      for i, ingredient in ipairs(technology.research_unit_ingredients) do
        count(left, ingredient.name, technology.research_unit_count * ingredient.amount * part);
      end
    end
    for prerequisite in pairs(technology.prerequisites) do go(prerequisite); end
  end
  go(tech);
  local most, want = 1, {};
  for pack, pieces in pairs(left) do most = math.max(most, pieces); end
  rate = rate or last or 45;
  for pack, pieces in pairs(left) do want[pack] = rate * pieces / most; end
  return {tech=tech, rate=rate, left=left, want=want, deeds=deeds};
end

--[[
  What brings an item to a machine, over inserters, belts, chests and pipes.
  Lazy: only what is asked for is traced. Of a belt the set of what is put onto
  it anywhere upstream is kept; where nothing joins, a tile shares the set of
  the one before it, so a long belt costs one look a tile.
]]
local Wiring = {};
Wiring.__index = Wiring;

function Wiring.new(player)
  local self = setmetatable({onto={}, given={}, machines={}, upstream={}, nets={}, neighbours={}, ports={}}, Wiring);
  local function put(to, from)
    if(not to or not to.unit_number) then return; end
    local list = BELTS[to.type] and self.onto or self.given;
    list[to.unit_number] = list[to.unit_number] or {};
    table.insert(list[to.unit_number], from or false);
  end
  -- (the game knows the targets of an inserter or a drill only once it has run: until then what stands at the place)
  local function at(position)
    return player.surface.find_entities_filtered{position=position, type=HOLDERS, force=player.force, limit=1}[1];
  end
  for i, inserter in ipairs(find(player, "inserter")) do
    put(inserter.drop_target or at(inserter.drop_position), inserter.pickup_target or at(inserter.pickup_position));
  end
  for i, entity in ipairs(find(player, MACHINES)) do
    local makes, takes, recipe = {}, {}, nil;
    if(entity.type == "mining-drill") then
      local target = entity.mining_target;
      for j, product in pairs(target and target.prototype.mineable_properties.products or {}) do makes[product.name] = true; end
      put(entity.drop_target or at(entity.drop_position), entity);
    elseif(entity.type == "offshore-pump") then
      makes["water"] = true;
    elseif(CRAFTS[entity.type]) then
      recipe = recipe_of(entity);
      for j, product in ipairs(recipe and recipe.products or {}) do makes[product.name] = true; end
      for j, ingredient in ipairs(recipe and recipe.ingredients or {}) do takes[ingredient.name] = ingredient; end
    end
    self.machines[entity.unit_number] = {entity=entity, unit=entity.unit_number, type=entity.type, makes=makes, takes=takes, recipe=recipe};
  end
  return self;
end

-- {[unit_number or entity] = entity}: what is put onto `belt` or onto what runs into it.
function Wiring:sources(belt)
  local unit = belt.unit_number;
  local known = self.upstream[unit];
  if(known) then return known; end
  self.upstream[unit] = {}; -- (a belt that runs into itself ends here)
  local inputs = belt.belt_neighbours.inputs;
  if(belt.type == "underground-belt" and belt.belt_to_ground_type == "output") then
    inputs[#inputs + 1] = belt.underground_belt_neighbour;
  end
  local put, result = self.onto[unit], nil;
  if(not put and #inputs == 1) then
    result = self:sources(inputs[1]);
  else
    result = {};
    for i, from in ipairs(put or {}) do
      if(from and from.valid and from.unit_number) then result[from.unit_number] = from; end
    end
    for i, input in ipairs(inputs) do
      for key, from in pairs(self:sources(input)) do result[key] = from; end
    end
  end
  self.upstream[unit] = result;
  return result;
end

-- The machines at the pipes `pipe` is one of: {[unit_number] = machine}.
function Wiring:net(pipe)
  local known = self.nets[pipe.unit_number];
  if(known) then return known; end
  local net, todo = {}, {pipe};
  self.nets[pipe.unit_number] = net;
  while(#todo > 0) do
    local at = table.remove(todo);
    for i, box in pairs(at.fluidbox_neighbours) do
      for j, to in pairs(box) do
        if(PIPES[to.type]) then
          if(not self.nets[to.unit_number]) then
            self.nets[to.unit_number] = net;
            todo[#todo + 1] = to;
          end
        elseif(self.machines[to.unit_number]) then
          net[to.unit_number] = self.machines[to.unit_number];
        end
      end
    end
  end
  return net;
end

local function by_unit(a, b) return a.unit < b.unit; end

-- How `item` comes to `machine`: {how= belt, direct, pipe, chest, hand or none, makers={machine, ...}, chests={entity, ...}}.
function Wiring:port(machine, item, been)
  local ports = self.ports[machine.unit] or {};
  self.ports[machine.unit] = ports;
  if(not been and ports[item]) then return ports[item]; end
  local fresh, result = not been, {makers={}, chests={}};
  local makers, chests, belts = {}, {}, false;
  if(prototypes.fluid[item]) then
    for i, box in pairs(machine.entity.fluidbox_neighbours) do
      for j, to in pairs(box) do
        local at = PIPES[to.type] and self:net(to) or {[to.unit_number]=self.machines[to.unit_number]};
        for unit, maker in pairs(at) do
          if(maker.makes[item] and unit ~= machine.unit) then makers[unit] = maker; end
        end
      end
    end
    result.how = next(makers) and "pipe" or "none";
  else
    been = been or {};
    been[machine.unit] = true;
    local found = 0;
    local function from(entity, over_belt)
      if(not entity or not entity.valid or been[entity.unit_number]) then return; end
      if(BELTS[entity.type]) then
        for key, source in pairs(self:sources(entity)) do from(source, true); end
        return;
      end
      local unit = entity.unit_number;
      if(CHESTS[entity.type]) then
        been[unit] = true;
        local given, before = self.given[unit] or {}, found;
        for i, source in ipairs(given) do from(source, over_belt); end
        if(found > before) then
          belts = belts or over_belt;
        elseif(#given == 0 or entity.get_item_count(item) > 0) then
          chests[unit] = entity;
        end
        return;
      end
      local maker = self.machines[unit];
      if(not maker) then return; end
      if(maker.type == "lab" and machine.type == "lab") then
        -- a lab hands its packs on to the next
        local port = self:port(maker, item, been);
        for i, other in ipairs(port.makers) do if(not makers[other.unit]) then makers[other.unit] = other; found = found + 1; end end
        for i, chest in ipairs(port.chests) do chests[chest.unit_number] = chest; end
        belts = belts or port.how == "belt";
      elseif(maker.makes[item]) then
        if(not makers[unit]) then makers[unit] = maker; found = found + 1; end
        belts = belts or over_belt;
      end
    end
    for i, source in ipairs(self.given[machine.unit] or {}) do from(source, false); end
    result.how = "hand";
    if(next(makers)) then
      result.how = belts and "belt" or "direct";
    else
      for unit, chest in pairs(chests) do
        local beside = false;
        for i, source in ipairs(self.given[machine.unit] or {}) do beside = beside or source == chest; end
        if(beside or chest.get_item_count(item) > 0) then result.how = "chest"; end
      end
    end
  end
  for unit, maker in pairs(makers) do result.makers[#result.makers + 1] = maker; end
  table.sort(result.makers, by_unit);
  for unit, chest in pairs(chests) do result.chests[#result.chests + 1] = chest; end
  if(fresh) then ports[item] = result; end
  return result;
end

-- The one with the most, by name where two are even: name, share.
local function top(shares)
  local best;
  for name, share in pairs(shares) do
    if(not best or share > shares[best] or share == shares[best] and name < best) then best = name; end
  end
  return best, best and shares[best];
end

local NONE = {n=0, work=0, full=0, dark=0, why={}, lacks={}};

--[[
  The cause, from what was sampled: {goal=, minutes= (of the window), labs= (share of the time they worked),
  chains={{pack=, share=, steps={{kind=, item=, how=, to=, from=, machines=, kept=, ready=, lasts=, dark=}, ...}}, ...},
  carried={{item=, to=, machines=, of=, lasts=}, ...}, lab_entities={entity, ...},
  feeds={{item=, to=, eats= (a minute), chest=, holds={entity, ...}, packs={pack, ...}}, ...}}, or nil with no milestone left. The last step of a chain is the cause.
   - how: what brings the item to its takers; to, from: what the takers and the makers make
   - ready: pieces that lay in chests and with the bot all the window; lasts: minutes the takers go on at full work with what is
     in them and in the chests they take from
   - carried: what nothing but the bot brings to machines on the way to the milestone, what runs dry first ahead
]]
function BaseReading.conclude(state, player, plan)
  local force, goal = player.force, BaseReading.goal(player.force, plan);
  if(not goal) then return nil; end
  local wiring, need = Wiring.new(player), BaseReading.demand(goal.want);
  local all, labs = {}, {}; -- {item = its makers}
  for unit, machine in pairs(wiring.machines) do
    machine.seen = state.machines[unit] or NONE;
    if(machine.type == "lab") then
      labs[#labs + 1] = machine;
      for pack in pairs(goal.left) do machine.takes[pack] = {name=pack}; end
    end
    for item in pairs(machine.makes) do all[item] = all[item] or {}; table.insert(all[item], machine); end
  end
  for item, makers in pairs(all) do table.sort(makers, by_unit); end
  table.sort(labs, by_unit);
  local minutes = math.max(1, game.tick - state.from) / 3600;
  local made = made_so_far(player);
  local function now(item) return ((made[item] or 0) - (state.made[item] or 0)) / minutes; end
  local lies = lying(player);
  -- (at the start of the window and at its end: what comes and goes with the bot's rounds has not been left lying)
  local function ready(item) return math.min(state.lay[item] or 0, lies[item] or 0); end
  local function share(machine, key) return machine.seen.n > 0 and machine.seen[key] / machine.seen.n or 0; end
  local function lacks(machine, item) return machine.seen.n > 0 and (machine.seen.lacks[item] or 0) / machine.seen.n or 0; end
  local function name(machine)
    if(not machine or machine.type == "lab") then return machine and "lab" or "?"; end
    local least;
    for item in pairs(machine.makes) do if(not least or item < least) then least = item; end end
    return least or machine.type;
  end
  -- pieces a minute a machine takes at full work, the labs what the goal's rate gives them
  local function eats(machine, item)
    if(machine.type == "lab") then return (goal.want[item] or 0) / #labs; end
    local ingredient = machine.takes[item];
    return ingredient and 60 * ingredient.amount * machine.entity.crafting_speed / machine.recipe.energy or 0;
  end
  local function lasts(takers, item)
    local eaten, kept, seen = 0, 0, {};
    for i, machine in ipairs(takers) do
      eaten = eaten + eats(machine, item);
      if(prototypes.fluid[item]) then kept = kept + machine.entity.get_fluid_count(item);
      else kept = kept + machine.entity.get_item_count(item); end
      for j, chest in ipairs(wiring:port(machine, item).chests) do
        if(not seen[chest.unit_number]) then seen[chest.unit_number] = true; kept = kept + chest.get_item_count(item); end
      end
    end
    return eaten > 0 and kept / eaten or nil;
  end

  local cause;
  -- what holds the makers `by` of `item`
  local function brake(by, item, been)
    local step = {item=item, from=name(by[1]), machines=#by};
    if(#by == 0) then step.kind = "delivery"; return {step}; end
    local work, full, dark, why, short = 0, 0, 0, {}, {};
    for i, machine in ipairs(by) do
      work, full, dark = work + share(machine, "work") / #by, full + share(machine, "full") / #by, dark + share(machine, "dark") / #by;
      for status, times in pairs(machine.seen.why) do count(why, status, times); end
      for lacked in pairs(machine.seen.lacks) do count(short, lacked, lacks(machine, lacked) / #by); end
    end
    local still = math.max(0, 1 - work - full - dark);
    step.work = work;
    if(full >= 0.15 and full >= still and full >= dark) then step.kind = "delivery"; return {step}; end
    if(dark > still and dark > 0.1) then step.kind, step.dark = "supply", (top(why)); return {step}; end
    local lacked = top(short);
    if(lacked and still >= 0.1 and not been[item]) then
      step.kind = "waits";
      local takers, before = {}, {[item]=true};
      for other in pairs(been) do before[other] = true; end
      for i, machine in ipairs(by) do if(machine.seen.lacks[lacked]) then takers[#takers + 1] = machine; end end
      local steps = cause(takers, lacked, before);
      table.insert(steps, 1, step);
      return steps;
    end
    step.kind = "machines";
    return {step};
  end
  -- why `item` is short at the machines `takers`
  function cause(takers, item, been)
    local makers, known, fed, how, chest = {}, {}, 0, nil, false;
    for i, machine in ipairs(takers) do
      local port = wiring:port(machine, item);
      if(#port.makers > 0) then fed, how = fed + 1, how or port.how; end
      chest = chest or port.how == "chest";
      for j, maker in ipairs(port.makers) do if(not known[maker.unit]) then known[maker.unit] = true; makers[#makers + 1] = maker; end end
    end
    local step = {item=item, to=name(takers[1]), takers=#takers, how=how or chest and "chest" or prototypes.fluid[item] and "none" or "hand",
      ready=ready(item), lasts=lasts(takers, item)};
    if(#makers == 0 or fed < #takers / 2) then
      local everyone = all[item];
      if(not everyone) then
        local locked = BaseReading.locked(force, item);
        step.kind = locked ~= "" and locked or "nobody";
        return {step};
      end
      -- (over a half of them have no way: then it is the bot's, whatever feeds the rest)
      if(fed > 0) then step.how = chest and "chest" or "hand"; end
      local full = 0;
      for i, machine in ipairs(everyone) do full = full + share(machine, "full") / #everyone; end
      step.kind, step.from = "gap", name(everyone[1]);
      step.kept = step.ready < LIES * (need[item] or 0) and full < 0.5;
      if(not (step.kept and now(item) < 0.98 * (need[item] or 0))) then return {step}; end
      local steps = brake(everyone, item, been);
      table.insert(steps, 1, step);
      return steps;
    end
    local steps = brake(makers, item, been);
    for key, value in pairs(step) do if(steps[1][key] == nil) then steps[1][key] = value; end end
    return steps;
  end

  local result = {goal=goal, minutes=minutes, labs=0, chains={}, carried={}, feeds={}, lab_entities={}};
  for i, lab in ipairs(labs) do result.lab_entities[i] = lab.entity; end
  local lacked = {};
  for i, lab in ipairs(labs) do
    result.labs = result.labs + share(lab, "work") / #labs;
    for item in pairs(lab.seen.lacks) do count(lacked, item, lacks(lab, item) / #labs); end
  end
  for item, part in pairs(lacked) do
    if(part > LACKED) then
      local takers = {};
      for i, lab in ipairs(labs) do if(lab.seen.lacks[item]) then takers[#takers + 1] = lab; end end
      table.insert(result.chains, {pack=item, share=part, steps=cause(takers, item, {})});
    end
  end
  for pack in pairs(goal.left) do
    if(not all[pack] and not (lacked[pack] and lacked[pack] > LACKED)) then
      local locked = BaseReading.locked(force, pack);
      table.insert(result.chains, {pack=pack, share=1, steps={{kind=locked ~= "" and locked or "nobody", item=pack, to="lab",
        takers=#labs, how="hand", ready=ready(pack)}}});
    end
  end
  table.sort(result.chains, function(a, b) if(a.share ~= b.share) then return a.share > b.share; end return a.pack < b.pack; end);

  -- what the bot carries on the way to the milestone
  local loads = {};
  for unit, machine in pairs(wiring.machines) do
    local wanted = machine.type == "lab";
    for item in pairs(machine.makes) do wanted = wanted or need[item] ~= nil; end
    for item in pairs(wanted and machine.takes or {}) do
      local key = item .. ">" .. name(machine);
      local load = loads[key] or {item=item, to=name(machine), takers={}, of=0};
      loads[key] = load;
      load.of = load.of + 1;
      if(BaseReading.CARRIED[wiring:port(machine, item).how]) then load.takers[#load.takers + 1] = machine; end
    end
  end
  for key, load in pairs(loads) do
    if(#load.takers > 0) then
      table.insert(result.carried, {item=load.item, to=load.to, machines=#load.takers, of=load.of, lasts=lasts(load.takers, load.item) or 0});
    end
  end
  -- (the same for whoever carries: the entities to count in, what they take, the packs it ends in)
  local parts = {};
  for pack in pairs(goal.want) do parts[#parts + 1] = {pack=pack, need=BaseReading.demand{[pack]=1}}; end
  table.sort(parts, function(a, b) return a.pack < b.pack; end);
  for key, load in pairs(loads) do
    local feed, seen = {item=load.item, to=load.to, eats=0, chest=false, holds={}, packs={}}, {};
    for i, machine in ipairs(load.takers) do
      feed.eats = feed.eats + eats(machine, load.item);
      feed.holds[#feed.holds + 1] = machine.entity;
      for j, chest in ipairs(wiring:port(machine, load.item).chests) do
        feed.chest = true;
        if(not seen[chest.unit_number]) then seen[chest.unit_number] = true; feed.holds[#feed.holds + 1] = chest; end
      end
    end
    for i, part in ipairs(parts) do if(part.need[load.to]) then feed.packs[#feed.packs + 1] = part.pack; end end
    if(feed.eats > 0 and not prototypes.fluid[load.item]) then result.feeds[#result.feeds + 1] = feed; end
  end
  table.sort(result.feeds, function(a, b) return a.item .. ">" .. a.to < b.item .. ">" .. b.to; end);
  table.sort(result.carried, function(a, b)
    if(a.lasts ~= b.lasts) then return a.lasts < b.lasts; end
    return a.item .. a.to < b.item .. b.to;
  end);
  return result;
end

local BY = {belt="a belt", direct="the machine beside it", pipe="a pipe", chest="the bot, into a chest", hand="the bot, by hand",
  none="nothing: no pipe"};

-- The result in lines for the log: the cause first, then the chain to it.
function BaseReading.lines(result)
  if(not result) then return {"every milestone is reached"}; end
  local function minutes(value) return value and string.format("%.1f min", value) or "n/a"; end
  local lines = {string.format("%s, %d packs a minute wanted; labs work %.0f %%", result.goal.tech, result.goal.rate, 100 * result.labs)};
  for i, deed in ipairs(result.goal.deeds) do
    lines[#lines + 1] = string.format("%s waits for a deed, not for packs: %s opens by %s %s", result.goal.tech, deed.tech, deed.kind, deed.item or "");
  end
  for i, chain in ipairs(result.chains) do
    local last, way, port = chain.steps[#chain.steps], {}, nil;
    for j, step in ipairs(chain.steps) do
      port = step.how and step or port; -- (the makers behind a gap the bot keeps up with: how their item goes on is said there)
      way[j] = step.kind .. (step.kept and " (kept up)" or "") .. " " .. step.item;
    end
    lines[#lines + 1] = string.format("%s is held by %s: %s%s; brought by %s, lasts %s, %d ready; for %s, short %.0f %%; chain: %s", result.goal.tech,
      last.item, last.kind, last.dark and " (" .. last.dark .. ")" or "", BY[port.how], minutes(port.lasts), port.ready,
      chain.pack, 100 * chain.share, table.concat(way, " < "));
  end
  if(#result.chains == 0) then lines[#lines + 1] = result.goal.tech .. " is held by nothing the labs lack"; end
  local carried = {};
  for i, load in ipairs(result.carried) do
    carried[i] = string.format("%s to %s %d of %d, %s", load.item, load.to, load.machines, load.of, minutes(load.lasts));
  end
  if(#carried > 0) then lines[#lines + 1] = "only the bot brings: " .. table.concat(carried, "; "); end
  return lines;
end

return BaseReading;
