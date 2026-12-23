--[[
  Held: what held each milestone of a run (tests/scenario_test.lua prints it,
  run-headless.ps1 shows it). A milestone is research; research waits on the
  labs, the labs on their packs, a pack on its machines, a machine on its
  ingredients. Sampled once a second over the leg since the milestone before:
   - how long the leg took against how long its research alone would, with
     the labs and science machines standing at its end;
   - what share of the time the labs worked, and what else they were at;
   - per science pack: how many its machines made of what they could, and what
     share of the time they worked or lacked an ingredient - and how often the
     bot was carrying that ingredient then (made, but not delivered);
   - the same for each item the other assemblers make (gears, circuits,
     inserters, belts), to see where a pack's chain stops.
  The state is plain data, kept in storage by the test.
]]
require 'util/ratios'

local Held = {}

local CARRIED = 10 -- of an ingredient in the inventory: the bot had a delivery on it

local status_names = {}
for name, value in pairs(defines.entity_status) do status_names[value] = name end

-- The leg that starts at `tick`; `made_at` {pack = count made by then}.
function Held.new(tick, made_at)
  return {from=tick, made_at=made_at or {}, samples=0, labs=0, lab_samples=0, lab_status={}, packs={}, parts={}}
end

-- The names of the science packs a lab takes.
function Held.pack_names()
  return prototypes.entity["lab"].lab_inputs
end

