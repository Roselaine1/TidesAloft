-- TidesAloft Survivors: the wider arsenal. New skills (Warcraft II spells and engines),
-- evolutions (a maxed skill plus the right passive), legendary item effects and allies.
local ADDON, ns = ...
local S = ns.SURV
local R_ = ns.R
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, atan2, PI = math.cos, math.sin, math.atan2, math.pi

local K = S.SKILLS
local function Dmg(R, base) return base * R.dmgMul end
local function Spell(R, base) return base * R.dmgMul * (S.SpellMul and S.SpellMul(R) or 1) end
local function Sfx(name, loud) if S.Sfx then S.Sfx(name, loud) end end
local function Face(R, t) local h = R.hero; h.atkDir = S.Facing(t.x - h.x, t.y - h.y, h.dir); h.atkT = 0 end

---------------------------------------------------------------------------
-- allies: skeletons, footmen, sappers. They walk to the nearest foe and hit it;
-- a sapper (bomb) blows up instead. They don't take damage and leave when life runs out.
---------------------------------------------------------------------------
function S.AddAlly(R, unitKey, life, opts)
  local h = R.hero
  local a = random() * 2 * PI
  local x, y = h.x + cos(a), h.y + sin(a)
  local al = {x = x, y = y, ox = x, oy = y, dir = 4, animT = 0, life = life, hitCD = 0.5, u = R_.units[unitKey],
              kind = (opts and opts.kind) or "ally", ally = true, src = R.src}
  if opts then for k, v in pairs(opts) do al[k] = v end end
  R.allies[#R.allies + 1] = al
  if R.spec then
    S.SpecAlly(R, al)
    -- the pet fork: more allies answer each call
    if R.spec.pets and not al.extra and not al.guard and not al.bomb then
      for _ = 1, S.SpecAllyCount(R) do
        local o = {extra = true}
        if opts then for k, v in pairs(opts) do o[k] = o[k] == nil and v or o[k] end end
        S.AddAlly(R, unitKey, life, o)
      end
    end
  end
  return al
end

function S.RaiseSkeleton(R, src)
  local h = R.hero
  local al = S.AddAlly(R, "unit-skeleton", 15, {kind = "skeleton", src = src})
  S.AddFx(R, {kind = "boom", x = al.x, y = al.y, life = 0.6, missile = "missile-death-and-decay"})
  return al
end

-- a sapper reached its foe: the blast
function S.AllyBlast(R, a)
  S.ForNear(R, a.x, a.y, a.radius or 1.8, function(e) S.Hurt(R, e, a.bomb, a.src) end)
  S.AddFx(R, {kind = "boom", x = a.x, y = a.y, life = 0.6, missile = "missile-explosion"})
  Sfx("explosion")
  a.life = 0
end

---------------------------------------------------------------------------
-- new skills
---------------------------------------------------------------------------
-- Gryphon Hammer: a storm hammer that bounces along the line of foes
K.hammer.cd = function(l) return 1.4 - 0.06 * (l - 1) end
K.hammer.info = function(l) return ("%d damage, bounces %d times"):format(18 + 5 * (l - 1), 2 + floor(l / 3)) end
K.hammer.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  Face(R, t)
  for i = 1, 1 + (R.projBonus or 0) do
    local ox = (i - 1) * 0.6
    S.ShootAt(R, t.x + ox, t.y - ox, 10, {dmg = Dmg(R, 18 + 5 * (l - 1)), bounce = 2 + floor(l / 3), life = 2.0,
                                            missile = "missile-griffon-hammer", radius = 0.35})
  end
  Sfx("catapult-ballista attack")
end

-- Dragon Breath: a cone of fire toward the nearest foe
local function Cone(R, range, half, dmg, missile)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, range + 1)
  if not t then return false end
  Face(R, t)
  local ang = atan2(t.y - h.y, t.x - h.x)
  S.ForNear(R, h.x, h.y, range, function(e, dx, dy)
    local a = atan2(e.y - h.y, e.x - h.x) - ang
    while a > PI do a = a - 2 * PI end
    while a < -PI do a = a + 2 * PI end
    if math.abs(a) <= half then S.Hurt(R, e, dmg) end
  end)
  for k = 1, 3 do
    local d = range * k / 3.5
    S.AddFx(R, {kind = "boom", x = h.x + cos(ang) * d, y = h.y + sin(ang) * d, life = 0.4, missile = missile or "missile-dragon-breath"})
  end
  Sfx("fireball throw")
