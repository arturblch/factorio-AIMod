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
  another pair's end (of pipes that stand, `map.ends`, only one along the same line). `pres`: what a tile another net takes costs more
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
local min, max, floor = math.min, math.max, math.floor;

-- The ways of a path's last moves are kept as a number, a digit of base 4 each, the last one lowest: as many moves as
-- a loop back to a tile of its own can have before the one that closes it (Router.LOOP - 1).
local LAST = 4 ^ (Router.LOOP - 1);
local LOW = 4 ^ 6;
-- BACK[d][the last six moves], BACK[d][LOW + those before]: whether one of them went the way against d. Made when first
-- asked for.
local BACK;
local function moves_back()
  local back = {};
  for d = 0, 3 do
    back[d] = {};
    for first, digits in pairs({[0]=6, [LOW]=Router.LOOP - 7}) do
      for v = 0, 4 ^ digits - 1 do
        local found, left = false, v;
        for _ = 1, digits do found, left = found or left % 4 == (d + 2) % 4, floor(left / 4); end
        back[d][first + v] = found;
      end
    end
  end
  return back;
end

-- The window belt `e` is looked for in: x0, y0, x1, y1.
function Router.window(map, e, wide)
  local M, sx, sy, gx, gy = Router.MARGIN * (wide or 1), e.s[1], e.s[2], e.g[1], e.g[2];
  return max(map.x0, min(sx, gx) - M), max(map.y0, min(sy, gy) - M), min(map.x1, max(sx, gx) + M), min(map.y1, max(sy, gy) + M);
end

-- The tiles of a window for net n, numbered along its rows with a rim round it as wide as the longest jump, closed: so a
-- move is one addition (STEP) and needs no look at the edge. Returns `cost`, what each costs (INF: closed), and `ends`,
-- those with an end of another net's pair (true; 0 or 1: SiteMap's `ends`, in the way only of a pair that goes the same way,
-- d % 2), both filled by look(t), once a search; STEP, W and the first tile's place.
local function ground(map, n, pres, x0, y0, x1, y1)
  local ORE, ug_max = Router.ORE, n.ug_max or Router.UG_MAX;
  local W, ox, oy = x1 - x0 + 1 + 2 * ug_max, x0 - ug_max, y0 - ug_max;
  local cost, ends = {}, {};
  local function look(t)
    local x = t % W;
    local y = (t - x) / W + oy;
    x = x + ox;
    local v = INF;
    if(x >= x0 and x <= x1 and y >= y0 and y <= y1) then
      local k = key(x, y);
      local c = 0;
      ends[t] = map.ends[k];
      if(map.use[k]) then
        c = map:others(n, k);
        if(map:ug_end(n, k)) then ends[t] = true; end
      end
      if(not (c > 0 and pres == INF) and not map:shut_at(n, k)) then
        v = (map.ore[k] and ORE or 1) + (map.hist[k] or 0);
        if(c > 0) then v = v * (1 + pres * c); end
      end
    end
    cost[t] = v;
    return v;
  end
  return cost, ends, look, {[0]=-W, 1, W, -1}, W, ox, oy;
end

