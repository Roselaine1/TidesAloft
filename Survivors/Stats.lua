-- TidesAloft Survivors: hero stats. Main stat, Stamina and ratings from level, level-up picks,
-- gear and talents; turned into the multipliers the sim reads. Every number is in a table here.
local ADDON, ns = ...
local S = ns.SURV
local floor, min, max = math.floor, math.min, math.max

S.STAT_BASE = {main = 20}
S.STAT_LEVEL = S.STAT_LEVEL or {main = 1, sta = 2}
S.STAT_RULES = {
  mainDmg = 0.001,      -- +1% damage per 10 main stat
  strArmor = 1 / 50,    -- Strength: +1 armor per 50
  agiCrit = 0.0001,     -- Agility: +0.1% crit per 10
  intCd = 0.0001,       -- Intellect: -0.1% cooldown per 10
  rating = 0.001,       -- 10 rating = 1% (crit, haste, mastery, versatility, speed, avoidance)
  versTaken = 0.0005,   -- Versatility: -0.5% damage taken per 10
  leech = 0.0001,       -- 10 rating = 0.1% of damage dealt healed
  leechCap = 3,         -- health a second, at most
  avoidCap = 0.5,
}
S.MAIN_NAMES = {str = "Strength", agi = "Agility", int = "Intellect"}

function S.MainOf(H) return (H and (H.main == "agi" or H.main == "int")) and H.main or "str" end

local RATINGS = {"str", "agi", "int", "sta", "crit", "haste", "mastery", "vers", "speed", "leech", "avoid"}
local UTILITY = {"magnet", "regen", "area", "proj", "gold", "xp", "armor", "hpMul",
                 "dsteel", "dfire", "dfrost", "dstorm", "darcane", "dshadow", "dholy", "mspeed", "reach"}

-- a gear or talent table into the totals: ratings as they are; older fractional keys
-- (cdr 0.05, crit 0.03, speed 0.04, dmg 0.1, hp 15) count as the same thing in ratings
local function AddSource(T, src, mul)
  for k, v in pairs(src or {}) do
    if type(v) == "number" then
      v = v * (mul or 1)
      if k == "dmg" then T.dmgPct = T.dmgPct + v
      elseif k == "cdr" then T.haste = T.haste + v * 1000
      elseif k == "hp" then T.sta = T.sta + v
      elseif (k == "crit" or k == "speed") and v < 1 then T[k] = T[k] + v * 1000
      elseif T[k] ~= nil then T[k] = T[k] + v
      end
    end
  end
end

S.AddStatSource = AddSource

-- the totals for a hero at a level with these picks, gear and talents
function S.StatTotalsFor(H, level, passives, gear, talent, into)
  local T = into or {}
  T.dmgPct = 0
  for _, k in ipairs(RATINGS) do T[k] = 0 end
  for _, k in ipairs(UTILITY) do T[k] = 0 end
  local main = S.MainOf(H)
  -- level 1 is the base; every level after adds main stat and Stamina
  local gained = max(0, (level or 1) - 1)
  T[main] = T[main] + S.STAT_BASE.main + S.STAT_LEVEL.main * gained
  T.sta = T.sta + S.STAT_LEVEL.sta * gained
  for id, rank in pairs(passives or {}) do
    local def = S.PASSIVES[id]
    if def and def.stat then
      local key = def.stat == "main" and main or def.stat
      T[key] = (T[key] or 0) + rank * def.per
    end
  end
  AddSource(T, gear)
  AddSource(T, talent)
  return T, main
end
-- (one table a run, filled again each step: no garbage every tick)
function S.StatTotals(R)
  R.statT = R.statT or {}
  local T, main = S.StatTotalsFor(R.H, R.level, R.passives, R.gear, R.talGear, R.statT)
  if R.boonGear then S.AddStatSource(T, R.boonGear) end
  if R.H.passive == "smith" and R.gear then S.AddStatSource(T, R.gear, 0.1) end   -- Magni: his gear counts for 10% more
  return T, main
end

