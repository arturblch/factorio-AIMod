--[[
  The science blueprints in a real game: tools/run-headless.ps1 -Science copies the mod, appends
  `require 'tests/science_run'` to the copy's control.lua and runs it like a scenario (headless, with the bot off).
  Not loaded by the mod itself.

  The blueprints the order builds for the packs (and the labs that take them), each as the library has it, on the
  empty lab surface, with power from an electric energy interface and what the rest of the base brings put in by the
  script: plates on the belts' first tiles, both lanes, as a furnace line's belt would (it never runs short), and
  by hand what the bot carries (copper into a red machine, the plates a column's furnaces hold). Two runs, by the packs
  the research needs, since the stages that build them have those researched and no more:
    red:   research of red packs only (R17 RedScienceAtColumn, R18 LabRow, RedScienceLine after R27)
    green: research of red and green packs (the oil-gathering stage: PackStation, PreGreenScience; and
           GreenScience, ScienceStation, which the order no longer builds)
  Lab speed and productivity bonuses are zeroed (research_all_technologies would give the first labs of a belt every
  pack), so the labs hold the pace of the first stages. A site passes when all its machines made something, its labs
  worked (a lab with one kind of pack to its machine: held a pack), and where two items share a belt each has its
  lane. The report says, per site, the stages of blueprints/orders.lua that build the blueprint (read from the order,
  not written here) and what the stage's copies make a minute at the pace measured.
]]
local Lab = require 'tests/lib/lab'

local RED, GREEN = "automation-science-pack", "logistic-science-pack"
local PACKS = { [RED] = true, [GREEN] = true }

local PHASES = {
  { name = "red", research = "physical-projectile-damage-1", ticks = 18000, sites = {
    { name = "RedScienceAtColumn west", blueprint = "RedScienceAtColumn", variant = 1, x = -38, y = -38,
      furnaces = true, hand = { [RED] = { "copper-plate" } } },
    { name = "RedScienceAtColumn east", blueprint = "RedScienceAtColumn", variant = 2, x = -18, y = -38,
      furnaces = true, hand = { [RED] = { "copper-plate" } } },
    { name = "RedScienceLine", blueprint = "RedScienceLine", x = 2, y = -38,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 6.5, y = 0.5, items = { "copper-plate", "copper-plate" } } } },
    { name = "LabRow", blueprint = "LabRow", x = 20, y = -38, east_lab = { RED } },
  } },
  { name = "green", research = "mining-productivity-1", ticks = 36000, sites = {
    { name = "PackStation", blueprint = "PackStation", x = -38, y = -38,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 1.5, y = 0.5, items = { "copper-plate", "copper-plate" } },
                { x = 13.5, y = 0.5, items = { "inserter", "transport-belt" } } },
      lanes = { { x = 7.5, y = 13.5, label = "pack belt end" } } },
    { name = "PreGreenScience", blueprint = "PreGreenScience", x = -38, y = -10,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 6.5, y = 0.5, items = { "copper-plate", "copper-plate" } } },
      lanes = { { x = 6.5, y = 21.5, label = "products exit", left = "inserter", right = "transport-belt" } } },
    { name = "ScienceStation", blueprint = "ScienceStation", x = -18, y = -38,
      feeds = { { x = 7.5, y = 0.5, items = { "inserter", "transport-belt" } } },
      hand = { [RED] = { "iron-gear-wheel", "copper-plate" }, [GREEN] = { "inserter", "transport-belt" } } },
    { name = "GreenScience", blueprint = "GreenScience", x = 2, y = -38, packs_only = true,
      feeds = { { x = 4.5, y = 0.5, items = { "inserter", "transport-belt" } } } },
  } },
}

local state = { index = 0, sites = {} }

local function say(text) log("[test] " .. text) end
local function fail(text)
  state.failed = true
  say("SCIENCE FAIL: " .. text)
end

local STATUS = {}
for name, value in pairs(defines.entity_status) do STATUS[value] = name end
local function status_name(entity)
  local s = entity.status
  return s and STATUS[s] or "nil"
end

