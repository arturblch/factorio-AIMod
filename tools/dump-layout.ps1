<#
.SYNOPSIS
  Dumps the layout a save holds (every building with its direction and recipe, the ore around the drills) and what the
  game says of each kind of building (size, reach, supply area, pipe connections) into JSON, without a window.

.DESCRIPTION
  For tools/explain-layout.js and tools/why-here.js, which take the game's numbers from the dump.
  A save's own control.lua is not needed and a won game does not tick, so the dump is a small mod made here: its
  script.on_init runs when it is added to the save. The game runs headless (--benchmark) with a config, mods folder and
  data folder of its own in %TEMP%; %APPDATA%\Factorio and the save are never touched. The 2.1 game loads 2.0 saves.
  Belts carry l = [left lane, right lane], each {item: how many lie on it} at the save. With -Flow the won game is set
  going again for that many ticks and f = [left, right], {item: how many came onto the tile} is counted (flow_ticks says over how long).
  barred holds the water and the cliffs in the chunks round the belts.
  Splitters carry p = [input priority, output priority, filter], inserters with a filter q = [mode, items].

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\dump-layout.ps1 -Save "C:\...\DS 3_28.zip" -Out .claude\runs\layouts\derek.json
#>
param(
  [Parameter(Mandatory = $true)][string]$Save,
  [Parameter(Mandatory = $true)][string]$Out,
  # the force whose base it is
  [string]$Force = "player",
  # how long the base is then let run (ticks) to count what passes over every belt lane; 0: what lies on them only
  [int]$Flow = 0,
  [string]$Factorio = "C:\Program Files (x86)\Steam\steamapps\common\Factorio\bin\x64\factorio.exe"
)
$ErrorActionPreference = "Stop"
$Save = (Resolve-Path -LiteralPath $Save).Path
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("layout-dump-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$mod = Join-Path $work "mods\layout-dump"
$data = Join-Path $work "data"
New-Item -ItemType Directory -Force $mod, $data | Out-Null

'{"name": "layout-dump", "version": "0.1.0", "title": "Layout dump", "author": "AIMod", "factorio_version": "2.1", "dependencies": ["base"]}' |
  Set-Content -Encoding Ascii (Join-Path $mod "info.json")

@'
local SKIP = {character = true, ["entity-ghost"] = true, ["tile-ghost"] = true, ["land-mine"] = true, ["construction-robot"] = true,
  ["logistic-robot"] = true, ["item-request-proxy"] = true, ["cargo-pod"] = true, car = true, ["spider-vehicle"] = true}
local function try(f) local ok, v = pcall(f); if ok then return v end end
local function name_of(v) if v == nil or type(v) == "string" then return v end; return v.name end
-- the tiles outside a building that its pipes lead to, from its centre, as it stands
local function connections(e)
  local out = {}
  for i = 1, try(function() return e.fluids_count end) or 0 do
    for _, c in pairs(try(function() return e.get_fluid_box_pipe_connections(i) end) or {}) do
      if c.connection_type == "normal" then
        out[#out + 1] = {c.target_position.x - e.position.x, c.target_position.y - e.position.y}
      end
    end
  end
  return #out > 0 and out or nil
end
local function xy(v) return v and {v.x or v[1], v.y or v[2]} or nil end
local function kind(p)
  local pole, beacon = p.type == "electric-pole", p.type == "beacon"
  return {t = p.type, w = p.tile_width, h = p.tile_height, electric = p.electric_energy_source_prototype ~= nil,
    supply = (pole or beacon) and try(function() return p.get_supply_area_distance() end) or nil,
    wire = pole and try(function() return p.get_max_wire_distance() end) or nil,
    under = try(function() return p.max_underground_distance end),
    speed = try(function() return p.belt_speed end),
    radius = p.type == "mining-drill" and try(function() return p.get_mining_drill_radius() end) or nil,
    pickup = xy(try(function() return p.inserter_pickup_position end)), drop = xy(try(function() return p.inserter_drop_position end)),
    out = xy(try(function() return p.vector_to_place_result end))}
end
local function filter_name(v) v = name_of(v); if v == nil or type(v) == "string" then return v end; return v.name end
local function lying(e, lane)
  local c = {}
  for _, q in pairs(e.get_transport_line(lane).get_contents()) do c[q.name] = (c[q.name] or 0) + q.count end
  return c
end
local FLOW, STEP = FLOWTICKS, 6
local belts, out = {}, nil
local function finish()
  if FLOW > 0 then
    out.flow_ticks = FLOW
    for _, b in pairs(belts) do b.r.f = b.f end
  end
  helpers.write_file("layout.json", helpers.table_to_json(out))
  log("layout-dump: " .. #out.entities .. " buildings, tick " .. out.tick .. ", ran on to " .. game.tick)
end
-- what lies on the lane now and did not at the last look came in between; an item is on a tile for longer than STEP ticks
local function look(count)
  for _, b in pairs(belts) do
    if b.e.valid then
      for lane = 1, 2 do
        local now, was, f = {}, b.seen[lane], b.f[lane]
        for _, i in pairs(b.e.get_transport_line(lane).get_detailed_contents()) do
          now[i.unique_id] = true
          if count and not was[i.unique_id] then f[i.stack.name] = (f[i.stack.name] or 0) + 1 end
        end
        b.seen[lane] = now
      end
    end
  end
end
script.on_init(function()
  out = {tick = game.tick, kinds = {}, entities = {}, ore = {}}
  local seen = {}
  local surface = game.surfaces[1]
  for _, e in pairs(surface.find_entities_filtered{force = "FORCE"}) do
    if not SKIP[e.type] then
      local r = {n = e.name, x = e.position.x, y = e.position.y, d = e.direction}
      if e.type == "underground-belt" then r.u = e.belt_to_ground_type end
      if e.type == "assembling-machine" or e.type == "furnace" or e.type == "rocket-silo" then
        r.r = name_of(try(function() return (e.get_recipe()) end))
        if not r.r then
          local was = try(function() return e.previous_recipe end)
          r.r = was and name_of(was.name)
        end
      end
      if e.type == "mining-drill" then
        local t = try(function() return e.mining_target end)
        r.m = t and t.name or nil
        local R = (try(function() return e.prototype.get_mining_drill_radius() end) or 2.5) + 2
        local area = {{e.position.x - R, e.position.y - R}, {e.position.x + R, e.position.y + R}}
        for _, o in pairs(surface.find_entities_filtered{type = "resource", area = area}) do
          local k = o.position.x .. "," .. o.position.y
          if not seen[k] then
            seen[k] = true
            out.ore[o.name] = out.ore[o.name] or {}
            table.insert(out.ore[o.name], {o.position.x, o.position.y})
          end
        end
      end
      if e.type ~= "pipe" and e.type ~= "pipe-to-ground" then r.c = connections(e) end
      if e.type == "transport-belt" or e.type == "underground-belt" then
        r.l = {lying(e, 1), lying(e, 2)}
        belts[#belts + 1] = {e = e, r = r, seen = {{}, {}}, f = {{}, {}}}
      elseif e.type == "splitter" then
        r.p = {e.splitter_input_priority, e.splitter_output_priority, filter_name(try(function() return e.splitter_filter end)) or ""}
      elseif e.type == "inserter" and try(function() return e.use_filters end) then
        local items = {}
        for i = 1, e.filter_slot_count do items[#items + 1] = filter_name(try(function() return e.get_filter(i) end)) end
        if #items > 0 then r.q = {e.inserter_filter_mode, items} end
      end
      out.entities[#out.entities + 1] = r
    end
  end
  -- ground no belt can lie on, in the chunks of the belts and next to them
  local chunks, barred = {}, {}
  for _, b in pairs(belts) do
    local cx, cy = math.floor(b.r.x / 32), math.floor(b.r.y / 32)
    for i = -1, 1 do for j = -1, 1 do chunks[(cx + i) .. "," .. (cy + j)] = {cx + i, cy + j} end end
  end
  out.barred = {water = {}, cliff = {}}
  for _, c in pairs(chunks) do
    local area = {{c[1] * 32, c[2] * 32}, {c[1] * 32 + 32, c[2] * 32 + 32}}
    for _, t in pairs(surface.find_tiles_filtered{area = area, collision_mask = "water_tile"}) do table.insert(out.barred.water, {t.position.x, t.position.y}) end
    for _, e in pairs(surface.find_entities_filtered{area = area, type = "cliff"}) do
      local b = e.bounding_box
      for x = math.floor(b.left_top.x), math.ceil(b.right_bottom.x) - 1 do for y = math.floor(b.left_top.y), math.ceil(b.right_bottom.y) - 1 do
        local k = x .. "," .. y
        if not barred[k] then barred[k] = true; table.insert(out.barred.cliff, {x, y}) end
      end end
    end
  end
  -- also of what does not stand any more: the log of the game may have it
  for name, p in pairs(prototypes.entity) do
    if p.items_to_place_this and #p.items_to_place_this > 0 and not SKIP[p.type] then out.kinds[name] = kind(p) end
  end
  for _, r in pairs(out.entities) do out.kinds[r.n] = out.kinds[r.n] or kind(prototypes.entity[r.n]) end
  if FLOW == 0 then finish() return end
  game.set_game_state{game_finished = false}
  look(false)
  local started, done = game.tick, false
  script.on_event(defines.events.on_tick, function(ev)
    if done or (ev.tick - started) % STEP ~= 0 or ev.tick == started then return end
    look(true)
    if ev.tick - started >= FLOW then done = true; finish() end
  end)
end)
'@.Replace("FORCE", $Force).Replace("FLOWTICKS", "$Flow") | Set-Content -Encoding Ascii (Join-Path $mod "control.lua")

@"
[path]
read-data=__PATH__executable__/../../data
write-data=$($data -replace '\\', '/')
"@ | Set-Content -Encoding Ascii (Join-Path $work "config.ini")
# only base and the dump: the expansion's mods off
$gameData = Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Factorio))) "data"
$list = @(@{ name = "base"; enabled = $true }, @{ name = "layout-dump"; enabled = $true })
Get-ChildItem -LiteralPath $gameData -Directory |
  Where-Object { $_.Name -ne "base" -and $_.Name -ne "core" -and (Test-Path (Join-Path $_.FullName "info.json")) } |
  ForEach-Object { $list += @{ name = $_.Name; enabled = $false } }
ConvertTo-Json -Depth 3 @{ mods = $list } | Set-Content -Encoding Ascii (Join-Path $work "mods\mod-list.json")

$log = Join-Path $work "run.log"
$run = @("--config", "`"$(Join-Path $work 'config.ini')`"", "--mod-directory", "`"$(Join-Path $work 'mods')`"",
  "--benchmark", "`"$Save`"", "--benchmark-ticks", "$($Flow + 9)", "--disable-audio")
$p = Start-Process -FilePath $Factorio -ArgumentList $run -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log
$dump = Join-Path $data "script-output\layout.json"
if (-not (Test-Path -LiteralPath $dump)) {
  Get-Content $log | Select-Object -Last 25
  throw "no dump written (exit $($p.ExitCode)); the log: $log"
}
$dir = Split-Path -Parent $Out
if ($dir) { New-Item -ItemType Directory -Force $dir | Out-Null }
Copy-Item -LiteralPath $dump $Out -Force
Get-Content $log | Select-String -Pattern "layout-dump:" | ForEach-Object { $_.Line }
"$Out, $((Get-Item -LiteralPath $Out).Length) bytes"
# (Remove-Item trips over the 8.3 name %TEMP% may have)
[System.IO.Directory]::Delete($work, $true)
