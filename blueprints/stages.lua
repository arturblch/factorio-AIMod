--[[
  What the mod has for each of the solver's milestones (blueprints/
  milestones.lua, which gives their sequence), {<technology> = {...}}. A stage
  is the way from one milestone to the next: the milestone's technologies and
  the prerequisites no earlier stage took. Before a stage gets a build order
  the stage check (util/stage_check.lua) must find nothing missing for it, and
  the order must have the buildings the plan has by then (`need`):
  tests/unit/stages_test.lua fails otherwise, and logs what every stage still
  lacks.

   - order: (optional) the plan of blueprints/orders.lua that plays it, up to
     this milestone; none yet means the stage is still to be developed
   - short: (optional) {key = true} the counts of `need` the order is knowingly
     short of
   - extra: (optional) {item = count} the stage can't do without beside the
     science packs of its research
]]
-- The plan's power and labs feed what the mod has no production blocks for; the order
-- has one steam production block.
local BURNER = {power=true, labs=true};

return {
  ["automation"] = {order="replay", short=BURNER},
  ["electric-mining-drill"] = {order="replay", short=BURNER},
  ["steel-processing"] = {order="replay", short=BURNER},
  ["logistic-science-pack"] = {order="replay", short=BURNER},
  ["oil-gathering"] = {order="replay", short={power=true, labs=true, red=true, green=true}},
  ["rocket-silo"] = {extra={["rocket-silo"]=1, ["rocket-part"]=100}},
};
