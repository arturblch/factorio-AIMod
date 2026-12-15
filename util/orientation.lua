--[[
  Orientation: how a blueprint is turned and mirrored, and which way a base's lines run.

  An orientation is {turns=0..3, mirror=bool}: the layout is first flipped left-right (x -> -x),
  then turned clockwise by `turns` quarters (a point (x, y) goes to (-y, x), a direction
  d to d + 4, in the game's 16 to a turn). Every blueprint of the library is drawn with its belt
  line running south, so turns = 0, 1, 2, 3 make the lines run south, west, north, east
  (tools/planner/planner.js does the same: `turned`, `mirrored`, ORIENTS). A mirror flips the
  layout across the line, the way the line runs stays.

  The base has one orientation (storage.orientation, set when the bot is set up): every blueprint
  is built turned that way (BlueprintLibrary.get).
]]
Orientation = {};

local LINE = {[0]={0, 1}, [1]={-1, 0}, [2]={0, -1}, [3]={1, 0}};

-- The orientation `o` ({turns=, mirror=} or nil) with its fields in range.
function Orientation.normal(o)
  return {turns=((o and o.turns) or 0) % 4, mirror=(o and o.mirror) and true or false};
end

function Orientation.is_identity(o)
  return not o or ((o.turns or 0) % 4 == 0 and not o.mirror);
end

function Orientation.key(o)
  local n = Orientation.normal(o);
  return n.turns .. (n.mirror and "m" or "");
end

-- Every orientation, `turns` quarters (not mirrored) first.
function Orientation.all(turns)
  local list = {};
  for k, mirror in ipairs({false, true}) do
    for t = 0, 3 do list[#list + 1] = {turns=((turns or 0) + t) % 4, mirror=mirror}; end
  end
  return list;
end

-- The point {x=, y=} (or {x, y}) of a layout, in the orientation `o`.
function Orientation.point(p, o)
  local n = Orientation.normal(o);
  local x, y = p.x or p[1], p.y or p[2];
  if(n.mirror) then
    x = -x;
  end
  for i = 1, n.turns do
    x, y = -y, x;
  end
  return {x=x + 0, y=y + 0}; -- (+ 0: no -0)
end

-- The direction `d` (defines.direction, 16 to a turn) in the orientation `o`.
function Orientation.direction(d, o)
  local n = Orientation.normal(o);
  d = d or 0;
  if(n.mirror) then
    d = (16 - d) % 16;
  end
  return (d + 4 * n.turns) % 16;
end

-- The unit vector the lines of a base in orientation `o` run along: {x, y}.
function Orientation.line(o)
  local v = LINE[Orientation.normal(o).turns];
  return {x=v[1], y=v[2]};
end

function Orientation.across(o, x, y)
  local v = Orientation.line(o);
  return x * v.y - y * v.x;
end

-- The unit vector across the lines (the one `across` grows along).
function Orientation.side(o)
  local v = Orientation.line(o);
  return {x=v.y, y=-v.x};
end

-- The orientation of the base being played: storage.orientation, or none turned.
function Orientation.base()
  return Orientation.normal(storage and storage.orientation);
end

return Orientation;
