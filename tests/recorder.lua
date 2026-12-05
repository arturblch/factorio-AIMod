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
  if on == nil then on = (script.test_arg or ""):find("record", 1, true) ~= nil end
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
    drills = drills, furnaces = furnaces}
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

-- The ground around the base, for drawing the runs on: resource tiles by name
-- and water tiles, as {x, y} lists, within RADIUS of the landing (taken at the
-- end, from what has been generated by then; ore mined out is missing).
local RADIUS = 300
local function map(surface)
  local area = {{-RADIUS, -RADIUS}, {RADIUS, RADIUS}}
  local res = {}
  for _, r in pairs(surface.find_entities_filtered{type = "resource", area = area}) do
    res[r.name] = res[r.name] or {}
    table.insert(res[r.name], {math.floor(r.position.x), math.floor(r.position.y)})
  end
  for name, list in pairs(res) do put{t = 0, k = "map", n = name, tiles = list} end
  local water = {}
  for _, tile in pairs(surface.find_tiles_filtered{area = area, name = {"water", "deepwater"}}) do
    water[#water + 1] = {tile.position.x, tile.position.y}
  end
  put{t = 0, k = "map", n = "water", tiles = water}
end

function Recorder.finish(player)
  if not enabled() then return end
  if player and player.valid then map(player.surface) end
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
