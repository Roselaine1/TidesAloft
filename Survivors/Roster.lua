-- TidesAloft Survivors: the rest of the Second War roster. Twelve heroes, six a side, each with a
-- weapon, a passive and a Space ability no other hero has (S.MECHANICS lists every hero's, and a
-- test keeps them unique).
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

local function Aim(R, tx, ty)
  local h = R.hero
  local dx, dy = (tx or h.x) - h.x, (ty or h.y) - h.y
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then
    local v = S.DIRV and S.DIRV[(h.dir or 4) + 1]
    return v and v[1] or 1, v and v[2] or 0, 0
  end
  return dx / d, dy / d, d
end
-- the nearest live foes, closest first
local function Closest(R, x, y, r, n)
  local list = {}
  for _, e in ipairs(R.ents) do
    if not e.dead and not e.harmless then
      local d2 = (e.x - x) ^ 2 + (e.y - y) ^ 2
      if d2 <= r * r then list[#list + 1] = {e, d2} end
    end
  end
  table.sort(list, function(a, b) return a[2] < b[2] end)
  local out = {}
  for i = 1, min(n or #list, #list) do out[i] = list[i][1] end
  return out
end
local function Face(R, t) local h = R.hero; h.atkDir = S.Facing(t.x - h.x, t.y - h.y, h.dir); h.atkT = 0 end

---------------------------------------------------------------------------
-- the heroes
---------------------------------------------------------------------------
local HORDE_FOES, ALLIANCE_FOES = S.HEROES.footman.foes, S.HEROES.grunt.foes
local function Hero(id, t)
  t.foes = t.race == "human" and HORDE_FOES or ALLIANCE_FOES
  S.HEROES[id] = t
  S.HERO_ORDER[#S.HERO_ORDER + 1] = id
end
Hero("orgrim", {main = "str", race = "orc", unit = "unit-grunt", tint = {0.55, 0.55, 0.68}, skill = "doomhammer", name = "Orgrim", title = "Doomhammer, Warchief",
  icon = "icon-orc-stand-ground", passive = "doomweight", ability = "doomstrike", hp = 160, style = "Hammer thrower"})
Hero("guldan", {main = "int", race = "orc", unit = "unit-death-knight", tint = {0.5, 0.95, 0.4}, skill = "felbeam", name = "Gul'dan", title = "Warlock",
  icon = "icon-temple-of-the-damned", passive = "felcorruption", ability = "summondaemon", hp = 115, style = "Summoner"})
Hero("kilrogg", {main = "agi", race = "orc", unit = "unit-grunt", tint = {0.95, 0.45, 0.4}, skill = "bloodseeker", name = "Kilrogg Deadeye", title = "Bleeding Hollow",
  icon = "icon-berserker-scouting", passive = "foresight", ability = "vision", hp = 135, style = "Bleeder"})
Hero("nerzhul", {main = "int", race = "orc", unit = "unit-death-knight", tint = {0.7, 0.5, 1.0}, skill = "spiritchains", name = "Ner'zhul", title = "Elder Shaman",
  icon = "icon-unholy-armor", passive = "shadowcurse", ability = "shadowcouncil", hp = 120, style = "Binder"})
Hero("zuluhed", {main = "agi", race = "orc", unit = "unit-grunt", tint = {0.5, 0.85, 0.5}, skill = "whelps", name = "Zuluhed the Whacked", title = "Dragonmaw",
  icon = "icon-dragon-roost", passive = "brood", ability = "dragonnet", hp = 130, style = "Dragon handler"})
Hero("rendmaim", {main = "str", race = "orc", unit = "unit-grunt", tint = {0.42, 0.42, 0.42}, skill = "spearcross", name = "Rend and Maim", title = "Blackhand's Sons",
  icon = "icon-light-axes", passive = "brothers", ability = "swap", hp = 150, style = "Twins"})
Hero("thoras", {main = "str", race = "human", unit = "unit-footman", tint = {0.78, 0.78, 0.86}, skill = "snares", name = "Thoras Trollbane", title = "King of Stromgarde",
  icon = "icon-human-shield3", passive = "trollbane", ability = "pit", hp = 150, style = "Trapper"})
Hero("daelin", {main = "str", race = "human", unit = "unit-footman", tint = {0.45, 0.6, 1.0}, skill = "cannonade", name = "Daelin Proudmoore", title = "Lord Admiral",
  icon = "icon-battleship", passive = "sealegs", ability = "broadside", hp = 140, style = "Artillery"})
Hero("antonidas", {main = "int", race = "human", unit = "unit-mage", tint = {0.88, 0.8, 1.0}, skill = "arcaneorb", name = "Antonidas", title = "Archmage of Dalaran",
  icon = "icon-mage-tower", passive = "archmage", ability = "massteleport", hp = 110, style = "Spell collector"})
Hero("magni", {main = "str", race = "human", unit = "unit-dwarves", skill = "anvils", name = "Magni Bronzebeard", title = "King of Ironforge",
  icon = "icon-dwarves", passive = "smith", ability = "avatar", hp = 165, style = "Field shaper"})
Hero("gavinrad", {main = "str", race = "human", unit = "unit-paladin", tint = {1.0, 0.92, 0.6}, skill = "retribution", name = "Gavinrad the Dire", title = "Knight of the Silver Hand",
  icon = "icon-paladin", passive = "direresolve", ability = "judgement", hp = 160, style = "Avenger"})
Hero("anasterian", {main = "agi", race = "human", unit = "unit-archer", tint = {1.0, 0.82, 0.5}, skill = "felomelorn", name = "Anasterian Sunstrider", title = "King of Quel'Thalas",
  icon = "icon-elven-lumber-mill", passive = "manashield", ability = "ward", hp = 120, style = "Duelist"})

S.ROSTER = {orgrim = true, guldan = true, kilrogg = true, nerzhul = true, zuluhed = true, rendmaim = true,
            thoras = true, daelin = true, antonidas = true, magni = true, gavinrad = true, anasterian = true}

---------------------------------------------------------------------------
-- weapons (theirs alone)
---------------------------------------------------------------------------
local function Weapon(id, hero, t)
  t.max, t.signature = 8, hero
  K[id] = t
  S.SKILL_ORDER[#S.SKILL_ORDER + 1] = id
end
Weapon("doomhammer", "orgrim", {name = "Doomhammer", icon = "icon-battle-axe2", desc = "A hammer that flies to a foe and comes back, hitting both ways."})
Weapon("felbeam", "guldan", {name = "Fel Beam", icon = "icon-touch-of-darkness", spell = true, desc = "A beam that holds on one foe and grows stronger every moment it stays."})
Weapon("bloodseeker", "kilrogg", {name = "Bloodseeker", icon = "icon-throwing-axe3", desc = "Cleavers that make foes bleed; the bleeding drop blood that heals."})
Weapon("spiritchains", "nerzhul", {name = "Spirit Chains", icon = "icon-raise-dead", spell = true, desc = "Chains the nearest foes, hurting them and dragging them together."})
Weapon("whelps", "zuluhed", {name = "Dragon Whelps", icon = "icon-dragon", desc = "Whelps that fly at the foes and dive on them."})
Weapon("spearcross", "rendmaim", {name = "Blackrock Spears", icon = "icon-light-axes", desc = "Both brothers throw spears in a cross."})
Weapon("snares", "thoras", {name = "Snares", icon = "icon-human-wall", desc = "Bear traps in the path of the foes coming at you; each snaps on the first foe to step in."})
Weapon("cannonade", "daelin", {name = "Cannonade", icon = "icon-human-ship-cannon2", desc = "Cannon fire lands where the foes are, a moment later."})
Weapon("arcaneorb", "antonidas", {name = "Arcane Orb", icon = "icon-holy-vision", spell = true, desc = "A slow orb that zaps the foes it drifts past."})
Weapon("anvils", "magni", {name = "Anvils", icon = "icon-human-blacksmith", desc = "Thrown anvils land and stay as rocks the horde must go around."})
Weapon("retribution", "gavinrad", {name = "Retribution", icon = "icon-exorcism", desc = "Holy bolts strike every foe that hit you in the last 2 seconds."})
Weapon("felomelorn", "anasterian", {name = "Felo'melorn", icon = "icon-sword3", desc = "You lunge through the nearest foe."})

-- Doomhammer: out to a foe and back
K.doomhammer.cd = function(l) return 1.6 - 0.07 * (l - 1) end
K.doomhammer.info = function(l) return ("%d damage out and back%s"):format(28 + 7 * (l - 1), l >= 5 and ", two hammers" or "") end
K.doomhammer.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 7)
  if not t then return false end
  Face(R, t)
  local a0 = atan2(t.y - h.y, t.x - h.x)
  for i = 1, (l >= 5 and 2 or 1) + (R.projBonus or 0) do
    local a = a0 + (i - 1) * 2 * PI / ((l >= 5 and 2 or 1) + (R.projBonus or 0))
    S.Shot(R, {x = h.x, y = h.y, vx = cos(a) * 9, vy = sin(a) * 9, dmg = Dmg(R, 28 + 7 * (l - 1)), radius = 0.55, pierce = 99,
               life = 3, back = 0.65, missile = "missile-griffon-hammer"})
  end
  Sfx("axe throw")
end

-- Fel Beam: on one foe, stronger every tick it stays (up to x3)
K.felbeam.cd = function() return 0.25 end
K.felbeam.info = function(l) return ("%d damage a tick, +20%% a tick on the same foe, up to x2.6"):format(5 + 1.3 * (l - 1)) end
K.felbeam.fire = function(R, l)
  local h = R.hero
  local t = R.beam
  if not t or t.dead or (t.x - h.x) ^ 2 + (t.y - h.y) ^ 2 > 64 then
    t = S.Nearest(R, h.x, h.y, 7)
    R.beam, R.beamN = t, 0
  end
  if not t then return false end
  R.beamN = min(8, (R.beamN or 0) + 1)
  Face(R, t)
  S.Hurt(R, t, Spell(R, (5 + 1.3 * (l - 1)) * (1 + 0.2 * R.beamN)))
  if R.beamN % 2 == 0 then Fx(R, t.x, t.y, "missile-touch-of-death", 0.3) end
end

-- Bloodseeker: a cleaver; each hit adds a bleed
K.bloodseeker.cd = function(l) return 1.1 - 0.05 * (l - 1) end
K.bloodseeker.info = function(l) return ("%d damage, bleeds %.1f a second a stack (5 stacks)"):format(20 + 5 * (l - 1), 3.5 + 1.0 * (l - 1)) end
K.bloodseeker.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 6)
  if not t then return false end
  Face(R, t)
  R.bleedDps = 3.5 + 1.0 * (l - 1)
  for i = 1, 1 + (R.projBonus or 0) do
    S.ShootAt(R, t.x + (i - 1) * 0.5, t.y - (i - 1) * 0.5, 9, {dmg = Dmg(R, 20 + 5 * (l - 1)), radius = 0.35, life = 1.0, missile = "missile-axe"})
  end
  Sfx("axe throw")
end

-- Spirit Chains: tether the nearest, drag them together
K.spiritchains.cd = function(l) return 3.5 - 0.15 * (l - 1) end
K.spiritchains.info = function(l) return ("chains %d foes for 3 s, %d damage a second"):format(2 + floor(l / 3), 8 + 2 * (l - 1)) end
K.spiritchains.fire = function(R, l)
  local h = R.hero
  local list = Closest(R, h.x, h.y, 5, 2 + floor(l / 3) + (R.projBonus or 0))
  if #list == 0 then return false end
  R.chains = R.chains or {}
  if #R.chains >= 4 then table.remove(R.chains, 1) end
  R.chains[#R.chains + 1] = {foes = list, t = 3, dps = Spell(R, 8 + 2 * (l - 1)), src = R.src or "sk:spiritchains"}
  Face(R, list[1])
  Sfx("touch of darkness")
end

-- Dragon Whelps: up to 1 + level/3 whelps; a whelp that lives 10 s becomes a drake (the passive)
local WhelpAI
K.whelps.cd = function(l) return 5 - 0.2 * (l - 1) end
K.whelps.info = function(l) return ("up to %d whelps, %d damage a dive"):format(1 + floor(l / 3), 10 + 3 * (l - 1)) end
K.whelps.fire = function(R, l)
  local n = 0
  for _, a in ipairs(R.allies) do if a.whelp then n = n + 1 end end
  if n >= 1 + floor(l / 3) + (R.projBonus or 0) then return false end
  local al = S.AddAlly(R, "unit-dragon", 30, {kind = "whelp", whelp = true, size = 0.45, dmg = 10 + 3 * (l - 1), speed = 3.6, born = R.t, script = WhelpAI, src = "sk:whelps"})
  al.maxhp = floor(40 + 5 * R.level); al.hp = al.maxhp
  Sfx("fireball throw")
end
WhelpAI = function(R, a, dt)
  if a.hp and a.hp <= 0 then a.life = 0; return end
  if not a.drake and R.H.passive == "brood" and R.t - (a.born or R.t) >= 10 then a.drake = true; a.size = 0.7 end
  a.ox, a.oy = a.x, a.y
  local t = S.Nearest(R, a.x, a.y, 9)
  local h = R.hero
  local tx, ty = t and t.x or h.x + 1, t and t.y or h.y - 1
  local dx, dy = tx - a.x, ty - a.y
  local d = sqrt(dx * dx + dy * dy)
  a.dir = S.Facing(dx, dy, a.dir)
  a.moving = d > 0.6
  if d > 0.6 then
    local sp = (a.speed or 3.6) * dt
    a.x, a.y = Clamp(a.x + dx / d * min(d, sp)), Clamp(a.y + dy / d * min(d, sp))
  end
  a.animT = a.animT + dt
  a.hitCD = a.hitCD - dt
  if t and d <= 0.8 and a.hitCD <= 0 then
    a.hitCD, a.atkT = 1.0, 0
    R.petHit = true
    S.Hurt(R, t, (a.dmg or 10) * (a.drake and 2 or 1) * R.dmgMul, a.src)
    R.petHit = nil
  end
  if a.atkT then a.atkT = a.atkT + dt; if a.atkT > 0.6 then a.atkT = nil end end
end

-- Blackrock Spears: four in a cross from each brother, turned 45 degrees every throw
K.spearcross.cd = function(l) return 1.4 - 0.06 * (l - 1) end
K.spearcross.info = function(l) return ("%d damage, 4 spears from each brother"):format(13 + 3.5 * (l - 1)) end
K.spearcross.fire = function(R, l)
  local h = R.hero
  if not S.Nearest(R, h.x, h.y, 7) then return false end
  R.crossA = ((R.crossA or 0) + PI / 4) % (PI / 2)
  local from = {h}
  if R.brother and R.brother.life > 0 then from[2] = R.brother end
  for _, o in ipairs(from) do
    for k = 0, 3 + 4 * (R.projBonus or 0) do
      local a = R.crossA + k * PI / 2 + (k >= 4 and PI / 4 or 0)
      S.Shot(R, {x = o.x, y = o.y, vx = cos(a) * 8, vy = sin(a) * 8, dmg = Dmg(R, 13 + 3.5 * (l - 1)), radius = 0.35, pierce = 1, life = 0.9, missile = "missile-arrow"})
    end
  end
  h.atkT = 0
  Sfx("axe throw")
end

-- Snares: traps around you, at most 3 + level/2; a trap snaps on the first foe in it
K.snares.cd = function(l) return 1.3 - 0.06 * (l - 1) end
K.snares.info = function(l) return ("traps of %d damage and a 1.5 s hold, up to %d"):format(32 + 8 * (l - 1), 3 + floor(l / 2)) end
K.snares.fire = function(R, l)
  local h = R.hero
  R.traps = R.traps or {}
  local T = R.traps
  if #T >= 3 + floor(l / 2) + (R.projBonus or 0) then table.remove(T, 1) end
  -- in the path of the nearest foe coming in (or anywhere around you)
  local t = S.Nearest(R, h.x, h.y, 8)
  local a = t and atan2(t.y - h.y, t.x - h.x) + (random() - 0.5) * 0.4 or random() * 2 * PI
  local d = t and max(1.2, min(2.5, sqrt((t.x - h.x) ^ 2 + (t.y - h.y) ^ 2) - 0.6)) or 1.5 + random() * 1.5
  T[#T + 1] = {x = Clamp(h.x + cos(a) * d), y = Clamp(h.y + sin(a) * d), life = 20, dmg = Dmg(R, 32 + 8 * (l - 1)), src = R.src}
end

-- Cannonade: marks on the nearest foes; the shot lands 0.8 s later
K.cannonade.cd = function(l) return 1.8 - 0.08 * (l - 1) end
K.cannonade.info = function(l) return ("%d shots of %d damage, landing a moment later"):format(1 + floor(l / 3), 40 + 10 * (l - 1)) end
K.cannonade.fire = function(R, l)
  local h = R.hero
  local list = Closest(R, h.x, h.y, 8, 1 + floor(l / 3) + (R.projBonus or 0))
  if #list == 0 then return false end
  Face(R, list[1])
  for _, e in ipairs(list) do S.Danger(R, e.x, e.y, 1.3 * (R.areaMul or 1), 0.8, 0, Dmg(R, 40 + 10 * (l - 1)), "cannon") end
  Sfx("catapult-ballista attack")
end

-- Arcane Orb: drifts, zapping the foes near it
K.arcaneorb.cd = function(l) return 2.6 - 0.1 * (l - 1) end
K.arcaneorb.info = function(l) return ("zaps %d foes near it for %d, %d times a second"):format(2 + floor(l / 3), 7 + 1.7 * (l - 1), 3) end
local function OrbTick(R, s, dt)
  s.zapT = (s.zapT or 0) - dt
  if s.zapT <= 0 then
    s.zapT = 0.33
    for _, e in ipairs(Closest(R, s.x, s.y, 2.5 * (R.areaMul or 1), s.zaps)) do
      S.Hurt(R, e, s.zap, s.src)
      Fx(R, e.x, e.y, "missile-normal-spell", 0.25)
    end
  end
  return true
end
K.arcaneorb.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  Face(R, t)
  for i = 1, 1 + (R.projBonus or 0) do
    S.ShootAt(R, t.x + (i - 1), t.y - (i - 1), 2.5, {dmg = Spell(R, 4 + 1 * (l - 1)), radius = 0.45, pierce = 99, life = 3.5,
              missile = "missile-normal-spell", onTick = OrbTick, zap = Spell(R, 7 + 1.7 * (l - 1)), zaps = 2 + floor(l / 3)})
  end
end

-- Anvils: land a moment later and stay as rocks (at most 6)
K.anvils.cd = function(l) return 2.2 - 0.1 * (l - 1) end
K.anvils.info = function(l) return ("%d damage where it lands; the rock stays 8 s"):format(28 + 7 * (l - 1)) end
K.anvils.fire = function(R, l)
  local h = R.hero
  local t = S.Nearest(R, h.x, h.y, 8)
  if not t then return false end
  Face(R, t)
  for i = 1, 1 + (R.projBonus or 0) do
    local x, y = t.x + (i - 1) * 1.2, t.y
    S.Danger(R, x, y, 1.0 * (R.areaMul or 1), 0.6, 0, Dmg(R, 28 + 7 * (l - 1)), "anvil")
    R.anvilsDue = R.anvilsDue or {}
    R.anvilsDue[#R.anvilsDue + 1] = {x = Clamp(x), y = Clamp(y), t = 0.6}
  end
end

-- Retribution: bolts at whoever hit you lately, or the nearest
K.retribution.cd = function(l) return 1.0 - 0.04 * (l - 1) end
K.retribution.info = function(l) return ("%d damage a bolt, up to %d at once"):format(22 + 5 * (l - 1), 3 + floor(l / 2)) end
K.retribution.fire = function(R, l)
  local h = R.hero
  local n = 3 + floor(l / 2) + (R.projBonus or 0)
  local targets, seen = {}, {}
  for i = #(R.hitBy or {}), 1, -1 do
    local x = R.hitBy[i]
    local e = x.e
    if R.t - x.t <= 2 and not e.dead and not seen[e] and #targets < n then seen[e] = true; targets[#targets + 1] = e end
  end
  if #targets < 2 then   -- no one (or one) hit you lately: the nearest too
    for _, e in ipairs(Closest(R, h.x, h.y, 7, 2)) do if not seen[e] then seen[e] = true; targets[#targets + 1] = e end end
  end
  if #targets == 0 then return false end
  Face(R, targets[1])
  for _, e in ipairs(targets) do
    S.ShootAt(R, e.x, e.y, 8, {dmg = Dmg(R, 22 + 5 * (l - 1)), radius = 0.35, life = 2, home = e, turn = 10, missile = "missile-exorcism"})
  end
  Sfx("holy vision")
end

-- Felo'melorn: lunge through the nearest foe
K.felomelorn.cd = function(l) return 1.6 - 0.07 * (l - 1) end
K.felomelorn.info = function(l) return ("lunge through a foe for %d"):format(36 + 9 * (l - 1)) end
K.felomelorn.fire = function(R, l)
  local h = R.hero
  if h.dashT then return false end
  local t = S.Nearest(R, h.x, h.y, 4)
  if not t then return false end
  local dx, dy = t.x - h.x, t.y - h.y
  local d = sqrt(dx * dx + dy * dy)
  local hit, dmg, src = {}, Dmg(R, 36 + 9 * (l - 1)), R.src
  S.DashMove(R, dx, dy, d + 1, 0.15, 0.15, function(R2)
    local hh = R2.hero
    S.ForNear(R2, hh.x, hh.y, 0.8, function(e) if not hit[e] then hit[e] = true; S.Hurt(R2, e, dmg, src) end end)
  end)
  S.Swing(R, h.x, h.y, atan2(dy, dx), 1.4, 1, 0.2, {1, 0.75, 0.4})
  Sfx("sword attack", true)
end

---------------------------------------------------------------------------
-- passives
---------------------------------------------------------------------------
local PI_ = S.PASSIVE_INFO
PI_.doomweight = {name = "Doomhammer's Weight", desc = "Your hammer's hits stagger foes, briefly even bosses"}
PI_.felcorruption = {name = "Fel Corruption", desc = "Foes the fel beam kills explode in fel fire"}
PI_.foresight = {name = "Foresight", desc = "More time to dodge; sidestep a hit every 10 s"}
PI_.shadowcurse = {name = "Curse of the Shadow Council", desc = "Hits curse foes (+4% damage taken, 5 stacks); it spreads when they die"}
PI_.brood = {name = "Dragonmaw Brood", desc = "A whelp that lives 10 s grows into a drake: twice the damage"}
PI_.brothers = {name = "Blackhand's Sons", desc = "Your brother fights beside you and draws the foes near him; he's back 10 s after he falls"}
PI_.trollbane = {name = "Trollbane", desc = "Your first hit on each foe deals triple damage"}
PI_.sealegs = {name = "Sea Legs", desc = "Your dash goes 50% further and comes back 30% sooner"}
PI_.archmage = {name = "Archmage", desc = "Spells +4% damage for each different skill you have"}
PI_.smith = {name = "Ironforge Smith", desc = "Your gear counts for 10% more"}
PI_.direresolve = {name = "Dire Resolve", desc = "Damage you take builds wrath; at 30% of your health it bursts as a holy blast"}
PI_.manashield = {name = "Mana Shield", desc = "Soaks damage (25% of health); recharges when unhurt"}

-- Archmage: spells grow with the number of different skills (wraps the spell multiplier)
do
  local base = S.SpellMul
  S.SpellMul = function(R)
    local m = base and base(R) or 1
    if R.H.passive == "archmage" then
      local n = 0
      for _ in pairs(R.skills) do n = n + 1 end
      m = m * (1 + 0.04 * n)
    end
    return m
  end
end

---------------------------------------------------------------------------
-- Space abilities
---------------------------------------------------------------------------
AB.doomstrike = {name = "Doom Strike", cd = 10, desc = "A huge hammer throw to the edge of the field and back, dragging what it hits",
  use = function(R, tx, ty)
    local h = R.hero
    local ux, uy = Aim(R, tx, ty)
    local sp = 12
    S.Shot(R, {x = h.x, y = h.y, vx = ux * sp, vy = uy * sp, dmg = Dmg(R, 60 + 8 * R.level), radius = 1.2, pierce = 999, life = 6, back = 1.6,
               missile = "missile-griffon-hammer", drag = true,
               onTick = function(R2, s, dt)
                 S.ForNear(R2, s.x, s.y, s.radius + 0.3, function(e)
                   if not e.boss then e.x, e.y = Clamp(e.x + s.vx * dt * 0.9), Clamp(e.y + s.vy * dt * 0.9); e.ox, e.oy = e.x, e.y end
                 end)
                 return true
               end})
    h.atkT = 0
    Sfx("explosion")
  end}
AB.summondaemon = {name = "Summon Daemon", cd = 20, desc = "A daemon fights for you for 12 s",
  use = function(R, tx, ty)
    local al = S.AddAlly(R, "unit-daemon", 12, {kind = "daemon", dmg = 18 + 3 * R.level, speed = 3.2, size = 0.9})
    Fx(R, al.x, al.y, "missile-daemon-fire", 0.6)
    Sfx("death and decay")
  end}
AB.vision = {name = "Vision", cd = 18, desc = "Foes and their missiles slow down for 3 s",
  use = function(R) R.visionT = 3; Sfx("holy vision") end}
AB.shadowcouncil = {name = "Shadow Council", cd = 16, desc = "Three shades stand around you for 5 s, each striking with your weapon",
  use = function(R) R.shadesT = 5; Sfx("touch of darkness") end}
AB.dragonnet = {name = "Dragonmaw Net", cd = 9, desc = "A net in a cone ahead holds foes still for 2.5 s",
  use = function(R, tx, ty)
    local h = R.hero
    local ux, uy = Aim(R, tx, ty)
    S.ForNear(R, h.x, h.y, 5 * (R.areaMul or 1), function(e, dx, dy, d2)
      local d = sqrt(d2)
      if d < 0.3 or (dx * ux + dy * uy) / d >= 0.55 then e.stun = max(e.stun or 0, e.boss and 0.5 or 2.5) end
    end)
    for k = 1, 4 do Fx(R, h.x + ux * k * 1.2, h.y + uy * k * 1.2, "missile-normal-spell", 0.4) end
  end}
AB.swap = {name = "Swap", cd = 4, desc = "Trade places with your brother; foes at both spots are hit",
  use = function(R)
    local b = R.brother
    if not b or b.life <= 0 then return false end
    local h = R.hero
    local d = Dmg(R, 30 + 4 * R.level)
    h.x, h.y, b.x, b.y = b.x, b.y, h.x, h.y
    b.ox, b.oy = b.x, b.y
    for _, p in ipairs({h, b}) do
      S.ForNear(R, p.x, p.y, 1.6 * (R.areaMul or 1), function(e) S.Hurt(R, e, d) end)
      Fx(R, p.x, p.y, "missile-explosion", 0.4)
    end
  end}
AB.pit = {name = "Pit", cd = 12, desc = "A pit at the spot for 4 s: small foes fall in, big ones are stuck",
  use = function(R, tx, ty)
    local h = R.hero
    local ux, uy, d = Aim(R, tx, ty)
    d = min(6, max(2, d))
    R.pit = {x = Clamp(h.x + ux * d), y = Clamp(h.y + uy * d), r = 2 * (R.areaMul or 1), t = 4, held = {}}
    Sfx("explosion")
  end}
local ShipAI
AB.broadside = {name = "Broadside", cd = 18, desc = "A warship sails past where you aim, firing at all it passes",
  use = function(R, tx, ty)
    local h = R.hero
    local ux, uy = Aim(R, tx, ty)
    local T = S.StatTotals(R)
    local main = S.MainOf(R.H)
    local al = S.AddAlly(R, "unit-battleship", 3.2, {kind = "ship", script = ShipAI, size = 1.0, harmless = true,
      vx = ux * 8, vy = uy * 8, shotDmg = (10 + 0.8 * (T[main] or 20)) * R.dmgMul, src = "ab:broadside", hitAt = {}})
    al.x, al.y = Clamp(h.x - ux * 12), Clamp(h.y - uy * 12)
    al.ox, al.oy = al.x, al.y
    al.dir = S.Facing(ux, uy, 4)
    Sfx("catapult-ballista attack")
  end}
ShipAI = function(R, a, dt)
  a.ox, a.oy = a.x, a.y
  a.x, a.y = Clamp(a.x + a.vx * dt), Clamp(a.y + a.vy * dt)
  a.moving, a.animT = true, a.animT + dt
  a.fireT = (a.fireT or 0) - dt
  if a.fireT <= 0 then
    a.fireT = 0.15
    S.ForNear(R, a.x, a.y, 2.5 * (R.areaMul or 1), function(e)
      if (a.hitAt[e] or 0) <= R.t then a.hitAt[e] = R.t + 0.6; S.Hurt(R, e, a.shotDmg, a.src) end
    end)
    local px, py = -a.vy / 8, a.vx / 8
    Fx(R, a.x + px * 1.5, a.y + py * 1.5, "missile-small-cannon", 0.3)
    Fx(R, a.x - px * 1.5, a.y - py * 1.5, "missile-small-cannon", 0.3)
  end
end
AB.massteleport = {name = "Mass Teleport", cd = 14, desc = "Nearby foes are flung far across the field",
  use = function(R)
    local h = R.hero
    S.ForNear(R, h.x, h.y, 5 * (R.areaMul or 1), function(e)
      if e.boss then S.Knock(R, e, h.x, h.y, 3); return end
      for _ = 1, 8 do
        local x, y = 1 + random() * (S.ARENA - 2), 1 + random() * (S.ARENA - 2)
        if (x - h.x) ^ 2 + (y - h.y) ^ 2 > 400 then e.x, e.y, e.ox, e.oy = x, y, x, y; break end
      end
    end)
    Fx(R, h.x, h.y, "missile-normal-spell", 0.6, 5)
    Sfx("holy vision")
  end}
AB.avatar = {name = "Avatar", cd = 18, desc = "6 s grown into stone: +10 armor, and whatever you walk into is flung aside",
  use = function(R) R.avatarT = 6; S.Recalc(R); Sfx("explosion") end}
AB.judgement = {name = "Judgement", cd = 14, desc = "Light falls on every elite and boss near you",
  use = function(R)
    local h = R.hero
    local list = {}
    for _, e in ipairs(R.ents) do
      if not e.dead and (e.elite or e.boss) and (e.x - h.x) ^ 2 + (e.y - h.y) ^ 2 < 144 and #list < 6 then list[#list + 1] = e end
    end
    if #list == 0 then list = Closest(R, h.x, h.y, 10, 3) end
    if #list == 0 then return false end
    for _, e in ipairs(list) do S.Danger(R, e.x, e.y, 1.5, 0.5, 0, Dmg(R, 80 + 10 * R.level), "judgement") end
    Sfx("holy vision")
  end}
AB.ward = {name = "Ward of Quel'Thalas", cd = 16, desc = "Nothing can enter the dome for 4 s",
  use = function(R)
    local h = R.hero
    R.ward = {x = h.x, y = h.y, r = 2.5, t = 4}
    Sfx("holy vision")
  end}

---------------------------------------------------------------------------
-- the run: start, ticks and hooks
---------------------------------------------------------------------------
local BrotherAI
local function SpawnBrother(R)
  local al = S.AddAlly(R, "unit-grunt", 1e9, {kind = "brother", brother = true, tint = {0.3, 0.3, 0.3}, script = BrotherAI, src = "hero:brothers"})
  al.maxhp = floor(60 + 8 * R.level); al.hp = al.maxhp
  R.brother = al
end
BrotherAI = function(R, a, dt)
  if a.hp <= 0 then a.life = 0; R.brotherT = 10; return end
  local h = R.hero
  a.ox, a.oy = a.x, a.y
  local t = S.Nearest(R, h.x, h.y, 5)
  local tx, ty = t and t.x or h.x + 1.2, t and t.y or h.y
  local dx, dy = tx - a.x, ty - a.y
  local d = sqrt(dx * dx + dy * dy)
  a.dir = S.Facing(dx, dy, a.dir)
  a.moving = d > 0.8
  if a.moving then
    local sp = 2.6 * dt
    a.x, a.y = Clamp(a.x + dx / d * min(d, sp)), Clamp(a.y + dy / d * min(d, sp))
    a.animT = a.animT + dt
  end
  a.hitCD = a.hitCD - dt
  if t and d <= 1.0 and a.hitCD <= 0 then
    a.hitCD, a.atkT = 1.0, 0
    S.Hurt(R, t, (12 + 2 * R.level) * R.dmgMul, a.src)
  end
  if a.atkT then a.atkT = a.atkT + dt; if a.atkT > 0.6 then a.atkT = nil end end
  -- the foes he draws wear him down
  local hit = 0
  S.ForNear(R, a.x, a.y, 0.9, function(e) if not e.harmless then hit = hit + (e.u.dmg or 6) end end)
  if hit > 0 then a.hp = a.hp - hit * 0.5 * dt * (R.T and R.T.foeDmg or 1) end
end

function S.RosterStart(R)
  if not S.ROSTER[R.heroKind] then return end
  R.roster = true
  R.hitBy = {}
  if R.H.passive == "manashield" then R.mshield = 0 end
  if R.H.passive == "brothers" then R.brotherT = 0 end   -- (he joins on the first step)
end

-- after the stats
function S.RosterRecalc(R)
  local h = R.hero
  if R.avatarT and R.avatarT > 0 then h.armor = h.armor + 10 end
  if R.H.passive == "manashield" then R.mshieldMax = floor(h.maxhp * 0.25) end
end

-- every hit on a foe
function S.RosterHurt(R, e, dmg, src)
  local p = R.H.passive
  e.lastSrc = src
  if p == "trollbane" and not e.tbHit and src ~= "env:blast" then e.tbHit = true; dmg = dmg * 3 end
  if p == "shadowcurse" then
    dmg = dmg * (1 + 0.04 * (e.curse or 0))
    if (e.curseT or 0) <= R.t then e.curse = min(5, (e.curse or 0) + 1); e.curseT = R.t + 0.4 end
  end
  if p == "doomweight" and (src == "sk:doomhammer" or src == "ab:doomstrike") and (e.staggerAt or 0) <= R.t then
    e.stun = max(e.stun or 0, e.boss and 0.12 or 0.35)
    e.staggerAt = R.t + 1.2
  end
  if src == "sk:bloodseeker" then
    e.bleed = min(5, (e.bleed or 0) + 1)
    e.bleedT = R.t + 4
    e.bleedDps = R.bleedDps or 2.5
    if not e.bleedListed then e.bleedListed = true; R.bleeding = R.bleeding or {}; R.bleeding[#R.bleeding + 1] = e end
  end
  return dmg
end

-- a foe falls
function S.RosterKill(R, e)
  local p = R.H.passive
  if p == "felcorruption" and e.lastSrc == "sk:felbeam" then
    local d = Dmg(R, 12 + 2 * R.level)
    S.ForNear(R, e.x, e.y, 1.6 * (R.areaMul or 1), function(o) if o ~= e then S.Hurt(R, o, d, "hero:felcorruption") end end)
    Fx(R, e.x, e.y, "missile-daemon-fire", 0.5)
  end
  if (e.bleed or 0) > 0 and random() < 0.5 and S.DropPickup then S.DropPickup(R, e.x, e.y, "blood", 1.5 + 0.2 * R.level) end
  if p == "shadowcurse" and (e.curse or 0) > 0 then
    for _, o in ipairs(Closest(R, e.x, e.y, 3, 3)) do
      if o ~= e then o.curse = max(o.curse or 0, e.curse) end
    end
  end
end

-- the hero is hit: sidestep, mana shield, wrath, and who did it
function S.RosterHeroHurt(R, dmg)
  local h = R.hero
  local p = R.H.passive
  if R.attacker then
    local B = R.hitBy
    B[#B + 1] = {e = R.attacker, t = R.t}
    if #B > 12 then table.remove(B, 1) end
  end
  if p == "foresight" and R.t >= (R.sideT or 0) then
    R.sideT = R.t + 10
    local a = R.attacker
    local dx, dy = a and (h.x - a.x) or 1, a and (h.y - a.y) or 0
    local d = max(0.01, sqrt(dx * dx + dy * dy))
    h.x, h.y = Clamp(h.x - dy / d * 0.8), Clamp(h.y + dx / d * 0.8)
    Fx(R, h.x, h.y, "missile-normal-spell", 0.3)
    return 0
  end
  if p == "manashield" then
    R.mshieldHit = R.t
    local take = min(R.mshield or 0, dmg)
    R.mshield = (R.mshield or 0) - take
    dmg = dmg - take
  end
  if p == "direresolve" then
    R.wrath = (R.wrath or 0) + dmg
    if R.wrath >= h.maxhp * 0.3 then
      local d = Dmg(R, 20 + R.wrath * 1.5)
      R.wrath = 0
      S.ForNear(R, h.x, h.y, 3 * (R.areaMul or 1), function(e) S.Hurt(R, e, d, "hero:direresolve") end)
      Fx(R, h.x, h.y, "missile-exorcism", 0.6, 3)
    end
  end
  return dmg
end

-- the foresight: more time on warnings meant for the hero
function S.RosterWarn(R, delay)
  if R.H.passive == "foresight" then return delay + 0.3 end
  return delay
end

-- the weapon fired: the shades strike too
function S.RosterCast(R, id, lv)
  if not (R.shadesT and R.shadesT > 0) or R.inShade or id ~= R.H.skill then return end
  local h = R.hero
  local sk = K[id]
  R.inShade = true
  local x0, y0, mul = h.x, h.y, R.dmgMul
  R.dmgMul = mul * 0.5
  for k = 0, 2 do
    local a = R.t * 0.8 + k * 2 * PI / 3
    h.x, h.y = Clamp(x0 + cos(a) * 2), Clamp(y0 + sin(a) * 2)
    R.src = "ab:shadowcouncil"
    sk.fire(R, lv)
  end
  R.src = nil
  h.x, h.y, R.dmgMul = x0, y0, mul
  R.inShade = nil
end

-- keep foes out of a circle
local function PushOut(e, x, y, r)
  local dx, dy = e.x - x, e.y - y
  local d2 = dx * dx + dy * dy
  if d2 < r * r then
    local d = sqrt(d2)
    if d < 0.01 then dx, dy, d = 1, 0, 1 end
    e.x, e.y = Clamp(x + dx / d * r), Clamp(y + dy / d * r)
  end
end
-- after a foe moves: rocks and the ward stand in its way (chains onto any earlier hook)
do
  local prev = S.KitAfterMove
  S.KitAfterMove = function(R, e, ox, oy)
    if prev then prev(R, e, ox, oy) end
    if not R.roster or e.boss == "round" and e.flies then return end
    for _, k in ipairs(R.rocks or {}) do PushOut(e, k.x, k.y, k.r + 0.35) end
    if R.ward then PushOut(e, R.ward.x, R.ward.y, R.ward.r) end
  end
  -- the brother draws the foes near him
  local prevSteer = S.KitSteer
  S.KitSteer = function(R, e, mvx, mvy, dx, dy, d, dt)
    if prevSteer then mvx, mvy = prevSteer(R, e, mvx, mvy, dx, dy, d, dt) end
    local b = R.brother
    if b and b.life > 0 and not e.boss then
      local bx, by = b.x - e.x, b.y - e.y
      local bd = sqrt(bx * bx + by * by)
      if bd < 3 and bd < d and bd > 0.6 then mvx, mvy = bx / bd * e.speed, by / bd * e.speed end
    end
    return mvx, mvy
  end
end

function S.RosterTick(R, dt)
  local h, now = R.hero, R.t
  -- bleeding
  local B = R.bleeding
  if B then
    for i = #B, 1, -1 do
      local e = B[i]
      if e.dead or (e.bleedT or 0) <= now then
        if not e.dead then e.bleed = 0 end
        e.bleedListed = nil
        table.remove(B, i)
      else
        S.Hurt(R, e, (e.bleedDps or 2) * (e.bleed or 1) * R.dmgMul * dt, "sk:bloodseeker:bleed")
      end
    end
  end
  -- chains: hurt and drag together
  local CS = R.chains
  if CS then
    for ci = #CS, 1, -1 do
      local C = CS[ci]
      C.t = C.t - dt
      local cx, cy, n = 0, 0, 0
      for _, e in ipairs(C.foes) do if not e.dead then cx, cy, n = cx + e.x, cy + e.y, n + 1 end end
      if C.t <= 0 or n == 0 then table.remove(CS, ci)
      else
        cx, cy = cx / n, cy / n
        for _, e in ipairs(C.foes) do
          if not e.dead then
            S.Hurt(R, e, C.dps * dt, C.src)
            if not e.boss then
              local dx, dy = cx - e.x, cy - e.y
              local d = sqrt(dx * dx + dy * dy)
              if d > 0.4 then e.x, e.y = e.x + dx / d * 1.2 * dt, e.y + dy / d * 1.2 * dt end
            end
          end
        end
      end
    end
    if #CS == 0 then R.chains = nil end
  end
  -- traps snap on the first foe in them
  local T = R.traps
  if T then
    for i = #T, 1, -1 do
      local tr = T[i]
      tr.life = tr.life - dt
      local caught
      if tr.life > 0 then
        S.ForNear(R, tr.x, tr.y, 0.6, function(e) if not caught and not e.harmless then caught = e end end)
      end
      if caught then
        S.Hurt(R, caught, tr.dmg, tr.src)
        caught.stun = max(caught.stun or 0, caught.boss and 0.3 or 1.5)
        Fx(R, tr.x, tr.y, "missile-hit", 0.3)
        table.remove(T, i)
      elseif tr.life <= 0 then table.remove(T, i) end
    end
  end
  -- the pit
  local pit = R.pit
  if pit then
    pit.t = pit.t - dt
    if pit.t <= 0 then R.pit = nil
    else
      S.ForNear(R, pit.x, pit.y, pit.r, function(e)
        if e.dead or e.harmless then return end
        if not e.boss and not e.elite and (e.tier or 1) < 3 then S.Hurt(R, e, e.hp + 1, "ab:pit")
        else
          pit.held[e] = (pit.held[e] or 0) + dt
          if not e.boss or pit.held[e] < 1 then e.stun = max(e.stun or 0, 0.15) end
        end
      end)
    end
  end
  -- anvils land as rocks; rocks wear away
  if R.anvilsDue then
    for i = #R.anvilsDue, 1, -1 do
      local a = R.anvilsDue[i]
      a.t = a.t - dt
      if a.t <= 0 then
        R.rocks = R.rocks or {}
        if #R.rocks >= 6 then table.remove(R.rocks, 1) end
        R.rocks[#R.rocks + 1] = {x = a.x, y = a.y, r = 0.7, life = 8}
        table.remove(R.anvilsDue, i)
      end
    end
  end
  if R.rocks then
    for i = #R.rocks, 1, -1 do R.rocks[i].life = R.rocks[i].life - dt; if R.rocks[i].life <= 0 then table.remove(R.rocks, i) end end
  end
  -- Avatar: fling what you walk into
  if R.avatarT then
    R.avatarT = R.avatarT - dt
    h.size = 1.5
    local d = Dmg(R, 20 + 3 * R.level)
    S.ForNear(R, h.x, h.y, 1.2, function(e)
      if (e.flungAt or 0) <= now then
        e.flungAt = now + 0.5
        S.Knock(R, e, h.x, h.y, e.boss and 0.5 or 3)
        S.Hurt(R, e, d, "ab:avatar")
      end
    end)
    if R.avatarT <= 0 then R.avatarT, h.size = nil, nil; S.Recalc(R) end
  end
  -- the ward: foes are kept out by the move hook; foe missiles die at its edge
  if R.ward then
    R.ward.t = R.ward.t - dt
    if R.ward.t <= 0 then R.ward = nil
    else
      local w = R.ward
      for _, s in ipairs(R.shots) do
        if s.foe and (s.x - w.x) ^ 2 + (s.y - w.y) ^ 2 < w.r * w.r then s.life = 0 end
      end
    end
  end
  -- Vision: the foes' time slows
  if R.visionT then
    R.visionT = R.visionT - dt
    R.foeTime = 0.4
    if R.visionT <= 0 then R.visionT, R.foeTime = nil, nil end
  end
  if R.shadesT then R.shadesT = R.shadesT - dt; if R.shadesT <= 0 then R.shadesT = nil end end
  -- the brother comes back
  if R.H.passive == "brothers" and (not R.brother or R.brother.life <= 0) then
    R.brotherT = (R.brotherT or 0) - dt
    if R.brotherT <= 0 then SpawnBrother(R) end
  end
  -- the mana shield recharges after 3 s unhurt
  if R.mshieldMax then
    if now - (R.mshieldHit or -10) >= 3 then R.mshield = min(R.mshieldMax, (R.mshield or 0) + R.mshieldMax * 0.04 * dt * 10) end
  end
  -- a hero's own recent attackers (old ones drop off)
  local HB = R.hitBy
  while HB and HB[1] and now - HB[1].t > 2 do table.remove(HB, 1) end
end

---------------------------------------------------------------------------
-- every hero's mechanics, as tags: no tag may appear twice (tests check)
---------------------------------------------------------------------------
S.MECHANICS = {
  footman = {"melee-arc", "block-hit", "dash-stun"},
  grunt = {"wide-swing", "kills-speed", "leap-smash"},
  archer = {"nearest-shot", "range-bonus", "roll-volley"},
  axethrower = {"bouncing-axe", "extra-bounce", "speed-burst"},
  knight = {"long-thrust", "move-damage", "long-charge"},
  ogre = {"knockback-club", "big-health", "shockwave-ring"},
  mage = {"chain-jump", "spell-per-level", "teleport-self"},
  ["death-knight"] = {"homing-pierce", "kill-heal-raise", "rot-ground"},
  uther = {"heal-sear", "heal-boost", "light-beam"},
  lothar = {"sword-arc", "footman-join", "call-footmen"},
  kurdan = {"line-bounce-hammer", "fly-fast", "swoop-smash"},
  chogall = {"runes-burst", "spell-cooldown", "bloodlust-buff"},
  korgath = {"wander-storm", "crit-chance", "spin-steel"},
  deathwing = {"fire-cone", "damage-reduction", "fire-ring"},
  x01 = {"totem-fence", "third-hit-discharge", "element-shift"},
  x02 = {"chill-freeze-wall", "frozen-burst", "wave-sweep"},
  x03 = {"mark-seize", "unseen-veil", "fear-wail"},
  x04 = {"twin-blades-reflect", "close-foes-guard", "pull-challenge"},
  x05 = {"soul-collect", "ice-trail-slide", "spend-souls"},
  orgrim = {"boomerang", "stagger", "huge-boomerang-drag"},
  guldan = {"ramping-beam", "kill-explode", "summon-daemon"},
  kilrogg = {"bleed-blood-heal", "early-warning-sidestep", "slow-time"},
  nerzhul = {"tether-drag", "curse-spread", "shade-copies"},
  zuluhed = {"flying-pets", "pets-grow", "cone-net"},
  rendmaim = {"cross-spears-twin", "brother-taunt", "swap-places"},
  thoras = {"step-traps", "first-hit-triple", "pit"},
  daelin = {"delayed-cannon", "long-dash", "ship-pass"},
  antonidas = {"zapping-orb", "skill-count-power", "scatter-foes"},
  magni = {"rock-obstacles", "gear-bonus", "grow-fling"},
  gavinrad = {"retaliate-bolts", "wrath-burst", "smite-elites"},
  anasterian = {"auto-lunge", "mana-shield", "keep-out-dome"},
}
