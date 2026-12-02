-- Written by tools/replay-milestones.py from the speedrun replay (STAGES.md):
-- the milestones, the researches it finishes, in its sequence. `minute` is
-- when the replay finishes one, `research` what it researches for it (since
-- the milestone before) and `need` the buildings of the replay standing by then
-- that the mod counts: burner drills by ore, stone furnaces on burner drills,
-- labs, red and green science assembling machines, and the power in kW.
return {
  {tech="automation", minute=8.4,
   research={"steam-power", "electronics", "automation-science-pack", "automation"},
   need={["coal"]=24, ["copper"]=8, ["furnaces"]=24, ["iron"]=16, ["labs"]=1, ["power"]=900, ["stone"]=4}},
  {tech="electric-mining-drill", minute=10.4,
   research={"electric-mining-drill"},
   need={["coal"]=24, ["copper"]=8, ["furnaces"]=24, ["iron"]=16, ["labs"]=3, ["power"]=3600, ["red"]=3, ["stone"]=4}},
  {tech="steel-processing", minute=18.8,
   research={"logistics", "fast-inserter", "gun-turret", "military", "steel-processing"},
   need={["coal"]=24, ["copper"]=8, ["furnaces"]=24, ["iron"]=16, ["labs"]=3, ["power"]=7200, ["red"]=3, ["stone"]=4}},
  {tech="logistic-science-pack", minute=27.1,
   research={"logistic-science-pack"},
   need={["copper"]=4, ["furnaces"]=20, ["iron"]=16, ["labs"]=3, ["power"]=25200, ["red"]=3, ["stone"]=4}},
  {tech="oil-gathering", minute=44.5,
   research={"steel-axe", "heavy-armor", "radar", "stone-wall", "military-2", "automation-2", "advanced-material-processing", "engine", "logistics-2", "automobilism", "fluid-handling", "oil-gathering"},
   need={["green"]=12, ["labs"]=35, ["power"]=61200, ["red"]=13}},
  {tech="chemical-science-pack", minute=55.4,
   research={"research-speed-1", "oil-processing", "research-speed-2", "military-science-pack", "plastics", "advanced-circuit", "sulfur-processing", "chemical-science-pack"},
   need={["labs"]=35, ["power"]=61200, ["red"]=3}},
  {tech="processing-unit", minute=80.5,
   research={"modules", "productivity-module", "speed-module", "battery", "explosives", "advanced-oil-processing", "lubricant", "electric-engine", "robotics", "construction-robotics", "worker-robots-speed-1", "worker-robots-speed-2", "land-mine", "mining-productivity-1", "low-density-structure", "processing-unit"},
   need={["labs"]=43, ["power"]=97200, ["red"]=3}},
  {tech="utility-science-pack", minute=85.0,
   research={"advanced-material-processing-2", "railway", "production-science-pack", "utility-science-pack"},
   need={["labs"]=43, ["power"]=108000, ["red"]=3}},
  {tech="rocket-fuel", minute=90.3,
   research={"circuit-network", "flammables", "rocket-fuel"},
   need={["labs"]=43, ["power"]=155700, ["red"]=3}},
  {tech="rocket-silo", minute=114.3,
   research={"productivity-module-2", "speed-module-2", "solar-energy", "concrete", "electric-energy-distribution-1", "electric-energy-accumulators", "effect-transmission", "productivity-module-3", "speed-module-3", "rocket-silo"},
   need={["labs"]=69, ["power"]=158400, ["red"]=3}},
};
