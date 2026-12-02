---------------------------------------------------------------------------
-- Hold the Line: the simulation. Fixed 0.05 s steps; foes are a distance
-- along the road, towers sit on pads. Pure Lua, no WoW API.
---------------------------------------------------------------------------
local _, ns = ...
local TD = ns.TD
local floor, min, max, sqrt, abs = math.floor, math.min, math.max, math.sqrt, math.abs

---------------------------------------------------------------------------
-- the road
---------------------------------------------------------------------------
local SEG = {}   -- {x1, y1, dx, dy, len, start}
local LENGTH = 0
for i = 1, #TD.PATH - 1 do
  local a, b = TD.PATH[i], TD.PATH[i + 1]
  local dx, dy = b[1] - a[1], b[2] - a[2]
  local len = sqrt(dx * dx + dy * dy)
  SEG[i] = {a[1], a[2], dx / len, dy / len, len, LENGTH}
  LENGTH = LENGTH + len
end
function TD.PathLength() return LENGTH end
-- WC2 facing: 0 north, 2 east, 4 south, 6 west
local function Dir(dx, dy)
  local a = math.atan2(dx, -dy)
  return floor(a / (math.pi / 4) + 0.5) % 8
end
function TD.PathPos(d)
  d = max(0, min(LENGTH, d))
  for i = 1, #SEG do
    local s = SEG[i]
    if d <= s[6] + s[5] or i == #SEG then
      local k = d - s[6]
      return s[1] + s[3] * k, s[2] + s[4] * k, Dir(s[3], s[4])
    end
  end
end
-- the road distance nearest a spot, and how far it is
function TD.NearestRoad(x, y)
  local bestD, bestDist = 0, 1e9
  for i = 1, #SEG do
    local s = SEG[i]
    local k = max(0, min(s[5], (x - s[1]) * s[3] + (y - s[2]) * s[4]))
    local px, py = s[1] + s[3] * k, s[2] + s[4] * k
    local dist = sqrt((x - px) ^ 2 + (y - py) ^ 2)
    if dist < bestDist then bestD, bestDist = s[6] + k, dist end
  end
  return bestD, bestDist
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

