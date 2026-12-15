--[[
  The blueprints the bot knows how to build, as blueprints; a build order
  (blueprints/orders.lua) names the ones to build.

  Each entry:
   - name: the blueprint's name (build orders, logs, storage.failed_goals);
     BurnerToFurnace also has a global, BurnerToFurnaceBlueprint (controllers/blueprints/library.lua)
   - blueprint: a key of BLUEPRINTS below, or a blueprint string itself
   - resource: what its drills mine
   - port_of: (optional) the fluid it is the port of: a tank, built by our building nearest the pumpjack
   - fluid_in, fluid_out: (optional) the fluid its machine takes by pipe, and the one its tank holds: rule
     connect_pipes lays the pipe from the one to the other
   - fluid_in_at: (optional) which of its buildings the pipe joins (a pipe of its own); else its machine
   - far: (optional) how far, in tiles, its resource is looked for once none is found near; the map is
     generated that far round first (crude oil lies 200 to 450 tiles out)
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
  ["green-science-north"] = "0eNqdk/FOwyAQxl+F3N9gRrduri/gQxhjKDvnRXo0wIxm6bsbuq0urtPVvwgc9/u+Ix97qN0O20CcoNqDMzU6qOAhILKIlpAtVsKwMDFiUzvirWiMfSVGwT6kV+FfhBHO1DLfIo4YEgZBnLyglA83wogaXco3T/XYn6dgOLY+pL4eRWtiEpRAAiVsoDrzJoGs5wjV4x4ibdm4bJdNg1CB81uKiaw6GlatsW/QSSDe4AdUupMjXd8TqeNESp81Fd2TBOREifCg228+n3nX1Big0vJXkoTWR0rkOWtmF3elhM9+7SQEtNT+Zv5Crxj0Tq94XWPea2wooD1UZyPA+QB0pr7OKu/KbqR7MXTHxjin0KFNgaxqvcNL2uzM2QitHGhDKFQOxSVofgQp/XNGXYyAlzeDi2ng1c1gPQ18fzN4Ng28vhmsJpL1bEI2M/zvcGr9v3z19Px13zHEvlwui3W5KBbr9VIvVkXXfQGb9KJ/",
  -- DDc    a burner drill into a wooden chest the bot empties
  -- D>     (blueprints/src/burner-chest.json)
  ["burner-chest"] = "0eNp9js1qwzAQhF9FzFkOtbBTrGNfI5TgnyVdkFdBkpsEo3cvlg8tbehx2ZnvmxWDW+gaWBLsCtcP5GDxtgShoKbAzimW5FWvbt5PJGr8oJigwYlm2B91DR69RNjTisgX6d1GlH6mLVaA1czCcqkKF1mDZaI7bJ31k84urHbhd9jkdw2SxIlpt5XjcZZlHijA1vo/q8bVR07sZVPdS/xRJmDiQOP+abZFv7hGP132B2gObUG+HNq8bf2kEMu3PZqubUzTdce6eTU5fwFguH/q",
  -- a science station: one red (A west) and two green machines (north and
  -- south) into a lab, inserters passing the packs on along two more labs.
  -- blueprints/src/science-station.json
  ["science-station"] = "0eNqdld2OmzAQhV/Fmms7igmG4NfoZVVVxplmrRob2U53VxHvXkF+miaQhVwiM9+ZM54DR6jtAdtgXAJ5BKtqtCDhmzboNJKYVDLeSeIdkoA7otyOpHdP9gHRkXh+rVH6zTiMxLjkiSLBvxP/i6S3gEisqiNQMAkbkDdyFIz2LoL8foRo9k7ZvgOnGgQJ1u9NTEazswRrlf4NHQXjdvgBknd0rErVN+9k3Q8K6JJJBk8yw8PnT3doagwgOb0UxkZZy9CiTsFo1nqLQKH10fT2e4UPkJuVoPAJMl+Jrpe/o2VXmooRm9oat2fnyTD+iONnnFiJjkJAbdqh+JB8M0z93vuD4uaqaFzEkDBMN31S2ZmA+nTKsxFiTm9H+QATN7CRarFwAhcc/38CU3f/oFfM8H/R2Nz7X48AyxcNVC8a2C4wUN4b2I4Aq9c2uhi/T76e0V+5aME4f75h1fMN49kyg+XzyPI5CeJ8mcMvMsQ3X1gUyyxe25vy+C8lKSgXWx8Sq9Gm6WkxPs9pOZtcLCRvZ5PFJHksH7xakDi2nvPNyNavreRA7/9QfzDE4VgUWSXyLK+qgudl1nV/AaAqffo=",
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
  ["steam-power-row"] = "0eNqV1dtu4yAQBuBXQXONo0DwidfYy9Wqwu60QcJgAdm2ivzulZPNbuR43c6l5fk/hvFIPkPnTjhG6zPoMzjToQMNPzKagY3hDSOL4U0z41l4eUnHEJGNp2HkLB8jIuuCdRgTs56ZuZIzw9IljP7VemTBMzT9ETjYjAPou/M42D74BPrnGZJ99cbNLXgzIGi4IMUVgYmD9c/4DlpMfKX42sVdmZx+cUCfbbZ4PeDy8PHkT0OHEbTgiyyHMSSbbfCz+w663pUcPkDX03zkIi6/jKut+OHLuNiKK746pf9e4bAr15jym4zaZqpvMmKbqf8yt0Ur5kV7dNrbaHblxOHZRuyvb9WK2vxrbjDOFeiwz9H2xRjcxsT26z22NE0stNs3P0WPsbA+Ycxbq9csb9jwhz3eU2BFgAUFFgRY3sE5Gp/GEHPRocuPbvPHbZeukI/wgQDXFFgR4IoClwS4pMAVAVYUuCbABwrcEGBJgVsCLAiw3BPgPQUW88/rN8Z0qSgr2ZZKqrathKrlNH0Cft6GZg==",
  -- three labs in a row, an inserter passing packs from one to the next, two
  -- poles; the bot puts the packs in the first by hand (blueprints/src/lab-row.json)
  ["lab-row"] = "0eNqVkd1qwzAMRl/F6Foda5of4mfoG4wynFRkYo4cbHddCXn34ZSVQLuwXhlbnPNJ8giNPdHgWSLoEaxpyIKGvWmUd2et4ocnUtY0QbEokx5RsQTykXxQgwmBpVODaT+DMtZJhyqenRqcpQAIHKkHvQhB4NZJAP02QuBOjE25YnoCneJhQmA50jfo7XRAIIkcma7AfLm8y6lvyIPe4hJEGFzgyE6SMfEvBcJlPqcJ7+hsnS7W6d06Xa/T+Y3+3eW9YrdQIBzZU3ut5g+ExT+E1TPC8iYMvbF2Q5ba6LndpJ/9u9nXx/NWz9mqpe2A8EU+zNWizOoiz/K6Lrd5lU3TD/6E5Ws=",
  -- 3 links of the speedrun's refinery column of 10, with a tank of its petroleum at its foot (blueprints/src/refinery.json)
  ["refinery"] = "0eNqtlt1u4yAQhV8Fzc3e4Mjgv5jH6O2qqhx7kkXFYAHeNor87iu72W62sVWoemnh+eYMHI64wEGNOFipPYgLqOaACgQ84FFqtGfSGjX2WpCMKKmfHTFH4n8hcQNiZ0f9w13/mBdYSklrxw4JNs5TMqC3RuHYkxd0nkjtzVLsG/1MGk+kd+RojAcK0mMP4kYLBdka7UD8vICTJ92oWZ5uegQBRqrEXhXCREHqDl9BsOmRAmovvcS3yuXj/KTH/oAWBKOrBAqDcdJLo+ceryCyXUHhDILviolCJy22b6uMU7DYymFmHBon22QmDda06JzUJ5joXVf+3nWYC++6pddu6a6YVsqz/8oTb5KTNaPutkHso+x0BZtHY/OP2P0Ktvhk2PJG40p5Gayq3DqjtWGrd6zrG6USVNh6K9tkMGpFZHXDXqHtI21UfYuN6kAbFeuiWRp94GXI1jIWza1DjMR4tBWKIG4W6NByYx/zaF1V0D4WX/NotSGzjDQp+56wY1WgTdlG3LF9fN4FBR6r48FBkcfTaEcsw38OZqFhupGmnIcCNpKOh14Wlm0A8lBAvgH44rXYnOjfvXDe2OaEyfwcuQexv6AlBx4p/EbrluWi5HWR87yuS5ZXfJr+AKtfAvo=",
  -- its column of 4 plastic plants, coal off a belt (blueprints/src/plastic-plant.json)
  ["plastic-plant"] = "0eNqll92OmzAQhV8FzU1vIMJgfp+i91VVOTBKLBmDbKe7q4h3r7KJ0mrDpLZziZJzZsbzjRnOsFcnXIzUDvozKLFHBT18V8I6OSTDrE6T7hN3xMQuiKM56W824WlyEDYRekyGWagEhXVpstxEb2gdpCAdTtD/45+CHGZtof9xBisPWqhLSC0mhB6GI05yECpblNAO1hSkHvEderb+TAG1k07iVfv58PFLn6Y9GuhZSniksMxWOjnrS5x36PmuSuEDerar1hRGaXC4/spTMDjI5WJyqyLbCwNr+hCtuEdbLv9/iFHfYuS7at2Ql55yti3nnvJiW17d5WrWh+wo9IhjJrVF49A82hXkgW2Y13fzt3keUWfD8QrCF9P8eYlNYI5NSI7t3dxOQqkMFQ7OyCFbZrVxnOx5M7swt/Z54SwPBpm/ADJjniyVRLq+k8AJve8oVISeR8LMfUBhVSDNVJV1JM5+WTZxPFMtbeOApmrvgoFuXrmZc0+g6u10C9+BaAi970C0hL6MBLrxQaXggUBTVVaRQPtlWccBTbW0iQOaqr0NXzXyV4juPInqiGXDdyIYta34jgQj3mllEbtx5D64lGXozkEVymO3Dr88qzisqb7WkYsHVf3fMXFGaLvMxmV7VBsH2f2v4W24FZVVF2xFnBfPg52IO5qzYCfiLuFFsBNxyfEy2IlYqTgPdiJe/bwKdiJ2El4HOxEfPzyC8q/DzYrL1+hvNPbzsaqLruIF77qa8aZY1z+bUfxB",
  -- a storage tank (blueprints/src/oil-port.json)
  ["oil-port"] = "0eNptjUFqwzAQRa8i/lot2Ngp1iV6gBKKHE/TofJISOMmwejuxeqmi67+/wzz3o45bJQyi8LtCH6mAIdXDibFrM7oJxn18tXKJW8LmY8c1zZvFEIxXEziRIth0QgLVlrh/nAt+BKlwL3tKHwVHw6V+JXgUDRmf6Wnw4FqwbLQHa6rZwsSZWX6/Wzj8S7bOlOG6+y/BIsUCytHORwH6Hm0eLSsB/ObcmnX8dRP49AP03Tqhpe+1h81uVkH",
  -- a pumpjack on a crude oil well and a pole (blueprints/src/pumpjack.json)
  ["pumpjack"] = "0eNplz9FqwzAMBdBfMffZHSRLOuKv2Psow3HE0KbYxnbWluB/H8nGKORJCHHPRStGWSgm9gVmhdiRBAavyxw/rfsyKnhSwSurXFomUoFFXUlEK6tiEFIjZZ5IcYEGF5phHkQNdsFnmLcVmT+8la3E25lgEP86UDXYT3SDaepFg3zhwvSb2pf7u1/mkRJMow9pjRgyFw5+szfkqde477NWfSDafyLPVuREQq4kdqftnaP2/KhdNL4p5f3an9uh79puGM5N99LW+gOu7m0J",
  -- steam power in a row of four boilers and four engines (blueprints/src/steam-power-row4.json)
  ["steam-power-row4"] = "0eNqV1tuOmzAQBuBXsebaRGDMya/Ry6qqDDvZtWRsZJtuVxHvXpGIdpWlJHOJ8P8xDDMSF+jtjFMwLoG6gNU9WlDwLaEe2eTfMbDg3xXTjvnzOb75gGyax4mzs58D672xGCIzjun1IGeaxWsW3atxyLxjqIc34GASjqA+PY6DGbyLoL5fIJpXp+1agdMjgoIrkt0QWDgY94K/QRXLDw7okkkGb8nrxcdPN489BlAF34RbacBh8tEk492qr0R+qjh8gGqWhX/Ji4f55ihePozLo7h8XP1RvOK77ft/C8pTtefUTzrNMdM8ychjpn32rY6Z7i+zDXK2DvKOI7Yen6qFw4sJONxuyx22yP+VN2prM7Q4pGCGbPL2qPf5fplFQfPqB5wglnfHbeM4B4chMy5iSIdb1d43reVfaiopckOAJQWWBLgi9YIA15/gFLSLkw8p69GmHXeDu3t4/cr3ckORc4rcEuSOAncEuCXAIifADQUuCHBNgQUBrihwSYAlBZYEuKTAFQEWFJi0exSYsnqUzRPt+vvzC0O8nqhq0VVSyK6rC9mIZfkDZ700lA==",
  -- four boilers and engines with no pump, carrying on a standing row at its free end: the water passes through its
  -- boilers. The last boiler of the string (east) is that end, not built (blueprints/src/steam-power-tail4.json)
  ["steam-power-tail4"] = "0eNqV1t2OmzAQBeBXseaqlZwIjPnza/SyqipDZjdeGRvZptso4t0rkqaNNlmSuQPh8+kwsgVH6OyEYzAugTqC1R1aUPAtoR7Y6N8xsKSNVezFT4F13lgMkWm3Y+hejcPI0l4n1usQDsw7plnw7+xL2iOzOqa/Cc5Qx8SZWZYjQ7dj/uV0uaxOezywN2+cYs4n1k3Gpq/AwSQcQF0V5GB67yKo70eI5tVpu3R2ekBQEJfKm3MrmDkYt8PfoPL5Bwd0ySSD5+Tp5vDTTUOHAVTOL8K5K3AYfTTJeLfoC5FtSw4HUPU885u8eJiv1+LFw7hci8vH7dfiJb87vs9HUGzLe071pFOvM/WTjFxnmmffap1p/zODtnaDFvsUTL8ZvV2bUXafyzOaVz3gcmK9D9xl20zBYdgYFzGk1d3fbMuZw84E7M+PG37TSVDkmgAXFFgSYEmaBQEur+AUtIujD2nToU133AvcfoRzcStXFDmjyDVBbilwQ4AbCtwS4JoAi4wAVxQ4J8AlBRYEWFLgggAXFFgSYEGBSWePAlOOHuXkieuT9+mXvPj3Kb8FmuU/5xeGeFpfVqItpZBtW+WyFvP8B6HFPkY=",
  -- electric drills either side of a belt, poles in the gaps of one row, two inserters into chests at its
  -- end: the coal column. It was "Best Possible Early Game Miners" (factorioprints.com -L5LF1_hgqswJ7ZKsJyk) on
  -- underground belts until 2026-12-05, which held R39 back until logistics (blueprints/src/drill-column-chest.json)
  ["drill-column-chest"] = "0eNqd1tuK2zAQgOFXEXPVgrJkfIx936coS/FhNjugSEFSml2C373E2zZb4pSRL43g81jwy7pAb0509GwjtBcwXU8GWvhmaIieBzV6NiYo4vhKXgUeSbkX1ameTNTq6AwFxVbFV1L77hiui86S8u6sVTw7NbxSiEF1UXEMiuyovlinTnYkv/fuZMdZCq3qT2zGrjekenpxnpRxew6Rh/AVNHCkA7SfZtXAg7MB2u8XCLy3nbmOb7sDQQv0e/rNgS3b/Wb+CJg0sB3pDVqcnjWQjRyZPoj54f2HPR168tCi/kNF39lwdD5urnOChqMLHNnZ6+veoM2fSg3v0G6fyknDyJ6Gj9XdpO/YLJlFCZsns5mELZLZXMKWyWwhYatktpSwdTJbSdhdMltL2CaZ3UlY3Ca7jchN7wxFoeGK0kSpYXprKIoN02tDUW6Y3huKgsP04lCUHN6aWz7I73x8dFoWS/xuLV+I+GYtX0v4bLt6c7YiH1f7ucjPUv3y0T8LsyU/X+uXMr9Y6zcyv1zro3CDbtmGQ2fM5u9rrpe5e774dMFZ4up1XP2A263j5iNryUv/I2Il2sf8FiLbQD6Svzezh+ZSGzkKyCJxzFtvZ+dGspv5Rv6fjKvlncxzIVT+Az1r+Ek+zMtllTVlkRVNU2FRZ9P0C8T+HA8=",
  -- electric drills either side of a belt, its end open for a line laid on to a furnace block; poles in the
  -- gaps of one row, as the replay's first electric drills (R23, 10:37); no underground belts, so it needs
  -- no logistics (blueprints/src/drill-column-belt.json)
  ["drill-column-belt"] = "0eNqd1t1q2zAUwPFXOZyrDZQS+SOOfb+nKGPY8Yl7QJaMpHQtwe8+7G5rIQkc+dLI/GQJ/rKu2JkLTZ5txOaKpu3IYIM/DJ2i5xP0no0JQBxfyEPgnsCdoYWOTFQwOUMB2EJ8IRjaKSyDzhJ491sBxwBke3ATWTg7v75l2BI4C9+sg4vtyQ/eXWy/gqGB7sKmbztD0NHZeQLjBg6RT+E7KuRIIzZfPlkhn5wN2DxfMfBgW7OswrYjYYP0dxG7kS3bYbeuBWeFbHt6w0bPPxWSjRyZPoj14f2XvYwdeWy0+kdF39owOR93y3eiwskFjuzsMt0bNvlTqfAdm/1TOSvs2dPpY/Q4qxs2S2a1hM2T2UzCFslsLmHLZLaQsIdktpSwVTJ7kLDHZLaSsHUye5Swep/s1iI3vTMtCk1vKE2Umk5vTYti0+m1aVFuOr03LQpOpxenRcnpz+buH+Q3vn50Whb3+ONWvhDx9Va+kvDZfvPm7EW+3uznIj9L9ctH/yyd3fPzrX4p84utfi3zy62+Fm7QZ7ZhbI3Z/Z9mudPd8sWXC849rtrGVQ+44zZuPbKWW90r+bAOl4esLousqOuDLqpsnv8Ah+Scdw==",
  -- the long furnace block: twelve stone furnaces, all plates on the one belt (the west furnaces' go onto a
  -- second belt, not chests, that runs round the south end and side-loads onto the plate belt), the ore belt's
  -- head fed from both sides: ore from the east onto its east lane (half the belt, 7.5 ore/s, 24 furnaces' worth),
  -- the west lane for coal from a feeder on the west (the bot fuels the furnaces while the belt brings none);
  -- the ore belt is dead at its end, nothing chains after it. Coal comes in from the west on the free tiles of
  -- the head's row and goes off north to the next block; an inserter takes it into the west feeder (2026-12-10);
  -- blueprints/src/furnace-block-merged.json, the coal parts by tools/make-smelter-pair.js
  ["furnace-block-merged"] = "0eNqt2e2OmzoQBuBbsfynXQkqbPyZXkpVVSRMuqjERNhpu1rl3iuyW53u6WAVT34mgUcxb2Yyhme+Hy9wnoeQ+O6Zj90eRr7jQrKYpgDseJlDd4DIYEiPMLM49MCmI+sCm2ZgexhTxbpxZOexSxDZFNhy2vI+e58egf2AmJa3Its/sY5FOEyhf/l8ni6hZ8tBcbqkRwahf/h4e/2bfhfZI3Q9S923xZ5h8YcUGXQxsbELwN4fAXqY2XGeTrdzl48eWBd69g3gHG+H377E7fDjNLPD1I1/n7cc88ArPiQ48d0fl6Xiw2EKke8+PfM4fA3duFyp0J2A7/jtKtWvV4lfKz6EHn7ynbh+rjiENKQBXk59PSHNXYjnaU71skBe8fMUhzRMYUF/8l0tP+iKP/Gd/KCvr8TTl3A57WFe2OqfpSwkK94PMxxejhdyg9vk3PaNqzawIseqN6wrYFuM1WRWYawhsxpjLZk1GOvIrMVYT2YdWgEN2fWoK8iuaFBY0mGBwi0dxpsMvdoEWm5Cr3aHt330L1e9FBtCmn9HarGq2D+UIUSYE8zrHRVfnFtvqeukzpK+hGxypGxWI1gX6+zCpaClahBSbk4VU9pNqaI9VypKqjipKanipKGkipOWlqpDSLc5VUzxm1JF/5vahpIqTgpKqjgpKaniZEtLVTSIqTbHijJ6U67on3hrKLnipKXkipOOkitOemKuEpm5m+25YozYlCs+6yhJCXbFbCnJrpiKEu2KSZyaBDLwqO1jE8psm5vwqVCRBqcVkzQ54aYmjU4rZmZ2OnXjWMMIhzQPh/o8jZDh0X2ollu9PNdu5XSWK18tujPUunS1OGdKV4tztni1+C5Nu9Llrni+dL24Z5oN+0aT22CY8q25yd6mkWQXHZ1NS3bRGzVGkV10KDSa7KI/eWPILjrsGEt28Vs1xtFh9C/ceDqMFplt6DBac5ZecwItOksvOoHfHS2vurrNtR+r6DB+KTQdxi+FocNoB7KWDqMtyDo6jPYg6+kw2oRcQ4fxLuTEHWS0DTl5BxntQ+4OxYc3IneH6sM7kbtD+eGtyJnip2D/DX24bMtlkZddudzkZV8s52HfkB82rsCiGM7H52UxnP/F+fLnrioPq2JY52FdspvOPiT2pvyhdp19qu0JZddm4f9X3eeKf4c53l5pI71WUnlvhLLyev0FtkEAqg==",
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
  ["drill-pair-merged"] = "0eNqt2NuO2jAUBdBfifwcRvEtt+/oW1VVAayRK8dBiWkHofx7xcCgjmbjCh+/wzoCvLcPObOtO5rDbH1g/Zm5YWsc69m3P1NhnNmF2e6K/WydK3aTO45+KX5N1pt9sT0VQ7EcnA3BzIX1YSomb4ppNsXWuMBKZoMZWf+PXzK7m/zC+u9ntthXP7jLSD+MhvXsY9pmtN761837ULaWzPq9eWM9X3+UzPhggzVX4vbGMA9+OUxz2NzmHqbFBjv5C/7GevmiS3ZiffWi15tw+umP49bMrOcl29vZ7K6vb9fyaZYjVpBZgVhJZiViFZlViNVkViO2JrM1Yhsy2yC2JbMtYjsy28E4VPQ84JxlCBpMGqdHjcOscXrYOEwbp8eNw7xxeuA4TBx/HDnc2l98HitL/jl6Kp3HX0ubi4cB510uHidHVNl8eBwFp/o6dmWJz/nkIt2HZ1PIbD5sRKGy+bhnhH48YBkH5zb3MYfJma+8iu03ok7l4GEXTSqHK0s8U1KXfEQ+afqVeIdhPcmKDuNtjtNhGGkp6DD8uaSkwzDFUtFhuNVJTYdhEmRNh+FmJxs6DJtMthkCAqMnc0QPZk9lyB6uXZUhfPhCVRnSh9tSSeoe1saKTinqJtDGykPpXDwMpKpz8fiQqyabj48NfU0VsdtGdeRF5j4Adriu8g2ABaZ5vgG4FLQg7mKcx1YULZM9eOS1SvZwwWidVFb4ONSPv8v/0V1cbtLlNi636XITl7t0uY7KdZUu67jM02UVlx9fkR9PlAF5BeGaV2d4WAMjVj9eTJ/7+4N1fXmo/dvMy/s7dC06rYTqupqrRqzrX1IbvZM=",
  ["furnace-line24"] = "0eNqtm+1u2zgURF9F4G+70OWXJL9KUSychN0VoMiGrCxaBH73wk2ANrtz6ZKjnzHiIxDjkY50qVfzML2k8zLOqzm8mun4kCZzMNY3l/U0p+bryzIfH9OlSeP6T1qay/iUmtPX5jg3pyU1D2lad81xmprzdFzTpTnNze1rt8/NzoxrejaH3w6xM+Pjab6Yw+dXcxn/no/T7ajz8TmZg/l5xP37Ec11Z8b5KX0zB7l+2Zk0r+M6prevvn9hXY7z5Xxa1v378c6ny7iOp/kG/WYOe/sp7Mx3c7CfwvUd8f2v+eX5IS037O6PSVmQ3ZmncUmPb/8vtoDb5rjuA9cXYCWH9R+wfQXWIWygsR5hI40NCNvR2IiwPY3tEHagsT1sQEtzB8gVmistBFseLBDseDA+yfBtE1g34fsmsHDCN05g5YTvnMDSCd86gbUTvncCi2f54glsnuWbZ2HzLN88C5tn+eZZfFXmm2dh8yzfPAubZ/nmWdg826km8dG5/sf1bxdmgOz/HLIXlTL8RhnnS1rWtOj2BeNwra5fOjJkkVKDbLNIq0agE/f5hTsu1QiQvjhVRAlFqcKfrItMqhjZMaliZM+kipEDl2oPhL8tThVRpChVeEH1lkkVIx2TKkZ6JlWMDFyq0gJmLI4VYrqiXKF2+J7JFSMHJleIDC2TK0YKmasFTFueK8K4olzxfVHwTLAKMzDJKszIRKswSWsSIDyhXJsgpsyb8B1kpMRJYVLmpDApdVKYpDsJ0J5YLk8QU2ZP+F47UvqkMCl/UpiUQClM0qAEyE9XrlAQU+ZQ+KlER0mUwqQsSmFSGqUwSY+yQIC6co+CmDKPws9vOkqkFCZlUpjZUyqlMEmXskCC+nKXgpgyl8JPunrKpRQm5VIKk3IphUm6lAUS1Je7FMSUuRR+JjhQLqUwKZdSmJRLKUzSpSyQoKHcpSCmzKXw09OBcimFSbmUwqRcSmFmXOr5OE37NKXHdRkf9+fTlDJ4PGpq21LgHZ6U8kKeZ6sXrAxcXe2CFZ6vXbDCC9ULVuafbaxdsQbsapesAfv6NeN5ZDtUrxkDpa1eswKU6jXj+aCIrV2zBnS1a9aA9WcvPK8TCdVrVoCxes0KsCsYIsbctEmIKXvMnmSJKXvMTVKEmLLH3CYfIabsMTclEGLKHrPndWLKHrM7fYgpe7yz1SfwZLzXh5izx/ylxHY8GbfP8u1TtvtYvn7Kfh/H90+5fDm+gMqOH8c3EG/5EcdXED83Ecd3ULlkOr6DVtlvx3cQb/sRx3cQ3+eK4zuoXKYd30F8/yae76DFHfR8By3uoK/v4N5lHcY7nowT9J4nKwkGnqwkGHmykmDHk/FZ1Pc8GZ9F/cCTFZUJ7QZofB4NsgEan0jDBjXU9i5v0ENFZ8IGRVR8JmzQREVowgZVVIwmbNBFRWnCBmVUnCZs0EZFauIGbVSsJm7QRkVr4gZtVLwmbtBGRWziBm1UzCZu0EZFbeIGbVTcJnbVL3X9ehqloPt6tNxBD/XoNo/u2mr0PbLw788pZFtNvpNhV//O350fXmY3xj2yv0MO1eRwh1w1ic6+/ChdV/+25r7No4kCujz5v/37sjP/puXy868Q7RC89cMQxXf2ev0B/HNw1A==",
  -- one red science unit on two belts that run past it and on: iron plates (west) into a gear machine, copper
  -- plates (east) into the red science machine, the packs into a lab (blueprints/src/red-science-line.json)
  ["red-science-line"] = "0eNqd1e2OojAUBuBbac6v3QTMlA8F9iLmAjaTTcETbaa0pK3jTAz3vkEdohE35+xPUnn69sArJ2jNAQevbYTmBEa1aKCBV4vC41aETqPtUBysjsJZEY9OtGhiaIT2zorBqIhB/DhiiD+FslvRuWFAPy+gmhb8wYpBhSh0PP/I2V9CiR0qL3rV7bXFRMT9/ZbzghJGtZCAjthDc5M3Ad05G6D5fYKgd1aZ6QhW9QgNqEN0vYra2fQqpoPq3mFMQNstfkIjx7cE0EYdNV6Q88XXH3voW/TQyOQbuwQYXNATOO3yCU25KhP4gkauynFMHu7O5ru1Degj+udEvirHBLbaY3dZrRbAfAZVCNi3Rttdep1SKp/j5Rn32Onh34N52LEgHGFzt8vNEYoFsGTMZEOZyfo/Z1Lfz2R6l9PpdUyPe0SzNIsNIXp+p99El9mCWM1i6JUxKRrsotddOjiDzwddLL9uNU/7jlota/Jl5qJXNgzOx3Qq/qOUXaUXyvOSkuxWLDdj55UkN2fnpbkFO29Gckt2Xpq7Zucl/afJDTsvza3YeQuSW7PzktyM37eS5PL7RnP5fVuTXH7faC6/b6TvT8bvG83l960iufy+0Vx+32qSy+8byc35fZOkD1HOL9wS/JbAB/pwvirXWV0WWVHXa1lssnH8C00m2cY=",
  -- a science station on belts: a red and a green machine put their packs on one belt, a lane each, and four labs
  -- take from it; iron, copper, inserters and transport belts come on belts and pass on (blueprints/src/pack-station.json)
  ["pack-station"] = "0eNqd2d1uozAQBeBXsXwNVcyfgX2MvVytVg6ZJlbBIOzstqry7ivSpk0baM9wWSX+Jj7gcJQ+y217pGG0Lsj6WbZmS62s5c/GkmtI+GCC7Z3ondhSG3wtjBhpJ4zbCSP2I5ET/vW9nWkO1pEYjkEMpnnw4ryQzisjYURrHAkyzSES9/1xFK3ZehHMA4n7se+EDT/E0JpAPhLWeRoDjf486TxaDMZPpIykDdTJ+uqTR9I2vfOy/vUsvd07006bcaYjWU97kqdIWrejR1mrUzT3nn5vfbBN/LqZeNrA1ark9DuS5IINll7GnP94+uOO3ZZGWavoQhnvqdu21u3j10RiJSM59N5OUU5DH2Wd3eWRfJK1ustPkRypscO02I69i/dkxvjfgaiV04f9NClZOSn/OMkcQ9+dL+7nPd9MTJkT1WZ+5FLINwOz6P26uH18MG5Hu/hyT9wOTD6EubMjNS+vqmRGz9/078UcEgtAvFyG9C4/zRAaIArWhyoBsVwSsxmwAkCVcES1ia4P6WJm1XxmSn29/O0+XFqfMEKvoA2ljNAr6DKqDMtILdxYKgdDWgQKRkpn5PuYNCOmW3I+p/f73XembWNqqQmjbeKhb2n5hC/tuuJxxddcsuFx5Tec4nHqm90mybrd6gUuXccpteBl69Jb9N7PRBiN80M/hngqGbfU5XRsPt+E5ZxbwK5iuRp3UxZcsoNQkFuxg4DcdMMPAoMVO4gEchN2EJib8oPA4IwdRAq5OTsIzC34QWCwZgeRQW7JDgJzK34QEJxt2EHkkKvYQWBuwg8Cg1N2EAXkZuwgMDfnB4HBBTsIDbmaHQTmlvwgMLhiB1Eibr5hB4G5ih8EBifsICrITdlBYG7GDwKD+c1SQU0t51dLEF7RLUF5RbmEylq+ol1CcLGmXmIyv18qqK8V/IIJwisaJijzK6aCKlvB75ggvKJkgjK/ZSqotRX8mgnCK3omJmt+0VRQcdP8pgnCK6omKOOnT3M6rM7YLlQJdc52oYalC7YLFRat2S70/Ncl28Ueprriw9CTqdzwYehrvlR8GPupt2T+Wqmvv4bmvHSlNx256R+Df2n055fzIqnyLMmqqlCZTk6n/y01ms8=",
  -- before green science: inserters and transport belts on two plate belts, one gear machine for both, both on one
  -- output belt, the inserters on its left lane and the belts on its right; iron passes on, copper ends at the cable
  -- machine (blueprints/src/pre-green-science.json)
  ["pre-green-science"] = "0eNqdmN1u4jAQRl/F8tWu5FTYjhOS3u1rrKpVCFOwZOzIMdtWFe++Cj9bKEk7kxskQnI882nOgHjnK7eHLlqfeP3OXbMCx2v+C55DBLaJAJ71rQXfQs2s7yEmiD1r/Jql2Pi+CzGxFbjUs12zBhY8Sy+Bda5JcLouWPDANtBEtmvarfXAnkNkq5C24vg6PDPcEvap259g7MfHUcEzm3rm4Dkx13gQ5+PO16PdbNPPR2Zj8Kxr+h6GjwRrQ9dBZODXPWsSS1tgbbNycCmCC24T7Hh9FYDgtg2+5/Xvd97bjW/ckIlvdsBrfqmIHwS3fg2vvJYHMXLj/1yyodCr29XhSXDwySYLp0OOb97++P1uBZHXUlwYQx+7lbN+k53rzSQXvAu9TTb44bRXXpsHI/gbr+WDOQgeobXd8PCp9ezYLh9K/HSMEnc93aHLG/TaRmhPn+YjQI0AXmrVD+Ywgshntm5uWwcHbYrB2zZrbWz3No0FYBD16psDrgKQaoRYEBIoxxMoZyZQ3SZwNaZ3RywJfVeovivCKOGIckGIUt6N53IMOdsr/SnbGHw2bLLsZQvgxiKWipDxmf9tJBS/pBkfLznXMFnehnC33u6Povh1xn+bAcUwWU1k8OFYv2ucy07rwrZZFxxMT+7EzpJLGk5/vQBkNa+6CZxazKvu6NQYT87kTQykUvPaneTpmbyJYVEfwnwa+TuUOqMWmG2kDJmL2nKqIHMViluSuRrFXZK5OYpbkbkGw9ULMrdAcSWZW6K4isxdoriazK1QXLpvEiWcniEcyjhNN06ilNN05STKOU13TqKk03TpJMq6nG6dRGmX07WTKO9yuncSJV5OF0+izMvx5i0p33S5IXMl6sdgXpDBuCBKesG4JJZ0MGoF5RUdjFpBZkEHo1aQkXQwagUZRQejVpDRdDBqBRm6d7gVZGaIh1pBhi4ebgUZunkKZZ6hm6dQ5hm8eWay4rE/0wq8eQUNjDev/AL8JPhfiP3xnSlUZXKVV1Uh81IdDv8AKopSSQ==",
  -- four stone furnaces making steel (the replay's R51), between an iron plate belt and a coal belt that go on
  -- past it (blueprints/src/steel-furnaces.json)
  ["steel-furnaces"] = "0eNql1t9ugjAUBvBXac41LLYUEF5lWZaCZ0uzUkhb9yeGd19ELzQ7muG5Mib0V7/wHdsDdG6PU7A+QXsAZzp00IIWMY0exds+eNNjFIP5sP5dxIToRIfpC9EL44UNoxeTMwlFhy4J43fCiH40bvkOGdiEA7QX22Rg+9FHaJ8PEO27N+64szcDQgvLBvkCwpyB9Tv8hlbOLxmgTzZZPC08P56C8XEaQ8rPu01jtMmO/kh+Q7t5KjP4WT7ns/Dz6vdDhwFamcHOBuxPz2/nbDUrKVaxWUWxBZstKFazWU2xJZstKbZisxXF1my2ptjtw2x5r7cNmyV7KzdslyyulGyXbK5UbJesrizYLtldqdkuWV5Zsl2yvfL2sC2HQ34+HP6yxalkBFlfINZHDAnD3/Xy7r/29VRJ9S9S323+9UTptUkL4hDYrEpKDo6SnKTkzCjFS0qRxaqk5MgpzUlKTpsqeUlrgqxWJSWHVdWcpOScqu3tpINxLkeHfQq2z6fR4e3fS19mmkc58q0Um7Wcvnsnko9y5Msp1PGe+YkhLgvKSjWlVrppKqlrNc+//ZarPA==",
};

return {
  blueprints = BLUEPRINTS,
  entries = {
    {name="IronColumn4", blueprint="furnace-column4", resource="iron-ore", product="iron-plate"},
    {name="BurnerToFurnace", blueprint="burner-furnace", resource="iron-ore", product="iron-plate"},
    {name="CopperColumn4", blueprint="furnace-column4", resource="copper-ore", product="copper-plate"},
    {name="CoalRing4", blueprint="coal-ring4", resource="coal", product="coal"},
    -- crude oil: its first is what researches oil processing (R85 of the route; the replay builds 16)
    {name="Pumpjack", blueprint="pumpjack", resource="crude-oil", far=600},
    -- the tank the crude is piped into (connect_pipes), at the edge of the base nearest the pumpjack: where the
    -- refineries will take it from
    {name="OilPort", blueprint="oil-port", port_of="crude-oil", fluid_out="crude-oil"},
    {name="Refinery", blueprint="refinery", fluid_in="crude-oil", fluid_in_at=24, fluid_out="petroleum-gas"},
    {name="PlasticPlant", blueprint="plastic-plant", takes="coal", fluid_in="petroleum-gas", fluid_in_at=31},
    -- stone, for building
    {name="StoneToChest", blueprint="burner-chest", resource="stone", product="stone"},
    -- power: an offshore pump, a boiler, a steam engine and a lab
    {name="SteamPower", blueprint="steam-power", resource="water"},
    -- three more boilers with their engines on a pump of their own (the replay's R19-R20)
    -- (`carried`: later rows carry it on, so it goes where the whole line leads away from the base)
    -- (the rows' boilers are fed by burner inserters off a belt of their own: `takes` coal at its head by the pump)
    {name="SteamPowerRow", blueprint="steam-power-row", resource="water", takes="coal", carried=true},
    -- (`tail`: built instead of it when a row of ours has room at its end: no pump, no new stretch of shore)
    {name="SteamPowerRow4", blueprint="steam-power-row4", resource="water", takes="coal", tail="SteamPowerTail4",
      carried=true},
    -- (`anchor`: the last buildings of its string are those of the row it carries on, not built)
    -- (`carries`: its belt goes on from the row's, with no line to lay)
    {name="SteamPowerTail4", blueprint="steam-power-tail4", resource="water", carries="coal", anchor=1},
    -- a column of electric drills on coal, built with those that have a place (at least min_drills)
    {name="CoalColumn", blueprint="drill-column-chest", resource="coal", product="coal", partial={min_drills=2}},
    -- the same on a belt, for the boilers (its end sends coal to the head of a power row)
    {name="CoalBeltColumn", blueprint="drill-column-belt", resource="coal", sends="coal", partial={min_drills=2}},
    -- Drills on the ore and furnaces off it are joined by the connect_belts rule: a belt's end sends an item
    -- (`sends`), a belt's head takes it (`takes`); plates go on to the assemblers that take them, each of those
    -- sends on what it doesn't take to the next.
    {name="CopperDrills", blueprint="drill-column-belt", resource="copper-ore", sends="copper-ore", partial={min_drills=2}},
    -- all plates on the one belt (a second belt carries the west furnaces' round the end); no product: nothing for the bot to take
    {name="CopperFurnacesMerged", blueprint="furnace-block-merged", takes={"copper-ore", "coal"},
      sends={"copper-plate", "coal"}, fed_by="CopperDrills"},
    -- the pair for a lot of ore: 18 drills in two columns merged into one belt, 24 furnaces taking it
    {name="IronDrillPair", blueprint="drill-pair-merged", resource="iron-ore", sends="iron-ore", partial={min_drills=4}},
    {name="CopperDrillPair", blueprint="drill-pair-merged", resource="copper-ore", sends="copper-ore", partial={min_drills=4}},
    {name="IronFurnaceLine", blueprint="furnace-line24", takes={"iron-ore", "coal"}, sends={"iron-plate", "coal"},
      fed_by="IronDrillPair"},
    {name="CopperFurnaceLine", blueprint="furnace-line24", takes={"copper-ore", "coal"}, sends={"copper-plate", "coal"},
      fed_by="CopperDrillPair"},
    -- the steel stays in the furnaces, for the bot to take
    {name="SteelFurnaces", blueprint="steel-furnaces", takes={"iron-plate", "coal"}, sends={"iron-plate", "coal"},
      product="steel-plate"},
    -- each takes iron plates off a belt past it and sends the rest on; the bot takes the gears / belts from the chests
    {name="MiniMallGears", blueprint="mini-mall-gears", takes="iron-plate", sends="iron-plate"},
    {name="MiniMallBelts", blueprint="mini-mall-belts", takes="iron-plate", sends="iron-plate"},
    -- what the green science machines are fed, made from plates (nothing else makes inserters): iron and copper plates
    -- from the furnace lines
    {name="PreGreenScience", blueprint="pre-green-science", takes={"iron-plate", "copper-plate"},
      sends={"iron-plate", "inserter", "transport-belt"}, lanes={inserter="left", ["transport-belt"]="right"}},
    -- three labs for the packs the bot carries (the replay's R18)
    {name="LabRow", blueprint="lab-row"},
    {name="GearAssembler", blueprint="gear-assembler", takes="iron-plate", sends="iron-plate", product="iron-gear-wheel"},
    {name="CableAssembler", blueprint="cable-assembler", product="copper-cable"},
    {name="PipeAssembler", blueprint="pipe-assembler", product="pipe"},
    -- red science at the west or east furnaces of an IronColumn4 standing: the furnaces are the column's
    -- (shared), the gears made beside the machine, copper carried by the bot
    {name="RedScienceAtColumn", blueprint={"red-science-column", "red-science-column-e"}, shared="iron-ore"},
    -- red science fed by belts: iron and copper plates from the furnace lines, each unit passes them on to the next
    {name="RedScienceLine", blueprint="red-science-line", takes={"iron-plate", "copper-plate"}, sends={"iron-plate", "copper-plate"}},
    -- green science packs into a lab of ours (once logistic science is researched); inserters and transport belts
    -- come on one belt, a lane each, from PreGreenScience, and the belt goes on to the next
    {name="GreenScience", blueprint="green-science-north", takes={"inserter", "transport-belt"},
      sends={"inserter", "transport-belt"}, lanes={inserter="left", ["transport-belt"]="right"}},
    -- a red and a green machine, four labs on their pack belt, all fed by belts (iron and copper plates; inserters and
    -- transport belts a lane each, from PreGreenScience); what comes goes on to the next station
    {name="PackStation", blueprint="pack-station",
      takes={"copper-plate", "iron-plate", "inserter", "transport-belt"},
      sends={"iron-plate", "copper-plate", "inserter", "transport-belt"},
      lanes={inserter="left", ["transport-belt"]="right"}},
    -- three more labs with their own red and green machines (the north green machine has the belt; the south one is carried to)
    {name="ScienceStation", blueprint="science-station", takes={"inserter", "transport-belt"},
      lanes={inserter="left", ["transport-belt"]="right"}},
  },
};