local function fmt(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. t[k] end
  return table.concat(out, " ")
end

-- The stages of the order that build `name`: "R17 x3 (electric-mining-drill)", and the counts per stage.
local function stages_of(name)
  local found = {}
  for _, stage in ipairs(MilestoneGoalTask.stages("replay", "rocket-silo")) do
    local n = 0
    for _, list in ipairs({ stage.build or {}, stage.fill or {} }) do
      for _, b in ipairs(list) do if b == name then n = n + 1 end end
    end
    if n > 0 then found[#found + 1] = { id = stage.key, n = n, milestone = stage.milestone } end -- key: the id, or "<milestone>/<place>"
  end
  return found
end

local function build(spec)
  local surface = Lab.surface()
  local source = spec.variant and BlueprintLibrary.variants(spec.blueprint)[spec.variant] or BlueprintLibrary.get(spec.blueprint)
  if not source then fail(spec.name .. ": no such blueprint " .. spec.blueprint) return nil end
  local blueprint = source:instantiate()
  for _, building in ipairs(blueprint.buildings) do
    local args = { name = building.type, force = "player",
      position = { spec.x + building.position.x, spec.y + building.position.y }, direction = building.direction }
    if building.recipe then args.recipe = building.recipe end
    building.entity = surface.create_entity(args)
    if not building.entity then
      fail(spec.name .. ": no entity " .. building.type .. " at " .. building.position.x .. ", " .. building.position.y)
      return nil
    end
    if building.recipe and building.entity.type == "assembling-machine" and not building.entity.get_recipe() then
      building.entity.set_recipe(building.recipe)
    end
  end
  -- the furnaces of the iron column the blueprint stands against (`shared`): the column builds them, so they are
  -- not in `buildings`; the harness puts them where the blueprint says the column's are (Plan:attach checks this)
  blueprint.hosted = {}
  for _, shared in ipairs(blueprint.shared_buildings or {}) do
    local entity = surface.create_entity{ name = shared.type, force = "player",
      position = { spec.x + shared.position.x, spec.y + shared.position.y } }
    if not entity then fail(spec.name .. ": no entity " .. shared.type .. " of the column") return nil end
    blueprint.hosted[#blueprint.hosted + 1] = entity
  end
  return blueprint
end

-- an electric energy interface beside one of the blueprint's poles, wired to it
local function power(blueprint)
  local surface = Lab.surface()
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "small-electric-pole" then
      local at = building.entity.position
      for r = 2, 4 do
        for dx = -r, r do
          for dy = -r, r do
            local where = { name = "electric-energy-interface", force = "player", position = { at.x + dx, at.y + dy } }
            if surface.can_place_entity(where) then
              local source = surface.create_entity(where)
              if source.is_connected_to_electric_network() then
                source.power_production = 5000000 / 60
                return true
              end
              source.destroy()
            end
          end
        end
      end
    end
  end
  return false
end

local function make_site(spec)
  local blueprint = build(spec)
  if not blueprint then return nil end
  if not power(blueprint) then fail(spec.name .. ": no place for a power source") return nil end
  local site = { spec = spec, labs = {}, machines = {}, furnaces = {}, feeds = {} }
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "lab" then
      site.labs[#site.labs + 1] = { entity = building.entity, working = 0, samples = 0, held = 0, statuses = {} }
    elseif building.type == "assembling-machine-1" then
      site.machines[#site.machines + 1] = { entity = building.entity, recipe = building.recipe, statuses = {} }
    elseif building.type == "stone-furnace" then
      site.furnaces[#site.furnaces + 1] = building.entity
    end
  end
  for _, entity in ipairs(blueprint.hosted) do
    if entity.type == "furnace" then site.furnaces[#site.furnaces + 1] = entity end
  end
  for _, feed in ipairs(spec.feeds or {}) do
    local belt = Lab.surface().find_entity("transport-belt", { spec.x + feed.x, spec.y + feed.y })
    if belt then
      site.feeds[#site.feeds + 1] = { belt = belt, items = feed.items }
    else
      fail(spec.name .. ": no belt to feed at " .. feed.x .. ", " .. feed.y)
    end
  end
  return site
end

local function start_phase(phase)
  Lab.reset()
  state.sites = {}
  local force = game.forces.player
  force.research_all_technologies()
  local tech = force.technologies[phase.research]
  if not tech then fail("no technology " .. phase.research) return false end
  tech.researched = false
  force.add_research(phase.research)
  force.laboratory_speed_modifier = 0
  force.laboratory_productivity_bonus = 0
  say(string.format("--- phase %s: research %s, lab speed modifier %s", phase.name, phase.research, force.laboratory_speed_modifier))
  for _, spec in ipairs(phase.sites) do
    local site = make_site(spec)
    if site then state.sites[#state.sites + 1] = site end
  end
  state.start = game.tick
  return true
end

local function top_up(entity, item, count)
  local have = entity.get_item_count(item)
  if have < count then entity.insert{ name = item, count = count - have } end
end

local function feed(site)
  for _, f in ipairs(site.feeds) do
    if f.belt.valid then
      for lane = 1, 2 do
        local line = f.belt.get_transport_line(lane)
        for _ = 1, 2 do line.insert_at_back({ name = f.items[lane], count = 1 }) end
      end
    end
  end
  for _, m in ipairs(site.machines) do
    local items = site.spec.hand and site.spec.hand[m.recipe]
    if items and m.entity.valid then
      for _, item in ipairs(items) do top_up(m.entity, item, 4) end -- what the bot carries
    end
  end
  for _, furnace in ipairs(site.furnaces) do
    if furnace.valid then
      local result = furnace.get_output_inventory()
      if result.get_item_count("iron-plate") < 5 then result.insert{ name = "iron-plate", count = 5 } end
    end
  end
  if site.spec.east_lab and #site.labs > 0 then
    local east = site.labs[1].entity
    for _, lab in ipairs(site.labs) do if lab.entity.position.x > east.position.x then east = lab.entity end end
    for _, pack in ipairs(site.spec.east_lab) do top_up(east, pack, 5) end
  end
end

local function sample(site)
  for _, lab in ipairs(site.labs) do
    local s = status_name(lab.entity)
    lab.samples = lab.samples + 1
    lab.statuses[s] = (lab.statuses[s] or 0) + 1
    if s == "working" then lab.working = lab.working + 1 end
    for pack in pairs(PACKS) do lab.held = math.max(lab.held, lab.entity.get_item_count(pack)) end
  end
  for _, m in ipairs(site.machines) do
    local s = status_name(m.entity)
    m.statuses[s] = (m.statuses[s] or 0) + 1
  end
end

local function lane_contents(belt, lane)
  local out = {}
  for _, c in ipairs(belt.get_transport_line(lane).get_contents()) do out[c.name] = c.count end
  return out
end

local function finish_site(site, minutes)
  local spec = site.spec
  local stages = stages_of(spec.blueprint)
  local where = {}
  for _, s in ipairs(stages) do where[#where + 1] = string.format("%s x%d", s.id, s.n) end
  say("=== " .. spec.name .. ": stage " .. (#where > 0 and table.concat(where, ", ") or "none (not in the order)"))
  local per_pack, capacity = {}, {}
  for i, m in ipairs(site.machines) do
    local e = m.entity
    say(string.format("  machine %d %s: made %d (%.2f a minute); %s", i, m.recipe or "?", e.products_finished,
      e.products_finished / minutes, fmt(m.statuses)))
    if e.products_finished == 0 then fail(spec.name .. ": machine " .. i .. " (" .. tostring(m.recipe) .. ") made nothing") end
    if PACKS[m.recipe] then
      per_pack[m.recipe] = (per_pack[m.recipe] or 0) + e.products_finished / minutes
      -- what the machine makes with nothing in its way: the pack's own recipe at the machine's speed
      capacity[m.recipe] = (capacity[m.recipe] or 0) + 60 * e.crafting_speed / e.get_recipe().energy
    end
  end
  for i, lab in ipairs(site.labs) do
    say(string.format("  lab %d: working %d of %d samples, most packs held %d; %s", i, lab.working, lab.samples, lab.held, fmt(lab.statuses)))
    if lab.working == 0 and not (spec.packs_only and lab.held > 0) then
      fail(spec.name .. ": lab " .. i .. " never worked")
    end
  end
  -- what the copies of the stage make a minute: at the pace measured here (the labs of the site take what they take,
  -- so a machine whose lab is full waits) and at the machines' own speed
  for pack, rate in pairs(per_pack) do
    for _, s in ipairs(stages) do
      say(string.format("  stage %s: %d x %s: %.1f a minute measured, %.1f at full speed", s.id, s.n, pack,
        s.n * rate, s.n * capacity[pack]))
    end
  end
  for _, lane in ipairs(spec.lanes or {}) do
    local belt = Lab.surface().find_entity("transport-belt", { spec.x + lane.x, spec.y + lane.y })
    if not belt then
      fail(spec.name .. ": no belt at " .. lane.label)
    else
      local one, two = lane_contents(belt, 1), lane_contents(belt, 2)
      say("  " .. lane.label .. ": left lane " .. fmt(one) .. "; right lane " .. fmt(two))
      local function kinds(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
      if kinds(one) > 1 or kinds(two) > 1 then fail(spec.name .. ": " .. lane.label .. " mixes items on a lane") end
      if lane.left and (one[lane.left] == nil or kinds(one) ~= 1) then fail(spec.name .. ": " .. lane.label .. " has no " .. lane.left .. " alone on the left lane") end
      if lane.right and (two[lane.right] == nil or kinds(two) ~= 1) then fail(spec.name .. ": " .. lane.label .. " has no " .. lane.right .. " alone on the right lane") end
      if not lane.left and one[RED] and two[RED] then fail(spec.name .. ": " .. lane.label .. ": red packs on both lanes") end
    end
  end
end

script.on_event(defines.events.on_tick, function(event)
  if state.done then return end
  if state.index == 0 or (state.phase and game.tick - state.start >= state.phase.ticks) then
    if state.phase then
      local minutes = state.phase.ticks / 3600
      for _, site in ipairs(state.sites) do finish_site(site, minutes) end
    end
    state.index = state.index + 1
    state.phase = PHASES[state.index]
    if not state.phase then
      state.done = true
      if state.failed then
        script.finish_test(false)
      else
        say("COMPLETED")
        script.finish_test(true)
      end
      return
    end
    if not start_phase(state.phase) then
      state.done = true
      script.finish_test(false)
      return
    end
    return
  end
  if event.tick % 4 == 0 then
    for _, site in ipairs(state.sites) do feed(site) end
  end
  if event.tick % 60 == 0 then
    for _, site in ipairs(state.sites) do sample(site) end
  end
end)
