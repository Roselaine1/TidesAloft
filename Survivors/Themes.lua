-- TidesAloft Survivors: build themes - every skill has a school and a form; holding a school pays
local ADDON, ns = ...
local S = ns.SURV
local floor, min, max, random = math.floor, math.min, math.max, math.random

S.SCHOOLS = {
  steel  = {name = "Steel",  color = {0.8, 0.82, 0.86}, passive = "weaponry"},
  fire   = {name = "Fire",   color = {1, 0.55, 0.2},    passive = "pyromancy"},
  frost  = {name = "Frost",  color = {0.55, 0.8, 1},    passive = "frostcraft"},
  storm  = {name = "Storm",  color = {0.55, 0.65, 1},   passive = "stormcalling"},
  arcane = {name = "Arcane", color = {0.8, 0.55, 1},    passive = "arcana"},
  shadow = {name = "Shadow", color = {0.6, 0.45, 0.7},  passive = "necromancy"},
  holy   = {name = "Holy",   color = {1, 0.9, 0.5},     passive = "faith"},
}
S.SCHOOL_ORDER = {"steel", "fire", "frost", "storm", "arcane", "shadow", "holy"}

-- skill -> {school, form}
local TAG = {
  sword = {"steel", "melee"}, axes = {"steel", "missile"}, arrows = {"steel", "missile"}, bolt = {"steel", "missile"},
  cleave = {"steel", "melee"}, lance = {"steel", "melee"}, club = {"steel", "melee"},
  fireball = {"fire", "missile"}, breath = {"fire", "area"}, flameshield = {"fire", "aura"}, sappers = {"fire", "summon"},
  blizzard = {"frost", "area"},
  lightning = {"storm", "missile"}, hammer = {"storm", "missile"}, whirlwind = {"storm", "area"},
  runes = {"arcane", "area"}, slow = {"arcane", "area"}, polymorph = {"arcane", "control"},
  deathcoil = {"shadow", "missile"}, holylight = {"holy", "aura"},
  s01 = {"storm", "area"}, s02 = {"frost", "missile"}, s03 = {"shadow", "missile"}, s04 = {"steel", "melee"},
  s05 = {"frost", "melee"}, s06 = {"steel", "melee"}, s07 = {"shadow", "area"}, s08 = {"arcane", "missile"},
  s09 = {"arcane", "area"}, s10 = {"steel", "melee"}, s11 = {"holy", "area"}, s12 = {"holy", "area"},
  s13 = {"steel", "melee"}, s14 = {"steel", "missile"}, s15 = {"storm", "melee"}, s16 = {"fire", "missile"},
  doomhammer = {"steel", "melee"}, felbeam = {"shadow", "area"}, bloodseeker = {"steel", "missile"},
  spiritchains = {"shadow", "control"}, whelps = {"fire", "summon"}, spearcross = {"steel", "missile"},
  snares = {"steel", "control"}, cannonade = {"fire", "missile"}, arcaneorb = {"arcane", "missile"},
  anvils = {"steel", "area"}, retribution = {"holy", "area"}, felomelorn = {"fire", "melee"},
  s17 = {"holy", "melee"}, s18 = {"shadow", "melee"}, s19 = {"fire", "area"}, s20 = {"arcane", "control"},
}
S.SKILL_TAGS = TAG

local function Base(id)
  local ev = S.EVOLVED and S.EVOLVED[id]
  return ev and ev.from or id
end
S.SkillBase = Base
function S.SkillSchool(id) local t = TAG[Base(id)]; return t and t[1] end
function S.SkillForm(id) local t = TAG[Base(id)]; return t and t[2] end

-- how many of a school you hold: its skills (evolutions count) and its passive (from rank 1);
-- a one-skill school's passive counts once more at rank 3
local SOLO = {frost = true, shadow = true, holy = true}
function S.ThemeCount(R, school)
  local n = 0
  for id in pairs(R.skills or {}) do if S.SkillSchool(id) == school then n = n + 1 end end
  local r = (R.passives or {})[S.SCHOOLS[school].passive] or 0
  if r >= 1 then n = n + 1 end
  if SOLO[school] and r >= 3 then n = n + 1 end
  return n
