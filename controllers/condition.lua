require 'controllers/milestone'

--[[
  Condition: a statement about the game that is true or not, the one way a stage
  says what it has to wait for, whatever its action is (build, research,
  hand-craft). Plain data, kept in storage with the stage that holds it:
    {iron = 7, labs = 1}                 buildings that stand, as Milestone.standing counts them
    {researched = {"automation"}}        technologies researched
    {items = {["iron-plate"] = 20}}      items in the main inventory
    {stages = {"R17"}}                   stages (their keys) that are through
    {made = {["engine-unit"] = 1}}       items made so far, by machine or hand: the block that makes them works
  A condition holds when every part of it does; an empty one always does.
]]
Condition = {};

local PARTS = {"researched", "items", "stages", "made"};

local function is_part(key)
  for i, part in ipairs(PARTS) do
    if(part == key) then return true; end
  end
  return false;
end

-- The parts of `condition` that don't hold yet, as text ("iron 3/7", "stage R17"),
-- in a stable order; `through` is {stage key = true}.
function Condition.missing(player, condition, through)
  local lacking = {};
  local standing;
  for i, key in ipairs(Milestone.KEYS) do
    if(condition[key]) then
      standing = standing or Milestone.standing(player);
      if(standing[key] < condition[key]) then
        lacking[#lacking + 1] = key .. " " .. math.floor(standing[key]) .. "/" .. condition[key];
      end
    end
  end
  for i, tech in ipairs(condition.researched or {}) do
    if(not player.force.technologies[tech].researched) then
      lacking[#lacking + 1] = "research " .. tech;
    end
  end
  local names = {};
  for name in pairs(condition.items or {}) do names[#names + 1] = name; end
  table.sort(names);
  for i, name in ipairs(names) do
    local have = player.get_main_inventory().get_item_count(name);
    if(have < condition.items[name]) then
      lacking[#lacking + 1] = name .. " " .. have .. "/" .. condition.items[name];
    end
  end
  for i, id in ipairs(condition.stages or {}) do
    if(not (through or {})[id]) then
      lacking[#lacking + 1] = "stage " .. id;
    end
  end
  local made = {};
  for name in pairs(condition.made or {}) do made[#made + 1] = name; end
  table.sort(made);
  for i, name in ipairs(made) do
    local count = player.force.get_item_production_statistics(player.surface).get_input_count(name);
    if(count < condition.made[name]) then
      lacking[#lacking + 1] = "made " .. name .. " " .. math.floor(count) .. "/" .. condition.made[name];
    end
  end
  return lacking;
end

-- Whether `condition` (nil: none) holds for `player`.
function Condition.holds(player, condition, through)
  if(not condition) then
    return true;
  end
  return #Condition.missing(player, condition, through) == 0;
end

-- Whether `key` is a key a condition understands.
function Condition.knows(key)
  if(is_part(key)) then return true; end
  for i, k in ipairs(Milestone.KEYS) do
    if(k == key) then return true; end
  end
  return false;
end

return Condition;
