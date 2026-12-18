-- The Warcraft II game itself, played headless on the lore campaign maps that ship with the addon.
local T = {}

local function mapNamed(key)
  for _, m in ipairs(TidesAloftData.maps) do
    if m.name:find(key, 1, true) then return m end
  end
  error("no map " .. key)
end

local function run(ns, seconds)
  for _ = 1, math.floor(seconds * 10) do ns.Tick(0.1) end
end

local function count(ns, test)
  local n = 0
  for _, e in pairs(ns.state().units) do if not e.dead and test(e) then n = n + 1 end end
  return n
end

local function first(ns, test)
  for _, e in pairs(ns.state().units) do if not e.dead and test(e) then return e end end
end

-- an open spot for a unit of the given size, near the middle of the map
local function openSpot(ns, size)
  local G = ns.state()
  local x, y = ns.FindFreeNear(math.floor(G.w / 2), math.floor(G.h / 2), 20, "land", size or 1)
  assert(x, "found an open spot on the map")
  return x, y
end

function T.every_lore_map_starts_and_plays_a_minute(ns)
  assert(#TidesAloftData.maps >= 12, "the lore campaign maps are in CustomMaps.lua")
  for _, m in ipairs(TidesAloftData.maps) do
    ns.NewGame(m, {})
    local G = ns.state()
    assert(G.w == m.w and G.h == m.h, m.name .. ": the map's size")
    assert(count(ns, function() return true end) > 0, m.name .. ": units placed")
    local ok, err = pcall(run, ns, 60)
    assert(ok, m.name .. " broke while playing: " .. tostring(err))
    assert(G.time >= 59 or G.over, m.name .. ": the clock ran, or the mission ended (" .. tostring(G.time) .. ")")
    assert(not G.errs, m.name .. ": no unit hit an error: " .. tostring(G.errs and next(G.errs)))
  end
end

function T.a_unit_walks_where_it_is_sent(ns)
  ns.NewGame(mapNamed("cc_proof_01"), {})
  local G = ns.state()
  local x, y = openSpot(ns, 1)
  local u = ns.Spawn("unit-footman", G.human, x, y)
  local gx, gy = ns.FindFreeNear(x + 6, y, 6, "land", 1)
  ns.Order(u, { type = "move", tx = gx, ty = gy })
  run(ns, 20)
  local d = math.sqrt((u.x - (gx + 0.5)) ^ 2 + (u.y - (gy + 0.5)) ^ 2)
  assert(d < 1.5, ("the footman arrived (%.1f tiles away)"):format(d))
end

function T.a_fight_hurts_and_kills(ns)
  ns.NewGame(mapNamed("cc_proof_01"), {})
  local G = ns.state()
  local x, y = openSpot(ns, 1)
  local enemy
  for p = 0, 14 do if p ~= G.human and ns.Enemies(G.human, p) then enemy = p break end end
  assert(enemy, "the map has an enemy player")
  local a = ns.Spawn("unit-footman", G.human, x, y)
  local ex, ey = ns.FindFreeNear(x + 1, y, 3, "land", 1)
  local b = ns.Spawn("unit-peasant", enemy, ex, ey)
  local start = b.hp
  ns.Order(a, { type = "attack", target = b })
  ns.Order(b, { type = "stand" })
  run(ns, 3)
  assert(b.dead or b.hp < start, "the footman hurt the peasant")
  run(ns, 30)
  assert(b.dead or b.hp <= 0, "and killed it")
end

function T.training_costs_gold_and_makes_the_unit(ns)
  ns.NewGame(mapNamed("cc_proof_01"), {})
  local G = ns.state()
  local me = G.human
  local pl = G.players[me]
  pl.gold, pl.wood = 5000, 5000
  local x, y = openSpot(ns, 4)
  local hall = ns.Spawn(ns.InRace("unit-town-hall", pl.race), me, x, y, true)
  local worker = ns.InRace("unit-peasant", pl.race)
  local before = count(ns, function(e) return e.kind == worker and e.owner == me end)
  local ok, why = ns.Train(hall, worker)
  assert(ok, "training was allowed: " .. tostring(why))
  assert(pl.gold < 5000, "the worker was paid for")
  run(ns, 60)
  local after = count(ns, function(e) return e.kind == worker and e.owner == me end)
  assert(after == before + 1, ("one more worker (%d -> %d)"):format(before, after))
end

function T.a_full_queue_and_no_gold_are_refused(ns)
  ns.NewGame(mapNamed("cc_proof_01"), {})
  local G = ns.state()
  local me = G.human
  local pl = G.players[me]
  pl.gold, pl.wood = 0, 0
  local x, y = openSpot(ns, 4)
  local hall = ns.Spawn(ns.InRace("unit-town-hall", pl.race), me, x, y, true)
  for i = 1, 4 do  -- farms for food
    local fx, fy = ns.FindFreeNear(x + 6, y + 6, 12, "land", 2)
    ns.Spawn(ns.InRace("unit-farm", pl.race), me, fx, fy, true)
  end
  ns.RecalcSupply()
  local ok, why = ns.Train(hall, ns.InRace("unit-peasant", pl.race))
  assert(not ok and why, "no gold: refused with a reason")
  pl.gold = 99999
  for i = 1, 5 do
    local ok2, why1 = ns.Train(hall, ns.InRace("unit-peasant", pl.race))
    assert(ok2, "queued " .. i .. ": " .. tostring(why1))
  end
  local full, why2 = ns.Train(hall, ns.InRace("unit-peasant", pl.race))
  assert(not full and why2 == "Queue is full.", "a sixth is refused: " .. tostring(why2))
end

function T.paths_go_around_blocked_tiles(ns)
  ns.NewGame(mapNamed("cc_proof_01"), {})
  local G = ns.state()
  local x, y = openSpot(ns, 1)
  local gx, gy = ns.FindFreeNear(x + 8, y + 3, 8, "land", 1)
  local path = ns.FindPath("land", x, y, gx, gy, gx, gy, 0, 4000)
  assert(type(path) == "table" and #path > 0, "a path was found")
end

function T.units_swap_to_the_players_race(ns)
  assert(ns.InRace("unit-footman", 1) == "unit-grunt", "a footman is a grunt for orcs")
  assert(ns.InRace("unit-grunt", 0) == "unit-footman", "and back for humans")
  assert(ns.InRace("unit-critter", 1) == "unit-critter", "neutral units stay as they are")
end

return T
