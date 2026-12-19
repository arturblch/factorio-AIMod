require 'util/ratios'
require 'util/site_map'

--[[
  Capacity: how much a map can be made to mine, worked out from its ore tiles and not from what stands. The
  numbers a plan of the base is cut by before it is cut: how many electric drills a patch holds, the ore a second
  they bring, the furnaces and furnace lines that ore keeps busy, and whether the patches near the landing hold
  what the speedrun had at a milestone. A rule of the plan, not of the bot: nothing is built from it yet; it says
  what the ground allows, so that the order of stages and the ground held for later (`reserve`) can follow it.
  The planner's `capacity()` in tools/planner/planner.js is the same count (keep the two in step).

  A patch is a run of tiles of one ore, tiles two or fewer apart (Plan:ores: `own` is its set of tile keys). Drills
  stand as the replay's columns do: two columns four tiles apart with a belt between them (every 7 tiles across,
  every 3 down, `GRID`), the grid offset that holds most. `fit` counts a drill whose centre tile is on the patch,
  `strict` one whose whole 5x5 mining area is this ore (what the plan counts as placed; the bot puts a drill up
  with any of it). Rates are at full work, no mining productivity (util/ratios.lua).
]]
Capacity = {};

local floor, ceil, max, sqrt = math.floor, math.ceil, math.max, math.sqrt;
local key = SiteMap.key;

