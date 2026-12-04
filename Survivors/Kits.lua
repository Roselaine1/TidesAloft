-- TidesAloft Survivors: five more kits (their names and words come from the codex)
local ADDON, ns = ...
local S = ns.SURV
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, atan2, PI = math.cos, math.sin, math.atan2, math.pi
local K, AB = S.SKILLS, S.ABILITIES
local function Sfx(name, loud) if S.Sfx then S.Sfx(name, loud) end end
local function Dmg(R, base) return base * R.dmgMul end
local function Spell(R, base) return base * R.dmgMul * (S.SpellMul and S.SpellMul(R) or 1) end
local function Clamp(v) return max(0.5, min(S.ARENA - 0.5, v)) end

-- the nearest live foe, by a plain scan (works before the grid is built)
local function NearestScan(R, x, y, r, skip)
  local best, bd = nil, r * r
  for _, e in ipairs(R.ents) do
    if not e.dead and not (skip and skip[e]) then
      local d2 = (e.x - x) ^ 2 + (e.y - y) ^ 2
      if d2 < bd then best, bd = e, d2 end
    end
  end
  return best
end
local function Aim(R, tx, ty)
  local h = R.hero
  local dx, dy = (tx or h.x) - h.x, (ty or h.y) - h.y
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then
    local v = S.DIRV and S.DIRV[(h.dir or 4) + 1]
    return v and v[1] or 1, v and v[2] or 0
  end
  return dx / d, dy / d
end
-- distance from (px, py) to the segment a-b, and where along it (0..1)
local function SegDist(px, py, ax, ay, bx, by)
  local vx, vy = bx - ax, by - ay
  local l2 = vx * vx + vy * vy
  local t = l2 > 0 and max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
  local qx, qy = ax + vx * t - px, ay + vy * t - py
  return sqrt(qx * qx + qy * qy), t
