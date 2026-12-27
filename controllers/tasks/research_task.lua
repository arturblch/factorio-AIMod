require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/recipes'
require 'util/nearest'
require 'util/site_map'
require 'controllers/tasks/moveToPointTask'
require 'controllers/tasks/gatherResourcesTask'
require 'controllers/tasks/research_trigger_task'

--[[
  ResearchTask
  Researches a technology that costs science packs, in our labs: puts it in
  the force's research queue, hand-crafts the packs a batch at a time and
  carries them into a lab that has power. Where an assembling machine of
  ours with power makes the pack (a science blueprint, blueprints/library.lua:
  its inserter takes the packs into a lab), the bot carries the machine its
  ingredients instead, and the packs it will make count as in the labs;
  with several such machines each gets its share.
  A research of several packs made by machines is counted by lab groups
  (ResearchTask.groups): a unit needs every pack in the same group, so a
  group whose labs no machine brings one of them to isn't fed.
  Machines are kept supplied the way burners are kept fuelled
  (the "refuel" rule), a little at a time: the task is due once one
  holds fewer than LOW_PACKS, then tops up every one below REFILL_PACKS to
  FULL_PACKS, the emptiest first. A bigger load only leaves the other
  machines empty while the bot hand-crafts it.
  Done as soon as nothing is due: the labs hold (or will get) every pack the
  rest of the research takes, or the machines hold enough for now, or it is
  researched. So the bot goes on with other things while the labs and
  machines work; whoever pushed it looks again later (MilestoneGoalTask).
  Prerequisites come first: trigger ones with ResearchTriggerTask, the
  others with a ResearchTask of their own.
   - tech: string; the technology
   - after: string; (Optional) the technology researched next. It is queued
            behind `tech`, and where it takes every pack `tech` does, the
            machines are fed for it too: they don't run dry between the two.
]]
ResearchTask = Task:new()
-- It may never end: it feeds machine after machine, and one gather with no source holds it for good. So Preempt asks the
-- whole upkeep over it (seed 4, 2026-12-23: no blue pack was carried for its last 20 minutes).
ResearchTask.open_ended = true;
local log = Logger.makeLogger("ResearchTask");

local BATCH = 10; -- packs crafted and carried into a lab in one go
-- Packs an assembling machine holds, made or as ingredients; it makes one in
-- 10 to 12 seconds.
local LOW_PACKS = 5;     -- the task is due below this many
local REFILL_PACKS = 10; -- while it feeds, every machine below this too
local FULL_PACKS = 15;   -- and a machine is topped up to this many

--[[
  `seen` below, always optional: a table of the caller's, empty at first, for what one check looks up more than once
  (nothing is built meanwhile):
   - ours: our labs, assembling machines and inserters by type, from one search: each looks through the whole map
   - makers: ResearchTask.assemblers by pack
   - owners: the blueprint of a machine
   - grouped: what ResearchTask.grouped gave (false: nil)
   - the lines: ConnectBelts.fed
]]
local function ours(player, type, seen)
  local function find(types) return player.surface.find_entities_filtered{force=player.force, type=types}; end
  if(not seen) then return find(type); end
  if(not seen.ours) then
    seen.ours = {["lab"]={}, ["assembling-machine"]={}, ["inserter"]={}};
    for i, entity in ipairs(find{"lab", "assembling-machine", "inserter"}) do
      table.insert(seen.ours[entity.type], entity);
    end
  end
  return seen.ours[type];
end

