-- TidesAloft Survivors: more kits and their arena events (names and words come from the codex)
local ADDON, ns = ...
local S = ns.SURV
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, atan2, PI = math.cos, math.sin, math.atan2, math.pi
local K, AB = S.SKILLS, S.ABILITIES
local function Sfx(name, loud) if S.Sfx then S.Sfx(name, loud) end end
local function Dmg(R, base) return base * R.dmgMul end
local function Spell(R, base) return base * R.dmgMul * (S.SpellMul and S.SpellMul(R) or 1) end
local function Clamp(v) return max(0.5, min(S.ARENA - 0.5, v)) end
local function Fx(R, x, y, missile, life, r) S.AddFx(R, {kind = "boom", x = x, y = y, life = life or 0.5, missile = missile, r = r}) end
local function Face(R, t) local h = R.hero; h.atkDir = S.Facing(t.x - h.x, t.y - h.y, h.dir); h.atkT = 0 end
local function Near(ax, ay, bx, by, r) return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r end
local function Area(R) return R.areaMul or 1 end

local MINE = {}
for i = 6, 20 do MINE[("x%02d"):format(i)] = true end
local function Mine(R) return MINE[R.heroKind] end
local function P(R) return R.H.passive end

---------------------------------------------------------------------------
-- x06: the toughest close foe, sundered; rage from hits taken; a shout that weakens
---------------------------------------------------------------------------
K.s06.cd = function(l) return 0.95 - 0.04 * (l - 1) end
K.s06.info = function(l) return ("%d damage to the %s toughest close foe%s; five sunders splinter"):format(40 + 9 * (l - 1), l >= 5 and "two" or "", l >= 5 and "s" or "") end
local function Splinter(R, e, d)
  e.sunder = 0
  S.ForNear(R, e.x, e.y, 1.8 * Area(R), function(o) if o ~= e and not o.harmless then S.Hurt(R, o, d * 0.6, "sk:s06:splinter") end end)
  Fx(R, e.x, e.y, "missile-explosion", 0.4, 1.8)