-- What stands now: the labs' statuses, the machines making science packs as
-- {pack= (the item made), status=, rate= (a second at full work), lacks={{name=, carried=}}},
-- and those making other items, the same.
function Held.read(player)
  local inventory = player.character and player.get_main_inventory()
  local labs, machines, parts, is_pack = {}, {}, {}, {}
  for i, name in ipairs(Held.pack_names()) do is_pack[name] = true end
  for i, lab in ipairs(player.surface.find_entities_filtered{type="lab", force=player.force}) do
    labs[#labs + 1] = status_names[lab.status] or "?"
  end
  for i, machine in ipairs(player.surface.find_entities_filtered{type="assembling-machine", force=player.force}) do
    local recipe = machine.get_recipe()
    for j, product in ipairs(recipe and recipe.products or {}) do
      if product.type == "item" then
        local status = status_names[machine.status] or "?"
        local lacks = {}
        if status == "item_ingredient_shortage" then
          local input = machine.get_inventory(defines.inventory.crafter_input)
          for k, ingredient in ipairs(recipe.ingredients) do
            if ingredient.type == "item" and input.get_item_count(ingredient.name) < ingredient.amount then
              lacks[#lacks + 1] = {name=ingredient.name,
                carried=inventory ~= nil and inventory.get_item_count(ingredient.name) >= CARRIED}
            end
          end
        end
        local list = is_pack[product.name] and machines or parts
        list[#list + 1] = {pack=product.name, status=status, lacks=lacks,
          rate=Ratios.makes(machine.name, recipe.name, product.name)}
      end
    end
  end
  return labs, machines, parts
end

local function add(into, machines, seconds)
  for name, entry in pairs(into) do entry.machines, entry.rate = 0, 0 end
  for i, machine in ipairs(machines) do
    local entry = into[machine.pack]
    if not entry then
      entry = {samples=0, could=0, machines=0, rate=0, status={}, lacks={}, carried={}}
      into[machine.pack] = entry
    end
    entry.samples = entry.samples + seconds
    entry.could = entry.could + machine.rate * seconds
    entry.machines, entry.rate = entry.machines + 1, entry.rate + machine.rate
    if #machine.lacks == 0 then
      entry.status[machine.status] = (entry.status[machine.status] or 0) + seconds
    end
    for j, lack in ipairs(machine.lacks) do
      entry.lacks[lack.name] = (entry.lacks[lack.name] or 0) + seconds
      if lack.carried then entry.carried[lack.name] = (entry.carried[lack.name] or 0) + seconds end
    end
  end
end

-- Adds one sample worth `seconds` to the leg: the shares are of time, whatever
-- the pace of sampling.
function Held.sample(state, labs, machines, seconds, parts)
  state.samples = state.samples + seconds
  state.labs = #labs
  for i, status in ipairs(labs) do
    state.lab_samples = state.lab_samples + seconds
    state.lab_status[status] = (state.lab_status[status] or 0) + seconds
  end
  add(state.packs, machines, seconds)
  add(state.parts, parts or {}, seconds)
end

-- What the researches `names` cost: {packs={pack = count}, lab_seconds=} (a
-- lab of speed 1; a technology a trigger gives costs none).
function Held.needs(names)
  local needs = {packs={}, lab_seconds=0}
  for i, name in ipairs(names) do
    local tech = prototypes.technology[name]
    if not tech.research_trigger then
      for j, ingredient in ipairs(tech.research_unit_ingredients) do
        needs.packs[ingredient.name] = (needs.packs[ingredient.name] or 0) + tech.research_unit_count * ingredient.amount
      end
      needs.lab_seconds = needs.lab_seconds + tech.research_unit_count * tech.research_unit_energy / 60
    end
  end
  return needs
end

local function percent(part, whole)
  return math.floor(100 * part / whole + 0.5)
end

local function sorted(counts)
  local names = {}
  for name in pairs(counts) do names[#names + 1] = name end
  table.sort(names, function(a, b)
    if counts[a] ~= counts[b] then return counts[a] > counts[b] end
    return a < b
  end)
  return names
end

-- What the machines of one entry were at: "working 40%, lacks iron-plate 59% (bot had it 15% of that)".
local function doing(entry)
  local counts = {}
  for status, n in pairs(entry.status) do counts[status] = n end
  for ingredient, n in pairs(entry.lacks) do counts["lacks " .. ingredient] = n end
  local parts = {}
  for j, what in ipairs(sorted(counts)) do
    local share = percent(counts[what], entry.samples)
    local ingredient = what:match("^lacks (.+)$")
    if share > 0 then
      parts[#parts + 1] = what .. " " .. share .. "%" .. (ingredient and
        (" (bot had it " .. percent(entry.carried[ingredient] or 0, entry.lacks[ingredient]) .. "% of that)") or "")
    end
  end
  return table.concat(parts, ", ")
end

local function sorted_keys(t)
  local names = {}
  for name in pairs(t or {}) do names[#names + 1] = name end
  table.sort(names)
  return names
end

-- Blueprints that stand and whose machines (furnaces too) have made nothing since they were built: {name = count}.
function Held.idle(blueprints)
  local idle = {}
  for i, blueprint in ipairs(blueprints) do
    local machines, made = 0, 0
    for j, building in ipairs(blueprint.buildings) do
      local entity = building.entity
      if entity and entity.valid and (entity.type == "assembling-machine" or entity.type == "furnace") then
        machines, made = machines + 1, made + entity.products_finished
      end
    end
    if machines > 0 and made == 0 then idle[blueprint.name] = (idle[blueprint.name] or 0) + 1 end
  end
  return idle
end

-- The report of the leg towards `tech`, as lines starting "held ". `needs`
-- from Held.needs; `made` {pack = count made during the leg}.
function Held.lines(state, tech, tick, reached, needs, made)
  local took = (tick - state.from) / 3600
  local alone = state.labs > 0 and needs.lab_seconds / state.labs / 60 or nil
  local packs = sorted(needs.packs)
  for i, name in ipairs(packs) do
    local pack = state.packs[name]
    local minutes = pack and pack.rate > 0 and needs.packs[name] / pack.rate / 60 or nil
    if not minutes then alone = nil break end
    if alone then alone = math.max(alone, minutes) end
  end
  local labs = {}
  for i, status in ipairs(sorted(state.lab_status)) do
    local share = percent(state.lab_status[status], state.lab_samples)
    if share > 0 then labs[#labs + 1] = status .. " " .. share .. "%" end
  end
  local lines = {string.format("held %s: %s %.1f min, its research alone %s; labs (%d)%s%s", tech,
    reached and "took" or "not reached after", took,
    -- n/a: a pack no machine makes, or no lab
    alone and string.format("%.1f min", alone) or "n/a",
    state.labs, #labs > 0 and ": " or "", table.concat(labs, ", "))}
  for i, name in ipairs(packs) do
    local pack = state.packs[name]
    if not pack then
      lines[#lines + 1] = string.format("held   %s: needs %d, no machine makes it (made %d)", name, needs.packs[name], made[name] or 0)
    else
      lines[#lines + 1] = string.format("held   %s: needs %d, made %d of %d the machines could (%d now): %s", name,
        needs.packs[name], made[name] or 0, math.floor(pack.could + 0.5), pack.machines, doing(pack))
    end
  end
  for i, name in ipairs(sorted_keys(state.parts)) do
    local part = state.parts[name]
    lines[#lines + 1] = string.format("held   %s (made on the way, %d now): %s", name, part.machines, doing(part))
  end
  return lines
end

return Held
