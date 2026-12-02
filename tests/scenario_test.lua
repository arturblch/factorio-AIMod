--[[
  End-to-end test with a real player. Not loaded by the mod itself:
  tools/run-headless.ps1 copies the mod to a temp folder, appends
  `require 'tests/scenario_test'` to the copy's control.lua and starts
  Factorio with `--test-scenario AIMod/AIPlay` (headless, with a player).

  The mod's own handlers run unchanged; this file only wraps on_tick to play
  one scenario (tests/scenarios.lua): the bot follows its build order towards the
  scenario's goal and the run ends when the goal is reached (passes), the time
  limit is up (fails, but for an endless scenario), or the bot stalls. It also
  fails if the bot gave up on something, the character died, or storage
  couldn't be saved.

  Saving isn't possible in test mode, so instead of a save/load round trip
  every snapshot audits storage: tables with an unregistered metatable would
  come back from a save without their methods, functions can't be saved.

  Everything goes to the Factorio log with a "[test]" tag.
]]

require 'util/stage_check'

local SCENARIOS = require 'tests/scenarios'
local SNAPSHOT_EVERY = 1800 -- ticks (30 s of game time)
local MAX_TRANSITION_LINES = 400

local class_names = {}
for name, class in pairs(AIMod.classes) do class_names[class] = name end
local status_names = {}
for name, value in pairs(defines.entity_status) do status_names[value] = name end

local function goal_name(goal)
  if goal.toString then return goal:toString() end
  return class_names[getmetatable(goal)] or "?"
end

