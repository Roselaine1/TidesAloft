-- TidesAloft Survivors: what each skill does (cooldown and effect by level 1..8)
local ADDON, ns = ...
local S = ns.SURV
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, atan2, PI = math.cos, math.sin, math.atan2, math.pi

local DIRV = {{0, -1}, {0.7071, -0.7071}, {1, 0}, {0.7071, 0.7071}, {0, 1}, {-0.7071, 0.7071}, {-1, 0}, {-0.7071, -0.7071}}

-- the few nearest enemies, nearest first (small n; linear insert)
local function NearestN(R, x, y, r, n)
  local list, ds = {}, {}
  S.ForNear(R, x, y, r, function(e, dx, dy, d2)
    local i = #list + 1
    while i > 1 and ds[i - 1] > d2 do list[i], ds[i] = list[i - 1], ds[i - 1]; i = i - 1 end
    list[i], ds[i] = e, d2
    if #list > n then list[#list], ds[#ds] = nil, nil end
  end)
  return list
end
S.NearestN = NearestN

-- what a melee hit covers, drawn for a moment (ui_survivors: "swing" = a crescent or the lance
-- streak, rotated toward ang; "wave" = a ring growing to r)
--   cell 0/1/2: crescent +-70 / +-90 / +-100 degrees; 3: full circle; 4: lance; 5: ring
function S.Swing(R, x, y, ang, r, cell, life, color)
  S.AddFx(R, {kind = "swing", x = x, y = y, ang = ang, r = r, cell = cell, life = life or 0.22, color = color})
end
function S.Wave(R, x, y, r, life, color)
  S.AddFx(R, {kind = "wave", x = x, y = y, r = r, life = life or 0.4, color = color})
end

local function Dmg(R, base) return base * R.dmgMul end
local function Spell(R, base) return base * R.dmgMul * (S.SpellMul and S.SpellMul(R) or 1) end
local function Sfx(name, loud) if S.Sfx then S.Sfx(name, loud) end end

local K = S.SKILLS

-- Sword: slash the foes in front (arc widens at 4, full circle at 8)
K.sword.cd = function(l) return 1.15 - 0.06 * (l - 1) end
K.sword.info = function(l) return ("%d damage, reach %.1f"):format(22 + 6 * (l - 1), 1.8 + 0.1 * l) end
K.sword.fire = function(R, l)
  local h = R.hero
  local reach = (1.8 + 0.1 * l) * (R.areaMul or 1)
  local target = S.Nearest(R, h.x, h.y, reach + 0.6)
  if not target then return false end
  local fx, fy = target.x - h.x, target.y - h.y
  local fd = max(0.01, sqrt(fx * fx + fy * fy))
  fx, fy = fx / fd, fy / fd
  h.atkDir = S.Facing(fx, fy, h.dir)   -- he swings toward the foe, then turns back to where he walks
  if not h.moving then h.dir = h.atkDir end
  local cosArc = l >= 8 and -1.01 or (l >= 4 and 0 or 0.35)
  local dmg = Dmg(R, 22 + 6 * (l - 1))
  S.ForNear(R, h.x, h.y, reach + 0.4, function(e, dx, dy, d2)
    local d = sqrt(d2)
    if d < 0.3 or (dx * fx + dy * fy) / d >= cosArc then S.Hurt(R, e, dmg) end
  end)
  h.atkT = 0
  Sfx("sword attack", true)
  S.Swing(R, h.x, h.y, math.atan2(fy, fx), reach + 0.3, l >= 8 and 3 or (l >= 4 and 1 or 0), 0.22, {1, 1, 0.85})
end

