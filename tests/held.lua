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
     bot was carrying that ingredient then (made, but not delivered).
  The state is plain data, kept in storage by the test.
]]
require 'util/ratios'

local Held = {}

local CARRIED = 10 -- of an ingredient in the inventory: the bot had a delivery on it

local status_names = {}
for name, value in pairs(defines.entity_status) do status_names[value] = name end

-- The leg that starts at `tick`; `made_at` {pack = count made by then}.
function Held.new(tick, made_at)
  return {from=tick, made_at=made_at or {}, samples=0, labs=0, lab_samples=0, lab_status={}, packs={}}
end

-- The names of the science packs a lab takes.
function Held.pack_names()
  return prototypes.entity["lab"].lab_inputs
end

-- What stands now: the labs' statuses, and the machines making science packs
-- as {pack=, status=, rate= (packs a second at full work), lacks={{name=, carried=}}}.
function Held.read(player)
  local inventory = player.character and player.get_main_inventory()
  local labs, machines, is_pack = {}, {}, {}
  for i, name in ipairs(Held.pack_names()) do is_pack[name] = true end
  for i, lab in ipairs(player.surface.find_entities_filtered{type="lab", force=player.force}) do
    labs[#labs + 1] = status_names[lab.status] or "?"
  end
  for i, machine in ipairs(player.surface.find_entities_filtered{type="assembling-machine", force=player.force}) do
    local recipe = machine.get_recipe()
    for j, product in ipairs(recipe and recipe.products or {}) do
      if is_pack[product.name] then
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
        machines[#machines + 1] = {pack=product.name, status=status, lacks=lacks,
          rate=Ratios.makes(machine.name, recipe.name, product.name)}
      end
    end
  end
  return labs, machines
end

-- Adds one sample worth `seconds` to the leg.
function Held.sample(state, labs, machines, seconds)
  state.samples = state.samples + 1
  state.labs = #labs
  for i, status in ipairs(labs) do
    state.lab_samples = state.lab_samples + 1
    state.lab_status[status] = (state.lab_status[status] or 0) + 1
  end
  for name, pack in pairs(state.packs) do pack.machines, pack.rate = 0, 0 end
  for i, machine in ipairs(machines) do
    local pack = state.packs[machine.pack]
    if not pack then
      pack = {samples=0, could=0, machines=0, rate=0, status={}, lacks={}, carried={}}
      state.packs[machine.pack] = pack
    end
    pack.samples = pack.samples + 1
    pack.could = pack.could + machine.rate * seconds
    pack.machines, pack.rate = pack.machines + 1, pack.rate + machine.rate
    if #machine.lacks == 0 then
      pack.status[machine.status] = (pack.status[machine.status] or 0) + 1
    end
    for j, lack in ipairs(machine.lacks) do
      pack.lacks[lack.name] = (pack.lacks[lack.name] or 0) + 1
      if lack.carried then pack.carried[lack.name] = (pack.carried[lack.name] or 0) + 1 end
    end
  end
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
      local counts = {}
      for status, n in pairs(pack.status) do counts[status] = n end
      for ingredient, n in pairs(pack.lacks) do counts["lacks " .. ingredient] = n end
      local parts = {}
      for j, what in ipairs(sorted(counts)) do
        local share = percent(counts[what], pack.samples)
        local ingredient = what:match("^lacks (.+)$")
        if share > 0 then
          parts[#parts + 1] = what .. " " .. share .. "%" .. (ingredient and
            (" (bot had it " .. percent(pack.carried[ingredient] or 0, pack.lacks[ingredient]) .. "% of that)") or "")
        end
      end
      lines[#lines + 1] = string.format("held   %s: needs %d, made %d of %d the machines could (%d now): %s", name,
        needs.packs[name], made[name] or 0, math.floor(pack.could + 0.5), pack.machines, table.concat(parts, ", "))
    end
  end
  return lines
end

return Held
