--[[
  Milestone: one technology that has to be researched, one entry of the list
  the player is to see (a speedrun's splits). Reached or not, and nothing
  else decides it: never summed or averaged, and no time of its own - how fast
  comes after whether. What it shows beside, until it is reached, are its
  indicators: how much of its research is done and how much of what the replay
  had built by then (blueprints/milestones.lua, `need`) stands.

  Milestones are the replay's data and the game's research state: nothing of
  them is kept in `storage` but the tick each was reached, which the splits
  panel shows (controllers/splits_gui.lua) and nothing decides by.

   - tech: the technology that makes it reached
   - research: the technologies researched for it since the milestone before
   - need: the buildings that stand by then, {key = count} (Milestone.KEYS)
]]
Milestone = {};
Milestone.__index = Milestone;

-- The keys of `need`, in the order they are told.
Milestone.KEYS = {"iron", "copper", "coal", "stone", "furnaces", "labs", "red", "green", "power"};

local ORES = {["iron-ore"]="iron", ["copper-ore"]="copper", coal="coal", stone="stone"};
local PACK_MACHINES = {["automation-science-pack"]="red", ["logistic-science-pack"]="green"};

local list, by_tech = {}, {};
for i, data in ipairs(require 'blueprints/milestones') do
  local milestone = setmetatable({tech=data.tech, research=data.research, need=data.need,
    minute=data.minute, blocks=data.blocks}, Milestone);
  list[i] = milestone;
  by_tech[milestone.tech] = milestone;
end

-- Every milestone, in the replay's sequence.
function Milestone.list()
  return list;
end

-- The milestone of technology `tech`, or nil.
function Milestone.get(tech)
  return by_tech[tech];
end

-- The milestones up to `tech`, itself included (all when it names none).
function Milestone.upto(tech)
  local result = {};
  for i, milestone in ipairs(list) do
    result[#result + 1] = milestone;
    if(milestone.tech == tech) then break; end
  end
  return result;
end

-- Whether the technology of the milestone is researched by `force`.
function Milestone:reached(force)
  return force.technologies[self.tech].researched;
end

--[[
  Buildings of ours that stand, as `need` counts them: burner drills by the
  ore under them and stone furnaces (the bot's hand-smelting ones left out),
  labs, science assembling machines and the power of the steam engines in kW.
  {key = count}
]]
function Milestone.standing(player)
  local standing, by_hand = {}, {};
  for i, key in ipairs(Milestone.KEYS) do standing[key] = 0; end
  for i, furnace in pairs(storage.hand_furnaces and storage.hand_furnaces[player.index] or {}) do
    if(furnace.valid) then by_hand[furnace.unit_number] = true; end
  end
  for i, e in pairs(player.surface.find_entities_filtered{force=player.force,
      name={"burner-mining-drill", "stone-furnace"}}) do
    local key = "furnaces";
    if(e.type == "mining-drill") then
      local ore = player.surface.find_entities_filtered{area=e.bounding_box, type="resource", limit=1}[1];
      key = ore and ORES[ore.name];
    end
    if(key and not by_hand[e.unit_number]) then standing[key] = standing[key] + 1; end
  end
  for i, e in pairs(player.surface.find_entities_filtered{force=player.force,
      type={"lab", "assembling-machine", "generator"}}) do
    if(e.type == "lab") then
      standing.labs = standing.labs + 1;
    elseif(e.type == "generator") then
      standing.power = standing.power + e.prototype.get_max_power_output() * 60 / 1000;
    else
      local recipe = e.get_recipe();
      local key = recipe and PACK_MACHINES[recipe.name];
      if(key) then standing[key] = standing[key] + 1; end
    end
  end
  return standing;
end

--[[
  The buildings of the blueprints `names` (a list, repeats count), counted as
  `need` counts them: {key = count}, power in kW. Every lab of its blueprints
  counts, though a science blueprint built on a lab of ours leaves its own out.
]]
function Milestone.counts(names)
  local counts = {};
  for i, key in ipairs(Milestone.KEYS) do counts[key] = 0; end
  local function add(key, count)
    counts[key] = counts[key] + count;
  end
  for i, name in ipairs(names) do
    local blueprint = BlueprintLibrary.get(name);
    for j, building in ipairs(blueprint.buildings) do
      local prototype = prototypes.entity[building.type];
      if(building.type == "burner-mining-drill") then
        add(ORES[building.resource or blueprint.resource], 1);
      elseif(building.type == "stone-furnace") then
        add("furnaces", 1);
      elseif(prototype.type == "lab") then
        add("labs", 1);
      elseif(building.recipe and PACK_MACHINES[building.recipe]) then
        add(PACK_MACHINES[building.recipe], 1);
      elseif(prototype.type == "generator") then
        add("power", prototype.get_max_power_output() * 60 / 1000);
      end
    end
  end
  return counts;
end

-- How far the milestone is: {{name=, have=, need=}, ...}, the research first,
-- then the buildings of `need` that stand.
function Milestone:indicators(player)
  local done = 0;
  for i, tech in ipairs(self.research) do
    if(player.force.technologies[tech].researched) then done = done + 1; end
  end
  local result = {{name="research", have=done, need=#self.research}};
  local standing = Milestone.standing(player);
  for i, key in ipairs(Milestone.KEYS) do
    if(self.need[key]) then
      result[#result + 1] = {name=key, have=math.floor(standing[key]), need=self.need[key]};
    end
  end
  return result;
end

-- The indicators as text: "research 3/4 iron 12/17 ...".
function Milestone:describe(player)
  local parts = {};
  for i, indicator in ipairs(self:indicators(player)) do
    parts[#parts + 1] = indicator.name .. " " .. indicator.have .. "/" .. indicator.need;
  end
  return table.concat(parts, " ");
end
