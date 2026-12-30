local T = require 'tests/lib/testing'

-- util/router.lua on a SiteMap made by hand: no surface needed.
T.describe("Router", function()
  local INF = math.huge
  local function grid() return SiteMap.new{ x0 = 0, y0 = 0, x1 = 20, y1 = 20 } end
  local function net(id, ug) return { id = id, from = 0, till = INF, ug = ug, o = {}, t = {}, w = 1 } end
  local function wall(map, x, y0, y1)
    for y = y0, y1 do map.blocked[SiteMap.key(x, y)] = true end
  end
  local function turns(path)
    local n = 0
    for i = 2, #path.tiles do
      if path.tiles[i][3] ~= path.tiles[i - 1][3] then n = n + 1 end
    end
    return n
  end
  local function kinds(path)
    local k = {}
    for _, t in ipairs(path.tiles) do k[t[4]] = (k[t[4]] or 0) + 1 end
    return k
  end

  T.it("lays a straight belt between two tiles in line", function()
    local path = Router.route(grid(), net("a"), { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }, INF)
    T.truthy(path, "a way")
    T.eq(#path.tiles, 9, "nine tiles")
    T.eq(turns(path), 0, "no turn")
    T.eq(path.tiles[#path.tiles][3], 1, "into the head the way it faces")
  end)

  T.it("goes round what stands in the way and never over it", function()
    local map = grid()
    wall(map, 6, 0, 8)
    local path = Router.route(map, net("a"), { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }, INF)
    T.truthy(path, "a way")
    for _, t in ipairs(path.tiles) do T.falsy(t[1] == 6 and t[2] <= 8, "not on the wall") end
    T.truthy(#path.tiles > 9, "longer than straight")
  end)

  T.it("takes the way with the fewest turns of those as short", function()
    local path = Router.route(grid(), net("a"), { s = { 2, 2 }, sd = 1, g = { 8, 8 }, gd = 2 }, INF)
    T.truthy(path, "a way")
    T.eq(#path.tiles, 13, "as short as can be")
    T.eq(turns(path), 1, "one turn")
  end)

  T.it("goes under a wall only with underground belts", function()
    local map = grid()
    wall(map, 6, 0, 20)
    T.eq(Router.route(map, net("a", false), { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }, INF), nil, "no way without")
    local path = Router.route(map, net("b", true), { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }, INF)
    T.truthy(path, "a way under it")
    T.eq(path.ug, 1, "one pair")
    T.same({ kinds(path).i, kinds(path).o }, { 1, 1 }, "an entrance and an exit")
    for _, t in ipairs(path.tiles) do T.falsy(t[1] == 6, "nothing on the wall") end
  end)

  -- (pipes: an end joins the nearest one that looks its way, whoever laid it)
  T.it("jumps over an end of a pair that stands only across its line", function()
    for along = 0, 1 do
      local map = grid()
      wall(map, 6, 0, 20)
      map.ends[SiteMap.key(6, 5)] = along
      local e = { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }
      local path = Router.route(map, net("a", true), e, INF)
      T.truthy(path, "a way")
      local rows = {}
      for _, t in ipairs(path.tiles) do if t[4] == "i" then rows[#rows + 1] = t[2] end end
      T.eq(#rows, 1, "one pair")
      T.eq(rows[1] == 5, along == 0, "under the wall in row " .. rows[1])
      for y = 0, 20 do map.ends[SiteMap.key(6, y)] = along end
      T.eq(Router.route(map, net("a", true), e, INF) ~= nil, along == 0, "with one in every row")
      T.eq(Router.reach(map, net("a", true), e, 0, 0, 20, 20)(10, 5), along == 0, "reach says the same")
    end
  end)

  -- a belt can't turn back on its own tile to face the way an underground entrance wants
  T.it("never crosses itself to turn into an underground entrance", function()
    local map = grid()
    for x = 0, 20 do map.blocked[SiteMap.key(x, 6)] = true end
    -- a pocket to turn in, and the ground below the nearest columns taken
    for x = 0, 20 do map.blocked[SiteMap.key(x, 3)] = true end
    wall(map, 6, 0, 5)
    wall(map, 8, 7, 12)
    wall(map, 10, 6, 12)
    local path = Router.route(map, net("a", true), { s = { 10, 5 }, sd = 2, g = { 10, 14 }, gd = 2 }, INF)
    T.truthy(path, "a way")
    local on = {}
    for _, t in ipairs(path.tiles) do
      local k = SiteMap.key(t[1], t[2])
      T.falsy(on[k], "tile " .. t[1] .. "," .. t[2] .. " twice")
      on[k] = true
    end
  end)

  T.it("makes two crossing belts share no tile and repeats itself", function()
    local function lay()
      local map = grid()
      local a, b = net("a", true), net("b", true)
      a.w, b.w = 2, 1
      local ends = { [a] = { s = { 0, 5 }, sd = 1, g = { 12, 5 }, gd = 1 }, [b] = { s = { 6, 0 }, sd = 2, g = { 6, 12 }, gd = 2 } }
      Router.route_all(map, { a, b }, function(n) return ends[n] end)
      return a, b
    end
    local a, b = lay()
    T.truthy(a.path and b.path, "both laid")
    local on = {}
    for _, t in ipairs(a.path.tiles) do on[SiteMap.key(t[1], t[2])] = true end
    for _, t in ipairs(b.path.tiles) do T.falsy(on[SiteMap.key(t[1], t[2])], "no tile of both") end
    T.truthy(a.path.ug + b.path.ug >= 1, "one goes under the other")
    local a2, b2 = lay()
    T.same(a2.path.tiles, a.path.tiles, "the same again")
    T.same(b2.path.tiles, b.path.tiles, "the same again")
  end)

  -- (Plan:cut_off asks for no way where it says no)
  T.it("tells what a belt can't get to, and never of a tile a way is found to", function()
    local seed, ways, cut = 7, 0, 0
    for i = 1, 20 do
      local map = grid()
      for x = 0, 20 do
        for y = 0, 20 do
          seed = seed * 16807 % 2147483647
          if seed % 100 < 45 and not (x == 10 and y == 10) then map.blocked[SiteMap.key(x, y)] = true end
        end
      end
      local n = net("a", i % 2 == 0)
      local function to(x, y) return { s = { 10, 10 }, sd = i % 4, g = { x, y }, gd = 1 } end
      local can = Router.reach(map, n, to(10, 10), Router.window(map, to(10, 10)))
      for x = 0, 20, 3 do
        for y = 0, 20, 3 do
          local way = Router.route(map, n, to(x, y), INF)
          if way then ways = ways + 1 end
          if not can(x, y) then cut = cut + 1; T.falsy(way, "map " .. i .. ": a way to " .. x .. "," .. y) end
        end
      end
    end
    T.truthy(ways > 100 and cut > 100, ways .. " found, " .. cut .. " cut off")
  end)

  T.it("keeps a belt off the time it does not stand with another", function()
    local map = grid()
    map.bld[SiteMap.key(6, 5)] = { { id = "later", from = 5, till = INF } }
    local early = net("a")
    early.till = 5
    local path = Router.route(map, early, { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }, INF)
    T.eq(#path.tiles, 9, "a building that comes after it is gone is no obstacle")
    local path2 = Router.route(map, net("b"), { s = { 2, 5 }, sd = 1, g = { 10, 5 }, gd = 1 }, INF)
    T.truthy(#path2.tiles > 9, "one standing with it is")
  end)
end)
