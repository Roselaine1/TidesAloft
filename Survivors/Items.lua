-- TidesAloft Survivors: items — bases, rarities, affixes; rolling, prices, descriptions, gear stats
local ADDON, ns = ...
local S = ns.SURV
local floor, min, max = math.floor, math.min, math.max
local I = {}
S.ITEMS = I

-- WoW has no math.randomseed, so items roll from their own small generator (Park-Miller);
-- it behaves like math.random: rng() in [0,1), rng(n) in 1..n, rng(a, b) in a..b
function I.NewRng(seed)
  local h = math.abs(math.sin((seed or 1) * 12.9898 + 78.233) * 43758.5453)   -- scramble: nearby seeds land far apart
  local s = floor((h - floor(h)) * 2147483645) + 1
  for _ = 1, 4 do s = (s * 16807) % 2147483647 end   -- nearby seeds start far apart
  return function(a, b)
    s = (s * 16807) % 2147483647
    local f = (s - 1) / 2147483646
    if not a then return f end
    if not b then a, b = 1, a end
    return a + floor(f * (b - a + 1))
  end
end

-- bases: weapons, armor and helms carry a main stat (ms); trinkets and relics carry their own stat
-- (rating = from the budget; otherwise a fixed utility value times the rarity)
I.BASES = {
  sword     = {slot = "weapon",  name = "Footman's Blade",   icon = "icon-sword1",         ms = "str"},
  axe       = {slot = "weapon",  name = "Battle Axe",        icon = "icon-battle-axe1",    ms = "str"},
  bow       = {slot = "weapon",  name = "Elven Longbow",     icon = "icon-longbow",        ms = "agi"},
  staff     = {slot = "weapon",  name = "Kirin Tor Staff",   icon = "icon-white-mage",     ms = "int"},
  plate     = {slot = "armor",   name = "Iron Plate",        icon = "icon-human-shield1",  ms = "str"},
  mail      = {slot = "armor",   name = "Orcish Mail",       icon = "icon-orc-shield1",    ms = "agi"},
  cloak     = {slot = "armor",   name = "Ranger's Cloak",    icon = "icon-ranger",         ms = "agi"},
  robe      = {slot = "armor",   name = "Runed Robe",        icon = "icon-mage",           ms = "int"},
  helm      = {slot = "helm",    name = "Helm of Lordaeron", icon = "icon-human-shield2",  ms = "str"},
  horned    = {slot = "helm",    name = "Horned Helm",       icon = "icon-orc-shield2",    ms = "str"},
  cap       = {slot = "helm",    name = "Scout's Cap",       icon = "icon-ranger-scouting", ms = "agi"},
  hood      = {slot = "helm",    name = "Necrolyte Hood",    icon = "icon-death-knight",   ms = "int"},
  eye       = {slot = "trinket", name = "Eye of Kilrogg",    icon = "icon-eye-of-kilrogg", stat = "magnet", base = 0.75},
  vision    = {slot = "trinket", name = "Holy Vision Charm", icon = "icon-holy-vision",    stat = "speed",  rating = true},
  token     = {slot = "trinket", name = "Gold Mine Token",   icon = "icon-gold-mine",      stat = "gold",   base = 0.10},
  runestone = {slot = "relic",   name = "Runestone",         icon = "icon-runes",          stat = "haste",  rating = true},
  skull     = {slot = "relic",   name = "Skull of Gul'dan",  icon = "icon-death-coil",     stat = "area",   base = 0.08},
  -- unlocked by challenges
  hammer    = {slot = "weapon",  name = "Dwarven Hammer",    icon = "icon-battle-axe2",    ms = "str", locked = true},
  gyro      = {slot = "trinket", name = "Gnomish Gyrocopter Charm", icon = "icon-gnomish-flying-machine", stat = "speed", rating = true, locked = true},
}
I.BASE_ORDER = {"sword", "axe", "bow", "staff", "plate", "mail", "cloak", "robe", "helm", "horned", "cap", "hood",
                "eye", "vision", "token", "runestone", "skull", "hammer", "gyro"}
