--[[
  ResourceSource: where an item comes from; each kind has `gather(opts)`, which pushes the tasks that get it. Those the
  ResourceManager keeps (a blueprint, a chest) are also asked `provides_type(type)`, `is_valid()` and `has_output(type)`,
  whether some is ready to be picked up right now.
]]
ResourceSource = {}

function ResourceSource:new(o)
  o = o or {};
  setmetatable(o, self);
  self.__index = self;
  return o;
end
