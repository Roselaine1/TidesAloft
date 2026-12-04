-- TidesAloft Survivors: what makes each hero play differently — passives that grow, and their Space ability
local ADDON, ns = ...
local S = ns.SURV
local R_ = ns.R
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, atan2, PI = math.cos, math.sin, math.atan2, math.pi

local function Sfx(name, loud) if S.Sfx then S.Sfx(name, loud) end end
local function Toward(R, tx, ty)
  local h = R.hero
  local dx, dy = (tx or h.x) - h.x, (ty or h.y) - h.y
  local d = sqrt(dx * dx + dy * dy)
  return dx, dy, d
end

---------------------------------------------------------------------------
-- passives
---------------------------------------------------------------------------
-- spells grow with the mage's level
function S.SpellMul(R)
  if R.H.passive == "arcane" then return 1 + 0.03 * (R.level or 1) end
  return 1
end

-- run every step, before Recalc: timers, momentum, regeneration, allies
function S.HeroTick(R, dt)
  local h, p = R.hero, R.H.passive
  if S.KitTick then S.KitTick(R, dt) end
  if R.spec then S.SpecTick(R, dt) end
  if R.roster then S.RosterTick(R, dt) end
  if R.abilityCD and R.abilityCD > 0 then R.abilityCD = max(0, R.abilityCD - dt) end
  if R.berserkT then R.berserkT = R.berserkT - dt; if R.berserkT <= 0 then R.berserkT = nil end end
  if p == "bloodlust" and R.lust then
    for i = #R.lust, 1, -1 do if R.lust[i] <= R.t then table.remove(R.lust, i) end end
  elseif p == "momentum" then
    -- builds to full over 3 s of moving, drains in 0.5 s when standing
    if h.moving then R.momentum = min(1, (R.momentum or 0) + dt / 3)
    else R.momentum = max(0, (R.momentum or 0) - dt * 2) end
  elseif p == "ricochet" then
    if h.hp < h.maxhp * 0.5 and h.hp > 0 then S.Heal(R, 0.8 * dt) end
  end
  if p == "commander" then   -- Lothar: a footman answers the call every 20 s
    R.cmdT = (R.cmdT or 5) - dt
    if R.cmdT <= 0 then R.cmdT = 20; S.AddAlly(R, "unit-footman", 15, {kind = "footman", dmg = 10 + R.level, src = "hero:commander"}) end
  end
  if R.stormT then   -- Korgath's bladestorm: spin, cutting everything close
    R.stormT = R.stormT - dt
    R.stormTick = (R.stormTick or 0) - dt
    if R.stormTick <= 0 then
      R.stormTick = 0.25
      local dmg = (24 + 3 * R.level) * R.dmgMul
      S.ForNear(R, h.x, h.y, 1.8 * (R.areaMul or 1), function(e) S.Hurt(R, e, dmg, "ab:" .. R.H.ability) end)
      S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.3, missile = "missile-whirlwind"})
      S.Swing(R, h.x, h.y, R.t * 9, 1.8 * (R.areaMul or 1) + 0.2, 3, 0.25, {1, 0.9, 0.7})
    end
    if R.stormT <= 0 then R.stormT = nil end
  end
  -- allies: skeletons, footmen, sappers
  local A = R.allies
  for i = #A, 1, -1 do
    local a = A[i]
    a.life = a.life - dt
    if a.script and a.life > 0 then
      a.script(R, a, dt)
    elseif a.life <= 0 then
      table.remove(A, i)
      if R.spec then S.SpecAllyGone(R, a) end
      if R.brother == a then R.brotherT = 10 end
    else
      local t = S.Nearest(R, a.x, a.y, 9)
      a.moving = false
      if t then
        local dx, dy = t.x - a.x, t.y - a.y
        local d = sqrt(dx * dx + dy * dy)
        a.dir = S.Facing(dx, dy, a.dir)
        if d > 0.8 then
          local sp = (a.speed or 2.0) * dt
          a.ox, a.oy = a.x, a.y
          a.x, a.y = a.x + dx / d * sp, a.y + dy / d * sp
          a.moving = true
          a.animT = a.animT + dt
        end
        a.hitCD = a.hitCD - dt
        if a.bomb and d <= 1.0 then
          S.AllyBlast(R, a)
        elseif d <= 1.0 and a.hitCD <= 0 then
          a.hitCD, a.atkT = 1.0, 0
          R.petHit = true
          S.Hurt(R, t, (a.dmg or (8 + R.level)) * R.dmgMul, a.src)
          R.petHit = nil
        end
      end
      if a.atkT then a.atkT = a.atkT + dt; if a.atkT > 0.6 then a.atkT = nil end end
    end
  end
end