-- Throwing axes: 1 axe, +1 at levels 4 and 7; each bounces once (twice from 6)
K.axes.cd = function(l) return 1.5 - 0.07 * (l - 1) end
K.axes.info = function(l) return ("%d axe%s, %d damage"):format(1 + floor(l / 4) + (l >= 7 and 1 or 0) - (l >= 8 and 1 or 0), l >= 4 and "s" or "", 14 + 5 * (l - 1)) end
K.axes.fire = function(R, l)
  local h = R.hero
  local n = 1 + (l >= 4 and 1 or 0) + (l >= 7 and 1 or 0) + (R.projBonus or 0)
  local targets = NearestN(R, h.x, h.y, 9, n)
  if #targets == 0 then return false end
  for i = 1, n do
    local t = targets[(i - 1) % #targets + 1]
    if i == 1 then h.atkDir = S.Facing(t.x - h.x, t.y - h.y, h.dir) end
    local rico = R.H.passive == "ricochet"
    S.ShootAt(R, t.x, t.y, 8, {dmg = Dmg(R, 14 + 5 * (l - 1)), bounce = (l >= 6 and 2 or 1) + (rico and 1 or 0), life = 1.6,
                               missile = "missile-axe", radius = 0.3, ricochet = rico})
  end
  h.atkT = 0
  Sfx("axe throw", true)
end

-- Arrows: the nearest foes; +1 arrow at 3 and 6; pierce one at 5
K.arrows.cd = function(l) return 0.95 - 0.045 * (l - 1) end
K.arrows.info = function(l) return ("%d arrow%s, %d damage"):format(1 + (l >= 3 and 1 or 0) + (l >= 6 and 1 or 0), l >= 3 and "s" or "", 10 + 4 * (l - 1)) end
K.arrows.fire = function(R, l)
  local h = R.hero
  local n = 1 + (l >= 3 and 1 or 0) + (l >= 6 and 1 or 0) + (R.projBonus or 0)
  if R.H.passive == "eagleeye" then n = n + (R.level >= 5 and 1 or 0) + (R.level >= 10 and 1 or 0) end
  local targets = NearestN(R, h.x, h.y, 10, n)
  if #targets == 0 then return false end
  for i = 1, n do
    local t = targets[(i - 1) % #targets + 1]
    S.ShootAt(R, t.x, t.y, 12, {dmg = Dmg(R, 10 + 4 * (l - 1)), pierce = l >= 5 and 1 or 0, life = 1.0,
                                missile = "missile-arrow", radius = 0.25, kind = "arrow"})
  end
  Sfx("bow throw", true)
end

-- Fireball: bursts on the first foe it meets; a second fireball from level 6
K.fireball.cd = function(l) return 2.5 - 0.12 * (l - 1) end
K.fireball.info = function(l) return ("%d blast damage, %.1f tile burst"):format(40 + 9 * (l - 1), 1.5 + 0.1 * (l - 1)) end
K.fireball.fire = function(R, l)
  local h = R.hero
  local pool = NearestN(R, h.x, h.y, 10, 5)
  if #pool == 0 then return false end
  for i = 1, (l >= 6 and 2 or 1) + (R.projBonus or 0) do
    local t = pool[random(#pool)]
    S.ShootAt(R, t.x, t.y, 7, {dmg = Spell(R, 40 + 9 * (l - 1)), splash = (1.5 + 0.1 * (l - 1)) * (R.areaMul or 1), life = 1.8,
                               burstOnEnd = true, missile = "missile-fireball", radius = 0.3})
  end
  Sfx("fireball throw")
end

-- Death coil: homing, passes through foes
K.deathcoil.cd = function(l) return 2.2 - 0.1 * (l - 1) end
K.deathcoil.info = function(l) return ("%d damage, pierces %d"):format(20 + 6 * (l - 1), 2 + floor(l / 2)) end
K.deathcoil.fire = function(R, l)
  local h = R.hero
  local pool = NearestN(R, h.x, h.y, 11, 3)
  if #pool == 0 then return false end
  local s
  for i = 1, 1 + (R.projBonus or 0) do   -- one coil, plus one per extra projectile, each after its own foe
    local t = pool[(i - 1) % #pool + 1]
    s = S.ShootAt(R, t.x, t.y, 6, {dmg = Spell(R, 20 + 6 * (l - 1)), coil = true, pierce = 2 + floor(l / 2), life = 3,
                                   missile = "missile-death-coil", radius = 0.35, home = t, rehome = true, turn = 5}) or s
  end
  Sfx("death coil")
  return s ~= nil
end

-- Whirlwind: a storm that wanders through the crowd, hurting all it touches
K.whirlwind.cd = function(l) return 6.0 - 0.3 * (l - 1) end
K.whirlwind.info = function(l) return ("%d damage per hit, lasts %.1fs"):format(8 + 3 * (l - 1), 3 + 0.3 * (l - 1)) end
K.whirlwind.fire = function(R, l)
  local h = R.hero
  local a = random() * 2 * PI
  S.Shot(R, {x = h.x + cos(a), y = h.y + sin(a), vx = 0, vy = 0, speed = 2.2, wander = true,
             dmg = Dmg(R, 8 + 3 * (l - 1)), tick = 0.35, radius = (0.9 + 0.08 * l) * (R.areaMul or 1),
             life = 3 + 0.3 * (l - 1), missile = "missile-whirlwind"})
  Sfx("whirlwind")
end

-- Cleave (the grunt's): a wide, heavy swing
K.cleave.cd = function(l) return 1.2 - 0.055 * (l - 1) end
K.cleave.info = function(l) return ("%d damage in a wide arc"):format(30 + 7 * (l - 1)) end
K.cleave.fire = function(R, l)
  local h = R.hero
  local reach = 2.0 * (R.areaMul or 1)
  local target = S.Nearest(R, h.x, h.y, reach + 0.6)
  if not target then return false end
  local fx, fy = target.x - h.x, target.y - h.y
  local fd = max(0.01, sqrt(fx * fx + fy * fy)); fx, fy = fx / fd, fy / fd
  local dmg = Dmg(R, 30 + 7 * (l - 1))
  S.ForNear(R, h.x, h.y, reach + 0.4, function(e, dx, dy, d2)
    local d = sqrt(d2)
    if d < 0.3 or (dx * fx + dy * fy) / d >= -0.17 then S.Hurt(R, e, dmg) end
  end)
  h.atkT, h.atkDir = 0, S.Facing(fx, fy, h.dir)
  if not h.moving then h.dir = h.atkDir end
  S.Swing(R, h.x, h.y, math.atan2(fy, fx), reach + 0.3, 2, 0.26, {1, 0.75, 0.45})
  Sfx("sword attack", true)
end

-- Lance (the knight's): a long thrust that goes through everything in line
K.lance.cd = function(l) return 1.2 - 0.05 * (l - 1) end
K.lance.info = function(l) return ("%d damage, %.1f tiles, pierces"):format(30 + 7 * (l - 1), 3.2) end
K.lance.fire = function(R, l)
  local h = R.hero
  local len = 3.2 * (R.areaMul or 1)
  local target = S.Nearest(R, h.x, h.y, len + 0.6)
  if not target then return false end
  local fx, fy = target.x - h.x, target.y - h.y
  local fd = max(0.01, sqrt(fx * fx + fy * fy)); fx, fy = fx / fd, fy / fd
  local dmg = Dmg(R, 30 + 7 * (l - 1))
  S.ForNear(R, h.x, h.y, len + 0.5, function(e, dx, dy)
    local along = dx * fx + dy * fy
    local across = math.abs(dx * fy - dy * fx)
    if along > -0.3 and along < len + 0.3 and across < 0.65 then S.Hurt(R, e, dmg) end
  end)
  h.atkT, h.atkDir = 0, S.Facing(fx, fy, h.dir)
  if not h.moving then h.dir = h.atkDir end
  S.Swing(R, h.x, h.y, math.atan2(fy, fx), len + 0.3, 4, 0.22, {0.95, 0.95, 1})
  Sfx("sword attack", true)
end

-- Club (the ogre's): slow, huge, knocks foes back
K.club.cd = function(l) return 2.2 - 0.1 * (l - 1) end
K.club.info = function(l) return ("%d damage around you, knocks back"):format(60 + 12 * (l - 1)) end
K.club.fire = function(R, l)
  local h = R.hero
  local rad = 2.2 * (R.areaMul or 1)
  local target = S.Nearest(R, h.x, h.y, rad + 0.4)
  if not target then return false end
  local fx, fy = target.x - h.x, target.y - h.y
  local fd = max(0.01, sqrt(fx * fx + fy * fy)); fx, fy = fx / fd, fy / fd
  local dmg = Dmg(R, 60 + 12 * (l - 1))
  local hit = {}
  S.ForNear(R, h.x, h.y, rad + 0.3, function(e, dx, dy, d2)
    local d = sqrt(d2)
    if d < 0.4 or (dx * fx + dy * fy) / d >= 0 then hit[#hit + 1] = e end
  end)
  for _, e in ipairs(hit) do S.Hurt(R, e, dmg); if not e.dead then S.Knock(R, e, h.x, h.y, 0.7) end end
  h.atkT, h.atkDir = 0, S.Facing(fx, fy, h.dir)
  if not h.moving then h.dir = h.atkDir end
  S.Swing(R, h.x, h.y, math.atan2(fy, fx), rad + 0.3, 1, 0.3, {0.9, 0.75, 0.5})
  S.AddFx(R, {kind = "boom", x = h.x + fx * 1.2, y = h.y + fy * 1.2, life = 0.4, missile = "missile-impact"})
  Sfx("fist", true)
end

-- Chain Lightning: the nearest foe, then jumps to others nearby
K.lightning.cd = function(l) return 1.45 - 0.065 * (l - 1) end
K.lightning.info = function(l) return ("%d damage, jumps to %d more"):format(20 + 7 * (l - 1), 2 + floor(l / 2)) end
K.lightning.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  local hit, dmg = {}, Spell(R, 20 + 7 * (l - 1))
  for _ = 0, 2 + floor(l / 2) + (S.PowerOn and S.PowerOn(R, "lightning") and 3 or 0) do
    hit[t] = true
    S.Hurt(R, t, dmg)
    S.AddFx(R, {kind = "boom", x = t.x, y = t.y, life = 0.3, missile = "missile-lightning"})
    t = S.Nearest(R, t.x, t.y, 5, hit)
    if not t then break end
  end
  Sfx("lightning")
end

-- Blizzard: ice storms over the crowd
K.blizzard.cd = function(l) return 5.0 - 0.25 * (l - 1) end
K.blizzard.info = function(l) return ("%d storms, %d damage each tick"):format(3 + (l >= 4 and 1 or 0) + (l >= 7 and 1 or 0), 10 + 3 * (l - 1)) end
K.blizzard.fire = function(R, l)
  local h = R.hero
  local pool = NearestN(R, h.x, h.y, 9, 8)
  if #pool == 0 then return false end
  for _ = 1, 3 + (l >= 4 and 1 or 0) + (l >= 7 and 1 or 0) do
    local t = pool[random(#pool)]
    S.Shot(R, {x = t.x, y = t.y, vx = 0, vy = 0, dmg = Spell(R, 10 + 3 * (l - 1)), tick = 0.4,
               radius = 1.4 * (R.areaMul or 1), life = 2.5, missile = "missile-blizzard"})
  end
  Sfx("blizzard")
end
