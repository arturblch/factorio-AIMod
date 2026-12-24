--[[
  End-to-end test with a real player. Not loaded by the mod itself:
  tools/run-headless.ps1 copies the mod to a temp folder, appends
  `require 'tests/scenario_test'` to the copy's control.lua and starts
  Factorio with `--test-scenario AIMod/AIPlay` (headless, with a player).

  The mod's own handlers run unchanged; this file only wraps on_tick to play
  one scenario (tests/scenarios.lua): the bot follows its build order towards the
  scenario's goal and the run ends when the goal is reached (passes; with
  `after:<minutes>` the bot plays on that long first, to see what follows), the time
  limit is up (fails, but for an endless scenario), or the bot stalls. It also
  fails if the bot gave up on something, the character died, or storage
  couldn't be saved.

  Saving isn't possible in test mode (tests/saver.lua plays the run on a server
  for that), so instead of a save/load round trip every snapshot audits storage: tables with an unregistered metatable would
  come back from a save without their methods, functions can't be saved.

  Everything goes to the Factorio log with a "[test]" tag.
]]

require 'util/stage_check'

local SCENARIOS = require 'tests/scenarios'
local Held = require 'tests/held'
local Saver = require 'tests/saver'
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
  Saver.finish(false)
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
    name = {"burner-mining-drill", "stone-furnace", "assembling-machine-1", "assembling-machine-2", "chemical-plant",
      "wooden-chest"}, force = player.force}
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
  -- the oil: what each holds, and how wide the network of a tank is (over 320 tiles it gives nothing)
  for _, e in pairs(player.surface.find_entities_filtered{name = {"oil-refinery", "pumpjack", "storage-tank"}, force = player.force}) do
    local fluids = {}
    for i = 1, e.fluids_count do
      local fluid = e.get_fluid(i)
      if fluid then fluids[#fluids + 1] = string.format("%s=%.0f", fluid.name, fluid.amount) end
    end
    local box = e.type == "storage-tank" and e.get_fluid_segment_extent_bounding_box(1)
    log("[test]   " .. e.name .. " " .. pos(e.position) .. " status=" .. tostring(status_names[e.status]) ..
      " fluids={" .. table.concat(fluids, " ") .. "}" ..
      (box and string.format(" extent=%.0fx%.0f", box.right_bottom.x - box.left_top.x, box.right_bottom.y - box.left_top.y) or ""))
  end
end

-- The blueprints the bot has, "Name=n" ("(broken)": one of its buildings is gone or out of ore).
local function blueprint_summary()
  local counts, parts = {}, {}
  local manager = storage.resource_managers and storage.resource_managers[1]
  for _, source in ipairs(manager and manager.sources or {}) do
    if source.blueprint then
      local name = source.blueprint.name .. (source:is_valid() and "" or "(broken)")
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
    ", green " .. ResearchTriggerTask.made(force, "logistic-science-pack") ..
    ", blue " .. ResearchTriggerTask.made(force, "chemical-science-pack") .." (engines " .. ResearchTriggerTask.made(force, "engine-unit") ..
    ", red circuits " .. ResearchTriggerTask.made(force, "advanced-circuit") .. ", sulfur " .. ResearchTriggerTask.made(force, "sulfur") .. ")"
end

--[[
  Milestones: the list of controllers/milestone.lua up to the scenario's
  goal. Each is reached or not; the minute it was researched is told, and for
  one not reached how far it is. Looked at once a second, and when the run ends.
]]
-- the last milestone the scenario's chain reaches
local function last_milestone(scenario)
  return scenario.milestones or "rocket-silo"
end

-- Prints what held the leg towards `tech` (tests/held.lua) and starts the next.
local function report_held(player, t, tech, tick, reached)
  local needs, made, made_at = Held.needs(MilestoneGoalTask.research_of(tech)), {}, {}
  for _, pack in ipairs(Held.pack_names()) do
    made_at[pack] = ResearchTriggerTask.made(player.force, pack)
    made[pack] = made_at[pack] - (t.held.made_at[pack] or 0)
  end
  for _, line in ipairs(Held.lines(t.held, tech, tick, reached, needs, made)) do log("[test] " .. line) end
  -- belt heads no line reaches at the end of the leg: a block built for a line that never came
  local _, heads = ConnectBelts.open(player)
  local counts, names = {}, {}
  for _, head in ipairs(heads) do
    local key = head.name .. " " .. head.item
    if not counts[key] then names[#names + 1] = key end
    counts[key] = (counts[key] or 0) + 1
  end
  table.sort(names)
  for i, key in ipairs(names) do names[i] = key .. " x" .. counts[key] end
  if #names > 0 then log("[test] held   belt heads with no line: " .. table.concat(names, ", ")) end
  local idle, still = Held.idle(Rule.blueprints(player)), {}
  for name, n in pairs(idle) do still[#still + 1] = name .. " x" .. n end
  table.sort(still)
  if #still > 0 then log("[test] held   stands and has made nothing: " .. table.concat(still, ", ")) end
  for _, row in ipairs(ConnectBelts.budget(player)) do log("[test] held   plates " .. ConnectBelts.budget_line(row)) end
  for _, entry in ipairs(storage.not_built and storage.not_built[player.index] or {}) do
    if entry.tick >= t.held.from then
      log("[test] held   not built: " .. entry.name .. " " .. (entry.slot or "") .. " at " .. string.format("%.1f", entry.tick / 3600) ..
        " min: " .. entry.why)
    end
  end
  t.held = Held.new(tick, made_at)
end

local function watch_milestones(player, t, tick, now)
  if not t.milestone_list then
    t.milestone_list = {} -- technology names: the milestones themselves aren't kept in storage
    for _, m in ipairs(Milestone.upto(last_milestone(t.scenario))) do
      t.milestone_list[#t.milestone_list + 1] = m.tech
    end
    t.milestones = {}
  end
  if tick % 60 ~= 0 and not now then return end
  for _, tech in ipairs(t.milestone_list) do
    if not t.milestones[tech] and Milestone.get(tech):reached(player.force) then
      t.milestones[tech] = tick / 3600
      report_held(player, t, tech, tick, true)
    end
  end
end

-- "milestones: automation 15.3, electric-mining-drill - [research 0/1 iron 12/17 ...]": the minute
-- each was researched; for one not reached "-" and how far it is (Milestone:indicators).
local function milestone_line(t)
  local player = game.get_player(1)
  local parts = {}
  for _, tech in ipairs(t.milestone_list or {}) do
    local at = t.milestones[tech]
    parts[#parts + 1] = tech .. " " .. (at and string.format("%.1f", at) or "-") ..
      (at and "" or (" [" .. Milestone.get(tech):describe(player) .. "]"))
  end
  return "milestones: " .. table.concat(parts, ", ")
end

-- Whether the scenario's goal stands.
local function goal_reached(scenario)
  if scenario.rocket then return game.forces.player.rockets_launched > 0 end
  if not scenario.milestones then return false end
  return game.forces.player.technologies[scenario.milestones].researched
end

-- What counts as progress for the stall check: blueprints placed, technologies researched, and each twentieth of the one
-- being researched (processing-unit takes 300 blue packs, over an hour on one block: seed 4 was called stalled at 115 min
-- with its labs at work, 2026-12-22).
local function progress()
  local count = 0
  for _, tech in pairs(game.forces.player.technologies) do
    if tech.researched then count = count + 1 end
  end
  local manager = storage.resource_managers and storage.resource_managers[1]
  local force = game.forces.player
  local part = force.current_research and math.floor(force.research_progress * 20) or 0
  return count .. " " .. (manager and #manager.sources or 0) .. " " .. part
end

-- `--test-arg` holds a comma separated list of flags (a server takes none: they come as a global, tests/saver.lua)
local function test_args()
  return AIMOD_TEST_ARG or script.test_arg or ""
end
local function test_flag(name)
  return test_args():find(name, 1, true) ~= nil
end

local Recorder = require('tests/recorder')

local first_tick_after_load = true -- plain local: resets on every load
local mod_on_tick = script.get_event_handler(defines.events.on_tick)
-- ticks between the samples of the held report: reading every lab and machine costs ~10 ms late in a run (a
-- prime, so that it does not fall in step with a recipe)
local HELD_EVERY = 307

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
  local args = test_args()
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
    Saver.finish(false)
    return false
  end
  if not MilestoneGoalTask.ORDERS[plan] then
    log("[test] NO PLAN " .. plan)
    Saver.finish(false)
    return false
  end
  local t = storage.test
  t.name, t.scenario, t.plan = name, scenario, plan
  t.held = Held.new(0)
  -- `orient:<S|W|N|E>` and `mirror` (run-headless.ps1 -Orient, -Mirror): the way the lines of the base run
  -- and whether every blueprint is flipped left-right (util/orientation.lua)
  local lines = args:match("orient:([SWNE])")
  if lines or test_flag("mirror") then
    AIMod.set_orientation(({S=0, W=1, N=2, E=3})[lines or "S"], test_flag("mirror"))
    log("[test] orientation: lines run " .. (lines or "S") .. (test_flag("mirror") and ", mirrored" or ""))
  end
  t.limit = scenario.minutes * 3600
  -- `after:<minutes>` (run-headless.ps1 -After): how long to play on once the goal is reached
  t.after = (tonumber(args:match("after:(%d+)")) or 0) * 3600
  machine.goals = nil
  machine:pushStart({ MilestoneGoalTask:new{ order = plan, milestone = last_milestone(scenario) } })
  -- `off:<rule>+<rule>` (run-headless.ps1 -Off): rules left out (controllers/rules.lua)
  local off = {}
  for rule in ((args:match("off:([%w_+]+)") or ""):gmatch("[%w_]+")) do
    if not Rules.get(rule) then
      log("[test] NO RULE " .. rule)
      Saver.finish(false)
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
  Recorder.finish(player)
  -- the last research ends the run on its own tick
  if player.character then
    watch_milestones(player, t, tick, true)
    -- the leg the run ended on
    for _, tech in ipairs(t.milestone_list or {}) do
      if not t.milestones[tech] then
        report_held(player, t, tech, tick, false)
        break
      end
    end
  end
  snapshot(tick, player, machine)
  log("[test] " .. blueprint_summary() .. "; " .. packs_made())
  for _, drill in ipairs(player.surface.find_entities_filtered{name="electric-mining-drill"}) do
    local mining = drill.mining_target and drill.mining_target.name or "-"
    log("[test] electric drill (" .. mining .. ") at " .. drill.position.x .. ", " .. drill.position.y .. ": " .. tostring(status_names[drill.status]) .. ", network " .. tostring(drill.electric_network_id))
  end
  for _, chest in ipairs(player.surface.find_entities_filtered{name="wooden-chest"}) do
    local plates = chest.get_inventory(defines.inventory.chest).get_item_count("iron-plate")
    if plates > 0 then log("[test] chest at " .. chest.position.x .. ", " .. chest.position.y .. " holds " .. plates .. " iron plates") end
  end
  log("[test] " .. milestone_line(t))
  local failed = storage.failed_goals and storage.failed_goals[1] or {}
  if not reason and #failed > 0 then
    reason = "GAVE UP on: " .. table.concat(failed, ", ")
  elseif not reason and (t.deaths or 0) > 0 then
    reason = "DIED " .. t.deaths .. " times"
  end
  if reason then
    log("[test] " .. reason .. " at t=" .. tick .. " (minute " .. string.format("%.1f", tick / 3600) .. ")")
    Saver.finish(false)
  else
    log("[test] COMPLETED at t=" .. tick)
    if check_storage(tick) then Saver.finish(true) end
  end
end

-- (a save of tests/saver.lua has a bot but no player: the one who comes with `--test-save` gets no new one)
local mod_on_player_created = script.get_event_handler(defines.events.on_player_created)
script.on_event(defines.events.on_player_created, function(event)
  if not storage.saver then mod_on_player_created(event) end
end)

local function play(event)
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
    -- (a run from a save takes `after:` anew: it was not there when the save's scenario started)
    local after = tonumber(test_args():match("after:(%d+)"))
    if after then t.after = after * 3600 end
    log("[test] running at t=" .. event.tick .. ", player " .. player.name ..
      " controller=" .. player.controller_type .. ", machine.tick is " .. type(machine.tick) ..
      ", stack=[" .. describe_stack(machine) .. "]")
  end

  -- when each blueprint is started (its buildings in hand, about to be placed)
  local manager = storage.resource_managers and storage.resource_managers[1]
  for i = (t.sources_seen or 0) + 1, manager and #manager.sources or 0 do
    local source = manager.sources[i]
    if source.blueprint then log("[test] t=" .. event.tick .. " blueprint " .. source.blueprint.name) end
    t.sources_seen = i
  end

  local name = machine.goals and goal_name(machine.goals.current) or "<done>"
  Recorder.tick(event.tick, player, name)
  if name ~= t.last_goal then
    t.transitions = t.transitions + 1
    if t.transitions <= MAX_TRANSITION_LINES then
      log("[test] t=" .. event.tick .. " goal -> " .. name .. " @ " .. pos(player.position))
    end
    t.last_goal = name
  end

  if t.completed then return end
  if player.character then
    if event.tick % HELD_EVERY == 0 then
      local labs, machines, parts = Held.read(player)
      Held.sample(t.held, labs, machines, HELD_EVERY / 60, parts)
    end
    watch_milestones(player, t, event.tick)
  end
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
  if not t.reached_at and goal_reached(scenario) then t.reached_at = event.tick end
  if t.reached_at then
    -- passed: play on for the minutes of `after:<n>`, or until nothing more gets built
    if event.tick - t.reached_at >= t.after or event.tick - t.progress_at >= SCENARIOS.stall_minutes * 3600 then
      conclude(player, machine, event.tick, nil)
    end
  elseif event.tick >= t.limit then
    conclude(player, machine, event.tick, (scenario.rocket or scenario.milestones) and "TIME LIMIT" or nil)
  elseif event.tick - (t.progress_at or 0) >= SCENARIOS.stall_minutes * 3600 then
    conclude(player, machine, event.tick, "STALLED (no research done or blueprint placed for " .. SCENARIOS.stall_minutes .. " minutes)")
  end
end

script.on_event(defines.events.on_tick, function(event)
  Saver.tick_start()
  play(event)
  if Saver.tick_end(event.tick) then
    log("[test] COMPLETED: all saved")
    Saver.finish(true)
  end
end)