function S.ApplyStats(R)
  local T, main = S.StatTotals(R)
  local Q, P, h = S.STAT_RULES, R.passives or {}, R.hero
  local g = R.gear or {}
  local tg = R.talGear or {}
  local A = S.Arena and S.Arena(R) or {}   -- (the arena's own rule)
  h.armor = (h.u.armor or 0) + (P.armor or 0) * S.PASSIVES.armor.per + T.armor + (main == "str" and floor(T.str * Q.strArmor) or 0)
  R.dmgMul = 1 + T[main] * Q.mainDmg + (T.vers + T.mastery) * Q.rating + T.dmgPct
  R.speedMul = (1 + T.speed * Q.rating) * (A.speed or 1)
  R.cdMul = (1 - T.haste * Q.rating - (main == "int" and T.int * Q.intCd or 0)) * (A.cd or 1)
  R.crit = (R.critBase or 0) + T.crit * Q.rating + (main == "agi" and T.agi * Q.agiCrit or 0)
  R.versTaken = T.vers * Q.versTaken
  R.leech = T.leech * Q.leech
  R.avoid = min(Q.avoidCap, T.avoid * Q.rating)
  R.magnet = (2.0 + (P.magnet or 0) * S.PASSIVES.magnet.per + T.magnet) * (A.magnet or 1)
  R.regen = S.BASE_REGEN + (P.regen or 0) * S.PASSIVES.regen.per + T.regen + (A.regen or 0)
  R.areaMul = 1 + T.area
  R.projBonus = floor(T.proj)
  R.goldMul = (1 + T.gold) * (A.gold or 1)
  -- build themes: school damage, missile speed, melee reach (from gear)
  R.schoolDmg = R.schoolDmg or {}
  for _, k in ipairs(S.SCHOOL_ORDER or {}) do R.schoolDmg[k] = T["d" .. k] or 0 end
  R.mspeed, R.meleeReach = T.mspeed or 0, T.reach or 0
  R.pierceBonus = (P.pierce or 0) * S.PASSIVES.pierce.per
  R.xpMul = ((R.xpBase or 1) + (P.tome or 0) * S.PASSIVES.tome.per + T.xp) * (R.round and S.ROUND_XP or 1)
  -- health: the hero's own, plus Stamina, times any bonus; a change keeps the share of health you had
  local maxhp = floor(((R.H.hp or S.HERO_HP) + T.sta) * (1 + T.hpMul) + 0.5)
  if h.maxhp and h.maxhp > 0 and maxhp ~= h.maxhp then
    h.hp = h.hp * maxhp / h.maxhp
  end
  if not h.maxhp then h.hp = maxhp end
  h.maxhp = maxhp
  if h.hp > maxhp then h.hp = maxhp end
  return T
end

-- leech: a share of damage dealt comes back, at most a few health a second
function S.Leech(R, taken)
  local rate = R.leech
  if not rate or rate <= 0 or taken <= 0 then return end
  local h = R.hero
  local sec = floor(R.t or 0)
  if R.leechSec ~= sec then R.leechSec, R.leechUsed = sec, 0 end
  local amt = min(taken * rate, S.STAT_RULES.leechCap - R.leechUsed)
  if amt > 0 then
    R.leechUsed = R.leechUsed + amt
    h.hp = min(h.maxhp, h.hp + amt)
  end
end

-- the town's character sheet: {label, value, effect}
function S.StatSheet(P, heroKind)
  local H = S.HEROES[heroKind or P.hero] or S.HEROES.footman
  local main = S.MainOf(H)
  local gear = S.ITEMS and S.ITEMS.Stats(S.EquippedList(P), main) or {}
  local tal = S.TalentStats and S.TalentStats(P, heroKind or P.hero) or {}
  local T = S.StatTotalsFor(H, 1, {}, gear, tal)
  local Q = S.STAT_RULES
  local function pct(v) return ("%d%%"):format(floor(v * 100 + 0.5)) end
  local mainFx = ("+%s damage"):format(pct(T[main] * Q.mainDmg))
  if main == "str" then mainFx = mainFx .. (", +%d armor"):format(floor(T.str * Q.strArmor))
  elseif main == "agi" then mainFx = mainFx .. (", +%s crit"):format(pct(T.agi * Q.agiCrit))
  else mainFx = mainFx .. (", -%s cooldowns"):format(pct(T.int * Q.intCd)) end
  local hp = floor(((H.hp or S.HERO_HP) + T.sta) * (1 + T.hpMul) + 0.5)
  local u = ns.R and ns.R.units and ns.R.units[H.unit] or {}
  local function row(label, v, fx, short) return {label, tostring(floor(v)), fx, short} end
  local armor = (u.armor or 0) + floor(T.armor) + (main == "str" and floor(T.str * Q.strArmor) or 0)
  return {
    row(S.MAIN_NAMES[main], T[main], mainFx, "+" .. pct(T[main] * Q.mainDmg)),
    row("Stamina", T.sta, ("%d health"):format(hp), tostring(hp)),
    row("Crit", T.crit, pct(T.crit * Q.rating) .. " chance", pct(T.crit * Q.rating)),
    row("Haste", T.haste, "-" .. pct(min(0.7, T.haste * Q.rating)) .. " cooldowns", "-" .. pct(min(0.7, T.haste * Q.rating))),
    row("Mastery", T.mastery, "+" .. pct(T.mastery * Q.rating) .. " damage", "+" .. pct(T.mastery * Q.rating)),
    row("Versatility", T.vers, ("+%s damage, -%s taken"):format(pct(T.vers * Q.rating), pct(T.vers * Q.versTaken)), "+" .. pct(T.vers * Q.rating)),
    row("Speed", T.speed, "+" .. pct(T.speed * Q.rating) .. " move speed", "+" .. pct(T.speed * Q.rating)),
    row("Leech", T.leech, ("%.1f%% of damage healed"):format(T.leech * Q.leech * 100), ("%.1f%%"):format(T.leech * Q.leech * 100)),
    row("Avoidance", T.avoid, "-" .. pct(min(Q.avoidCap, T.avoid * Q.rating)) .. " area damage", "-" .. pct(min(Q.avoidCap, T.avoid * Q.rating))),
    row("Armor", armor, "", nil),
    {"Pickup", ("%.1f"):format(2 + T.magnet), "", nil},
    {"Regen", ("%.2f/s"):format(S.BASE_REGEN + T.regen), "", nil},
    {"Area", "+" .. pct(T.area), "", nil},
    {"Gold find", "+" .. pct(T.gold), "", nil},
  }
end

-- the pause screen's short version, from the live run: {label, value}
-- the Character screen's sheet: the pause rows, then range, regen, area, gold, and school damage from gear
function S.CharSheet(R)
  local rows = S.RunSheet(R)
  local function pct(v) return ("%d%%"):format(floor(v * 100 + 0.5)) end
  rows[#rows + 1] = {"Regen", ("%.1f / s"):format(R.regen or 0)}
  rows[#rows + 1] = {"Pickup range", ("%.1f"):format(R.magnet or 0)}
  rows[#rows + 1] = {"Area", "+" .. pct((R.areaMul or 1) - 1)}
  rows[#rows + 1] = {"Gold found", "+" .. pct((R.goldMul or 1) - 1)}
  if (R.mspeed or 0) > 0 then rows[#rows + 1] = {"Missile speed", "+" .. pct(R.mspeed)} end
  if (R.meleeReach or 0) > 0 then rows[#rows + 1] = {"Melee reach", ("+%.1f"):format(R.meleeReach)} end
  for _, k in ipairs(S.SCHOOL_ORDER or {}) do
    local v = (R.schoolDmg or {})[k] or 0
    if v > 0 then rows[#rows + 1] = {S.SCHOOLS[k].name .. " damage", "+" .. pct(v)} end
  end
  return rows
end

function S.RunSheet(R)
  local T, main = S.StatTotals(R)
  local function pct(v) return ("%d%%"):format(floor(v * 100 + 0.5)) end
  return {
    {S.MAIN_NAMES[main], ("%d (+%s dmg)"):format(floor(T[main]), pct(R.dmgMul - 1))},
    {"Health", ("%d / %d"):format(floor(R.hero.hp), R.hero.maxhp)},
    {"Crit", pct(R.crit or 0)},
    {"Cooldowns", "-" .. pct(1 - (R.cdMul or 1))},
    {"Mastery", tostring(floor(T.mastery))},
    {"Versatility", tostring(floor(T.vers))},
    {"Speed", "+" .. pct((R.speedMul or 1) - 1)},
    {"Leech", ("%.1f%%"):format((R.leech or 0) * 100)},
    {"Avoidance", "-" .. pct(R.avoid or 0)},
    {"Armor", tostring(R.hero.armor or 0)},
  }
end