end
K.s06.fire = function(R, l)
  local h = R.hero
  local list = {}
  S.ForNear(R, h.x, h.y, 2.4, function(e) if not e.harmless then list[#list + 1] = e end end)
  if #list == 0 then return false end
  table.sort(list, function(a, b) return a.hp > b.hp end)
  local d = Dmg(R, 40 + 9 * (l - 1))
  for i = 1, min(#list, (l >= 5 and 2 or 1) + (R.projBonus or 0)) do
    local e = list[i]
    if i == 1 then Face(R, e) end
    S.Hurt(R, e, d)
    if not e.dead then
      e.sunder = (e.sunder or 0) + 1
      if e.sunder >= 5 then Splinter(R, e, d) end
    end
    Fx(R, e.x, e.y, "missile-hit", 0.3)
  end
  Sfx("axe hit")
end
AB.a06 = {cd = 12,
  use = function(R)
    local h = R.hero
    S.ForNear(R, h.x, h.y, 4.5 * Area(R), function(e) e.weakT = R.t + 6 end)
    Fx(R, h.x, h.y, "missile-exorcism", 0.6, 4.5)
    Sfx("bloodlust")
    return true
  end}

---------------------------------------------------------------------------
-- x07: wards that spit; charms; a moment death can't take you
---------------------------------------------------------------------------
K.s07.cd = function(l) return 4 - 0.2 * (l - 1) end
K.s07.info = function(l) return ("up to %d wards for 8 s, %d damage a spit"):format(2 + floor(l / 3), 14 + 4 * (l - 1)) end
K.s07.fire = function(R, l)
  local h = R.hero
  R.wards = R.wards or {}
  R.wardA = (R.wardA or 0) + 2.1
  local W = R.wards
  W[#W + 1] = {x = Clamp(h.x + cos(R.wardA) * 1.8), y = Clamp(h.y + sin(R.wardA) * 1.8), life = 8, cd = 0.2, l = l}
  while #W > 2 + floor(l / 3) + (R.projBonus or 0) do table.remove(W, 1) end
  Sfx("raise dead")
end
local function WardTick(R, dt)
  local W = R.wards
  if not W then return end
  for i = #W, 1, -1 do
    local w = W[i]
    w.life, w.cd = w.life - dt, w.cd - dt
    if w.life <= 0 then table.remove(W, i)
    elseif w.cd <= 0 then
      local t = S.Nearest(R, w.x, w.y, 6)
      if t then
        w.cd = 0.8
        local dx, dy = t.x - w.x, t.y - w.y
        local d = max(0.01, sqrt(dx * dx + dy * dy))
        S.Shot(R, {x = w.x, y = w.y, vx = dx / d * 9, vy = dy / d * 9, dmg = Spell(R, 14 + 4 * (w.l - 1)), radius = 0.3,
                   life = 0.9, missile = "missile-normal-spell", src = "sk:s07"})
      else w.cd = 0.25 end
    end
  end
end
AB.a07 = {cd = 30,
  use = function(R)
    R.lastT = R.t + 4
    Fx(R, R.hero.x, R.hero.y, "missile-heal-effect", 0.8, 1.5)
    Sfx("holy vision")
    return true
  end}

---------------------------------------------------------------------------
-- x08: arrows that split; the night; a well that heals and burns
---------------------------------------------------------------------------
K.s08.cd = function(l) return 0.85 - 0.04 * (l - 1) end
K.s08.info = function(l) return ("%d damage; on a hit it splits into three of %d"):format(22 + 5 * (l - 1), floor((22 + 5 * (l - 1)) * 0.45)) end
K.s08.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  Face(R, t)
  R.splitL = l
  for i = 1, 1 + (R.projBonus or 0) do
    S.ShootAt(R, t.x + (i - 1) * 0.4, t.y - (i - 1) * 0.4, 11, {dmg = Dmg(R, 22 + 5 * (l - 1)), radius = 0.3, life = 1.0, missile = "missile-arrow"})
  end
  Sfx("bow fire")
end
local function Split(R, e)
  local h = R.hero
  local a0 = atan2(e.y - h.y, e.x - h.x)
  local d = Dmg(R, (22 + 5 * ((R.splitL or 1) - 1)) * 0.45)
  for k = -1, 1 do
    local a = a0 + k * 0.6
    S.Shot(R, {x = e.x, y = e.y, vx = cos(a) * 10, vy = sin(a) * 10, dmg = d, radius = 0.25, life = 0.6,
               missile = "missile-arrow", src = "sk:s08:split", hit = {[e] = true}})
  end
end
local function Night(R) return (R.t % 30) >= 20 end
S.Night = Night
AB.a08 = {cd = 20,
  use = function(R)
    local h = R.hero
    R.well = {x = h.x, y = h.y, r = 2.2 * Area(R), t = 8, tick = 0}
    Fx(R, h.x, h.y, "missile-heal-effect", 0.8, 2.2)
    Sfx("heal")
    return true
  end}
local function WellTick(R, dt)
  local w = R.well
  if not w then return end
  w.t = w.t - dt
  if w.t <= 0 then R.well = nil; return end
  local h = R.hero
  if Near(h.x, h.y, w.x, w.y, w.r) then S.Heal(R, h.maxhp * 0.04 * dt) end
  w.tick = w.tick - dt
  if w.tick <= 0 then
    w.tick = 0.5
    local d = Spell(R, (18 + 3 * R.level) * 0.5)
    S.ForNear(R, w.x, w.y, w.r, function(e) if not e.harmless then S.Hurt(R, e, d, "ab:a08") end end)
  end
end

---------------------------------------------------------------------------
-- x09: thorns in a spiral; sleep for the still; a foe lifted and dropped
---------------------------------------------------------------------------
K.s09.cd = function(l) return 2.2 - 0.1 * (l - 1) end
K.s09.info = function(l) return ("%d bursts of %d damage, spiralling out"):format(9 + l, 20 + 5 * (l - 1)) end
K.s09.fire = function(R, l)
  R.spirals = R.spirals or {}
  if #R.spirals >= 3 then table.remove(R.spirals, 1) end
  R.spirals[#R.spirals + 1] = {k = 0, t = 0, a0 = random() * 2 * PI, n = 9 + l + 3 * (R.projBonus or 0),
                               dmg = Spell(R, 20 + 5 * (l - 1)), x = R.hero.x, y = R.hero.y, src = R.src or "sk:s09"}
  Sfx("lightning")
end
local function SpiralTick(R, dt)
  local SP = R.spirals
  if not SP then return end
  for i = #SP, 1, -1 do
    local sp = SP[i]
    sp.t = sp.t - dt
    while sp.t <= 0 and sp.k < sp.n do
      sp.t = sp.t + 0.07
      local r, a = 0.8 + 0.4 * sp.k, sp.a0 + 0.75 * sp.k
      local x, y = Clamp(sp.x + cos(a) * r), Clamp(sp.y + sin(a) * r)
      S.ForNear(R, x, y, 0.9 * Area(R), function(e) if not e.harmless then S.Hurt(R, e, sp.dmg, sp.src) end end)
      Fx(R, x, y, "missile-hit", 0.35)
      sp.k = sp.k + 1
    end
    if sp.k >= sp.n then table.remove(SP, i) end
  end
end
AB.a09 = {cd = 14,
  use = function(R)
    local h = R.hero
    local best, bh
    S.ForNear(R, h.x, h.y, 6, function(e) if not e.boss and not e.harmless and not e.aloft and (not bh or e.hp > bh) then best, bh = e, e.hp end end)
    if not best then return false end
    best.aloft, best.lifted = 6, true
    R.lifts = R.lifts or {}
    R.lifts[#R.lifts + 1] = best
    Fx(R, best.x, best.y, "missile-whirlwind", 0.8)
    Sfx("whirlwind")
    return true
  end}
local function LiftTick(R, dt)
  local C = R.lifts
  if not C then return end
  for i = #C, 1, -1 do
    local e = C[i]
    e.aloft = (e.aloft or 0) - dt
    if e.dead then table.remove(C, i)
    elseif e.aloft <= 0 then
      e.aloft, e.lifted = nil, nil
      table.remove(C, i)
      local d = Dmg(R, 20 + 0.3 * e.maxhp)
      S.ForNear(R, e.x, e.y, 2 * Area(R), function(o) if o ~= e and not o.harmless then S.Hurt(R, o, d, "ab:a09") end end)
      S.Hurt(R, e, d, "ab:a09")
      Fx(R, e.x, e.y, "missile-explosion", 0.6, 2)
    end
  end
end
local function DreamTick(R, dt)
  local h = R.hero
  local moved = R.dreamX and ((h.x - R.dreamX) ^ 2 + (h.y - R.dreamY) ^ 2 > 1e-4)
  R.dreamX, R.dreamY = h.x, h.y
  if moved or h.dashT then R.stillT = 0; return end
  R.stillT = (R.stillT or 0) + dt
  if R.stillT >= 2 and (R.dreamCD or 0) <= R.t then
    R.dreamCD = R.t + 8
    S.ForNear(R, h.x, h.y, 3 * Area(R), function(e) if not e.boss and not e.harmless then e.sleepT = R.t + 6 end end)
    Fx(R, h.x, h.y, "missile-normal-spell", 0.8, 3)
  end
end

---------------------------------------------------------------------------
-- x10: two forms, two weapons; a sprint that bowls foes aside
---------------------------------------------------------------------------
K.s10.cd = function(l) return 0.45 - 0.015 * (l - 1) end
K.s10.info = function(l) return ("shot %d (once a second) or claws %d"):format(30 + 7 * (l - 1), 16 + 4 * (l - 1)) end
K.s10.fire = function(R, l)
  local h = R.hero
  if (R.form or "man") == "man" then
    if R.t < (R.pistolAt or 0) then return false end
    local t = S.Nearest(R, h.x, h.y, 8)
    if not t then return false end
    R.pistolAt = R.t + 1.0 - 0.04 * (l - 1)
    Face(R, t)
    for i = 1, 1 + (R.projBonus or 0) do
      S.ShootAt(R, t.x + (i - 1) * 0.4, t.y, 14, {dmg = Dmg(R, 30 + 7 * (l - 1)), radius = 0.3, life = 0.8, pierce = 1, missile = "missile-small-cannon"})
    end
    Sfx("bow fire")
  else
    local t = S.Nearest(R, h.x, h.y, 2.4)
    if not t then return false end
    Face(R, t)
    local dx, dy = t.x - h.x, t.y - h.y
    local d = max(0.01, sqrt(dx * dx + dy * dy))
    local cx, cy = h.x + dx / d * 0.8, h.y + dy / d * 0.8
    local dm = Dmg(R, 16 + 4 * (l - 1))
    S.ForNear(R, cx, cy, 1.3 * Area(R), function(e) if not e.harmless then S.Hurt(R, e, dm) end end)
    Fx(R, cx, cy, "missile-hit", 0.25)
    Sfx("sword")
  end
end
local function SetForm(R, f)
  R.form, R.formT = f, 12
  Fx(R, R.hero.x, R.hero.y, f == "beast" and "missile-death-and-decay" or "missile-normal-spell", 0.6)
  S.Recalc(R)
end
AB.a10 = {cd = 10,
  use = function(R)
    R.flightT = 3
    S.Recalc(R)
    Sfx("bloodlust")
    return true
  end}
local function FlightTick(R, dt)
  if not R.flightT then return end
  R.flightT = R.flightT - dt
  local h = R.hero
  local d = Dmg(R, 20 + 3 * R.level)
  S.ForNear(R, h.x, h.y, 1.1, function(e)
    if not e.harmless and (e.bowledAt or 0) <= R.t then
      e.bowledAt = R.t + 0.6
      S.Knock(R, e, h.x, h.y, e.boss and 0.4 or 2.2)
      S.Hurt(R, e, d, "ab:a10")
    end
  end)
  if R.flightT <= 0 then R.flightT = nil; S.Recalc(R) end
end

---------------------------------------------------------------------------
-- the passives' words, and the hooks (each wraps whatever came before it)
---------------------------------------------------------------------------
-- each hook wraps whatever came before it; for any other hero it goes straight through
local function Wrap(name, fn)
  local prev = S[name]
  if name == "RosterStart" then S[name] = function(...) return fn(prev, ...) end; return end
  S[name] = function(R, ...)
    if not R.k2 then return prev(R, ...) end
    return fn(prev, R, ...)
  end
end

Wrap("RosterStart", function(prev, R)
  if prev then prev(R) end
  if not Mine(R) then return end
  R.roster, R.k2 = true, true
  R.hitBy = R.hitBy or {}
  if R.heroKind == "x10" then R.form, R.formT = "man", 12 end
end)
Wrap("RosterRecalc", function(prev, R)
  if prev then prev(R) end
  if R.form == "beast" then R.speedMul = R.speedMul * 1.25 end
  if R.form == "man" then R.hero.armor = R.hero.armor + 8 end
  if R.flightT then R.speedMul = R.speedMul * 1.8 end
end)
-- every hit on a foe: the hero's damage up or down
Wrap("RosterHurt", function(prev, R, e, dmg, src)
  if prev then dmg = prev(R, e, dmg, src) end
  if (e.sunder or 0) > 0 then dmg = dmg * (1 + 0.08 * e.sunder) end
  local p = P(R)
  if p == "q06" and (R.rage or 0) > 0 then dmg = dmg * (1 + 0.04 * R.rage) end
  if p == "q08" and Night(R) then dmg = dmg * 1.3 end
  if R.form == "beast" then dmg = dmg * 1.2 end
  return dmg
end)
-- after a hit: splits, charms, waking
Wrap("KitHit", function(prev, R, e, dmg, src)
  if prev then prev(R, e, dmg, src) end
  if e.sleepT then e.sleepT = nil end
  if e.dead then return end
  if src == "sk:s08" then Split(R, e) end
  if P(R) == "q07" and src ~= "q07" and not e.boss and (e.charmCD or 0) <= R.t and random() < 0.15 then
    e.charmT, e.charmCD = R.t + (e.elite and 1 or 2), R.t + 6
  end
end)
Wrap("KitHeroHurt", function(prev, R, dmg)
  if prev then dmg = prev(R, dmg) end
  local a = R.attacker
  if a and (a.weakT or 0) > R.t then dmg = dmg * 0.5 end
  if P(R) == "q06" then R.rage, R.rageT = min(10, (R.rage or 0) + 1), R.t + 6 end
  if R.lastT and R.lastT > R.t then dmg = min(dmg, max(0, R.hero.hp - 1)) end
  return dmg
end)
-- asleep or lifted: the foe stays put
Wrap("KitHold", function(prev, R, e, dt)
  if prev and prev(R, e, dt) then return true end
  if e.lifted then return true end
  if e.sleepT then
    if e.sleepT > R.t then return true end
    e.sleepT = nil
  end
  return false
end)
Wrap("KitCalm", function(prev, R, e)
  if prev and prev(R, e) then return true end
  return e.lifted or (e.sleepT and e.sleepT > R.t) or (e.charmT and e.charmT > R.t) or false
end)
Wrap("KitSteer", function(prev, R, e, mvx, mvy, dx, dy, d, dt)
  if prev then mvx, mvy = prev(R, e, mvx, mvy, dx, dy, d, dt) end
  if e.charmT and e.charmT > R.t then return mvx * 0.35, mvy * 0.35 end
  return mvx, mvy
end)
Wrap("KitTick", function(prev, R, dt)
  if prev then prev(R, dt) end
  if not Mine(R) then return end
  local p = P(R)
  WardTick(R, dt)
  WellTick(R, dt)
  SpiralTick(R, dt)
  LiftTick(R, dt)
  FlightTick(R, dt)
  if p == "q06" and R.rageT and R.t >= R.rageT then R.rage, R.rageT = 0, nil end
  if R.lastT then
    if R.lastT > R.t then S.Heal(R, R.hero.maxhp * 0.05 * dt) else R.lastT = nil end
  end
  if p == "q09" then DreamTick(R, dt) end
  if p == "q10" then
    R.formT = (R.formT or 12) - dt
    if R.formT <= 0 then SetForm(R, R.form == "beast" and "man" or "beast") end
  end
end)

-- what the screen draws for these kits: emit(kind, ...) with "pool", x, y, r, colour, alpha or
-- "unit", unitKey, x, y, size, tint, alpha
function S.KitDecor(R, emit)
  for _, w in ipairs(R.wards or {}) do emit("unit", "unit-runestone", w.x, w.y, 0.4, {0.45, 0.9, 0.55}, 1) end
  if R.well then emit("pool", R.well.x, R.well.y, R.well.r, {0.65, 0.75, 1}, 0.3) end
  if R.H.passive == "q08" and Night(R) then emit("pool", R.hero.x, R.hero.y, 1.2, {0.3, 0.3, 0.7}, 0.3) end
  if R.lastT then emit("pool", R.hero.x, R.hero.y, 0.9, {0.5, 1, 0.6}, 0.35) end
  if (R.rage or 0) > 0 then emit("pool", R.hero.x, R.hero.y, 0.5 + 0.05 * R.rage, {1, 0.3, 0.2}, 0.04 * R.rage) end
  for _, e in ipairs(R.lifts or {}) do emit("pool", e.x, e.y, 0.9, {0.85, 0.95, 1}, 0.35) end
  if R.form == "beast" then emit("pool", R.hero.x, R.hero.y, 0.7, {0.5, 0.4, 0.35}, 0.3) end
  local ev = R.event
  if ev and ev.pieces and S.EVENTS[ev.id].decor then S.EVENTS[ev.id].decor(R, ev, emit) end
end

---------------------------------------------------------------------------
-- their arena events (rare; nothing announces them)
---------------------------------------------------------------------------
local Cfg = S.EventCfg
local function Done(R, ev, pc)
  for _, p in ipairs(ev.pieces or {}) do
    local e = p.ent
    if e and not e.dead then e.dead, e.deathT, e.animT = true, 0, 0 end
  end
end
local function Moved(R, ev)
  local h = R.hero
  local m = ev.hx and ((h.x - ev.hx) ^ 2 + (h.y - ev.hy) ^ 2 > 1e-4)
  ev.hx, ev.hy = h.x, h.y
  return m or h.dashT
end

-- p06: the drum. On it at each beat, off it between beats.
local E6 = S.AddPuzzle("p06", "x06")
E6.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  ev.pieces = {{kind = "drum", x = x, y = y}}
  ev.n = 0
end
E6.tick = function(R, ev, dt)
  local c, h, dr = Cfg(ev), R.hero, ev.pieces[1]
  local on = Near(h.x, h.y, dr.x, dr.y, c.on or 1.2)
  if not ev.t0 then
    if ev.t > (c.wait or 150) then return "failed" end
    if on then ev.t0, ev.beat = ev.t, 0 end
    return
  end
  local beat = c.beat or 4
  local k = floor((ev.t - ev.t0) / (beat / 2))   -- half-beats since it began
  if k > (ev.beat or 0) then
    ev.beat = k
    if k % 2 == 0 then
      dr.flash = 0.3
      if on then ev.n = ev.n + 1 else ev.n = 0 end
    elseif Near(h.x, h.y, dr.x, dr.y, c.off or 2.2) then ev.n = 0 end
  end
  if dr.flash then dr.flash = dr.flash - (dt or 0.05); if dr.flash <= 0 then dr.flash = nil end end
  if ev.n >= (c.beats or 8) then return "solved" end
  if ev.t - ev.t0 > (c.time or 120) then return "failed" end
end
E6.decor = function(R, ev, emit)
  local dr = ev.pieces[1]
  local c = Cfg(ev)
  emit("pool", dr.x, dr.y, c.off or 2.2, {0.7, 0.35, 0.2}, 0.08)
  emit("pool", dr.x, dr.y, c.on or 1.2, {0.9, 0.45, 0.25}, dr.flash and 0.55 or 0.22)
  emit("unit", "unit-runestone", dr.x, dr.y, 0.45, {0.7, 0.45, 0.3}, 1)
end

-- p07: the masks. Step into the circle, watch five glow in turn, then touch them in that order.
local E7 = S.AddPuzzle("p07", "x07")
E7.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  x, y = max(9, min(S.ARENA - 9, x)), max(9, min(S.ARENA - 9, y))
  ev.pieces = {{kind = "circle", x = x, y = y}}
end
E7.tick = function(R, ev)
  local c, h, ci = Cfg(ev), R.hero, ev.pieces[1]
  local n = c.masks or 5
  if not ev.shown then
    if ev.t > (c.wait or 150) then return "failed" end
    if not Near(h.x, h.y, ci.x, ci.y, 1.2) then return end
    -- the masks come up around the circle; their order is shuffled
    local order = {}
    for i = 1, n do order[i] = i end
    for i = n, 2, -1 do local j = random(i); order[i], order[j] = order[j], order[i] end
    for i = 1, n do
      local a = (i / n) * 2 * PI + 0.4
      ev.pieces[#ev.pieces + 1] = {kind = "mask", x = Clamp(ci.x + cos(a) * 5), y = Clamp(ci.y + sin(a) * 5), rank = order[i]}
    end
    ev.shown, ev.next = ev.t, 1
    return
  end
  local since = ev.t - ev.shown
  for i = 2, #ev.pieces do
    local m = ev.pieces[i]
    m.glow = since < n * 1.2 and floor(since / 1.2) + 1 == m.rank
  end
  if since < n * 1.2 then return end
  for i = 2, #ev.pieces do
    local m = ev.pieces[i]
    if not m.lit and Near(h.x, h.y, m.x, m.y, 0.8) then
      if m.rank ~= ev.next then return "failed" end
      m.lit, ev.next = true, ev.next + 1
      if ev.next > n then return "solved" end
    end
  end
  if since > n * 1.2 + (c.time or 60) then return "failed" end
end
E7.decor = function(R, ev, emit)
  local ci = ev.pieces[1]
  emit("pool", ci.x, ci.y, 1.2, {0.4, 0.8, 0.7}, ev.shown and 0.1 or 0.3)
  for i = 2, #ev.pieces do
    local m = ev.pieces[i]
    emit("pool", m.x, m.y, 0.6, m.glow and {1, 0.9, 0.4} or (m.lit and {0.5, 1, 0.6} or {0.5, 0.5, 0.6}), (m.glow or m.lit) and 0.6 or 0.3)
  end
end

-- p08: the beam. Stand in it, still, for fifteen seconds.
local E8 = S.AddPuzzle("p08", "x08")
E8.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  ev.pieces = {{kind = "beam", x = x, y = y}}
  ev.held = 0
end
E8.tick = function(R, ev, dt)
  local c, h, b = Cfg(ev), R.hero, ev.pieces[1]
  local moved = Moved(R, ev)
  if Near(h.x, h.y, b.x, b.y, c.r or 1) and not moved then ev.held = ev.held + dt else ev.held = 0 end
  if ev.held >= (c.hold or 15) then return "solved" end
  if ev.t > (c.time or 150) then return "failed" end
end
E8.decor = function(R, ev, emit)
  local b, c = ev.pieces[1], Cfg(ev)
  emit("pool", b.x, b.y, c.r or 1, {0.8, 0.85, 1}, 0.25 + 0.35 * min(1, (ev.held or 0) / (c.hold or 15)))
end

-- p09: the seeds. Once you reach them, no foe may touch one for twenty-five seconds.
local E9 = S.AddPuzzle("p09", "x09")
E9.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  x, y = max(8, min(S.ARENA - 8, x)), max(8, min(S.ARENA - 8, y))
  ev.pieces = {{kind = "ring", x = x, y = y}}
  for i = 1, 3 do
    local a = i * 2 * PI / 3
    ev.pieces[#ev.pieces + 1] = {kind = "seed", x = x + cos(a) * 2.5, y = y + sin(a) * 2.5}
  end
end
E9.tick = function(R, ev)
  local c, h, g = Cfg(ev), R.hero, ev.pieces[1]
  if not ev.t0 then
    if ev.t > (c.wait or 180) then return "failed" end
    if Near(h.x, h.y, g.x, g.y, 4) then ev.t0 = ev.t end
    return
  end
  for i = 2, #ev.pieces do
    local s = ev.pieces[i]
    local hit = false
    S.ForNear(R, s.x, s.y, c.touch or 0.7, function(e) if not e.harmless and not e.eventPiece then hit = true end end)
    if hit then s.trod = true; return "failed" end
  end
  if ev.t - ev.t0 >= (c.hold or 25) then return "solved" end
end
E9.decor = function(R, ev, emit)
  for i = 2, #ev.pieces do
    local s = ev.pieces[i]
    emit("pool", s.x, s.y, 0.7, s.trod and {0.6, 0.4, 0.3} or {0.4, 0.9, 0.4}, ev.t0 and 0.4 or 0.25)
    emit("unit", "unit-runestone", s.x, s.y, 0.3, {0.45, 0.85, 0.4}, 1)
  end
end

-- p10: the stag. Catch it without your dash or your Space.
local E10 = S.AddPuzzle("p10", "x10")
E10.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  local e = S.Spawn(R, "knight", x, y)
  e.flee, e.harmless, e.aloft, e.stag = true, true, 1e9, true
  e.size, e.tint = 0.85, {1, 0.97, 0.9}
  local h = R.hero
  e.speed = h.speed * R.speedMul * 0.85 / 0.7
  ev.pieces = {{kind = "stag", ent = e, x = x, y = y}}
  ev.dash0, ev.ab0 = R.dashCD or 0, R.abilityCD or 0
end
E10.tick = function(R, ev)
  local c, h, pc = Cfg(ev), R.hero, ev.pieces[1]
  local e = pc.ent
  pc.x, pc.y = e.x, e.y
  if (R.dashCD or 0) > ev.dash0 + 1e-6 or (R.abilityCD or 0) > ev.ab0 + 1e-6 then Done(R, ev); return "failed" end
  ev.dash0, ev.ab0 = R.dashCD or 0, R.abilityCD or 0
  if Near(h.x, h.y, e.x, e.y, c.reach or 0.9) then Done(R, ev); return "solved" end
  if ev.t > (c.time or 60) or R.over then Done(R, ev); return "failed" end
end

---------------------------------------------------------------------------
-- x11: a sweeping beam; a spirit once a round; a shell that bursts with what it soaked
---------------------------------------------------------------------------
local function SegDist(px, py, ax, ay, bx, by)
  local vx, vy = bx - ax, by - ay
  local l2 = vx * vx + vy * vy
  local t = l2 > 0 and max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
  local qx, qy = ax + vx * t - px, ay + vy * t - py
  return sqrt(qx * qx + qy * qy)
end
K.s11.cd = function(l) return 1.6 - 0.07 * (l - 1) end
K.s11.info = function(l) return ("a beam %.1f long sweeps across, %d damage"):format(4.5 + 0.15 * l, 24 + 5 * (l - 1)) end
K.s11.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 5)
  if not t then return false end
  Face(R, t)
  R.sweeps = R.sweeps or {}
  if #R.sweeps >= 3 then table.remove(R.sweeps, 1) end
  local a = atan2(t.y - h.y, t.x - h.x)
  R.sweeps[#R.sweeps + 1] = {a = a - 0.8, a1 = a + 0.8, len = (4.5 + 0.15 * l) * Area(R), dmg = Spell(R, 24 + 5 * (l - 1)), hit = {}, src = R.src or "sk:s11"}
  Sfx("holy vision")
end
local function SweepTick(R, dt)
  local SW = R.sweeps
  if not SW then return end
  local h = R.hero
  for i = #SW, 1, -1 do
    local w = SW[i]
    w.a = w.a + dt * 1.6 / 0.6
    local tx, ty = h.x + cos(w.a) * w.len, h.y + sin(w.a) * w.len
    w.tx, w.ty = tx, ty
    S.ForNear(R, (h.x + tx) / 2, (h.y + ty) / 2, w.len / 2 + 0.5, function(e)
      if not w.hit[e] and not e.harmless and SegDist(e.x, e.y, h.x, h.y, tx, ty) < 0.55 then
        w.hit[e] = true
        S.Hurt(R, e, w.dmg, w.src)
      end
    end)
    if w.a >= w.a1 then table.remove(SW, i) end
  end
end
AB.a11 = {cd = 16,
  use = function(R)
    local h = R.hero
    R.shell = {hp = h.maxhp * 0.3, soaked = 0, t = 6}
    Fx(R, h.x, h.y, "missile-normal-spell", 0.6, 1)
    Sfx("holy vision")
    return true
  end}
local function ShellBurst(R)
  local b, h = R.shell, R.hero
  R.shell = nil
  local d = Spell(R, 20 + b.soaked * 2)
  S.ForNear(R, h.x, h.y, 3 * Area(R), function(e) if not e.harmless then S.Hurt(R, e, d, "ab:a11") end end)
  Fx(R, h.x, h.y, "missile-exorcism", 0.6, 3)
end

---------------------------------------------------------------------------
-- x12: a halo out and back; a blessing a minute; three seconds back
---------------------------------------------------------------------------
K.s12.cd = function(l) return 2.4 - 0.1 * (l - 1) end
K.s12.info = function(l) return ("a ring of light out to %.1f and back, %d damage each way"):format(5 * 1, 22 + 5 * (l - 1)) end
K.s12.fire = function(R, l)
  R.halos = R.halos or {}
  if #R.halos >= 3 then table.remove(R.halos, 1) end
  R.halos[#R.halos + 1] = {t = 0, out = {}, back = {}, reach = 5 * Area(R), dmg = Spell(R, 22 + 5 * (l - 1)), src = R.src or "sk:s12"}
  Sfx("holy vision")
end
local function HaloTick(R, dt)
  local HL = R.halos
  if not HL then return end
  local h = R.hero
  for i = #HL, 1, -1 do
    local o = HL[i]
    o.t = o.t + dt
    local f = o.t / 0.5
    local r = (f <= 1 and f or max(0, 2 - f)) * o.reach
    o.r = r
    local list = f <= 1 and o.out or o.back
    S.ForNear(R, h.x, h.y, r + 0.4, function(e)
      if list[e] or e.harmless then return end
      local d = sqrt((e.x - h.x) ^ 2 + (e.y - h.y) ^ 2)
      if math.abs(d - r) < 0.6 then list[e] = true; S.Hurt(R, e, o.dmg, o.src) end
    end)
    if f >= 2 then table.remove(HL, i) end
  end
end
local BLESS = {"wrath", "swift", "mend", "haste"}
local function BlessTick(R, dt)
  R.blessAt = R.blessAt or (R.t + 20)
  if R.t >= R.blessAt then
    R.blessAt = R.t + 60
    R.bless, R.blessT = BLESS[random(#BLESS)], R.t + 20
    Fx(R, R.hero.x, R.hero.y, "missile-heal-effect", 0.8, 1.5)
    S.Recalc(R)
  end
  if R.bless and R.t >= R.blessT then R.bless = nil; S.Recalc(R) end
  if R.bless == "mend" then S.Heal(R, R.hero.maxhp * 0.02 * dt) end
end
local function HistTick(R, dt)
  local h = R.hero
  R.hist = R.hist or {}
  local H = R.hist
  R.histT = (R.histT or 0) - dt
  if R.histT <= 0 then
    R.histT = 0.1
    H[#H + 1] = {t = R.t, x = h.x, y = h.y, hp = h.hp}
    while #H > 1 and R.t - H[1].t > 3.05 do table.remove(H, 1) end
  end
end
AB.a12 = {cd = 15,
  use = function(R)
    local H = R.hist
    local o = H and H[1]
    if not o then return false end
    local h = R.hero
    Fx(R, h.x, h.y, "missile-normal-spell", 0.5)
    h.x, h.y = o.x, o.y
    h.hp = min(h.maxhp, max(h.hp, o.hp))
    h.safe = max(h.safe or 0, R.t + 0.5)
    R.moveTarget = nil
    Fx(R, h.x, h.y, "missile-normal-spell", 0.5)
    Sfx("holy vision")
    return true
  end}

---------------------------------------------------------------------------
-- x13: a thrown mace that sticks and pulls; tougher when healthy; rooted and untouchable
---------------------------------------------------------------------------
K.s13.cd = function(l) return 3 - 0.12 * (l - 1) end
K.s13.info = function(l) return ("sticks for 2 s pulling foes in, then bursts for %d"):format(34 + 8 * (l - 1)) end
K.s13.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 7)
  if not t then return false end
  Face(R, t)
  R.maces = R.maces or {}
  if #R.maces >= 3 then table.remove(R.maces, 1) end
  R.maces[#R.maces + 1] = {x = t.x, y = t.y, t = 2, r = 3 * Area(R), dmg = Dmg(R, 34 + 8 * (l - 1)), src = R.src or "sk:s13"}
  Fx(R, t.x, t.y, "missile-hit", 0.3)
  Sfx("axe throw")
end
local function MaceTick(R, dt)
  local M = R.maces
  if not M then return end
  for i = #M, 1, -1 do
    local m = M[i]
    m.t = m.t - dt
    S.ForNear(R, m.x, m.y, m.r, function(e)
      if e.boss or e.harmless or e.lifted then return end
      local dx, dy = m.x - e.x, m.y - e.y
      local d = sqrt(dx * dx + dy * dy)
      if d > 0.3 then e.x, e.y = Clamp(e.x + dx / d * 1.6 * dt), Clamp(e.y + dy / d * 1.6 * dt) end
    end)
    if m.t <= 0 then
      S.ForNear(R, m.x, m.y, 2 * Area(R), function(e) if not e.harmless then S.Hurt(R, e, m.dmg, m.src) end end)
      Fx(R, m.x, m.y, "missile-explosion", 0.5, 2)
      table.remove(M, i)
    end
  end
end
AB.a13 = {cd = 25,
  use = function(R)
    R.rootT = R.t + 5
    R.moveTarget = nil
    S.Recalc(R)
    Fx(R, R.hero.x, R.hero.y, "missile-heal-effect", 0.8, 1.2)
    Sfx("heal")
    return true
  end}
do
  local dash = S.Dash
  S.Dash = function(R, ...)
    if R.rootT and R.rootT > R.t then return false end
    return dash(R, ...)
  end
end

---------------------------------------------------------------------------
-- x14: arrows that tap speed; missiles that miss; the hunt
---------------------------------------------------------------------------
K.s14.cd = function(l) return 0.7 - 0.03 * (l - 1) end
K.s14.info = function(l) return ("%d damage; each hit slows the foe and speeds you"):format(20 + 5 * (l - 1)) end
K.s14.fire = function(R, l)
  local h = R.hero
  local t
  local bd = 100
  for _, e in ipairs(R.ents) do
    if not e.dead and (e.huntT or 0) > R.t then
      local d2 = (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2
      if d2 < bd then t, bd = e, d2 end
    end
  end
  t = t or S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  Face(R, t)
  for i = 1, 1 + (R.projBonus or 0) do
    local s = S.ShootAt(R, t.x + (i - 1) * 0.4, t.y, 11, {dmg = Dmg(R, 20 + 5 * (l - 1)), radius = 0.3, life = 1.2, missile = "missile-arrow"})
    if s and (t.huntT or 0) > R.t then s.home, s.turn = t, 10 end
  end
  Sfx("bow fire")
end
AB.a14 = {cd = 14,
  use = function(R)
    local h = R.hero
    local list = {}
    S.ForNear(R, h.x, h.y, 12, function(e) if not e.harmless then list[#list + 1] = e end end)
    if #list == 0 then return false end
    table.sort(list, function(a, b) return a.hp > b.hp end)
    for i = 1, min(5, #list) do list[i].huntT = R.t + 8; Fx(R, list[i].x, list[i].y, "missile-rune", 0.6) end
    Sfx("bow fire")
    return true
  end}

---------------------------------------------------------------------------
-- x15: a stomp that slows; a cup now and then; a bolt that stuns the biggest
---------------------------------------------------------------------------
K.s15.cd = function(l) return 2.2 - 0.1 * (l - 1) end
K.s15.info = function(l) return ("%d damage around you; foes hit move slower for 3 s"):format(30 + 7 * (l - 1)) end
K.s15.fire = function(R, l)
  local h = R.hero
  local any = false
  local d = Dmg(R, 30 + 7 * (l - 1))
  S.ForNear(R, h.x, h.y, 2.2 * Area(R), function(e) if not e.harmless then any = true; S.Hurt(R, e, d); e.slowT = 3 end end)
  if not any then return false end
  h.atkT = 0
  Fx(R, h.x, h.y, "missile-explosion", 0.4, 2.2)
  Sfx("explosion")
end
local function CupTick(R, dt)
  local h = R.hero
  R.cupAt = R.cupAt or (R.t + 30)
  if R.t >= R.cupAt then
    R.cupAt = R.t + 30
    local a, r = random() * 2 * PI, 3 + random() * 3
    R.cup = {x = Clamp(h.x + cos(a) * r), y = Clamp(h.y + sin(a) * r), t = 15}
  end
  local cup = R.cup
  if cup then
    cup.t = cup.t - dt
    if Near(h.x, h.y, cup.x, cup.y, 0.8) then
      R.cup = nil
      S.Heal(R, h.maxhp * 0.2)
      R.cupT = R.t + 10
      Fx(R, h.x, h.y, "missile-heal-effect", 0.6)
    elseif cup.t <= 0 then R.cup = nil end
  end
end
AB.a15 = {cd = 12,
  use = function(R)
    local h = R.hero
    local best, bh
    S.ForNear(R, h.x, h.y, 7, function(e) if not e.harmless and (not bh or e.hp > bh) then best, bh = e, e.hp end end)
    if not best then return false end
    Face(R, best)
    best.stun = max(best.stun or 0, best.boss and 1 or 4)
    S.Hurt(R, best, Dmg(R, 40 + 5 * R.level))
    S.ForNear(R, best.x, best.y, 2.5 * Area(R), function(e) if e ~= best and not e.harmless then S.Knock(R, e, best.x, best.y, 2) end end)
    Fx(R, best.x, best.y, "missile-lightning", 0.6, 2.5)
    Sfx("lightning")
    return true
  end}

-- their hooks
Wrap("RosterRecalc", function(prev, R)
  if prev then prev(R) end
  if R.bless == "swift" then R.speedMul = R.speedMul * 1.3 end
  if R.bless == "haste" then R.cdMul = R.cdMul * 0.7 end
  if R.rootT and R.rootT > R.t then R.speedMul = 0 end
  if (R.tap or 0) > 0 then R.speedMul = R.speedMul * (1 + 0.03 * R.tap) end
end)
Wrap("RosterHurt", function(prev, R, e, dmg, src)
  if prev then dmg = prev(R, e, dmg, src) end
  if (e.huntT or 0) > R.t then dmg = dmg * 1.5 end
  if R.bless == "wrath" then dmg = dmg * 1.3 end
  if R.cupT and R.cupT > R.t then dmg = dmg * 1.2 end
  return dmg
end)
Wrap("KitHit", function(prev, R, e, dmg, src)
  if prev then prev(R, e, dmg, src) end
  if src == "sk:s14" and not e.dead then
    e.tapT = R.t + 3
    R.tap, R.tapT = min(10, (R.tap or 0) + 1), R.t + 4
    if R.tap ~= R.tapShown then R.tapShown = R.tap; S.Recalc(R) end
  end
end)
Wrap("KitSteer", function(prev, R, e, mvx, mvy, dx, dy, d, dt)
  if prev then mvx, mvy = prev(R, e, mvx, mvy, dx, dy, d, dt) end
  if e.tapT and e.tapT > R.t then return mvx * 0.7, mvy * 0.7 end
  return mvx, mvy
end)
Wrap("KitHeroHurt", function(prev, R, dmg)
  if prev then dmg = prev(R, dmg) end
  local h, p = R.hero, P(R)
  if p == "q13" and h.hp > h.maxhp * 0.5 then dmg = dmg * 0.8 end
  if p == "q14" and R.attacker and R.attacker.ranged and random() < 0.3 then
    Fx(R, h.x, h.y, "missile-normal-spell", 0.2)
    return 0
  end
  if R.rootT and R.rootT > R.t then return 0 end
  if R.spiritT then return 0 end
  local b = R.shell
  if b then
    local take = min(b.hp, dmg)
    b.hp, b.soaked, dmg = b.hp - take, b.soaked + take, dmg - take
    if b.hp <= 0 then ShellBurst(R) end
  end
  if p == "q11" and dmg >= h.hp then
    local key = R.round or floor(R.t / 150)
    if R.spiritKey ~= key then
      R.spiritKey, R.spiritT = key, R.t + 8
      Fx(R, h.x, h.y, "missile-heal-effect", 0.8, 1.5)
      return max(0, h.hp - 1)
    end
  end
  return dmg
end)
Wrap("KitTick", function(prev, R, dt)
  if prev then prev(R, dt) end
  if not Mine(R) then return end
  local p, h = P(R), R.hero
  SweepTick(R, dt)
  HaloTick(R, dt)
  MaceTick(R, dt)
  if R.shell then R.shell.t = R.shell.t - dt; if R.shell.t <= 0 then ShellBurst(R) end end
  if R.spiritT then
    S.Heal(R, h.maxhp * 0.05 * dt)
    if R.t >= R.spiritT then R.spiritT = nil end
  end
  if p == "q12" then BlessTick(R, dt) end
  if R.H.ability == "a12" then HistTick(R, dt) end
  if R.rootT then
    S.Heal(R, h.maxhp * 0.06 * dt)
    if R.t >= R.rootT then R.rootT = nil; S.Recalc(R) end
  end
  if R.tapT and R.t >= R.tapT then R.tap, R.tapT, R.tapShown = 0, nil, 0; S.Recalc(R) end
  if p == "q15" then CupTick(R, dt) end
end)
do
  local decor = S.KitDecor
  S.KitDecor = function(R, emit)
    decor(R, emit)
    local h = R.hero
    for _, w in ipairs(R.sweeps or {}) do
      if w.tx then for k = 1, 4 do emit("pool", h.x + (w.tx - h.x) * k / 4, h.y + (w.ty - h.y) * k / 4, 0.5, {1, 0.95, 0.7}, 0.4) end end
    end
    for _, o in ipairs(R.halos or {}) do
      if o.r and o.r > 0.3 then for k = 0, 11 do local a = k * PI / 6; emit("pool", h.x + cos(a) * o.r, h.y + sin(a) * o.r, 0.45, {1, 0.95, 0.75}, 0.4) end end
    end
    if R.shell then emit("pool", h.x, h.y, 1, {0.9, 0.9, 1}, 0.2 + 0.3 * R.shell.hp / max(1, h.maxhp * 0.3)) end
    if R.spiritT then emit("pool", h.x, h.y, 1.1, {1, 1, 1}, 0.45) end
    for _, m in ipairs(R.maces or {}) do emit("pool", m.x, m.y, m.r, {0.7, 0.55, 0.35}, 0.15); emit("unit", "unit-runestone", m.x, m.y, 0.35, {0.8, 0.6, 0.4}, 1) end
    if R.rootT then emit("pool", h.x, h.y, 1.3, {0.5, 0.8, 0.4}, 0.35) end
    if R.bless then emit("pool", h.x, h.y, 0.8, {0.8, 0.85, 1}, 0.25) end
    if R.cup then emit("pool", R.cup.x, R.cup.y, 0.45, {0.95, 0.75, 0.3}, 0.6) end
    if R.H.ability == "a14" then for _, e in ipairs(R.ents) do if (e.huntT or 0) > R.t and not e.dead then emit("pool", e.x, e.y, 0.6, {1, 0.5, 0.3}, 0.35) end end end
  end
end

---------------------------------------------------------------------------
-- their arena events
---------------------------------------------------------------------------
-- p11: three sigils, each entered at full health
local E11 = S.AddPuzzle("p11", "x11")
E11.spawn = function(R, ev)
  ev.pieces = {}
  local placed = {}
  for i = 1, 3 do
    local x, y
    for _ = 1, 60 do
      x, y = S.EventSpot(R)
      local ok = true
      for _, q in ipairs(placed) do if Near(x, y, q[1], q[2], 10) then ok = false end end
      if ok then break end
    end
    placed[#placed + 1] = {x, y}
    ev.pieces[i] = {kind = "sigil", x = x, y = y}
  end
end
E11.tick = function(R, ev)
  local c, h = Cfg(ev), R.hero
  local left = 0
  for _, s in ipairs(ev.pieces) do
    if not s.lit then
      if Near(h.x, h.y, s.x, s.y, 0.9) then
        if h.hp < h.maxhp * (c.full or 0.99) then s.dim = true; return "failed" end
        s.lit = true
      else left = left + 1 end
    end
  end
  if left == 0 then return "solved" end
  if ev.t > (c.time or 180) then return "failed" end
end
E11.decor = function(R, ev, emit)
  for _, s in ipairs(ev.pieces) do emit("pool", s.x, s.y, 0.9, s.lit and {1, 1, 0.7} or (s.dim and {0.4, 0.4, 0.4} or {0.85, 0.8, 0.55}), s.lit and 0.55 or 0.3) end
end

-- p12: a ghost of you; be where it stands when it takes shape, four times
local E12 = S.AddPuzzle("p12", "x12")
local function NextGhost(R, ev)
  local h = R.hero
  local x, y = S.EventSpot(R, h.x, h.y, 4, 7)
  ev.pieces = {{kind = "ghost", x = x, y = y, at = ev.t + (Cfg(ev).wait or 4)}}
end
E12.spawn = function(R, ev) ev.n = 0; NextGhost(R, ev) end
E12.tick = function(R, ev)
  local c, h, g = Cfg(ev), R.hero, ev.pieces[1]
  if ev.t < g.at then return end
  if not Near(h.x, h.y, g.x, g.y, c.reach or 0.8) then return "failed" end
  ev.n = ev.n + 1
  if ev.n >= (c.times or 4) then return "solved" end
  NextGhost(R, ev)
end
E12.decor = function(R, ev, emit)
  local g = ev.pieces[1]
  local f = max(0, min(1, 1 - (g.at - ev.t) / (Cfg(ev).wait or 4)))
  emit("pool", g.x, g.y, 0.8, {0.75, 0.8, 1}, 0.15 + 0.4 * f)
  emit("unit", R.H.unit, g.x, g.y, 1, {0.7, 0.75, 1}, 0.2 + 0.5 * f)
end

-- p13: four spirits to herd into the pen
local E13 = S.AddPuzzle("p13", "x13")
E13.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  x, y = max(9, min(S.ARENA - 9, x)), max(9, min(S.ARENA - 9, y))
  ev.pieces = {{kind = "pen", x = x, y = y}}
  local h = R.hero
  for i = 1, (Cfg(ev).spirits or 4) do
    local sx, sy = S.EventSpot(R, x, y, 5, 8)
    local e = S.Spawn(R, "ogre", sx, sy)
    e.flee, e.harmless, e.aloft = true, true, 1e9
    e.tint, e.alpha, e.fleeR = {0.7, 0.9, 1}, 0.75, Cfg(ev).shy or 3
    e.speed = h.speed * R.speedMul * 0.8 / 0.7
    ev.pieces[#ev.pieces + 1] = {kind = "spirit", ent = e, x = sx, y = sy}
  end
end
E13.tick = function(R, ev)
  local c, pen = Cfg(ev), ev.pieces[1]
  local left = 0
  for i = 2, #ev.pieces do
    local pc = ev.pieces[i]
    local e = pc.ent
    pc.x, pc.y = e.x, e.y
    if not pc.penned then
      if Near(e.x, e.y, pen.x, pen.y, c.pen or 1.5) then
        pc.penned = true
        e.flee, e.stun = nil, 1e9
      else left = left + 1 end
    end
  end
  if left == 0 then Done(R, ev); return "solved" end
  if ev.t > (c.time or 180) or R.over then Done(R, ev); return "failed" end
end
E13.decor = function(R, ev, emit)
  local pen = ev.pieces[1]
  emit("pool", pen.x, pen.y, Cfg(ev).pen or 1.5, {0.6, 0.85, 0.5}, 0.25)
end

-- p14: seven motes in a row, each gone in twelve seconds
local E14 = S.AddPuzzle("p14", "x14")
local function NextMote(R, ev)
  local h = R.hero
  local c = Cfg(ev)
  local x, y = S.EventSpot(R, h.x, h.y, c.near or 9, c.far or 14)
  ev.pieces = {{kind = "mote", x = x, y = y, gone = ev.t + (c.life or 12)}}
end
E14.spawn = function(R, ev) ev.n = 0; NextMote(R, ev) end
E14.tick = function(R, ev)
  local c, h, m = Cfg(ev), R.hero, ev.pieces[1]
  if Near(h.x, h.y, m.x, m.y, 0.8) then
    ev.n = ev.n + 1
    if ev.n >= (c.motes or 7) then return "solved" end
    NextMote(R, ev)
    return
  end
  if ev.t >= m.gone then return "failed" end
end
E14.decor = function(R, ev, emit)
  local m = ev.pieces[1]
  emit("pool", m.x, m.y, 0.5, {1, 0.6, 0.85}, 0.35 + 0.2 * math.sin(ev.t * 6))
end

-- p15: three kegs, three elites; each keg goes off when an elite steps on it
local E15 = S.AddPuzzle("p15", "x15")
E15.spawn = function(R, ev)
  local c = Cfg(ev)
  local x, y = S.EventSpot(R)
  x, y = max(9, min(S.ARENA - 9, x)), max(9, min(S.ARENA - 9, y))
  ev.pieces = {}
  for i = 1, c.kegs or 3 do
    local a = i * 2 * PI / (c.kegs or 3)
    ev.pieces[#ev.pieces + 1] = {kind = "keg", x = x + cos(a) * 3, y = y + sin(a) * 3}
  end
  ev.brutes, ev.caught = {}, 0
  for i = 1, c.elites or 3 do
    local a = i * 2 * PI / (c.elites or 3) + 1
    local e = S.Spawn(R, "ogre", Clamp(x + cos(a) * 7), Clamp(y + sin(a) * 7), c.hp or 3)
    e.elite = true
    ev.brutes[#ev.brutes + 1] = e
  end
end
E15.tick = function(R, ev)
  local c, h = Cfg(ev), R.hero
  local left = 0
  for _, k in ipairs(ev.pieces) do
    if not k.gone then
      local caught
      for _, e in ipairs(ev.brutes) do if not e.dead and not e.caught and Near(e.x, e.y, k.x, k.y, 1) then caught = e end end
      if caught then
        k.gone, caught.caught = true, true
        ev.caught = ev.caught + 1
        caught.stun = 2
        S.Hurt(R, caught, caught.maxhp * 0.3, "env:keg")
        Fx(R, k.x, k.y, "missile-explosion", 0.6, 1.5)
      elseif Near(h.x, h.y, k.x, k.y, 0.8) then
        k.gone = true
        Fx(R, k.x, k.y, "missile-explosion", 0.6, 1.5)
      else left = left + 1 end
    end
  end
  if ev.caught >= (c.elites or 3) then return "solved" end
  for _, e in ipairs(ev.brutes) do if e.dead and not e.caught then return "failed" end end
  if ev.caught + left < (c.elites or 3) then return "failed" end
  if ev.t > (c.time or 180) then return "failed" end
end
E15.decor = function(R, ev, emit)
  for _, k in ipairs(ev.pieces) do
    if not k.gone then emit("pool", k.x, k.y, 0.6, {0.8, 0.55, 0.25}, 0.35); emit("unit", "unit-runestone", k.x, k.y, 0.35, {0.6, 0.4, 0.25}, 1) end
  end
end

---------------------------------------------------------------------------
-- x16: a blast charged by standing still; circling globes; foes floated and helpless
---------------------------------------------------------------------------
K.s16.cd = function() return 0.3 end
K.s16.info = function(l) return ("charge up to 3 s standing still: %d damage, up to x5.5; moving, firebolts of %d"):format(30 + 8 * (l - 1), 14 + 3 * (l - 1)) end
K.s16.fire = function(R, l)
  local h = R.hero
  if not h.moving then return false end
  local t = S.Nearest(R, h.x, h.y, 9)
  if not t then return false end
  local c = R.charge or 0
  if c >= 0.5 then
    R.charge = 0
    Face(R, t)
    S.ShootAt(R, t.x, t.y, 9, {dmg = Spell(R, (30 + 8 * (l - 1)) * (1 + 1.5 * c)), radius = 0.4, life = 1.4, splash = (1 + 0.5 * c) * Area(R), missile = "missile-big-fire"})
    Sfx("fireball throw")
  elseif R.t >= (R.boltAt or 0) then
    R.boltAt = R.t + 1.2 - 0.05 * (l - 1)
    Face(R, t)
    for i = 1, 1 + (R.projBonus or 0) do
      S.ShootAt(R, t.x + (i - 1) * 0.4, t.y, 11, {dmg = Spell(R, 14 + 3 * (l - 1)), radius = 0.3, life = 1, missile = "missile-small-fire"})
    end
  else return false end
end
local function GlobeSpot(R, k) local a = R.t * 2 + k * 2 * PI / 3; return R.hero.x + cos(a) * 1.2, R.hero.y + sin(a) * 1.2 end
local function GlobeTick(R, dt)
  R.globes = R.globes or 3
  if R.globes < 3 then
    R.globeT = (R.globeT or 10) - dt
    if R.globeT <= 0 then R.globes, R.globeT = R.globes + 1, 10 end
  end
  R.globeBurn = (R.globeBurn or 0) - dt
  if R.globeBurn > 0 then return end
  R.globeBurn = 0.5
  local d = Spell(R, (8 + R.level) * 0.5)
  for k = 1, R.globes do
    local x, y = GlobeSpot(R, k)
    S.ForNear(R, x, y, 0.5, function(e) if not e.harmless then S.Hurt(R, e, d, "q16") end end)
  end
end
AB.a16 = {cd = 18,
  use = function(R)
    local h = R.hero
    local any = false
    S.ForNear(R, h.x, h.y, 6 * Area(R), function(e) if not e.boss and not e.harmless then e.floatT = R.t + 3; any = true end end)
    if not any then return false end
    Fx(R, h.x, h.y, "missile-normal-spell", 0.6, 6)
    Sfx("polymorph")
    return true
  end}

---------------------------------------------------------------------------
-- x17: a spin that heals by the foe; an elite's death mends you; every foe stunned
---------------------------------------------------------------------------
K.s17.cd = function(l) return 1.5 - 0.06 * (l - 1) end
K.s17.info = function(l) return ("%d damage around you; 1%% health back per foe hit (up to 5)"):format(26 + 6 * (l - 1)) end
K.s17.fire = function(R, l)
  local h = R.hero
  local n = 0
  local d = Dmg(R, 26 + 6 * (l - 1))
  S.ForNear(R, h.x, h.y, 1.8 * Area(R), function(e) if not e.harmless then n = n + 1; S.Hurt(R, e, d) end end)
  if n == 0 then return false end
  h.atkT = 0
  S.Heal(R, h.maxhp * 0.01 * min(5, n))
  Fx(R, h.x, h.y, "missile-whirlwind", 0.35, 1.8)
  Sfx("sword")
end
AB.a17 = {cd = 20,
  use = function(R)
    local h = R.hero
    S.ForNear(R, h.x, h.y, 12, function(e) if not e.harmless then e.stun = max(e.stun or 0, e.boss and 0.5 or 1.5) end end)
    Fx(R, h.x, h.y, "missile-exorcism", 0.7, 6)
    Sfx("holy vision")
    return true
  end}

---------------------------------------------------------------------------
-- x18: burning those who stay close; orbs from kills; a form that kills keep going
---------------------------------------------------------------------------
K.s18.cd = function() return 0.5 end
K.s18.info = function(l) return ("%d damage a half-second to foes touching you, +25%% each time they stay (up to x3)"):format(8 + 2 * (l - 1)) end
K.s18.fire = function(R, l)
  local h = R.hero
  local n = 0
  local base = Dmg(R, 8 + 2 * (l - 1))
  S.ForNear(R, h.x, h.y, 1.4 * Area(R), function(e)
    if e.harmless then return end
    if R.t - (e.burnSeen or -9) > 0.7 then e.burnN = 0 end
    e.burnSeen, e.burnN = R.t, min(8, (e.burnN or 0) + 1)
    n = n + 1
    S.Hurt(R, e, base * (1 + 0.25 * e.burnN))
  end)
  if n == 0 then return false end
end
AB.a18 = {cd = 30,
  use = function(R)
    R.formLeft = 8
    S.Recalc(R)
    Fx(R, R.hero.x, R.hero.y, "missile-death-and-decay", 0.8, 1.5)
    Sfx("bloodlust")
    return true
  end}

---------------------------------------------------------------------------
-- x19: the toughest foes set alight; flight; every burning foe heals
---------------------------------------------------------------------------
local function Burn(R, e, dps, secs, src)
  e.burnT, e.burnDps, e.burnSrc = R.t + secs, max(e.burnDps and e.burnT and e.burnT > R.t and e.burnDps or 0, dps), src
  if not e.burnListed then e.burnListed = true; R.burning = R.burning or {}; R.burning[#R.burning + 1] = e end
end
local function BurnTick(R, dt)
  local B = R.burning
  if not B then return end
  R.burnTick = (R.burnTick or 0) - dt
  local fire = R.burnTick <= 0
  if fire then R.burnTick = 0.5 end
  for i = #B, 1, -1 do
    local e = B[i]
    if e.dead or e.burnT <= R.t then e.burnListed = nil; table.remove(B, i)
    elseif fire then S.Hurt(R, e, e.burnDps * 0.5, e.burnSrc) end
  end
end
K.s19.cd = function(l) return 1.6 - 0.07 * (l - 1) end
K.s19.info = function(l) return ("sets the %d toughest foes in reach alight: %d a second for 4 s"):format(3, 10 + 2.5 * (l - 1)) end
K.s19.fire = function(R, l)
  local h = R.hero
  local list = {}
  S.ForNear(R, h.x, h.y, 9, function(e) if not e.harmless then list[#list + 1] = e end end)
  if #list == 0 then return false end
  table.sort(list, function(a, b) return a.hp > b.hp end)
  for i = 1, min(#list, 3 + (R.projBonus or 0)) do
    local e = list[i]
    Burn(R, e, Spell(R, 10 + 2.5 * (l - 1)), 4, R.src or "sk:s19")
    Fx(R, e.x, e.y, "missile-small-fire", 0.4)
  end
  Face(R, list[1])
  Sfx("fireball throw")
end
AB.a19 = {cd = 18,
  use = function(R)
    local h = R.hero
    local n = 0
    local d = Spell(R, 15 + 2 * R.level)
    S.ForNear(R, h.x, h.y, 4 * Area(R), function(e) if not e.harmless then n = n + 1; Burn(R, e, d, 4, "ab:a19") end end)
    local burning = 0
    for _, e in ipairs(R.burning or {}) do if not e.dead and e.burnT > R.t then burning = burning + 1 end end
    S.Heal(R, h.maxhp * min(0.3, 0.03 * burning))
    Fx(R, h.x, h.y, "missile-big-fire", 0.7, 4)
    Sfx("fireball hit")
    return true
  end}

---------------------------------------------------------------------------
-- x20: portals; cooldowns that run when alone; a flight that lands in a burst
---------------------------------------------------------------------------
K.s20.cd = function(l) return 4.5 - 0.2 * (l - 1) end
K.s20.info = function(l) return ("a pair of portals for 4 s; foes stepping in come out far behind, hurt for %d"):format(25 + 6 * (l - 1)) end
K.s20.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  local dx, dy = t.x - h.x, t.y - h.y
  local d = max(0.01, sqrt(dx * dx + dy * dy))
  local ux, uy = dx / d, dy / d
  local ax, ay = Clamp(h.x + ux * min(d, 2.5)), Clamp(h.y + uy * min(d, 2.5))
  R.portals = R.portals or {}
  if #R.portals >= 2 then table.remove(R.portals, 1) end
  R.portals[#R.portals + 1] = {ax = ax, ay = ay, bx = Clamp(ax + ux * 6), by = Clamp(ay + uy * 6), t = 4, r = 0.9 * Area(R),
                               dmg = Spell(R, 25 + 6 * (l - 1)), sent = {}, src = R.src or "sk:s20"}
  Sfx("polymorph")
end
local function PortalTick(R, dt)
  local PT = R.portals
  if not PT then return end
  for i = #PT, 1, -1 do
    local p = PT[i]
    p.t = p.t - dt
    if p.t <= 0 then table.remove(PT, i)
    else
      S.ForNear(R, p.ax, p.ay, p.r, function(e)
        if p.sent[e] or e.boss or e.harmless or e.eventPiece then return end
        p.sent[e] = true
        e.x, e.y = p.bx + (random() - 0.5), p.by + (random() - 0.5)
        S.Hurt(R, e, p.dmg, p.src)
      end)
    end
  end
end
AB.a20 = {cd = 16,
  use = function(R)
    R.flyLeft = 4
    S.Recalc(R)
    Fx(R, R.hero.x, R.hero.y, "missile-normal-spell", 0.5)
    Sfx("polymorph")
    return true
  end}

-- their hooks
Wrap("RosterRecalc", function(prev, R)
  if prev then prev(R) end
  if R.formLeft then R.speedMul, R.dmgMul, R.areaMul = R.speedMul * 1.3, R.dmgMul * 1.5, (R.areaMul or 1) * 1.3; R.hero.size = 1.35 end
  if R.flyLeft then R.speedMul = R.speedMul * 1.6 end
end)
Wrap("RosterHurt", function(prev, R, e, dmg, src)
  if prev then dmg = prev(R, e, dmg, src) end
  if (e.floatT or 0) > R.t then dmg = dmg * 1.5 end
  return dmg
end)
Wrap("KitKill", function(prev, R, e)
  if prev then prev(R, e) end
  if not Mine(R) then return end
  local h, p = R.hero, P(R)
  if p == "q17" and e.elite and Near(e.x, e.y, h.x, h.y, 4) then S.Heal(R, h.maxhp); Fx(R, h.x, h.y, "missile-heal-effect", 0.8, 1.5) end
  if p == "q18" and random() < 0.12 then
    R.orbs = R.orbs or {}
    if #R.orbs < 8 then R.orbs[#R.orbs + 1] = {x = e.x, y = e.y, t = 10} end
  end
  if R.formLeft then R.formLeft = min(15, R.formLeft + 0.5) end
  if (e.burnT or 0) > R.t and P(R) == "q19" then S.Heal(R, h.maxhp * 0.01) end
end)
Wrap("KitHold", function(prev, R, e, dt)
  if prev and prev(R, e, dt) then return true end
  return (e.floatT or 0) > R.t
end)
Wrap("KitCalm", function(prev, R, e)
  if prev and prev(R, e) then return true end
  return (e.floatT or 0) > R.t
end)
Wrap("KitHeroHurt", function(prev, R, dmg)
  if prev then dmg = prev(R, dmg) end
  if dmg <= 0 then return dmg end
  local h, p = R.hero, P(R)
  if R.flyLeft then return 0 end
  if p == "q19" and R.attacker and not R.attacker.ranged and random() < 1 / 3 then return 0 end
  if p == "q16" and (R.globes or 0) > 0 then
    local k = R.globes
    local x, y = GlobeSpot(R, k)
    R.globes = k - 1
    local d = Spell(R, 20 + 3 * R.level)
    S.ForNear(R, x, y, 1.5 * Area(R), function(e) if not e.harmless then S.Hurt(R, e, d, "q16") end end)
    Fx(R, x, y, "missile-small-fire", 0.5, 1.5)
    return 0
  end
  return dmg
end)
Wrap("KitTick", function(prev, R, dt)
  if prev then prev(R, dt) end
  if not Mine(R) then return end
  local h, p = R.hero, P(R)
  if R.H.skill == "s16" then
    if h.moving or h.dashT then R.stillFor = 0 else
      R.stillFor = (R.stillFor or 0) + dt
      if R.stillFor > 0.15 then R.charge = min(3, (R.charge or 0) + dt) end
    end
  end
  if p == "q16" then GlobeTick(R, dt) end
  BurnTick(R, dt)
  PortalTick(R, dt)
  if R.orbs then
    for i = #R.orbs, 1, -1 do
      local o = R.orbs[i]
      o.t = o.t - dt
      if Near(h.x, h.y, o.x, o.y, 0.8) then R.abilityCD = max(0, (R.abilityCD or 0) - 2); table.remove(R.orbs, i)
      elseif o.t <= 0 then table.remove(R.orbs, i) end
    end
  end
  if R.formLeft then
    R.formLeft = R.formLeft - dt
    if R.formLeft <= 0 then R.formLeft, h.size = nil, nil; S.Recalc(R) end
  end
  if R.flyLeft then
    R.flyLeft = R.flyLeft - dt
    if R.flyLeft <= 0 then
      R.flyLeft = nil
      S.Recalc(R)
      local d = Spell(R, 40 + 5 * R.level)
      S.ForNear(R, h.x, h.y, 3 * Area(R), function(e) if not e.harmless then S.Hurt(R, e, d, "ab:a20") end end)
      Fx(R, h.x, h.y, "missile-normal-spell", 0.6, 3)
    end
  end
  if p == "q20" and not S.Nearest(R, h.x, h.y, 6) then
    for id in pairs(R.cds) do R.cds[id] = R.cds[id] - dt end
    R.abilityCD = max(0, (R.abilityCD or 0) - dt)
  end
end)
do
  local decor = S.KitDecor
  S.KitDecor = function(R, emit)
    decor(R, emit)
    local h = R.hero
    if (R.charge or 0) > 0 then emit("pool", h.x, h.y, 0.4 + 0.25 * R.charge, {1, 0.55, 0.2}, 0.15 + 0.1 * R.charge) end
    if R.H.passive == "q16" then for k = 1, R.globes or 0 do local x, y = GlobeSpot(R, k); emit("pool", x, y, 0.35, {0.5, 1, 0.4}, 0.7) end end
    for _, o in ipairs(R.orbs or {}) do emit("pool", o.x, o.y, 0.35, {0.5, 1, 0.3}, 0.65) end
    if R.formLeft then emit("pool", h.x, h.y, 1.3, {0.4, 0.9, 0.3}, 0.3) end
    if R.flyLeft then emit("pool", h.x, h.y, 0.9, {0.5, 0.45, 0.8}, 0.4) end
    for _, p in ipairs(R.portals or {}) do
      emit("pool", p.ax, p.ay, p.r, {0.6, 0.45, 1}, 0.45)
      emit("pool", p.bx, p.by, p.r, {0.6, 0.45, 1}, 0.3)
    end
    if R.H.skill == "s18" then emit("pool", h.x, h.y, 1.4 * (R.areaMul or 1), {0.45, 0.9, 0.35}, 0.12) end
  end
end

---------------------------------------------------------------------------
-- their arena events
---------------------------------------------------------------------------
-- p16: a bird flies a loop; stay close to it for fifteen seconds
local E16 = S.AddPuzzle("p16", "x16")
E16.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  x, y = max(9, min(S.ARENA - 9, x)), max(9, min(S.ARENA - 9, y))
  ev.pieces = {{kind = "loop", x = x, y = y}, {kind = "bird", x = x + 5, y = y, a = 0}}
  ev.held = 0
end
E16.tick = function(R, ev, dt)
  local c, h = Cfg(ev), R.hero
  local o, b = ev.pieces[1], ev.pieces[2]
  local r = c.r or 5
  b.a = b.a + dt * (c.speed or 1.5) / r
  b.x, b.y = o.x + cos(b.a) * r, o.y + sin(b.a) * r
  if Near(h.x, h.y, b.x, b.y, c.near or 1.5) then ev.held = ev.held + dt else ev.held = 0 end
  if ev.held >= (c.hold or 15) then return "solved" end
  if ev.t > (c.time or 150) then return "failed" end
end
E16.decor = function(R, ev, emit)
  local o, b = ev.pieces[1], ev.pieces[2]
  local r = Cfg(ev).r or 5
  for k = 0, 15 do local a = k * PI / 8; emit("pool", o.x + cos(a) * r, o.y + sin(a) * r, 0.3, {1, 0.5, 0.2}, 0.2) end
  emit("pool", b.x, b.y, 0.6, {1, 0.6, 0.2}, 0.35 + 0.4 * min(1, ev.held / (Cfg(ev).hold or 15)))
  emit("unit", "unit-daemon", b.x, b.y, 0.6, {1, 0.6, 0.25}, 1)
end

-- p17: the dead, one after another; kill only them
local E17 = S.AddPuzzle("p17", "x17")
E17.spawn = function(R, ev)
  ev.pieces = {{kind = "count", x = R.hero.x, y = R.hero.y}}
  ev.n, ev.out, ev.nextAt = 0, 0, 0
end
E17.kill = function(R, ev, e)
  if e.eventPiece and e.kind == "skeleton" then ev.n = ev.n + 1 else ev.spoilt = true end
end
E17.tick = function(R, ev)
  local c, h = Cfg(ev), R.hero
  if ev.spoilt then return "failed" end
  local need = c.dead or 13
  if ev.n >= need then return "solved" end
  if ev.out < need and ev.t >= ev.nextAt then
    ev.out, ev.nextAt = ev.out + 1, ev.t + (c.gap or 2.5)
    local x, y = S.EventSpot(R, h.x, h.y, 5, 7)
    local e = S.Spawn(R, "skeleton", x, y)
    e.tint = {0.85, 0.85, 1}
  end
  if ev.t > (c.time or 150) then return "failed" end
end

-- p18: three posts; stand in each one's fire for five seconds
local E18 = S.AddPuzzle("p18", "x18")
E18.spawn = function(R, ev)
  ev.pieces = {}
  local placed = {}
  for i = 1, 3 do
    local x, y
    for _ = 1, 60 do
      x, y = S.EventSpot(R)
      local ok = true
      for _, q in ipairs(placed) do if Near(x, y, q[1], q[2], 8) then ok = false end end
      if ok then break end
    end
    placed[#placed + 1] = {x, y}
    ev.pieces[i] = {kind = "post", x = x, y = y, held = 0}
  end
end
E18.tick = function(R, ev, dt)
  local c, h = Cfg(ev), R.hero
  local left = 0
  for _, p in ipairs(ev.pieces) do
    if p.held < (c.hold or 5) then
      left = left + 1
      if Near(h.x, h.y, p.x, p.y, c.r or 1.2) then
        p.held = p.held + dt
        p.burnAt = (p.burnAt or 0) - dt
        if p.burnAt <= 0 then p.burnAt = 0.5; S.HurtHero(R, h.maxhp * (c.burn or 0.03), "env:fire") end
      end
    end
  end
  if left == 0 then return "solved" end
  if ev.t > (c.time or 180) or R.over then return "failed" end
end
E18.decor = function(R, ev, emit)
  local c = Cfg(ev)
  for _, p in ipairs(ev.pieces) do
    local done = p.held >= (c.hold or 5)
    emit("pool", p.x, p.y, c.r or 1.2, done and {0.3, 0.4, 0.3} or {0.45, 1, 0.3}, done and 0.2 or 0.35 + 0.3 * p.held / (c.hold or 5))
    emit("unit", "unit-runestone", p.x, p.y, 0.45, {0.4, 0.8, 0.35}, 1)
  end
end

-- p19: three holders; once the first falls, the others within ten seconds
local E19 = S.AddPuzzle("p19", "x19")
E19.spawn = function(R, ev)
  local c = Cfg(ev)
  ev.pieces, ev.holders = {}, {}
  local placed = {}
  for i = 1, 3 do
    local x, y
    for _ = 1, 60 do
      x, y = S.EventSpot(R)
      local ok = true
      for _, q in ipairs(placed) do if Near(x, y, q[1], q[2], c.apart or 12) then ok = false end end
      if ok then break end
    end
    placed[#placed + 1] = {x, y}
    local e = S.Spawn(R, "grunt", x, y, c.hp or 3)
    e.elite = true
    ev.holders[i] = e
    ev.pieces[i] = {kind = "chain", x = x, y = y, ent = e}
  end
end
E19.tick = function(R, ev)
  local c = Cfg(ev)
  local dead = 0
  for _, pc in ipairs(ev.pieces) do
    local e = pc.ent
    if e.dead then dead = dead + 1 else pc.x, pc.y = e.x, e.y end
  end
  if dead > 0 and not ev.first then ev.first = ev.t end
  if dead >= #ev.pieces then return "solved" end
  if ev.first and ev.t - ev.first > (c.window or 10) then return "failed" end
  if ev.t > (c.time or 240) then return "failed" end
end
E19.decor = function(R, ev, emit)
  for _, pc in ipairs(ev.pieces) do if not pc.ent.dead then emit("pool", pc.x, pc.y, 0.8, {1, 0.4, 0.3}, 0.3) end end
end

-- p20: where you stood; three marks, then back to them newest first
local E20 = S.AddPuzzle("p20", "x20")
E20.spawn = function(R, ev)
  ev.pieces = {}
end
E20.tick = function(R, ev)
  local c, h = Cfg(ev), R.hero
  local gap = c.gap or 10
  local n = #ev.pieces
  if n < 3 and ev.t >= n * gap then
    ev.pieces[n + 1] = {kind = "trace", x = h.x, y = h.y, rank = 3 - n}
    return
  end
  if ev.t < 3 * gap then return end
  ev.next = ev.next or 1
  for _, m in ipairs(ev.pieces) do
    if not m.lit and Near(h.x, h.y, m.x, m.y, 0.8) then
      if m.rank ~= ev.next then return "failed" end
      m.lit, ev.next = true, ev.next + 1
      if ev.next > 3 then return "solved" end
    end
  end
  if ev.t > 3 * gap + (c.time or 25) then return "failed" end
end
E20.decor = function(R, ev, emit)
  local on = ev.t >= 3 * (Cfg(ev).gap or 10)
  for _, m in ipairs(ev.pieces) do emit("pool", m.x, m.y, 0.6, m.lit and {0.8, 0.7, 1} or {0.55, 0.45, 0.85}, m.lit and 0.55 or (on and 0.4 or 0.12)) end
end

-- names and words for the abilities and passives
do
  local C = S.Codex and S.Codex() or {}
  for id in pairs(MINE) do
    local n = id:sub(2)
    local t = C[id]
    local ab = AB["a" .. n]
    if t and ab and t.ability then ab.name, ab.short, ab.desc = t.ability.name, t.ability.short, t.ability.desc end
    if t and S.PASSIVE_INFO and t.passive then S.PASSIVE_INFO["q" .. n] = {name = t.passive.name, desc = t.passive.desc} end
  end
end
for k, v in pairs({x06 = {"toughest-sunder", "hurt-rage-stacks", "shout-weaken"},
                   x07 = {"spitting-wards", "charm-harmless", "cant-die-window"},
                   x08 = {"split-on-hit", "night-cycle", "heal-burn-pool"},
                   x09 = {"spiral-bursts", "still-sleep", "lift-drop"},
                   x10 = {"two-form-weapon", "form-cycle", "sprint-bowl"},
                   x11 = {"sweeping-beam", "spirit-revive", "soak-burst-shell"},
                   x12 = {"halo-out-and-back", "random-blessing", "time-rewind"},
                   x13 = {"sticking-pull-burst", "high-health-guard", "rooted-sanctuary"},
                   x14 = {"speed-tap", "dodge-missiles", "hunters-mark-homing"},
                   x15 = {"stomp-slow", "cup-pickup", "bolt-stun-blast"},
                   x16 = {"still-charge-release", "orbit-globes", "mass-float-vulnerable"},
                   x17 = {"spin-heal-per-hit", "elite-death-fullheal", "screen-stun"},
                   x18 = {"contact-burn-ramp", "kill-orbs-cd", "kill-extend-form"},
                   x19 = {"scorch-toughest-burn", "melee-miss-flying", "burn-count-heal"},
                   x20 = {"portal-displace", "lonely-cooldowns", "flight-landing-burst"}}) do S.MECHANICS[k] = v end
