require 'util/site_map'

--[[
  Router: belts laid as wires on a chip (the planner's chip.js `route` and
  `routeAll`: keep the two in step).

  Router.route(map, n, e, pres): the cheapest belt for net `n` on SiteMap `map`
  from e.s (the tile ahead of the sender's end, the belt leaving it way e.sd) to
  e.g (the tile behind the taker's head, entered way e.gd): A* over (tile,
  direction), a tile 1 (ore Router.ORE: drills want it later), a turn
  Router.TURN more; with n.ug underground pairs, jumping straight 2..UG_MAX
  tiles over anything for UG_PEN more, never right after an exit, nor over
  another pair's end. `pres`: what a tile another net takes costs more
  (math.huge: closed). Directions 0..3 are north, east, south, west.
  Returns {tiles={{x, y, dir, kind}}, ug=, ug_at={[key]=true}} (kind "b" a
  belt, "i"/"o" the entrance and exit of an underground pair) or nil.

  Router.route_all(map, nets, ends_of): every net laid, negotiating the tiles
  they share (PathFinder): heaviest first (n.w), then each round the nets on a
  tile two take are torn up and laid again with that tile dearer (its
  history) and sharing dearer, ITERS rounds; what still shares is laid with
  the others closed, the lighter net giving way.
  A net is {id=, o=, t= (its cells), w=, from=, till=, ug=, path=}.
]]
Router = {TURN=1.5, ORE=3, UG_PEN=4, UG_MAX=5, MARGIN=40, ITERS=8, VISITS=200000, LOOP=12, WIDE=2, FAR=3};

local key = SiteMap.key;
local DXY = {[0]={0, -1}, {1, 0}, {0, 1}, {-1, 0}};
Router.DXY = DXY;
local INF = math.huge;
local abs, min, max, floor = math.abs, math.min, math.max, math.floor;

function Router.route(map, n, e, pres, wide)
  if(not e) then return nil; end
  if(e.direct) then return {tiles={}, ug=0, ug_at={}}; end
  local sx, sy, gx, gy, gd = e.s[1], e.s[2], e.g[1], e.g[2], e.gd;
  if(map:closed(n, sx, sy) or map:closed(n, gx, gy)) then return nil; end
  local M = Router.MARGIN * (wide or 1);
  local x0, x1 = max(map.x0, min(sx, gx) - M), min(map.x1, max(sx, gx) + M);
  local y0, y1 = max(map.y0, min(sy, gy) - M), min(map.y1, max(sy, gy) + M);
  local W2 = x1 - x0 + 1;
  local g, came, jump, done = {}, {}, {}, {};
  local function sid(x, y, d) return ((y - y0) * W2 + (x - x0)) * 4 + d; end
  -- (each tile's cost and whether it is closed, worked out once a search: INF closed)
  local tile_cost = {};
  local function cost(x, y)
    local k = key(x, y);
    local v = tile_cost[k];
    if(v) then return v; end
    if(map:closed(n, x, y)) then
      v = INF;
    else
      local c = map:others(n, k);
      if(c > 0 and pres == INF) then
        v = INF;
      else
        local base = (map.ore[k] and Router.ORE or 1) + (map.hist[k] or 0);
        v = c > 0 and base * (1 + pres * c) or base;
      end
    end
    tile_cost[k] = v;
    return v;
  end
  -- (a net of pipes: pairs reach further and a tile under ground costs less, so less is left to walk round)
  local ug_max, ug_step, ug_pen = n.ug_max or Router.UG_MAX, n.ug_step or 1, n.ug_pen or Router.UG_PEN;
  -- (`h`: what a tile still to go is taken to cost, more than `ug_step` where a long way has to be found at all)
  local per_tile = n.h or ug_step;
  local function h(x, y) return (abs(x - gx) + abs(y - gy)) * per_tile; end
  -- a binary heap of states by f
  local heap, f = {}, {};
  local function push(s, v)
    local j = #heap + 1;
    heap[j], f[j] = s, v;
    while(j > 1) do
      local p = floor(j / 2);
      if(f[p] <= f[j]) then break; end
      heap[p], heap[j], f[p], f[j] = heap[j], heap[p], f[j], f[p];
      j = p;
    end
  end
  local function pop()
    local s, n2 = heap[1], #heap;
    heap[1], f[1] = heap[n2], f[n2];
    heap[n2], f[n2] = nil, nil;
    n2 = n2 - 1;
    local j = 1;
    while(true) do
      local l, r, m = 2 * j, 2 * j + 1, j;
      if(l <= n2 and f[l] < f[m]) then m = l; end
      if(r <= n2 and f[r] < f[m]) then m = r; end
      if(m == j) then break; end
      heap[m], heap[j], f[m], f[j] = heap[j], heap[m], f[j], f[m];
      j = m;
    end
    return s;
  end
  -- A state is a tile and a way, so a path could come round to a tile of its
  -- own to leave it the other way (a loop of a few tiles, to face an underground
  -- entrance): no belt can be laid so.
  local function crosses(x, y, from)
    local t = (y - y0) * W2 + (x - x0);
    local k = from;
    for _ = 1, Router.LOOP do
      if(not k) then return false; end
      if(floor(k / 4) == t) then return true; end
      k = came[k];
    end
    return false;
  end
  local function relax(x, y, nd, c, jumped, from)
    local s = sid(x, y, nd);
    local ng = g[from] + c + ((x == gx and y == gy and nd ~= gd) and Router.TURN or 0);
    -- (with a dearer `h` a tile may be reached cheaper after it was gone on from: what follows it was laid
    -- for the way it was reached then)
    if(ng < (g[s] or INF) and not (n.h and done[s]) and not crosses(x, y, from)) then
      g[s], came[s], jump[s] = ng, from, jumped;
      push(s, ng + h(x, y));
    end
  end
  local s0 = sid(sx, sy, e.sd);
  g[s0] = cost(sx, sy);
  if(g[s0] == INF) then return nil; end
  push(s0, g[s0] + h(sx, sy));
  local goal, visits = nil, 0;
  while(#heap > 0 and visits < Router.VISITS) do
    local k = pop();
    if(not done[k]) then
      done[k] = true;
      visits = visits + 1;
      local d = k % 4;
      local t = (k - d) / 4;
      local x, y = t % W2 + x0, floor(t / W2) + y0;
      if(x == gx and y == gy) then goal = k; break; end
      for nd = 0, 3 do
        if(nd ~= (d + 2) % 4 and not (jump[k] and nd ~= d)) then   -- (an exit sends straight on)
          local nx, ny = x + DXY[nd][1], y + DXY[nd][2];
          if(nx >= x0 and nx <= x1 and ny >= y0 and ny <= y1) then
            local c = cost(nx, ny);
            if(c < INF) then relax(nx, ny, nd, c + (nd ~= d and Router.TURN or 0), false, k); end
          end
        end
      end
      if(n.ug and not jump[k]) then
        local dx, dy = DXY[d][1], DXY[d][2];
        for j = 2, ug_max do
          local bx, by = x + dx * j, y + dy * j;
          if(bx < x0 or bx > x1 or by < y0 or by > y1) then break; end
          if(map:ug_end(n, key(x + dx * (j - 1), y + dy * (j - 1)))) then break; end   -- (another pair's end between)
          if(not (bx == gx and by == gy and d ~= gd)) then
            local c = cost(bx, by);
            if(c < INF) then relax(bx, by, d, c + (j - 1) * ug_step + ug_pen, true, k); end
          end
        end
      end
    end
  end
  local st = Router.stats;
  if(st) then st.calls = st.calls + 1; st.visits = st.visits + visits; if(not goal) then st.fails = st.fails + 1; st.fail_visits = st.fail_visits + visits; end end
  if(not goal) then return nil; end
  local states = {};
  local k = goal;
  while(k) do
    table.insert(states, 1, k);
    k = came[k];
  end
  local tiles, ug_at, ug = {}, {}, 0;
  for j, s in ipairs(states) do
    local d = s % 4;
    local t = (s - d) / 4;
    local x, y = t % W2 + x0, floor(t / W2) + y0;
    local nxt = states[j + 1];
    local dir = nxt and nxt % 4 or gd;
    local kind = (nxt and jump[nxt]) and "i" or (jump[s] and "o" or "b");
    if(kind == "i") then ug = ug + 1; ug_at[key(x, y)] = true; end
    if(kind == "o") then ug_at[key(x, y)] = true; dir = d; end
    tiles[#tiles + 1] = {x, y, dir, kind};
  end
  return {tiles=tiles, ug=ug, ug_at=ug_at};
end

-- A net's belt on its tiles (the router's congestion), and off them.
function Router.put(map, n)
  if(not n.path) then return; end
  for i, t in ipairs(n.path.tiles) do SiteMap.add(map.use, key(t[1], t[2]), n); end
  -- (a branch off the coal bus: the other half of its splitter too)
  if(n.tap) then SiteMap.add(map.use, key(n.tap.sx, n.tap.sy), n); end
end
function Router.take(map, n)
  if(not n.path) then return; end
  for i, t in ipairs(n.path.tiles) do
    SiteMap.remove(map.use, key(t[1], t[2]), function(m) return m == n; end);
  end
  if(n.tap) then SiteMap.remove(map.use, key(n.tap.sx, n.tap.sy), function(m) return m == n; end); end
end

local function heaviest_first(a, b)
  if(a.w ~= b.w) then return a.w > b.w; end
  return a.id < b.id;
end
Router.heaviest_first = heaviest_first;

-- The keys of the tiles of `order`'s paths another net standing with them takes too.
local function shared(map, order)
  local over, any = {}, false;
  for i, n in ipairs(order) do
    for j, t in ipairs(n.path and n.path.tiles or {}) do
      local k = key(t[1], t[2]);
      if(map:others(n, k) > 0) then over[k] = true; any = true; end
    end
  end
  return over, any;
end
local function touching(order, over)
  local torn = {};
  for i, n in ipairs(order) do
    for j, t in ipairs(n.path and n.path.tiles or {}) do
      if(over[key(t[1], t[2])]) then torn[#torn + 1] = n; break; end
    end
  end
  return torn;
end

-- Every net of `nets` laid anew; the rounds of negotiation it took.
function Router.route_all(map, nets, ends_of)
  for i, n in ipairs(nets) do Router.take(map, n); end
  map.hist = {};
  local order = {};
  for i, n in ipairs(nets) do order[i] = n; end
  table.sort(order, heaviest_first);
  local pres, rounds = 0.5, 0;
  for i, n in ipairs(order) do
    n.path = Router.route(map, n, ends_of(n), pres);
    Router.put(map, n);
  end
  while(rounds < Router.ITERS) do
    local over, any = shared(map, order);
    if(not any) then break; end
    for k in pairs(over) do map.hist[k] = (map.hist[k] or 0) + 1; end
    pres = pres * 2;
    local torn = touching(order, over);
    for i, n in ipairs(torn) do Router.take(map, n); end
    for i, n in ipairs(torn) do
      n.path = Router.route(map, n, ends_of(n), pres);
      Router.put(map, n);
    end
    rounds = rounds + 1;
  end
  local over, any = shared(map, order);
  if(any) then
    local torn = touching(order, over);
    for i, n in ipairs(torn) do Router.take(map, n); end
    for i, n in ipairs(torn) do
      n.path = Router.route(map, n, ends_of(n), INF);
      Router.put(map, n);
    end
  end
  return rounds;
end

return Router;
