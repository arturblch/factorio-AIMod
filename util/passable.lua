local IMPASSABLE = {["out-of-map"]=true, ["deepwater"]=true, ["deepwater-green"]=true, ["water"]=true, ["water-green"]=true};

function isTilePassable(tile)
  return not IMPASSABLE[tile.name];
end
