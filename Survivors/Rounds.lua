-- TidesAloft Survivors: rounds. Six of them: a horde, then a boss on a cleared field, then a camp.
local ADDON, ns = ...
local S = ns.SURV
local floor, min, max, random = math.floor, math.min, math.max, math.random

S.ROUNDS = 6
S.ROUND_HORDE = 150      -- seconds of horde a round (six of them: the old 15 minutes of waves)
S.ROUND_PACE = 150       -- each round moves the waves on this far (old 15-minute-run seconds)
S.ROUND_SPAWN = {1.3, 1.3, 1.3, 1.15, 1.15, 1.15}   -- by tier: the horde comes thicker than the old 15-minute run (a round is short)
S.ROUND_XP = 0.85         -- and each kill is worth a little less, so the hero keeps pace instead of running ahead
S.ROUND_HORDE_HP = 0.15   -- Veteran and up: each round past the first, the horde has +15% health
S.ROUND_HORDE_RATE = 0.08 -- and comes 8% faster

-- pace: how far along the old 15-minute run the waves are
function S.RoundPace(round, tRound) return (round - 1) * S.ROUND_PACE + (tRound or 0) * S.ROUND_PACE / S.ROUND_HORDE end

function S.RoundInit(R)
  R.round, R.tRound, R.phase, R.pace = 1, 0, "horde", 0
end

local function Event(name, R) if S.OnRoundEvent then S.OnRoundEvent(name, R) end end

S.SCATTER = 3          -- seconds the horde takes to clear off when the boss comes
S.BREATHER = 4         -- a hurt hero gets this long on an empty field first
S.BREATHER_HP = 0.3

local function SpawnTheBoss(R)
  R.breather = nil
  R.bossT = 0
  local e = S.SpawnRoundBoss and S.SpawnRoundBoss(R) or S.SpawnBoss(R, "mini")
  e.roundBoss = R.round
  R.boss = e
  Event("boss", R)
  return e
end

-- the horde ends: it scatters, and the boss lands (after a breather if the hero is hurt)
function S.StartBoss(R)
  R.phase, R.tRound = "boss", 0
  R.bossT, R.boss = 0, nil
  if S.EventStash then S.EventStash(R) end
  for _, e in ipairs(R.ents) do
    if not e.dead and not e.roundBoss then e.scatter = S.SCATTER end
  end
  R.dangers = {}
  local h = R.hero
  if h.hp > 0 and h.hp <= h.maxhp * S.BREATHER_HP then
    R.breather = S.BREATHER
    Event("breather", R)
    return nil
  end
  return SpawnTheBoss(R)
end

