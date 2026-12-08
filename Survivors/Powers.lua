-- TidesAloft Survivors: skill powers - Rare and better gear can change how one skill works
local ADDON, ns = ...
local S = ns.SURV
local K = S.SKILLS
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, atan2, PI = math.cos, math.sin, math.atan2, math.pi
local function Dmg(R, b) return b * R.dmgMul end
local function Spell(R, b) return b * R.dmgMul * (S.SpellMul and S.SpellMul(R) or 1) end

S.POWERS = {
  sword       = {name = "Wavecutter",       desc = "Each swing sends a short wave"},
  axes        = {name = "Homing Haft",      desc = "Axes come back to you, hitting again"},
  arrows      = {name = "Double Nock",      desc = "Fires two volleys at once"},
  fireball    = {name = "Sundering Flame",  desc = "Fireballs split into three blasts"},
  deathcoil   = {name = "Grave Hunger",     desc = "Death Coil kills heal you 2"},
  whirlwind   = {name = "Eye of the Storm", desc = "Whirlwinds circle you"},
  lightning   = {name = "Arc Conductor",    desc = "Chain Lightning jumps 3 more"},
  blizzard    = {name = "Walking Winter",   desc = "Blizzards follow you"},
  hammer      = {name = "Thunderclap",      desc = "+2 bounces; the last one stuns"},
  breath      = {name = "Scorched Earth",   desc = "Breath leaves burning ground"},
  bolt        = {name = "Blasting Tip",     desc = "Bolts explode on their first hit"},
  runes       = {name = "Chain Glyphs",     desc = "Bursting runes set off neighbours"},
  flameshield = {name = "Fire Nova",        desc = "Flame Shield pulses out every 4 s"},
  polymorph   = {name = "Volatile Sheep",   desc = "Sheep explode after 4 s"},
  sappers     = {name = "Buddy System",     desc = "Sappers come in pairs"},
  holylight   = {name = "Bulwark of Light", desc = "Holy Light also shields you"},
  slow        = {name = "Withering",        desc = "Slowed foes take 10% more damage"},
  cleave      = {name = "Reaver's Arc",     desc = "Cleave reaches 50% further"},
  lance       = {name = "Double Thrust",    desc = "The lance thrusts twice"},
  club        = {name = "Aftershock",       desc = "Each swing makes the ground quake"},
}
S.POWER_ORDER = {"sword", "axes", "arrows", "fireball", "deathcoil", "whirlwind", "lightning", "blizzard", "hammer", "breath",
                 "bolt", "runes", "flameshield", "polymorph", "sappers", "holylight", "slow", "cleave", "lance", "club"}
S.POWER_CHANCE = 0.30   -- a Rare or better item's chance of carrying one

-- a skill's power is on (an evolution keeps its base's)
function S.PowerOn(R, id)
  local pw = R.pw
  if not pw then return false end
  return pw[id] or pw[S.SkillBase and S.SkillBase(id) or id] or false
end
-- the powers a run's gear carries
function S.PowersFrom(items)
  local pw = {}
  for _, it in ipairs(items or {}) do if it.pw and S.POWERS[it.pw] then pw[it.pw] = true end end
  return pw
end
function S.PowerNote(R, c)
  if c.type == "skill" and S.PowerOn(R, c.id) then return "Your gear powers this" end
end

-- wrap a skill's fire: pre(R, l) before, post(R, l, newShots, newDangers, ok) after
local function Wrap(id, pre, post, twice)
  local f = K[id] and K[id].fire
  if not f then return end
  K[id].fire = function(R, l)
    if not (R.pw and R.pw[id]) then return f(R, l) end
    local n0, d0 = #R.shots, #R.dangers
    local keep = pre and pre(R, l)
    local ok = f(R, l)
    if twice and ok ~= false then f(R, l) end
    if keep then R.areaMul = keep end
    if post and ok ~= false then
      local shots, dangers = {}, {}
      for i = n0 + 1, #R.shots do shots[#shots + 1] = R.shots[i] end
      for i = d0 + 1, #R.dangers do dangers[#dangers + 1] = R.dangers[i] end
      post(R, l, shots, dangers)
    end
    return ok
  end
end
local function Toward(R, range)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, range)
  if not t then return nil end
  local dx, dy = t.x - h.x, t.y - h.y
  local d = max(0.01, sqrt(dx * dx + dy * dy))
  return dx / d, dy / d, t
end