-- after Recalc's base numbers: the passive's share
function S.HeroRecalc(R)
  local h, p = R.hero, R.H.passive
  if p == "shieldwall" then
    h.armor = h.armor + floor((R.level or 1) / 4)
  elseif p == "bloodlust" then
    R.cdMul = max(0.3, R.cdMul * (1 - 0.015 * min(30, R.lust and #R.lust or 0)))
  elseif p == "momentum" then
    R.dmgMul = R.dmgMul * (1 + 0.5 * (R.momentum or 0))
  elseif p == "devotion" then
    h.armor = h.armor + 2
  elseif p == "skyrider" then
    R.speedMul = R.speedMul * 1.1
  elseif p == "bladefist" then
    R.crit = (R.crit or 0) + 0.15
  end
  if S.KitRecalc then S.KitRecalc(R) end
  if R.berserkT then
    R.speedMul = R.speedMul * 1.5
    R.cdMul = R.cdMul * 0.67
  end
end

-- a foe died
function S.HeroKill(R, e)
  if S.KitKill then S.KitKill(R, e) end
  local p = R.H.passive
  if p == "bloodlust" then
    R.lust = R.lust or {}
    if #R.lust < 30 then R.lust[#R.lust + 1] = R.t + 5 end
  elseif p == "unholy" then
    local h = R.hero
    S.Heal(R, 0.3)
    R.raise = (R.raise or 0) + 1
    if R.raise >= 25 then
      R.raise = 0
      S.RaiseSkeleton(R, "hero:unholy")
    end
  end
end

-- the hero went up a level
function S.HeroLevel(R)
  if R.H.passive == "ogrehide" then
    R.hero.maxhp = R.hero.maxhp + 2
    R.hero.hp = R.hero.hp + 2
  end
end

-- a hit coming in: the footman's shield takes one every 6 s
function S.HeroBlock(R, dmg)
  if R.H.passive ~= "shieldwall" then return false end
  if R.t < (R.nextBlock or 0) then return false end
  R.nextBlock = R.t + 6
  R.hero.blockFx = 0.3
  Sfx("fist")
  return true
end

---------------------------------------------------------------------------
-- Space abilities: use(R, tx, ty) where (tx, ty) is the spot aimed at
---------------------------------------------------------------------------
local AB = {}
S.ABILITIES = AB

AB.shieldcharge = {name = "Shield Charge", short = "Charge", cd = 3, desc = "Dash; foes in the way are pushed aside and stunned",
  use = function(R, tx, ty)
    local dx, dy = Toward(R, tx, ty)
    local hit = {}
    return S.DashMove(R, dx, dy, 3.5, 0.18, 0.35, function(R)
      local h = R.hero
      S.ForNear(R, h.x, h.y, 1.0, function(e)
        if not hit[e] then
          hit[e] = true
          e.stun = 1.0
          -- aside, not ahead: perpendicular to the charge
          local px, py = -h.dvy, h.dvx
          local side = ((e.x - h.x) * px + (e.y - h.y) * py) >= 0 and 1 or -1
          local d = max(0.01, sqrt(px * px + py * py))
          e.x, e.y = e.x + px / d * 0.8 * side, e.y + py / d * 0.8 * side
          e.ox, e.oy = e.x, e.y
        end
      end)
    end)
  end}

AB.leapsmash = {name = "Leap Smash", short = "Leap", cd = 5, desc = "Leap to the spot and smash what's there",
  use = function(R, tx, ty)
    local dx, dy, d = Toward(R, tx, ty)
    local dist = min(5, d)
    if dist < 0.5 then dist = 0.5 end
    return S.DashMove(R, dx, dy, dist, 0.35, 0.45, nil, function(R)
      local h = R.hero
      local dmg = (30 + 3 * R.level) * R.dmgMul
      S.ForNear(R, h.x, h.y, 1.6, function(e) S.Hurt(R, e, dmg) end)
      S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.5, missile = "missile-impact"})
      S.Wave(R, h.x, h.y, 1.6 + 0.2, 0.4, {0.9, 0.75, 0.5})
      Sfx("fist", true)
    end)
  end}

AB.tumble = {name = "Tumble", cd = 3, desc = "Roll away and fire a volley back",
  use = function(R, tx, ty)
    local h = R.hero
    local dx, dy, d = Toward(R, tx, ty)
    if d < 0.01 then dx, dy = 1, 0; d = 1 end
    local back = atan2(-dy, -dx)
    for k = -2, 2 do
      local a = back + k * 0.18
      S.Shot(R, {x = h.x, y = h.y, vx = cos(a) * 12, vy = sin(a) * 12, dmg = (10 + 3 * R.level) * R.dmgMul, life = 0.9,
                 missile = "missile-arrow", radius = 0.25, kind = "arrow", pierce = 1})
    end
    Sfx("bow throw", true)
    return S.DashMove(R, dx, dy, 3, 0.15, 0.3)
  end}

AB.berserk = {name = "Berserk", cd = 12, desc = "Four seconds of +50% attack and move speed",
  use = function(R)
    R.berserkT = 4
    S.AddFx(R, {kind = "boom", x = R.hero.x, y = R.hero.y, life = 0.5, missile = "missile-normal-spell"})
    Sfx("bloodlust")
    return true
  end}

AB.charge = {name = "Charge", cd = 6, desc = "A long charge through everything in the way",
  use = function(R, tx, ty)
    local dx, dy = Toward(R, tx, ty)
    local hit = {}
    local dmg = (25 + 4 * R.level) * R.dmgMul
    Sfx("knight-attack", true)
    return S.DashMove(R, dx, dy, 6, 0.35, 0.5, function(R)
      local h = R.hero
      S.ForNear(R, h.x, h.y, 0.9, function(e) if not hit[e] then hit[e] = true; S.Hurt(R, e, dmg) end end)
    end)
  end}

AB.groundslam = {name = "Ground Slam", short = "Slam", cd = 6, desc = "A shockwave all around you",
  use = function(R)
    local h = R.hero
    local dmg = (40 + 4 * R.level) * R.dmgMul
    local hit = {}
    S.ForNear(R, h.x, h.y, 2.5 * (R.areaMul or 1), function(e) hit[#hit + 1] = e end)
    for _, e in ipairs(hit) do S.Hurt(R, e, dmg); if not e.dead then S.Knock(R, e, h.x, h.y, 1.0) end end
    S.Wave(R, h.x, h.y, 2.5 * (R.areaMul or 1) + 0.2, 0.45, {0.9, 0.75, 0.5})
    for k = 0, 5 do
      local a = k / 6 * 2 * PI
      S.AddFx(R, {kind = "boom", x = h.x + cos(a) * 1.5, y = h.y + sin(a) * 1.5, life = 0.45, missile = "missile-impact"})
    end
    h.atkT = 0
    Sfx("explosion", true)
    return true
  end}

AB.blink = {name = "Blink", cd = 2.5, desc = "Teleport to the spot",
  use = function(R, tx, ty)
    local h = R.hero
    local dx, dy, d = Toward(R, tx, ty)
    if d < 0.01 then return false end
    local dist = min(6, d)
    S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.4, missile = "missile-normal-spell"})
    h.x = max(0.5, min(S.ARENA - 0.5, h.x + dx / d * dist))
    h.y = max(0.5, min(S.ARENA - 0.5, h.y + dy / d * dist))
    h.ox, h.oy = h.x, h.y
    h.safe = max(h.safe or 0, R.t + 0.3)
    R.moveTarget = nil
    S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.4, missile = "missile-normal-spell"})
    Sfx("invisibility")
    return true
  end}

