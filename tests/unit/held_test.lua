local T = require 'tests/lib/testing'
local Held = require 'tests/held'

local function machine(status, lacks)
  return {pack="automation-science-pack", status=status, rate=0.1, lacks=lacks or {}}
end

T.describe("Held: what held a milestone", function()
  T.it("counts the research of a milestone, triggers left out", function()
    local needs = Held.needs({"steam-power", "logistic-science-pack"})
    T.eq(needs.packs["automation-science-pack"], 75, "red packs")
    T.near(needs.lab_seconds, 375, 1e-9, "75 units of 5 s")
  end)

  T.it("says what the machines lacked and whether the bot carried it", function()
    local state = Held.new(0)
    local copper = {{name="copper-plate", carried=true}}
    for i = 1, 60 do
      Held.sample(state, {"missing_science_packs", "working"}, {
        machine("working"), machine("item_ingredient_shortage", copper), machine("item_ingredient_shortage", copper)}, 1)
    end
    local lines = Held.lines(state, "logistic-science-pack", 32 * 3600, true,
      {packs={["automation-science-pack"]=75}, lab_seconds=375}, {["automation-science-pack"]=6})
    T.eq(#lines, 2)
    T.eq(lines[1], "held logistic-science-pack: took 32.0 min, its research alone 4.2 min; labs (2): " ..
      "missing_science_packs 50%, working 50%")
    T.eq(lines[2], "held   automation-science-pack: needs 75, made 6 of 18 the machines could (3 now): " ..
      "lacks copper-plate 67% (bot had it 100% of that), working 33%")
  end)

  T.it("says what the machines on the way to a pack lacked", function()
    local state = Held.new(0)
    local iron = {{name="iron-plate", carried=false}}
    for i = 1, 10 do
      Held.sample(state, {}, {}, 1, {{pack="inserter", status="item_ingredient_shortage", rate=0.5, lacks=iron}})
    end
    local lines = Held.lines(state, "oil-gathering", 3600, false, {packs={}, lab_seconds=0}, {})
    T.eq(lines[2], "held   inserter (made on the way, 1 now): lacks iron-plate 100% (bot had it 0% of that)")
  end)

  -- a run carried on from a save may sample at another pace than the one that made it
  T.it("weighs a sample by the seconds it stands for", function()
    local state = Held.new(0)
    Held.sample(state, {"working"}, {}, 1)
    Held.sample(state, {"missing_science_packs"}, {}, 4)
    local lines = Held.lines(state, "oil-gathering", 3600, false, {packs={}, lab_seconds=0}, {})
    T.truthy(lines[1]:find("missing_science_packs 80%, working 20%", 1, true), lines[1])
  end)

  T.it("names a pack no machine makes", function()
    local state = Held.new(0)
    Held.sample(state, {}, {}, 1)
    local lines = Held.lines(state, "oil-gathering", 3600, false, {packs={["logistic-science-pack"]=685}, lab_seconds=100}, {})
    T.truthy(lines[1]:find("not reached after 1.0 min", 1, true))
    T.truthy(lines[1]:find("its research alone n/a", 1, true))
    T.eq(lines[2], "held   logistic-science-pack: needs 685, no machine makes it (made 0)")
  end)
end)