end
K.breath.cd = function(l) return 2.0 - 0.08 * (l - 1) end
K.breath.info = function(l) return ("%d damage in a %.1f-tile cone"):format(16 + 5 * (l - 1), 3.5 + 0.15 * l) end
K.breath.fire = function(R, l)
  return Cone(R, (3.5 + 0.15 * l) * (R.areaMul or 1), 0.6, Dmg(R, 16 + 5 * (l - 1)))
end

-- Ballista Bolt: slow to load, pierces everything
K.bolt.cd = function(l) return 3.5 - 0.15 * (l - 1) end
K.bolt.info = function(l) return ("%d damage, pierces every foe"):format(50 + 14 * (l - 1)) end
K.bolt.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 12)
  if not t then return false end
  Face(R, t)
  for i = 1, 1 + (R.projBonus or 0) do
    S.ShootAt(R, t.x + (i - 1) * 0.8, t.y + (i - 1) * 0.8, 14, {dmg = Dmg(R, 50 + 14 * (l - 1)), pierce = 99, life = 1.2,
                                                                 missile = "missile-ballista-bolt", radius = 0.45})
  end
  Sfx("catapult-ballista attack", true)
end

-- Runes: marked circles (blue: yours) that burst a moment later
K.runes.cd = function(l) return 3.0 - 0.12 * (l - 1) end
K.runes.info = function(l) return ("%d runes, %d damage each"):format(2 + floor(l / 3), 30 + 8 * (l - 1)) end
local function LayRunes(R, n, dmg, spread)
  local h = R.hero
  local pool = S.NearestN(R, h.x, h.y, 7, 8)
  for i = 1, n do
    local t = pool[i] or pool[1]
    local x, y
    if t then x, y = t.x, t.y else local a = random() * 2 * PI; x, y = h.x + cos(a) * 2, h.y + sin(a) * 2 end
    S.Danger(R, x + (random() - 0.5) * spread, y + (random() - 0.5) * spread, 1.3 * (R.areaMul or 1), 0.9, 0, dmg, "rune")
  end
end
K.runes.fire = function(R, l)
  LayRunes(R, 2 + floor(l / 3), Spell(R, 30 + 8 * (l - 1)), 1)
  Sfx("holy vision")
end

-- Flame Shield: fire circling the hero
local function FlameRing(R, n, radius, dmg)
  local h = R.hero
  R.flameA = (R.flameA or 0) + 0.9
  for i = 1, n do
    local a = R.flameA + i * 2 * PI / n
    local x, y = h.x + cos(a) * radius, h.y + sin(a) * radius
    S.ForNear(R, x, y, 0.8, function(e) S.Hurt(R, e, dmg) end)
    S.AddFx(R, {kind = "boom", x = x, y = y, life = 0.3, missile = "missile-flame-shield"})
  end
end
K.flameshield.cd = function(l) return 0.3 end
K.flameshield.info = function(l) return ("%d flames, %d damage each pass"):format(2 + floor(l / 3), 6 + 2 * (l - 1)) end
K.flameshield.fire = function(R, l) FlameRing(R, 2 + floor(l / 3), 1.8 * (R.areaMul or 1), Spell(R, 6 + 2 * (l - 1))) end

-- Polymorph: the toughest nearby foe (not an elite or boss) becomes a critter
-- Warcraft II keeps one critter sprite per tileset; the arena is a summer field
local critterUnit
function S.Critter()
  if not critterUnit then
    local u = R_.units["unit-critter"]
    if not u then return nil end
    critterUnit = setmetatable({file = (u.files and (u.files.summer or select(2, next(u.files)))) or u.file}, {__index = u})
  end
  return critterUnit
