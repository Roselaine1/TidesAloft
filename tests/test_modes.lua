-- The two flight modes: Survivors (one hero against waves) and the tower defence.
local T = {}

local function heroes(ns)
  local list = {}
  for id in pairs(ns.SURV.HEROES) do list[#list + 1] = id end
  table.sort(list)
  return list
end

-- plays on its own: takes the first offer at each level-up, and the first boon and arena at camp
local function play(S, R, seconds)
  for _ = 1, math.floor(seconds * 20) do
    if R.pending and R.pending[1] then S.Choose(R, 1) end
    if R.phase == "camp" then
      if R.campBoon ~= R.round and S.CampBoon then S.CampBoon(R, 1) end
      S.CampLeave(R, 1)
    end
    S.Tick(R, 0.05)
    if R.over then break end
  end
end

function T.every_survivors_hero_plays_a_minute(ns)
  local S = ns.SURV
  local list = heroes(ns)
  assert(#list >= 2, "heroes are defined")
  for _, id in ipairs(list) do
    local R = S.NewRun(id, 7)
    local ok, err = pcall(play, S, R, 60)
    assert(ok, id .. " broke while playing: " .. tostring(err))
    assert(R.t >= 59 or R.over, id .. ": the run went on (" .. tostring(R.t) .. ")")
    assert(R.hero.hp <= R.hero.maxhp, id .. ": health within its maximum")
  end
end

function T.survivors_heroes_fight_back_on_their_own(ns)
  local S = ns.SURV
  local killers = 0
  for _, id in ipairs(heroes(ns)) do
    local R = S.NewRun(id, 3)
    play(S, R, 90)
    if R.kills > 0 then killers = killers + 1 end
  end
  assert(killers >= #heroes(ns) * 0.8, ("most heroes kill something standing still (%d of %d)"):format(killers, #heroes(ns)))
end

function T.a_survivors_run_is_the_same_from_the_same_seed(ns)
  local S = ns.SURV
  local id = heroes(ns)[1]
  local a = S.NewRun(id, 42); play(S, a, 45)
  local b = S.NewRun(id, 42); play(S, b, 45)
  assert(a.kills == b.kills and a.xp == b.xp and a.hero.hp == b.hero.hp,
    ("same seed, same run (kills %d/%d, xp %s/%s)"):format(a.kills, b.kills, tostring(a.xp), tostring(b.xp)))
end

local function tdTick(TD, R, seconds)
  for _ = 1, math.floor(seconds * 20) do TD.Tick(R, 0.05); if R.over then break end end
end

-- the first spot along the first road where a tower of this line fits
local function spotFor(TD, R, line)
  local P = TD.PLACE
  for y = P.top, P.bottom, 0.5 do
    for x = P.left, P.right, 0.5 do
      if TD.CanPlace(R, x, y, line) then return x, y end
    end
  end
end

function T.every_tower_defence_map_runs_a_wave(ns)
  local TD = ns.TD
  local n = 0
  for map in pairs(TD.MAPS) do
    n = n + 1
    local R = TD.NewRun(5, 1, map)
    TD.StartWave(R)
    local ok, err = pcall(tdTick, TD, R, 120)
    assert(ok, map .. " broke during a wave: " .. tostring(err))
    assert(R.wave == 1, map .. ": wave 1 ran")
  end
  assert(n > 0, "tower defence maps are defined")
end

function T.with_no_towers_foes_reach_the_hall(ns)
  local TD = ns.TD
  local R = TD.NewRun(5, 1)
  local lives = R.lives
  TD.StartWave(R)
  tdTick(TD, R, 180)
  assert(R.lives < lives or R.over == "defeat", "foes that nobody stops cost lives")
end

function T.towers_cost_gold_and_kill_foes(ns)
  local TD = ns.TD
  local lines = {}
  for line in pairs(TD.TOWERS) do lines[#lines + 1] = line end
  table.sort(lines)
  local R = TD.NewRun(5, 1)
  R.gold = 100000
  local built = 0
  for _, line in ipairs(lines) do
    local x, y = spotFor(TD, R, line)
    if x then
      local gold = R.gold
      local tw = TD.Build(R, x, y, line)
      if tw then built = built + 1; assert(R.gold < gold, line .. " cost gold") end
    end
  end
  assert(built >= 2, "towers were built (" .. built .. ")")
  local x, y = spotFor(TD, R, lines[1])
  assert(not x or select(2, TD.Build(R, -999, -999, lines[1])) == "Too close to the edge.", "off the map is refused")
  TD.StartWave(R)
  tdTick(TD, R, 180)
  assert(R.kills > 0, "the towers killed foes (" .. R.kills .. ")")
end

function T.selling_gives_back_part_of_the_cost(ns)
  local TD = ns.TD
  local R = TD.NewRun(5, 1)
  R.gold = 100000
  local line = next(TD.TOWERS)
  local x, y = spotFor(TD, R, line)
  local tw = assert(TD.Build(R, x, y, line))
  local back = TD.SellValue(R, tw)
  assert(back > 0 and back < tw.spent, "a sale returns part of what it cost")
  local gold = R.gold
  TD.Sell(R, tw)
  assert(R.gold == gold + back and #R.towers == 0, "sold: gold back, tower gone")
end

return T
