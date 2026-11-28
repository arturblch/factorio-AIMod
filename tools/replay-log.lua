-- Logs what the player does while a replay runs (--run-replay): reads the
-- game, keeps the lines in a local buffer (not in storage) and appends them
-- to script-output/replay-log.jsonl. Changes nothing in the game.
local buf = {}
local function put(t) buf[#buf + 1] = helpers.table_to_json(t) .. "\n" end
local function flush()
  if #buf > 0 then helpers.write_file("replay-log.jsonl", table.concat(buf), true); buf = {} end
end
local function pos(p) return {math.floor(p.x * 10 + 0.5) / 10, math.floor(p.y * 10 + 0.5) / 10} end
local PLATES = {"iron-plate", "copper-plate", "stone", "coal", "wood", "iron-ore", "copper-ore", "iron-gear-wheel",
  "electronic-circuit", "copper-cable", "transport-belt", "inserter", "burner-mining-drill", "stone-furnace",
  "electric-mining-drill", "small-electric-pole", "automation-science-pack"}
local lib = {events = {}, on_nth_tick = {}}
local E = defines.events
-- a recipe's name: a LuaRecipe, or a furnace's previous recipe (2.0: {name = LuaRecipePrototype, quality})
local function name_of(r)
  if not r then return nil end
  local n = r.name
  if n ~= nil and type(n) ~= "string" then n = n.name end
  return n
end
-- the recipe of a crafting machine (a furnace: the one it last made), nil for anything else
local function recipe(ent)
  local ty = ent.type
  if ty ~= "assembling-machine" and ty ~= "furnace" and ty ~= "rocket-silo" then return nil end
  local r = name_of(ent.get_recipe())
  if not r and ty == "furnace" then r = name_of(ent.previous_recipe) end
  return r
end
-- the resource a drill stands on: its mining target, else the most of the
-- resources in its mining area
local function ore(ent)
  if ent.type ~= "mining-drill" then return nil end
  local ok, t = pcall(function() return ent.mining_target end)
  if ok and t and t.valid then return t.name end
  local area
  ok, area = pcall(function() return ent.mining_area end)
  if not (ok and area) then
    local proto, r = ent.prototype, nil
    ok, r = pcall(function() return proto.get_mining_drill_radius() end)
    if not (ok and r) then ok, r = pcall(function() return proto.mining_drill_radius end) end
    r = (ok and r) or 1
    local p = ent.position
    area = {{p.x - r, p.y - r}, {p.x + r, p.y + r}}
  end
  local best, most = nil, 0
  local count = {}
  for _, res in pairs(ent.surface.find_entities_filtered{type = "resource", area = area}) do
    count[res.name] = (count[res.name] or 0) + 1
    if count[res.name] > most then best, most = res.name, count[res.name] end
  end
  return best
end
local last_recipe = {}  -- unit number -> the recipe last logged
-- a crafting machine's first recipe, once known: a furnace learns it from its
-- first ore, an assembler may get it from the player without its window
-- (the minute snapshot logs what neither the build nor a recipe line told)
local function first_recipe(tick, ent)
  if not ent.unit_number or last_recipe[ent.unit_number] then return end
  local r = recipe(ent)
  if not r then return end
  last_recipe[ent.unit_number] = r
  put{t = tick, k = "recipe", n = ent.name, p = pos(ent.position), r = r, first = true}
end
local function built(kind, e)
  local ent = e.entity
  local line = {t = e.tick, k = kind, n = ent.name, p = pos(ent.position)}
  if ent.name == "entity-ghost" then line.g = ent.ghost_name
  else
    line.o = ore(ent)
    line.r = recipe(ent)
    if line.r and ent.unit_number then last_recipe[ent.unit_number] = line.r end
  end
  put(line)
end
lib.events[E.on_built_entity] = function(e) built("build", e) end
lib.events[E.on_robot_built_entity] = function(e) built("robot", e) end
-- a recipe set by hand (the machine's window closed) or pasted
local function set_recipe(tick, ent)
  if not (ent and ent.valid) then return end
  local r = recipe(ent)
  if not r or ent.type == "furnace" then return end
  if ent.unit_number and last_recipe[ent.unit_number] == r then return end
  if ent.unit_number then last_recipe[ent.unit_number] = r end
  put{t = tick, k = "recipe", n = ent.name, p = pos(ent.position), r = r}
end
lib.events[E.on_gui_closed] = function(e) set_recipe(e.tick, e.entity) end
lib.events[E.on_entity_settings_pasted] = function(e) set_recipe(e.tick, e.destination) end
lib.events[E.on_player_mined_entity] = function(e)
  put{t = e.tick, k = "pick", n = e.entity.name, ty = e.entity.type, p = pos(e.entity.position)}
end
lib.events[E.on_player_mined_item] = function(e)
  put{t = e.tick, k = "got", n = e.item_stack.name, c = e.item_stack.count}
end
lib.events[E.on_pre_player_crafted_item] = function(e)
  put{t = e.tick, k = "craft", n = e.recipe.name, c = e.queued_count}
end
lib.events[E.on_player_cancelled_crafting] = function(e)
  put{t = e.tick, k = "uncraft", n = e.recipe.name, c = e.cancel_count}
end
lib.events[E.on_research_started] = function(e) put{t = e.tick, k = "research", n = e.research.name} end
lib.events[E.on_research_finished] = function(e) put{t = e.tick, k = "researched", n = e.research.name} end
lib.events[E.on_player_fast_transferred] = function(e)
  if e.entity and e.entity.valid then
    put{t = e.tick, k = e.from_player and "put" or "take", n = e.entity.name, p = pos(e.entity.position)}
  end
end
lib.events[E.on_rocket_launched] = function(e) put{t = e.tick, k = "launch"}; flush() end
-- every 5 s: where the player is, the craft queue, a few items in hand, the research
lib.on_nth_tick[300] = function(e)
  local p = game.get_player(1)
  if not (p and p.valid) then return end
  local inv = p.get_main_inventory()
  local have = {}
  if inv then for _, n in pairs(PLATES) do local c = inv.get_item_count(n); if c > 0 then have[n] = c end end end
  local r = p.force.current_research
  put{t = e.tick, k = "at", p = p.character and pos(p.character.position) or pos(p.position),
    q = p.crafting_queue_size, qp = p.crafting_queue_size > 0 and p.crafting_queue_progress or nil, inv = have, r = r and r.name or nil,
    rp = r and math.floor(p.force.research_progress * 100) or nil}
end
-- every minute: assemblers by recipe, labs, drills by resource, furnaces by recipe, and flush
lib.on_nth_tick[3600] = function(e)
  local rec = {}
  local s = game.surfaces[1]
  for _, a in pairs(s.find_entities_filtered{type = "assembling-machine", force = "player"}) do
    first_recipe(e.tick, a)
    local r = a.get_recipe()
    local key = a.name .. ":" .. (r and r.name or "-")
    rec[key] = (rec[key] or 0) + 1
  end
  local drills, furnaces = {}, {}
  for _, d in pairs(s.find_entities_filtered{type = "mining-drill", force = "player"}) do
    local key = d.name .. ":" .. (ore(d) or "-")
    drills[key] = (drills[key] or 0) + 1
  end
  for _, f in pairs(s.find_entities_filtered{type = "furnace", force = "player"}) do
    first_recipe(e.tick, f)
    local key = f.name .. ":" .. (recipe(f) or "-")
    furnaces[key] = (furnaces[key] or 0) + 1
  end
  put{t = e.tick, k = "assemblers", by = rec, labs = s.count_entities_filtered{type = "lab", force = "player"},
    drills = drills, furnaces = furnaces}
  flush()
end
-- a failing handler logs its error instead of stopping the replay
local function safe(fn) return function(e) local ok, err = pcall(fn, e); if not ok then put{t = e.tick, k = "error", m = tostring(err)} end end end
for id, fn in pairs(lib.events) do lib.events[id] = safe(fn) end
for n, fn in pairs(lib.on_nth_tick) do lib.on_nth_tick[n] = safe(fn) end
return lib
