---------------------------------------------------------------------------
-- Hold the Line: the simulation. Fixed 0.05 s steps. Ground foes are a
-- distance along one of the map's roads; flyers a distance along a straight
-- line to the hall. Towers fold their upgrade tiers and the auras around them
-- into stats. Pure Lua, no WoW API.
---------------------------------------------------------------------------
local _, ns = ...
local TD = ns.TD
local floor, min, max, sqrt, abs, atan2 = math.floor, math.min, math.max, math.sqrt, math.abs, math.atan2

---------------------------------------------------------------------------
-- roads
---------------------------------------------------------------------------
local function BuildRoad(pts)
  local segs, len = {}, 0
  for i = 1, #pts - 1 do
    local a, b = pts[i], pts[i + 1]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l = sqrt(dx * dx + dy * dy)
    segs[i] = {a[1], a[2], dx / l, dy / l, l, len}
    len = len + l
  end
  return {segs = segs, len = len}
end
-- WC2 facing: 0 north, 2 east, 4 south, 6 west
local function Dir(dx, dy) return floor(atan2(dx, -dy) / (math.pi / 4) + 0.5) % 8 end
TD.Dir = Dir

local function RoadPos(road, d)
  d = max(0, min(road.len, d))
  local segs = road.segs
  for i = 1, #segs do
    local s = segs[i]
    if d <= s[6] + s[5] or i == #segs then
      local k = d - s[6]
      return s[1] + s[3] * k, s[2] + s[4] * k, Dir(s[3], s[4])
    end
  end
end
function TD.PathPos(R, road, d) return RoadPos(R.roads[road], d) end

-- the nearest road spot to (x, y): road index, distance along it, how far away
function TD.NearestRoad(R, x, y)
  local bestR, bestD, bestDist = 1, 0, 1e9
  for ri, road in ipairs(R.roads) do
    for _, s in ipairs(road.segs) do
      local k = max(0, min(s[5], (x - s[1]) * s[3] + (y - s[2]) * s[4]))
      local px, py = s[1] + s[3] * k, s[2] + s[4] * k
      local dist = sqrt((x - px) ^ 2 + (y - py) ^ 2)
      if dist < bestDist then bestR, bestD, bestDist = ri, s[6] + k, dist end
    end
  end
  return bestR, bestD, bestDist
end