local function describe_stack(machine)
  local names, g = {}, machine and machine.goals
  while g do
    names[#names + 1] = class_names[getmetatable(g.current)] or "?"
    g = g.next
  end
  return table.concat(names, " < ")
end

local function pos(p) return string.format("(%.1f, %.1f)", p.x, p.y) end

local function contents(inv)
  local parts = {}
  for _, item in pairs(inv.get_contents()) do parts[#parts + 1] = item.name .. "=" .. item.count end
  table.sort(parts)
  return table.concat(parts, " ")
end

-- Problems that would break saving/loading storage, as "storage.path: what".
local function audit_storage()
  local problems, seen = {}, {}
  local function visit(value, path)
    if #problems >= 5 then return end
    if type(value) == "function" then
      problems[#problems + 1] = path .. ": function (can't be saved)"
    elseif type(value) == "table" and not seen[value] then
      seen[value] = true
      local mt = getmetatable(value)
      if mt and not class_names[mt] then
        problems[#problems + 1] = path .. ": metatable not registered with script.register_metatable"
      end
      for k, v in pairs(value) do visit(v, path .. "." .. tostring(k)) end
    end
  end
  visit(storage, "storage")
  return problems
end

local function check_storage(tick)
  local problems = audit_storage()
  if #problems == 0 then return true end
  for _, problem in pairs(problems) do log("[test] STORAGE PROBLEM at t=" .. tick .. ": " .. problem) end
  script.finish_test(false)
  return false
end

local function snapshot(tick, player, machine)
  local inv = player.character and player.get_main_inventory()
  log("[test] t=" .. tick .. " pos=" .. pos(player.position) ..
    " inv={" .. (inv and contents(inv) or "no character") .. "}" ..
    " stack=[" .. describe_stack(machine) .. "]" ..
    " transitions=" .. (storage.test.transitions or 0))
  -- what's around: helps to tell why the bot doesn't move
  local around = {}
  for _, e in pairs(player.surface.find_entities_filtered{position = player.position, radius = 2.5}) do
    if e.type ~= "resource" and e.type ~= "character" then around[#around + 1] = e.type .. ":" .. e.name end
  end
  local tiles = {}
  for _, d in pairs({{0, -1.5}, {1.5, 0}, {0, 1.5}, {-1.5, 0}}) do
    local tile = player.surface.get_tile(player.position.x + d[1], player.position.y + d[2])
    tiles[#tiles + 1] = tile.name
  end
  log("[test]   around: " .. table.concat(around, " ") .. " | tiles N/E/S/W: " .. table.concat(tiles, " "))
  -- assembling machines (with their recipe) and chests too
  local built = player.surface.find_entities_filtered{
    name = {"burner-mining-drill", "stone-furnace", "assembling-machine-1", "wooden-chest"}, force = player.force}
  for _, e in pairs(built) do
    local crafter = e.type == "furnace" or e.type == "assembling-machine"
    local fuel = e.get_fuel_inventory()
    local src = crafter and e.get_inventory(defines.inventory.crafter_input)
    local out = crafter and e.get_output_inventory()
    local chest = e.type == "container" and e.get_inventory(defines.inventory.chest)
    local recipe = e.type == "assembling-machine" and e.get_recipe()
    log("[test]   " .. e.name .. (recipe and ("(" .. recipe.name .. ")") or "") .. " " .. pos(e.position) .. " dir=" .. e.direction ..
      " status=" .. tostring(status_names[e.status]) ..
      (fuel and (" fuel={" .. contents(fuel) .. "}") or "") ..
      (src and (" in={" .. contents(src) .. "}") or "") ..
      (out and (" out={" .. contents(out) .. "}") or "") ..
      (chest and (" holds={" .. contents(chest) .. "}") or ""))
  end
end

-- The blueprints the bot has, "Name=n" ("(broken)": one of its buildings is gone or out of ore).
local function blueprint_summary()
  local counts, parts = {}, {}
  local manager = storage.resource_managers and storage.resource_managers[1]
  for _, source in ipairs(manager and manager.sources or {}) do
    if source.production_block then
      local name = source.production_block.name .. (source:is_valid() and "" or "(broken)")
      counts[name] = (counts[name] or 0) + 1
    end
  end
  for name, n in pairs(counts) do parts[#parts + 1] = name .. "=" .. n end
  table.sort(parts)
  return "blueprints: " .. table.concat(parts, " ")
end

-- the science packs made so far, in machines or by hand
local function packs_made()
  local force = game.forces.player
  return "packs made: red " .. ResearchTriggerTask.made(force, "automation-science-pack") ..
    ", green " .. ResearchTriggerTask.made(force, "logistic-science-pack")
end

--[[
  Buildings standing, as the milestones' `need` counts them (blueprints/
  milestones.lua): burner drills by the ore under them and stone furnaces (the
  bot's hand-smelting ones left out), labs, science assembling machines and the
  power of the steam engines in kW.
]]
local ORES = { ["iron-ore"] = "iron", ["copper-ore"] = "copper", coal = "coal", stone = "stone" }
local PACK_MACHINES = { ["automation-science-pack"] = "red", ["logistic-science-pack"] = "green" }

local function building_counts(player)
  local standing, by_hand = {}, {}
  for _, key in ipairs(StageCheck.KEYS) do standing[key] = 0 end
  for _, furnace in pairs(storage.hand_furnaces and storage.hand_furnaces[player.index] or {}) do
    if furnace.valid then by_hand[furnace.unit_number] = true end
  end
  for _, e in pairs(player.surface.find_entities_filtered{ force = player.force,
      name = { "burner-mining-drill", "stone-furnace" } }) do
    local key = "furnaces"
    if e.type == "mining-drill" then
      local ore = player.surface.find_entities_filtered{ area = e.bounding_box, type = "resource", limit = 1 }[1]
      key = ore and ORES[ore.name]
    end
    if key and not by_hand[e.unit_number] then standing[key] = standing[key] + 1 end
  end
  for _, e in pairs(player.surface.find_entities_filtered{ force = player.force,
      type = { "lab", "assembling-machine", "generator" } }) do
    if e.type == "lab" then
      standing.labs = standing.labs + 1
    elseif e.type == "generator" then
      standing.power = standing.power + e.prototype.get_max_power_output() * 60 / 1000
    else
      local recipe = e.get_recipe()
      local key = recipe and PACK_MACHINES[recipe.name]
      if key then standing[key] = standing[key] + 1 end
    end
  end
  return standing
end

--[[
  Milestones: the solver's (blueprints/milestones.lua) up to the scenario's
  goal. Each is reached or not; the minute it was researched is told beside
  the solver's, and how much of what the solver has built by its minute stands
  then (standing/wanted). Looked at once a second, and when the run ends.
]]
local MILESTONES = require 'blueprints/milestones'

-- "iron 12/17, copper 2/8, ...": what stands of `need` ({key = count})
local function stands(player, need)
  local counts = building_counts(player)
  local parts = {}
  for _, key in ipairs(StageCheck.KEYS) do
    if need[key] then
      parts[#parts + 1] = key .. " " .. math.floor(counts[key]) .. "/" .. need[key]
    end
  end
  return table.concat(parts, " ")
end

-- the last milestone the scenario's chain reaches
local function last_milestone(scenario)
  return scenario.milestones or "rocket-silo"
end

local function watch_milestones(player, t, tick, now)
  if not t.milestone_list then
    t.milestone_list = {}
    for _, m in ipairs(MILESTONES) do
      t.milestone_list[#t.milestone_list + 1] = m
      if m.tech == last_milestone(t.scenario) then break end
    end
    t.milestones, t.standing = {}, {}
  end
  for _, m in ipairs(t.milestone_list) do
    if not t.standing[m.tech] and tick >= m.minute * 3600 then
      t.standing[m.tech] = stands(player, m.need)
      log("[test] t=" .. tick .. " solver's " .. m.tech .. " minute " .. m.minute .. ": " .. t.standing[m.tech])
    end
  end
  if tick % 60 ~= 0 and not now then return end
  for _, m in ipairs(t.milestone_list) do
    if not t.milestones[m.tech] and player.force.technologies[m.tech].researched then
      t.milestones[m.tech] = tick / 3600
    end
  end
end

-- "milestones: automation 15.3 [solver 10.6, then iron 12/17 ...], electric-mining-drill - [solver 16]":
-- the minute each was researched, "-" for one not reached.
local function milestone_line(t)
  local parts = {}
  for _, m in ipairs(t.milestone_list or {}) do
    local at = t.milestones[m.tech]
    local standing = t.standing[m.tech]
    parts[#parts + 1] = m.tech .. " " .. (at and string.format("%.1f", at) or "-") ..
      " [solver " .. m.minute .. (standing and (", then " .. standing) or "") .. "]"
  end
  return "milestones: " .. table.concat(parts, ", ")
end

-- Whether the scenario's goal stands.
local function goal_reached(scenario)
  if scenario.rocket then return game.forces.player.rockets_launched > 0 end
  if not scenario.milestones then return false end
  return game.forces.player.technologies[scenario.milestones].researched
end

-- What counts as progress for the stall check: blueprints placed and
-- technologies researched.
local function progress()
  local count = 0
  for _, tech in pairs(game.forces.player.technologies) do
    if tech.researched then count = count + 1 end
  end
  local manager = storage.resource_managers and storage.resource_managers[1]
  return count + (manager and #manager.sources or 0)
end

-- `--test-arg` holds a comma separated list of flags
local function test_flag(name)
  return (script.test_arg or ""):find(name, 1, true) ~= nil
end

local first_tick_after_load = true -- plain local: resets on every load
local mod_on_tick = script.get_event_handler(defines.events.on_tick)

-- The player's character can die (biters, mostly) and respawn without its
-- inventory; the bot then carries on, so this would go unnoticed otherwise.
script.on_event(defines.events.on_player_died, function(event)
  local t = storage.test
  if not t then return end
  t.deaths = (t.deaths or 0) + 1
  local player = game.get_player(event.player_index)
  log("[test] DIED at t=" .. event.tick .. " " .. pos(player.position) ..
    " killed by " .. (event.cause and event.cause.valid and event.cause.name or "?"))
end)

-- Starts the scenario named by `scenario:<name>` (default: the first of
-- tests/scenarios.lua) with the plan of `plan:<name>` (default: the mod's).
local function start(machine)
  local args = script.test_arg or ""
  -- `peaceful` (run-headless.ps1 -Peaceful): biters attack only when attacked
  if test_flag("peaceful") then
    for _, surface in pairs(game.surfaces) do surface.peaceful_mode = true end
    log("[test] peaceful mode")
  end
  local name = args:match("scenario:([%w%-_]+)") or SCENARIOS.default
  local plan = args:match("plan:([%w%-_]+)") or AIMod.DEFAULT_ORDER
  local scenario = SCENARIOS.list[name]
  if not scenario then
    log("[test] NO SCENARIO " .. name)
    script.finish_test(false)
    return false
  end
  if not BuildOrderTask.ORDERS[plan] then
    log("[test] NO PLAN " .. plan)
    script.finish_test(false)
    return false
  end
  local t = storage.test
  t.name, t.scenario, t.plan = name, scenario, plan
  t.limit = scenario.minutes * 3600
  machine.goals = nil
  machine:pushStart({ BuildOrderTask:new{ order = plan, milestone = last_milestone(scenario) } })
  -- `off:<rule>+<rule>` (run-headless.ps1 -Off): rules left out (controllers/rules.lua)
  local off = {}
  for rule in ((args:match("off:([%w_+]+)") or ""):gmatch("[%w_]+")) do
    if not Rules.get(rule) then
      log("[test] NO RULE " .. rule)
      script.finish_test(false)
      return false
    end
    off[#off + 1] = rule
  end
  Rules.switch_off(game.get_player(1), off)
  log("[test] scenario " .. name .. ": " .. (scenario.rocket and "a rocket launched" or
    scenario.milestones and ("milestone " .. scenario.milestones) or "endless development") ..
    " within " .. scenario.minutes .. " minutes, plan " .. plan)
  return true
end

-- Ends the run: `reason` is why it failed, nil when it reached its goal (or, for
-- an endless scenario, the end of its time).
local function conclude(player, machine, tick, reason)
  local t = storage.test
  t.completed = true
  -- the last research ends the run on its own tick
  if player.character then watch_milestones(player, t, tick, true) end
  snapshot(tick, player, machine)
  log("[test] " .. blueprint_summary() .. "; " .. packs_made())
  log("[test] " .. milestone_line(t))
  local failed = storage.failed_goals and storage.failed_goals[1] or {}
  if not reason and #failed > 0 then
    reason = "GAVE UP on: " .. table.concat(failed, ", ")
  elseif not reason and (t.deaths or 0) > 0 then
    reason = "DIED " .. t.deaths .. " times"
  end
  if reason then
    log("[test] " .. reason .. " at t=" .. tick .. " (minute " .. string.format("%.1f", tick / 3600) .. ")")
    script.finish_test(false)
  else
    log("[test] COMPLETED at t=" .. tick)
    if check_storage(tick) then script.finish_test(true) end
  end
end

script.on_event(defines.events.on_tick, function(event)
  storage.test = storage.test or { transitions = 0 }
  local t = storage.test
  local player = game.get_player(1)
  local machine = storage.goal_machines and storage.goal_machines[1]
  if machine and not t.started then
    t.started = true
    if not start(machine) then return end
  end

  mod_on_tick(event)

  machine = storage.goal_machines and storage.goal_machines[1]
  if not (player and machine and t.scenario) then return end

  if first_tick_after_load then
    first_tick_after_load = false
    log("[test] running at t=" .. event.tick .. ", player " .. player.name ..
      " controller=" .. player.controller_type .. ", machine.tick is " .. type(machine.tick) ..
      ", stack=[" .. describe_stack(machine) .. "]")
  end

  -- when each blueprint is started (its buildings in hand, about to be placed)
  local manager = storage.resource_managers and storage.resource_managers[1]
  for i = (t.sources_seen or 0) + 1, manager and #manager.sources or 0 do
    local source = manager.sources[i]
    if source.production_block then log("[test] t=" .. event.tick .. " blueprint " .. source.production_block.name) end
    t.sources_seen = i
  end

  local name = machine.goals and goal_name(machine.goals.current) or "<done>"
  if name ~= t.last_goal then
    t.transitions = t.transitions + 1
    if t.transitions <= MAX_TRANSITION_LINES then
      log("[test] t=" .. event.tick .. " goal -> " .. name .. " @ " .. pos(player.position))
    end
    t.last_goal = name
  end

  if t.completed then return end
  if player.character then watch_milestones(player, t, event.tick) end
  if event.tick % SNAPSHOT_EVERY == 0 then
    snapshot(event.tick, player, machine)
    log("[test]   " .. milestone_line(t))
    log("[test] t=" .. event.tick .. " " .. packs_made())
    if not check_storage(event.tick) then return end
  end

  if event.tick % 60 ~= 0 then return end
  local now = progress()
  if now ~= t.progress then t.progress, t.progress_at = now, event.tick end
  local scenario = t.scenario
  if goal_reached(scenario) then
    conclude(player, machine, event.tick, nil)
  elseif event.tick >= t.limit then
    conclude(player, machine, event.tick, (scenario.rocket or scenario.milestones) and "TIME LIMIT" or nil)
  elseif event.tick - (t.progress_at or 0) >= SCENARIOS.stall_minutes * 3600 then
    conclude(player, machine, event.tick, "STALLED (no research or blueprint for " .. SCENARIOS.stall_minutes .. " minutes)")
  end
end)
