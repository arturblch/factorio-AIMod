--[[
  Records a scenario run in the format of the speedrun replay's action log
  (one JSON object a line, `t` = tick, `k` = kind), so the two can be put side
  by side: builds and removals (found by comparing the force's entities every
  second, since the bot places buildings by script), hand mining, crafting,
  research, and every 5 s where the character is, what it carries, the craft
  queue and the task on top of the stack. On with the test flag `record`
  (run-headless.ps1 -Record); written to script-output/aimod-record.jsonl.
  Kept in locals, not in storage: a test run is never saved and loaded.
]]
local Recorder = {}

local FILE = "aimod-record.jsonl"
local buf = {}
local on -- nil until asked, then true/false
local function enabled()
  if on == nil then on = (AIMOD_TEST_ARG or script.test_arg or ""):find("record", 1, true) ~= nil end
  return on
end
local function put(t) buf[#buf + 1] = helpers.table_to_json(t) .. "\n" end
local function flush()
  if #buf > 0 then helpers.write_file(FILE, table.concat(buf), true); buf = {} end
end
local function pos(p) return {math.floor(p.x * 10 + 0.5) / 10, math.floor(p.y * 10 + 0.5) / 10} end

local ITEMS = {"iron-plate", "copper-plate", "stone", "coal", "wood", "iron-ore", "copper-ore", "iron-gear-wheel",
  "electronic-circuit", "copper-cable", "transport-belt", "inserter", "burner-mining-drill", "stone-furnace",
  "electric-mining-drill", "small-electric-pole", "automation-science-pack", "stone-brick", "wooden-chest"}

-- what a building makes: the drill's resource, the furnace's or assembler's recipe
local function made(ent)
  if ent.type == "mining-drill" then
    local ok, t = pcall(function() return ent.mining_target end)
    if ok and t and t.valid then return t.name end
    return nil
  end
  if ent.type == "assembling-machine" or ent.type == "furnace" then
    local ok, r = pcall(function() return ent.get_recipe() end)
    if ok and r then return r.name end
    if ent.type == "furnace" then
      ok, r = pcall(function() return ent.previous_recipe end)
      if ok and r then local n = r.name; if type(n) ~= "string" then n = n.name end; return n end
    end
  end
  return nil
end

local known -- key -> {name, position}
local function scan(tick, surface)
  local now = {}
  for _, ent in pairs(surface.find_entities_filtered{force = "player"}) do
    if ent.type ~= "character" and ent.name ~= "entity-ghost" then
      local p = ent.position
      local key = ent.name .. "@" .. p.x .. "," .. p.y
      now[key] = true
      if known and not known[key] then
        put{t = tick, k = "build", n = ent.name, p = pos(p), o = made(ent)}
      end
      if not known or not known[key] then now[key] = {ent.name, pos(p)} else now[key] = known[key] end
    end
  end
  if known then
    for key, v in pairs(known) do
      if not now[key] then put{t = tick, k = "removed", n = v[1], p = v[2]} end
    end
  end
  known = now
end

-- how many of these the force has made since the start: what the checkpoints of docs/rocket-loop.md are read off
Recorder.MADE = {"steel-plate", "advanced-circuit", "stone-brick", "productivity-module", "production-science-pack", "utility-science-pack",
  "plastic-bar", "low-density-structure", "processing-unit", "battery"}
Recorder.MADE_FLUIDS = {"lubricant", "heavy-oil", "petroleum-gas"}
function Recorder.made(force, surface)
  local out = {}
  local function count(statistics, names)
    for _, name in ipairs(names) do out[name] = statistics.get_input_count(name) end
  end
  count(force.get_item_production_statistics(surface), Recorder.MADE)
  count(force.get_fluid_production_statistics(surface), Recorder.MADE_FLUIDS)
  return out
end

-- every minute, as the replay log has it: drills by resource, furnaces by recipe, assemblers, labs
local function census(tick, surface)
  local drills, furnaces, assemblers = {}, {}, {}
  for _, d in pairs(surface.find_entities_filtered{type = "mining-drill", force = "player"}) do
    local key = d.name .. ":" .. (made(d) or "-")
    drills[key] = (drills[key] or 0) + 1
  end
  for _, f in pairs(surface.find_entities_filtered{type = "furnace", force = "player"}) do
    local key = f.name .. ":" .. (made(f) or "-")
    furnaces[key] = (furnaces[key] or 0) + 1
  end
  for _, a in pairs(surface.find_entities_filtered{type = "assembling-machine", force = "player"}) do
    local key = a.name .. ":" .. (made(a) or "-")
    assemblers[key] = (assemblers[key] or 0) + 1
  end
  put{t = tick, k = "assemblers", by = assemblers, labs = surface.count_entities_filtered{type = "lab", force = "player"},
    drills = drills, furnaces = furnaces, made = Recorder.made(game.forces.player, surface)}
end

local last_top
-- Called from the scenario test's on_tick with the name of the task on top.
function Recorder.tick(tick, player, top)
  if not enabled() or not (player and player.valid) then return end
  if top ~= last_top then put{t = tick, k = "task", n = top}; last_top = top end
  if tick % 60 == 0 then scan(tick, player.surface) end
  if tick % 300 == 0 then
    local inv = player.character and player.get_main_inventory()
    local have = {}
    if inv then for _, n in pairs(ITEMS) do local c = inv.get_item_count(n); if c > 0 then have[n] = c end end end
    local r = player.force.current_research
    local c = player.character
    put{t = tick, k = "at", p = pos(player.position), q = player.crafting_queue_size,
      walk = c and c.walking_state.walking or nil, mine = c and c.mining_state.mining or nil,
      free = inv and inv.count_empty_stacks() or nil, inv = have, r = r and r.name or nil,
      rp = r and math.floor(player.force.research_progress * 100) or nil, top = top}
  end
  if tick % 3600 == 0 then census(tick, player.surface); flush() end
end

--[[
  The ground and the plan as the plan of the base has them (tools/planner/build-maps.js makes the offline
  planner's maps of these lines, check-maps.js holds the planner against the plan): written when the whole
  plan is made, so nothing is built or mined yet. `mapbox` is the box the plan looks at, `map` lines are
  the tiles of an ore, of the water and of what is closed to everything (cliffs, what stands at the start),
  `plan` is where each blueprint went and which belts run.
]]
local function xy(set)
  local out = {}
  for k in pairs(set) do local x, y = SiteMap.unkey(k); out[#out + 1] = {x, y} end
  table.sort(out, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
  return out
end
local function record_plan(P)
  local map = P.map
  put{t = 0, k = "mapbox", box = {map.x0, map.y0, map.x1, map.y1}}
  local res = {}
  for k, name in pairs(map.ore) do res[name] = res[name] or {}; res[name][k] = true end
  for name, set in pairs(res) do put{t = 0, k = "map", n = name, tiles = xy(set)} end
  put{t = 0, k = "map", n = "water", tiles = xy(map.water)}
  put{t = 0, k = "map", n = "blocked", tiles = xy(map.blocked)}
  local cells, nets = {}, {}
  for i, c in ipairs(P.cells) do
    cells[#cells + 1] = {id = c.id, name = c.name, x = c.at and c.at.x, y = c.at and c.at.y, tail = c.tail}
  end
  for i, n in ipairs(P.nets) do
    nets[#nets + 1] = {o = n.o.id, t = n.t.id, item = n.item, tiles = n.path and #n.path.tiles}
  end
  put{t = 0, k = "plan", cells = cells, nets = nets}
end
local place_all = Floorplan.Plan.place_all
Floorplan.Plan.place_all = function(P)
  local stats = place_all(P)
  if enabled() then record_plan(P); flush() end
  return stats
end

function Recorder.finish(player)
  if not enabled() then return end
  flush()
end

local E = defines.events
local function chain(id, fn)
  local before = script.get_event_handler(id)
  script.on_event(id, function(e)
    if before then before(e) end
    if enabled() then
      local ok, err = pcall(fn, e)
      if not ok then put{t = e.tick, k = "error", m = tostring(err)} end
    end
  end)
end
chain(E.on_player_mined_entity, function(e)
  put{t = e.tick, k = "pick", n = e.entity.name, ty = e.entity.type, p = pos(e.entity.position)}
end)
chain(E.on_player_mined_item, function(e)
  put{t = e.tick, k = "got", n = e.item_stack.name, c = e.item_stack.count}
end)
chain(E.on_pre_player_crafted_item, function(e)
  put{t = e.tick, k = "craft", n = e.recipe.name, c = e.queued_count}
end)
chain(E.on_research_started, function(e) put{t = e.tick, k = "research", n = e.research.name} end)
chain(E.on_research_finished, function(e) put{t = e.tick, k = "researched", n = e.research.name} end)

return Recorder