function Router.route(map, n, e, pres, wide)
  if(not e) then return nil; end
  if(e.direct) then return {tiles={}, ug=0, ug_at={}}; end
  local sx, sy, gx, gy, gd = e.s[1], e.s[2], e.g[1], e.g[2], e.gd;
  if(map:closed(n, sx, sy) or map:closed(n, gx, gy)) then return nil; end
  local TURN, LOOP = Router.TURN, Router.LOOP;
  -- (a net of pipes: pairs reach further and a tile under ground costs less, so less is left to walk round)
  local ug_max, ug_step, ug_pen = n.ug_max or Router.UG_MAX, n.ug_step or 1, n.ug_pen or Router.UG_PEN;
  -- (`h`: what a tile still to go is taken to cost, more than `ug_step` where a long way has to be found at all)
  local per_tile = n.h or ug_step;
  local cost, ends, look, STEP, W, ox, oy = ground(map, n, pres, Router.window(map, e, wide));
  local goal_x, goal_y = gx - ox, gy - oy;
  local goal_t = goal_y * W + goal_x;
  -- A state is a tile and the way it was entered, t * 4 + d. g: what it costs to get there, negative once it was gone on
  -- from. came: the state before (0: none), whether by a jump, the last moves, as one number.
  local g, came = {}, {};
  local JUMP = LAST;
  local FROM = 2 * JUMP;
  local heap, f, size = {}, {}, 0; -- a binary heap of states by f
  BACK = BACK or moves_back();
  -- State (t, d) reached for v from state k, unless that comes round to a tile of its own to leave it the other way
  -- (a loop of a few tiles, to face an underground entrance): no belt can be laid so.
  local function reach(t, d, v, k, moves, jumped)
    local s, low = t * 4, moves % LOW;
    if(BACK[d][low] or BACK[d][LOW + (moves - low) / LOW]) then -- (no way comes round without a move against this one)
      local p = k;
      for _ = 1, LOOP do
        if(p >= s and p < s + 4) then return; end
        p = came[p];
        p = (p - p % FROM) / FROM;
        if(p == 0) then break; end
      end
    end
    s = s + d;
    g[s], came[s] = v, k * FROM + jumped + (moves * 4 + d) % LAST;
    local hx = t % W;
    local hy = (t - hx) / W - goal_y;
    hx = hx - goal_x;
    v = v + ((hx < 0 and -hx or hx) + (hy < 0 and -hy or hy)) * per_tile;
    size = size + 1;
    local j = size;
    while(j > 1) do
      local p = (j - j % 2) / 2;
      local fp = f[p];
      if(fp <= v) then break; end
      heap[j], f[j] = heap[p], fp;
      j = p;
    end
    heap[j], f[j] = s, v;
  end
  local start = (sy - oy) * W + sx - ox;
  -- (the tile at the goal may be another belt's: then there is no need to go anywhere)
  if(look(start) == INF or look(goal_t) == INF) then return nil; end
  reach(start, e.sd, cost[start], 0, e.sd * (LAST - 1) / 3, 0);
  local goal, visits = nil, 0;
  while(size > 0 and visits < Router.VISITS) do
    local k, last, v = heap[1], heap[size], f[size];
    size = size - 1;
    local j, l = 1, 2;
    while(l <= size) do
      local fl = f[l];
      if(l < size and f[l + 1] < fl) then l = l + 1; fl = f[l]; end
      if(fl >= v) then break; end
      heap[j], f[j] = heap[l], fl;
      j, l = l, 2 * l;
    end
    heap[j], f[j] = last, v;
    local gk = g[k];
    if(gk > 0) then
      g[k] = -gk;
      visits = visits + 1;
      local d = k % 4;
      local t = (k - d) / 4;
      if(t == goal_t) then goal = k; break; end
      local moves = came[k] % FROM;
      local jumped = moves >= JUMP;
      if(jumped) then moves = moves - JUMP; end
      for nd = 0, 3 do
        if(nd == d or not (jumped or nd == (d + 2) % 4)) then   -- (an exit sends straight on)
          local u = t + STEP[nd];
          local c = cost[u] or look(u);
          if(c < INF) then
            c = gk + (nd == d and c or c + TURN);
            if(u == goal_t and nd ~= gd) then c = c + TURN; end
            local was = g[u * 4 + nd];
            if(not was or c < was) then reach(u, nd, c, k, moves, 0); end
          end
        end
      end
      if(n.ug and not jumped) then
        local u = t + STEP[d];
        for m = 2, ug_max do
          if(ends[u] and ends[u] ~= (d + 1) % 2) then break; end   -- (another pair's end between)
          u = u + STEP[d];
          local c = cost[u] or look(u);
          if(c < INF and not (u == goal_t and d ~= gd)) then
            c = gk + (c + (m - 1) * ug_step + ug_pen);
            local was = g[u * 4 + d];
            if(not was or c < was) then reach(u, d, c, k, moves, JUMP); end
          end
        end
      end
    end
  end
  local st = Router.stats;
  if(st) then st.calls = st.calls + 1; st.visits = st.visits + visits; if(not goal) then st.fails = st.fails + 1; st.fail_visits = st.fail_visits + visits; end end
  if(not goal) then return nil; end
  local states, jumps = {}, {}; -- (from the goal back)
  local s = goal;
  while(s ~= 0) do
    states[#states + 1] = s;
    jumps[#states] = came[s] % FROM >= JUMP;
    s = (came[s] - came[s] % FROM) / FROM;
  end
  local tiles, ug_at, ug = {}, {}, 0;
  for i = #states, 1, -1 do
    local d = states[i] % 4;
    local t = (states[i] - d) / 4;
    local x, y = t % W + ox, floor(t / W) + oy;
    local dir = i > 1 and states[i - 1] % 4 or gd;
    local kind = i > 1 and jumps[i - 1] and "i" or (jumps[i] and "o" or "b");
    if(kind == "i") then ug = ug + 1; ug_at[key(x, y)] = true; end
    if(kind == "o") then ug_at[key(x, y)] = true; dir = d; end
    tiles[#tiles + 1] = {x, y, dir, kind};
  end
  return {tiles=tiles, ug=ug, ug_at=ug_at};
end

-- Where a belt of net n could get to from its start within the window at all, what others take closed: a function of
-- x, y. No Router.route in that window, or in a part of it, finds a way to a tile it is false for.
function Router.reach(map, n, e, x0, y0, x1, y1)
  local cost, ends, look, STEP, W, ox, oy = ground(map, n, INF, x0, y0, x1, y1);
  local ug_max = n.ug_max or Router.UG_MAX;
  local got, seen, states, size = {}, {}, {}, 0; -- (a state as in Router.route)
  local function add(t, d)
    local s = t * 4 + d;
    if(not seen[s] and (cost[t] or look(t)) < INF) then
      got[t], seen[s], size = true, true, size + 1;
      states[size] = s;
    end
  end
  add((e.s[2] - oy) * W + e.s[1] - ox, e.sd);
  local i = 1;
  while(i <= size) do
    local d = states[i] % 4;
    local t = (states[i] - d) / 4;
    for nd = 0, 3 do
      if(nd ~= (d + 2) % 4) then add(t + STEP[nd], nd); end
    end
    local u = t + STEP[d];
    for m = 2, n.ug and ug_max or 0 do
      if(ends[u] and ends[u] ~= (d + 1) % 2) then break; end
      u = u + STEP[d];
      if((cost[u] or look(u)) < INF) then
        got[u] = true;
        add(u + STEP[d], d); -- (an exit sends straight on)
      end
    end
    i = i + 1;
  end
  return function(x, y) return x >= x0 and x <= x1 and y >= y0 and y <= y1 and got[(y - oy) * W + x - ox] == true; end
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