AB.deathdecay = {name = "Death and Decay", short = "Decay", cd = 8, desc = "Rotting ground at the spot",
  use = function(R, tx, ty)
    local h = R.hero
    local dx, dy, d = Toward(R, tx, ty)
    local reach = min(8, d)
    local x, y = h.x, h.y
    if d > 0.01 then x, y = h.x + dx / d * reach, h.y + dy / d * reach end
    S.Shot(R, {x = x, y = y, vx = 0, vy = 0, dmg = (12 + 2 * R.level) * R.dmgMul * S.SpellMul(R), tick = 0.4,
               radius = 2 * (R.areaMul or 1), life = 4, missile = "missile-death-and-decay"})
    Sfx("death and decay")
    return true
  end}

-- Space: the hero's own ability, aimed at (tx, ty)
function S.Ability(R, tx, ty)
  if R.over or R.paused or (R.abilityCD or 0) > 0 or R.carry then return false end
  local ab = AB[R.H.ability]
  if not ab then return false end
  R.src = "ab:" .. R.H.ability
  local ok = ab.use(R, tx, ty)
  R.src = nil
  if ok == false then return false end
  R.abilityCD = ab.cd * (1 - 0.08 * (R.tal and R.tal.escape or 0)) * (R.abCdMul or 1)
  if R.spec then S.SpecAbility(R) end
  return true
end

-- the Second War's heroes
AB.exorcism = {name = "Exorcism", cd = 6, desc = "A beam of holy light through every foe in a line",
  use = function(R, tx, ty)
    local h = R.hero
    local dx, dy, d = Toward(R, tx, ty)
    if d < 0.01 then dx, dy, d = 1, 0, 1 end
    local ux, uy = dx / d, dy / d
    local dmg = (50 + 5 * R.level) * R.dmgMul
    local hit = {}
    for k = 1, 6 do
      local x, y = h.x + ux * k, h.y + uy * k
      S.ForNear(R, x, y, 0.9, function(e) if not hit[e] then hit[e] = true; S.Hurt(R, e, e.kind == "skeleton" and dmg * 2 or dmg) end end)
      S.AddFx(R, {kind = "boom", x = x, y = y, life = 0.4, missile = "missile-exorcism"})
    end
    h.atkT = 0
    Sfx("holy vision")
    return true
  end}

