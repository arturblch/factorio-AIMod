--[[
  End-to-end test with a real player. Not loaded by the mod itself:
  tools/run-headless.ps1 copies the mod to a temp folder, appends
  `require 'tests/scenario_test'` to the copy's control.lua and starts
  Factorio with `--test-scenario AIMod/AIPlay` (headless, with a player).

  The mod's own handlers run unchanged; this file only wraps on_tick to
  report progress (modules started, the solver's milestones), check that storage can be
  saved, and end the test with script.finish_test: once the build order is
  through and its research done, or at the tick of `until:<tick>`. It fails
  if the bot gave up on something, the character died, or storage couldn't be
  saved.

  Saving isn't possible in test mode, so instead of a save/load round trip
  every snapshot audits storage: tables with an unregistered metatable would
  come back from a save without their methods, functions can't be saved.

  An order with `check = "opening"` is judged and stopped by tests/opening.lua
  instead (see "The opening test" below).

  Everything goes to the Factorio log with a "[test]" tag.
]]

require 'util/stage_check'

local SNAPSHOT_EVERY = 1800 -- ticks (30 s of game time)
local MAX_TRANSITION_LINES = 400
-- `until:<tick>`: end the run there, the build order through or not
local run_until = tonumber((script.test_arg or ""):match("until:(%d+)"))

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

-- The modules the bot has, "Name=n" ("(broken)": one of its buildings is gone or out of ore).
local function module_summary()
  local counts, parts = {}, {}
  local manager = storage.resource_managers and storage.resource_managers[1]
  for _, source in ipairs(manager and manager.sources or {}) do
    if source.module then
      local name = source.module.name .. (source:is_valid() and "" or "(broken)")
      counts[name] = (counts[name] or 0) + 1
    end
  end
  for name, n in pairs(counts) do parts[#parts + 1] = name .. "=" .. n end
  table.sort(parts)
  return "modules: " .. table.concat(parts, " ")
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
  power of the steam engines in kW. The second table: the drills and furnaces
  with fuel.
]]
local ORES = { ["iron-ore"] = "iron", ["copper-ore"] = "copper", coal = "coal", stone = "stone" }
local PACK_MACHINES = { ["automation-science-pack"] = "red", ["logistic-science-pack"] = "green" }

local function building_counts(player)
  local standing, fuelled, by_hand = {}, {}, {}
  for _, key in ipairs(StageCheck.KEYS) do standing[key], fuelled[key] = 0, 0 end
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
    if key and not by_hand[e.unit_number] then
      standing[key] = standing[key] + 1
      if not e.burner.inventory.is_empty() or e.burner.remaining_burning_fuel > 0 then
        fuelled[key] = fuelled[key] + 1
      end
    end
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
  return standing, fuelled
end

--[[
  Milestones, what runs are compared by: the solver's (blueprints/
  milestones.lua) among the order's research - the minute each technology was
  researched, beside the solver's minute, and how much of what the solver has
  built by its minute stands then (standing/wanted). Looked at once a second,
  and when the run ends.
]]
local MILESTONES = require 'blueprints/milestones'
local MILESTONE_EVERY = 60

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

