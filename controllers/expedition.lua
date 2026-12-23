require 'util'
require 'util/logger'
require 'util/inventories'

local log = Logger.makeLogger("Expedition");

--[[
  Expedition: a stage with `expedition` in blueprints/orders.lua (the rest of the pumpjacks, `wells`) is carried out
  in one trip. A far blueprint on its own cost a trip each: the bot made the next pumpjack from copper it fetched on
  the base, went round the base fuelling and taking coal, walked 300-400 tiles, laid pipes and poles from what it
  crafted there and came back for the copper (seed 4, 2026-12-17: two pumpjacks in 41 minutes, 25 of them on the base).
  So:
   - Before it leaves, the stage gathers the stock (StageTask:stock): every building of the entries not started
     (a pumpjack and its pole) and the extra items the stage names (`expedition.items`: pipes, underground pipes,
     poles, plates for what is crafted on the way), each asked for once, with a time limit (PATIENCE).
   - While the character is away from the base (further than FAR from the origin), the upkeep rules that are not
     `field` rules wait (Rules.run): no refuel rounds, stash, coal collecting. The wire_poles, connect_belts and
     connect_pipes rules lay what the pumpjacks need. An urgent upkeep (a burner about to go out, Preempt) still
     interrupts: that is the way back when the base needs it.
  With `expedition.needed` = a fluid (`wells`, crude oil) the stage's blueprints are its wells, and only as many are
  built as what stands takes, or `expedition.rate` a second if that is less (Expedition.supply): 12 of them gave 235 crude a second against the 60 the three
  refineries take, and held the stages after for 52 minutes (seed 4, 2026-12-20).
  The stage tells which stage is running (`Expedition.set`), so the flag is the running stage's and nothing stays
  set when another stage follows.
]]
Expedition = {};

Expedition.FAR = 150;            -- tiles from the origin: further is away from the base
Expedition.PATIENCE = 15 * 3600; -- ticks the stock may take
Expedition.PIPE_WAIT = 5 * 3600; -- ticks a well is waited for to be piped before it counts as giving nothing
Expedition.WELL = 10;            -- what a well is taken to give a second while none of ours does (a 100 % one)

-- What the well under `drill` gives a second.
local function output(drill)
  local well = drill.surface.find_entities_filtered{position=drill.position, type="resource"}[1];
  if(not well) then return 0; end
  local prototype = well.prototype;
  local mineable = prototype.mineable_properties;
  return drill.prototype.mining_speed / mineable.mining_time * mineable.products[1].amount *
    well.amount / prototype.normal_resource_amount;
end

-- "in" the port, "laying" (ConnectPipes is yet to lay its line, or is at it) or "out" (no way, or the line broke).
local function line_of(player, drill, tank)
  if(not tank or not Rules.on(player, "connect_pipes") or ConnectPipes.joined(drill, tank)) then return "in"; end
  local id = drill.unit_number;
  local state = storage.pipes_laid and storage.pipes_laid[id];
  if(state and (state.again or (storage.pipes_broke and storage.pipes_broke[id]))) then return "out"; end
  return "laying";
end

-- Of `fluid`, a second: what our wells in the port give, what those still being piped will, what our machines take;
-- and how many wells the first two are.
function Expedition.flow(player, fluid)
  local tank = ConnectPipes.tank(player, fluid);
  local flow = {gives=0, laying=0, takes=0, wells=0};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    if(blueprint.resource == fluid or blueprint.fluid_in == fluid) then
      for j, building in ipairs(blueprint.buildings) do
        local entity = building.entity;
        if(entity and entity.valid and entity.type == "mining-drill") then
          local line = line_of(player, entity, tank);
          if(line ~= "out") then
            local key = line == "in" and "gives" or "laying";
            flow[key] = flow[key] + output(entity);
            flow.wells = flow.wells + 1;
          end
        elseif(entity and entity.valid and entity.type == "assembling-machine") then
          local recipe = entity.get_recipe();
          for k, ingredient in ipairs(recipe and recipe.ingredients or {}) do
            if(ingredient.name == fluid) then
              flow.takes = flow.takes + ingredient.amount / recipe.energy * entity.crafting_speed;
            end
          end
        end
      end
    end
  end
  return flow;
end

-- How many more wells `flow` asks for, taking the next ones to give what ours do on average.
function Expedition.short(flow)
  local lacking = flow.takes - flow.gives - flow.laying;
  if(lacking <= 0) then return 0; end
  return math.ceil(lacking / (flow.wells > 0 and (flow.gives + flow.laying) / flow.wells or Expedition.WELL));
end