-- (tiles between the columns' starts across, rows between drills down, the offset of the second column)
Capacity.GRID = {across=7, down=3, columns={0, 4}};
Capacity.DRILL = "electric-mining-drill";
-- Furnaces in a line: 24 stone furnaces keep 7.5 ore/s busy, one lane of a belt (blueprints/CLAUDE.md "drill pair").
Capacity.LINE = 24;

-- What smelts an ore: the recipe and the plate it makes (the furnaces' product is one plate an ore).
Capacity.SMELT = {
  ["iron-ore"]={recipe="iron-plate", item="iron-plate"},
  ["copper-ore"]={recipe="copper-plate", item="copper-plate"},
};

-- Electric drills the replay has standing at each milestone, by ore (STAGES.md, the "now" of its electric drill
-- stages up to the milestone's minute; milestones.lua only counts burner ones). Nothing listed: none needed yet.
Capacity.NEED = {
  ["steel-processing"]={["iron-ore"]=30, ["copper-ore"]=8, coal=12},
  ["logistic-science-pack"]={["iron-ore"]=60, ["copper-ore"]=52, coal=49},
  ["oil-gathering"]={["iron-ore"]=161, ["copper-ore"]=52, coal=49, stone=20},
  ["chemical-science-pack"]={["iron-ore"]=161, ["copper-ore"]=52, coal=49, stone=20},
  ["processing-unit"]={["iron-ore"]=161, ["copper-ore"]=183, coal=50, stone=20},
  ["utility-science-pack"]={["iron-ore"]=161, ["copper-ore"]=183, coal=50, stone=20},
  ["rocket-fuel"]={["iron-ore"]=305, ["copper-ore"]=183, coal=50, stone=20},
  ["rocket-silo"]={["iron-ore"]=305, ["copper-ore"]=183, coal=50, stone=20},
};

-- The drills a patch holds as `Capacity.GRID` lays them: fit, strict. `ore_at(x, y)` is the ore of a tile (nil:
-- none), `patch` is {ore=, x0=, y0=, x1=, y1=, own=<set of tile keys>}.
function Capacity.fit(patch, ore_at)
  local g = Capacity.GRID;
  local own, name = patch.own, patch.ore;
  local function clean(cx, cy)
    for dx = -2, 2 do
      for dy = -2, 2 do
        if(ore_at(cx + dx, cy + dy) ~= name) then return false; end
      end
    end
    return true;
  end
  local fit, strict = 0, 0;
  for ox = 0, g.across - 1 do
    for oy = 0, g.down - 1 do
      local f, s = 0, 0;
      for x = patch.x0 - 3 + ox, patch.x1 + 1, g.across do
        for i, col in ipairs(g.columns) do
          for y = patch.y0 - 3 + oy, patch.y1 + 1, g.down do
            local cx, cy = x + col + 1, y + 1;
            if(own[key(cx, cy)]) then
              f = f + 1;
              if(clean(cx, cy)) then s = s + 1; end
            end
          end
        end
      end
      fit, strict = max(fit, f), max(strict, s);
    end
  end
  return fit, strict;
end

-- Items a second one drill mines of an ore tile (util/ratios.lua).
function Capacity.drill_rate(ore, drill)
  return Ratios.drill(drill or Capacity.DRILL, ore);
end

-- Every patch with what it holds, nearest the landing {x, y} first:
-- {ore=, dist=, x0=, y0=, x1=, y1=, tiles=, fit=, strict=, ore_s=} (ore_s: what `fit` drills mine a second).
-- Crude oil is no drill's: a pumpjack's, left out.
function Capacity.of_patches(patches, ore_at, landing, drill)
  local list = {};
  for i, p in ipairs(patches) do
    if(p.ore ~= "crude-oil") then
      local fit, strict = Capacity.fit(p, ore_at);
      list[#list + 1] = {ore=p.ore, dist=sqrt((p.cx - landing[1]) ^ 2 + (p.cy - landing[2]) ^ 2),
        x0=p.x0, y0=p.y0, x1=p.x1, y1=p.y1, tiles=p.n, fit=fit, strict=strict,
        ore_s=fit * Capacity.drill_rate(p.ore, drill)};
    end
  end
  table.sort(list, function(a, b)
    if(a.dist ~= b.dist) then return a.dist < b.dist; end
    return a.x0 * 100000 + a.y0 < b.x0 * 100000 + b.y0;
  end);
  return list;
end

-- The patches of each ore, nearest first, with what the first n of them hold together:
-- {[ore] = {patches = {...}, fit = {n -> drills of the first n}, ore_s = {n -> ore a second}}}.
function Capacity.by_ore(list)
  local out = {};
  for i, p in ipairs(list) do
    local o = out[p.ore];
    if(not o) then o = {patches={}, fit={}, strict={}, ore_s={}}; out[p.ore] = o; end
    local n = #o.patches + 1;
    o.patches[n] = p;
    o.fit[n] = (o.fit[n - 1] or 0) + p.fit;
    o.strict[n] = (o.strict[n - 1] or 0) + p.strict;
    o.ore_s[n] = (o.ore_s[n - 1] or 0) + p.ore_s;
  end
  return out;
end

-- What `ore_s` of an ore a second keeps busy of `furnace`: {furnaces=, lines=, plates_s=}, `plates_s` what
-- `furnaces` of them make out of it (all of the ore when they take it). nil for an ore nothing smelts.
function Capacity.smelting(ore, ore_s, furnace)
  local s = Capacity.SMELT[ore];
  if(not s) then return nil; end
  furnace = furnace or "stone-furnace";
  local per = Ratios.uses(furnace, s.recipe, ore);
  local n = ceil(ore_s / per - 1e-9);
  return {furnaces=n, lines=ceil(n / Capacity.LINE - 1e-9), plates_s=ore_s, per_furnace=per, item=s.item};
end

-- Plates a second `lines` furnace lines make of `furnace` (the ceiling of a smelting that has no ore short).
function Capacity.line_plates(ore, lines, furnace)
  local s = Capacity.SMELT[ore];
  if(not s) then return 0; end
  return lines * Capacity.LINE * Ratios.makes(furnace or "stone-furnace", s.recipe, s.item);
end

-- Whether the ore the map holds meets the replay's drills at `tech`: one row per ore the replay mines then,
-- {ore=, need=, fit=, strict=, ok=} over the patches `by_ore` holds (all of them, far ones too), and `near`: how many
-- of the nearest patches it takes to reach `need` (nil: never).
function Capacity.check(by_ore, tech)
  local rows = {};
  local need = Capacity.NEED[tech] or {};
  local names = {};
  for ore in pairs(need) do names[#names + 1] = ore; end
  table.sort(names);
  for i, ore in ipairs(names) do
    local o = by_ore[ore];
    local total = o and #o.patches > 0 and o.fit[#o.patches] or 0;
    local near;
    for n = 1, o and #o.patches or 0 do
      if(o.fit[n] >= need[ore]) then near = n; break; end
    end
    rows[#rows + 1] = {ore=ore, need=need[ore], fit=total, strict=o and #o.patches > 0 and o.strict[#o.patches] or 0,
      ok=total >= need[ore], near=near, dist=near and o.patches[near].dist or nil};
  end
  return rows;
end

-- The report as lines for the log: each patch (ore, distance, drills, ore a second, plates a line of stone furnaces
-- of it keeps busy), then per milestone the ore the replay needs against what the map holds.
function Capacity.report(list)
  local lines = {};
  for i, p in ipairs(list) do
    if(p.fit >= 4) then
      lines[#lines + 1] = string.format("  %-11s %4d tiles away: %3d drills (%3d on clean ore), %5.1f ore/s", p.ore, floor(p.dist + 0.5),
        p.fit, p.strict, p.ore_s);
    end
  end
  local by = Capacity.by_ore(list);
  local techs = {};
  for tech in pairs(Capacity.NEED) do techs[#techs + 1] = tech; end
  table.sort(techs);
  for i, tech in ipairs(techs) do
    local short = {};
    for j, r in ipairs(Capacity.check(by, tech)) do
      if(not r.ok) then short[#short + 1] = string.format("%s %d of %d", r.ore, r.fit, r.need); end
    end
    if(#short > 0) then lines[#lines + 1] = "  short for " .. tech .. ": " .. table.concat(short, ", "); end
  end
  return lines;
end
