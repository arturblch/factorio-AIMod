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
lib.events[E.on_built_entity] = function(e)
  put{t = e.tick, k = "build", n = e.entity.name, p = pos(e.entity.position)}
end
lib.events[E.on_robot_built_entity] = function(e)
  put{t = e.tick, k = "robot", n = e.entity.name, p = pos(e.entity.position)}
end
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
-- every minute: assemblers by recipe, labs, and flush
lib.on_nth_tick[3600] = function(e)
  local rec = {}
  local s = game.surfaces[1]
  for _, a in pairs(s.find_entities_filtered{type = "assembling-machine", force = "player"}) do
    local r = a.get_recipe()
    local key = a.name .. ":" .. (r and r.name or "-")
    rec[key] = (rec[key] or 0) + 1
  end
  put{t = e.tick, k = "assemblers", by = rec, labs = s.count_entities_filtered{type = "lab", force = "player"}}
  flush()
end
-- a failing handler logs its error instead of stopping the replay
local function safe(fn) return function(e) local ok, err = pcall(fn, e); if not ok then put{t = e.tick, k = "error", m = tostring(err)} end end end
for id, fn in pairs(lib.events) do lib.events[id] = safe(fn) end
for n, fn in pairs(lib.on_nth_tick) do lib.on_nth_tick[n] = safe(fn) end
return lib
