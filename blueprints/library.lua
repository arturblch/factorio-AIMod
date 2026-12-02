--[[
  The blueprints the bot knows how to build, as blueprints; a build order
  (blueprints/orders.lua) names the ones to build.

  Each entry:
   - name: the blueprint's name (build orders, logs, storage.failed_goals); a
     global <name>Block holds some of them (controllers/blueprints/library.lua)
   - blueprint: a key of BLUEPRINTS below, or a blueprint string itself
   - resource: what its drills mine
   - product: (optional) what it is there for; checked against its outputs

  A blueprint string can come from the game (blueprint, Export string) or from
  `node tools/blueprint.js encode blueprints/src/<name>.json` (the sources of
  the ones below); `node tools/blueprint.js show <string>` draws one. What the
  bot makes of a blueprint (ore tiles, fuel, where it takes the product) is
  worked out in util/blueprint_string.lua.
]]
local BLUEPRINTS = {
  -- DDFF   a burner drill facing a stone furnace
  -- D>FF
  ["burner-furnace"] = "0eNp9js1qwzAQhF/FzFk+WHFSrGNfI4Tgn21YkFdBkkOC0bsHKQktbehx2ZnvmxWDXejsWSLMCtsPZGHwuXghX02era2iq0J0QtXX4qUfCQocaYb50VXg0UmA2a8IfJLeZpz0M+VYodUzC8upLlAkBZaJrjBNUm86xVi/jN9pnQ4KJJEj00NXjttRlnkgD9Oo/7QKZxc4spPsupb4rWzAxJ7Gx6fNk35xtXo/7Q9x8yTmoRfyoXy2O91tW9123a5pP3RKdyJWfww=",
  -- DDDD   two burner drills feeding each other coal
  -- D>D<
  ["coal-pair"] = "0eNqVjsFqwzAQRH9FzFk5WHVSrO/orYQi21tnQV4FSW4SjP49WLmEEgo9Djv73qzo/ULnyJJhV3jXk4fFxyWofolCUY2RvU/qm2hkmRS54aRCPlGEBmeaYZ8QGjwESbCfKxJP4vxGFTfTVqvA3czCMu0qF0WDZaQrbFP0i58huOeSKUcNksyZ6WGp4fYly9xThG30XzaNc0icOcimuNb6raoxcqThcWm3Jb+45n/ct1fcpq7/oZhq3B9Mt29N23WHpn03pdwBpt2FCA==",
  -- DDDD   four burner drills in a ring, each feeding the next its coal
  -- D>Dv   (the layout of many community starts): no fuel to bring
  -- DDDD
  -- DDD<
  ["coal-ring4"] = "0eNqdkMFqwzAMhl/F6Owe4rjd4gfYS5RRnERLBY5cbGe0BL97sXvpRhisJyH06/uEVujdgpdAnMCs4GyPDgx8+CWIfgmMQYyBnIuCWFgRiCfxhTiWinY4C5/OGEACJZzBPNEk0OA5gjmuEGli64qA7YwlVtG7mZh42lUDZAnEI17BNFlu7AzePodU/pSAnCgRPiy1uZ14mXsMYBr5l03CxUdK5LkorjV+q2oYKeDwmOhyyS+u+h+33eK+b3DbV7jtT26jNsD6lUe0ufz3G0Osk/1BdXutdNcdGv2mcr4DsRC/VA==",
  -- FFDDDDFF   four burner-furnace pairs back to back in one place: the
  -- FFD<D>FF   same plates as four BurnerToFurnace, but one stop to fuel
  -- FFDDDDFF   and empty them, on a 4x4 patch of ore
  -- FFD<D>FF
  ["furnace-column4"] = "0eNqdktFugzAMRX8l8nN4AAIMfmWqphBcZg1MFcLUCuXfp6SbNm1sK32KIjvn2FdZoR0WPFliB80Kg25xgAaUaBfLaEVnaRhm0WrzItwUTylQm2dx1Ia4F1rMbmIUx8WyNggSyOEIzReuBDITz9A8rjBTz3oIKtYjhrboSUZi4j6JOvASiDs8Q5N6ufEmGpMP42d35g8SkB05wqsuXi5PvIwtWmhSuY2QcJpmcjRxsJxj4yXYg/4bI5N/jf6DlL+TJHRk0VwrabYBzveBiy2w2uCqW5eufl+62BdcvsUo7wkuvyG46p7g8v+De9gXXO7D93tFO8dKUWZ1oTJV12Wqqsz7N8aIJcU=",
  --     SSS   steam power with a lab: an offshore pump (W) facing the water, a
  --    pSSS   boiler (O) the bot keeps fuelled, a steam engine (S) above it, a
  --  LLLSSS   pole (p) reaching the engine and the lab (L)
  --  LLLOOO>W
  ["steam-power"] = "0eNp9kNFqwzAMRX/F6FkpxHMy6t/Y4yjDSdVW4NjGcdaW4n8fSdotrNnebKRzdKUbNHagENkl0DewpiELGt4SmU4Ef6YozpxOwghrGi2ME/5w6E8+kghDF1AY0Xi2FMdXP1HkjuwIEDhRB3oxAIFb73rQ7zfo+eiMHWc60xFomODiDmcEdnu6gC4zrjRb0yx6ZN4hkEucmGb79Ll+uKFrKIIu8QHOYQEh+J4TezdKL6DVpkK4gq7zOO8XLr/xx/LFuPyzpX5YNlVG2HOkdq6qFesLrq7+ZzS5qdbCqR9NZ6wtyFKbIrdF8HbFJv+3Vbg88RNd3mk10juET4r9VK1qua2UVNttXapXmfMXCevE+A==",
  --  AAApLLL   red science: an assembling machine (A) making automation
  --  AAA<LLL   science packs, an inserter taking them into a lab (L), a pole (p)
  --  AAA LLL   reaching all three and wired to the power blueprint's
  ["red-science"] = "0eNp9kNFqwzAMRX/F6NkZS5p01J/R11GG4ohO1FaC7YyVkn8fTtu0o92ejJDuPff6BK0baQgsCcwJHLbkwMCWOhUtk1gyCkVhjORbx7JXHu0nCymPhzzimHqPiXu5CtSA9hB1lrFEComCYkm9QuWwBQ2cyIO5A2tg20sE836CyHtBl7MIegIDN0BxARQZAJMGlo6+wZSTfqLLrNtNNe00kCROTGfQPBw/ZPQtBTClXoBL1+LStShBw9BHzikyIkNfGg3H+Z00BLI8/J/2gVgtxOs3PVJWvygdB7LnbVk9cVzp+/IPZs2d2RN1vaijR+cKcmRTYFsMvaO/o71mt52GLwpx3jbratPUVb3ZrMv6rZqmH2atzBw=",
  --  LLL   a second red science machine for a lab: an assembling machine (A)
  --  LLL   south of it and an inserter into it, a pole (p); built on a lab
  --  LLL   of ours (the power blueprint's: its west side holds red-science)
  --  pv    when one machine is too few for the labs
  --  AAA
  ["red-science-south"] = "0eNp9kNtuwyAQRH8F7TOOasdOG97yHVVVYbxNVoXFAlw1ivj3CueiqLk8IVhmzuwcoLcTjoE4gTqA1T1aULAREY3nQQQcRDSEbFA4bXbEqIRmoWNE11vi7flZRD+lnfBfQgure1l+EUcMCYMgTl5QAgmU0IG6okog4zmCej9ApC1rW4KwdggK9JS804k8V6cU1ajNN2QJxAP+gqqzvKe7xKtO8ar6StTkDwnIiRLhkTxf9p88uR4DqFqenazuQcLoI5UUBVGgi07Cfj5z4f9TNxf1uYDHFstFlyUMFNAcp293DJfy6WIPzbvZPKCh8XmbN8T2QoxOW1uhRZMCmWr0Fm+BL1fblG5/MMR52q2addc27Xq9qtvXJuc/RlnQeg==",
  --  AAA   green science for a lab from the north: an assembling machine, an
  --  AAA   inserter into the lab below, a pole (p); built on the power
  --  AAA   blueprint's lab, whose west and south sides take red packs
  --  pv
  --  LLL
  ["green-science-north"] = "0eNp9kNFqwzAMRX/F6NkuTZp01D+wjxhjOK6WijlysN2xEvzvI2mXBZr2yRjpnnPRAI07Yx+IE+gBnGnQgYbXgMgiWkK2qIVhYWLErnHEreiMPRGjYB/SSfhPYYQzjRy3iCOGhEEQJy8ogQRK2IFeaCSQ9RxBvw0QqWXjRjObDkGD8y3FRFbd3Ko39guyBOIj/oAuslxJ/ZdTt3KqWITK/C4BOVEivHqnz+WDz12DAXQhn5Ik9D5SIs+jc2yxqSVcpjdLCGipf1b+zlfOvr+DPXbsJseRAtrrdLsC3M1AZ5rHrHpT55V0NadjZ5xT6NCmQFb13uE9bbtoNl72G0OcpvW+PNRVWR0O+6J6KXP+BfB6yWg=",
  -- a science station: one red (A west) and two green machines (north and
  -- south) into a lab, inserters passing the packs on along two more labs.
  -- blueprints/src/science-station.json
  -- DDc    a burner drill into a wooden chest the bot empties
  -- D>     (blueprints/src/burner-chest.json)
  ["burner-chest"] = "0eNp9js1qwzAQhF9FzFkOtbBTrGNfI5TgnyVdkFdBkpsEo3cvlg8tbehx2ZnvmxWDW+gaWBLsCtcP5GDxtgShoKbAzimW5FWvbt5PJGr8oJigwYlm2B91DR69RNjTisgX6d1GlH6mLVaA1czCcqkKF1mDZaI7bJ31k84urHbhd9jkdw2SxIlpt5XjcZZlHijA1vo/q8bVR07sZVPdS/xRJmDiQOP+abZFv7hGP132B2gObUG+HNq8bf2kEMu3PZqubUzTdce6eTU5fwFguH/q",
  -- an electric drill, a belt, an inserter into a stone furnace, an inserter into a chest
  -- blueprints/src/iron-smelter-early.json
  ["iron-smelter-early"] = "0eNqd1tGO2jAQBdBfsebZqYjjOCTv/YpqVYUw3bXk2Mg27SKUf68ILYuK3fXwFKGE4zu5huQMO3PEg9c2wnAGM+7QwABfR29OTHtnWZjRRPQDGy1Dg1P0emJ7r41hzrKR7dBEzoJ+Zz+O3o4TBoY6vqFnQe+Rs4MZIwambXRsesMQA3DQEWcY7tbmoCdnAwzfzhD0qx3NJY4dZ4QBQnQWqz88LBy03eM7DPXCE1f/DVnN2mr7Wq1Z774llhcOaKOOGq8Lrh9O3+1x3qGHoeb/pzgcXNBRO3tZ9ZLjS8vhtB4XDnvtcbqe3V4C/qOLmx79aMPB+Vhd7mGebUrYhszKElaS2baEbcmsKmEVme1K2I6nd+KDKq83dkkY21KjqvNITwuiUka9ISZJKzUtyjaJCGKUtPKx9bUN6CP6R0Dkfku1SJGygGxp5MeW/+XcHm21/hk+suqOTTmqINomF02mxK5ArASJ3BYOWzWfTNsTum2LihAbQreFZE3stk1PKwSh27akCNFQui0jJbXb3LQtoduurAhF6LaQ7Ijddplpt4Ruu6Iiekq3RWSzoXabmba5ezzMozHV7U3q4Azma5YZTjzHqQzX0Dj1STr5HJdL19K4Wxe5eOpJb833wuEn+rCebpXoWylk36tadmJZfgMCVAKM",
  ["science-station"] = "0eNqdk91uwjAMhV8l8nWKltJQmtfY5YSmNHjMWppUSdiPUN99ovyIQQeUyyjxOf5O7A3Udo1tIJdAbcDqGi0oeDaEziCLSSfyTjHvkAVcMu2WLH15tgqIjsX9s0abd3IYGbnkmWbBfzH/xtJ7QGRW1xE4UMIG1IkdBzLeRVAvG4i0ctpuO3C6QVBg/YpiIpPtLbJWmw/oOJBb4jco0fGhKl2fvMm7BQd0iRLhzqY//Ly6dVNjACX4oTA22toMLZoUyGSttwgcWh9pi791+AY1nUgOP6CKiey29mdq+VFNx4hNbcmtsn0ymbiUE3s5OZEdh4CG2r54nXzTp37OfuE4PTqSixgShv+b3rksKaDZ3Yp8QLHgp1FeiMkTsYFqOTKBg5z4m8B/f3/hN7uD/+AxPed/GhAsHwSoHgSYjwAozwHmA4LVYxM9G/5P8XRHf+WoARPi+oRV1ydM5OMAy+srK+7ZICHGEd7YITG9gSjHIR7b6xkXHD4xxP5azvJKFnlRVTNRlHnX/QL4+fGy",
};

return {
  blueprints = BLUEPRINTS,
  entries = {
    {name="IronColumn4", blueprint="furnace-column4", resource="iron-ore", product="iron-plate"},
    {name="BurnerToFurnace", blueprint="burner-furnace", resource="iron-ore", product="iron-plate"},
    {name="CopperColumn4", blueprint="furnace-column4", resource="copper-ore", product="copper-plate"},
    {name="BurnerToFurnaceCopper", blueprint="burner-furnace", resource="copper-ore", product="copper-plate"},
    {name="CoalRing4", blueprint="coal-ring4", resource="coal", product="coal"},
    {name="BurnerToBurner", blueprint="coal-pair", resource="coal", product="coal"},
    -- an electric drill on iron ore: a belt carries the ore to a furnace, an inserter puts the plates in a chest
    -- (needs poles wired to our power)
    {name="IronSmelterEarly", blueprint="iron-smelter-early", resource="iron-ore", product="iron-plate"},
    -- stone, for building
    {name="StoneToChest", blueprint="burner-chest", resource="stone", product="stone"},
    -- power: an offshore pump, a boiler, a steam engine and a lab
    {name="SteamPower", blueprint="steam-power", resource="water"},
    -- red science packs from an assembling machine (once automation is
    -- researched), its pole in reach of ours; its lab can be the power blueprint's
    {name="RedScience", blueprint="red-science"},
    -- a second machine of red packs for the same lab
    {name="RedScience2", blueprint="red-science-south"},
    -- green science packs into a lab of ours (once logistic science is
    -- researched; the bot carries the machine inserters and belts)
    {name="GreenScience", blueprint="green-science-north"},
    -- three more labs with their own red and green machines
    {name="ScienceStation", blueprint="science-station"},
  },
};
