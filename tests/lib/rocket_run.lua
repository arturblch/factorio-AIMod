--[[
  The part of tests/science_run.lua (phase "rocket") that is about the silo: parts a minute, the launch (by script, with an
  empty rocket or with a satellite in it), what counts as the win, and how the silo item is crafted (a character's hands, an
  assembling machine 2). Everything seen goes to the log as it happens.
]]
local Lab = require 'tests/lib/lab'

local RocketRun = {}
local run

local STATUS = {}
for name, value in pairs(defines.rocket_silo_status) do STATUS[value] = name end
local ENTITY_STATUS = {}
for name, value in pairs(defines.entity_status) do ENTITY_STATUS[value] = name end

local SILO_NEEDS = { ["steel-plate"] = 1000, ["concrete"] = 1000, ["processing-unit"] = 200, ["electric-engine-unit"] = 200 }

local function now() return string.format("%.2f min", (game.tick - run.start) / 3600) end
local function note(text) run.say("  [" .. now() .. "] " .. text) end

local function game_state()
  return string.format("rockets_launched %d, game.finished %s, finished_but_continuing %s", game.forces.player.rockets_launched,
    tostring(game.finished), tostring(game.finished_but_continuing))
end

function RocketRun.start(say, fail, sites)
  run = { say = say, fail = fail, start = game.tick, silos = {}, watched = {}, halves = {} }
  say("  silo_script (freeplay's win) " .. (remote.interfaces["silo_script"] and "is" or "is not") .. " in this scenario; " .. game_state())
  for _, site in ipairs(sites) do
    local spec = site.spec
    if spec.launch then
      local silo = Lab.surface().find_entities_filtered{ type = "rocket-silo", area = { { spec.x, spec.y }, { spec.x + 12, spec.y + 14 } } }[1]
      run.silos[#run.silos + 1] = { site = site, entity = silo, launch = spec.launch, parts = {} }
      note(string.format("%s: recipe %s, %s parts a rocket", spec.name, silo.get_recipe() and silo.get_recipe().name or "none",
        silo.prototype.rocket_parts_required))
    end
    run.halves[#run.halves + 1] = { site = site }
    if spec.reaches then run.watched[#run.watched + 1] = { site = site, item = spec.reaches.item, count = spec.reaches.count } end
  end
  -- the silo item: by hand, with no pipes but the iron for them, and by a machine
  local surface = Lab.surface()
  local character = surface.create_entity{ name = "character", force = "player", position = { 30, 20 } }
  note("hands: " .. #character.get_main_inventory() .. " slots")
  for item, count in pairs(SILO_NEEDS) do
    local put = character.insert{ name = item, count = count }
    if put < count then note("hands: only " .. put .. " of " .. count .. " " .. item .. " fit") end
  end
  character.insert{ name = "iron-plate", count = 100 }
  note("hands: craftable " .. character.get_craftable_count("rocket-silo") .. ", crafts queued " ..
    character.begin_crafting{ recipe = "rocket-silo", count = 1 })
  run.character = character
  local source = Lab.entity("electric-energy-interface", { 20, 10 })
  source.power_production = 5000000 / 60
  Lab.entity("small-electric-pole", { 22.5, 10.5 })
  local machine = surface.create_entity{ name = "assembling-machine-2", force = "player", position = { 25.5, 10.5 }, recipe = "rocket-silo" }
  if not machine.get_recipe() then machine.set_recipe("rocket-silo") end
  for item, count in pairs(SILO_NEEDS) do machine.insert{ name = item, count = count } end
  machine.insert{ name = "pipe", count = 100 }
  run.machine = machine
  -- what a silo with no inserters takes from the hand at once
  local bare = surface.create_entity{ name = "rocket-silo", force = "player", position = { 10.5, 20.5 } }
  for _, item in ipairs({ "processing-unit", "low-density-structure", "rocket-fuel" }) do
    note("a bare silo takes by insert() " .. bare.insert{ name = item, count = 1000 } .. " " .. item)
  end
  bare.destroy()
end

local function watch_silo(silo)
  local entity, name = silo.entity, silo.site.spec.name
  if not (entity and entity.valid) then return end
  local status = STATUS[entity.rocket_silo_status] or "?"
  local tick = game.tick - run.start
  silo.most = math.max(silo.most or 0, entity.rocket_parts)
  if not silo.first and entity.rocket_parts > 0 then silo.first = tick end
  if entity.rocket_parts > 0 and entity.rocket_parts % 25 == 0 and silo.said ~= entity.rocket_parts then
    silo.said = entity.rocket_parts
    note(string.format("%s: %d parts", name, entity.rocket_parts))
  end
  if status ~= silo.status then
    note(string.format("%s: %s -> %s (%s, parts %d)", name, silo.status or "-", status, ENTITY_STATUS[entity.status] or "nil", entity.rocket_parts))
    if silo.status == "building_rocket" and not silo.built then
      silo.built = tick
      note(string.format("%s: 100 parts in %.2f min, %.2f a minute", name, tick / 3600, 100 * 3600 / tick))
      -- (asked for too soon: what does it answer?)
      note(name .. ": launch_rocket() before the rocket is ready gives " .. tostring(entity.launch_rocket()))
    end
    silo.status = status
    if status == "rocket_ready" then silo.ready = tick end
  end
  -- a minute's wait: does it leave by itself?
  if silo.ready and not silo.ordered and tick - silo.ready == 1800 then
    note(name .. ": half a minute ready and " .. status .. ", " .. game_state())
    if silo.launch == "satellite" then
      local rocket = entity.rocket
      local pod = rocket and rocket.attached_cargo_pod
      local hold = entity.get_inventory(defines.inventory.rocket_silo_rocket)
      note(string.format("%s: rocket %s, pod %s, silo's rocket inventory %s, satellites taken %s", name, tostring(rocket and rocket.name),
        tostring(pod and pod.name), tostring(hold and #hold), tostring(hold and hold.insert{ name = "satellite", count = 1 })))
    end
    silo.ordered = tick
    note(name .. ": launch_rocket() with " .. silo.launch .. " gives " .. tostring(entity.launch_rocket()))
  end
  if silo.ordered and tick == silo.ordered + 3600 * 2 then
    note(name .. ": two minutes after the order: " .. status .. ", parts " .. entity.rocket_parts .. ", " .. game_state() ..
      ", satellites launched " .. game.forces.player.get_item_launched("satellite"))
  end
end

function RocketRun.tick(tick)
  for _, silo in ipairs(run.silos) do watch_silo(silo) end
  for _, watch in ipairs(run.watched) do
    if not watch.done and tick % 60 == 0 then
      local spec, n = watch.site.spec, 0
      for _, chest in ipairs(Lab.surface().find_entities_filtered{ type = "container", area = { { spec.x, spec.y }, { spec.x + 10, spec.y + 10 } } }) do
        n = n + chest.get_item_count(watch.item)
      end
      if n >= watch.count then
        watch.done = true
        note(string.format("%s: %d %s in the chest, %.1f a minute", spec.name, n, watch.item, n * 3600 / tick))
      end
    end
  end
  -- (the pace after the warm up: from minute 5 to 15)
  if tick == 18000 or tick == 54000 then
    for _, half in ipairs(run.halves) do
      local total = {}
      for item, n in pairs(half.site.drained) do total[item] = n end
      local made = {}
      for _, m in ipairs(half.site.machines) do made[m.recipe] = (made[m.recipe] or 0) + m.entity.products_finished end
      if tick == 18000 then
        half.drained, half.made = total, made
      else
        for item, n in pairs(total) do note(string.format("%s: minutes 5-15, left by belt %s %.2f a minute", half.site.spec.name, item, (n - (half.drained[item] or 0)) / 10)) end
        for recipe, n in pairs(made) do note(string.format("%s: minutes 5-15, crafts of %s %.2f a minute", half.site.spec.name, recipe, (n - (half.made[recipe] or 0)) / 10)) end
      end
    end
  end
  if run.character and run.character.valid and run.character.get_item_count("rocket-silo") > 0 then
    note("hands: the silo is made")
    run.character.destroy()
    run.character = nil
  end
  if run.machine and run.machine.valid and run.machine.products_finished > 0 then
    note("assembling-machine-2: the silo is made")
    run.machine = nil
  end
end

for _, name in ipairs({ "on_rocket_launch_ordered", "on_rocket_launched", "on_cargo_pod_finished_ascending" }) do
  if defines.events[name] then
    script.on_event(defines.events[name], function(event)
      if not run then return end
      local cargo = event.rocket and event.rocket.valid and event.rocket.attached_cargo_pod
      note("event " .. name .. (event.rocket_silo and event.rocket_silo.valid and " at " .. event.rocket_silo.gps_tag or "") ..
        (cargo and cargo.valid and ", a pod" or "") .. ": " .. game_state())
    end)
  end
end

return RocketRun