local function watch_milestones(player, t, tick, now)
  if not t.milestone_list then
    local order = BuildOrderTask.ORDERS[t.order]
    local wanted = {}
    for _, name in ipairs(BuildOrderTask.roadmap(player.force, order.research or BuildOrderTask.RESEARCH)) do
      wanted[name] = true
    end
    t.milestone_list = {}
    for _, m in ipairs(MILESTONES) do
      if wanted[m.tech] then
        t.milestone_list[#t.milestone_list + 1] = { tech = m.tech, minute = m.minute, need = m.need }
      end
    end
    t.milestones, t.standing = {}, {}
  end
  for _, m in ipairs(t.milestone_list) do
    if not t.standing[m.tech] and tick >= m.minute * 3600 then
      t.standing[m.tech] = stands(player, m.need)
      log("[test] t=" .. tick .. " solver's " .. m.tech .. " minute " .. m.minute .. ": " .. t.standing[m.tech])
    end
  end
  if tick % MILESTONE_EVERY ~= 0 and not now then return end
  for _, m in ipairs(t.milestone_list) do
    if not t.milestones[m.tech] and player.force.technologies[m.tech].researched then
      t.milestones[m.tech] = tick / 3600
    end
  end
end

-- "milestones: 1 of 4 (automation 15.3 [solver 10.6, then iron 12/17 ...], ...)",
-- and the numbers for run-headless.ps1: how many were reached and their minutes
-- summed, one not reached counting as the whole run.
local function milestone_lines(t, tick)
  local parts, count, minutes = {}, 0, 0
  for _, m in ipairs(t.milestone_list or {}) do
    local at = t.milestones[m.tech]
    local standing = t.standing[m.tech]
    parts[#parts + 1] = m.tech .. " " .. (at and string.format("%.1f", at) or "-") ..
      " [solver " .. m.minute .. (standing and (", then " .. standing) or "") .. "]"
    count = count + (at and 1 or 0)
    minutes = minutes + (at or tick / 3600)
  end
  local total = #(t.milestone_list or {})
  return string.format("milestones: %d of %d (%s)", count, total, table.concat(parts, ", ")),
    string.format("milestones-key reached=%d of=%d minutes=%.1f", count, total, minutes)
end

--[[
  The opening test (an order with `check = "opening"`): the checks and the
  stop conditions of tests/opening.lua, instead of the end of the order.
]]
local OPENING = require 'tests/opening'

-- "iron 8(8)/16, ..." : standing(with fuel)/wanted
local function opening_line(standing, fuelled, wanted)
  local parts = {}
  for _, key in ipairs(OPENING.keys) do
    parts[#parts + 1] = key .. " " .. standing[key] .. "(" .. fuelled[key] .. ")/" .. wanted[key]
  end
  return table.concat(parts, ", ")
end

local function opening_milestones(t, limit)
  local parts, count, minutes = {}, 0, 0
  for _, key in ipairs(OPENING.keys) do
    local at = t.opening.reached[key]
    parts[#parts + 1] = OPENING.goal[key] .. " " .. key .. " " .. (at and string.format("%.1f", at) or "-") ..
      " [speedrun " .. OPENING.reached[key] .. "]"
    count = count + (at and 1 or 0)
    minutes = minutes + (at or limit)
  end
  return string.format("milestones: %d of %d (%s)", count, #OPENING.keys, table.concat(parts, ", ")),
    string.format("milestones-key reached=%d of=%d minutes=%.1f", count, #OPENING.keys, minutes)
end

-- Checks the opening once a second and ends the run when a stop condition
-- holds.
local function opening_tick(player, tick, t)
  if t.completed or tick % 60 ~= 0 or not player.character then return end
  t.opening = t.opening or { reached = {}, built = 0, progress_at = tick }
  local o = t.opening
  local standing, fuelled = building_counts(player)
  local built, all = 0, true
  for _, key in ipairs(OPENING.keys) do
    built = built + math.min(standing[key], OPENING.goal[key])
    if standing[key] >= OPENING.goal[key] then
      o.reached[key] = o.reached[key] or tick / 3600
    else
      all = false
    end
  end
  if built > o.built then o.built, o.progress_at = built, tick end
  if tick % 3600 == 0 and tick > 0 then
    local minute = tick / 3600
    log("[test] opening minute " .. minute .. ": " ..
      opening_line(standing, fuelled, OPENING.at[minute] or OPENING.goal))
  end
  local limit = OPENING.stop.limit_minutes * 3600
  if run_until then limit = math.min(limit, run_until) end
  local failed = storage.failed_goals and storage.failed_goals[1] or {}
  local now = string.format("minute %.1f: ", tick / 3600) .. opening_line(standing, fuelled, OPENING.goal)
  local reason
  if #failed > 0 then
    reason = "GAVE UP on " .. table.concat(failed, ", ") .. " at " .. now
  elseif (t.deaths or 0) > 0 then
    reason = "DIED " .. t.deaths .. " times, " .. now
  elseif not all and tick >= limit then
    reason = "TIME LIMIT at " .. now
  elseif not all and tick - o.progress_at >= OPENING.stop.stall_minutes * 3600 then
    reason = "STALLED (nothing counted built for " .. OPENING.stop.stall_minutes .. " minutes) at " .. now
  elseif not all then
    return
  end
  t.completed = true
  local line, key = opening_milestones(t, OPENING.stop.limit_minutes)
  log("[test] " .. module_summary() .. "; opening at " .. now)
  log("[test] " .. line)
  log("[test] " .. key)
  if reason then
    log("[test] " .. reason)
    log("[test] " .. reason:match("^%u[%u ]+") .. " milestones: " .. line)
    script.finish_test(false)
  else
    log("[test] COMPLETED at t=" .. tick)
    if check_storage(tick) then script.finish_test(true) end
  end
end

--[[
  Cursor noise (`--test-arg cursor-noise`, run-headless.ps1 -CursorNoise):
  a player moving the mouse over other entities changes their selection, and
  a character mines whatever is selected. Input is applied at the start of a
  tick, before on_tick, so before the bot runs each tick the selection is
  moved to some nearby tree, rock, ore tile or building other than the bot's
  target, a different one every tick. The bot must still mine only what its
  current task targets: anything else mined counts as unintended.
]]
-- `--test-arg` holds a comma separated list of flags
local function test_flag(name)
  return (script.test_arg or ""):find(name, 1, true) ~= nil
end
local function noise_enabled() return test_flag("cursor-noise") end

local function current_target(machine)
  local top = machine.goals and machine.goals.current
  return top and (top.target or top.entity), top
end

local function cursor_noise(player, machine, tick, t)
  if not player.character then return end
  local target = current_target(machine)
  local choices = {}
  for _, e in pairs(player.surface.find_entities_filtered{position = player.position, radius = 8,
      type = {"tree", "simple-entity", "resource", "mining-drill", "furnace"}}) do
    if e ~= target then choices[#choices + 1] = e end
  end
  if #choices == 0 then return end
  player.update_selected_entity(choices[(tick % #choices) + 1].position)
  t.noise_ticks = (t.noise_ticks or 0) + 1
end

--[[
  Full inventory (`--test-arg full-inventory`, run-headless.ps1
  -FullInventory): the first time the bot is about to mine something, every
  empty slot of its main inventory is filled with stone bricks, which no
  task needs. With a full inventory the character can't mine at all, so the
  bot has to put the bricks away (MakeRoomTask) before it can go on.
]]
local MINING_TASKS = { MineResourceTask = true, MineEntityTask = true }

local function fill_inventory(player, tick, t)
  local inventory = player.get_main_inventory()
  local filled = 0
  for i = 1, #inventory do
    if not inventory[i].valid_for_read then
      inventory[i].set_stack{ name = "stone-brick", count = 100 }
      filled = filled + 1
    end
  end
  t.filled = filled
  log("[test] filled " .. filled .. " empty slots with stone bricks at t=" .. tick)
end

local function full_inventory_summary(player, t)
  local stashes, stored = 0, 0
  for _, source in pairs(storage.resource_managers[player.index].sources) do
    if getmetatable(source) == ChestResourceSource and source.entity.valid then
      stashes = stashes + 1
      stored = stored + source:inventory().get_item_count("stone-brick")
    end
  end
  local dropped = 0
  for _, e in pairs(player.surface.find_entities_filtered{ type = "item-entity" }) do
    if e.stack.name == "stone-brick" then dropped = dropped + e.stack.count end
  end
  return "full inventory: filled " .. (t.filled or 0) .. " slots, MakeRoomTask ran " .. (t.make_room or 0) ..
    " times, " .. stashes .. " stash chests with " .. stored .. " bricks, " .. dropped .. " bricks dropped, " ..
    player.get_main_inventory().get_item_count("stone-brick") .. " still carried"
end

script.on_event(defines.events.on_player_mined_entity, function(event)
  local machine = storage.goal_machines and storage.goal_machines[1]
  local t = storage.test
  if not (machine and t) then return end
  local target, top = current_target(machine)
  -- BuildModuleTask picks its own buildings up again when it retries
  local intended = event.entity == target or (top and getmetatable(top) == BuildModuleTask)
  if not intended then
    t.unintended = (t.unintended or 0) + 1
    log("[test] UNINTENDED mining at t=" .. event.tick .. ": " .. event.entity.name .. " " ..
      pos(event.entity.position) .. " while the task was " .. (top and goal_name(top) or "<none>"))
  end
end)

-- The character can die (biters, mostly) and respawn without its inventory;
-- the bot then carries on, so this would go unnoticed otherwise.
script.on_event(defines.events.on_player_died, function(event)
  local t = storage.test
  if not t then return end
  t.deaths = (t.deaths or 0) + 1
  local player = game.get_player(event.player_index)
  log("[test] DIED at t=" .. event.tick .. " " .. pos(player.position) ..
    " killed by " .. (event.cause and event.cause.valid and event.cause.name or "?"))
end)

local first_tick_after_load = true -- plain local: resets on every load
local mod_on_tick = script.get_event_handler(defines.events.on_tick)

script.on_event(defines.events.on_tick, function(event)
  storage.test = storage.test or { transitions = 0 }
  local t = storage.test
  local player = game.get_player(1)
  local machine = storage.goal_machines and storage.goal_machines[1]
  if machine and not t.started then
    t.started = true
    -- `peaceful` (run-headless.ps1 -Peaceful): biters attack only when attacked
    if test_flag("peaceful") then
      for _, surface in pairs(game.surfaces) do surface.peaceful_mode = true end
      log("[test] peaceful mode")
    end
    -- `order:<name>` (run-headless.ps1 -Order): another build order of
    -- blueprints/orders.lua than the mod's default one
    local order = (script.test_arg or ""):match("order:([%w%-_]+)") or AIMod.DEFAULT_ORDER
    if BuildOrderTask.ORDERS[order] then
      t.order = order
      machine.goals = nil
      machine:pushStart({ BuildOrderTask:new{ order = order } })
      -- `off:<rule>+<rule>` (run-headless.ps1 -Off): rules left out, whatever
      -- the order's set says (controllers/rules.lua)
      local off = {}
      for name in ((script.test_arg or ""):match("off:([%w_+]+)") or ""):gmatch("[%w_]+") do
        if not Rules.get(name) then
          log("[test] NO RULE " .. name)
          script.finish_test(false)
          return
        end
        off[#off + 1] = name
      end
      local human = game.get_player(1)
      Rules.switch_off(human, off)
      Rules.use(human, BuildOrderTask.ORDERS[order].rules)
      local on = {}
      for _, rule in ipairs(Rules.LIST) do
        if Rules.on(human, rule.name) then on[#on + 1] = rule.name end
      end
      log("[test] rules (" .. (BuildOrderTask.ORDERS[order].rules or "all") .. "): " .. table.concat(on, " "))
      log("[test] build order " .. order .. ": " .. #BuildOrderTask.ORDERS[order] .. " modules")
    else
      log("[test] NO BUILD ORDER " .. order)
      script.finish_test(false)
    end
  end
  if player and machine and noise_enabled() then
    cursor_noise(player, machine, event.tick, t)
  end
  if player and player.character and machine and machine.goals and not t.filled and test_flag("full-inventory")
      and MINING_TASKS[class_names[getmetatable(machine.goals.current)]] then
    fill_inventory(player, event.tick, t)
  end

  mod_on_tick(event)

  machine = storage.goal_machines and storage.goal_machines[1]
  if not (player and machine) then return end

  if first_tick_after_load then
    first_tick_after_load = false
    log("[test] running at t=" .. event.tick .. ", player " .. player.name ..
      " controller=" .. player.controller_type .. ", machine.tick is " .. type(machine.tick) ..
      ", stack=[" .. describe_stack(machine) .. "]")
  end

  -- when each module is started (its buildings in hand, about to be placed)
  local manager = storage.resource_managers and storage.resource_managers[1]
  for i = (t.sources_seen or 0) + 1, manager and #manager.sources or 0 do
    local source = manager.sources[i]
    if source.module then log("[test] t=" .. event.tick .. " module " .. source.module.name) end
    t.sources_seen = i
  end

  local name = machine.goals and goal_name(machine.goals.current) or "<done>"
  if name ~= t.last_goal then
    t.transitions = t.transitions + 1
    if name:find("^MakeRoomTask") then t.make_room = (t.make_room or 0) + 1 end
    if t.transitions <= MAX_TRANSITION_LINES then
      log("[test] t=" .. event.tick .. " goal -> " .. name .. " @ " .. pos(player.position))
    end
    t.last_goal = name
  end

  if player.character then watch_milestones(player, t, event.tick) end
  if event.tick % SNAPSHOT_EVERY == 0 then
    snapshot(event.tick, player, machine)
    log("[test]   " .. (milestone_lines(t, event.tick)))
    log("[test] t=" .. event.tick .. " " .. packs_made())
    if not check_storage(event.tick) then return end
  end
  local order = BuildOrderTask.ORDERS[t.order]
  if order and order.check == "opening" then
    opening_tick(player, event.tick, t)
    return
  end
  local done = storage.goals_done and storage.goals_done[1]
  if (done or (run_until and event.tick >= run_until)) and not t.completed then
    t.completed = true
    -- the last research ends the run on its own tick
    if player.character then watch_milestones(player, t, event.tick, true) end
    snapshot(event.tick, player, machine)
    log("[test] " .. module_summary() .. "; " .. packs_made())
    local line, key = milestone_lines(t, event.tick)
    log("[test] " .. line)
    log("[test] " .. key)
    if noise_enabled() then
      log("[test] cursor noise: decoy selected on " .. (t.noise_ticks or 0) .. " ticks, " ..
        (t.unintended or 0) .. " unintended entities mined")
    end
    local full_inventory = test_flag("full-inventory")
    if full_inventory then log("[test] " .. full_inventory_summary(player, t)) end
    local failed = storage.failed_goals and storage.failed_goals[1] or {}
    if #failed > 0 then
      log("[test] GAVE UP at t=" .. event.tick .. " on: " .. table.concat(failed, ", "))
      script.finish_test(false)
    elseif (t.deaths or 0) > 0 then
      log("[test] DIED " .. t.deaths .. " times")
      script.finish_test(false)
    elseif full_inventory and (t.make_room or 0) == 0 then
      log("[test] FULL INVENTORY NOT EXERCISED: the bot never had to make room")
      script.finish_test(false)
    elseif (t.unintended or 0) > 0 then
      log("[test] MINED THE WRONG THING " .. t.unintended .. " times (cursor noise)")
      script.finish_test(false)
    else
      log("[test] COMPLETED at t=" .. event.tick)
      if check_storage(event.tick) then script.finish_test(true) end
    end
  end
end)