I.MAIN_NAMES = {str = "Strength", agi = "Agility", int = "Intellect"}
-- the stat budget: item level x rarity x slot x K; main 40%, Stamina 30%, the rest to the affixes
I.SLOT_WEIGHT = {weapon = 1, armor = 1, helm = 0.8, trinket = 0.6, relic = 0.6}
I.BUDGET_K = 4
I.SHARE = {main = 0.4, sta = 0.3}
-- item level: where it dropped (tier), how rare, and the round
I.ILVL_TIER = {10, 20, 30, 40, 50, 60}
I.ILVL_RARITY = {0, 2, 4, 6, 8}
function I.ItemLevel(tier, rarity, round)
  return (I.ILVL_TIER[tier or 1] or 10) + (I.ILVL_RARITY[rarity or 1] or 0) + (round or 0)
end

I.RARITY = {
  {name = "Common",   color = {1, 1, 1},          affixes = 0, price = 40,  mult = 1},
  {name = "Uncommon", color = {0.12, 1, 0},       affixes = 1, price = 90,  mult = 1.25},
  {name = "Rare",     color = {0.2, 0.55, 1},     affixes = 2, price = 200, mult = 1.5},
  {name = "Epic",     color = {0.75, 0.35, 1},    affixes = 3, price = 450, mult = 2},
  {name = "Legendary", color = {1, 0.5, 0},       affixes = 4, price = 1000, mult = 2.6},   -- Champion and up only
}