-- For `stage` (a StageTask with `expedition.needed`): "more" (build the next well), "wait" (there are enough once
-- the lines being laid are) or "enough" (the rest of its entries are marked taken: the stage is through).
function Expedition.supply(player, stage)
  local flow = Expedition.flow(player, stage.expedition.needed);
  -- (what the plan takes of it, where it says: the refineries could take more)
  flow.takes = math.min(flow.takes, stage.expedition.rate or flow.takes);
  stage.stock_wells = Expedition.short(flow);
  if(stage.stock_wells > 0) then
    stage.piped_until = nil;
    return "more";
  end
  if(flow.gives < flow.takes) then
    stage.piped_until = stage.piped_until or (game.tick + Expedition.PIPE_WAIT);
    if(game.tick < stage.piped_until) then return "wait"; end
    -- (laid for too long: on to another well)
    stage.stock_wells = 1;
    return "more";
  end
  for i = 1, #stage.build do stage.taken[i] = true; end
  log(string.format("Stage %s has enough %s: %.1f a second given, %.1f taken", stage.id or "own",
    stage.expedition.needed, flow.gives, flow.takes), "INFO");
  return "enough";
end

-- Marks `key` (the running expedition stage) for `player`, or nothing with nil.
function Expedition.set(player, key)
  storage.expedition = storage.expedition or {};
  storage.expedition[player.index] = key;
end

-- Whether an expedition stage is the one running.
function Expedition.active(player)
  return storage.expedition ~= nil and storage.expedition[player.index] ~= nil;
end

-- Whether it is running and the character is away from the base: the non-field upkeep waits.
function Expedition.away(player)
  if(not Expedition.active(player)) then return false; end
  local position = player.position;
  return position.x * position.x + position.y * position.y > Expedition.FAR * Expedition.FAR;
end

-- What the stage is to carry: [{name=, count=}] in name order. The buildings of the entries of `build` not in `taken`
-- ({index = true}) and not given up on (`given_up(name)`), the first `most` of them (nil: all), plus `items`
-- ({name = count}, what is wanted besides).
function Expedition.wanted(build, taken, given_up, items, most)
  local counts, entries = {}, 0;
  for i, name in ipairs(build) do
    if(not (taken and taken[i]) and not given_up(name) and not (most and entries >= most)) then
      entries = entries + 1;
      local blueprint = BlueprintLibrary.get(name);
      for j, building in ipairs(blueprint and blueprint.buildings or {}) do
        counts[building.type] = (counts[building.type] or 0) + 1;
      end
    end
  end
  for name, count in pairs(items or {}) do
    counts[name] = (counts[name] or 0) + count;
  end
  local names = {};
  for name in pairs(counts) do names[#names + 1] = name; end
  -- (the plates last: what is crafted before takes some, and the stock of plates is what is left to craft with)
  table.sort(names, function(a, b)
    local pa, pb = a:match("%-plate$") ~= nil, b:match("%-plate$") ~= nil;
    if(pa ~= pb) then return pb; end
    return a < b; -- the same order on every run
  end);
  local result = {};
  for i, name in ipairs(names) do result[i] = {name=name, count=counts[name]}; end
  return result;
end

-- The first of `wanted` the inventory holds too little of, has room for, and `asked` ({name = true}) does not have yet:
-- {name=, count=}, or nil.
function Expedition.lacking(player, wanted, asked)
  for i, want in ipairs(wanted) do
    local have = Inventories.total_craftable_count(player, want.name);
    if(not (asked and asked[want.name]) and have < want.count and
        Inventories.spare_room(player, want.name, 4) >= want.count - have) then
      return want;
    end
  end
  return nil;
end

-- The stock of `stage` (a StageTask with `expedition`): the task that gets the next thing, or nil once it all is
-- carried or the time is up (`stage.stocked`). Each item is asked for once: an item nothing gives is not waited for.
function Expedition.stock(player, stage)
  if(stage.stocked) then return nil; end
  stage.stock_until = stage.stock_until or (game.tick + Expedition.PATIENCE);
  stage.stock_asked = stage.stock_asked or {};
  local want;
  if(game.tick < stage.stock_until) then
    want = Expedition.lacking(player, Expedition.wanted(stage.build, stage.taken, function(name)
      return MilestoneGoalTask.given_up(player, name);
    end, stage.expedition.items, stage.stock_wells), stage.stock_asked);
  end
  if(want) then
    stage.stock_asked[want.name] = true;
    -- (optional: nothing known to give the item is no reason to wait for it)
    return GatherResourceTask:new{type=want.name, qty=want.count, optional=true};
  end
  stage.stocked = true;
  log("Stage " .. (stage.id or "own") .. " leaves with its stock at " .. string.format("%.1f", game.tick / 3600) ..
    " min" .. (game.tick >= stage.stock_until and " (time is up)" or ""), "INFO");
  return nil;
end