Wrap("sword", nil, function(R, l)
  local fx, fy = Toward(R, 6)
  if not fx then return end
  local h = R.hero
  S.ShootAt(R, h.x + fx * 3, h.y + fy * 3, 9, {dmg = Dmg(R, 11 + 3 * (l - 1)), pierce = 99, life = 0.35,
                                                missile = "missile-normal-spell", radius = 0.5})
end)
Wrap("axes", nil, function(R, l, shots) for _, s in ipairs(shots) do s.back, s.life, s.pierce = 0.55, max(s.life, 2.4), max(s.pierce or 0, 3) end end)
Wrap("arrows", nil, nil, true)
Wrap("lance", nil, nil, true)
Wrap("sappers", nil, nil, true)
Wrap("fireball", nil, function(R, l, shots)
  for _, s in ipairs(shots) do
    s.onBurst = function(R_, s_)
      for k = 0, 2 do
        local a = k / 3 * 2 * PI + random()
        local x, y = s_.x + cos(a) * 1.2, s_.y + sin(a) * 1.2
        S.ForNear(R_, x, y, 1.0, function(e) S.Hurt(R_, e, s_.dmg * 0.4, s_.src) end)
        S.AddFx(R_, {kind = "boom", x = x, y = y, life = 0.4, missile = "missile-explosion"})
      end
    end
  end
end)
Wrap("bolt", nil, function(R, l, shots)
  for _, s in ipairs(shots) do
    s.onHit = function(R_, s_, e)
      if s_.blasted then return end
      s_.blasted = true
      S.ForNear(R_, e.x, e.y, 1.5 * (R_.areaMul or 1), function(o) if o ~= e then S.Hurt(R_, o, s_.dmg * 0.6, s_.src) end end)
      S.AddFx(R_, {kind = "boom", x = e.x, y = e.y, life = 0.5, missile = "missile-explosion"})
    end
  end
end)
Wrap("hammer", nil, function(R, l, shots)
  for _, s in ipairs(shots) do
    s.bounce = (s.bounce or 0) + 2
    s.onHit = function(R_, s_, e) if (s_.bounce or 0) <= 0 then e.stun = max(e.stun or 0, 1) end end
  end
end)
Wrap("blizzard", nil, function(R, l, shots)
  local h = R.hero
  for _, s in ipairs(shots) do s.follow = {s.x - h.x, s.y - h.y} end
end)
Wrap("whirlwind", nil, function(R, l, shots)
  for _, s in ipairs(shots) do s.wander, s.orbit = nil, {a = random() * 2 * PI, r = 2.2, w = 2.5} end
end)
Wrap("breath", nil, function(R, l)
  local fx, fy = Toward(R, 6)
  if not fx then return end
  local h = R.hero
  S.Shot(R, {x = h.x + fx * 2.2, y = h.y + fy * 2.2, vx = 0, vy = 0, dmg = Dmg(R, 4 + 1.5 * (l - 1)), tick = 0.5,
             radius = 1.2 * (R.areaMul or 1), life = 3, missile = "missile-big-fire"})
end)
Wrap("runes", nil, function(R, l, shots, dangers) for _, d in ipairs(dangers) do d.chain = true end end)
Wrap("holylight", nil, function(R, l)
  R.holyShield = min(R.hero.maxhp * 0.3, (R.holyShield or 0) + (6 + 2 * l))
end)
Wrap("cleave", function(R) local a = R.areaMul; R.areaMul = (a or 1) * 1.5; return a or 1 end)
Wrap("club", nil, function(R, l)
  local h = R.hero
  S.Danger(R, h.x, h.y, 2.5 * (R.areaMul or 1), 0.35, 0, Dmg(R, 15 + 4 * (l - 1)), "quake").src = R.src
end)
Wrap("polymorph", function(R)
  R.pwSheep = {}
  for _, e in ipairs(R.ents) do if e.harmless then R.pwSheep[e] = true end end
end, function(R)
  for _, e in ipairs(R.ents) do
    if e.harmless and not R.pwSheep[e] and not e.dead then e.boomT = 4; R.pwBooms = R.pwBooms or {}; R.pwBooms[#R.pwBooms + 1] = e end
  end
  R.pwSheep = nil
end)

-- powers that act on their own time
function S.PowerTick(R, dt)
  if not R.pw then return end
  if R.pw.flameshield and (R.skills.flameshield or R.skills.ringoffire) then
    R.novaT = (R.novaT or 4) - dt
    if R.novaT <= 0 then
      R.novaT = 4
      local h, l = R.hero, R.skills.flameshield or 8
      local r = 3 * (R.areaMul or 1)
      local dmg = Spell(R, 12 + 3 * (l - 1))
      S.ForNear(R, h.x, h.y, r, function(e) S.Hurt(R, e, dmg, "sk:flameshield") end)
      if S.Wave then S.Wave(R, h.x, h.y, r, 0.4, {1, 0.5, 0.15}) end
    end
  end
  local B = R.pwBooms
  if B then
    local i = 1
    while i <= #B do
      local e = B[i]
      e.boomT = (e.boomT or 0) - dt
      if e.dead then table.remove(B, i)
      elseif e.boomT <= 0 then
        table.remove(B, i)
        local dmg = Spell(R, 40)
        S.ForNear(R, e.x, e.y, 1.5 * (R.areaMul or 1), function(o) if o ~= e then S.Hurt(R, o, dmg, "sk:polymorph") end end)
        S.AddFx(R, {kind = "boom", x = e.x, y = e.y, life = 0.5, missile = "missile-explosion"})
        S.Hurt(R, e, 1e9, "sk:polymorph")
      else i = i + 1 end
    end
  end
end
-- every hit: Withering
function S.PowerHurt(R, e, dmg)
  if R.pw and R.pw.slow and R.slowR and R.skills.slow then
    local h = R.hero
    if (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2 < R.slowR * R.slowR then dmg = dmg * 1.1 end
  end
  return dmg
end
-- a kill: Grave Hunger
function S.PowerKill(R, e)
  if R.pw and R.pw.deathcoil and e.lastSkill and (S.SkillBase(e.lastSkill) == "deathcoil") then S.Heal(R, 2) end
end
