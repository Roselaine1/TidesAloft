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

-- gear stat keys: dmg, armor, hp, speed, cdr, magnet, regen, area, proj, gold
I.BASES = {
  sword     = {slot = "weapon",  name = "Footman's Blade",   icon = "icon-sword1",         stat = "dmg",    base = 0.08},
  axe       = {slot = "weapon",  name = "Battle Axe",        icon = "icon-battle-axe1",    stat = "dmg",    base = 0.10},
  bow       = {slot = "weapon",  name = "Elven Longbow",     icon = "icon-longbow",        stat = "dmg",    base = 0.07},
  plate     = {slot = "armor",   name = "Iron Plate",        icon = "icon-human-shield1",  stat = "armor",  base = 2},
  mail      = {slot = "armor",   name = "Orcish Mail",       icon = "icon-orc-shield1",    stat = "armor",  base = 2},
  helm      = {slot = "helm",    name = "Helm of Lordaeron", icon = "icon-human-shield2",  stat = "hp",     base = 15},
  horned    = {slot = "helm",    name = "Horned Helm",       icon = "icon-orc-shield2",    stat = "hp",     base = 15},
  eye       = {slot = "trinket", name = "Eye of Kilrogg",    icon = "icon-eye-of-kilrogg", stat = "magnet", base = 0.75},
  vision    = {slot = "trinket", name = "Holy Vision Charm", icon = "icon-holy-vision",    stat = "speed",  base = 0.05},
  token     = {slot = "trinket", name = "Gold Mine Token",   icon = "icon-gold-mine",      stat = "gold",   base = 0.10},
  runestone = {slot = "relic",   name = "Runestone",         icon = "icon-runes",          stat = "cdr",    base = 0.05},
  skull     = {slot = "relic",   name = "Skull of Gul'dan",  icon = "icon-death-coil",     stat = "area",   base = 0.08},
  -- unlocked by challenges
  hammer    = {slot = "weapon",  name = "Dwarven Hammer",    icon = "icon-battle-axe2",    stat = "dmg",    base = 0.12, locked = true},
  gyro      = {slot = "trinket", name = "Gnomish Gyrocopter Charm", icon = "icon-gnomish-flying-machine", stat = "speed", base = 0.08, locked = true},
}
I.BASE_ORDER = {"sword", "axe", "bow", "plate", "mail", "helm", "horned", "eye", "vision", "token", "runestone", "skull", "hammer", "gyro"}

I.RARITY = {
  {name = "Common",   color = {1, 1, 1},          affixes = 0, price = 40,  mult = 1},
  {name = "Uncommon", color = {0.12, 1, 0},       affixes = 1, price = 90,  mult = 1.25},
  {name = "Rare",     color = {0.2, 0.55, 1},     affixes = 2, price = 200, mult = 1.5},
  {name = "Epic",     color = {0.75, 0.35, 1},    affixes = 3, price = 450, mult = 2},
  {name = "Legendary", color = {1, 0.5, 0},       affixes = 4, price = 1000, mult = 2.6},   -- Champion and up only
}

-- step: values are rolled in these steps; minRarity: the affix only rolls from that rarity up
I.AFFIX = {
  dmg    = {stat = "dmg",    min = 0.03, max = 0.08, step = 0.01},
  armor  = {stat = "armor",  min = 1,    max = 3,    step = 1},
  hp     = {stat = "hp",     min = 8,    max = 20,   step = 1},
  speed  = {stat = "speed",  min = 0.03, max = 0.07, step = 0.01},
  cdr    = {stat = "cdr",    min = 0.03, max = 0.07, step = 0.01},
  magnet = {stat = "magnet", min = 0.3,  max = 0.8,  step = 0.1},
  regen  = {stat = "regen",  min = 0.2,  max = 0.6,  step = 0.1},
  area   = {stat = "area",   min = 0.04, max = 0.10, step = 0.01},
  proj   = {stat = "proj",   min = 1,    max = 1,    step = 1, minRarity = 4},
  gold   = {stat = "gold",   min = 0.05, max = 0.15, step = 0.01},
  crit   = {stat = "crit",   min = 0.02, max = 0.05, step = 0.01},
  xp     = {stat = "xp",     min = 0.04, max = 0.10, step = 0.01},
}
I.AFFIX_ORDER = {"dmg", "armor", "hp", "speed", "cdr", "magnet", "regen", "area", "proj", "gold", "crit", "xp"}