end
-- what counts toward a school's set, by name ("Fireball", "Pyromancy 2")
function S.ThemeSources(R, school)
  local out = {}
  for _, id in ipairs(S.SKILL_ORDER) do if R.skills[id] and S.SkillSchool(id) == school then out[#out + 1] = S.SKILLS[id].name end end
  for id in pairs(R.skills or {}) do
    local sk = S.SKILLS[id]
    if sk and S.SkillSchool(id) == school and (sk.signature or (S.EVOLVED and S.EVOLVED[id])) then out[#out + 1] = sk.name end
  end
  local pid = S.SCHOOLS[school].passive
  local r = (R.passives or {})[pid] or 0
  if r >= 1 then out[#out + 1] = ("%s %d"):format(S.PASSIVES[pid].name, r) end
  return out
end
-- what each set does (keep in step with the numbers below)
S.SET_TEXT = {
  steel  = {"+10% Steel damage", "Every 5th Steel hit strikes twice"},
  fire   = {"Fire hits burn for 3 s", "Burning foes explode when they die"},
  frost  = {"Frost hits chill: 40% slower", "Chilled foes take +40% damage"},
  storm  = {"Storm hits jump to 2 more foes", "A bolt hits the crowd every 5 s"},
  arcane = {"Arcane areas +25% bigger", "Arcane skills recharge 20% faster"},
  shadow = {"Shadow kills heal 2", "Shadow hits curse: +25% damage taken"},
  holy   = {"Healing also shields you", "Holy skills +30% vs elites, bosses"},
}
-- the set tier: 2 held -> 1, 3 held -> 2 (the Spellblade lowers each by one)
function S.ThemeTier(R, school)
  local C = R.tierC
  if C and C[school] then return C[school] end
  local t = S.ThemeTierNow(R, school)
  if C then C[school] = t end
  return t
end
function S.ThemeTierNow(R, school)
  local n = S.ThemeCount(R, school)
  if n > 0 and R.uniq and R.uniq.spellblade then n = n + 1 end
  return n >= 3 and 2 or (n >= 2 and 1 or 0)
end

-- a school's damage: its passive, gear (Task: school stats), and its set bonus
function S.SchoolDamage(R, school)
  if not school then return 1 end
  local P = R.passives or {}
  local m = 1 + 0.10 * (P[S.SCHOOLS[school].passive] or 0) + ((R.schoolDmg or {})[school] or 0)
  if S.SetDamage then m = m + S.SetDamage(R, school) end
  if R.uniq and R.uniq.focus then
    local a, b = S.FocusSchools(R)
    if school == a or school == b then m = m + 0.20 end
  end
  return m
end
-- the Prism of Focus: your two biggest schools (by skills held; ties go to the earlier school)
function S.FocusSchools(R)
  local C = R.tierC
  if C and C.focusA ~= nil then return C.focusA or nil, C.focusB or nil end
  local a, an, b, bn = nil, 0, nil, 0
  for _, k in ipairs(S.SCHOOL_ORDER) do
    local n = S.ThemeCount(R, k)
    if n > an then a, an, b, bn = k, n, a, an
    elseif n > bn then b, bn = k, n end
  end
  if C then C.focusA, C.focusB = a or false, b or false end
  return a, b
end
-- every skill's hit: its school, and Piercing Shots for missiles
-- a hit's source -> {skill id, school, form}, worked out once per source (this runs on every hit)
local SRC = {}
local function Source(src)
  local v = SRC[src]
  if v == nil then
    v = false
    if type(src) == "string" and src:sub(1, 3) == "sk:" then
      local id = src:sub(4)
      v = {id, S.SkillSchool(id), S.SkillForm(id)}
    end
    SRC[src] = v
  end
  return v
end
function S.ThemeHurt(R, e, dmg, src)
  if e.curseT and e.curseT > 0 then dmg = dmg * 1.25 end   -- (Shadow 3: a curse makes every hit land harder)
  if R.pw and S.PowerHurt then dmg = S.PowerHurt(R, e, dmg) end
  local v = src and Source(src)
  if not v then return dmg end
  local id, school = v[1], v[2]
  e.lastSkill = id
  if not school then return dmg end
  local m = S.SchoolDamage(R, school)
  if v[3] == "missile" then m = m + 0.10 * ((R.passives or {}).pierce or 0) end
  dmg = dmg * m
  if S.SetHit then dmg = S.SetHit(R, e, dmg, id, school) end
  return dmg
end
-- a skill's area: Rune of Reach grows areas (and the Arcane set its own)
function S.FormArea(R, id)
  local a = R.areaMul or 1
  local form = S.SkillForm(id)
  if form == "area" then a = a * (1 + 0.08 * ((R.passives or {}).magnet or 0)) end
  if form == "melee" and (R.meleeReach or 0) > 0 then a = a * (1 + R.meleeReach / 2) end
  if S.SetArea then a = a * S.SetArea(R, id) end
  return a
end

---------------------------------------------------------------------------
-- set bonuses (tier 1: 2 held, tier 2: 3 held) and the school passives' rank-3 twists
---------------------------------------------------------------------------
local function Rank(R, school) return (R.passives or {})[S.SCHOOLS[school].passive] or 0 end
local function Tier(R, school) return S.ThemeTier(R, school) end
S.PASSIVES.weaponry.twist     = "Rank 3: Steel hits crit 10% more often"
S.PASSIVES.pyromancy.twist    = "Rank 3: burns last 2 s longer"
S.PASSIVES.frostcraft.twist   = "Rank 3: chills last 1 s longer"
S.PASSIVES.stormcalling.twist = "Rank 3: Storm hits jump once more"
S.PASSIVES.arcana.twist       = "Rank 3: Arcane areas +15%"
S.PASSIVES.necromancy.twist   = "Rank 3: Shadow kills heal 1 more"
S.PASSIVES.faith.twist        = "Rank 3: your heals are 25% stronger"

function S.SetDamage(R, school)
  if school == "steel" and Tier(R, "steel") >= 1 then return 0.10 end
  return 0
end
function S.SetArea(R, id)
  if S.SkillSchool(id) ~= "arcane" then return 1 end
  local a = Tier(R, "arcane") >= 1 and 1.25 or 1
  if Rank(R, "arcane") >= 3 then a = a * 1.15 end
  return a
end
function S.SetCd(R, id)
  return (S.SkillSchool(id) == "arcane" and Tier(R, "arcane") >= 2) and 0.8 or 1
end
function S.ThemeSpeed(R, e) return (e.chillT or 0) > 0 and 0.6 or 1 end

-- foes with a theme timer on them (burn, chill, curse): ticked here, not by a sweep of the horde
local function Mark(R, e)
  if not e.themed then e.themed = true; R.themed = R.themed or {}; R.themed[#R.themed + 1] = e end
end
-- the n nearest other foes within r of e (the step's grid when it's built; a plain scan before the first step)
local function Others(R, e, n, r)
  local best, bd = {}, {}
  local function consider(o, d2)
    if o == e or o.dead or o.harmless or o.ally then return end
    if #best < n then best[#best + 1], bd[#bd + 1] = o, d2
    else
      local wi, wd = 1, bd[1]
      for i = 2, #bd do if bd[i] > wd then wi, wd = i, bd[i] end end
      if d2 < wd then best[wi], bd[wi] = o, d2 end
    end
  end
  if R.tierC and R.gstamp and S.ForNear then   -- (inside a step: the grid is current)
    S.ForNear(R, e.x, e.y, r, function(o, dx, dy, d2) consider(o, d2) end)
  else
    local r2 = r * r
    for _, o in ipairs(R.ents) do
      local d2 = (o.x - e.x) ^ 2 + (o.y - e.y) ^ 2
      if d2 <= r2 then consider(o, d2) end
    end
  end
  return best
end

function S.SetHit(R, e, dmg, id, school)
  e.lastSchool = school
  if school == "steel" then
    if Tier(R, "steel") >= 2 then
      R.steelN = (R.steelN or 0) + 1
      if R.steelN % 5 == 0 then dmg = dmg * 2 end
    end
    if Rank(R, "steel") >= 3 and random() < 0.10 then dmg = dmg * 2 end
  elseif school == "fire" then
    if Tier(R, "fire") >= 1 then
      e.burnT = 3 + (Rank(R, "fire") >= 3 and 2 or 0)
      e.burnDps = max(e.burnDps or 0, dmg * 0.10)
      Mark(R, e)
    end
  elseif school == "frost" then
    local t = Tier(R, "frost")
    if t >= 2 and (e.chillT or 0) > 0 then dmg = dmg * 1.4 end
    if t >= 1 then e.chillT = 2 + (Rank(R, "frost") >= 3 and 1 or 0); Mark(R, e) end
  elseif school == "storm" then
    -- (at most 12 jumps a step: a whirlwind in a crowd would otherwise search for targets on every tick)
    local C = R.tierC
    if C then C.jumps = (C.jumps or 0) + 1 end
    if Tier(R, "storm") >= 1 and not R.inJump and not (C and C.jumps > 12) then
      R.inJump = true
      for _, o in ipairs(Others(R, e, Rank(R, "storm") >= 3 and 3 or 2, 3)) do S.Hurt(R, o, dmg * 0.6, "set:storm") end
      R.inJump = nil
    end
  elseif school == "shadow" then
    if Tier(R, "shadow") >= 2 then e.curseT = 4; Mark(R, e) end
  elseif school == "holy" then
    if Tier(R, "holy") >= 2 and (e.elite or e.boss) then dmg = dmg * 1.3 end
  end
  return dmg
end
-- a curse makes every hit land harder (not only the skill's)
function S.CurseMul(e) return (e.curseT or 0) > 0 and 1.25 or 1 end

function S.ThemeTick(R, dt)
  local T = R.themed
  if T then
    R.burnAcc = (R.burnAcc or 0) + dt
    local burnNow = R.burnAcc >= 0.5
    local step = R.burnAcc
    if burnNow then R.burnAcc = 0 end
    local i = 1
    while i <= #T do
      local e = T[i]
      if e.dead then
        e.themed = nil; T[i] = T[#T]; T[#T] = nil
      else
        if (e.burnT or 0) > 0 then
          e.burnT = e.burnT - dt
          if burnNow then S.Hurt(R, e, e.burnDps * step, "set:fire") end
        end
        if (e.chillT or 0) > 0 then e.chillT = e.chillT - dt end
        if (e.curseT or 0) > 0 then e.curseT = e.curseT - dt end
        if (e.burnT or 0) <= 0 and (e.chillT or 0) <= 0 and (e.curseT or 0) <= 0 and not e.dead then
          e.burnDps = nil; e.themed = nil; T[i] = T[#T]; T[#T] = nil
        else i = i + 1 end
      end
    end
  end
  -- Storm 3: a bolt on the crowd every 8 s
  if Tier(R, "storm") >= 2 then
    R.stormT = (R.stormT or 5) - dt
    if R.stormT <= 0 then
      R.stormT = 5
      local best, bn = nil, -1
      for k = 1, 12 do
        local o = R.ents[random(max(1, #R.ents))]
        if o and not o.dead and not o.harmless and not o.ally then
          local n = #Others(R, o, 20, 1.5)
          if n > bn then best, bn = o, n end
        end
      end
      if best then
        local d = S.Danger(R, best.x, best.y, 1.8 * (R.areaMul or 1), 0.5, 0, (40 + 6 * (R.level or 1)) * (R.dmgMul or 1), "storm")
        d.src = "set:storm"
      end
    end
  end
end

function S.ThemeKill(R, e)
  if (e.burnT or 0) > 0 and Tier(R, "fire") >= 2 then
    local d = (e.burnDps or 0) * 5
    if d > 0 then
      local r = 1.5 * (R.areaMul or 1)
      if R.tierC and R.gstamp then   -- (inside a step: the grid)
        S.ForNear(R, e.x, e.y, r, function(o) if o ~= e and not o.ally and not o.harmless then S.Hurt(R, o, d, "set:fire") end end)
      else
        for _, o in ipairs(Others(R, e, 99, r)) do S.Hurt(R, o, d, "set:fire") end
      end
      if S.AddFx then S.AddFx(R, {kind = "boom", x = e.x, y = e.y, life = 0.45, missile = "missile-explosion"}) end
    end
  end
  if e.lastSchool == "shadow" and Tier(R, "shadow") >= 1 then
    S.Heal(R, 2 + (Rank(R, "shadow") >= 3 and 1 or 0))
  end
end

-- Holy 2: healing also shields (up to 30% of max health); Faith 3: heals 25% stronger
function S.ThemeHeal(R, n)
  if Rank(R, "holy") >= 3 then n = n * 1.25 end
  if Tier(R, "holy") >= 1 then
    R.holyShield = min(R.hero.maxhp * 0.3, (R.holyShield or 0) + n)
  end
  return n
end
function S.ThemeShield(R, dmg)
  local s = R.holyShield
  if not s or s <= 0 then return dmg end
  local take = min(s, dmg)
  R.holyShield = s - take
  return dmg - take
end

---------------------------------------------------------------------------
-- offers: a card of a school you hold weighs more; a note when it completes a set
---------------------------------------------------------------------------
local function CardSchool(c)
  if c.type == "skill" then return S.SkillSchool(c.id) end
  if c.type == "passive" then local p = S.PASSIVES[c.id]; return p and p.school end
end
function S.OfferWeight(R, c)
  local school = CardSchool(c)
  if not school then return 1 end
  local n = S.ThemeCount(R, school)
  return n >= 2 and 3 or (n == 1 and 2 or 1)
end
-- what taking a card does to its school's set: "Completes Fire 2/3"
function S.ThemeNote(R, c)
  local school = CardSchool(c)
  if not school then return nil end
  local before = S.ThemeTier(R, school)
  local R2 = {skills = {}, passives = {}, uniq = R.uniq}
  for k, v in pairs(R.skills or {}) do R2.skills[k] = v end
  for k, v in pairs(R.passives or {}) do R2.passives[k] = v end
  if c.type == "skill" then R2.skills[c.id] = c.level else R2.passives[c.id] = c.level end
  local after = S.ThemeTier(R2, school)
  if after > before then return ("Completes %s %d/3: %s"):format(S.SCHOOLS[school].name, after + 1, S.SET_TEXT[school][after]) end
end
function S.OfferNote(R, c)
  local n = S.ThemeNote(R, c)
  if n then return n end
  if S.PowerNote then return S.PowerNote(R, c) end
end
