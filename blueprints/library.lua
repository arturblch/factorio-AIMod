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
  -- a gear assembler: an assembling machine making iron gear wheels, a pole;
  -- the bot carries it the plates (blueprints/src/gear-assembler.json)
  ["gear-assembler"] = "0eNptj9FKxDAQRX8l3OdksbVdaX7AjxCRtA7dwWRakqy6lP67pHZV1KfhMsw5dxb0/kxzZMmwC7zrycPinlxULiUKvadolZNrYhlVcMOJhVRwLyVynESN5eLtROSTVk7NkydocKYA+8OhwcMkCfZhQeJRnC9acYFgUUCmgMwGwqrB8kzvsNX6qEGSOTN9Hm/h8iTn0FOErfQV8t3T7D1NBY15Spx5kqIrwEOrcdnmqhFp4Pn/Bn9M9ZcpBee9IU9DjjyY/eVfottddHNo1/LEK8W0bdtj3bVN3XTdsWru6nX9AC27hBY=",
  -- the same for copper cable (blueprints/src/cable-assembler.json)
  ["cable-assembler"] = "0eNptj8FqwzAQRH9FzFkOtWunWNd8RilFVpd0qSQLSQkJRv9e5DhtaXtahmXmzSyY7IlCZJ+hFlg9kYXCQU+WhE6J3GQpKqH9XbE/CqfNO3sSTn9UaeYQKApTTVJoEWZLkOBMDuoHQILN7BPU84LER69tZXrtCAq3kGYNQZFg/0YXqLa8SJDPnJluzlVcX/3JTRShWnlP+C7YbAWbFhJhTpx59pVVA3eDxHW9RSKS4fAP/g+m+8Ikp61tyJLJkU2zjf1FedwoD7uh1AVnimn9DvtuHPquH8d92z91pXwCM7OAvQ==",
  -- the same for pipes (blueprints/src/pipe-assembler.json)
  ["pipe-assembler"] = "0eNplj9FKxDAQRX8l3Od0sbVdab7CdxFJ67AOJtOQZMWl5N8ltbuKPoVLuOfcWTG5M4XIkmFWODuRg8EjB1I2JfKTo2iUlWtiOSlv5zcWUt6+1xg4UNLKqrA4ggZn8jC/wBo8L5JgnlYkPol11SXWEwxqG0WD5ZU+YdryrEGSOTN9N7ZweZGznyjCtPra/FnU7IuaFhphSZx5keqowMOgcdneohFprr6b9h++u+GTt8415GjOkedmP+4P/X6n3x2GUpd/UEzb73DsxqHv+nE8tv1DV8oXwYJ39w==",
  --     p     p   steam power in a row: an offshore pump (W), three boilers
  --  SSSSSSSSS    (O) the bot keeps fuelled, a steam engine (S) above each,
  --  SSSSSSSSS    two poles (p) over the engines
  --  OOOOOOOOO>W  (blueprints/src/steam-power-row.json)
  ["steam-power-row"] = "0eNqVktFugzAMRX8l8nNAgwYY+Y09TtUUqNtaCglK0rVVlX+fAHWrOka7x8g+xzeWL9DoA/aOTAB5Aa0a1CDhLaDqWG+P6JizR8mUYXa79XvrkPWHrucs7B0iayxpdJ6RYWro5EwxP8JodmSQWcNQtXvgQAE7kDfzOFBrjQf5fgFPO6P0EMGoDkHCKEkmCUQOZDZ4AplFPtM8pbhpy+OaA5pAgXAaMD7OH+bQNehAZvyO5dBbT4GsGbwnkFVacDiDrOIw8g7PH+JiCV89xLMlXPDZLf35hVVazGmKJzViWVM+qcmWNdW35npoyXBovz31dTVpETlsyGE7VcWM9fUnXKe0TlBjGxy1SW/1wsZe5jPW/7Nlt7Y1h090fqwWZV4XIhd1XWaiymP8AsSHKQ0=",
  -- three labs in a row, an inserter passing packs from one to the next, two
  -- poles; the bot puts the packs in the first by hand (blueprints/src/lab-row.json)
  ["lab-row"] = "0eNqVkd1qwzAMRl/F6Foda5of4mfoG4wynFRkYo4cbHddCXn34ZSVQLuwXhlbnPNJ8giNPdHgWSLoEaxpyIKGvWmUd2et4ocnUtY0QbEokx5RsQTykXxQgwmBpVODaT+DMtZJhyqenRqcpQAIHKkHvQhB4NZJAP02QuBOjE25YnoCneJhQmA50jfo7XRAIIkcma7AfLm8y6lvyIPe4hJEGFzgyE6SMfEvBcJlPqcJ7+hsnS7W6d06Xa/T+Y3+3eW9YrdQIBzZU3ut5g+ExT+E1TPC8iYMvbF2Q5ba6LndpJ/9u9nXx/NWz9mqpe2A8EU+zNWizOoiz/K6Lrd5lU3TD/6E5Ws=",
  -- the same for transport belts, then inserters (blueprints/src/belt-assembler.json, inserter-assembler.json)
  ["belt-assembler"] = "0eNptj9FqwzAMRX/F3GenLFnSET/2N8YYTiY6MVsJtltagv99OEu7se1JXITOuVowuBPNgSXBLHB2IAeDA7mkbIzkB0fBKCu3xHJU3o7vLKS8/SgxBStxnkJSA7kUtbJqnhxBgxN5mB8KDR4niTDPCyIfxbpiFesJBndOVTjIGixvdIGp84sGSeLE9HW7huurnPxAAabWN8Z3y2prWdXQmKfIiScptgLcdRrXdWaNQCPP/xb4I2ruouitcxU5GlPgsdoe/uV53DwPuy6XH84U4rrt9k3ftU3b9/u6fWpy/gSQ24Qc",
  ["inserter-assembler"] = "0eNplj+FKxDAQhF8lzO/0sLU9ad7AZxA50rici8m2JDm5o+TdpbVVOX8twzLzzcwY/IWmyJJhZng7kIfBsySKmaKyKVEYPEWjrOyK5ayCde8spIL9WCRvhqSVVdPoCRqcKcD8AWiwGyXBvMxIfBbrF6bYQDDYE1A0WN7oClOXVw2SzJnp27WK20kuYaAIU+vd/dus2ppVNTSmMXHmURbOEnjoNG7rLRqRHE936H+I5geRgvW+Ik8uR3bVNvKO8LgRHg5dWdp/Ukzrtzs2fdc2bd8f6/apKeULKFx+7w==",
  -- a cable machine, an inserter into a machine making electronic circuits
  -- (blueprints/src/circuit-assembler.json)
  ["circuit-assembler"] = "0eNqVkdFuwyAMRX8F+ZlUS5p0Kq/9jGmaCLU6a2AQkGlVxb9PSZp2U7qHPSG4+Nxr+wK9HTBE4gzqAlb3aEHBgaIZKAudErreYlRCC6N7i8sT8Uk4bd6JUQrNgjhhzBgFcfZCL5pw+mP8ihZNjp7JCDOzkxRaBG8RJFBGB+pHFAlkPCdQLxdIdGJtx3SsHYKCO6u6sqBIID7iF6i6vEpAzpQJ5/rpcn7jwfUYQdVy4dw7qa5pqxokBJ8ok+fRcQRuOgnn6SwSIhoKY7HxIWCspplAkSub5mazTGaN3v5CHymimdW6eUDc/jN49zj4w+mtzNqbWXLa2mquIlNdN/ZHJ0+browL+MSYJrXbNfuubdr9fle3z00p317s0fg=",
  -- an electric drill into a chest (blueprints/src/coal-mine-early.json)
  ["coal-mine-early"] = "0eNp90NtqwzAMBuBXMbp2Cjl1i+/7FKMMxxGdQJGD7W4Lwe8+km6h7HQlhOD7JS3Q8xWnQJLALMC2RwYDJxt4Vs5bViMJGmVFIaNLgZwaAjErkuSVVe4FY9LKqskzggZKOIK5UzWQ8xLBPC0Q6SKW1yCxI4KBL7MYSUguxUZD1kAy4DuYMp81oCRKhDdia+ZnuY49BjCl/p/SMPlIibysqat4aDXMW80aBgrobtPHrH/o1a6/eT+gFNu1f6P1oc2/MPXOxNEyF/uqnz/7ptX32lnDK4a4Tdtj1bVN1XTdsWweqpw/AKkclCA=",
  -- steam power in a row of four boilers and four engines (blueprints/src/steam-power-row4.json)
  ["steam-power-row4"] = "0eNqV0tFugyAUBuBXIecam2pRJ6+xy6VZ0J62J0EwgOuaxndf1HRrMofdJYH/4+eEG9S6x86RCSBvoFWNGiS8BlQt6+wFHXP2IpkyzB6P/mwdsq5vO86OtnestqTReUaGqfEgZ4r5KYvmRAaZNQxVcwYOFLAF+XAdB2qs8SDfbuDpZJQeGxjVIkiYkGRGYOBA5oCfINNhzwFNoEA4J6fF9d30bY0OZMrvwlwNOHTWUyBrRn0ktpucwxVkOQz8Vz5bzZex+G41LmJxsd4+Fs/54vj+HsFuky85xZNOGWfKJxkRZ16efVWcqb6Z+0dOxo+84GT3GW/ygcOBHDbztlhg0+1PvVZpnaDGJjhqks7q2Oy3yzXT9H9escJl/6z3yO05fKDz025eZFUuMlFVRSrKbBi+AGKpYho=",
  -- an electric drill into a stone furnace, an inserter into a chest: small
  -- enough for what a patch still has room for (blueprints/src/drill-furnace.json)
  ["drill-furnace"] = "0eNp9kd1uwjAMRl8l8rWLRn/YyD1PMaEptB6zlDooCdtQlXefGgpDrOwqiuyc88UeYGePdPAsEfQA1uzIgoaNpTZ6blXn2VrFEp0yKkQnpN6PXkxLqIwolkA+kr90tB8UIiqjDs4SIHCkHvSNA4FbJwH06wCB92LsqBXTE2igyVr0LCz7IsshIbB09A16mXDmVU5VTKluusu0RSCJHJnOwnw5vcmx35EHvcT/xQgHFziyk9E2+hcNwimfCaFjT+25+jIGu6OXOB/wD7XMzDrNMKor4zLox6Ga+1BPM8D6CvxyriMp8sIeQ1eLZi5X8/u33lhbXOc3rf2OVk20aqRtET7Jh1xtVuW6qct6vV4t6+cypR8b8do1",
  -- electric drills onto a column of underground belts and poles, two chests at its end; two links of
  -- "Best Possible Early Game Miners" (factorioprints.com -L5LF1_hgqswJ7ZKsJyk), turned to 2.x
  -- (blueprints/src/drill-column.json)
  ["drill-column"] = "0eNqdldGOmzAQRX/FmmcTxQaT4Pd+RVVVBKapJTNGtuluFPHvFdntZtWYXdaPCOncC3PGvsLJTjh6QxH0FWx7Qgsavlnsojcd672xNjBH0bGWdc5OAzH3i03Uoz97N1HPTmhj4Cw+Odb9xhADayMzMTCkHjiYiAPodzkcTOcogP5+hWDO1NolmtoBQQO+JheDIUPn4lYAZg6GenwGLeYfHJCiiQZfELeHy0+ahhN60IL/Q73rWCwdgcPogonG0RL4DLrcKQ4X0Pudmjn0xmP38vbIIV7GBWJonCLM/CFHvuWEobW2eCs+OovrUWKn5gSt5B//gFVe+VA9Qa++Shev9Pp/epWgq6/S1RpdyAS+zhioWh+om+LKRA8ZQXWGOcc8cw5pc5pcc5ot5oh9rjpCbnFHiFx5HvlJe4TMmKoQOf6IMidKZhgkqszDp0w7JFSuREJtsihnh8Uhawj3LY6+pTA6Hz8LOm76hvvaGgroI/pHpFxFJuW/7+6Tcz1Scbs/P9ipY3p+cr+hW7XaLbk4Umwspz4rl3tTLgfUctv/QR9ur1UtG1XJqmlqUR3kPP8FSLzhLQ==",
  -- electric drills either side of a belt, its end open for a line laid on to a furnace block; poles in the
  -- gaps of one row, as the replay's first electric drills (R23, 10:37); no underground belts, so it needs
  -- no logistics (blueprints/src/drill-column-belt.json)
  ["drill-column-belt"] = "0eNqd1t1q2zAUwPFXOZyrDZQS+SOOfb+nKGPY8Yl7QJaMpHQtwe8+7G5rIQkc+dLI/GQJ/rKu2JkLTZ5txOaKpu3IYIM/DJ2i5xP0no0JQBxfyEPgnsCdoYWOTFQwOUMB2EJ8IRjaKSyDzhJ491sBxwBke3ATWTg7v75l2BI4C9+sg4vtyQ/eXWy/gqGB7sKmbztD0NHZeQLjBg6RT+E7KuRIIzZfPlkhn5wN2DxfMfBgW7OswrYjYYP0dxG7kS3bYbeuBWeFbHt6w0bPPxWSjRyZPoj14f2XvYwdeWy0+kdF39owOR93y3eiwskFjuzsMt0bNvlTqfAdm/1TOSvs2dPpY/Q4qxs2S2a1hM2T2UzCFslsLmHLZLaQsIdktpSwVTJ7kLDHZLaSsHUye5Swep/s1iI3vTMtCk1vKE2Umk5vTYti0+m1aVFuOr03LQpOpxenRcnpz+buH+Q3vn50Whb3+ONWvhDx9Va+kvDZfvPm7EW+3uznIj9L9ctH/yyd3fPzrX4p84utfi3zy62+Fm7QZ7ZhbI3Z/Z9mudPd8sWXC849rtrGVQ+44zZuPbKWW90r+bAOl4esLousqOuDLqpsnv8Ah+Scdw==",
  -- iron-smelter-early without its drill: the head of its belt takes the line (blueprints/src/furnace-block.json)
  ["furnace-block"] = "0eNqd1dtq4zAQBuBXEXMtl1iWfHqO3i1lcZzpVqBIRlLaLcHvvsTZ3QYiUU0ujfE3//j34Qx7c8LFaxthPIOZ9mhghOcPNO/IQnQW2evJ22nGwFDHN/Qs6AMy98omy5xHtkcTOVvMFDEwbaNj8xuGGICDjniE8WYEBz07G2D8cYagf9nJXKba6Ygwwjat+jsNVg7aHvA3jPX6wgFt1FHj9dLt4POnPR336GGs+T8i+smGxflYXVIBh8UFHbWzlzEX6klx+ISxeVIrh4P2OF/P9iu/YwWZlSVsQ2ZVCSvJbFvCKjLblbAtT7d+p8rrjV0TRldqVHUe6WlB2pQxEIMkkXpHS9InkZoYJa18PfnaBvQR/T0gcq9SLVJkU0AqGvn1xH84d0Bbbd+de7a9YVOOKoi2y0WTKbEtECtBIrvCZavmm217QreqrIiB0G0ZKXbEblV6W1ETulUlRQhB6baMbKjd5raVhG67siIUodtCsiV222W27QjddkVF9JRuy8iB2m1m2+bm93CcjKnQ4By9nqvFGczXLDNc/RjXZjhB49pv0jWPcbl0ksb97yIXTz3obfleOLyjD9tp1YpBSSGHoa1lJ9b1D0gPx6g=",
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
    -- three more boilers with their engines on a pump of their own (the replay's R19-R20)
    {name="SteamPowerRow", blueprint="steam-power-row", resource="water"},
    -- assembling machines making what the bot would hand-craft, once automation
    -- is researched; its pole in reach of ours, the plates carried to them
    -- three labs for the packs the bot carries (the replay's R18)
    {name="SteamPowerRow4", blueprint="steam-power-row4", resource="water"},
    -- the early smelter on copper ore: the same blueprint as the iron one
    {name="CopperSmelterEarly", blueprint="iron-smelter-early", resource="copper-ore", product="copper-plate"},
    -- an electric drill on coal into a chest the bot empties
    {name="IronDrillFurnace", blueprint="drill-furnace", resource="iron-ore", product="iron-plate"},
    {name="CopperDrillFurnace", blueprint="drill-furnace", resource="copper-ore", product="copper-plate"},
    {name="CoalMineEarly", blueprint="coal-mine-early", resource="coal", product="coal"},
    -- a column of electric drills on coal, built with those that have a place (at least min_drills)
    {name="CoalColumn", blueprint="drill-column", resource="coal", product="coal", partial={min_drills=2}},
    -- drills on the ore and furnaces off it, joined by the connect_belts rule: a belt's end sends an item
    -- (`sends`), a belt's head takes it (`takes`)
    {name="IronDrills", blueprint="drill-column-belt", resource="iron-ore", sends="iron-ore", partial={min_drills=2}},
    {name="CopperDrills", blueprint="drill-column-belt", resource="copper-ore", sends="copper-ore", partial={min_drills=2}},
    {name="IronFurnaces", blueprint="furnace-block", takes="iron-ore", product="iron-plate"},
    {name="CopperFurnaces", blueprint="furnace-block", takes="copper-ore", product="copper-plate"},
    {name="BeltAssembler", blueprint="belt-assembler", product="transport-belt"},
    {name="InserterAssembler", blueprint="inserter-assembler", product="inserter"},
    {name="CircuitAssembler", blueprint="circuit-assembler", product="electronic-circuit"},
    {name="LabRow", blueprint="lab-row"},
    {name="GearAssembler", blueprint="gear-assembler", product="iron-gear-wheel"},
    {name="CableAssembler", blueprint="cable-assembler", product="copper-cable"},
    {name="PipeAssembler", blueprint="pipe-assembler", product="pipe"},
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