-- Our assembling machines on an electric network making `pack`, nearest
-- the player first. (On a network, not "has power": the status only
-- follows on the next tick. The bot wires them to its power blueprint.)
function ResearchTask.assemblers(player, pack, seen)
  local known = seen and seen.makers and seen.makers[pack];
  if(known) then return known; end
  local result = {};
  for i, machine in ipairs(ours(player, "assembling-machine", seen)) do
    local recipe = machine.get_recipe();
    if(recipe and recipe.name == pack and machine.electric_network_id ~= nil) then
      result[#result + 1] = machine;
    end
  end
  Nearest.sort(result, player.position);
  if(seen) then
    seen.makers = seen.makers or {};
    seen.makers[pack] = result;
  end
  return result;
end

-- The ingredients of `machine`'s recipe the bot carries to it ({name = true}):
-- all of them, but those an inserter of its blueprint brings, from another
-- machine of it (the gears of a red science unit) or from a belt a line of
-- ours feeds (its copper, once the line is laid). With no player, all.
local function owner(player, machine, seen)
  if(not seen.owners) then
    seen.owners = {};
    for i, blueprint in ipairs(Rule.blueprints(player)) do
      for index, building in ipairs(blueprint.buildings or {}) do
        local entity = building.recipe and building.entity;
        if(entity and entity.valid and not seen.owners[entity.unit_number]) then
          seen.owners[entity.unit_number] = {blueprint=blueprint, index=index};
        end
      end
    end
  end
  return seen.owners[machine.unit_number];
end

function ResearchTask.carried(machine, player, seen)
  local all = {};
  for i, ingredient in pairs(machine.get_recipe().ingredients) do all[ingredient.name] = true; end
  if(not player or not storage.resource_managers or not storage.resource_managers[player.index]) then
    return all;
  end
  seen = seen or {};
  local own = owner(player, machine, seen);
  if(own) then
    local blueprint, index = own.blueprint, own.index;
    -- what comes by line and only a machine makes is left to its line once that is laid, and where no blueprint gives
    -- it to the bot: with the engines on the belt run out for a moment the bot went to fetch some and waited for good
    -- (2026-12-23). Plastic whose belt found no way is still carried
    local function left_to_line(input)
      return input.line and Recipes.machine_only(player.force, input.type) and
        (ConnectBelts.fed(player, blueprint, input.type, seen) or
          not storage.resource_managers[player.index]:blueprint_source(input.type, false));
    end
    -- what building `b` gets from the bot: its inputs no line brings yet
    local function by_hand(b)
      local result = {};
      for j, input in ipairs(blueprint.inputs) do
        if(input.building == b and input.slot == "input" and
            not ConnectBelts.supplied(player, blueprint, input, seen) and not left_to_line(input)) then
          result[input.type] = true;
        end
      end
      return result;
    end
    local result = by_hand(index);
    -- an ingredient another machine of the blueprint makes for it counts as
    -- brought only once that one gets everything by line, or, fed by none
    -- (from a building it shares), can give one now: until then the bot
    -- carries it (the gears, while the gear machine waits for iron; a red
    -- science at a column whose furnace gives nothing)
    local function empty(b)
      for j, input in ipairs(blueprint.inputs) do
        if(input.building == b) then return false; end
      end
      local e = blueprint.buildings[b].entity;
      if(not (e and e.valid) or e.is_crafting() or not e.get_inventory(defines.inventory.crafter_output).is_empty()) then
        return false;
      end
      local recipe, input = e.get_recipe(), e.get_inventory(defines.inventory.crafter_input);
      for j, ingredient in pairs(recipe and recipe.ingredients or {}) do
        if(input.get_item_count(ingredient.name) < ingredient.amount) then return true; end
      end
      return false;
    end
    for name in pairs(all) do
      if(not result[name]) then
        for b, other in ipairs(blueprint.buildings) do
          if(b ~= index and other.recipe == name and (next(by_hand(b)) or empty(b))) then result[name] = true; end
        end
      end
    end
    return result;
  end
  return all;
end

-- The packs `machine` holds or will make from what it holds: its output,
-- the craft under way and as many crafts as its ingredients allow - those the
-- bot carries (ResearchTask.carried, with `player`): what inserters bring
-- doesn't run out, and a machine they bring everything to counts FULL_PACKS.
function ResearchTask.in_machine(machine, pack, player, seen)
  local recipe = machine.get_recipe();
  local made = 1;
  for i, product in pairs(recipe.products) do
    if(product.name == pack) then made = product.amount or 1; end
  end
  local carried = ResearchTask.carried(machine, player, seen);
  local input = machine.get_inventory(defines.inventory.crafter_input);
  local crafts = math.huge;
  for i, ingredient in pairs(recipe.ingredients) do
    if(carried[ingredient.name]) then
      crafts = math.min(crafts, math.floor(input.get_item_count(ingredient.name) / ingredient.amount));
    end
  end
  if(crafts == math.huge) then
    return next(carried) == nil and FULL_PACKS or 0;
  end
  if(machine.is_crafting()) then crafts = crafts + 1; end
  return machine.get_inventory(defines.inventory.crafter_output).get_item_count(pack) + crafts * made;
end

-- Our labs on the player's surface, those with power first.
function ResearchTask.labs(player, seen)
  local powered, dark = {}, {};
  for i, lab in ipairs(ours(player, "lab", seen)) do
    local list = lab.status == defines.entity_status.no_power and dark or powered;
    list[#list + 1] = lab;
  end
  for i, lab in ipairs(dark) do powered[#powered + 1] = lab; end
  return powered;
end

-- {pack = count} the rest of `tech`'s research takes.
function ResearchTask.packs_left(force, tech)
  local progress = 0;
  if(force.current_research and force.current_research.name == tech.name) then
    progress = force.research_progress;
  else
    progress = tech.saved_progress or 0;
  end
  local units = math.ceil(tech.research_unit_count * (1 - progress) - 1e-9);
  local result = {};
  for i, ingredient in ipairs(tech.research_unit_ingredients) do
    result[ingredient.name] = units * ingredient.amount;
  end
  return result;
end

-- {pack = count} the machines may still make: the rest of `tech`'s research,
-- and that of `after`'s (a name, optional) when it takes every pack `tech`
-- does.
function ResearchTask.packs_wanted(force, tech, after)
  local result = ResearchTask.packs_left(force, tech);
  local following = after and force.technologies[after];
  if(not following or following.researched) then
    return result;
  end
  local more = ResearchTask.packs_left(force, following);
  for pack in pairs(result) do
    if(not more[pack]) then return result; end
  end
  for pack, count in pairs(result) do
    result[pack] = count + more[pack];
  end
  return result;
end

-- How many of `item` our labs hold.
function ResearchTask.in_labs(labs, item)
  local total = 0;
  for i, lab in ipairs(labs) do
    total = total + lab.get_inventory(defines.inventory.lab_input).get_item_count(item);
  end
  return total;
end

-- Whether `tech` is in the force's research queue (or being researched).
local function queued(force, tech)
  for i, t in ipairs(force.research_queue or {}) do
    if(t.name == tech.name) then return true; end
  end
  return force.current_research ~= nil and force.current_research.name == tech.name;
end

-- Puts `after` (a name, optional) into the research queue behind `tech`, so
-- that the labs go on to it the moment `tech` is done, wherever the bot is.
function ResearchTask.queue_after(force, tech, after)
  local following = after and force.technologies[after];
  if(following and not following.researched and queued(force, tech) and not queued(force, following)) then
    force.add_research(following);
  end
end

-- How many of `item` our labs can use on `tech`: in each lab no more than the
-- fewest it holds of any pack the research takes. A pack in a lab waiting for
-- another kind may stay there for good (labs passing packs along), so it must
-- not count as supplied.
function ResearchTask.usable_in_labs(labs, tech, item)
  local total = 0;
  for i, lab in ipairs(labs) do
    local fewest = math.huge;
    for j, ingredient in ipairs(tech.research_unit_ingredients) do
      fewest = math.min(fewest, ResearchTask.in_labs({lab}, ingredient.name));
    end
    total = total + math.min(fewest, ResearchTask.in_labs({lab}, item));
  end
  return total;
end

-- The labs (unit numbers) that inserters feed from the belt `start` or any belt it leads on to (`taking`: belt unit
-- number -> labs), as a list.
function ResearchTask.belt_labs(start, taking)
  local labs, seen, queue, count = {}, {}, {start}, 0;
  while(#queue > 0 and count < 400) do
    local belt = table.remove(queue);
    local unit = belt.unit_number;
    if(not seen[unit]) then
      seen[unit], count = true, count + 1;
      for i, id in ipairs(taking[unit] or {}) do labs[#labs + 1] = id; end
      for i, next_belt in ipairs(belt.belt_neighbours.outputs) do queue[#queue + 1] = next_belt; end
    end
  end
  return labs;
end

-- Our labs in groups joined by the inserters that pass packs from lab to lab,
-- each with the assembling machines on a network whose inserter puts one of
-- the packs of `tech` into it: {{labs = {...}, machines = {pack = {...}}}, ...}.
function ResearchTask.groups(player, tech, seen)
  seen = seen or {};
  local labs = ResearchTask.labs(player, seen);
  local parent, makes, on = {}, {}, {}; -- (by unit number; on: tile -> the lab or the machine making a pack that stands there)
  local function tile(position) return SiteMap.key(math.floor(position.x), math.floor(position.y)); end
  local function stands(entity)
    local lt, rb = entity.bounding_box.left_top, entity.bounding_box.right_bottom;
    for x = math.floor(lt.x), math.floor(rb.x) do
      for y = math.floor(lt.y), math.floor(rb.y) do on[SiteMap.key(x, y)] = entity.unit_number; end
    end
  end
  for i, lab in ipairs(labs) do
    parent[lab.unit_number] = lab.unit_number;
    stands(lab);
  end
  local function root(id)
    while(parent[id] ~= id) do id = parent[id]; end
    return id;
  end
  for i, ingredient in ipairs(tech.research_unit_ingredients) do
    for j, machine in ipairs(ResearchTask.assemblers(player, ingredient.name, seen)) do
      makes[machine.unit_number] = {machine=machine, pack=ingredient.name};
      stands(machine);
    end
  end
  local function belt_at(position)
    return player.surface.find_entities_filtered{position=position, force=player.force,
      type={"transport-belt", "underground-belt", "splitter"}}[1];
  end
  -- the inserters at one of those, and the labs that take from a belt (belt -> labs)
  local moves, taking = {}, {};
  for i, inserter in ipairs(ours(player, "inserter", seen)) do
    local to_position = inserter.drop_position;
    local from, to = on[tile(inserter.pickup_position)], on[tile(to_position)];
    if(from) then
      moves[#moves + 1] = {from=from, to=to, position=to_position};
    elseif(parent[to]) then
      local belt = belt_at(inserter.pickup_position);
      if(belt) then
        taking[belt.unit_number] = taking[belt.unit_number] or {};
        table.insert(taking[belt.unit_number], to);
      end
    end
  end
  local feeds = {};
  for i, move in ipairs(moves) do
    local from, to, made = move.from, move.to, makes[move.from];
    if(parent[to]) then
      if(made) then feeds[#feeds + 1] = {made=made, lab=to}; else parent[root(from)] = root(to); end
    elseif(made) then
      -- a machine putting packs on a belt: the labs along the belt downstream share them, as one group
      local belt, first = belt_at(move.position), nil;
      for j, lab in ipairs(belt and ResearchTask.belt_labs(belt, taking) or {}) do
        if(first) then parent[root(lab)] = root(first); else first = lab; end
      end
      if(first) then feeds[#feeds + 1] = {made=made, lab=first}; end
    end
  end
  local groups, by_root = {}, {};
  for i, lab in ipairs(labs) do
    local r = root(lab.unit_number);
    if(not by_root[r]) then
      by_root[r] = {labs={}, machines={}};
      groups[#groups + 1] = by_root[r];
    end
    table.insert(by_root[r].labs, lab);
  end
  for i, feed in ipairs(feeds) do
    local machines = by_root[root(feed.lab)].machines;
    machines[feed.made.pack] = machines[feed.made.pack] or {};
    table.insert(machines[feed.made.pack], feed.made.machine);
  end
  return groups;
end

-- The delivery to `machine`, which holds `held` packs and may get `lacking`
-- more of the `short` ones still to be made: up to FULL_PACKS in all.
local function make_delivery(machine, pack, held, lacking, short)
  return {machine=machine, pack=pack, held=held,
    amount=math.max(1, math.min(lacking, short, FULL_PACKS - held))};
end

-- For a research of several packs that some lab group gets all of from
-- machines: nil otherwise, else {short = units the groups can't research with
-- what their labs hold in pairs and their machines will make, and while short
-- > 0 the delivery due next: the `machine` to feed, its `pack`, the packs it
-- holds (`held`) and for how many more (`amount`)}. The machine is the one of
-- the complete groups holding the fewest (it runs out first) among those with
-- less than their share of what is left: the group's by its labs, split evenly
-- over its machines of that pack so that they all work at once.
function ResearchTask.grouped(player, tech, after, seen)
  seen = seen or {};
  if(seen.grouped == nil) then seen.grouped = ResearchTask.group_need(player, tech, after, seen) or false; end
  return seen.grouped or nil;
end
function ResearchTask.group_need(player, tech, after, seen)
  local ingredients = tech.research_unit_ingredients;
  if(#ingredients < 2) then return nil; end
  local first = ingredients[1];
  local left = math.ceil((ResearchTask.packs_wanted(player.force, tech, after)[first.name] or 0) / first.amount);
  local short, total_labs, complete = left, 0, {};
  for i, group in ipairs(ResearchTask.groups(player, tech, seen)) do
    for j, lab in ipairs(group.labs) do
      local units = math.huge;
      for k, ingredient in ipairs(ingredients) do
        units = math.min(units, math.floor(ResearchTask.in_labs({lab}, ingredient.name) / ingredient.amount));
      end
      short = short - units;
    end
    local units = math.huge; -- what its machines will make
    for k, ingredient in ipairs(ingredients) do
      if(not group.machines[ingredient.name]) then
        units = nil; -- incomplete: nothing to wait for here
        break;
      end
      local count = 0;
      for j, machine in ipairs(group.machines[ingredient.name]) do
        count = count + ResearchTask.in_machine(machine, ingredient.name, player, seen);
      end
      units = math.min(units, math.floor(count / ingredient.amount));
    end
    if(units) then
      short = short - units;
      total_labs = total_labs + #group.labs;
      complete[#complete + 1] = group;
    end
  end
  if(#complete == 0) then return nil; end
  if(short <= 0) then return {short=0}; end
  local best;
  for i, group in ipairs(complete) do
    local share = math.ceil(left * #group.labs / total_labs);
    for k, ingredient in ipairs(ingredients) do
      local machines = group.machines[ingredient.name];
      for j, machine in ipairs(machines) do
        local held = ResearchTask.in_machine(machine, ingredient.name, player, seen);
        local lacking = math.ceil(share / #machines) - held;
        if(lacking > 0 and (not best or held < best.held)) then
          best = make_delivery(machine, ingredient.name, held, lacking, short);
        end
      end
    end
  end
  if(not best) then return {short=0}; end -- every machine has its share
  best.short = short;
  return best;
end

-- What the labs still lack for the rest of the research, counting what our
-- assembling machines will make for them: {pack = count}. For a pack that
-- machines make, `after`'s research counts too (packs_wanted).
function ResearchTask.missing(player, tech, after, seen)
  seen = seen or {};
  local grouped = ResearchTask.grouped(player, tech, after, seen);
  if(grouped) then
    return grouped.short > 0 and {[grouped.pack]=grouped.short} or {};
  end
  local labs = ResearchTask.labs(player, seen);
  local wanted = ResearchTask.packs_wanted(player.force, tech, after);
  local result = {};
  for item, count in pairs(ResearchTask.packs_left(player.force, tech)) do
    local machines = ResearchTask.assemblers(player, item, seen);
    if(#machines > 0) then count = wanted[item]; end
    local short = count - ResearchTask.usable_in_labs(labs, tech, item);
    for i, machine in ipairs(machines) do
      short = short - ResearchTask.in_machine(machine, item, player, seen);
    end
    if(short > 0) then result[item] = short; end
  end
  return result;
end

-- The next thing to carry for `tech`, or nil while nothing is due:
-- {machine=, pack=, amount=} - the ingredients of `amount` packs to a machine
-- holding fewer than `below` of them - or {pack=, amount=} without a machine:
-- packs the labs still lack, to hand-craft.
function ResearchTask.next_delivery(player, tech, after, below)
  local seen = {};
  local grouped = ResearchTask.grouped(player, tech, after, seen);
  if(grouped) then
    if(grouped.short > 0 and grouped.held < below) then
      return grouped;
    end
    return nil;
  end
  local missing = ResearchTask.missing(player, tech, after, seen);
  local packs = {};
  for pack in pairs(missing) do packs[#packs + 1] = pack; end
  table.sort(packs); -- same order on every run
  for i, pack in ipairs(packs) do
    local short = missing[pack];
    local machines = ResearchTask.assemblers(player, pack, seen);
    if(#machines == 0) then
      return {pack=pack, amount=short};
    end
    -- the machine holding the fewest gets up to an even share of the rest,
    -- so that they finish together
    local machine, held, total = nil, math.huge, short;
    for j, other in ipairs(machines) do
      local count = ResearchTask.in_machine(other, pack, player, seen);
      total = total + count;
      if(count < held) then machine, held = other, count; end
    end
    if(held < below) then
      return make_delivery(machine, pack, held, math.ceil(total / #machines) - held, short);
    end
  end
  return nil;
end

-- {item = count} of ingredients for `packs` packs of `machine`'s recipe.
local function ingredients_for(machine, pack, packs, player)
  local recipe = machine.get_recipe();
  local made = 1;
  for i, product in pairs(recipe.products) do
    if(product.name == pack) then made = product.amount or 1; end
  end
  local crafts = math.ceil(packs / made);
  local result = {};
  local carried = ResearchTask.carried(machine, player);
  for i, ingredient in pairs(recipe.ingredients) do
    if(carried[ingredient.name]) then result[ingredient.name] = ingredient.amount * crafts; end
  end
  return result;
end

-- The delivery under way, or else the next one due, or nil. One under way is
-- kept until it is in the machine: choosing again after every gather would
-- send the bot after another machine's ingredients half way.
function ResearchTask:current_delivery(player)
  if(self.delivery and self.delivery.machine.valid) then
    return self.delivery;
  end
  self.delivery = nil;
  return ResearchTask.next_delivery(player, player.force.technologies[self.tech], self.after,
    self.feeding and REFILL_PACKS or LOW_PACKS);
end

function ResearchTask:achieved (args)
  local tech = args.player.force.technologies[self.tech];
  if(self.failed or tech.researched) then
    return true;
  end
  if(not queued(args.player.force, tech)) then
    return false;
  end
  self.due = {tick=game.tick, delivery=self:current_delivery(args.player)}; -- (for the tick that follows at once)
  return self.due.delivery == nil;
end

function ResearchTask:toString()
  return "ResearchTask - " .. self.tech;
end

-- Gives up, and remembers it (storage.failed_goals, as "research <tech>") so
-- MilestoneGoalTask doesn't ask again every tick.
function ResearchTask:fail(player, reason)
  log("Can't research " .. self.tech .. ": " .. reason, "WARN");
  self.failed = true;
  storage.failed_goals = storage.failed_goals or {};
  local list = storage.failed_goals[player.index] or {};
  list[#list + 1] = "research " .. self.tech;
  storage.failed_goals[player.index] = list;
end

-- The packs it carries to the labs, or the ingredients it carries to an
-- assembling machine making them.
function ResearchTask:needs (args)
  if(self.failed) then return nil; end
  local delivery = self:current_delivery(args.player);
  if(not delivery) then return nil; end
  if(delivery.machine) then
    return ingredients_for(delivery.machine, delivery.pack, delivery.amount, args.player);
  end
  return {[delivery.pack] = math.min(delivery.amount, BATCH)};
end

-- Carries `machine` the ingredients for `packs` more packs: gathers what is
-- missing first, then walks there and puts them in.
function ResearchTask:feed(args, machine, pack, packs)
  local player = args.player;
  local wanted = ingredients_for(machine, pack, packs, player);
  local names = {};
  for name in pairs(wanted) do names[#names + 1] = name; end
  table.sort(names); -- same order on every run
  for i, name in ipairs(names) do
    if(Inventories.total_craftable_count(player, name) < wanted[name]) then
      args.machine:pushSingle(GatherResourceTask:new{type=name, qty=wanted[name]});
      return;
    end
  end
  if(not player.can_reach_entity(machine)) then
    args.machine:pushSingle(MoveToPointTask.next_to(machine));
    return;
  end
  local input = machine.get_inventory(defines.inventory.crafter_input);
  for i, name in ipairs(names) do
    local inserted = input.insert{name=name, count=wanted[name]};
    if(inserted > 0) then
      player.get_main_inventory().remove{name=name, count=inserted};
    else
      self:fail(player, machine.name .. " takes no " .. name);
      return;
    end
    log("Put " .. inserted .. " " .. name .. " into " .. machine.name .. " for " .. self.tech, "INFO");
  end
  self.delivery = nil;
end

function ResearchTask:tick (args)
  local player = args.player;
  local force = player.force;
  local tech = force.technologies[self.tech];

  -- prerequisites first, in name order so runs repeat
  local names = {};
  for name, prerequisite in pairs(tech.prerequisites) do
    if(not prerequisite.researched) then names[#names + 1] = name; end
  end
  table.sort(names);
  if(#names > 0) then
    local prerequisite = tech.prerequisites[names[1]];
    if(ResearchTriggerTask.researchable(prerequisite)) then
      args.machine:pushSingle(ResearchTriggerTask:new{tech=names[1]});
    else
      args.machine:pushSingle(ResearchTask:new{tech=names[1]});
    end
    return;
  end

  if(not queued(force, tech)) then
    if(not force.add_research(tech)) then
      self:fail(player, "the game won't queue it");
      return;
    end
    log("Researching " .. self.tech, "INFO");
  end
  ResearchTask.queue_after(force, tech, self.after);

  local labs = ResearchTask.labs(player);
  if(#labs == 0) then
    self:fail(player, "no lab");
    return;
  end
  local due = self.due;
  self.due = nil;
  local delivery = due and due.tick == game.tick and due.delivery or self:current_delivery(player);
  if(not delivery) then
    return; -- achieved() takes it from here
  end
  if(delivery.machine) then
    self.delivery, self.feeding = delivery, true;
    self:feed(args, delivery.machine, delivery.pack, delivery.amount);
    return;
  end
  local item, short = delivery.pack, delivery.amount;
  local batch = math.min(short, BATCH);
  local have = Inventories.total_craftable_count(player, item);
  if(have < batch) then
    args.machine:pushSingle(GatherResourceTask:new{type=item, qty=batch});
    return;
  end
  local lab = labs[1];
  if(not player.can_reach_entity(lab)) then
    args.machine:pushSingle(MoveToPointTask.next_to(lab));
    return;
  end
  local inserted = lab.get_inventory(defines.inventory.lab_input).insert{name=item, count=math.min(have, short)};
  if(inserted > 0) then
    player.get_main_inventory().remove{name=item, count=inserted};
    log("Put " .. inserted .. " " .. item .. " into the lab for " .. self.tech, "INFO");
  else
    self:fail(player, "the lab takes no " .. item);
  end
end
