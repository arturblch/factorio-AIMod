require 'util'

Nearest = {};

-- Sorts `list` (entities, tables with a position or an entity, or positions) nearest to `from` first and returns it. Each
-- distance is worked out once, not at every comparison: asking an entity where it stands is what costs.
function Nearest.sort(list, from)
  local far = {};
  for i, entry in ipairs(list) do
    far[entry] = util.distance(from, entry.position or (entry.entity and entry.entity.position) or entry);
  end
  table.sort(list, function(a, b) return far[a] < far[b]; end);
  return list;
end
