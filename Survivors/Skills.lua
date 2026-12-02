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

local function Dmg(R, base) return base * R.dmgMul end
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
  S.AddFx(R, {kind = "slash", x = h.x + fx * 0.8, y = h.y + fy * 0.8, dir = h.dir, life = 0.25, r = reach, full = l >= 8})
end

-- Throwing axes: 1 axe, +1 at levels 4 and 7; each bounces once (twice from 6)
K.axes.cd = function(l) return 1.5 - 0.07 * (l - 1) end
K.axes.info = function(l) return ("%d axe%s, %d damage"):format(1 + floor(l / 4) + (l >= 7 and 1 or 0) - (l >= 8 and 1 or 0), l >= 4 and "s" or "", 12 + 4 * (l - 1)) end
K.axes.fire = function(R, l)
  local h = R.hero
  local n = 1 + (l >= 4 and 1 or 0) + (l >= 7 and 1 or 0) + (R.projBonus or 0)
  local targets = NearestN(R, h.x, h.y, 9, n)
  if #targets == 0 then return false end
  for i = 1, n do
    local t = targets[(i - 1) % #targets + 1]
    if i == 1 then h.atkDir = S.Facing(t.x - h.x, t.y - h.y, h.dir) end
    S.ShootAt(R, t.x, t.y, 8, {dmg = Dmg(R, 12 + 4 * (l - 1)), bounce = l >= 6 and 2 or 1, life = 1.6,
                               missile = "missile-axe", radius = 0.3})
  end
  h.atkT = 0
  Sfx("axe throw", true)
end

-- Arrows: the nearest foes; +1 arrow at 3 and 6; pierce one at 5
K.arrows.cd = function(l) return 0.95 - 0.045 * (l - 1) end
K.arrows.info = function(l) return ("%d arrow%s, %d damage"):format(1 + (l >= 3 and 1 or 0) + (l >= 6 and 1 or 0), l >= 3 and "s" or "", 9 + 3 * (l - 1)) end
K.arrows.fire = function(R, l)
  local h = R.hero
  local n = 1 + (l >= 3 and 1 or 0) + (l >= 6 and 1 or 0) + (R.projBonus or 0)
  local targets = NearestN(R, h.x, h.y, 10, n)
  if #targets == 0 then return false end
  for i = 1, n do
    local t = targets[(i - 1) % #targets + 1]
    S.ShootAt(R, t.x, t.y, 12, {dmg = Dmg(R, 9 + 3 * (l - 1)), pierce = l >= 5 and 1 or 0, life = 1.0,
                                missile = "missile-arrow", radius = 0.25})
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
  for i = 1, (l >= 6 and 2 or 1) do
    local t = pool[random(#pool)]
    S.ShootAt(R, t.x, t.y, 7, {dmg = Dmg(R, 40 + 9 * (l - 1)), splash = (1.5 + 0.1 * (l - 1)) * (R.areaMul or 1), life = 1.8,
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
  local t = pool[random(#pool)]
  local s = S.ShootAt(R, t.x, t.y, 6, {dmg = Dmg(R, 20 + 6 * (l - 1)), pierce = 2 + floor(l / 2), life = 3,
                                        missile = "missile-death-coil", radius = 0.35, home = t, rehome = true, turn = 5})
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