end
-- the critter keeps its experience; it wanders, slow and harmless, until something kills it
K.polymorph.cd = function(l) return 4 - 0.25 * (l - 1) end
K.polymorph.info = function(l) local n = 1 + floor(l / 3); return ("%d foe%s into critters"):format(n, n > 1 and "s" or "") end
K.polymorph.fire = function(R, l)
  local h = R.hero
  local pool = S.NearestN(R, h.x, h.y, 9, 16)
  table.sort(pool, function(a, b) return a.maxhp > b.maxhp end)
  local done, want = 0, 1 + floor(l / 3)
  local critter = S.Critter()
  for _, e in ipairs(pool) do
    if done >= want then break end
    if not e.elite and not e.boss and not e.dead and not e.harmless then
      S.AddFx(R, {kind = "boom", x = e.x, y = e.y, life = 0.6, missile = "missile-normal-spell"})
      e.harmless = true
      e.u, e.hp, e.maxhp = critter or e.u, 1, 1
      e.ranged, e.charge, e.slamCD, e.stun = nil, nil, 1e9, nil
      e.speed = e.speed * 0.4
      done = done + 1
    end
  end
  if done == 0 then return false end
  Sfx("invisibility")
end

-- Goblin Sappers: little bombers
K.sappers.cd = function(l) return 4 - 0.2 * (l - 1) end
K.sappers.info = function(l) return ("%d sapper%s, %d damage blasts"):format(1 + floor(l / 4), l >= 4 and "s" or "", 40 + 10 * (l - 1)) end
K.sappers.fire = function(R, l)
  if not S.Nearest(R, R.hero.x, R.hero.y, 10) then return false end
  for _ = 1, 1 + floor(l / 4) do
    S.AddAlly(R, "unit-goblin-sappers", 6, {kind = "sapper", bomb = Dmg(R, 40 + 10 * (l - 1)), radius = 1.8 * (R.areaMul or 1), speed = 3.2})
  end
end

-- Holy Light: heal and sear
K.holylight.cd = function(l) return 5 - 0.25 * (l - 1) end
K.holylight.info = function(l) return ("Heals %d, %d damage around you"):format(6 + 2 * l, 20 + 6 * (l - 1)) end
K.holylight.fire = function(R, l)
  local h = R.hero
  S.Heal(R, 6 + 2 * l)
  local dmg = Spell(R, 20 + 6 * (l - 1))
  S.ForNear(R, h.x, h.y, 2.5 * (R.areaMul or 1), function(e) S.Hurt(R, e, e.kind == "skeleton" and dmg * 2 or dmg) end)
  S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.6, missile = "missile-heal-effect"})
  for k = 0, 5 do
    local a = k / 6 * 2 * PI
    S.AddFx(R, {kind = "boom", x = h.x + cos(a) * 1.8, y = h.y + sin(a) * 1.8, life = 0.4, missile = "missile-exorcism"})
  end
  Sfx("holy vision")
end

-- Slow: an aura; foes inside move slower and wither (MoveEnemies reads R.slowR / R.slowMul)
K.slow.cd = function(l) return 0.5 end
K.slow.info = function(l) return ("%.1f-tile aura, foes %d%% slower"):format(2.5 + 0.25 * l, floor((0.25 + 0.02 * l) * 100)) end
K.slow.fire = function(R, l)
  local h = R.hero
  R.slowR, R.slowMul = (2.5 + 0.25 * l) * (R.areaMul or 1), 0.75 - 0.02 * l
  local dmg = Spell(R, 3 + (l - 1))
  S.ForNear(R, h.x, h.y, R.slowR, function(e) S.Hurt(R, e, dmg) end)
end

