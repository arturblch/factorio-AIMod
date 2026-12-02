--[[
  Which rules (controllers/rules.lua) each stage of development plays with:
  true plays the rule, false leaves it out. An order names its set (`rules` in
  blueprints/orders.lua), one without plays "all". Every set lists every rule,
  so what a stage plays is read here in one place.
]]
return {
  all = {
    refuel = true,
    refuel_little_by_hand = true,
    empty_coal = true,
    research = true,
    research_after_module = true,
    build_next = true,
    research_topup = true,
    start_fuel = true,
    build_beside_own = true,
    pickup = true,
    wait_fetch = true,
    wait_mine = true,
    hand_smelt = true,
  },
  -- the burner opening: burner drills and stone furnaces, nothing researched
  opening = {
    refuel = true,
    refuel_little_by_hand = true,
    empty_coal = true,
    research = false,
    research_after_module = false,
    build_next = true,
    research_topup = false,
    start_fuel = true,
    build_beside_own = true,
    pickup = true,
    wait_fetch = true,
    wait_mine = true,
    hand_smelt = true,
  },
};