-- road spots within r of (x, y), every half tile: {road, d, x, y}
local function RoadSpots(R, x, y, r)
  local out = {}
  for ri, road in ipairs(R.roads) do
    for d = 0, road.len, 0.5 do
      local px, py = RoadPos(road, d)
      if (px - x) ^ 2 + (py - y) ^ 2 <= r * r and px > 0 and py > 0 and px < TD.FIELD_W and py < TD.FIELD_H then
        out[#out + 1] = {road = ri, d = d, x = px, y = py}
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- a run
---------------------------------------------------------------------------
local function Rand(R, a, b)
  R.seed = (R.seed * 1103515245 + 12345) % 2147483648
  local f = R.seed / 2147483648
  if a then return a + floor(f * (b - a + 1)) end
  return f
end
TD.Rand = Rand

function TD.NewRun(seed, diff, map)
  map = TD.MAPS[map or "long"] and (map or "long") or "long"
  local M = TD.MAPS[map]
  local R = {seed = (seed or 1) % 2147483647 + 1, diff = diff or 1, map = map, M = M, t = 0, acc = 0, speed = 1,
    gold = TD.START_GOLD, lives = TD.LIVES, wave = 0, roads = {}, hall = M.hall,
    foes = {}, corpses = {}, towers = {}, allies = {}, shots = {}, objs = {}, pools = {}, fx = {},
    queue = {}, alive = {}, kills = 0, earned = 0, cleared = 0, nextId = 0, laneTurn = 0, revealT = 0, G = {}}
  for i, pts in ipairs(M.roads) do R.roads[i] = BuildRoad(pts) end
  for _ = 1, 3 do Rand(R) end
  R.foeRace = Rand(R) < 0.5 and "orc" or "human"
  return R
end

local function Earn(R, g)
  g = floor(g + 0.5)
  R.gold = R.gold + g
  R.earned = R.earned + g
end
TD.Earn = Earn

local function Dist2(ax, ay, bx, by) return (ax - bx) ^ 2 + (ay - by) ^ 2 end

---------------------------------------------------------------------------
-- foes
---------------------------------------------------------------------------
function TD.PlaceFoe(R, e)
  if e.fixed then return end
  local x, y, dir
  if e.fly then
    local f = e.fly
    local k = min(e.d, f.len)
    x, y, dir = f.x + f.dx * k, f.y + f.dy * k, f.dir
  else
    x, y, dir = RoadPos(R.roads[e.road], e.d)
  end
  e.ox, e.oy = e.x or x, e.y or y
  e.x, e.y, e.dir = x, y, dir
end

local function NewFoe(R, g, waveN, road, d)
  local f = g.boss or TD.FOES[g.kind]
  R.nextId = R.nextId + 1
  local tr = g.traits or {}
  local e = {id = R.nextId, kind = g.kind, boss = g.boss and true or nil, name = g.boss and g.boss.name,
    unit = g.boss and g.boss.unit or f[R.foeRace], size = g.boss and (g.boss.size or 1.35) or nil,
    hp = g.hp, maxhp = g.hp, speed = g.speed, armor = g.armor or 0, flying = g.flying, wave = waveN, d = d or 0,
    animT = 0, dps = g.dps or 4, undead = g.undead, living = g.living, splits = g.splits,
    healer = tr.healer, splitter = tr.splitter, invisible = tr.invisible and R.nextId % 2 == 0 or nil, shielded = tr.shielded, regen = tr.regen,
    armored = tr.armored or (g.armor or 0) >= 4, shred = 0, dots = {}}
  if g.flying then
    local src = R.M.flyFrom[Rand(R, 1, #R.M.flyFrom)]
    local dx, dy = R.hall.x - src[1], R.hall.y - src[2]
    local len = sqrt(dx * dx + dy * dy)
    e.fly = {x = src[1], y = src[2], dx = dx / len, dy = dy / len, len = len - 0.4, dir = Dir(dx, dy)}
  else
    if road then e.road = road
    elseif g.boss then
      local best, bl = 1, 0
      for i, r in ipairs(R.roads) do if r.len > bl then best, bl = i, r.len end end
      e.road = best
    else
      R.laneTurn = R.laneTurn % #R.roads + 1
      e.road = R.laneTurn
    end
  end
  TD.PlaceFoe(R, e)
  R.foes[#R.foes + 1] = e
  return e
end
TD.AddFoe = NewFoe

local function RoadEnd(R, e) return e.fly and e.fly.len or R.roads[e.road].len end

function TD.FoeSpeed(e)
  if (e.stunT or 0) > 0 or e.heldBy or (e.freezeT or 0) > 0 then return 0 end
  local s = e.speed
  if e.poly then s = s * 0.5 end
  if (e.slowT or 0) > 0 then s = s * (1 - (e.slow or 0)) end
  if e.stakeSlow then s = s * (1 - e.stakeSlow) end
  return s
end

local function WaveDone(R, n)
  if not R.alive[n] then return end
  R.alive[n] = R.alive[n] - 1
  if R.alive[n] > 0 then return end
  R.alive[n] = nil
  local g = TD.ClearGold(min(n, TD.LAST_WAVE))
  -- the towers' economy: gold each wave and interest on what you hold
  local G = R.G
  g = g + (G.goldWave or 0)
  if G.interest then g = g + min(G.interest.cap, R.gold * G.interest.pct) end
  Earn(R, g)
  if G.lifeEvery and n % G.lifeEvery == 0 then R.lives = R.lives + (G.lifeAmount or 1) end
  R.cleared = max(R.cleared, n)
  R.avengerUsed = nil
  if TD.OnWaveClear then TD.OnWaveClear(R, n, g) end
  if n == TD.LAST_WAVE and not R.endless then R.over = "victory" end
end

local function Release(e)
  local a = e.heldBy
  if a then a.engaged = nil; e.heldBy = nil end
end

---------------------------------------------------------------------------
-- hurting foes
---------------------------------------------------------------------------
local function Kill(R, e, src)
  e.dead = true
  Release(e)
  R.kills = R.kills + 1
  local G = R.G
  local b = TD.Bounty(min(e.wave or R.wave, TD.LAST_WAVE)) * (1 + (G.bountyMul or 0)) + (G.bountyAll or 0)
  if R.rushT and R.rushT > 0 then b = b * 2 end
  if e.poly then b = b * (e.polyBounty or 1) end
  local st = src and src.st
  if st then
    b = b + (st.bountyKill or 0)
    src.kills = (src.kills or 0) + 1
    if st.avenger and not R.avengerUsed then R.avengerUsed = true; R.lives = R.lives + 1 end
    if st.rage then src.rageStacks = min(st.rage.max, (src.rageStacks or 0) + 1); src.rageT = st.rage.t end
  end
  -- towers that pay for kills near them
  for _, tw in ipairs(R.towers) do
    local s = tw.st
    if s and (s.bountyRange or s.lifeKills) and Dist2(tw.x, tw.y, e.x, e.y) <= s.range * s.range then
      b = b + (s.bountyRange or 0)
      if s.lifeKills then
        tw.lifeCount = (tw.lifeCount or 0) + 1
        if tw.lifeCount >= s.lifeKills then tw.lifeCount = 0; R.lives = R.lives + 1 end
      end
    end
  end
  Earn(R, b)
  if TD.OnKill then TD.OnKill(R, e, src) end
  -- splitters fall apart into skeletons
  if e.splitter and not e.poly then
    local n = e.splits or 2
    local sk = TD.FOES.skeleton
    local wg = {kind = "skeleton", hp = max(1, floor(e.maxhp * (e.boss and 0.08 or 0.2))), speed = sk.speed, armor = 0, undead = true,
      flying = e.flying, traits = {}, dps = e.dps * 0.3}
    for k = 1, n do
      local c = NewFoe(R, wg, e.wave, e.road, max(0, e.d - k * 0.25))
      if e.fly then c.fly, c.flying, c.road = e.fly, true, nil; c.d = max(0, e.d - k * 0.25); TD.PlaceFoe(R, c) end
      if R.alive[e.wave] then R.alive[e.wave] = R.alive[e.wave] + 1 end
    end
  end
  WaveDone(R, e.wave)
end

-- one hit: o = {armorPierce, ignoreArmor, ignoreShield, vs, dot}; true if it killed
function TD.Damage(R, e, dmg, src, o)
  if e.dead or R.over == "defeat" then return false end
  o = o or {}
  local vs = o.vs
  if vs then
    if vs.armored and e.armored then dmg = dmg * (1 + vs.armored) end
    if vs.flying and e.flying then dmg = dmg * (1 + vs.flying) end
    if vs.boss and e.boss then dmg = dmg * (1 + vs.boss) end
    if vs.undead and e.undead then dmg = dmg * (1 + vs.undead) end
    if vs.living and e.living then dmg = dmg * (1 + vs.living) end
  end
  local taken = 1 + ((e.markT or 0) > 0 and e.mark or 0) + (e.curse or 0) + (e.poly and 0.5 or 0)
  dmg = dmg * taken
  if e.shielded and (e.shieldT or 0) > 0 and not o.ignoreShield then dmg = dmg * 0.5 end
  if not o.dot then
    local armor = (o.ignoreArmor or e.armorGone) and 0 or max(0, e.armor - e.shred - (o.armorPierce or 0))
    dmg = max(1, dmg - armor)
    if e.shielded then e.shieldT = 3 end
  end
  local had = e.hp
  e.hp = e.hp - dmg
  e.flash = 0.1
  -- only the health it took counts (an execute or overkill doesn't pad the tally)
  if src then src.dealt = (src.dealt or 0) + min(dmg, max(0, had)) end
  if e.hp > 0 then return false end
  Kill(R, e, src)
  return true
end

local function Leak(R, e)
  e.dead, e.leaked = true, true
  Release(e)
  R.lives = max(0, R.lives - (e.boss and 5 or 1))
  if TD.OnLeak then TD.OnLeak(R, e) end
  WaveDone(R, e.wave)
end

---------------------------------------------------------------------------
-- waves
---------------------------------------------------------------------------
function TD.StartWave(R)
  if R.over or (R.wave >= TD.LAST_WAVE and not R.endless) then return false end
  R.checkpoint = TD.Checkpoint(R)   -- what a reload mid-wave goes back to
  local n = R.wave + 1
  R.wave = n
  local total = 0
  local at = R.t
  local groups, traits = TD.Wave(n, R.diff, R.map)
  for _, g in ipairs(groups) do
    R.queue[#R.queue + 1] = {g = g, left = g.count, next = at, wave = n}
    at = at + g.count * g.gap * 0.5
    total = total + g.count
    if g.boss and TD.OnBoss then TD.OnBoss(R, g.boss) end
  end
  R.alive[n] = total
  if TD.OnWave then TD.OnWave(R, n, traits) end
  return true
end

function TD.Continue(R)   -- play on past wave 60
  if R.over == "victory" then R.over, R.endless = nil, true end
end

---------------------------------------------------------------------------
-- towers: the crosspath rule, folding tiers and auras into stats
---------------------------------------------------------------------------
local TIER_MUL = {0.5, 0.9, 1.8, 4, 10}
function TD.TierCost(def, p, k)
  local t = def.paths[p].tiers[k]
  return t.cost or floor(def.cost * TIER_MUL[k] * (def.paths[p].costMul or 1) / 5 + 0.5) * 5
end

-- how each effect field combines along a path ("set" unless listed)
local MODE = {
  dmg = "add", dmgMul = "add", rate = "add", range = "add", splash = "add", pierce = "add", shots = "add", bounce = "add",
  chain = "add", armorPierce = "add", shred = "add", knock = "add", mark = "max", goldWave = "add", bountyKill = "add",
  bountyRange = "add", bountyAll = "add", bountyMul = "add", men = "add", manHp = "add", manDmg = "add", manArmor = "add",
  respawn = "add", drones = "add", droneDmg = "add", cone = "add", frag = "add", heads = "add", marks = "add",
  damageAll = "add", pools = "add", boltLen = "add", poolT = "add", lowLives = "add",
  trapMul = "add", trapSplash = "add", trapMax = "add", trapN = "add", trapEvery = "add", trapRearm = "add", trapBossPct = "add",
  trapSlow = "add", trapBurn = "add", trapStun = "add",
  skelHp = "add", skelDmg = "add", skelN = "add", skelEvery = "add", skelExplode = "add", skelStun = "add",
  vs = "merge", periodic = "keyed", aura = "keyed", drone = "merge",
}
local function Apply(s, fx)
  for k, v in pairs(fx) do
    local m = MODE[k]
    if m == "add" then s[k] = (s[k] or 0) + v
    elseif m == "max" then s[k] = max(s[k] or 0, v)
    elseif m == "merge" then
      local t = {}
      for a, b in pairs(s[k] or {}) do t[a] = b end
      for a, b in pairs(v) do
        if k == "vs" and type(t[a]) == "number" then t[a] = t[a] + b else t[a] = b end
      end
      s[k] = t
    elseif m == "keyed" then
      local t = {}
      for a, b in pairs(s[k] or {}) do t[a] = b end
      for _, e in ipairs(v) do t[e.id or e.kind] = e end
      s[k] = t
    else s[k] = v end
  end
end
TD.ApplyFx = Apply

-- a tower's own stats: base plus every tier it has (recomputed when it's upgraded)
local function OwnStats(tw)
  local def = TD.TOWERS[tw.line]
  local s = {}
  for k, v in pairs(def.base) do s[k] = v end
  for p = 1, 4 do
    for k = 1, tw.tiers[p] do Apply(s, def.paths[p].tiers[k].fx or {}) end
  end
  s.range = s.range or 0
  s.unit = def.unit
  for p = 1, 4 do
    local look = def.paths[p].look
    if look and tw.tiers[p] >= look.tier then s.unit = look.unit end
  end
  tw.own = s
end
TD.OwnStats = OwnStats

-- the auras on a spot: for each kind, the strongest that reaches it (the same kind doesn't stack)
local function AurasAt(R, x, y, except)
  local got = {}
  for _, o in ipairs(R.towers) do
    if o ~= except and o.own.aura then
      for kind, a in pairs(o.own.aura) do
        local v = a.value
        if (o.burstT or 0) > 0 and o.burst and o.burst.kind == kind then v = v + o.burst.value end
        local r = a.range or o.own.range
        if Dist2(o.x, o.y, x, y) <= r * r and (not got[kind] or v > got[kind]) then got[kind] = v end
      end
    end
  end
  return got
end
TD.AurasAt = AurasAt

-- stats for this tick: own stats plus what the auras around it give
local function Fold(R, tw)
  local s = tw.st or {}
  for k in pairs(s) do s[k] = nil end
  for k, v in pairs(tw.own) do s[k] = v end
  local a = AurasAt(R, tw.x, tw.y, tw)
  tw.got = a
  if a.speed then s.rate = (s.rate or 0) + a.speed end
  if a.damage then s.dmgMul = (s.dmgMul or 0) + a.damage end
  if a.range then s.range = s.range + a.range end
  if a.armorPierce then s.armorPierce = (s.armorPierce or 0) + a.armorPierce end
  if a.allArmor then s.ignoreArmor = true end
  if a.detect then s.detect = true end
  if a.air and s.kind ~= "none" and not s.air then s.air = true end
  if a.splash and s.splash then s.splash = s.splash * (1 + a.splash) end
  if a.splashStun and s.splash then s.splashStun = a.splashStun end
  if a.shield then s.ignoreShield = true end
  if a.manArmor then s.manArmor = (s.manArmor or 0) + a.manArmor end
  if a.manHeal then s.manHeal = max(s.manHeal or 0, a.manHeal) end
  if a.manImmune then s.manImmune = true end
  if (tw.frenzyT or 0) > 0 then s.rate = (s.rate or 0) + tw.frenzy end
  if (tw.rageStacks or 0) > 0 and s.rage then s.dmgMul = (s.dmgMul or 0) + tw.rageStacks * s.rage.per end
  if s.lowLives and R.lives <= TD.LIVES / 2 then s.rate = (s.rate or 0) + s.lowLives end
  s.realRate = (s.baseRate or 1) * (1 + (s.rate or 0))
  s.realDmg = ((s.baseDmg or 0) + (s.dmg or 0)) * (1 + (s.dmgMul or 0))
  if R.G.damageAll then s.realDmg = s.realDmg * (1 + R.G.damageAll) end
  if (tw.boostT or 0) > 0 and tw.boost then s.realDmg = s.realDmg * (1 + tw.boost) end
  tw.st = s
  return s
end
TD.Stats = Fold

-- a tower's stats as they'd be with one more tier on path p (for the upgrade preview); changes nothing
function TD.PreviewStats(R, tw, p)
  local t = {tw.tiers[1], tw.tiers[2], tw.tiers[3], tw.tiers[4]}
  if t[p] >= 5 then return Fold(R, {line = tw.line, tiers = t, x = tw.x, y = tw.y, own = tw.own}) end
  t[p] = t[p] + 1
  local copy = {line = tw.line, tiers = t, x = tw.x, y = tw.y}
  OwnStats(copy)
  return Fold(R, copy)
end

-- the gold the next wave pays when it's cleared: the wave's prize, the towers' gold, interest on what you hold
function TD.WaveReward(R, n)
  n = n or (R.wave + 1)
  local G = R.G or {}
  local g = TD.ClearGold(min(n, TD.LAST_WAVE)) + (G.goldWave or 0)
  if G.interest then g = g + min(G.interest.cap, R.gold * G.interest.pct) end
  return floor(g + 0.5)
end

-- one path may reach tier 5 and one other tier 2; the rest lock
function TD.CanUpgrade(tw, p)
  local t = tw.tiers
  local nxt = t[p] + 1
  if nxt > 5 then return false, "Fully upgraded" end
  local others, deep = 0, false
  for q = 1, 4 do
    if q ~= p and t[q] > 0 then
      others = others + 1
      if t[q] > 2 then deep = true end
    end
  end
  if t[p] == 0 and others >= 2 then return false, "Locked: two other paths chosen" end
  if nxt > 2 and deep then return false, "Locked at tier 2: another path is past it" end
  return true
end

function TD.UpgradeCost(R, tw, p)
  local def = TD.TOWERS[tw.line]
  local k = tw.tiers[p] + 1
  if k > 5 then return nil end
  local a = AurasAt(R, tw.x, tw.y, tw)
  return floor(TD.TierCost(def, p, k) * (1 - min(0.6, (a.discount or 0) + (R.G.discountAll or 0))) + 0.5)
end
function TD.BuildCost(R, line, x, y)
  local def = TD.TOWERS[line]
  local a = x and AurasAt(R, x, y) or {}
  return floor(def.cost * (1 - min(0.5, a.buildDiscount or 0)) + 0.5)
end
function TD.SellValue(R, tw) return floor(tw.spent * max(TD.SELL, R.G.sellRate or 0)) end

---------------------------------------------------------------------------
-- placing, upgrading, selling
---------------------------------------------------------------------------
local function Live(R, tw) for i = 1, #R.towers do if R.towers[i] == tw then return i end end end

function TD.TowerAt(R, x, y)
  local best, bd = nil, 0.8 * 0.8
  for _, tw in ipairs(R.towers) do
    local dd = Dist2(tw.x, tw.y, x, y)
    if dd <= bd then best, bd = tw, dd end
  end
  return best
end

-- scenery: patches of trees (or rocks, on the wasteland) in the ground away from the roads and the
-- portal. Nothing is built on them. Cells keyed j * 20 + i (tile i, j); worked out once per map.
TD.SCENERY_KIND = {summer = "tree", winter = "tree", swamp = "tree", wasteland = "rock"}
function TD.Scenery(map)
  local M = TD.MAPS[map]
  if not M then return {} end
  if M._scenery then return M._scenery end
  local Rr = {roads = {}}
  for i, pts in ipairs(M.roads) do Rr.roads[i] = BuildRoad(pts) end
  local ok = {}
  for j = 0, 11 do
    for i = 0, 19 do
      local cx, cy = i + 0.5, j + 0.5
      local _, _, d = TD.NearestRoad(Rr, cx, cy)
      if d >= 2.0 and Dist2(cx, cy, M.hall.x, M.hall.y) >= 3.2 ^ 2 then ok[j * 20 + i] = true end
    end
  end
  local seed = 0
  for c in map:gmatch(".") do seed = (seed * 31 + c:byte()) % 9973 end
  local cells = {}
  -- 2x2 clumps (some 3x2) seeded by a fixed hash, so a map always looks the same
  for j = 0, 10 do
    for i = 0, 18 do
      local h = (i * 92821 + j * 68917 + seed * 131) % 1009
      if h % 3 == 0 and ok[j * 20 + i] and ok[j * 20 + i + 1] and ok[(j + 1) * 20 + i] and ok[(j + 1) * 20 + i + 1] then
        for dj = 0, 1 do for di = 0, 1 do cells[(j + dj) * 20 + i + di] = true end end
        if h % 3 == 0 and i < 18 and ok[j * 20 + i + 2] and ok[(j + 1) * 20 + i + 2] then
          cells[j * 20 + i + 2], cells[(j + 1) * 20 + i + 2] = true, true
        end
      end
    end
  end
  M._scenery = cells
  return cells
end
-- is a tower at (x, y) standing on scenery (its footprint is about a tile)?
function TD.OnScenery(map, x, y)
  local S = TD.Scenery(map)
  for j = floor(y - 0.45), floor(y + 0.45) do
    for i = floor(x - 0.45), floor(x + 0.45) do
      if S[j * 20 + i] then return true end
    end
  end
  return false
end

function TD.CanPlace(R, x, y, line)
  local P = TD.PLACE
  if x < P.left or x > P.right or y < P.top or y > P.bottom then return false, "Too close to the edge." end
  if TD.OnScenery(R.map, x, y) then return false, (TD.SCENERY_KIND[R.M.tiles] == "rock" and "Rocks" or "Trees") .. " in the way." end
  local _, _, road = TD.NearestRoad(R, x, y)
  if road < P.road then return false, "Not on the road." end
  if Dist2(x, y, R.hall.x, R.hall.y) < P.hall ^ 2 then return false, "Too close to the portal." end
  for _, tw in ipairs(R.towers) do
    if Dist2(tw.x, tw.y, x, y) < P.apart ^ 2 then return false, "Too close to another tower." end
  end
  local def = line and TD.TOWERS[line]
  if def and def.nearRoad and road > def.nearRoad then return false, def.name .. " must be near the road." end
  return true
end

-- footmen (and their kin) stand on the road nearest their barracks
local function Muster(R, tw)
  for i = #R.allies, 1, -1 do
    local a = R.allies[i]
    if a.tower == tw and a.post then
      if a.engaged then Release(a.engaged) end
      table.remove(R.allies, i)
    end
  end
  local s = tw.own
  if not s.men or s.men <= 0 then return end
  local road, d = TD.NearestRoad(R, tw.x, tw.y)
  for i = 1, s.men do
    local ad = d + (i - (s.men + 1) / 2) * 0.55
    local x, y, dir = RoadPos(R.roads[road], ad)
    R.allies[#R.allies + 1] = {tower = tw, post = true, road = road, d = ad, x = x, y = y, dir = (dir + 4) % 8,
      hp = s.manHp, maxhp = s.manHp, cd = 0, unit = s.manUnit or "unit-footman", animT = 0}
  end
end

function TD.Build(R, x, y, line)
  if R.over then return nil, "over" end
  local def = TD.TOWERS[line]
  if not def then return nil, "No such tower." end
  local ok, why = TD.CanPlace(R, x, y, line)
  if not ok then return nil, why end
  local cost = TD.BuildCost(R, line, x, y)
  if R.gold < cost then return nil, "Not enough gold." end
  R.gold = R.gold - cost
  local tw = {line = line, tiers = {0, 0, 0, 0}, spent = cost, cd = 0, target = "first", hits = 0, x = x, y = y, dir = 4, pt = {}, kills = 0}
  OwnStats(tw)
  R.towers[#R.towers + 1] = tw
  Muster(R, tw)
  Fold(R, tw)
  return tw
end

function TD.Upgrade(R, tw, p)
  if R.over or not tw or not Live(R, tw) then return nil, "no tower" end
  local ok, why = TD.CanUpgrade(tw, p)
  if not ok then return nil, why end
  local cost = TD.UpgradeCost(R, tw, p)
  if R.gold < cost then return nil, "Not enough gold." end
  local fx = TD.TOWERS[tw.line].paths[p].tiers[tw.tiers[p] + 1].fx or {}
  if fx.lifeCost and R.lives <= fx.lifeCost then return nil, "Not enough lives." end
  R.gold = R.gold - cost
  if fx.lifeCost then R.lives = R.lives - fx.lifeCost end
  tw.spent = tw.spent + cost
  tw.tiers[p] = tw.tiers[p] + 1
  OwnStats(tw)
  Muster(R, tw)
  Fold(R, tw)
  return true
end

-- a save of a run, as it stands between waves: plain data for the saved variables.
-- Mid-wave, the save taken as the wave started is used, so a reload resumes at the start of that wave.
local SAVE_SCALARS = {"seed", "diff", "map", "t", "gold", "lives", "wave", "kills", "earned", "cleared", "nextId", "laneTurn",
                      "endless", "auto", "foeRace"}
function TD.Checkpoint(R)
  local s = {v = 1, towers = {}}
  for _, k in ipairs(SAVE_SCALARS) do s[k] = R[k] end
  for _, tw in ipairs(R.towers) do
    s.towers[#s.towers + 1] = {line = tw.line, x = tw.x, y = tw.y, tiers = {tw.tiers[1], tw.tiers[2], tw.tiers[3], tw.tiers[4]},
                               spent = tw.spent, target = tw.target, kills = tw.kills, hits = tw.hits, dealt = tw.dealt}
  end
  return s
end
-- is a wave on the field (or still to come in)?
function TD.WaveRunning(R)
  if not R or R.wave == 0 then return false end
  if #R.queue > 0 then return true end
  for _, n in pairs(R.alive) do if n > 0 then return true end end
  return false
end
-- what to keep when the game is put away: the run as it stands if no wave is running, else the wave's start
function TD.SaveState(R)
  if not R or R.over then return nil end
  if TD.WaveRunning(R) then return R.checkpoint end
  return TD.Checkpoint(R)
end
function TD.Restore(s)
  if type(s) ~= "table" or s.v ~= 1 or not TD.MAPS[s.map] then return nil end
  local R = TD.NewRun(1, s.diff, s.map)
  for _, k in ipairs(SAVE_SCALARS) do if s[k] ~= nil then R[k] = s[k] end end
  for _, t in ipairs(s.towers or {}) do
    if TD.TOWERS[t.line] and type(t.tiers) == "table" then
      local tw = {line = t.line, tiers = {t.tiers[1] or 0, t.tiers[2] or 0, t.tiers[3] or 0, t.tiers[4] or 0}, spent = t.spent or 0,
                  cd = 0, target = t.target or "first", hits = t.hits or 0, x = t.x, y = t.y, dir = 4, pt = {}, kills = t.kills or 0, dealt = t.dealt}
      OwnStats(tw)
      R.towers[#R.towers + 1] = tw
    end
  end
  -- auras and footmen need every tower in place first
  for _, tw in ipairs(R.towers) do Muster(R, tw) end
  for _, tw in ipairs(R.towers) do Fold(R, tw) end
  return R
end

function TD.Sell(R, tw)
  local i = tw and Live(R, tw)
  if not i then return 0 end
  local back = TD.SellValue(R, tw)
  R.gold = R.gold + back
  table.remove(R.towers, i)
  for k = #R.allies, 1, -1 do
    local a = R.allies[k]
    if a.tower == tw then
      if a.engaged then Release(a.engaged) end
      table.remove(R.allies, k)
    end
  end
  for k = #R.objs, 1, -1 do if R.objs[k].tower == tw then table.remove(R.objs, k) end end
  for k = #R.pools, 1, -1 do if R.pools[k].tower == tw then table.remove(R.pools, k) end end
  for k = #R.shots, 1, -1 do if R.shots[k].tower == tw then table.remove(R.shots, k) end end
  return back
end

TD.TARGETS = {"first", "last", "strongest", "fastest", "flying"}
TD.TARGET_NAMES = {first = "First", last = "Last", strongest = "Strongest", fastest = "Fastest", flying = "Flyers first"}
function TD.CycleTarget(tw)
  for i, t in ipairs(TD.TARGETS) do
    if t == tw.target then tw.target = TD.TARGETS[i % #TD.TARGETS + 1]; return tw.target end
  end
  tw.target = "first"
  return tw.target
end

---------------------------------------------------------------------------
-- attacking
---------------------------------------------------------------------------
local function Seen(R, s, e)
  return not e.invisible or s.detect or R.revealT > 0 or R.G.revealAll or (e.revealT or 0) > 0
end
local function CanHit(R, s, e)
  if e.dead then return false end
  if e.flying then if not s.air then return false end
  elseif s.air == "only" then return false end
  return Seen(R, s, e)
end
TD.CanHit = CanHit

-- how far along a foe is, as a share of its way (so "first" works across lanes)
local function Progress(R, e) return e.d / max(1, RoadEnd(R, e)) end

local function Acquire(R, x, y, s, mode, range, skip)
  local best, bestV
  local r2 = (range or s.range) ^ 2
  local m2 = (s.minRange or 0) ^ 2
  for i = 1, #R.foes do
    local e = R.foes[i]
    if e ~= skip and CanHit(R, s, e) then
      local dd = Dist2(x, y, e.x, e.y)
      if dd <= r2 and dd >= m2 then
        local v
        if mode == "strongest" then v = e.hp + (e.boss and 1e9 or 0)
        elseif mode == "fastest" then v = TD.FoeSpeed(e) * 1000 + Progress(R, e)
        elseif mode == "flying" then v = (e.flying and 1e6 or 0) + Progress(R, e)
        elseif mode == "last" then v = -Progress(R, e)
        else v = Progress(R, e) end
        if not bestV or v > bestV then best, bestV = e, v end
      end
    end
  end
  return best
end
TD.Acquire = Acquire

-- the foes a multishot tower aims at, best first
local function Targets(R, x, y, s, n, mode)
  local list = {}
  local r2, m2 = s.range * s.range, (s.minRange or 0) ^ 2
  for i = 1, #R.foes do
    local e = R.foes[i]
    if CanHit(R, s, e) then
      local dd = Dist2(x, y, e.x, e.y)
      if dd <= r2 and dd >= m2 then list[#list + 1] = e end
    end
  end
  table.sort(list, function(a, b)
    if mode == "strongest" then return a.hp > b.hp end
    if mode == "last" then return Progress(R, a) < Progress(R, b) end
    return Progress(R, a) > Progress(R, b)
  end)
  local out = {}
  for i = 1, min(n, #list) do out[i] = list[i] end
  return out
end

-- what one hit does to one foe besides the damage
local function OnHit(R, tw, s, e, dmg)
  local o = {armorPierce = s.armorPierce, ignoreArmor = s.ignoreArmor, ignoreShield = s.ignoreShield, vs = s.vs}
  if s.breach then e.armorGone = true end
  if s.execute and not e.boss and e.hp <= e.maxhp * s.execute then dmg = e.hp + 1e6; o.ignoreArmor = true end
  if s.bossPct and e.boss then dmg = dmg + e.maxhp * s.bossPct end
  if TD.Damage(R, e, dmg, tw, o) then return true end
  if s.shred then e.shred = min(s.shredMax or 6, e.shred + s.shred) end
  if s.slow then
    e.slow = max((e.slowT or 0) > 0 and e.slow or 0, s.slow.pct)
    e.slowT = max(e.slowT or 0, s.slow.t)
  end
  if s.stun then
    local st = s.stun
    local fire = (st.every and tw.hits % st.every == 0) or (st.chance and Rand(R) < st.chance) or (not st.every and not st.chance)
    if fire then e.stunT = max(e.stunT or 0, (e.boss and 0.4 or 1) * st.t) end
  end
  if s.freeze and tw.hits % s.freeze.every == 0 and not e.boss then e.freezeT = max(e.freezeT or 0, s.freeze.t) end
  for _, kind in ipairs({"burn", "bleed", "poison"}) do
    local d = s[kind]
    if d then
      local cur = e.dots[kind]
      local stacks = d.stacks and min(d.stacks, (cur and cur.n or 0) + 1) or 1
      e.dots[kind] = {dps = d.dps * s.realDmg * stacks, t = d.t, n = stacks, tower = tw, spread = d.spread,
        ignoreShield = d.ignoreShield, explode = d.explode}
    end
  end
  if s.mark then e.mark, e.markT = max((e.markT or 0) > 0 and e.mark or 0, s.mark), 3 end
  if (s.knock or 0) > 0 then e.d = max(0, e.d - s.knock * (e.boss and 0.3 or 1)) end
  if s.reveal then e.revealT = 3 end
  return false
end

local function Hit(R, tw, s, e, mul)
  tw.hits = tw.hits + 1
  local dmg = s.realDmg * (mul or 1)
  if s.crit and Rand(R) < s.crit.chance then dmg = dmg * s.crit.mul end
  if s.every and tw.hits % s.every.n == 0 then dmg = dmg * s.every.mul end
  if s.airMul and e.flying then dmg = dmg * s.airMul end
  return OnHit(R, tw, s, e, dmg)
end
TD.Hit = Hit

local function Splash(R, tw, s, x, y, r, mul, air)
  local r2 = r * r
  for i = 1, #R.foes do
    local f = R.foes[i]
    if not f.dead and (not f.flying or air) and Dist2(x, y, f.x, f.y) <= r2 then
      Hit(R, tw, s, f, mul)
      if s.splashStun and not f.dead then f.stunT = max(f.stunT or 0, s.splashStun) end
    end
  end
end

local function Shoot(R, tw, s, e, x, y, extra)
  local sh = {x = x or tw.x, y = (y or tw.y) - 0.3, target = e, tx = e.x, ty = e.y, speed = s.missileSpeed or 12,
    missile = s.missile, age = 0, tower = tw, bounce = extra and extra.bounce or (s.bounce or 0),
    mul = extra and extra.mul or 1, kind = s.kind == "splash" and "splash" or "shot", air = s.splashAir}
  sh.ox, sh.oy = sh.x, sh.y
  R.shots[#R.shots + 1] = sh
  return sh
end

local function Chain(R, tw, s, from, n, mul)
  local hit = {[from] = true}
  local cur = from
  for _ = 1, n do
    local best, bd = nil, 2.5 * 2.5
    for i = 1, #R.foes do
      local f = R.foes[i]
      if not hit[f] and not f.dead and Seen(R, s, f) then
        local dd = Dist2(cur.x, cur.y, f.x, f.y)
        if dd < bd then best, bd = f, dd end
      end
    end
    if not best then return end
    hit[best] = true
    R.fx[#R.fx + 1] = {kind = "bolt", x = cur.x, y = cur.y, x2 = best.x, y2 = best.y, t = 0, life = 0.25}
    Hit(R, tw, s, best, mul or 0.7)
    cur = best
  end
end

local function HitShot(R, sh)
  local tw = sh.tower
  if not tw or not tw.st then return end
  local s = tw.st
  if sh.kind == "splash" then
    Splash(R, tw, s, sh.tx, sh.ty, s.splash or 1, sh.mul, sh.air or s.splashAir)
    R.fx[#R.fx + 1] = {kind = "boom", missile = s.boom or "missile-cannon-explosion", x = sh.tx, y = sh.ty, t = 0, life = 0.5}
    if s.patch then
      R.objs[#R.objs + 1] = {kind = "patch", x = sh.tx, y = sh.ty, r = s.patch.r or 1, dps = s.patch.dps * s.realDmg, t = 0,
        life = s.patch.t, tower = tw, slow = s.patch.slow}
    end
    if (s.frag or 0) > 0 then
      for _ = 1, s.frag do
        local f = Acquire(R, sh.tx, sh.ty, s, "first", 2.5)
        if f then
          local fr = Shoot(R, tw, s, f, sh.tx, sh.ty + 0.3, {mul = 0.15, bounce = 0})
          fr.kind, fr.isFrag = "shot", true
        end
      end
    end
    return
  end
  local e = sh.target
  if not e or e.dead then return end
  Hit(R, tw, s, e, sh.mul)
  -- pierce: the shot carries on into foes right behind
  if (s.pierce or 0) > 0 then
    local n = 0
    for i = 1, #R.foes do
      local f = R.foes[i]
      if f ~= e and not f.dead and n < s.pierce and CanHit(R, s, f) and Dist2(e.x, e.y, f.x, f.y) < 0.8 then
        n = n + 1; Hit(R, tw, s, f, sh.mul * 0.8)
      end
    end
  end
  if (s.chain or 0) > 0 then Chain(R, tw, s, e, s.chain, 0.7) end
  if (s.frag or 0) > 0 and not sh.isFrag then
    for _ = 1, s.frag do
      local f = Acquire(R, e.x, e.y, s, "first", 2, e)
      if f then Shoot(R, tw, s, f, e.x, e.y + 0.3, {mul = 0.4, bounce = 0}).isFrag = true end
    end
  end
  if (sh.bounce or 0) > 0 then
    local nb = Acquire(R, e.x, e.y, {air = s.air, detect = s.detect, range = 3}, s.bounceStrong and "strongest" or "first", 3, e)
    if nb then Shoot(R, tw, s, nb, e.x, e.y + 0.3, {bounce = sh.bounce - 1, mul = sh.mul * 0.9}) end
  end
  if s.boomerang and not sh.back then
    local back = Shoot(R, tw, s, e, e.x, e.y + 0.3, {bounce = 0, mul = sh.mul})
    back.back, back.target, back.tx, back.ty = true, nil, tw.x, tw.y
  end
end

local function Attack(R, tw, s, e)
  tw.dir = Dir(e.x - tw.x, e.y - tw.y)
  tw.atkT = 0
  local k = s.kind
  if k == "shot" or k == "splash" then
    local n = 1 + (s.shots or 0)
    local list = n > 1 and Targets(R, tw.x, tw.y, s, n, tw.target) or {e}
    for i = 1, n do Shoot(R, tw, s, list[(i - 1) % #list + 1]) end
  elseif k == "pierce" then
    local dx, dy = e.x - tw.x, e.y - tw.y
    local len = sqrt(dx * dx + dy * dy)
    if len < 1e-6 then return end
    dx, dy = dx / len, dy / len
    local reach = s.range + (s.boltLen or 0.5)
    for i = 1, #R.foes do
      local f = R.foes[i]
      if CanHit(R, s, f) then
        local px, py = f.x - tw.x, f.y - tw.y
        local along = px * dx + py * dy
        if along >= 0 and along <= reach and abs(px * dy - py * dx) <= 0.45 then Hit(R, tw, s, f) end
      end
    end
    if s.boltBoom then Splash(R, tw, s, tw.x + dx * reach, tw.y + dy * reach, s.boltBoom, 0.5) end
    local sh = {x = tw.x, y = tw.y, tx = tw.x + dx * reach, ty = tw.y + dy * reach, speed = 18, kind = "visual", missile = s.missile, age = 0}
    sh.ox, sh.oy = sh.x, sh.y
    R.shots[#R.shots + 1] = sh
  elseif k == "melee" then
    local ang = atan2(e.y - tw.y, e.x - tw.x)
    if s.cleave then
      local r2, n = s.range * s.range, 0
      for i = 1, #R.foes do
        local f = R.foes[i]
        if CanHit(R, s, f) and Dist2(tw.x, tw.y, f.x, f.y) <= r2 and n < (s.cleaveMax or 99) then n = n + 1; Hit(R, tw, s, f) end
      end
    else
      local list = (s.heads or 1) > 1 and Targets(R, tw.x, tw.y, s, s.heads, tw.target) or {e}
      for _, f in ipairs(list) do
        Hit(R, tw, s, f)
        if s.meleeSplash and not f.dead then Splash(R, tw, s, f.x, f.y, s.meleeSplash, 0.5) end
      end
    end
    R.fx[#R.fx + 1] = {kind = "swing", x = tw.x, y = tw.y, ang = ang, r = s.range, t = 0, life = 0.25, cell = s.cleave and 1 or 0}
  elseif k == "cone" then
    local ang = atan2(e.y - tw.y, e.x - tw.x)
    local half = math.rad((s.cone or 40) / 2)
    local r2 = s.range * s.range
    for i = 1, #R.foes do
      local f = R.foes[i]
      if CanHit(R, s, f) then
        local a = atan2(f.y - tw.y, f.x - tw.x) - ang
        a = (a + math.pi) % (2 * math.pi) - math.pi
        if Dist2(tw.x, tw.y, f.x, f.y) <= r2 and abs(a) <= half then Hit(R, tw, s, f) end
      end
    end
    R.fx[#R.fx + 1] = {kind = "breath", x = tw.x, y = tw.y, ang = ang, r = s.range, t = 0, life = 0.35, missile = s.missile}
    if s.patch then
      R.objs[#R.objs + 1] = {kind = "patch", x = e.x, y = e.y, r = s.patch.r or 1, dps = s.patch.dps * s.realDmg, t = 0, life = s.patch.t, tower = tw}
    end
  elseif k == "pool" then
    local n = 0
    for _, p in ipairs(R.pools) do if p.tower == tw then n = n + 1 end end
    if n < 1 + (s.pools or 0) then
      R.pools[#R.pools + 1] = {x = e.x, y = e.y, r = s.splash or 1.1, dps = s.realDmg, t = 0, life = s.poolT or 3, tower = tw,
        missile = s.missile, forever = s.poolForever}
    end
  elseif k == "mark" then
    -- every foe it marks takes more; only the first (the strongest) is also hit
    for i, f in ipairs(Targets(R, tw.x, tw.y, s, 1 + (s.marks or 0), "strongest")) do
      f.mark, f.markT = max((f.markT or 0) > 0 and f.mark or 0, s.mark or 0.1), 2
      if s.reveal then f.revealT = 2 end
      if i == 1 and s.realDmg > 0 then Hit(R, tw, s, f) end
    end
  end
end

---------------------------------------------------------------------------
-- things that happen every few seconds (tier-5 tricks and the like)
---------------------------------------------------------------------------
local function DensestFoe(R, tw, s, range)
  local best, bn = nil, 0
  local r2 = (range or s.range) ^ 2
  for i = 1, #R.foes do
    local e = R.foes[i]
    if CanHit(R, s, e) and Dist2(tw.x, tw.y, e.x, e.y) <= r2 then
      local n = 0
      for j = 1, #R.foes do if Dist2(e.x, e.y, R.foes[j].x, R.foes[j].y) < 2.25 then n = n + 1 end end
      if n > bn then best, bn = e, n end
    end
  end
  return best
end

local function PlaceObj(R, tw, s, spec)
  local spots = RoadSpots(R, tw.x, tw.y, s.range)
  if #spots == 0 then return end
  local sp = spots[Rand(R, 1, #spots)]
  R.objs[#R.objs + 1] = {kind = spec.kind or "mine", x = sp.x, y = sp.y, r = spec.r or 0.6, splash = spec.splash or 1,
    mul = spec.mul or 1, stun = spec.stun, slow = spec.slow, burn = spec.burn, air = spec.air, bossPct = spec.bossPct,
    rearm = spec.rearm or 0, tower = tw, t = 0, life = spec.life, armorGone = spec.armorGone, chainBlast = spec.chainBlast}
end

local function Periodic(R, tw, s, p)
  local k = p.kind
  if k == "volley" then
    local c = DensestFoe(R, tw, s, p.range)
    if not c then return false end
    for i = 1, p.n do
      local t = Acquire(R, c.x, c.y, s, "first", 1.8 + (i % 3) * 0.3) or c
      local sh = Shoot(R, tw, s, t, nil, nil, {mul = p.mul or 1, bounce = 0})
      if p.splash then sh.kind = "splash" end
    end
  elseif k == "strike" then
    local e = Acquire(R, tw.x, tw.y, s, "strongest", p.global and 99 or s.range)
    if not e then return false end
    Hit(R, tw, s, e, p.mul)
    if p.stun and not e.dead then e.stunT = max(e.stunT or 0, p.stun) end
    if p.chain then Chain(R, tw, s, e, p.chain, 0.6) end
    R.fx[#R.fx + 1] = {kind = "boom", missile = p.missile or "missile-lightning", x = e.x, y = e.y, t = 0, life = 0.5}
  elseif k == "frenzy" then
    if not Acquire(R, tw.x, tw.y, s, "first") then return false end
    tw.frenzyT, tw.frenzy = p.t, p.rate
  elseif k == "boost" then
    tw.boostT, tw.boost = p.t, p.value
  elseif k == "nova" then
    local any = false
    local r2 = (p.range or s.range) ^ 2
    for i = 1, #R.foes do
      local e = R.foes[i]
      if not e.dead and (not e.flying or p.air) and Dist2(tw.x, tw.y, e.x, e.y) <= r2 and Seen(R, s, e) then
        any = true
        Hit(R, tw, s, e, p.mul * ((p.undead and e.undead) and p.undead or 1))
        if p.stun and not e.dead then e.stunT = max(e.stunT or 0, p.stun) end
        if p.slow and not e.dead then e.slow, e.slowT = max(e.slow or 0, p.slow), max(e.slowT or 0, 3) end
      end
    end
    if not any then return false end
    R.fx[#R.fx + 1] = {kind = "wave", x = tw.x, y = tw.y, r = p.range or s.range, t = 0, life = 0.5}
  elseif k == "reveal" then
    R.revealT = max(R.revealT, p.t)
  elseif k == "burst" then
    tw.burstT, tw.burst = p.t, {kind = p.aura, value = p.value}
  elseif k == "polymorph" then
    local n = 0
    for _, e in ipairs(Targets(R, tw.x, tw.y, s, 30, "strongest")) do
      if not e.boss and not e.poly and n < p.n then
        n = n + 1
        -- a slow, frail critter for a few seconds (no traits), then itself again
        e.poly, e.polyBounty, e.polyT = true, p.bounty or 1, p.t or 5
        e.polySave = {unit = e.unit, splitter = e.splitter, healer = e.healer, regen = e.regen, shielded = e.shielded}
        e.unit = "unit-critter"
        e.splitter, e.healer, e.regen, e.shielded = nil, nil, nil, nil
      end
    end
    if n == 0 then return false end
  elseif k == "dash" then
    local e = Acquire(R, tw.x, tw.y, s, "first")
    if not e then return false end
    Hit(R, tw, s, e, p.mul)
    if p.knock and not e.dead then e.d = max(0, e.d - p.knock * (e.boss and 0.3 or 1)) end
    if p.line then
      for i = 1, #R.foes do
        local f = R.foes[i]
        if f ~= e and not f.dead and not f.flying and f.road == e.road and abs(f.d - e.d) < 2 then Hit(R, tw, s, f, p.mul * 0.6) end
      end
    end
    R.fx[#R.fx + 1] = {kind = "swing", x = tw.x, y = tw.y, ang = atan2(e.y - tw.y, e.x - tw.x), r = s.range, t = 0, life = 0.3, cell = 4}
  elseif k == "bomb" then
    local any = false
    for _ = 1, p.n or 1 do
      local e
      if p.lanes then
        if #R.foes > 0 then e = R.foes[Rand(R, 1, #R.foes)] end
      else e = Acquire(R, tw.x, tw.y, {air = false, detect = true, range = s.range}, "first") end
      if e and not e.flying and not e.dead then
        any = true
        Splash(R, tw, s, e.x, e.y, p.splash or 1, p.mul)
        R.fx[#R.fx + 1] = {kind = "boom", missile = "missile-explosion", x = e.x, y = e.y, t = 0, life = 0.5}
      end
    end
    if not any then return false end
  elseif k == "place" then
    -- traps (mines, runes, charges, stakes): what they do comes from the tower's trap stats
    local kind = s.trapKind or "mine"
    local obj = {kind = kind, mul = s.trapMul or 1, splash = s.trapSplash or 1, stun = (s.trapStun or 0) > 0 and s.trapStun or nil,
      slow = (s.trapSlow or 0) > 0 and s.trapSlow or nil, burn = (s.trapBurn or 0) > 0 and s.trapBurn or nil, air = s.trapAir,
      bossPct = (s.trapBossPct or 0) > 0 and s.trapBossPct or nil, rearm = s.trapRearm or 0, armorGone = s.trapArmorGone,
      chainBlast = s.trapChain, r = kind == "stake" and 0.9 or 0.6}
    local n = 0
    for _, o in ipairs(R.objs) do if o.tower == tw and o.kind == kind then n = n + 1 end end
    for _ = 1, (s.trapN or 1) do
      if n < (s.trapMax or 3) then PlaceObj(R, tw, s, obj); n = n + 1 end
    end
  elseif k == "raise" then
    -- skeletons (or footmen) that walk back up the road into the foes
    local road, d = TD.NearestRoad(R, tw.x, tw.y)
    local n = p.n or (s.skelN or 1)
    local hp = (p.hp or s.skelHp or 3) * max(1, s.realDmg)
    for i = 1, n do
      local x, y = RoadPos(R.roads[road], d + i * 0.4)
      R.allies[#R.allies + 1] = {tower = tw, walker = true, road = road, d = d + i * 0.4, x = x, y = y, dir = 4,
        hp = hp, maxhp = hp, dmg = (p.dmg or s.skelDmg or 1) * max(1, s.realDmg), cd = 0,
        unit = p.unit or "unit-skeleton", animT = 0, speed = 1.2, life = p.life or 20,
        explode = (s.skelExplode or 0) > 0 and s.skelExplode or nil, explodeStun = (s.skelStun or 0) > 0 and s.skelStun or nil}
    end
  elseif k == "rush" then
    R.rushT = p.t
  end
  return true
end

---------------------------------------------------------------------------
-- the step
---------------------------------------------------------------------------
local function Globals(R)
  local G = R.G
  for k in pairs(G) do G[k] = nil end
  for _, tw in ipairs(R.towers) do
    local s = tw.own
    if s.goldWave then G.goldWave = (G.goldWave or 0) + s.goldWave end
    if s.interest and (not G.interest or s.interest.pct > G.interest.pct) then G.interest = s.interest end
    if s.bountyAll then G.bountyAll = (G.bountyAll or 0) + s.bountyAll end
    if s.bountyMul then G.bountyMul = (G.bountyMul or 0) + s.bountyMul end
    if s.sellRate then G.sellRate = max(G.sellRate or 0, s.sellRate) end
    if s.discountAll then G.discountAll = max(G.discountAll or 0, s.discountAll) end
    if s.revealAll then G.revealAll = true end
    if s.damageAll then G.damageAll = (G.damageAll or 0) + s.damageAll end
    if s.lifeEvery then G.lifeEvery, G.lifeAmount = s.lifeEvery, max(G.lifeAmount or 0, s.lifeAmount or 1) end
  end
end
TD.Globals = Globals

local function AllyImmune(R, a)
  for _, b in ipairs(R.allies) do if b ~= a and b.tower == a.tower and not b.dead and b.post then return true end end
end

local function Step(R, dt)
  R.t = R.t + dt
  Globals(R)
  if R.revealT > 0 then R.revealT = R.revealT - dt end
  if (R.rushT or 0) > 0 then R.rushT = R.rushT - dt end
  -- spawning
  for i = #R.queue, 1, -1 do
    local q = R.queue[i]
    while q.left > 0 and R.t >= q.next do
      NewFoe(R, q.g, q.wave)
      q.left = q.left - 1
      q.next = q.next + q.g.gap
    end
    if q.left <= 0 then table.remove(R.queue, i) end
  end
  -- curses (foes near the tower take more and can't heal)
  for i = 1, #R.foes do local e = R.foes[i]; e.curse, e.noHeal, e.stakeSlow = nil, nil, nil end
  for _, tw in ipairs(R.towers) do
    local c = tw.own.curse
    if c then
      local r2 = tw.own.range ^ 2
      for i = 1, #R.foes do
        local e = R.foes[i]
        if Dist2(tw.x, tw.y, e.x, e.y) <= r2 then
          e.curse = max(e.curse or 0, c.mul or 0)
          if c.noHeal then e.noHeal = true end
        end
      end
    end
  end
  -- foes walk, heal and burn
  for i = 1, #R.foes do
    local e = R.foes[i]
    if not e.dead then
      if (e.stunT or 0) > 0 then e.stunT = e.stunT - dt end
      if (e.freezeT or 0) > 0 then e.freezeT = e.freezeT - dt end
      if (e.slowT or 0) > 0 then e.slowT = e.slowT - dt end
      if (e.markT or 0) > 0 then e.markT = e.markT - dt end
      if e.polyT then
        e.polyT = e.polyT - dt
        if e.polyT <= 0 then
          local sv = e.polySave or {}
          e.poly, e.polyT, e.polySave = nil, nil, nil
          e.unit, e.splitter, e.healer, e.regen, e.shielded = sv.unit or e.unit, sv.splitter, sv.healer, sv.regen, sv.shielded
        end
      end
      if (e.revealT or 0) > 0 then e.revealT = e.revealT - dt end
      if (e.shieldT or 0) > 0 then e.shieldT = e.shieldT - dt end
      if e.flash then e.flash = e.flash - dt; if e.flash <= 0 then e.flash = nil end end
      for kind, d in pairs(e.dots) do
        d.t = d.t - dt
        if d.t <= 0 then e.dots[kind] = nil
        else
          TD.Damage(R, e, d.dps * dt, d.tower, {dot = true, ignoreShield = d.ignoreShield})
          if e.dead then
            if d.spread then
              for j = 1, #R.foes do
                local f = R.foes[j]
                if not f.dead and Dist2(e.x, e.y, f.x, f.y) < 2.25 and not f.dots[kind] then
                  f.dots[kind] = {dps = d.dps, t = max(1, d.t), n = 1, tower = d.tower, spread = d.spread}
                end
              end
            end
            if d.explode and d.tower and d.tower.st then Splash(R, d.tower, d.tower.st, e.x, e.y, 1.2, d.explode) end
            break
          end
        end
      end
      if not e.dead then
        if e.regen and not e.noHeal then e.hp = min(e.maxhp, e.hp + e.maxhp * 0.02 * dt) end
        if e.healer then
          e.healCd = (e.healCd or 1) - dt
          if e.healCd <= 0 then
            e.healCd = 1
            for j = 1, #R.foes do
              local f = R.foes[j]
              if not f.dead and not f.noHeal and Dist2(e.x, e.y, f.x, f.y) < 4 then f.hp = min(f.maxhp, f.hp + f.maxhp * 0.03) end
            end
          end
        end
        local sp = TD.FoeSpeed(e)
        e.moving = sp > 0
        if sp > 0 then e.animT = e.animT + dt end
        e.d = e.d + sp * dt
        TD.PlaceFoe(R, e)
        if e.d >= RoadEnd(R, e) then Leak(R, e) end
        if e.heldBy and not e.dead then
          local a = e.heldBy
          local hurt = e.dps * dt * 0.85 ^ (a.armor or 0)
          if not a.immune then a.hp = a.hp - hurt end
          e.atkT = (e.atkT or 0) + dt
          if a.hp <= 0 then
            a.dead, a.respawn = true, a.respawnT or 8
            Release(e)
          end
        end
      end
    end
  end
  if R.lives <= 0 then R.over = "defeat"; return end
  -- towers: stats for this tick, attacks, tricks
  for _, tw in ipairs(R.towers) do
    local s = Fold(R, tw)
    if (tw.frenzyT or 0) > 0 then tw.frenzyT = tw.frenzyT - dt end
    if (tw.boostT or 0) > 0 then tw.boostT = tw.boostT - dt end
    if (tw.burstT or 0) > 0 then tw.burstT = tw.burstT - dt end
    if tw.rageT then tw.rageT = tw.rageT - dt; if tw.rageT <= 0 then tw.rageT, tw.rageStacks = nil, 0 end end
    if tw.atkT then tw.atkT = tw.atkT + dt; if tw.atkT > 0.6 then tw.atkT = nil end end
    if s.kind ~= "none" then
      tw.cd = tw.cd - dt
      if tw.cd <= 0 then
        local e = Acquire(R, tw.x, tw.y, s, tw.target)
        if e then Attack(R, tw, s, e); tw.cd = 1 / s.realRate end
      end
    end
    -- drones (gryphon riders, dragons, flying machines, militia archers) shoot on their own
    if (s.drones or 0) > 0 then
      tw.dcd = (tw.dcd or 0) - dt
      if tw.dcd <= 0 then
        local d = s.drone or {}
        local ds = {air = (d.air == nil) and s.air or d.air, detect = s.detect or d.detect, range = s.range + (d.range or 0), kind = "shot",
          realDmg = (d.mul or 0.6) * s.realDmg, missile = d.missile or s.missile, airMul = d.airMul, vs = s.vs, armorPierce = s.armorPierce}
        local fired = false
        for k = 1, s.drones do
          local ang = R.t * 0.8 + k * 2 * math.pi / s.drones
          local dx, dy = tw.x + math.cos(ang) * 1.2, tw.y + math.sin(ang) * 0.9
          local e = Acquire(R, dx, dy, ds, tw.target)
          if e then
            local sh = Shoot(R, tw, ds, e, dx, dy + 0.3, {bounce = 0})
            sh.drone = ds
            fired = true
          end
        end
        tw.dcd = fired and 1 / max(0.2, (d.rate or 1) * (1 + (s.rate or 0))) or 0.2
      end
    end
    if s.periodic then
      for id, p in pairs(s.periodic) do
        local every = p.every * (1 + ((p.everyStat and s[p.everyStat]) or 0))
        tw.pt[id] = (tw.pt[id] or (p.first or every)) - dt
        if tw.pt[id] <= 0 then tw.pt[id] = Periodic(R, tw, s, p) == false and 0.25 or every end
      end
    end
  end
  -- footmen and walking skeletons
  for i = #R.allies, 1, -1 do
    local a = R.allies[i]
    local s = a.tower and a.tower.st
    if not s then
      table.remove(R.allies, i)
    elseif a.dead then
      if a.post then
        a.respawn = a.respawn - dt
        if a.respawn <= 0 then a.dead, a.hp = nil, a.maxhp end
      else table.remove(R.allies, i) end
    else
      a.armor = s.manArmor
      a.immune = (s.manImmune and AllyImmune(R, a)) or nil
      if s.manHeal and a.hp < a.maxhp then a.hp = min(a.maxhp, a.hp + a.maxhp * s.manHeal * dt) end
      a.respawnT = max(2, 8 + (s.respawn or 0))
      if a.walker then
        a.life = a.life - dt
        if a.life <= 0 or a.d <= 0 or a.hp <= 0 then a.dead = true end
      end
      if not a.engaged and not a.dead then
        for j = 1, #R.foes do
          local e = R.foes[j]
          if not e.dead and not e.flying and not e.heldBy and e.road == a.road and abs(e.d - a.d) < 0.35 then
            a.engaged, e.heldBy = e, a
            break
          end
        end
      end
      local e = a.engaged
      if e and e.dead then a.engaged, e = nil, nil end
      if e and not a.dead then
        a.cd = a.cd - dt
        a.atkT = (a.atkT or 0) + dt
        a.moving = false
        if a.cd <= 0 then
          a.cd, a.atkT = 1, 0
          local dmg = a.dmg or ((s.manDmg or 10) * (1 + (s.dmgMul or 0)))
          TD.Damage(R, e, dmg, a.tower, {armorPierce = s.armorPierce, vs = s.vs})
          if s.manCleave then
            for j = 1, #R.foes do
              local f = R.foes[j]
              if f ~= e and not f.dead and not f.flying and f.road == a.road and abs(f.d - a.d) < 0.8 then TD.Damage(R, f, dmg * 0.6, a.tower) end
            end
          end
        end
      elseif a.walker and not a.dead then
        a.d = a.d - a.speed * dt
        a.animT = a.animT + dt
        a.moving = true
        local x, y, dir = RoadPos(R.roads[a.road], a.d)
        a.x, a.y, a.dir = x, y, (dir + 4) % 8
      end
      if a.dead and a.explode then
        for j = 1, #R.foes do
          local f = R.foes[j]
          if not f.dead and not f.flying and Dist2(a.x, a.y, f.x, f.y) < 1.44 then
            TD.Damage(R, f, a.maxhp * a.explode, a.tower)
            if a.explodeStun and not f.dead then f.stunT = max(f.stunT or 0, a.explodeStun) end
          end
        end
        R.fx[#R.fx + 1] = {kind = "boom", missile = "missile-explosion", x = a.x, y = a.y, t = 0, life = 0.5}
        a.explode = nil
      end
    end
  end
  -- missiles
  for i = #R.shots, 1, -1 do
    local sh = R.shots[i]
    sh.age = sh.age + dt
    local e = sh.target
    if e and not e.dead then sh.tx, sh.ty = e.x, e.y end
    local dx, dy = sh.tx - sh.x, sh.ty - sh.y
    local dist = sqrt(dx * dx + dy * dy)
    local step = sh.speed * dt
    sh.ox, sh.oy = sh.x, sh.y
    sh.vx, sh.vy = dx, dy
    if dist <= step then
      sh.x, sh.y = sh.tx, sh.ty
      if sh.kind ~= "visual" and not sh.back then
        if sh.drone then
          local t = sh.target
          if t and not t.dead then
            local ds = sh.drone
            TD.Damage(R, t, ds.realDmg * ((ds.airMul and t.flying) and ds.airMul or 1), sh.tower, {armorPierce = ds.armorPierce, vs = ds.vs})
          end
        else HitShot(R, sh) end
      end
      table.remove(R.shots, i)
    else
      sh.x, sh.y = sh.x + dx / dist * step, sh.y + dy / dist * step
      if sh.back and sh.tower and sh.tower.st then
        -- a returning axe hits what it passes on the way back
        for j = 1, #R.foes do
          local f = R.foes[j]
          if not f.dead and not (sh.passed and sh.passed[f]) and Dist2(sh.x, sh.y, f.x, f.y) < 0.36 and CanHit(R, sh.tower.st, f) then
            sh.passed = sh.passed or {}
            sh.passed[f] = true
            Hit(R, sh.tower, sh.tower.st, f, sh.mul)
          end
        end
      end
    end
  end
  -- death and decay pools
  for i = #R.pools, 1, -1 do
    local p = R.pools[i]
    p.t = p.t + dt
    local r2 = p.r * p.r
    for j = 1, #R.foes do
      local e = R.foes[j]
      if not e.dead and not e.flying and Dist2(p.x, p.y, e.x, e.y) <= r2 then TD.Damage(R, e, p.dps * dt, p.tower, {dot = true}) end
    end
    if p.t >= p.life and not p.forever then table.remove(R.pools, i) end
  end
  -- things on the road: mines, runes, charges, stakes, burning ground
  for i = #R.objs, 1, -1 do
    local o = R.objs[i]
    o.t = o.t + dt
    local s = o.tower and o.tower.st
    local gone = (o.life and o.t >= o.life) or not s
    if not gone and o.kind == "patch" then
      local r2 = o.r * o.r
      for j = 1, #R.foes do
        local e = R.foes[j]
        if not e.dead and not e.flying and Dist2(o.x, o.y, e.x, e.y) <= r2 then
          TD.Damage(R, e, o.dps * dt, o.tower, {dot = true})
          if o.slow then e.stakeSlow = max(e.stakeSlow or 0, o.slow) end
        end
      end
    elseif not gone and o.kind == "stake" then
      local r2 = o.r * o.r
      for j = 1, #R.foes do
        local e = R.foes[j]
        if not e.dead and not e.flying and Dist2(o.x, o.y, e.x, e.y) <= r2 then
          e.stakeSlow = max(e.stakeSlow or 0, o.slow or 0.1)
          if (o.mul or 0) > 0 then TD.Damage(R, e, s.realDmg * o.mul * dt, o.tower, {dot = true}) end
          if o.stun and (e.stakeCd or 0) <= R.t then e.stunT = max(e.stunT or 0, o.stun); e.stakeCd = R.t + 6 end
        end
      end
    elseif not gone and o.t > 0.3 then
      -- a trap goes off when a foe steps on it
      local trig
      for j = 1, #R.foes do
        local e = R.foes[j]
        if not e.dead and (not e.flying or o.air) and Dist2(o.x, o.y, e.x, e.y) <= o.r * o.r then trig = e; break end
      end
      if trig then
        local r2 = o.splash * o.splash
        for j = 1, #R.foes do
          local e = R.foes[j]
          if not e.dead and (not e.flying or o.air) and Dist2(o.x, o.y, e.x, e.y) <= r2 then
            if o.armorGone then e.armorGone = true end
            local dmg = s.realDmg * o.mul
            if o.bossPct and e.boss then dmg = dmg + e.maxhp * o.bossPct end
            TD.Damage(R, e, dmg, o.tower, {armorPierce = s.armorPierce, vs = s.vs})
            if not e.dead and o.stun then e.stunT = max(e.stunT or 0, o.stun) end
            if not e.dead and o.slow then e.slow, e.slowT = max(e.slow or 0, o.slow), max(e.slowT or 0, 3) end
            if not e.dead and o.burn then e.dots.burn = {dps = s.realDmg * o.burn, t = 3, n = 1, tower = o.tower} end
          end
        end
        R.fx[#R.fx + 1] = {kind = "boom", missile = o.kind == "rune" and "missile-rune" or "missile-explosion", x = o.x, y = o.y, t = 0, life = 0.5}
        if o.chainBlast then
          for _, q in ipairs(R.objs) do
            if q ~= o and q.tower == o.tower and q.kind == o.kind and Dist2(q.x, q.y, o.x, o.y) < 9 then q.r = max(q.r, 3) end
          end
        end
        if o.rearm > 0 then o.rearm, o.t = o.rearm - 1, -1.5 else gone = true end
      end
    end
    if gone then table.remove(R.objs, i) end
  end
  -- effects age
  for i = #R.fx, 1, -1 do
    local f = R.fx[i]
    f.t = f.t + dt
    if f.t >= f.life then table.remove(R.fx, i) end
  end
  -- the fallen leave the road (a body stays a moment)
  local j = 0
  for i = 1, #R.foes do
    local e = R.foes[i]
    if e.dead then
      if not e.leaked then e.animT = 0; R.corpses[#R.corpses + 1] = e end
    else j = j + 1; R.foes[j] = e end
  end
  for i = #R.foes, j + 1, -1 do R.foes[i] = nil end
  for i = #R.corpses, 1, -1 do
    local c = R.corpses[i]
    c.animT = c.animT + dt
    if c.animT > 1.2 then table.remove(R.corpses, i) end
  end
  if R.lives <= 0 then R.over = "defeat"; return end
  -- auto: the next wave as soon as the last one is all on the road and cleared
  if R.auto and #R.queue == 0 and not R.alive[R.wave] and not R.over then TD.StartWave(R) end
end

function TD.Tick(R, dt)
  if R.over or R.paused then return end
  local sp = R.speed or 1
  R.acc = min(R.acc + dt * sp, TD.STEP * TD.MAXSTEPS * sp)
  local n = 0
  while R.acc >= TD.STEP - 1e-9 and n < TD.MAXSTEPS * sp do
    R.acc = R.acc - TD.STEP
    n = n + 1
    Step(R, TD.STEP)
    if R.over then R.acc = 0; break end
  end
  if R.acc < 0 then R.acc = 0 end
end