---------------------------------------------------------------------------
-- evolutions: each fires its base skill as if far past its top level, faster, more of it
---------------------------------------------------------------------------
S.EVOLVED = {}
for _, ev in ipairs(S.EVOLUTIONS) do
  local base = K[ev.from]
  local sk = {name = ev.name, icon = ev.icon, max = S.EVO_RANKS or 5, desc = ev.desc, evolved = true, from = ev.from, spell = base.spell}
  K[ev.to] = sk
  S.EVOLVED[ev.to] = ev
  local times = ({axestorm = 2, firestorm = 3, soulharvest = 2, volley = 2, stormhammer = 2, runefield = 2, maelstrom = 2})[ev.to] or 1
  sk.cd = function() return base.cd(base.max) * 0.6 end
  sk.info = function() return "Evolved " .. base.name .. ": " .. base.info(base.max + 4) .. (times > 1 and (", x" .. times) or "") end
  sk.fire = function(R)
    local any = false
    for _ = 1, times do if base.fire(R, base.max + 4) ~= false then any = true end end
    if not any then return false end
  end
end
-- a few evolutions do something their base can't
K.inferno.fire = function(R)
  return Cone(R, 5.5 * (R.areaMul or 1), 0.9, Dmg(R, 90), "missile-big-fire")
end
K.ringoffire.fire = function(R) FlameRing(R, 6, 2.2 * (R.areaMul or 1), Spell(R, 26)) end
K.ringoffire.cd = function() return 0.25 end