AB.rally = {name = "Rally", cd = 15, desc = "Three footmen answer your call for 10 s",
  use = function(R)
    for _ = 1, 3 do S.AddAlly(R, "unit-footman", 10, {kind = "footman", dmg = 10 + R.level}) end
    Sfx("knight-attack")
    return true
  end}

AB.dive = {name = "Dive", cd = 4, desc = "Sky'ree swoops to the spot and the hammer comes down",
  use = function(R, tx, ty)
    local dx, dy, d = Toward(R, tx, ty)
    local dist = max(0.5, min(5, d))
    return S.DashMove(R, dx, dy, dist, 0.3, 0.45, nil, function(R)
      local h = R.hero
      local dmg = (30 + 3 * R.level) * R.dmgMul
      S.ForNear(R, h.x, h.y, 1.8 * (R.areaMul or 1), function(e) S.Hurt(R, e, dmg) end)
      S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.5, missile = "missile-griffon-hammer"})
      S.Wave(R, h.x, h.y, 1.8 * (R.areaMul or 1) + 0.2, 0.4, {0.7, 0.85, 1})
      Sfx("fist", true)
    end)
  end}

AB.ogrelust = {name = "Bloodlust", cd = 12, desc = "Four seconds of +50% attack and move speed",
  use = function(R)
    R.berserkT = 4
    S.AddFx(R, {kind = "boom", x = R.hero.x, y = R.hero.y, life = 0.5, missile = "missile-normal-spell"})
    Sfx("bloodlust")
    return true
  end}

AB.bladestorm = {name = "Bladestorm", short = "Storm", cd = 12, desc = "Three seconds of spinning steel",
  use = function(R)
    R.stormT, R.stormTick = 3, 0
    Sfx("whirlwind")
    return true
  end}

AB.cataclysm = {name = "Cataclysm", cd = 12, desc = "Fire erupts all around you",
  use = function(R)
    local h = R.hero
    local dmg = (60 + 6 * R.level) * R.dmgMul
    local hit = {}
    S.ForNear(R, h.x, h.y, 4 * (R.areaMul or 1), function(e) hit[#hit + 1] = e end)
    for _, e in ipairs(hit) do S.Hurt(R, e, dmg); if not e.dead then S.Knock(R, e, h.x, h.y, 1.0) end end
    S.Wave(R, h.x, h.y, 4 * (R.areaMul or 1), 0.5, {1, 0.45, 0.15})
    for k = 0, 7 do
      local a = k / 8 * 2 * PI
      S.AddFx(R, {kind = "boom", x = h.x + cos(a) * 2.5, y = h.y + sin(a) * 2.5, life = 0.5, missile = "missile-big-fire"})
    end
    Sfx("explosion", true)
    return true
  end}

-- what the town's hero cards say
S.PASSIVE_INFO = {
  shieldwall = {name = "Shield Wall", desc = "Blocks a hit every 6 s; +1 armor every 4 levels"},
  bloodlust  = {name = "Bloodlust", desc = "Each kill: +1.5% attack speed for 5 s, up to +45%"},
  eagleeye   = {name = "Eagle Eye", desc = "Arrows +3% damage per tile away; +1 arrow at levels 5 and 10"},
  ricochet   = {name = "Ricochet", desc = "Axes bounce once more, harder each bounce; regenerates below half health"},
  momentum   = {name = "Momentum", desc = "Keep moving: up to +50% damage after 3 s"},
  ogrehide   = {name = "Ogre Hide", desc = "+60 health and +2 max health per level"},
  arcane     = {name = "Arcane Power", desc = "Spells +3% damage per level"},
  unholy     = {name = "Unholy", desc = "Kills heal; every 25 kills a skeleton fights for you"},
  devotion   = {name = "Devotion", desc = "+2 armor; every heal is 50% stronger"},
  commander  = {name = "Commander", desc = "Every 20 s a footman joins the fight"},
  skyrider   = {name = "Sky Rider", desc = "Flies over cursed ground; 10% faster"},
  twoheads   = {name = "Two Heads", desc = "Spells come back 20% sooner"},
  bladefist  = {name = "Bladefist", desc = "+15% crit chance"},
  aspect     = {name = "Aspect of Death", desc = "Takes 15% less damage; flies over cursed ground"},
}