end
-- do segments p1-p2 and a-b cross?
local function Crosses(x1, y1, x2, y2, ax, ay, bx, by)
  local function side(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
  local d1, d2 = side(ax, ay, bx, by, x1, y1), side(ax, ay, bx, by, x2, y2)
  local d3, d4 = side(x1, y1, x2, y2, ax, ay), side(x1, y1, x2, y2, bx, by)
  return (d1 > 0) ~= (d2 > 0) and (d3 > 0) ~= (d4 > 0)
end

---------------------------------------------------------------------------
-- x01: totems, elements, a charge every third hit
---------------------------------------------------------------------------
local ELEMENTS = {"fire", "frost", "earth", "air"}
local ELEMENT_FX = {fire = "missile-small-fire", frost = "missile-blizzard", earth = "missile-rune", air = "missile-whirlwind"}
local function Fences(R)
  local T, out = R.totems or {}, {}
  for i = 1, #T do for j = i + 1, #T do
    local a, b = T[i], T[j]
    if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= 64 then out[#out + 1] = {a, b} end
  end end
  return out
end
K.s01.cd = function(l) return 3.2 - 0.15 * (l - 1) end
K.s01.info = function(l) return ("%d totems, %d damage a second"):format(2 + floor(l / 3), 30 + 8 * (l - 1)) end
K.s01.fire = function(R, l)
  local h = R.hero
  R.totems = R.totems or {}
  R.totemA = (R.totemA or 0) + 2.4
  local x, y = Clamp(h.x + cos(R.totemA) * 2.5), Clamp(h.y + sin(R.totemA) * 2.5)
  local T = R.totems
  T[#T + 1] = {x = x, y = y, life = 8, l = l}
  while #T > 2 + floor(l / 3) do table.remove(T, 1) end
  S.AddFx(R, {kind = "boom", x = x, y = y, life = 0.5, missile = "missile-lightning"})
  Sfx("lightning")
end
AB.a01 = {cd = 1.5,
  use = function(R)
    local cur = R.element or "fire"
    for i, el in ipairs(ELEMENTS) do if el == cur then R.element = ELEMENTS[i % 4 + 1] break end end
    for _, t in ipairs(R.totems or {}) do S.AddFx(R, {kind = "boom", x = t.x, y = t.y, life = 0.4, missile = ELEMENT_FX[R.element]}) end
    return true
  end}
local function TotemTick(R, dt)
  local T = R.totems
  if not T or #T == 0 then return end
  for i = #T, 1, -1 do T[i].life = T[i].life - dt; if T[i].life <= 0 then table.remove(T, i) end end
  R.fenceT = (R.fenceT or 0) - dt
  if R.fenceT > 0 then return end
  R.fenceT = 0.5
  local el = R.element or "fire"
  local l = R.skills.s01 or 1
  local dmg = Dmg(R, (30 + 8 * (l - 1)) * 0.5)
  for _, f in ipairs(Fences(R)) do
    local a, b = f[1], f[2]
    for _, e in ipairs(R.ents) do
      if not e.dead and SegDist(e.x, e.y, a.x, a.y, b.x, b.y) < 0.6 then
        S.Hurt(R, e, dmg, "skill:s01")
        if el == "frost" then e.slowT = 1.5
        elseif el == "air" then
          local _, t = SegDist(e.x, e.y, a.x, a.y, b.x, b.y)
          S.Knock(R, e, a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, 1.5)
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- x02: shards that freeze, a wave, frozen foes that burst
---------------------------------------------------------------------------
K.s02.cd = function(l) return 0.9 - 0.05 * (l - 1) end
K.s02.info = function(l) return ("%d damage, %d shard%s"):format(14 + 4 * (l - 1), 1 + floor(l / 4), l >= 4 and "s" or "") end
K.s02.fire = function(R, l)
  local h = R.hero
  local n = 1 + floor(l / 4)
  local shot = false
  local skip = {}
  for _ = 1, n do
    local t = S.Nearest(R, h.x, h.y, 8, skip) or NearestScan(R, h.x, h.y, 8, skip)
    if not t then break end
    skip[t] = true
    S.ShootAt(R, t.x, t.y, 9, {dmg = Spell(R, 14 + 4 * (l - 1)), missile = "missile-blizzard", life = 1.2, src = "s02", radius = 0.3})
    shot = true
  end
  if shot then Sfx("blizzard") end
  return shot
end
AB.a02 = {cd = 9,
  use = function(R, tx, ty)
    local ux, uy = Aim(R, tx, ty)
    R.tide = {ux = ux, uy = uy, t = 0.8, hit = {}}
    local h = R.hero
    for k = 1, 5 do S.AddFx(R, {kind = "boom", x = h.x + ux * k * 1.5, y = h.y + uy * k * 1.5, life = 0.6, missile = "missile-blizzard"}) end
    Sfx("blizzard", true)
    return true
  end}
local function TideTick(R, dt)
  local w = R.tide
  if not w then return end
  local h = R.hero
  local step = 7.5 * dt
  for _, e in ipairs(R.ents) do
    if not e.dead and (w.hit[e] or (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2 <= 100) then
      w.hit[e] = true
      e.x, e.y = Clamp(e.x + w.ux * step), Clamp(e.y + w.uy * step)
      e.ox, e.oy = e.x, e.y
      e.stun = max(e.stun or 0, 0.2)
    end
  end
  w.t = w.t - dt
  if w.t <= 0 then R.tide = nil end
end

---------------------------------------------------------------------------
-- x03: marks that seize, fear, going unseen
---------------------------------------------------------------------------
K.s03.cd = function(l) return 0.8 - 0.04 * (l - 1) end
K.s03.info = function(l) return ("%d damage; marked foes' spirits seize the strongest nearby"):format(16 + 5 * (l - 1)) end
K.s03.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 9) or NearestScan(R, h.x, h.y, 9)
  if not t then return false end
  S.ShootAt(R, t.x, t.y, 11, {dmg = Dmg(R, 16 + 5 * (l - 1)), missile = "missile-arrow", life = 1.1, src = "s03", radius = 0.25})
  h.atkT = 0
  Sfx("bow fire")
  return true
end
AB.a03 = {cd = 10,
  use = function(R)
    local h = R.hero
    for _, e in ipairs(R.ents) do
      if not e.dead and not e.boss and (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2 <= 25 then e.fear = 2.5 end
    end
    S.Wave(R, h.x, h.y, 5, 0.5, {0.6, 0.55, 0.9})
    R.unhurtT = 0; R.veiled = nil
    Sfx("death coil", true)
    return true
  end}
local function Seize(R, dead)
  if R.t < (R.seizeAt or 0) then return end
  local best, bs
  for _, e in ipairs(R.ents) do
    if not e.dead and e ~= dead and not e.boss and (e.x - dead.x) ^ 2 + (e.y - dead.y) ^ 2 <= 36 then
      local sc = e.maxhp + (e.elite and 1e5 or 0)
      if not bs or sc > bs then best, bs = e, sc end
    end
  end
  if not best then return end
  R.seizeAt = R.t + 3
  local al = S.AddAlly(R, best.k.unit, 8, {kind = best.kind, dmg = 10 + 2 * R.level, src = "s03"})
  al.x, al.y, al.ox, al.oy = best.x, best.y, best.x, best.y
  best.dead, best.converted, best.deathT, best.hp = true, true, 0, 0
  if best.ranged then R.nRanged = (R.nRanged or 1) - 1 end
  S.AddFx(R, {kind = "boom", x = best.x, y = best.y, life = 0.6, missile = "missile-death-coil"})
end

---------------------------------------------------------------------------
-- x04: blades that knock missiles back, a pull, less damage in a crowd
---------------------------------------------------------------------------
K.s04.cd = function(l) return 1.0 - 0.05 * (l - 1) end
K.s04.info = function(l) return ("%d damage, reach %.1f; knocks missiles back"):format(26 + 6 * (l - 1), 1.9 + 0.1 * l) end
K.s04.fire = function(R, l)
  local h = R.hero
  local reach = (1.9 + 0.1 * l) * (R.areaMul or 1)
  local turned = false
  for _, s in ipairs(R.shots) do
    if s.foe and (s.x - h.x) ^ 2 + (s.y - h.y) ^ 2 <= (reach + 0.5) ^ 2 then
      s.foe, s.vx, s.vy = nil, -s.vx * 1.4, -s.vy * 1.4
      s.dmg = Dmg(R, max(12, (s.basic or 8) * 1.5) + 4 * l)
      s.hit, s.life, s.radius, s.src, s.pierce = {}, 2, 0.35, "skill:s04", 1
      turned = true
    end
  end
  local target = S.Nearest(R, h.x, h.y, reach + 0.6) or NearestScan(R, h.x, h.y, reach + 0.6)
  if not target and not turned then return false end
  local dmg = Dmg(R, 26 + 6 * (l - 1))
  for _, e in ipairs(R.ents) do
    if not e.dead and (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2 <= (reach + 0.4) ^ 2 then S.Hurt(R, e, dmg) end
  end
  h.atkT = 0
  Sfx("sword attack", true)
  S.Swing(R, h.x, h.y, R.t * 7, reach + 0.3, 3, 0.22, {1, 0.9, 0.6})
  return true
end
AB.a04 = {cd = 10,
  use = function(R)
    local h = R.hero
    for _, e in ipairs(R.ents) do
      local dx, dy = e.x - h.x, e.y - h.y
      local d = sqrt(dx * dx + dy * dy)
      if not e.dead and not e.boss and d <= 6 and d > 1.2 then
        e.x, e.y = h.x + dx / d * 1.2, h.y + dy / d * 1.2
        e.ox, e.oy = e.x, e.y
      end
    end
    R.challengeT = 4
    S.Wave(R, h.x, h.y, 6, 0.5, {1, 0.85, 0.4})
    Sfx("basic human voices ready", true)
    return true
  end}

---------------------------------------------------------------------------
-- x05: souls, spirits, an icy trail
---------------------------------------------------------------------------
K.s05.cd = function(l) return 1.4 - 0.06 * (l - 1) end
K.s05.info = function(l) return ("%d damage; kills feed the blade"):format(40 + 10 * (l - 1)) end
K.s05.fire = function(R, l)
  local h = R.hero
  local reach = 1.7 * (R.areaMul or 1)
  local t = S.Nearest(R, h.x, h.y, reach + 0.6) or NearestScan(R, h.x, h.y, reach + 0.6)
  if not t then return false end
  local fx, fy = t.x - h.x, t.y - h.y
  local fd = max(0.01, sqrt(fx * fx + fy * fy))
  fx, fy = fx / fd, fy / fd
  local dmg = Dmg(R, 40 + 10 * (l - 1))
  for _, e in ipairs(R.ents) do
    local dx, dy = e.x - h.x, e.y - h.y
    local d = sqrt(dx * dx + dy * dy)
    if not e.dead and d <= reach + 0.4 and (d < 0.3 or (dx * fx + dy * fy) / d >= 0) then S.Hurt(R, e, dmg) end
  end
  h.atkT = 0
  Sfx("sword attack", true)
  S.Swing(R, h.x, h.y, atan2(fy, fx), reach + 0.3, 1, 0.25, {0.7, 0.9, 1})
  return true
end
AB.a05 = {cd = 4,
  use = function(R)
    local n = min(20, R.souls or 0)
    if n <= 0 then return false end
    local h = R.hero
    for i = 1, n do
      local a = i / n * 2 * PI
      local tgt = NearestScan(R, h.x, h.y, 12)
      S.Shot(R, {x = h.x, y = h.y, vx = cos(a) * 6, vy = sin(a) * 6, dmg = Spell(R, 30 + 3 * R.level), home = tgt, rehome = true,
                 turn = 5, life = 3, src = "ab:a05", missile = "missile-death-coil", radius = 0.35})
    end
    R.souls = 0
    Sfx("death coil", true)
    return true
  end}
local function IceTick(R, dt)
  local h = R.hero
  R.ice = R.ice or {}
  local I = R.ice
  for i = #I, 1, -1 do I[i].t = I[i].t - dt; if I[i].t <= 0 then table.remove(I, i) end end
  local tx, ty = floor(h.x), floor(h.y)
  if tx ~= R.iceX or ty ~= R.iceY then
    R.iceX, R.iceY = tx, ty
    local found = false
    for _, c in ipairs(I) do if c.x == tx and c.y == ty then c.t = 6; found = true end end
    if not found then I[#I + 1] = {x = tx, y = ty, t = 6} end
  end
end
local function OnIce(R, e)
  local I = R.ice
  if not I or #I == 0 then return false end
  local tx, ty = floor(e.x), floor(e.y)
  for _, c in ipairs(I) do if c.x == tx and c.y == ty then return true end end
  return false
end

---------------------------------------------------------------------------
-- the hooks the sim calls
---------------------------------------------------------------------------
function S.KitTick(R, dt)
  local sk = R.H.skill
  if sk == "s01" then TotemTick(R, dt) end
  if R.tide then TideTick(R, dt) end
  if R.challengeT then R.challengeT = R.challengeT - dt; if R.challengeT <= 0 then R.challengeT = nil end end
  if R.H.passive == "q03" then
    -- four seconds unharmed raise the veil for three; then it takes four more
    if R.veiled then
      R.veilT = (R.veilT or 0) - dt
      if R.veilT <= 0 then R.veiled, R.unhurtT = nil, 0 end
    else
      R.unhurtT = (R.unhurtT or 0) + dt
      if R.unhurtT >= 4 then R.veiled, R.veilT = true, 3 end
    end
  end
  if R.H.passive == "q05" then IceTick(R, dt) end
end
function S.KitRecalc(R) end
function S.KitKill(R, e)
  if R.H.skill == "s05" then R.souls = min(50, (R.souls or 0) + 1) end
  if e.marked and not e.converted then Seize(R, e) end
end
function S.KitHit(R, e, dmg, src)
  if R.kitBusy then return end
  R.kitBusy = true
  local p = R.H.passive
  if src == "s03" then e.marked = true end
  if p == "q02" and e.frozen and src ~= "q02" then
    e.frozen = nil
    local burst = Spell(R, 20 + 4 * R.level)
    for _, o in ipairs(R.ents) do
      if o ~= e and not o.dead and (o.x - e.x) ^ 2 + (o.y - e.y) ^ 2 <= 1.8 * 1.8 then S.Hurt(R, o, burst, "q02") end
    end
    S.AddFx(R, {kind = "boom", x = e.x, y = e.y, life = 0.5, missile = "missile-blizzard"})
  elseif src == "s02" and not e.dead then
    e.chill = (e.chill or 0) + 1
    if e.chill >= 5 then e.chill, e.frozen = 0, 4 end
  end
  if p == "q01" and src ~= "q01" and not e.dead then
    e.static = (e.static or 0) + 1
    if e.static >= 3 then
      e.static = 0
      local zap = Dmg(R, 10 + 2 * R.level)
      for _, o in ipairs(R.ents) do
        if o ~= e and not o.dead and (o.x - e.x) ^ 2 + (o.y - e.y) ^ 2 <= 1.5 * 1.5 then S.Hurt(R, o, zap, "q01") end
      end
      S.AddFx(R, {kind = "boom", x = e.x, y = e.y, life = 0.4, missile = "missile-lightning"})
    end
  end
  R.kitBusy = nil
end
function S.KitHeroHurt(R, dmg)
  local p = R.H.passive
  if p == "q03" then R.unhurtT = 0; R.veiled = nil end
  if p == "q04" then
    local h, n = R.hero, 0
    for _, e in ipairs(R.ents) do if not e.dead and (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2 <= 4 then n = n + 1 end end
    dmg = dmg * (1 - min(0.3, 0.03 * n))
  end
  if R.challengeT then dmg = dmg * 0.5 end
  return dmg
end
-- a frozen foe stands still and does nothing
function S.KitHold(R, e, dt)
  if e.frozen then
    R.frozenSeen = R.t
    e.frozen = e.frozen - dt
    if e.frozen <= 0 then e.frozen = nil else return true end
  end
  return false
end
function S.KitCalm(R, e) return (e.fear and e.fear > 0) or R.veiled end
function S.KitSteer(R, e, mvx, mvy, dx, dy, d, dt)
  if e.slowT then e.slowT = e.slowT - dt; if e.slowT <= 0 then e.slowT = nil end; mvx, mvy = mvx * 0.6, mvy * 0.6 end
  if e.flee then
    local sp = e.speed * 0.7
    if d > 0.001 and d < (e.fleeR or 7) then return -dx / d * sp, -dy / d * sp end
    return 0, 0
  end
  if e.fear and e.fear > 0 then
    e.fear = e.fear - dt
    local sp = e.speed * 1.2
    if d > 0.001 then return -dx / d * sp, -dy / d * sp end
    return mvx, mvy
  elseif R.veiled and not e.boss then
    e.wanderT = (e.wanderT or 0) - dt
    if e.wanderT <= 0 then
      e.wanderT = 0.8 + random() * 0.8
      local a = random() * 2 * PI
      if d < 6 and d > 0.001 then a = atan2(-dy, -dx) + (random() - 0.5) * 2 end
      e.wanderA = a
    end
    return cos(e.wanderA) * e.speed * 0.5, sin(e.wanderA) * e.speed * 0.5
  end
  if R.H.passive == "q05" and OnIce(R, e) then
    return (e.vx or 0) * 0.85 + mvx * 0.15, (e.vy or 0) * 0.85 + mvy * 0.15
  end
  return mvx, mvy
end
-- after a foe moves: earth fences and frozen foes are walls
function S.KitAfterMove(R, e, ex, ey)
  if R.totems and #R.totems > 1 and (R.element or "fire") == "earth" then
    for _, f in ipairs(Fences(R)) do
      local a, b = f[1], f[2]
      if Crosses(ex, ey, e.x, e.y, a.x, a.y, b.x, b.y) or SegDist(e.x, e.y, a.x, a.y, b.x, b.y) < 0.3 then
        e.x, e.y = ex, ey
        break
      end
    end
  end
  if R.frozenSeen and R.t - R.frozenSeen < 0.2 then
    -- (the frozen ones, gathered once a step: a crowd mustn't scan the whole horde for each foe)
    if R.frozenListT ~= R.t then
      R.frozenListT, R.frozenList = R.t, {}
      for _, o in ipairs(R.ents) do if o.frozen and not o.dead then R.frozenList[#R.frozenList + 1] = o end end
    end
    for _, o in ipairs(R.frozenList) do
      if o.frozen and o ~= e and not o.dead then
        local qx, qy = e.x - o.x, e.y - o.y
        local q2 = qx * qx + qy * qy
        if q2 < 0.64 then
          local q = sqrt(max(q2, 1e-6))
          if q2 < 1e-6 then qx, qy, q = 1, 0, 1 end
          e.x, e.y = Clamp(o.x + qx / q * 0.8), Clamp(o.y + qy / q * 0.8)
        end
      end
    end
  end
end

-- names and words for the abilities and passives
do
  local C = S.Codex and S.Codex() or {}
  for i = 1, 5 do
    local t = C["x0" .. i]
    local ab = AB["a0" .. i]
    if t and ab and t.ability then ab.name, ab.short, ab.desc = t.ability.name, t.ability.short, t.ability.desc end
    if t and S.PASSIVE_INFO and t.passive then S.PASSIVE_INFO["q0" .. i] = {name = t.passive.name, desc = t.passive.desc} end
  end
end
