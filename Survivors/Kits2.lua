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
for i = 6, 10 do MINE[("x%02d"):format(i)] = true end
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
local function Wrap(name, fn)
  local prev = S[name]
  S[name] = function(...) return fn(prev, ...) end
end

Wrap("RosterStart", function(prev, R)
  if prev then prev(R) end
  if not Mine(R) then return end
  R.roster = true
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
                   x10 = {"two-form-weapon", "form-cycle", "sprint-bowl"}}) do S.MECHANICS[k] = v end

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
