-- TidesAloft Survivors: the six round bosses. Each has moves with a warning on the ground first,
-- so a hero who reads them takes little, and gap closers, so none can be kited forever.
local ADDON, ns = ...
local S = ns.SURV
local floor, min, max, random = math.floor, math.min, math.max, math.random
local sqrt, cos, sin, atan2, PI = math.sqrt, math.cos, math.sin, math.atan2, math.pi

local function Clamp(v) return max(0.5, min(S.ARENA - 0.5, v)) end
local function Inside(v) return max(6, min(S.ARENA - 6, v)) end

-- hp is a multiple of an elite of the current wave
S.ROUND_BOSSES = {
  {kind = "ogre",        name = "Ogre Brute",      hp = 2.5, size = 2.0, cd = 3.5, moves = {"charge", "slam"}},
  {kind = "axethrower",  name = "Troll Axelord",   hp = 7,   size = 1.8, cd = 3.0, moves = {"fan", "fan", "blink"}},
  {kind = "deathknight", name = "Death Knight",    hp = 9.5, size = 1.8, cd = 3.5, moves = {"decay", "coil", "raise"}},
  {kind = "goblin",      name = "Goblin Bombardier", hp = 13,  size = 1.8, cd = 3.5, moves = {"bombard", "sappers"}},
  {kind = "daemon",      name = "Daemon",          hp = 15,  size = 2.0, cd = 3.0, moves = {"teleport", "cone"}, flies = true},
  {kind = "dragon",      name = "Dragon",          hp = 18,  size = 2.2, cd = 3.5, moves = {"breath", "breath", "dive"}, flies = true},
}
S.BOSS_ENRAGE = 90       -- seconds into the fight
-- on top of the tier's own health and damage: harder tiers make the boss the wall
S.BOSS_TIER = {hp = {1, 2.2, 2.8, 3.5, 5, 24}, dmg = {1, 1.4, 1.5, 1.5, 1.55, 1.9}}
-- (the tier's extra grows over the run: none on round 1's boss, all of it on round 6's)
function S.BossTierMul(R, kind)
  local m = S.BOSS_TIER[kind][R.tier or 1]
  local f = ((R.round or 1) - 1) / (S.ROUNDS - 1)
  if kind == "dmg" then f = f ^ 1.5 end   -- (the hits grow mostly in the late rounds)
  return 1 + (m - 1) * f
end
S.BOSS_TIER_POW = 0.6
S.ENRAGE_STEP, S.ENRAGE_GROW = 15, 0.2   -- past the enrage, every 15 s it hits 25% harder
S.BOSS_ENRAGE_SPEED = 1.4
S.BOSS_ENRAGE_CD = 0.6

-- a boss hit: a flat part by round, and a share of the hero's health, so a tough hero still feels it
S.BOSS_HIT_SHARE = 0.08
function S.BossDmg(R)
  local e = R.boss
  local rage = 1
  if e and e.enraged then rage = 1 + S.ENRAGE_GROW * floor(max(0, (R.bossT or 0) - S.BOSS_ENRAGE) / S.ENRAGE_STEP) end
  -- (the tier's own foe damage applies in HurtHero; a boss takes only the square root of it)
  local fd = R.T and R.T.foeDmg or 1
  return (12 + 6 * (R.round or 1) + S.BOSS_HIT_SHARE * (R.hero.maxhp or 100)) * S.BossTierMul(R, "dmg") * rage / math.sqrt(fd)
end
function S.BossCdMul(e) return e.enraged and S.BOSS_ENRAGE_CD or 1 end

function S.BossEnrage(e)
  if e.enraged then return end
  e.enraged = true
  e.speed = e.speed * S.BOSS_ENRAGE_SPEED
end

function S.SpawnRoundBoss(R)
  local B = S.ROUND_BOSSES[R.round or 1] or S.ROUND_BOSSES[1]
  local h = R.hero
  local w = S.WAVES[min(#S.WAVES, floor((R.pace or R.t) / 60) + 1)]
  local a = random() * 2 * PI
  local x, y = Inside(h.x + cos(a) * 10), Inside(h.y + sin(a) * 10)
  -- harder tiers make a boss tougher, but less than they make the horde (one target, not a crowd)
  -- (Spawn applies the tier's health; a boss takes it to the power S.BOSS_TIER_POW instead)
  local th = R.T and R.T.hpMul or 1
  local e = S.Spawn(R, B.kind, x, y, (w.hpMul or 1) * S.ELITE.hpMul * B.hp * S.BossTierMul(R, "hp") * th ^ (S.BOSS_TIER_POW - 1))
  e.x, e.y = x, y   -- (Spawn clamps only to the edge)
  e.elite, e.boss, e.size = true, "round", B.size
  e.roundBoss, e.B = R.round or 1, B
  e.moveT, e.moveI = 2, 0
  e.flies = B.flies
  e.speed = max(e.speed, R.hero.speed * (R.speedMul or 1) * 0.85)   -- a boss keeps up: no kiting it forever
  if B.kind == "ogre" and (R.tier or 1) >= 6 then e.bounce = true end
  if B.kind == "dragon" then e.pulses = (R.tier or 1) >= 6 and 2 or 1 end
  if S.OnBoss then S.OnBoss(R, e) end
  return e
end

---------------------------------------------------------------------------
-- move helpers
---------------------------------------------------------------------------
local function Aim(e, h)
  local dx, dy = h.x - e.x, h.y - e.y
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then return 1, 0, 0 end
  return dx / d, dy / d, d
end

local function Line(R, x, y, ux, uy, len, step, r, delay, dmg, kind, stagger)
  local n = floor(len / step)
  for i = 1, n do
    local px, py = x + ux * i * step, y + uy * i * step
    if px > 0 and py > 0 and px < S.ARENA and py < S.ARENA then
      S.Danger(R, px, py, r, delay + (stagger or 0) * i, dmg, 0, kind)
    end
  end
end

local function Zone(R, x, y, r, life, dps)
  local Z = R.zones
  Z[#Z + 1] = {x = Clamp(x), y = Clamp(y), r = r, t = 0, life = life, dps = dps, boss = true}
end

local function FoeShot(R, e, ux, uy, sp, extra)
  local s = {x = e.x, y = e.y, vx = ux * sp, vy = uy * sp, foe = true, life = 5, heroDmg = S.BossDmg(R) * 0.7,
             missile = e.u.missile or "missile-axe", radius = 0.3, from = e.kind}
  for k, v in pairs(extra or {}) do s[k] = v end
  return S.Shot(R, s)
end

local MOVES = {}

-- ogre: a line on the ground, a wind-up, then he runs it
function MOVES.charge(R, e)
  local h = R.hero
  local ux, uy = Aim(e, h)
  Line(R, e.x, e.y, ux, uy, 12, 1.2, 1.0, 1.1, S.BossDmg(R), "charge")
  e.charge = 1.15
  e.act = {kind = "dash", wait = 1.15, t = 0.5, vx = ux * 24, vy = uy * 24}
end
function MOVES.slam(R, e)
  local h = R.hero
  S.Danger(R, h.x, h.y, 1.8, 1.3, S.BossDmg(R) * 1.2, 0, "slam")
  Zone(R, h.x, h.y, 1.4, 20 + S.ZONE.fade, 3 + R.round)   -- the crack stays
  e.charge = 1.2
end

-- troll: a fan of axes that bounce off the walls; and a blink behind you with a whirl
function MOVES.fan(R, e)
  local h = R.hero
  local ux, uy = Aim(e, h)
  local a0 = atan2(uy, ux)
  for k = -3, 3 do
    local a = a0 + k * 0.2
    FoeShot(R, e, cos(a), sin(a), 6, {wallBounce = 2, life = 7})
  end
  e.charge = 0.4
end
function MOVES.blink(R, e)
  local h = R.hero
  local ux, uy = Aim(e, h)
  e.x, e.y = Clamp(h.x + ux * 2.5), Clamp(h.y + uy * 2.5)
  e.ox, e.oy = e.x, e.y
  S.Danger(R, e.x, e.y, 3.0, 1.0, S.BossDmg(R), 0, "whirl")
  e.charge = 1.0
end

-- death knight: rot on your trail, coils that follow you, the dead rise
function MOVES.decay(R, e) e.act = {kind = "decay", t = 6, next = 0} end
function MOVES.coil(R, e)
  local h = R.hero
  local ux, uy = Aim(e, h)
  local a0 = atan2(uy, ux)
  for k = -1, 1 do
    local a = a0 + k * 0.6
    FoeShot(R, e, cos(a), sin(a), 4.5, {home = h, turn = 1.2, life = 5, missile = "missile-death-coil"})
  end
  e.charge = 0.5
end
function MOVES.raise(R, e)
  for k = 1, 4 do
    local a = k / 4 * 2 * PI
    local s = S.Spawn(R, "skeleton", e.x + cos(a) * 2, e.y + sin(a) * 2, 2)
    s.raised, s.bossAdd = true, true
  end
  e.charge = 0.6
end

-- goblin: bombardment patterns, and sappers that run to where you will be
function MOVES.bombard(R, e)
  local h = R.hero
  local dmg = S.BossDmg(R)
  local p = random(3)
  if p == 1 then          -- a line through you, across your path
    local a = random() * PI
    Line(R, h.x - cos(a) * 9, h.y - sin(a) * 9, cos(a), sin(a), 18, 1.5, 1.1, 1.2, dmg, "bomb", 0.03)
  elseif p == 2 then      -- a cross
    Line(R, h.x - 9, h.y, 1, 0, 18, 1.5, 1.0, 1.2, dmg, "bomb")
    Line(R, h.x, h.y - 9, 0, 1, 18, 1.5, 1.0, 1.4, dmg, "bomb")
  else                    -- a closing ring: get out early, or slip a gap
    for k = 0, 11 do
      local a = k / 12 * 2 * PI
      S.Danger(R, h.x + cos(a) * 4, h.y + sin(a) * 4, 1.1, 1.3, dmg, 0, "bomb")
      S.Danger(R, h.x + cos(a + 0.26) * 2.2, h.y + sin(a + 0.26) * 2.2, 1.0, 2.1, dmg, 0, "bomb")
    end
    S.Danger(R, h.x, h.y, 1.4, 2.7, dmg, 0, "bomb")
  end
  e.charge = 0.6
end
function MOVES.sappers(R, e)
  local h = R.hero
  local vx, vy = h.vx or 0, h.vy or 0
  for k = 1, 3 do
    local a = random() * 2 * PI
    local lead = 0.6 + 0.3 * k
    S.Danger(R, h.x + vx * lead + cos(a) * 0.8, h.y + vy * lead + sin(a) * 0.8, 1.3, 1.0 + 0.3 * k, S.BossDmg(R), 0, "sapper")
  end
  e.charge = 0.5
end

-- daemon: appears beside you and breathes fire in a cone
local function Cone(R, e, ux, uy)
  local a0 = atan2(uy, ux)
  for _, dist in ipairs({1.5, 3.0, 4.5}) do
    for k = -1, 1 do
      local a = a0 + k * 0.22
      S.Danger(R, e.x + cos(a) * dist, e.y + sin(a) * dist, 1.0, 1.3, S.BossDmg(R), 0, "fire")
    end
  end
  e.charge = 1.3
end
function MOVES.teleport(R, e)
  local h = R.hero
  local a = random() * 2 * PI
  e.x, e.y = Clamp(h.x + cos(a) * 3.5), Clamp(h.y + sin(a) * 3.5)
  e.ox, e.oy = e.x, e.y
  local ux, uy = Aim(e, h)
  Cone(R, e, ux, uy)
end
function MOVES.cone(R, e)
  local ux, uy, d = Aim(e, R.hero)
  if d > 6 then return MOVES.teleport(R, e) end
  Cone(R, e, ux, uy)
end

-- dragon: breath sweeps across the field; dives once it has taken to the air
function MOVES.breath(R, e)
  local h = R.hero
  local horiz = random() < 0.5
  -- a row across the field through the hero, sweeping from one side
  local sx, sy = horiz and max(1, h.x - 12) or h.x, horiz and h.y or max(1, h.y - 12)
  Line(R, sx - (horiz and 1.5 or 0), sy - (horiz and 0 or 1.5), horiz and 1 or 0, horiz and 0 or 1, 25, 1.5, 1.1, 1.0, S.BossDmg(R), "breath", 0.04)
  e.charge = 1.0
end
function MOVES.dive(R, e)
  if not e.phase2 then return MOVES.breath(R, e) end
  local h = R.hero
  S.Danger(R, h.x, h.y, 1.8, 1.4, S.BossDmg(R) * 1.3, 0, "dive")
  e.act = {kind = "dive", t = 1.4, x = h.x, y = h.y}
  e.aloft = 1.4
end

---------------------------------------------------------------------------
-- the tick
---------------------------------------------------------------------------
local function Act(R, e, dt)
  local A = e.act
  local h = R.hero
  if A.kind == "dash" then
    if A.wait > 0 then A.wait = A.wait - dt; return end
    A.t = A.t - dt
    local nx, ny = e.x + A.vx * dt, e.y + A.vy * dt
    if e.bounce then
      if nx < 0.5 or nx > S.ARENA - 0.5 then A.vx = -A.vx; A.t = A.t + 0.15 end
      if ny < 0.5 or ny > S.ARENA - 0.5 then A.vy = -A.vy; A.t = A.t + 0.15 end
    end
    e.x, e.y = Clamp(nx), Clamp(ny)
    e.charge = 0.1
    local dx, dy = h.x - e.x, h.y - e.y
    if not A.hit and dx * dx + dy * dy < 1.0 then A.hit = true; S.HurtHero(R, S.BossDmg(R), e.kind) end
    if A.t <= 0 then e.act = nil; e.charge = 0.6 end
  elseif A.kind == "decay" then
    A.t, A.next = A.t - dt, A.next - dt
    if A.next <= 0 then A.next = 1; Zone(R, h.x, h.y, 1.5, 8, 4 + R.round) end
    if A.t <= 0 then e.act = nil end
  elseif A.kind == "dive" then
    A.t = A.t - dt
    e.charge = 0.1
    if A.t <= 0 then e.x, e.y = Clamp(A.x), Clamp(A.y); e.ox, e.oy = e.x, e.y; e.act = nil; e.charge = 0.5 end
  else
    e.act = nil
  end
end

local function Lava(R, dt)
  local L = R.lava
  L.t = L.t + dt
  L.r = max(L.r1, L.r0 - (L.r0 - L.r1) * L.t / L.dur)
  local h = R.hero
  local dx, dy = h.x - L.x, h.y - L.y
  if not R.god and h.hp > 0 and dx * dx + dy * dy > L.r * L.r and (h.safe or 0) <= R.t then
    h.hp = max(0, h.hp - L.dps * (1 - (R.avoid or 0)) * dt)
  end
  L.pulseT = (L.pulseT or 6) - dt
  if L.pulseT <= 0 then
    L.pulseT = 10
    for p = 1, L.pulses do   -- a ring of fire rolls in from the edge
      local rr = L.r - 1.5 - (p - 1) * 2.5
      for k = 0, 15 do
        local a = k / 16 * 2 * PI
        S.Danger(R, L.x + cos(a) * rr, L.y + sin(a) * rr, 1.1, 1.2 + (p - 1) * 0.8, S.BossDmg(R), 0, "lava")
      end
    end
  end
end

function S.BossTick(R, e, dt)
  if R.lava then Lava(R, dt) end
  if not e or e.dead or not e.B then return end
  if (R.bossT or 0) >= S.BOSS_ENRAGE then S.BossEnrage(e) end
  if e.aloft then e.aloft = e.aloft - dt; if e.aloft <= 0 then e.aloft = nil end end
  -- the dragon's phases
  if e.B.kind == "dragon" then
    if not e.phase2 and e.hp <= e.maxhp * 0.66 then
      e.phase2 = true
      e.aloft = 3
      e.moveT = 3
    end
    if not e.phase3 and e.hp <= e.maxhp * 0.5 then
      e.phase3 = true
      local h = R.hero
      R.lava = {x = max(14, min(S.ARENA - 14, h.x)), y = max(14, min(S.ARENA - 14, h.y)), r0 = 30, r1 = 12, r = 30,
                t = 0, dur = 40, dps = 6 + R.round, pulses = e.pulses or 1}
    end
  end
  if e.act then Act(R, e, dt); return end
  e.moveT = e.moveT - dt
  if e.moveT > 0 or (e.aloft and not e.act) then return end
  local B = e.B
  local name
  -- the troll blinks when you crowd him
  local h = R.hero
  local dx, dy = h.x - e.x, h.y - e.y
  if B.kind == "axethrower" and dx * dx + dy * dy < 9 then name = "blink"
  else
    e.moveI = e.moveI % #B.moves + 1
    name = B.moves[e.moveI]
  end
  MOVES[name](R, e)
  e.lastMove = name
  e.moveT = B.cd * S.BossCdMul(e)
  -- below half health it starts a second move as the first lands
  if e.hp < e.maxhp * 0.5 and not e.act and B.kind ~= "axethrower" then
    e.moveT = e.moveT * 0.75
  end
end
S.BOSS_MOVES = MOVES