-- how hard an evolution hits: stats, or the floor for this point in the run if that's higher
-- (a build that's behind is caught up), and more a rank (S.EVO_RANK)
local function Floor(t)
  local F = S.EVO_FLOOR
  if t <= F[1][1] then return F[1][2] end
  for i = 2, #F do
    if t <= F[i][1] then
      local a, b = F[i - 1], F[i]
      return a[2] + (b[2] - a[2]) * (t - a[1]) / (b[1] - a[1])
    end
  end
  return F[#F][2]
end
S.EvoFloor = Floor
function S.EvoMul(R, id)
  local rank = R.skills[id] or 1
  return max(R.dmgMul or 1, Floor(R.pace or R.t or 0)) * (1 + (S.EVO_RANK or 0.2) * (rank - 1))
end
-- every evolution fires with that multiplier in place of the run's own; each rank
-- also fires sooner, and the card says what the rank gives
local function RankText(r)
  if r <= 1 then return "" end
  return ("Rank %d: +%d%% damage, fires %d%% faster. "):format(r, floor((S.EVO_RANK or 0.12) * (r - 1) * 100 + 0.5),
    floor((S.EVO_HASTE or 0.07) * (r - 1) * 100 + 0.5))
end
for _, ev in ipairs(S.EVOLUTIONS) do
  local sk = K[ev.to]
  local cd, info = sk.cd, sk.info
  sk.cd = function(l) return cd(l) * (1 - (S.EVO_HASTE or 0.07) * ((l or 1) - 1)) end
  sk.info = function(l) return RankText(l or 1) .. info(l) end
  local fire = sk.fire
  sk.fire = function(R, l)
    local own = R.dmgMul
    R.dmgMul = S.EvoMul(R, ev.to)
    local ok, res = pcall(fire, R, l)
    R.dmgMul = own
    if not ok then error(res, 0) end
    return res
  end
end

-- the level-up card for an evolution, when one is ready (Sim's MakeOffer asks)
function S.EvolutionOffers(R)
  local out = {}
  for _, ev in ipairs(S.EVOLUTIONS) do
    local lv = R.skills[ev.from]
    local open = R.round and R.round >= 3 or (not R.round and (R.level or 1) >= (S.EVO_LEVEL or 1))
    if lv and lv >= K[ev.from].max and R.passives[ev.passive] and not R.skills[ev.to] and open then
      out[#out + 1] = {type = "evolve", id = ev.to, from = ev.from, level = 1}
    end
  end
  return out
end

---------------------------------------------------------------------------
-- legendary item effects (Items.lua rolls them; NewRun fills R.uniq)
---------------------------------------------------------------------------
function S.ArsenalTick(R, dt)
  local U = R.uniq
  if not U then return end
  local h = R.hero
  if U.gyro then
    R.gyroT = (R.gyroT or 0) - dt
    if R.gyroT <= 0 then
      R.gyroT = 1.0
      local a = R.t * 2
      local gx, gy = h.x + cos(a) * 1.5, h.y + sin(a) * 1.5
      local t = S.Nearest(R, gx, gy, 8)
      if t then
        S.Shot(R, {x = gx, y = gy, vx = (t.x - gx), vy = (t.y - gy), dmg = Dmg(R, 12 + 2 * R.level), life = 1.0,
                   missile = "missile-small-cannon", radius = 0.3, src = "item:gyro"})
        local s = R.shots[#R.shots]
        local d = sqrt(s.vx * s.vx + s.vy * s.vy)
        if d > 0 then s.vx, s.vy = s.vx / d * 10, s.vy / d * 10 end
      end
    end
  end
  if U.flamecloak then
    R.cloakT = (R.cloakT or 0) - dt
    if R.cloakT <= 0 then
      R.cloakT = 0.3
      R.src = "item:flamecloak"
      FlameRing(R, 3, 1.6, Spell(R, 8 + R.level * 0.5))
      R.src = nil
    end
  end
  if U.sargeras then
    R.rainT = (R.rainT or 5) - dt
    if R.rainT <= 0 then
      local t = S.Nearest(R, h.x, h.y, 9)
      if t then
        R.rainT = 5
        S.Danger(R, t.x, t.y, 1.8 * (R.areaMul or 1), 0.6, 0, Spell(R, 30 + 4 * R.level), "rain").src = "item:sargeras"
      else R.rainT = 0.5 end
    end
  end
  if U.dalaran then
    R.mantleT = (R.mantleT or 12) - dt
    if R.mantleT <= 0 then
      R.mantleT = 12
      local r = 3 * (R.areaMul or 1)
      local fd = Spell(R, 10 + R.level)
      S.ForNear(R, h.x, h.y, r, function(o)
        if not o.boss then o.stun = max(o.stun or 0, 2) end
        S.Hurt(R, o, fd, "item:dalaran")
      end)
      S.Wave(R, h.x, h.y, r, 0.5, {0.55, 0.8, 1})
      Sfx("blizzard")
    end
  end
  if U.unholy then
    R.unholyT = (R.unholyT or 20) - dt
    if R.unholyT <= 0 then
      R.unholyT = 20
      h.safe = max(h.safe or 0, R.t + 2)
      S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.8, missile = "missile-normal-spell"})
      Sfx("invisibility")
    end
  end
end

-- every hit on a foe: Doomhammer counts to 10, the Eye of Kilrogg marks elites
function S.ArsenalHit(R, e, dmg)
  local U = R.uniq
  if not U then return dmg end
  if U.kilrogg and (e.elite or e.boss) then dmg = dmg * 1.25 end
  if U.doomhammer and not R.inQuake then
    R.hitN = (R.hitN or 0) + 1
    if R.hitN >= 10 then
      R.hitN = 0
      R.inQuake = true
      local qd = Dmg(R, 30 + 4 * R.level)
      S.ForNear(R, e.x, e.y, 2.2 * (R.areaMul or 1), function(o) S.Hurt(R, o, qd, "item:doomhammer") end)
      S.Wave(R, e.x, e.y, 2.2 * (R.areaMul or 1), 0.45, {0.9, 0.75, 0.5})
      for k = 0, 5 do
        local a = k / 6 * 2 * PI
        S.AddFx(R, {kind = "boom", x = e.x + cos(a) * 1.2, y = e.y + sin(a) * 1.2, life = 0.45, missile = "missile-impact"})
      end
      R.inQuake = nil
    end
  end
  return dmg
end

-- a foe died: Gul'dan's Skull raises the dead
function S.ArsenalKill(R, e)
  if R.uniq and R.uniq.guldan and random() < 1 / 12 then S.RaiseSkeleton(R, "item:guldan") end
end

-- the hero dashed from (x, y): the Dwarven Demolition Charge stays behind
function S.ArsenalDash(R, x, y)
  if R.uniq and R.uniq.charge then
    S.Danger(R, x, y, 2.0 * (R.areaMul or 1), 0.8, 0, Dmg(R, 40 + 4 * R.level), "charge").src = "item:charge"
  end
end