function TD.NewRun(seed, diff, lines)
  local R = {seed = (seed or 1) % 2147483647 + 1, diff = diff or 1, t = 0, acc = 0, speed = 1,
    gold = TD.START_GOLD, lives = TD.LIVES, wave = 0, timer = TD.FIRST_WAVE,
    foes = {}, corpses = {}, towers = {}, allies = {}, shots = {}, pools = {}, fx = {},
    owned = {}, queue = {}, alive = {}, picked = {}, kills = 0, earned = 0}
  for _ = 1, 3 do Rand(R) end
  R.foeRace = Rand(R) < 0.5 and "orc" or "human"
  if lines then
    for _, l in ipairs(lines) do R.owned[l] = true end
  else
    local b = {}
    for i, l in ipairs(TD.BASIC) do b[i] = l end
    for k = 1, 2 do
      local j = Rand(R, k, #b)
      b[k], b[j] = b[j], b[k]
      R.owned[b[k]] = true
    end
  end
  return R
end

local function Earn(R, g)
  R.gold = R.gold + g
  R.earned = R.earned + g
end

---------------------------------------------------------------------------
-- foes
---------------------------------------------------------------------------
function TD.PlaceFoe(e)
  if e.fixed then return end   -- (tests pin a foe to a spot)
  local x, y, dir = TD.PathPos(e.d)
  e.ox, e.oy = e.x or x, e.y or y
  e.x, e.y, e.dir = x, y, dir
end

function TD.AddFoe(R, g, waveN)
  local f = g.boss or TD.FOES[g.kind]
  local e = {kind = g.kind, boss = g.boss and true or nil, name = g.boss and g.boss.name,
    unit = g.boss and g.boss.unit or f[R.foeRace], size = g.boss and (g.boss.size or 1.35) or nil,
    hp = g.hp, maxhp = g.hp, speed = g.speed, armor = g.armor or 0, flying = g.flying,
    wave = waveN, d = 0, animT = 0}
  e.dps = g.dps or 4
  TD.PlaceFoe(e)
  R.foes[#R.foes + 1] = e
  return e
end

function TD.FoeSpeed(e)
  if (e.stunned or 0) > 0 or e.heldBy then return 0 end
  local s = e.speed
  if (e.slowT or 0) > 0 then s = s * (1 - (e.slow or 0)) end
  return s
end

local function WaveDone(R, n)
  if not R.alive[n] then return end
  R.alive[n] = R.alive[n] - 1
  if R.alive[n] > 0 then return end
  R.alive[n] = nil
  local g = TD.ClearGold(n)
  Earn(R, g)
  R.cleared = max(R.cleared or 0, n)
  if TD.OnWaveClear then TD.OnWaveClear(R, n, g) end
end

local function Release(e)
  local a = e.heldBy
  if a then a.engaged = nil; e.heldBy = nil end
end

-- hurt a foe; armor takes some off each hit (never below 1). True if it died.
function TD.Damage(R, e, dmg, pierceArmor)
  if e.dead or R.over then return false end
  if not pierceArmor then dmg = max(1, dmg - e.armor) end
  e.hp = e.hp - dmg
  e.flash = 0.1
  if e.hp > 0 then return false end
  e.dead = true
  Release(e)
  R.kills = R.kills + 1
  Earn(R, TD.Bounty(e.wave or R.wave))
  if TD.OnKill then TD.OnKill(R, e) end
  WaveDone(R, e.wave)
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
-- waves and picks
---------------------------------------------------------------------------
local function AirLine(id) return TD.LINES[id] and TD.LINES[id].air and true or false end

local function MakePick(R, n)
  local pool = {}
  for _, id in ipairs(TD.LINE_ORDER) do if not R.owned[id] then pool[#pool + 1] = id end end
  if #pool == 0 then return {"gold"} end
  for i = #pool, 2, -1 do local j = Rand(R, 1, i); pool[i], pool[j] = pool[j], pool[i] end
  local cards = {}
  for i = 1, min(3, #pool) do cards[i] = pool[i] end
  -- before the first flyers, someone who can't hit them always gets the chance
  if n <= TD.FIRST_FLYERS then
    local have = false
    for id in pairs(R.owned) do if AirLine(id) then have = true end end
    for _, id in ipairs(cards) do if AirLine(id) then have = true end end
    if not have then
      for i = 4, #pool do if AirLine(pool[i]) then cards[#cards] = pool[i]; break end end
    end
  end
  return cards
end

local function StartWave(R)
  if R.wave >= TD.LAST_WAVE then return end
  local n = R.wave + 1
  if n > 1 and (n - 1) % TD.PICK_EVERY == 0 and not R.picked[n] then
    R.pending, R.pickFor = MakePick(R, n), n
    if TD.OnPick then TD.OnPick(R) end
    return
  end
  R.wave = n
  R.timer = TD.WaveTime(n)
  local total = 0
  local at = R.t
  for _, g in ipairs(TD.Wave(n, R.diff)) do
    R.queue[#R.queue + 1] = {g = g, left = g.count, next = at, wave = n}
    at = at + g.count * g.gap * 0.5   -- groups overlap a little
    total = total + g.count
    if g.boss and TD.OnBoss then TD.OnBoss(R, g.boss) end
  end
  R.alive[n] = total
  if TD.OnWave then TD.OnWave(R, n) end
end

function TD.CallWave(R)
  if R.over or R.pending or R.wave >= TD.LAST_WAVE then return false end
  local bonus = floor(max(0, R.timer))
  if R.wave > 0 or true then Earn(R, bonus) end
  R.timer = 0
  StartWave(R)
  return true, bonus
end

function TD.Choose(R, i)
  local id = R.pending and R.pending[i]
  if not id then return false end
  if id == "gold" then Earn(R, floor(50 * R.wave / 5))
  else R.owned[id] = true end
  R.picked[R.pickFor] = true
  R.pending = nil
  if R.timer <= 0 then StartWave(R) end
  return true
end

---------------------------------------------------------------------------
-- towers
---------------------------------------------------------------------------
local function LevelDef(tw)
  local def = TD.LINES[tw.line]
  if tw.branch then return def.branch[tw.branch].levels[tw.level - #def.levels], def.branch[tw.branch] end
  return def.levels[tw.level], def
end

function TD.TowerStats(tw)
  local lv, def = LevelDef(tw)
  local s = {}
  for k, v in pairs(def) do if type(v) ~= "table" then s[k] = v end end
  for k, v in pairs(lv) do s[k] = v end
  s.name = (tw.branch and def.name) or lv.title or def.name
  return s
end

function TD.MaxLevel(tw)
  local def = TD.LINES[tw.line]
  if def.branch then
    local most = 0
    for _, b in pairs(def.branch) do most = max(most, #b.levels) end
    return #def.levels + most
  end
  return #def.levels
end

-- what the next level costs; for a branching tower, what each branch costs
function TD.UpgradeCost(tw, branch)
  local def = TD.LINES[tw.line]
  if tw.level >= TD.MaxLevel(tw) then return nil end
  if not tw.branch and def.branch and tw.level == #def.levels then
    local b = def.branch[branch or ""]
    return b and b.levels[1].cost
  end
  if tw.branch then return def.branch[tw.branch].levels[tw.level - #def.levels + 1].cost end
  return def.levels[tw.level + 1].cost
end
function TD.NeedsBranch(tw)
  local def = TD.LINES[tw.line]
  return def.branch and not tw.branch and tw.level == #def.levels
end

local function Muster(R, tw)
  -- a barracks' footmen stand on the road nearest it
  for i = #R.allies, 1, -1 do
    local a = R.allies[i]
    if a.tower == tw then
      if a.engaged then Release(a.engaged) end
      table.remove(R.allies, i)
    end
  end
  local s = TD.TowerStats(tw)
  if s.kind ~= "blockers" then return end
  local d = TD.NearestRoad(tw.x, tw.y)
  for i = 1, s.men do
    local ad = d + (i - (s.men + 1) / 2) * 0.55
    local x, y, dir = TD.PathPos(ad)
    R.allies[#R.allies + 1] = {tower = tw, d = ad, x = x, y = y, dir = (dir + 4) % 8, hp = s.manHp, maxhp = s.manHp,
      dmg = s.dmg, cd = 0, unit = "unit-footman", animT = 0}
  end
end

local function Live(R, tw)
  for i = 1, #R.towers do if R.towers[i] == tw then return i end end
end

-- the tower whose spot is nearest (x, y), within reach of a click
function TD.TowerAt(R, x, y)
  local best, bd = nil, 0.8 * 0.8
  for _, tw in ipairs(R.towers) do
    local dd = (tw.x - x) ^ 2 + (tw.y - y) ^ 2
    if dd <= bd then best, bd = tw, dd end
  end
  return best
end

-- can a tower of this line stand here? true, or false and why
function TD.CanPlace(R, x, y, line)
  local P = TD.PLACE
  if x < P.left or x > P.right or y < P.top or y > P.bottom then return false, "Too close to the edge." end
  local _, road = TD.NearestRoad(x, y)
  if road < P.road then return false, "Not on the road." end
  if (x - TD.HALL.x) ^ 2 + (y - TD.HALL.y) ^ 2 < P.hall ^ 2 then return false, "Too close to the hall." end
  if (x - TD.GOBLIN.x) ^ 2 + (y - TD.GOBLIN.y) ^ 2 < P.goblin ^ 2 then return false, "The goblin's spot." end
  for _, tw in ipairs(R.towers) do
    if (tw.x - x) ^ 2 + (tw.y - y) ^ 2 < P.apart ^ 2 then return false, "Too close to another tower." end
  end
  local def = line and TD.LINES[line]
  if def and def.kind == "blockers" and road > def.levels[1].range then return false, "Barracks must be near the road." end
  return true
end

function TD.Build(R, x, y, line)
  if R.over then return nil, "over" end
  local def = TD.LINES[line]
  if not def or not R.owned[line] then return nil, "You don't have that tower." end
  local ok, why = TD.CanPlace(R, x, y, line)
  if not ok then return nil, why end
  local cost = def.levels[1].cost
  if R.gold < cost then return nil, "Not enough gold." end
  R.gold = R.gold - cost
  local tw = {line = line, level = 1, spent = cost, cd = 0, target = "first", hits = 0, x = x, y = y, dir = 4}
  R.towers[#R.towers + 1] = tw
  Muster(R, tw)
  return tw
end

function TD.Upgrade(R, tw, branch)
  if R.over or not tw or not Live(R, tw) then return nil, "no tower" end
  if tw.level >= TD.MaxLevel(tw) then return nil, "Fully upgraded." end
  if TD.NeedsBranch(tw) and not (branch and TD.LINES[tw.line].branch[branch]) then return nil, "Choose a branch." end
  local cost = TD.UpgradeCost(tw, branch)
  if not cost then return nil, "no level" end
  if R.gold < cost then return nil, "Not enough gold." end
  R.gold = R.gold - cost
  tw.spent = tw.spent + cost
  if TD.NeedsBranch(tw) then tw.branch = branch end
  tw.level = tw.level + 1
  Muster(R, tw)
  return true
end

function TD.Sell(R, tw)
  local i = tw and Live(R, tw)
  if not i then return 0 end
  local back = floor(tw.spent * TD.SELL)
  R.gold = R.gold + back
  table.remove(R.towers, i)
  for i = #R.allies, 1, -1 do
    local a = R.allies[i]
    if a.tower == tw then
      if a.engaged then Release(a.engaged) end
      table.remove(R.allies, i)
    end
  end
  return back
end

function TD.CycleTarget(tw)
  for i, t in ipairs(TD.TARGETS) do
    if t == tw.target then tw.target = TD.TARGETS[i % #TD.TARGETS + 1]; return tw.target end
  end
  tw.target = "first"
  return tw.target
end

local function CanHit(s, e)
  if e.dead then return false end
  if e.flying then return s.air and true or false end
  return s.air ~= "only"
end

local function Dist2(ax, ay, bx, by) return (ax - bx) ^ 2 + (ay - by) ^ 2 end

local function Acquire(R, tw, s)
  local best, bestV
  local r2 = s.range * s.range
  local m2 = (s.minRange or 0) ^ 2
  for i = 1, #R.foes do
    local e = R.foes[i]
    if CanHit(s, e) then
      local dd = Dist2(tw.x, tw.y, e.x, e.y)
      if dd <= r2 and dd >= m2 then
        local v
        if tw.target == "strongest" then v = e.hp
        elseif tw.target == "fastest" then v = TD.FoeSpeed(e) * 1000 + e.d
        elseif tw.target == "flying" then v = (e.flying and 1e6 or 0) + e.d
        else v = e.d end
        if not bestV or v > bestV then best, bestV = e, v end
      end
    end
  end
  return best
end

local function Shoot(R, tw, s, e, extra)
  local sh = {x = tw.x, y = tw.y - 0.3, target = e, tx = e.x, ty = e.y, speed = s.speed or 12, dmg = s.dmg,
    kind = s.kind, splash = s.splash, slow = s.slow, slowT = s.slowT, missile = s.missile, airMul = s.airMul,
    bounce = extra and 0 or (s.bounce or 0), age = 0, from = tw}
  sh.ox, sh.oy = sh.x, sh.y
  R.shots[#R.shots + 1] = sh
  return sh
end

local function Attack(R, tw, s, e)
  tw.dir = Dir(e.x - tw.x, e.y - tw.y)
  tw.atkT = 0
  local k = s.kind
  if k == "shot" or k == "slow" or k == "splash" then
    local sh = Shoot(R, tw, s, e)
    if k == "splash" then sh.speed = s.missile == "missile-catapult-rock" and 7 or 9 end
  elseif k == "pierce" then
    -- the bolt flies the full range through everything on its line
    local dx, dy = e.x - tw.x, e.y - tw.y
    local len = sqrt(dx * dx + dy * dy)
    if len < 1e-6 then return end
    dx, dy = dx / len, dy / len
    for i = 1, #R.foes do
      local f = R.foes[i]
      if CanHit(s, f) then
        local px, py = f.x - tw.x, f.y - tw.y
        local along = px * dx + py * dy
        if along >= 0 and along <= s.range + 0.5 and abs(px * dy - py * dx) <= 0.45 then TD.Damage(R, f, s.dmg) end
      end
    end
    local sh = {x = tw.x, y = tw.y, tx = tw.x + dx * s.range, ty = tw.y + dy * s.range, speed = 16, dmg = 0, kind = "visual",
      missile = s.missile, age = 0}
    sh.ox, sh.oy = sh.x, sh.y
    R.shots[#R.shots + 1] = sh
  elseif k == "melee" then
    tw.hits = tw.hits + 1
    if s.arc then
      local r2 = s.range * s.range
      for i = 1, #R.foes do
        local f = R.foes[i]
        if CanHit(s, f) and Dist2(tw.x, tw.y, f.x, f.y) <= r2 then TD.Damage(R, f, s.dmg) end
      end
    else
      if s.stunEvery and tw.hits % s.stunEvery == 0 then
        e.stunned = max(e.stunned or 0, s.stun)
        e.stunCount = (e.stunCount or 0) + 1
      end
      TD.Damage(R, e, s.dmg)
    end
    R.fx[#R.fx + 1] = {kind = "swing", x = tw.x, y = tw.y, ang = math.atan2(e.y - tw.y, e.x - tw.x), r = s.range, t = 0,
      life = 0.25, cell = s.arc and 1 or 0}
  elseif k == "decay" then
    R.pools[#R.pools + 1] = {x = e.x, y = e.y, r = s.pool, dps = s.dmg, t = 0, life = s.poolT, missile = s.missile}
  end
end

local function HitShot(R, sh)
  local e = sh.target
  if sh.kind == "splash" then
    local r2 = (sh.splash or 1) ^ 2
    for i = 1, #R.foes do
      local f = R.foes[i]
      if not f.dead and not f.flying and Dist2(sh.tx, sh.ty, f.x, f.y) <= r2 then TD.Damage(R, f, sh.dmg) end
    end
    R.fx[#R.fx + 1] = {kind = "boom", missile = sh.missile == "missile-catapult-rock" and "missile-explosion" or "missile-cannon-explosion",
      x = sh.tx, y = sh.ty, t = 0, life = 0.5}
    return
  end
  if not e or e.dead then return end
  local dmg = sh.dmg * ((e.flying and sh.airMul) or 1)
  TD.Damage(R, e, dmg)
  if sh.slow and not e.dead then
    e.slow = max((e.slowT or 0) > 0 and e.slow or 0, sh.slow)
    e.slowT = max(e.slowT or 0, sh.slowT or 2)
  end
  if (sh.bounce or 0) > 0 then
    -- the axe flies on to the nearest other foe
    local best, bd = nil, 4
    for i = 1, #R.foes do
      local f = R.foes[i]
      if f ~= e and not f.dead then
        local dd = Dist2(e.x, e.y, f.x, f.y)
        if dd < bd then best, bd = f, dd end
      end
    end
    if best then
      local nb = {x = e.x, y = e.y, target = best, tx = best.x, ty = best.y, speed = sh.speed, dmg = sh.dmg, kind = "shot",
        missile = sh.missile, bounce = sh.bounce - 1, age = 0}
      nb.ox, nb.oy = nb.x, nb.y
      R.shots[#R.shots + 1] = nb
    end
  end
end

---------------------------------------------------------------------------
-- the step
---------------------------------------------------------------------------
local function Step(R, dt)
  R.t = R.t + dt
  -- the wave clock
  if R.wave < TD.LAST_WAVE then
    R.timer = R.timer - dt
    if R.timer <= 0 then StartWave(R); if R.pending then return end end
  end
  -- spawning
  for i = #R.queue, 1, -1 do
    local q = R.queue[i]
    while q.left > 0 and R.t >= q.next do
      TD.AddFoe(R, q.g, q.wave)
      q.left = q.left - 1
      q.next = q.next + q.g.gap
    end
    if q.left <= 0 then table.remove(R.queue, i) end
  end
  -- foes walk
  local L = LENGTH
  for i = 1, #R.foes do
    local e = R.foes[i]
    if not e.dead then
      if (e.stunned or 0) > 0 then e.stunned = e.stunned - dt end
      if (e.slowT or 0) > 0 then e.slowT = e.slowT - dt end
      if e.flash then e.flash = e.flash - dt; if e.flash <= 0 then e.flash = nil end end
      local sp = TD.FoeSpeed(e)
      e.moving = sp > 0
      if sp > 0 then e.animT = e.animT + dt end
      e.d = e.d + sp * dt
      TD.PlaceFoe(e)
      if e.d >= L then Leak(R, e) end
      if e.heldBy then
        local a = e.heldBy
        a.hp = a.hp - e.dps * dt
        e.atkT = (e.atkT or 0) + dt
        if a.hp <= 0 then a.dead, a.respawn = true, 8; Release(e) end
      end
    end
  end
  if R.lives <= 0 then R.over = "defeat"; return end
  -- footmen
  for i = 1, #R.allies do
    local a = R.allies[i]
    if a.dead then
      a.respawn = a.respawn - dt
      if a.respawn <= 0 then a.dead, a.hp = nil, a.maxhp end
    else
      if not a.engaged then
        for j = 1, #R.foes do
          local e = R.foes[j]
          if not e.dead and not e.flying and not e.heldBy and abs(e.d - a.d) < 0.35 then
            a.engaged, e.heldBy = e, a
            break
          end
        end
      end
      local e = a.engaged
      if e then
        if e.dead then a.engaged = nil
        else
          a.cd = a.cd - dt
          a.atkT = (a.atkT or 0) + dt
          if a.cd <= 0 then a.cd = 1; a.atkT = 0; TD.Damage(R, e, a.dmg) end
        end
      end
    end
  end
  -- towers
  for _, tw in ipairs(R.towers) do
    tw.cd = tw.cd - dt
    if tw.atkT then tw.atkT = tw.atkT + dt; if tw.atkT > 0.6 then tw.atkT = nil end end
    if tw.cd <= 0 then
      local s = TD.TowerStats(tw)
      if s.kind ~= "blockers" then
        local e = Acquire(R, tw, s)
        if e then
          Attack(R, tw, s, e)
          tw.cd = 1 / s.rate
        end
      else
        tw.cd = 1e9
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
      if sh.kind ~= "visual" then HitShot(R, sh) end
      table.remove(R.shots, i)
    else
      sh.x, sh.y = sh.x + dx / dist * step, sh.y + dy / dist * step
    end
  end
  -- death and decay pools
  for i = #R.pools, 1, -1 do
    local p = R.pools[i]
    p.t = p.t + dt
    local r2 = p.r * p.r
    for j = 1, #R.foes do
      local e = R.foes[j]
      if not e.dead and not e.flying and Dist2(p.x, p.y, e.x, e.y) <= r2 then TD.Damage(R, e, p.dps * dt, true) end
    end
    if p.t >= p.life then table.remove(R.pools, i) end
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
  if R.wave >= TD.LAST_WAVE and not R.alive[TD.LAST_WAVE] and #R.foes == 0 and #R.queue == 0 then R.over = "victory" end
end

function TD.Tick(R, dt)
  if R.over or R.pending or R.paused then return end
  local sp = R.speed or 1
  R.acc = min(R.acc + dt * sp, TD.STEP * TD.MAXSTEPS * sp)
  local n = 0
  while R.acc >= TD.STEP - 1e-9 and n < TD.MAXSTEPS * sp do
    R.acc = R.acc - TD.STEP
    n = n + 1
    Step(R, TD.STEP)
    if R.over or R.pending then R.acc = 0; break end
  end
  if R.acc < 0 then R.acc = 0 end
end
