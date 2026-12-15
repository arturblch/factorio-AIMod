--[[
  Blueprints the tests build on and no build order does: added to the library
  for the unit tests only (tests/unit_runner.lua).
]]
local LIBRARY = require 'blueprints/library'

-- two burner drills feeding each other coal
LIBRARY.blueprints["coal-pair"] = "0eNqVjsFqwzAQRH9FzFk5WHVSrO/orYQi21tnQV4FSW4SjP49WLmEEgo9Djv73qzo/ULnyJJhV3jXk4fFxyWofolCUY2RvU/qm2hkmRS54aRCPlGEBmeaYZ8QGjwESbCfKxJP4vxGFTfTVqvA3czCMu0qF0WDZaQrbFP0i58huOeSKUcNksyZ6WGp4fYly9xThG30XzaNc0icOcimuNb6raoxcqThcWm3Jb+45n/ct1fcpq7/oZhq3B9Mt29N23WHpn03pdwBpt2FCA=="
-- six stone furnaces off a belt, the west ones into chests, the east ones' plates onto a belt
LIBRARY.blueprints["furnace-block"] = "0eNqd19+O4iAUBvBXIeeaTiyF/nuOvdtsJljPrCQIDaDuxPTdJ63rjol0A72sxV8/+Xq03mCvzzg6ZQL0N9Byjxp6+HFFfUHigzVIPs7OyAE9QRWO6IhXByT2g0hDrEOyRx16Eo5IrugDsQY9Gc9hfkU5MmoZ0BNlgiXDEX3wdFmL8rHWzqfkwpBwlIFolBf0RC4E8fYcjgTNASiogCfonyJTUIM1HvqfN/Dqt5F6/hRGnhB6WNIXf9PDREGZA/6Bvpx+UUATVFB4f+ty8Pluzqc9OuhL+iCCk8aP1oVijgcURutVUNbMl5mpN0HhE/rqTUwUDsrhcD/bTvSFZdksT2GrbFaksDybrVNYkc02KWxN462/qPy+sVPEaFKNolxH2rwgdczoMoNEkXKXl6SNImVmlLjyfecr49EFdK8AWxulksXIKoEUeSRPIHdrJI+JIkEsWBb5faNfrT2gKZYv1QhbPbExqMnoRKRtYJvRSSLZZXQiUjaQ7XI6SSPL3E5EvBOWMydN0gaynDlJJHPmpEnawKw5SSOz56RZ6eTpV+EktS5Q4xCcGorRalyvh69w7TauXuG6PE78P12128atpKvKPO5fF2vx2EbvkS/xyaNefaqjL5GqDS5PcPkGVyS4YoNbJ7j1BrdJcJsNbpvgtvOfgAs6vywQNesEZ7zr6pI3bJq+ALA+S8c="
-- an assembling machine making red science, an inserter into a lab, a pole
LIBRARY.blueprints["red-science"] = "0eNp9kNFqwzAMRX/F6NkZS5p01J/R11GG4ohO1FaC7YyVkn8fTtu0o92ejJDuPff6BK0baQgsCcwJHLbkwMCWOhUtk1gyCkVhjORbx7JXHu0nCymPhzzimHqPiXu5CtSA9hB1lrFEComCYkm9QuWwBQ2cyIO5A2tg20sE836CyHtBl7MIegIDN0BxARQZAJMGlo6+wZSTfqLLrNtNNe00kCROTGfQPBw/ZPQtBTClXoBL1+LStShBw9BHzikyIkNfGg3H+Z00BLI8/J/2gVgtxOs3PVJWvygdB7LnbVk9cVzp+/IPZs2d2RN1vaijR+cKcmRTYFsMvaO/o71mt52GLwpx3jbratPUVb3ZrMv6rZqmH2atzBw="

for _, entry in ipairs({
  {name="BurnerToBurner", blueprint="coal-pair", resource="coal", product="coal"},
  {name="BurnerToFurnaceCopper", blueprint="burner-furnace", resource="copper-ore", product="copper-plate"},
  {name="IronDrills", blueprint="drill-column-belt", resource="iron-ore", sends="iron-ore", partial={min_drills=2}},
  {name="IronFurnaces", blueprint="furnace-block", takes="iron-ore", sends={"iron-plate", "iron-ore"}, product="iron-plate"},
  {name="IronFurnacesMerged", blueprint="furnace-block-merged", takes="iron-ore", sends="iron-plate", fed_by="IronDrills"},
  {name="RedScience", blueprint="red-science"},
}) do
  entry.test = true
  LIBRARY.entries[#LIBRARY.entries + 1] = entry
  BlueprintLibrary.add(entry)
end

BurnerToBurnerBlueprint = BlueprintLibrary.get("BurnerToBurner")
BurnerToFurnaceCopperBlueprint = BlueprintLibrary.get("BurnerToFurnaceCopper")