-- scattering foes run off the field and wait there (no kill, no drop); the next horde brings them back
S.BENCH_MAX = 160
local function Bench(R, e)
  local B = R.bench or {}
  R.bench = B
  if #B < S.BENCH_MAX and not e.bossAdd and not e.eventPiece and not e.boss then
    e.scatter, e.charge, e.act = nil, nil, nil
    B[#B + 1] = e
  end
end
local function Off(R, i)
  local e = R.ents[i]
  table.remove(R.ents, i)
  if e.ranged then R.nRanged = (R.nRanged or 1) - 1 end
  Bench(R, e)
end
local function Scatter(R, dt)
  local E = R.ents
  for i = #E, 1, -1 do
    local e = E[i]
    if e.scatter and not e.dead then
      e.scatter = e.scatter - dt
      if e.scatter <= 0 then Off(R, i) end
    end
  end
end
S.RoundBenchAll = function(R)
  local E = R.ents
  for i = #E, 1, -1 do if not E[i].dead and not E[i].roundBoss then Off(R, i) end end
end
-- the benched horde comes back in from the edges of the screen
local function Unbench(R)
  local B = R.bench
  if not B then return end
  local h = R.hero
  for _, e in ipairs(B) do
    local a = math.random() * 2 * math.pi
    e.x = math.max(0.5, math.min(S.ARENA - 0.5, h.x + math.cos(a) * S.RING))
    e.y = math.max(0.5, math.min(S.ARENA - 0.5, h.y + math.sin(a) * S.RING))
    e.ox, e.oy = e.x, e.y
    R.ents[#R.ents + 1] = e
    if e.ranged then R.nRanged = (R.nRanged or 0) + 1 end
  end
  R.bench = nil
end

-- the boss phase: the breather, the boss's moves, and what its death leads to
function S.BossPhaseTick(R, dt)
  Scatter(R, dt)
  if R.breather then
    R.breather = R.breather - dt
    if R.breather <= 1e-9 then SpawnTheBoss(R) end
    return
  end
  local e = R.boss
  if not e then return end
  R.bossT = (R.bossT or 0) + dt
  if S.BossTick then S.BossTick(R, e, dt) end
  if e.dead then
    R.boss, R.lava = nil, nil
    R.bossKills = (R.bossKills or 0) + 1
    if R.round >= S.ROUNDS then
      R.won = true
      Event("won", R)
    else
      R.phase = "camp"
      Event("camp", R)
      if S.CampOpen then S.CampOpen(R) end
    end
  end
end

-- leaving camp: the next round's horde
function S.RoundNext(R)
  R.round = R.round + 1
  R.phase, R.tRound = "horde", 0
  R.pace = S.RoundPace(R.round, 0)
  R.warlordRound, R.boss, R.breather, R.lava, R.camp = nil, nil, nil, nil, nil
  R.dangers, R.zones = {}, {}
  if S.EventUnstash then S.EventUnstash(R) end
  Unbench(R)
  Event("round", R)
end

-- a run resumed from a save: a boss that was out comes back fresh; a camp opens again
function S.RoundResume(R)
  if R.phase == "boss" then
    R.boss, R.breather, R.lava = nil, nil, nil
    SpawnTheBoss(R)
  elseif R.phase == "camp" and S.CampOpen then
    S.CampOpen(R)
  end
end

function S.RoundTick(R, dt)
  if not R.round then return end
  if R.phase == "horde" then
    R.tRound = R.tRound + dt
    R.pace = S.RoundPace(R.round, R.tRound)
    -- Warlord and up: one warlord joins each round's horde, halfway through
    if (R.tier or 1) >= 4 and not R.warlordRound and R.tRound >= S.ROUND_HORDE / 2 then
      R.warlordRound = true
      S.SpawnBoss(R, "mini")
    end
    if R.tRound >= S.ROUND_HORDE then S.StartBoss(R) end
  elseif R.phase == "boss" then
    R.tRound = R.tRound + dt
    S.BossPhaseTick(R, dt)
  end
end

---------------------------------------------------------------------------
-- camps: between rounds, time stands still. A shop, your found gear, one boon, the next field.
---------------------------------------------------------------------------
S.BOONS = {
  leech    = {name = "Bloodlust",          desc = "+150 Leech",             stats = {leech = 150}},
  haste    = {name = "Quickening",         desc = "+150 Haste",             stats = {haste = 150}},
  crit     = {name = "Eagle Eye",          desc = "+200 Critical Strike",   stats = {crit = 200}},
  mastery  = {name = "Veteran's Lore",     desc = "+150 Mastery",           stats = {mastery = 150}},
  vers     = {name = "Steady Hand",        desc = "+150 Versatility",       stats = {vers = 150}},
  health   = {name = "Fortitude",          desc = "+15% max health",        stats = {hpMul = 0.15}},
  proj     = {name = "Volley",             desc = "+1 projectile",          stats = {proj = 1}},
  reroll   = {name = "Second Thoughts",    desc = "+1 reroll"},
  banish   = {name = "Exorcism",           desc = "+1 banish"},
  evo      = {name = "Forged Anew",        desc = "Your evolution gains a rank (or +1 reroll)"},
}
S.BOON_ORDER = {"leech", "haste", "crit", "mastery", "vers", "health", "proj", "reroll", "banish", "evo"}
-- each arena: a name, its rule (desc, and the numbers below that make it so), a look (its ground,
-- from the UI's list, and a tint), and a key for the ground's pattern
--   speed: your move speed, foeSpeed: the horde's, cd: skill cooldowns, regen: health a second,
--   magnet: pickup range, gold: gold found, eliteGap: time between elites, barrage: catapult gaps
S.ARENAS = {
  fields     = {name = "Lordaeron Fields", desc = "Open ground. Nothing more.",                tint = {1, 1, 1},          key = 1e7},
  steppes    = {name = "Burning Steppes",  desc = "Cursed pools burn the ground.",             tint = {1, 0.86, 0.78},    key = 2e7, ground = "wasteland"},
  algaz      = {name = "Dun Algaz",        desc = "Catapult nests: barrages twice as often.",  tint = {0.78, 0.76, 0.8},  key = 3e7, barrage = 0.5},
  spire      = {name = "Blackrock Spire",  desc = "Foes move 20% faster.",                     tint = {0.62, 0.52, 0.52}, key = 4e7, ground = "wasteland", foeSpeed = 1.2},
  tirisfal   = {name = "Tirisfal Glades",  desc = "Fog: pickup range -30%.",                   tint = {0.8, 0.84, 0.92},  key = 5e7, ground = "swamp", magnet = 0.7},
  zuldare    = {name = "Zul'Dare",         desc = "More foes that fight from range.",          tint = {0.82, 1, 0.78},    key = 6e7},
  alterac    = {name = "Alterac Mountains", desc = "Deep snow: you and the horde move 10% slower.", tint = {1, 1, 1},     key = 7e7, ground = "winter", speed = 0.9, foeSpeed = 0.9},
  eversong   = {name = "Eversong Woods",   desc = "Ley lines: skills recharge 10% faster.",    tint = {1, 0.82, 0.5},     key = 8e7, ground = "snow", cd = 0.9},
  darkportal = {name = "The Dark Portal",  desc = "Elites come twice as often.",               tint = {0.78, 0.5, 0.75},  key = 9e7, ground = "wasteland", eliteGap = 0.5},
  ashenvale  = {name = "Ashenvale",        desc = "Old groves: +1 health a second.",            tint = {0.42, 0.55, 1},    key = 10e7, regen = 1},
  mulgore    = {name = "Mulgore",          desc = "Open plains: pickup range +50%.",           tint = {1, 0.92, 0.7},     key = 11e7, ground = "dirt", magnet = 1.5},
  stormwind  = {name = "Stormwind",        desc = "The king's coffers: +50% gold.",            tint = {0.66, 0.66, 0.7},  key = 12e7, ground = "snow", gold = 1.5},
}
S.ARENA_ORDER = {"fields", "steppes", "algaz", "spire", "tirisfal", "zuldare",
                 "alterac", "eversong", "darkportal", "ashenvale", "mulgore", "stormwind"}
function S.Arena(R) return S.ARENAS[R and R.arena or "fields"] or S.ARENAS.fields end
function S.EliteGap(R) return S.ELITE.gap * (S.Arena(R).eliteGap or 1) end
function S.FoeSpeedArena(R) return S.Arena(R).foeSpeed or 1 end
S.CAMP_SHOP = 3
S.CAMP_REROLL = 25       -- gold for a new shop, +25 each time in one camp

local function Pick(list, n, avoid)
  local pool = {}
  for _, k in ipairs(list) do if not (avoid and avoid[k]) then pool[#pool + 1] = k end end
  local out = {}
  for _ = 1, n do
    if #pool == 0 then break end
    out[#out + 1] = table.remove(pool, random(#pool))
  end
  return out
end

-- run gold is scarcer than home gold: camp prices are a share of the town's
function S.CampPrice(it) return max(10, floor(S.ITEMS.Price(it) * 0.35)) end

local function Stock(R)
  local I = S.ITEMS
  local shop = {}
  for i = 1, S.CAMP_SHOP do
    local r = I.ChestRarity and I.ChestRarity((R.pace or 0) / 60, random, R.tier) or 2
    if i == S.CAMP_SHOP then r = max(r, 3) end   -- one good piece every time
    shop[i] = I.Roll(nil, r, random, R.profile, I.ItemLevel(R.tier, r, R.round))
  end
  return shop
end

function S.CampOpen(R)
  -- the field is cleared: nothing walks in camp (the horde waits off the field)
  S.RoundBenchAll(R)
  for _, e in ipairs(R.ents) do
    if not e.dead then e.dead, e.fled, e.deathT, e.animT = true, true, 0, 0 end
  end
  R.nRanged, R.dangers, R.shots = 0, {}, {}
  local avoid = {[R.arena or "fields"] = true}
  -- a secret waiting on its own arena: the camp always offers that one, marked
  local home = S.EventWaiting and S.EventWaiting(R)
  if home then avoid[home] = true end
  local arenas = Pick(S.ARENA_ORDER, home and 1 or 2, avoid)
  local secret
  if home then
    secret = random(2)
    table.insert(arenas, secret, home)
  end
  R.camp = {shop = Stock(R), rerollCost = S.CAMP_REROLL, boons = Pick(S.BOON_ORDER, 3), arenas = arenas, secret = secret}
  if R.campBoon ~= R.round then R.campBoon = nil end
  if S.OnCamp then S.OnCamp(R) end
  return R.camp
end

local function Spend(R, n)
  if (R.gold or 0) < n then return false end
  R.gold = R.gold - n
  R.goldFound = max(0, (R.goldFound or 0) - n)
  return true
end

function S.CampBuy(R, i)
  local C = R.camp
  local it = C and C.shop[i]
  if not it or not Spend(R, S.CampPrice(it)) then return false end
  table.remove(C.shop, i)
  R.found[#R.found + 1] = it
  if S.Sfx then S.Sfx("statsthump") end
  return true
end

function S.CampReroll(R)
  local C = R.camp
  if not C or not Spend(R, C.rerollCost) then return false end
  C.rerollCost = C.rerollCost + S.CAMP_REROLL
  C.shop = Stock(R)
  return true
end

-- the gear the run wears: the profile's, with found pieces swapped in (the profile's own list is not touched)
function S.RebuildGear(R)
  local I = S.ITEMS
  R.gear = I.Stats(R.gearItems, S.MainOf(R.H))
  R.uniq = {}
  for _, it in ipairs(R.gearItems or {}) do if it.u then R.uniq[it.u] = true end end
  if R.uniq.alleria then R.gear.proj = (R.gear.proj or 0) + 1 end
  R.pw = S.PowersFrom and S.PowersFrom(R.gearItems) or {}
  if R.tal and R.tal.barrage >= 3 then R.gear.proj = (R.gear.proj or 0) + 1 end
  S.Recalc(R)
end

function S.CampEquip(R, foundIndex)
  local I = S.ITEMS
  local it = R.found[foundIndex]
  if not R.camp or not it or not I.BASES[it.k] then return false end
  local slot = I.BASES[it.k].slot
  local list = {}
  for _, g in ipairs(R.gearItems or {}) do
    if g ~= it and not (I.BASES[g.k] and I.BASES[g.k].slot == slot) then list[#list + 1] = g end
  end
  list[#list + 1] = it
  R.gearItems = list
  S.RebuildGear(R)
  return true
end

-- is this found piece being worn?
function S.CampWorn(R, it)
  for _, g in ipairs(R.gearItems or {}) do if g == it then return true end end
  return false
end

function S.CampBoon(R, i)
  local C = R.camp
  local id = C and C.boons[i]
  local B = id and S.BOONS[id]
  if not B or R.campBoon == R.round then return false end
  R.campBoon = R.round
  R.boons = R.boons or {}
  R.boons[#R.boons + 1] = id
  if B.stats then
    R.boonGear = R.boonGear or {}
    for k, v in pairs(B.stats) do R.boonGear[k] = (R.boonGear[k] or 0) + v end
  elseif id == "reroll" then R.rerolls = (R.rerolls or 0) + 1
  elseif id == "banish" then R.banishes = (R.banishes or 0) + 1
  elseif id == "evo" then
    local best
    for sk, lv in pairs(R.skills) do
      local d = S.SKILLS[sk]
      if d and d.evolved and lv < d.max then best = sk end
    end
    if best then R.skills[best] = R.skills[best] + 1 else R.rerolls = (R.rerolls or 0) + 1 end
  end
  S.Recalc(R)
  if S.Sfx then S.Sfx("holy vision") end
  return true
end

function S.CampLeave(R, arenaIndex)
  local C = R.camp
  if not C or R.campBoon ~= R.round then return false end
  R.arena = C.arenas[arenaIndex] or C.arenas[1] or "fields"
  S.RoundNext(R)
  S.Recalc(R)
  return true
end
