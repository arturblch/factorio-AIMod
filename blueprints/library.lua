--[[
  The blueprints the bot knows how to build, as blueprints; a build order
  (blueprints/orders.lua) names the ones to build.

  Each entry:
   - name: the blueprint's name (build orders, logs, storage.failed_goals);
     BurnerToFurnace also has a global, BurnerToFurnaceBlueprint (controllers/blueprints/library.lua)
   - blueprint: a key of BLUEPRINTS below, or a blueprint string itself
   - resource: what its drills mine
   - product: (optional) what it is there for; checked against its outputs
   - fed_by: (optional) the one blueprint whose end its head is joined to: it is built only once one of
     those stands with its end free, in line after it, and no belt is laid to it from anything else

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
  --  AAA   green science for a lab from the north: an assembling machine, an
  --  AAA   inserter into the lab below, a pole (p); built on the power
  --  AAA   blueprint's lab, whose west and south sides take red packs
  --  pv
  --  LLL
  ["green-science-north"] = "0eNp9kNFqwzAMRX/F6NkuTZp01D+wjxhjOK6WijlysN2xEvzvI2mXBZr2yRjpnnPRAI07Yx+IE+gBnGnQgYbXgMgiWkK2qIVhYWLErnHEreiMPRGjYB/SSfhPYYQzjRy3iCOGhEEQJy8ogQRK2IFeaCSQ9RxBvw0QqWXjRjObDkGD8y3FRFbd3Ko39guyBOIj/oAuslxJ/ZdTt3KqWITK/C4BOVEivHqnz+WDz12DAXQhn5Ik9D5SIs+jc2yxqSVcpjdLCGipf1b+zlfOvr+DPXbsJseRAtrrdLsC3M1AZ5rHrHpT55V0NadjZ5xT6NCmQFb13uE9bbtoNl72G0OcpvW+PNRVWR0O+6J6KXP+BfB6yWg=",
  -- DDc    a burner drill into a wooden chest the bot empties
  -- D>     (blueprints/src/burner-chest.json)
  ["burner-chest"] = "0eNp9js1qwzAQhF9FzFkOtbBTrGNfI5TgnyVdkFdBkpsEo3cvlg8tbehx2ZnvmxWDW+gaWBLsCtcP5GDxtgShoKbAzimW5FWvbt5PJGr8oJigwYlm2B91DR69RNjTisgX6d1GlH6mLVaA1czCcqkKF1mDZaI7bJ31k84urHbhd9jkdw2SxIlpt5XjcZZlHijA1vo/q8bVR07sZVPdS/xRJmDiQOP+abZFv7hGP132B2gObUG+HNq8bf2kEMu3PZqubUzTdce6eTU5fwFguH/q",
  -- a science station: one red (A west) and two green machines (north and
  -- south) into a lab, inserters passing the packs on along two more labs.
  -- blueprints/src/science-station.json
  ["science-station"] = "0eNqdk91uwjAMhV8l8nWKltJQmtfY5YSmNHjMWppUSdiPUN99ovyIQQeUyyjxOf5O7A3Udo1tIJdAbcDqGi0oeDaEziCLSSfyTjHvkAVcMu2WLH15tgqIjsX9s0abd3IYGbnkmWbBfzH/xtJ7QGRW1xE4UMIG1IkdBzLeRVAvG4i0ctpuO3C6QVBg/YpiIpPtLbJWmw/oOJBb4jco0fGhKl2fvMm7BQd0iRLhzqY//Ly6dVNjACX4oTA22toMLZoUyGSttwgcWh9pi791+AY1nUgOP6CKiey29mdq+VFNx4hNbcmtsn0ymbiUE3s5OZEdh4CG2r54nXzTp37OfuE4PTqSixgShv+b3rksKaDZ3Yp8QLHgp1FeiMkTsYFqOTKBg5z4m8B/f3/hN7uD/+AxPed/GhAsHwSoHgSYjwAozwHmA4LVYxM9G/5P8XRHf+WoARPi+oRV1ydM5OMAy+srK+7ZICHGEd7YITG9gSjHIR7b6xkXHD4xxP5azvJKFnlRVTNRlHnX/QL4+fGy",
  -- a gear assembler: an assembling machine making iron gear wheels, a pole, an inserter taking the
  -- plates from a belt that runs past it and on (head and end open for lines: a furnace block's plates,
  -- the next machine); the bot carries them while no line brings any (blueprints/src/gear-assembler.json)
  ["gear-assembler"] = "0eNqdktFOwzAMRX/F8nM60a4drG98B0Io7cxmkTpV4gHT1H9H6TYoFDSJpyhycu6xkyM2bk99YFGsj+hsQw5rvBewMVLXOJYtdLbdsRB09iVtOXiBLdkAbzsiFw1Y6L0jA1aAJVJQCqCTw72zShGeg+/AQkNOQXdWIewlQm+jAitY2YAXNMhKHdYTMYPceolYPxwx8lasS65iO8IaU0CWbLLRBgeDLBt6xzofHg2SKCvT6fK4OTzJvmsoYJ2bC+Sr2ezcbJajwd5HVvaS4hJwURk8jOtgMFDL/e8Gs6TiMyl21rmMHLUauM3S3OZBy3PQzaIaEu3S6nm2f184mW04UHuqluanynIC1GAl9j5olt5kji0nHt+wdzNs+Q9sfh1b/QNbXMeu0td4pRDHerUq1lVZlOv1Ki9vi2H4APOEB1o=",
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
  -- steam power in a row of four boilers and four engines (blueprints/src/steam-power-row4.json)
  ["steam-power-row4"] = "0eNqV0tFugyAUBuBXIecam2pRJ6+xy6VZ0J62J0EwgOuaxndf1HRrMofdJYH/4+eEG9S6x86RCSBvoFWNGiS8BlQt6+wFHXP2IpkyzB6P/mwdsq5vO86OtnestqTReUaGqfEgZ4r5KYvmRAaZNQxVcwYOFLAF+XAdB2qs8SDfbuDpZJQeGxjVIkiYkGRGYOBA5oCfINNhzwFNoEA4J6fF9d30bY0OZMrvwlwNOHTWUyBrRn0ktpucwxVkOQz8Vz5bzZex+G41LmJxsd4+Fs/54vj+HsFuky85xZNOGWfKJxkRZ16efVWcqb6Z+0dOxo+84GT3GW/ygcOBHDbztlhg0+1PvVZpnaDGJjhqks7q2Oy3yzXT9H9escJl/6z3yO05fKDz025eZFUuMlFVRSrKbBi+AGKpYho=",
  -- electric drills either side of a belt, poles in the gaps of one row, two inserters into chests at its
  -- end: the coal column. It was "Best Possible Early Game Miners" (factorioprints.com -L5LF1_hgqswJ7ZKsJyk) on
  -- underground belts until 2026-12-05, which held R39 back until logistics (blueprints/src/drill-column-chest.json)
  ["drill-column-chest"] = "0eNqd1tuK2zAQgOFXEXPVgrJkfIhj3/cplqX4MJsMKFKQlM0uwe9e4m2bLXHKyJdG8FmW+SVdoDMnOnq2EZoLmLYjAw38MNRHz70aPBsTFHHck1eBB1LuVbWqIxO1OjpDQbFVcU9q1x7DddBZUt6dtYpnp/o9hRhUGxXHoMgO6pt16mQH8jvvTnaYpNCo7sRmaDtDqqNX50kZt+MQuQ/fQQNHOkDzZa4auHc2QPN8gcA725rr9G17IGiAfs9+dWDLdreaPgJGDWwHeocGxxcNZCNHpk9ievj4aU+Hjjw0qP9Q0bc2HJ2Pq+s8QcPRBY7s7PV179DkT6WGD2jWT+WoYWBP/efodtR3bJbMooTNk9lMwhbJbC5hy2S2kLCbZLaUsFUyu5Gw22S2krB1MruVsLhOdmuRm94ZikLDBaWJUsP01lAUG6bXhqLcML03FAWH6cWhKDm8NTe/kd/5+Gi3LOb47VK+EPH1Ur6S8Nl68eKsRT4u9nORn6X65aMzC7M5P1/qlzK/WOrXMr9c6qNwgW7ZhkNrzOrva66XuXu++HLBmeOqZVz1gNsu46Yta85LPxFRdIDntw7ZBvKR/D2ZPSTn0shRQBYPydm/nd9yOzs3kF1NF/L/VLyZX8g8F0LlP9CLhjfyYRouN1ldFllR1xssqmwcfwHchxvk",
  -- electric drills either side of a belt, its end open for a line laid on to a furnace block; poles in the
  -- gaps of one row, as the replay's first electric drills (R23, 10:37); no underground belts, so it needs
  -- no logistics (blueprints/src/drill-column-belt.json)
  ["drill-column-belt"] = "0eNqd1t1q2zAUwPFXOZyrDZQS+SOOfb+nKGPY8Yl7QJaMpHQtwe8+7G5rIQkc+dLI/GQJ/rKu2JkLTZ5txOaKpu3IYIM/DJ2i5xP0no0JQBxfyEPgnsCdoYWOTFQwOUMB2EJ8IRjaKSyDzhJ491sBxwBke3ATWTg7v75l2BI4C9+sg4vtyQ/eXWy/gqGB7sKmbztD0NHZeQLjBg6RT+E7KuRIIzZfPlkhn5wN2DxfMfBgW7OswrYjYYP0dxG7kS3bYbeuBWeFbHt6w0bPPxWSjRyZPoj14f2XvYwdeWy0+kdF39owOR93y3eiwskFjuzsMt0bNvlTqfAdm/1TOSvs2dPpY/Q4qxs2S2a1hM2T2UzCFslsLmHLZLaQsIdktpSwVTJ7kLDHZLaSsHUye5Swep/s1iI3vTMtCk1vKE2Umk5vTYti0+m1aVFuOr03LQpOpxenRcnpz+buH+Q3vn50Whb3+ONWvhDx9Va+kvDZfvPm7EW+3uznIj9L9ctH/yyd3fPzrX4p84utfi3zy62+Fm7QZ7ZhbI3Z/Z9mudPd8sWXC849rtrGVQ+44zZuPbKWW90r+bAOl4esLousqOuDLqpsnv8Ah+Scdw==",
  -- the long furnace block: twelve stone furnaces, all plates on the one belt (the west furnaces' go onto a
  -- second belt, not chests, that runs round the south end and side-loads onto the plate belt), the ore belt's
  -- head fed from both sides: ore from the east onto its east lane (half the belt, 7.5 ore/s, 24 furnaces' worth),
  -- the west lane left for coal from a feeder on the west (nothing lays one yet: the bot fuels the furnaces);
  -- the ore belt is dead at its end, nothing chains after it; blueprints/src/furnace-block-merged.json
  ["furnace-block-merged"] = "0eNqd2dtu2zgQBuBXIXjTBpALkeJJ7qMsikK2xo1QmTJIutsg8LsvZGeBtJLjmbkKYklfQv2ZCTV6lbvxDKc0xCK3r3LsdjDKrVRa5DJFEIdzit0esoChPEMSeehBTAfRRTElEDsYSyW6cRSnsSuQxRTFfNn8ufhcnkH8C7nMH2WxexGdyLCfYn87nqZz7MV8Up7O5VlA7J++Xr//n/6UxTN0vSjdz9lOMPtDyQK6XMTYRRCfDwA9JHFI0/F67XzoSXSxFz8BTvl6+vWXuJ5+mJLYT924vG4+50lWcihwlNt3t6WSw36KWW7/eZV5+BG7cb5TsTuC3MrrXdq83SV5qeQQe/gtt+ryrZIQy1AGuF36dkFJXcynKZXNvEBZydOUhzJMcUZ/y63+Yiv5cv16qWQ/JNjfjir9Br58j+fjDtL8Qyq0W99zzYLVBFbdY8OCbRhs85g1DNY8Zi2DtY9Zx2DdY9YzWP+YDQw2PGZbBts+ZlXNcFWNgBUHVgiYU2oKUWuKU2wKUW3qfbn92fwWrrnV2mWJWDyyUXeV97U0xAypQLrfUBtMQ/Uo0lLIgCLre+SyPasWJW40ntQ1NVW3zEMrcqpriialahER6IaUKoo0pFQtIgJLSxVDOmqqYSUPT051TQmkVD0mgpaUKoZsalKq/nEEjaKliiE1NdX5/+JCacixrjKGlGuLCcGSckWRjpRriwjB03LFkIGcq14JpKXnusKYmpTrcq+zkoJRpGBxpiYluzSXOZiGFi3KJO+a1MqGx9C3TasMbd+kMLscQ9s44Uzazkkh9jmGuHXCmPaPvdOxG8cNjLAvadhvTtMIH/C3x9C/PUX1PuY0lbMfcg17tWHVM9zVrnOWu9p1zrFX+/aU9jfoucu94wXueu94lEdzhx/SuJrhIqY0TjFczJhGM1zEnMY1DBcxqHGG4SImNc4yXMSoxjmGixnVOM+BEaMaFzgwYlTjOCWHGdV4Ts0pRNF5TtEpRNV5StVtGnz78Q0HxtwKw4Ext8JyYMyk2HFgRAvyngMjepAPHBjRhHzLgTFdKNQsGdGGgmLJiD4UWMWHaUSBVX2YThRY5acQs7NAqj9NkUkFqCgyqQJrihwYbxpRMOdVEAZuKRVIia+lFCDlL66l1J+hwJTysxTYzC+5f0HK1xOs06012rStU8bry+U/+r2TNA==",
  -- red science at the furnaces of a burner iron column, as the replay has it at 12 min (the furnaces
  -- are the column's; west of it and east of it)
  ["red-science-column"] = "0eNqVlGGPmzAMhv9K5C/bpGQ6KLSDn3Ffp2kKqa+1FhyUhLtVFf99CrSsp3Kn8gkF+33s1zicobE9dp44Qn0Gqxu0UMMz7kUwhGxQ6CjiEcUbhihees/aYBDuRWjR9J7RC/KOhXG2b1l8TalzlvY4aqfgl/CtFp3VEYNoToI4oI9Jz9EJLQ6ovWi1ORKjHGXpTbiG/U1L77I6bf7MWVY3IIEitlDfWJNAxnGA+ucZAh1Y2+SWdYtQg+6ja3Ukx+pSQCUmDBKI9/gX6mz4JQE5UiScIOPh9Jv7tkEPdSavsKmBzgVKwFQl6b+XEk7jcxjknTqf1deZ3CM2NwgJe/JopmixANzMQB0Cto0lPqjL0FR2Dy/fwT0a6j4fzF3F4gELuzUWypUWqmULaTdV2iP1dkS0S61vH2g9y9b0vltDzB8h/piJodXWKrRooiejOmfx42V5Wt63ah1t9zkte1qHm51/xPt/mUJ0jOryO1kgbaZvskjJV1I2Q7rkr+jDGCq3eVUWeVFV26zY5cPwD/u6tp0=",
  ["red-science-column-e"] = "0eNqVlGGPmzAMhv9K5C/bpORUOOCu+Rn7Ok2TSX1ttOCgJGxXVfz3CWhZb6VT+UhsP35fx+EEteuoDZYT6BM4rMmBhq+0E9FYYkMCk0gHEoQxibcuMBqKwr8JFHUXmIKwwbMw3nUNi89D6pyFgcbaKfgpftGidZgoivooLEcKaajn5AWKPWEQDZqDZZJj2XASL+FwJelDVovm55zlsAYJNlED+sqaBGs8R9DfThDtntENbhkbAg3YJd9gsp7VuYEamNBLsLyjd9BZ/10CcbLJ0gQZP44/uGtqCqAzeYFdXIGE1kc7UIdW76Dzp1LCEXT2VPYSdjaQmaJZ3ssbYr6CmD9EfJ6JGCM1tbO8V+dJquyWXnzQG8jYdpQTPKvhZtTvA5GDhU7FA9qrVdMoV2p/XdZ+/6ZvOlYPeMg2q0y8zMhpS/+lXS/IQvnrXB4bdE6RI5OCNar1ju4vx2aZtl1Hq/5PyzbrcPPk7vH+PqiYPJM6/1IWSNPIFiH5OshzPzzzXxTiGCmrfFsWebHdVlnxkvf9Hzvtttc=",
  -- the two small malls of the replay at 12 min (Zaspar's belt_mall#3 and #4), each on a belt of iron plates of
  -- its own: two gear machines into chests; a gear machine into a belt machine, the belts into a chest
  -- (blueprints/src/mini-mall-gears.json, mini-mall-belts.json)
  ["mini-mall-gears"] = "0eNqd1N1O4zAQBeBXsWZvFsmpmh+n1O+wLwBCyAmjdiRnHNmGgqq8O3JgF1C6KOYySvyNc+TjM3T2EUdPHEGfwZoOLWj4Q0xiMNYKx4JiEO7EgrxjMVoTUXRooxbx5MQBjReD6Y/EGKRA0x8FcXTCiP6IIYrfNyaMxs9L7hP5q5airDa1GIivQAJFHEB/2ocE6h0H0LdnCHRgY9PW2AwIGkwIOHSW+FC8Ty1KmCQQP+Az6HK6k4AcKRK+CfPDyz0/Dh160KX8K4W0mQIt9tFTX4zOIkgYXaBIjtPI5G2UhBfQ9UZNk1xoVZ6mvtfqf1r0hsPofCxSbEto+w5tN2qS8EAe+7e31xfYJpst17Aqm63WsG02W69hd9lss4a9zmbVGnafzbZr2HIrv+3RQq+/HAiPPY1pcboJitT84nREtHBp1EfRiAP6iP7/7Vqct7K6RFYrSJVHflRu/qf5ylqi7Re0M6n5l7Tmh/Gq/HhVRrxqXRZtRrwryV1WvOpzvHcSntCH+SvVVnvVVM1+35bNrpqmV+jlMiw=",
  ["mini-mall-belts"] = "0eNqd1F1u2zAMAOCrCNzLBshB/CO30R12gQ1FIbtEQkCmDEldFwS++yCnWxfYLeQ+yjQ+0rTIC3T2GUdPHEFfwJoOLWj4TkxiMNYKx4JiEO6FBXnHYrQmoujQRi2OaHwQxNHND4LozuKJPPZREAf0kRxLEU/4Gp7fNKI/YYji6w8TRuPn0GNK9aWRoqx2ezEQfwMJFHEA/V99Eqh3HED/vECgIxubSmYzIGgwIeDQWeJjMZj+RIxFCZME4if8DbqcHiQgR4qEV2E+nB/5eejQgy7lXymkYgq02EdPfTE6iyBhdIHS96SUydspCWfQ9U5Nk1xo1TZNfazV/7ToDYfR+Vikti2h/Su036lJwvVfzNH7FbbZzJY5rNrMVjlsu5mtc9i7zWyTw95vZlUOe9jMtjlsuZcfztFCr28uhMeexpWi1jK9zdl1RaB/f7gW162s1sgqg1TbyLeJS0uvmDfWEm1v0M6kwV/Tmk92V912dy4l7dzi5YRoV9urNrRX5fWizSDr90fuQcIv9GE+qbY6qKZqDoe2bO6qafoD5T8iig==",
  -- two drill columns (drill-column-belt) side by side, their belts joined by a splitter into one end, and the
  -- furnaces that end keeps busy: furnace-block-merged twice as long, 24 furnaces for the 7.5 ore/s of the one
  -- lane its head side-loads onto. Needs logistics (the splitter). blueprints/src/drill-pair-merged.json,
  -- furnace-line24.json, both made by tools/make-smelter-pair.js
  ["drill-pair-merged"] = "0eNqt2NuO2jAUBdBfifwcRvEtt+/oWzWqAlgjV46DEtMOQvn3ioFBnc7G1fj4EQnWEeC9fZQz27qjOczWB9afmRu2xrGeffs9FcaZXZjtrtjP1rliN7nj6Jfi52S92RfbUzEUy8HZEMxcWB+mYvKmmGZTbI0LrGQ2mJH1f/kls7vJL6z/fmaLffGDu4z0w2hYz96nbUbrrX/ZvA1la8ms35tX1vP1uWTGBxusuRK3D4Z58MthmsPmNvcwLTbYyV/wV9bLJ12yE+urJ73ehNMPfxy3ZmY9L9nezmZ3fX+7ll9mOWIFmRWIlWRWIlaRWYVYTWY1YmsyWyO2IbMNYlsy2yK2I7MdjENFzwPOWYagwaRxetQ4zBqnh43DtHF63DjMG6cHjsPE8ceRw639yeexsuQfo6fSefyztLl4GHDe5eJxckSVzYfHUXCqr2NXlviYTy7SfXg2hczmw0YUKpuPe0boxwOWcXBucx9zmJz5zKvYfiPqVA4edtGkcriyxFdK6pKPyDdNvxLvMKwnWdFhvM1xOgwjLQUdhn+XlHQYplgqOgy3OqnpMEyCrOkw3OxkQ4dhk8k2Q0Bg9GSO6MHsqQzZw7WrMoQPX6gqQ/pwWypJ3cPaWNEpRd0E2lh5KJ2Lh4FUdS4eH3LVZPPxsaGvqSJ226iOvMjcB8AO11W+AbDANM83AJeCFsRdjPPYiqJlsgePvFbJHi4YrZPKCh+H+vFv+T+6i8tNutzG5TZdbuJyly7XUbmu0mUdl3m6rOLy4yvy/YkyIK8gXPPqDA9rYMTqfxfT55L9MvPy9krXotNKqK6ruWrEuv4BoNejcg==",
  ["furnace-line24"] = "0eNqtm9tu20YURX+FmGep4JkbSf1KERSyPGkJ0KRA0kUCQ/9e+AI0bvehPLP5FCSIFj3Y3uTinNGLeRie03Xux9WcXsxwfkiDORnrq2WdxlR9f57H8yUtVerXv9JcLf1jqqbv1XmspjlVD2lYD9V5GKrrcF7TUk1j9fqx1383B9Ov6cmcfrnEwfSXaVzM6fcXs/R/jufh9arj+SmZk3m74vHjiuZ2MP34mH6Yk9y+HUwa137t0/tHPz6wzudxuU7zevy43nVa+rWfxlfoD3Oyv4WD+fn25+2D8POP8fnpIc3mJAfz2M/p8v7/xd4OX+bWW1z7ieszsLKFdZ+wbQHWIaynsR5hA40NCBtpbETYhsY2CNvS2BZhOxrbwT7UNFdqCBYeLBBseTC+NfBlE9g24esmsG/CF05g44SvnMDOCV86ga0TvnYCeyd88QQ2z/LNs7B5lm+ehc2zfPMsfnjyzbOweZZvnoXNs3zzLGye1Zv3WZT+x/Xvz2WAbL4OOYpK+fVH6cclzWuadfnCcXS6fenIsIV0dQmy3kSK6nI68bi5cKfr4ZdSjQDpslNFFJ+VKvyVdYFJFSMjkypGNkyqGNlyqbYA2WWnCii+zkoVPlC9MKlipGVSxUjHpIqRnktVasAM2bFCTMzKFWqHb5hcMbJlcsXIjskVIkNN5moBU/JzRRiblSt+LwqOCVZheiZZhRmYaBVmJLMFwhPytQli8rwJv0EGSpwwM1LmpDApdVKYpDsJ0J6YL08Qk2dP+F07UvqkMCl/UpiUQClM0qAEyE/MVyiEafIcCu9KNJREKUzKohQmpVEKk/QoCwSoyfcoiMnzKLx/01AipTApk1KYlEphZku6lAUS1Oa7FMTkuRTe6Wopl1KYlEspTMqlFCbpUhZIUJvvUhCT51J4T7ClXAozO8qlFCblUgqTdCkLJKjLdymIyXMpvHvaUS6lMCmXUpiUSynMDZd6Og/DMQ3pss795XidhrSBhxveXZfL28RJXefywjZPiteLxz61LV2wwnOlC1Z45QEr4886lK5YA8bSJWvApnzNeBxZt8VrVoBd8ZoxUOriNVtlMC+la9aAtnTNGtCVrxnfHsQXr1kBhuI1K8CYMUOMW8MmIYbscfMmSwzZ49YgRYghe9w64iPEkD1uDQmEGLLHzfs6MWSPmwd9iCF73D7pQ0zZ452jPoEn40eJjTwZt8/y7VNO+1i+fspxH8v3T3l8Ob6AyoEfxzdQOfHj+AribRNxfAeVR6bjO4i3A8TxHbTKeTu+g/g1VxzfQeUx7fgO4tc3cXwHLe6g5ztocQd9eQePbtNhvOXJOEHveDJO0HuerCQYeLKSYOTJ+C7qG56M76K+5cmKyvhuBzS+j4Z6BzS+kYYdaqjYTNihh9rh5R2KqPhM2KGJitCEHaqoGE3YoYuK0oQdyqg4TdihjYrUhB3aqFhN3KGNitbEHdqoeE3coY2K2MQd2qiYTdyhjYraxB3aqLhNjMVf6fp3N0pBN+VouYNuy9H1HXRXjL5Dbmr+23MKWYrJdzJsyr/xd+cXb+Mwxj2yv0P2xeRwh/zfQfS3g/k7zcvb30K0XfDWd10U39jb7R+HfgKt",
};

return {
  blueprints = BLUEPRINTS,
  entries = {
    {name="IronColumn4", blueprint="furnace-column4", resource="iron-ore", product="iron-plate"},
    {name="BurnerToFurnace", blueprint="burner-furnace", resource="iron-ore", product="iron-plate"},
    {name="CopperColumn4", blueprint="furnace-column4", resource="copper-ore", product="copper-plate"},
    {name="CoalRing4", blueprint="coal-ring4", resource="coal", product="coal"},
    -- stone, for building
    {name="StoneToChest", blueprint="burner-chest", resource="stone", product="stone"},
    -- power: an offshore pump, a boiler, a steam engine and a lab
    {name="SteamPower", blueprint="steam-power", resource="water"},
    -- three more boilers with their engines on a pump of their own (the replay's R19-R20)
    {name="SteamPowerRow", blueprint="steam-power-row", resource="water"},
    {name="SteamPowerRow4", blueprint="steam-power-row4", resource="water"},
    -- a column of electric drills on coal, built with those that have a place (at least min_drills)
    {name="CoalColumn", blueprint="drill-column-chest", resource="coal", product="coal", partial={min_drills=2}},
    -- Drills on the ore and furnaces off it are joined by the connect_belts rule: a belt's end sends an item
    -- (`sends`), a belt's head takes it (`takes`); plates go on to the assemblers that take them, each of those
    -- sends on what it doesn't take to the next.
    {name="CopperDrills", blueprint="drill-column-belt", resource="copper-ore", sends="copper-ore", partial={min_drills=2}},
    -- all plates on the one belt (a second belt carries the west furnaces' round the end); no product: nothing for the bot to take
    {name="CopperFurnacesMerged", blueprint="furnace-block-merged", takes="copper-ore", sends="copper-plate", fed_by="CopperDrills"},
    -- the pair for a lot of ore: 18 drills in two columns merged into one belt, 24 furnaces taking it
    {name="IronDrillPair", blueprint="drill-pair-merged", resource="iron-ore", sends="iron-ore", partial={min_drills=4}},
    {name="CopperDrillPair", blueprint="drill-pair-merged", resource="copper-ore", sends="copper-ore", partial={min_drills=4}},
    {name="IronFurnaceLine", blueprint="furnace-line24", takes="iron-ore", sends="iron-plate", fed_by="IronDrillPair"},
    {name="CopperFurnaceLine", blueprint="furnace-line24", takes="copper-ore", sends="copper-plate", fed_by="CopperDrillPair"},
    -- each takes iron plates off a belt past it and sends the rest on; the bot takes the gears / belts from the chests
    {name="MiniMallGears", blueprint="mini-mall-gears", takes="iron-plate", sends="iron-plate"},
    {name="MiniMallBelts", blueprint="mini-mall-belts", takes="iron-plate", sends="iron-plate"},
    -- three labs for the packs the bot carries (the replay's R18)
    {name="LabRow", blueprint="lab-row"},
    {name="GearAssembler", blueprint="gear-assembler", takes="iron-plate", sends="iron-plate", product="iron-gear-wheel"},
    {name="CableAssembler", blueprint="cable-assembler", product="copper-cable"},
    {name="PipeAssembler", blueprint="pipe-assembler", product="pipe"},
    -- red science at the west or east furnaces of an IronColumn4 standing: the furnaces are the column's
    -- (shared), the gears made beside the machine, copper carried by the bot
    {name="RedScienceAtColumn", blueprint={"red-science-column", "red-science-column-e"}, shared="iron-ore"},
    -- green science packs into a lab of ours (once logistic science is
    -- researched; the bot carries the machine inserters and belts)
    {name="GreenScience", blueprint="green-science-north"},
    -- three more labs with their own red and green machines
    {name="ScienceStation", blueprint="science-station"},
  },
};