-- legendary effects: every Legendary item carries one, for its slot (Arsenal.lua makes them work)
I.UNIQUES = {
  doomhammer = {slot = "weapon",  name = "Doomhammer",                 desc = "Every 10th hit shakes the earth"},
  alleria    = {slot = "weapon",  name = "Alleria's Longbow",          desc = "+1 projectile on every skill"},
  flamecloak = {slot = "armor",   name = "Cloak of Flames",            desc = "Fire circles you"},
  unholy     = {slot = "helm",    name = "Helm of Unholy Armor",       desc = "Every 20 s, 2 s untouchable"},
  gyro       = {slot = "trinket", name = "Gnomish Battle Gyro",        desc = "A flying machine circles you and fires"},
  charge     = {slot = "trinket", name = "Dwarven Demolition Charge",  desc = "Every dash or leap leaves a bomb"},
  kilrogg    = {slot = "trinket", name = "Eye of Kilrogg",             desc = "Elites and bosses take 25% more damage"},
  guldan     = {slot = "relic",   name = "Skull of Gul'dan",           desc = "1 in 12 kills rises as your skeleton"},
}
I.UNIQUE_ORDER = {"doomhammer", "alleria", "flamecloak", "unholy", "gyro", "charge", "kilrogg", "guldan"}

-- how each stat reads in a tooltip
local FMT = {
  dmg = "+%d%% damage", armor = "+%d armor", hp = "+%d max health", speed = "+%d%% move speed",
  cdr = "-%d%% cooldowns", magnet = "+%.1f pickup range", regen = "+%.1f health per second",
  area = "+%d%% area", proj = "+%d projectile", gold = "+%d%% gold found",
  crit = "+%d%% crit chance", xp = "+%d%% experience",
}
local PCT = {dmg = true, speed = true, cdr = true, area = true, gold = true, crit = true, xp = true}
function I.StatText(stat, v)
  if PCT[stat] then return FMT[stat]:format(floor(v * 100 + 0.5)) end
  if stat == "magnet" or stat == "regen" then return FMT[stat]:format(v) end
  return FMT[stat]:format(floor(v + 0.5))
end

local function RollValue(A, rng)
  local steps = floor((A.max - A.min) / A.step + 0.5)
  local v = A.min + rng(0, steps) * A.step
  return floor(v / A.step + 0.5) * A.step   -- keep it on the step (no 0.07000000001)
end

-- a new item; baseId and rarity are random when nil (locked bases only when P has unlocked them)
function I.Roll(baseId, rarity, rng, P)
  rng = rng or math.random
  if not baseId then
    local pool = {}
    for _, id in ipairs(I.BASE_ORDER) do
      if not I.BASES[id].locked or (P and S.Unlocked and S.Unlocked(P, "item:" .. id)) then pool[#pool + 1] = id end
    end
    baseId = pool[rng(#pool)]
  end
  rarity = rarity or 1
  local item = {k = baseId, r = rarity, a = {}}
  local pool = {}
  for _, id in ipairs(I.AFFIX_ORDER) do
    if rarity >= (I.AFFIX[id].minRarity or 1) then pool[#pool + 1] = id end
  end
  for _ = 1, I.RARITY[rarity].affixes do
    if #pool == 0 then break end
    local id = table.remove(pool, rng(#pool))
    item.a[#item.a + 1] = {id, RollValue(I.AFFIX[id], rng)}
  end
  -- Legendary: one effect for the item's slot
  if rarity >= 5 then
    local slot, pool = I.BASES[baseId].slot, {}
    for _, u in ipairs(I.UNIQUE_ORDER) do if I.UNIQUES[u].slot == slot then pool[#pool + 1] = u end end
    if #pool > 0 then item.u = pool[rng(#pool)] end
  end
  return item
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

function I.Stats(items)
  local st = {}
  for _, it in pairs(items or {}) do
    local b = I.BASES[it.k]
    if b then
      st[b.stat] = (st[b.stat] or 0) + b.base * I.RARITY[it.r].mult
      for _, a in ipairs(it.a or {}) do
        local A = I.AFFIX[a[1]]
        if A then st[A.stat] = (st[A.stat] or 0) + a[2] end
      end
    end
  end
  return st
end

function I.Price(it) return floor(I.RARITY[it.r].price * (1 + 0.1 * #(it.a or {})) * (it.u and 1.5 or 1)) end
function I.SellValue(it) return floor(I.Price(it) * 0.3) end

-- name, tooltip lines (base stat first, then affixes in green), colour
function I.Describe(it)
  local b, R = I.BASES[it.k], I.RARITY[it.r]
  local U = it.u and I.UNIQUES[it.u]
  local lines = {R.name .. " " .. b.slot, I.StatText(b.stat, b.base * R.mult)}
  for _, a in ipairs(it.a or {}) do
    local A = I.AFFIX[a[1]]
    if A then lines[#lines + 1] = "~<" .. I.StatText(A.stat, a[2]) .. "~>" end
  end
  if U then lines[#lines + 1] = "~<" .. U.desc .. "~>" end
  return U and U.name or b.name, lines, R.color
end