-- step: values are rolled in these steps; minRarity: the affix only rolls from that rarity up
I.AFFIX = {
  crit    = {stat = "crit", rating = true},
  haste   = {stat = "haste", rating = true},
  mastery = {stat = "mastery", rating = true},
  vers    = {stat = "vers", rating = true},
  speed   = {stat = "speed", rating = true},
  leech   = {stat = "leech", rating = true},
  avoid   = {stat = "avoid", rating = true},
  magnet  = {stat = "magnet", min = 0.3,  max = 0.8,  step = 0.1},
  regen   = {stat = "regen",  min = 0.2,  max = 0.6,  step = 0.1},
  area    = {stat = "area",   min = 0.04, max = 0.10, step = 0.01},
  proj    = {stat = "proj",   min = 1,    max = 1,    step = 1, minRarity = 4},
  gold    = {stat = "gold",   min = 0.05, max = 0.15, step = 0.01},
  xp      = {stat = "xp",     min = 0.04, max = 0.10, step = 0.01},
  -- build themes: a school's damage, missile speed, melee reach (Uncommon and up)
  dsteel  = {stat = "dsteel",  min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  dfire   = {stat = "dfire",   min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  dfrost  = {stat = "dfrost",  min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  dstorm  = {stat = "dstorm",  min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  darcane = {stat = "darcane", min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  dshadow = {stat = "dshadow", min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  dholy   = {stat = "dholy",   min = 0.06, max = 0.15, step = 0.01, minRarity = 2},
  mspeed  = {stat = "mspeed",  min = 0.10, max = 0.25, step = 0.05, minRarity = 2},
  reach   = {stat = "reach",   min = 0.2,  max = 0.5,  step = 0.1,  minRarity = 2},
}
I.AFFIX_ORDER = {"crit", "haste", "mastery", "vers", "speed", "leech", "avoid", "magnet", "regen", "area", "proj", "gold", "xp",
                 "dsteel", "dfire", "dfrost", "dstorm", "darcane", "dshadow", "dholy", "mspeed", "reach"}

-- legendary effects: every Legendary item carries one, for its slot (Arsenal.lua makes them work);
-- bases: the items it can sit on (a longbow is a bow), so the icon and main stat fit the name
I.UNIQUES = {
  doomhammer = {slot = "weapon",  bases = {"hammer", "axe"}, name = "Doomhammer",                 desc = "Every 10th hit shakes the earth"},
  alleria    = {slot = "weapon",  bases = {"bow"}, name = "Alleria's Longbow",          desc = "+1 projectile on every skill"},
  flamecloak = {slot = "armor",   bases = {"cloak"}, name = "Cloak of Flames",            desc = "Fire circles you"},
  unholy     = {slot = "helm",    bases = {"hood", "horned", "helm"}, name = "Helm of Unholy Armor",       desc = "Every 20 s, 2 s untouchable"},
  gyro       = {slot = "trinket", bases = {"gyro", "vision"}, name = "Gnomish Battle Gyro",        desc = "A gyrocopter guards you"},
  charge     = {slot = "trinket", bases = {"vision", "token", "eye"}, name = "Dwarven Demolition Charge",  desc = "Dashes and leaps leave a bomb"},
  kilrogg    = {slot = "trinket", bases = {"eye"}, name = "Eye of Kilrogg",             desc = "+25% vs elites and bosses"},
  sargeras   = {slot = "weapon",  bases = {"staff"}, name = "Scepter of Sargeras",        desc = "Every 5 s, fire rains on the nearest foe"},
  dalaran    = {slot = "armor",   bases = {"robe"}, name = "Mantle of Dalaran",          desc = "Every 12 s, frost freezes the foes around you"},
  spellblade = {slot = "weapon",  bases = {"sword", "bow", "staff"}, name = "Spellblade of Many Schools", desc = "Set bonuses need one fewer skill"},
  focus      = {slot = "trinket", bases = {"vision", "token", "eye"}, name = "Prism of Focus", desc = "Your two biggest schools: +20% damage"},
  guldan     = {slot = "relic",   bases = {"skull"}, name = "Skull of Gul'dan",           desc = "1 in 12 kills rises as your skeleton"},
}
I.UNIQUE_ORDER = {"doomhammer", "alleria", "flamecloak", "unholy", "gyro", "charge", "kilrogg", "guldan", "sargeras", "dalaran", "spellblade", "focus"}

-- how each stat reads in a tooltip
local FMT = {
  str = "+%d Strength", agi = "+%d Agility", int = "+%d Intellect", sta = "+%d Stamina",
  crit = "+%d Crit", haste = "+%d Haste", mastery = "+%d Mastery", vers = "+%d Versatility",
  speed = "+%d Speed", leech = "+%d Leech", avoid = "+%d Avoidance", armor = "+%d armor",
  magnet = "+%.1f pickup range", regen = "+%.1f health per second",
  area = "+%d%% area", proj = "+%d projectile", gold = "+%d%% gold found", xp = "+%d%% experience",
  -- older keys (talents)
  dmg = "+%d%% damage", hp = "+%d max health", cdr = "-%d%% cooldowns",
  dsteel = "+%d%% Steel damage", dfire = "+%d%% Fire damage", dfrost = "+%d%% Frost damage", dstorm = "+%d%% Storm damage",
  darcane = "+%d%% Arcane damage", dshadow = "+%d%% Shadow damage", dholy = "+%d%% Holy damage",
  mspeed = "+%d%% missile speed", reach = "+%.1f melee reach",
}
local PCT = {area = true, gold = true, xp = true, dmg = true, cdr = true, mspeed = true,
             dsteel = true, dfire = true, dfrost = true, dstorm = true, darcane = true, dshadow = true, dholy = true}
function I.StatText(stat, v)
  if not FMT[stat] then return "" end
  if PCT[stat] then return FMT[stat]:format(floor(v * 100 + 0.5)) end
  if stat == "magnet" or stat == "regen" or stat == "reach" then return FMT[stat]:format(v) end
  return FMT[stat]:format(floor(v + 0.5))
end

local function RollValue(A, rng)
  local steps = floor((A.max - A.min) / A.step + 0.5)
  local v = A.min + rng(0, steps) * A.step
  return floor(v / A.step + 0.5) * A.step   -- keep it on the step (no 0.07000000001)
end

-- the budget for an item
function I.Budget(it)
  local b = I.BASES[it.k]
  return (it.il or 10) * I.RARITY[it.r].mult * (I.SLOT_WEIGHT[b.slot] or 1) * I.BUDGET_K
end

-- a new item; baseId and rarity are random when nil (locked bases only when P has unlocked them);
-- il: its item level (Normal Common when nil)
function I.Roll(baseId, rarity, rng, P, il)
  rng = rng or math.random
  if not baseId then
    local pool = {}
    for _, id in ipairs(I.BASE_ORDER) do
      if not I.BASES[id].locked or (P and S.Unlocked and S.Unlocked(P, "item:" .. id)) then pool[#pool + 1] = id end
    end
    baseId = pool[rng(#pool)]
  end
  rarity = rarity or 1
  local b = I.BASES[baseId]
  local item = {k = baseId, r = rarity, il = il or I.ItemLevel(1, rarity, 0), ms = b.ms, a = {}}
  local pool = {}
  for _, id in ipairs(I.AFFIX_ORDER) do
    if rarity >= (I.AFFIX[id].minRarity or 1) and id ~= b.stat then pool[#pool + 1] = id end
  end
  local n = I.RARITY[rarity].affixes
  local budget = I.Budget(item)
  local share = 1 - I.SHARE.sta - I.SHARE.main
  if not b.ms then share = share + I.SHARE.main * (b.rating and 0.5 or 1) end
  local each = n > 0 and floor(budget * share / n + 0.5) or 0
  for _ = 1, n do
    if #pool == 0 then break end
    local id = table.remove(pool, rng(#pool))
    local A = I.AFFIX[id]
    item.a[#item.a + 1] = {id, A.rating and max(1, each) or RollValue(A, rng)}
  end
  -- Rare and better: a chance of a skill power (Powers.lua)
  if rarity >= 3 and S.POWER_ORDER and rng() < (S.POWER_CHANCE or 0.3) then item.pw = S.POWER_ORDER[rng(#S.POWER_ORDER)] end
  -- Legendary: one effect for the item's slot, one that fits this item when there is one
  -- (otherwise the item becomes one it fits: a Longbow is always a bow)
  if rarity >= 5 then
    local slot, fit, any = b.slot, {}, {}
    for _, u in ipairs(I.UNIQUE_ORDER) do
      local U = I.UNIQUES[u]
      if U.slot == slot then
        any[#any + 1] = u
        for _, k in ipairs(U.bases) do if k == baseId then fit[#fit + 1] = u end end
      end
    end
    local upool = #fit > 0 and fit or any
    if #upool > 0 then item.u = upool[rng(#upool)]; I.FitUnique(item, P, rng) end
  end
  return item
end

-- put a Legendary on an item its effect fits (also mends older saves: a Longbow that was a sword)
function I.FitUnique(it, P, rng)
  local U = it.u and I.UNIQUES[it.u]
  if not U or not U.bases then return end
  for _, k in ipairs(U.bases) do if k == it.k then return end end
  local open = {}
  for _, k in ipairs(U.bases) do
    local B = I.BASES[k]
    if B and (not B.locked or (P and S.Unlocked and S.Unlocked(P, "item:" .. k))) then open[#open + 1] = k end
  end
  if #open == 0 then for _, k in ipairs(U.bases) do if I.BASES[k] then open[#open + 1] = k end end end
  if #open == 0 then return end
  local k = rng and open[rng(#open)] or open[1]
  it.k, it.ms = k, I.BASES[k].ms
end

-- rarity of a chest's item, by minute: starts 60/28/10/2 and moves 3 points a minute from common to the rest
-- higher difficulty tiers shift it further; Legendary only from tier 3 (Champion) up
function I.ChestRarity(minute, rng, tier)
  rng = rng or math.random
  tier = tier or 1
  local shift = min(54, 3 * (minute or 0) + 8 * (tier - 1))
  local w = {60 - shift, 28 + shift * 0.5, 10 + shift * 0.3, 2 + shift * 0.2,
             tier >= 3 and (1 + 1.5 * (tier - 3) + shift * 0.05) or 0}
  local x = rng() * (w[1] + w[2] + w[3] + w[4] + w[5])
  for r = 1, 5 do x = x - w[r]; if x < 0 then return r end end
  return 4
end

-- an item's own stats: main, Stamina, armor, its base stat and its affixes
function I.ItemStats(it)
  local b = I.BASES[it.k]
  local out = {}
  if not b then return out end
  local B = I.Budget(it)
  local n = I.RARITY[it.r].affixes
  local spare = n == 0 and (1 - I.SHARE.sta - I.SHARE.main) or 0   -- a Common puts its affix share into main and Stamina
  if b.ms then
    out[b.ms] = floor(B * (I.SHARE.main + spare * 0.5) + 0.5)
    out.sta = floor(B * (I.SHARE.sta + spare * 0.5) + 0.5)
  else
    out.sta = floor(B * (I.SHARE.sta + spare) + 0.5)
    if b.stat then
      if b.rating then out[b.stat] = floor(B * I.SHARE.main * 0.5 + 0.5)
      else out[b.stat] = b.base * I.RARITY[it.r].mult end
    end
  end
  if b.slot == "armor" then out.armor = floor((it.il or 10) / 10) end
  for _, a in ipairs(it.a or {}) do
    local A = I.AFFIX[a[1]]
    if A then out[A.stat] = (out[A.stat] or 0) + a[2] end
  end
  return out
end

-- gear totals for a hero whose main stat is main: another main stat on an item does nothing
function I.Stats(items, main)
  local st = {}
  for _, it in pairs(items or {}) do
    for k, v in pairs(I.ItemStats(it)) do
      if not (I.MAIN_NAMES[k] and main and k ~= main) then st[k] = (st[k] or 0) + v end
    end
  end
  return st
end

function I.Price(it) return floor(I.RARITY[it.r].price * (1 + 0.1 * #(it.a or {})) * (it.u and 1.5 or 1) * (0.5 + (it.il or 10) / 40)) end
function I.SellValue(it) return floor(I.Price(it) * 0.3) end

-- name, tooltip lines (item level, then main and Stamina, then the rest in green), colour;
-- main: the hero's main stat, to mark one that isn't theirs
local ORDER = {"str", "agi", "int", "sta", "armor", "crit", "haste", "mastery", "vers", "speed", "leech", "avoid",
               "magnet", "regen", "area", "proj", "gold", "xp",
               "dsteel", "dfire", "dfrost", "dstorm", "darcane", "dshadow", "dholy", "mspeed", "reach"}
function I.Describe(it, main, skills)
  local b, R = I.BASES[it.k], I.RARITY[it.r]
  local U = it.u and I.UNIQUES[it.u]
  local lines = {("%s %s  ·  Item level %d"):format(R.name, b.slot, it.il or 10)}
  local st = I.ItemStats(it)
  local own = {}
  if b.ms then own[b.ms] = true end
  own.sta, own.armor = true, true
  if b.stat then own[b.stat] = true end
  -- two short stats of a kind share a line, so a full item fits its tooltip
  local held
  local function add(t, mine)
    if held and held.mine == mine and #held.t <= 16 and #t <= 16 then
      local both = held.t .. ",  " .. t
      lines[#lines] = mine and both or ("~<" .. both .. "~>")
      held = nil
      return
    end
    lines[#lines + 1] = mine and t or ("~<" .. t .. "~>")
    held = {t = t, mine = mine}
  end
  for _, k in ipairs(ORDER) do
    local v = st[k]
    if v and v ~= 0 then
      local t = I.StatText(k, v)
      if I.MAIN_NAMES[k] and main and k ~= main then
        t = t .. " (not your main stat)"
        lines[#lines + 1] = t; held = nil
      else
        add(t, own[k] or false)
      end
    end
  end
  if U then lines[#lines + 1] = "~<" .. U.desc .. "~>" end
  -- a skill power (Powers.lua): plain and marked "(not held)" when you don't hold that skill
  local P = it.pw and S.POWERS and S.POWERS[it.pw]
  if P then
    local on = not skills
    if skills then for id in pairs(skills) do if (S.SkillBase and S.SkillBase(id) or id) == it.pw then on = true end end end
    local sk = S.SKILLS[it.pw]
    -- (held: highlighted; not held: plain, and said so - the tooltip font has no grey)
    lines[#lines + 1] = on and ("Power: ~<" .. P.name .. "~>") or ("Power: " .. P.name .. " (not held)")
    lines[#lines + 1] = on and ("~<" .. P.desc .. "~>") or P.desc
  end
  return U and U.name or b.name, lines, R.color
end

