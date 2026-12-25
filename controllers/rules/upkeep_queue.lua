require 'controllers/rules/rule'
require 'util/logger'

local log = Logger.makeLogger("UpkeepQueue");

--[[
  UpkeepQueue: in what order the upkeep rules are asked (Rules.run; the first one with tasks gets the bot). Without it
  that is the order of Rules.LIST, whatever the labs are short of. With it:

    1. what is urgent (a rule's `urgent`: a burner about to go out, no free slot);
    2. a rule passed over: `turns` rounds went to others since it was last asked, the longest waiting first. So none
       waits for good, however much there is to do;
    3. what the labs lose before the bot comes round again: minutes until they run dry, below the minutes of a round,
       the fewest first;
    4. the rest, in the order of the list.

  The minutes come from the reading of the base (controllers/base_reading.lua, every five minutes: what only the bot
  carries, to which machines, how fast they take it, which packs it ends in), the pieces counted now. For packs: those in
  the labs. For what goes into a chest (steel, plastic, sulfur): what lies there and in the machines, and then the packs
  made already. Nothing read yet, or `read_base` off: 1, 2 and 4 only.
  A round is all the upkeep rules once: the sum of how long each one's last round took, `round` ticks at least.
  It changes the order only: what a rule does, and when it is due, stays its own.
  State, plain data: storage.upkeep_queue[player.index] = {rounds=, asked={rule = rounds then}, own={rule = rounds then},
  took={rule = ticks}, given={rule=, tick=}}.
]]
UpkeepQueue = Rule:new{name="upkeep_queue", where="Rules.run",
  does="asks first the upkeep that keeps the labs from running dry, and no upkeep rule waits for good",
  levels={turns=5, round=7200, every=30}};

local function state(player)
  storage.upkeep_queue = storage.upkeep_queue or {};
  local kept = storage.upkeep_queue[player.index];
  if(not kept) then
    kept = {rounds=0, asked={}, own={}, took={}};
    storage.upkeep_queue[player.index] = kept;
  end
  return kept;
end

-- Pieces of `item` in those of `entities` that still stand.
local function pieces(entities, item)
  local total = 0;
  for i, entity in ipairs(entities) do
    if(entity.valid) then total = total + entity.get_item_count(item); end
  end
  return total;
end

-- Minutes until the labs lose what each rule carries: {rule name = minutes}, {rule name = item}. The least of its items.
function UpkeepQueue.dry(player)
  local read = storage.base_feeds and storage.base_feeds[player.index];
  local minutes, items = {}, {};
  if(not read) then return minutes, items; end
  -- {pack = minutes of it made and not in a lab yet}, the packs the bot carries, and {pack = minutes in the labs}
  local carried, labs = {}, {};
  for i, pack in ipairs(CarryPacks.packs(player)) do
    if(read.want[pack]) then carried[pack] = StockChests.at_hand(player, pack) / read.want[pack]; end
  end
  local function in_labs(pack)
    labs[pack] = labs[pack] or pieces(read.labs, pack) / read.want[pack];
    return labs[pack];
  end
  for i, feed in ipairs(read.feeds) do
    local rule, left;
    if(feed.to == "lab") then
      if(carried[feed.item]) then rule, left = "carry_packs", in_labs(feed.item); end
    elseif(feed.chest) then
      for j, pack in ipairs(feed.packs) do
        left = math.min(left or math.huge, in_labs(pack) + (carried[pack] or 0));
      end
      if(left) then rule, left = "stock_chests", left + pieces(feed.holds, feed.item) / feed.eats; end
    end
    if(rule and left < (minutes[rule] or math.huge)) then minutes[rule], items[rule] = left, feed.item; end
  end
  return minutes, items;
end

-- Minutes the bot takes to come round: every upkeep rule's last round, one after another.
function UpkeepQueue.round(player)
  local ticks = 0;
  for name, took in pairs(state(player).took) do ticks = ticks + took; end
  return math.max(ticks, UpkeepQueue.levels.round) / 3600;
end

-- Whether `turns` rounds went to others since the rule `name` had its last one.
function UpkeepQueue.waited(player, name)
  if(not Rules.on(player, "upkeep_queue")) then return false; end
  local kept = state(player);
  return kept.rounds - (kept.own[name] or 0) >= UpkeepQueue.levels.turns;
end

-- The rules of `list` in the order to ask them now.
function UpkeepQueue.list(player, list)
  local kept, ranked = state(player), {};
  local minutes, items = UpkeepQueue.dry(player);
  local round = UpkeepQueue.round(player);
  for i, rule in ipairs(list) do
    if(rule.kind == "upkeep") then
      kept.asked[rule.name] = kept.asked[rule.name] or kept.rounds;
      local waits, left = kept.rounds - kept.asked[rule.name], minutes[rule.name];
      local entry = {rule=rule, at=i, class=4, by=i};
      if(rule.urgent and Rules.on(player, rule.name) and rule:urgent(player)) then entry.class, entry.by = 1, i;
      elseif(waits >= UpkeepQueue.levels.turns) then entry.class, entry.by = 2, -waits;
      elseif(left and left < round) then entry.class, entry.by = 3, left; end
      ranked[#ranked + 1] = entry;
    end
  end
  table.sort(ranked, function(a, b)
    if(a.class ~= b.class) then return a.class < b.class; end
    if(a.by ~= b.by) then return a.by < b.by; end
    return a.at < b.at;
  end);
  local result = {};
  for i, entry in ipairs(ranked) do result[i] = entry.rule; end
  return result, function(name)
    for i, entry in ipairs(ranked) do
      if(entry.rule.name == name) then
        if(entry.class == 2) then return "passed over " .. -entry.by .. " times"; end
        if(entry.class == 3) then
          return string.format("the labs lose %s in %.1f min, a round takes %.1f", items[name], entry.by, round);
        end
      end
    end
  end
end

-- Notes that the last round is over: how long it took.
local function over(kept)
  if(kept.given) then kept.took[kept.given.rule] = game.tick - kept.given.tick; end
  kept.given = nil;
end

-- Notes that `rule` was asked and what it gave (nil too when it does not apply now: it has nothing to wait for).
function UpkeepQueue.asked(player, rule, tasks, why)
  local kept = state(player);
  kept.asked[rule.name] = kept.rounds;
  if(not tasks or #tasks == 0) then return; end
  over(kept); -- (no round begins above another)
  kept.rounds = kept.rounds + 1;
  kept.own[rule.name] = kept.rounds;
  kept.given = {rule=rule.name, tick=game.tick};
  local reason = why and why(rule.name);
  if(reason) then log(rule.name .. " first: " .. reason, "INFO"); end
end

-- Notes how long the last round took, once none of its tasks is left on the stack.
function UpkeepQueue.tick(player, machine)
  if(game.tick % UpkeepQueue.levels.every ~= 0 or not Rules.on(player, "upkeep_queue")) then return; end
  local kept = state(player);
  if(not kept.given or kept.given.tick == game.tick) then return; end
  local entry = machine.goals;
  while(entry ~= nil) do
    if(entry.current.upkeep == true) then return; end
    entry = entry.next;
  end
  over(kept);
end
