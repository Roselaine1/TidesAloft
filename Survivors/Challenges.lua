-- TidesAloft Survivors: career stats and challenges (each unlocks a hero, a skill or an item)
local ADDON, ns = ...
local S = ns.SURV
local floor, max = math.floor, math.max

-- what everyone has from the start
local ALWAYS = {["hero:footman"] = true, ["hero:grunt"] = true}
for _, id in ipairs({"sword", "axes", "arrows", "fireball", "deathcoil", "whirlwind",
                     "hammer", "breath", "bolt", "runes", "flameshield", "polymorph", "sappers", "holylight", "slow"}) do
  ALWAYS["skill:" .. id] = true
end

function S.Unlocked(P, id)
  if ALWAYS[id] then return true end
  local h = id:match("^hero:(.+)$")
  if h and S.HEROES[h] and S.HEROES[h].secret then return P and type(P.secrets) == "table" and P.secrets[h] and true or false end
  if id:find("^item:") and S.ITEMS and S.ITEMS.BASES[id:sub(6)] and not S.ITEMS.BASES[id:sub(6)].locked then return true end
  return P and P.unlocks and P.unlocks[id] and true or false
end

local function best(P, hero) return P.stats.bestTime[hero] or 0 end
local function Wins(P) return type(P.chWins) == "table" and P.chWins or {} end
local function wonTier(P, n)
  for _, w in pairs(Wins(P)) do if type(w) == "table" and w[n] then return 1 end end
  return 0
end
-- heroes with a win on tier n or higher
local function winners(P, n)
  local c = 0
  for _, w in pairs(Wins(P)) do
    if type(w) == "table" then
      local ok = false
      for t = n or 1, 6 do if w[t] then ok = true end end
      if ok then c = c + 1 end
    end
  end
  return c
end
local function wonAs(P, hero, n)
  local w = Wins(P)[hero]
  if type(w) ~= "table" then return 0 end
  for t = n, 6 do if w[t] then return 1 end end
  return 0
end
local function bestAny(P) local b = 0 for _, t in pairs(P.stats.bestTime) do b = max(b, t) end return b end

-- {id, name, desc, unlock, goal, value(P)}
S.CHALLENGES = {
  {id = "archer-eye", name = "Archer's Eye", desc = "Win on Normal as Danath", unlock = "hero:archer", goal = 1, value = function(P) return wonAs(P, "footman", 1) end},
  {id = "troll-blood", name = "Troll Blood", desc = "Win on Normal as Grom Hellscream", unlock = "hero:axethrower", goal = 1, value = function(P) return wonAs(P, "grunt", 1) end},
  {id = "steel-spur", name = "Steel and Spur", desc = "Reach level 40 in one run", unlock = "hero:knight", goal = 40, value = function(P) return P.stats.maxLevel end},
  {id = "ogre-strength", name = "Ogre Strength", desc = "Slay 25,000 foes", unlock = "hero:ogre", goal = 25000, value = function(P) return P.stats.kills end},
  {id = "violet-citadel", name = "The Violet Citadel", desc = "Win on Veteran", unlock = "hero:mage", goal = 1, value = function(P) return wonTier(P, 2) end},
  {id = "necrolyte", name = "Necrolyte", desc = "Slay 3,000 skeletons", unlock = "hero:death-knight", goal = 3000, value = function(P) return P.stats.killsByKind.skeleton or 0 end},
  {id = "storm-caller", name = "Storm Caller", desc = "Slay 100 elites", unlock = "skill:lightning", goal = 100, value = function(P) return P.stats.elites end},
  {id = "northrend-winter", name = "Northrend Winter", desc = "Win on Veteran with 2 different heroes", unlock = "skill:blizzard", goal = 2, value = function(P) return winners(P, 2) end},
  {id = "dwarven-craft", name = "Dwarven Craft", desc = "Find 100 items", unlock = "item:hammer", goal = 100, value = function(P) return P.stats.itemsFound end},
  {id = "gnomish-ingenuity", name = "Gnomish Ingenuity", desc = "Bring home 50,000 gold", unlock = "item:gyro", goal = 50000, value = function(P) return P.stats.goldEarned end},
  -- the Second War's heroes
  {id = "lightbringer", name = "The Lightbringer", desc = "Win on Champion", unlock = "hero:uther", goal = 1, value = function(P) return wonTier(P, 3) end},
  {id = "regent-lord", name = "Regent Lord", desc = "Win on Normal with 5 different heroes", unlock = "hero:lothar", goal = 5, value = function(P) return winners(P, 1) end},
  {id = "aerie-peak", name = "Aerie Peak", desc = "Reach level 60 in one run", unlock = "hero:kurdan", goal = 60, value = function(P) return P.stats.maxLevel end},
  {id = "twilights-hammer", name = "Twilight's Hammer", desc = "Slay 100,000 foes", unlock = "hero:chogall", goal = 100000, value = function(P) return P.stats.kills end},
  {id = "blade-of-the-horde", name = "Blade of the Horde", desc = "Win on Warlord", unlock = "hero:korgath", goal = 1, value = function(P) return wonTier(P, 4) end},
  {id = "black-dragon", name = "The Black Dragon", desc = "Win on Doom", unlock = "hero:deathwing", goal = 1, value = function(P) return wonTier(P, 6) end},
}

function S.ChallengeProgress(P, c)
  return math.min(c.goal, floor(c.value(P))), c.goal
end

function S.ChallengeDone(P, c) return S.Unlocked(P, c.unlock) end

-- add a finished run to the career stats (once) and grant every unlock now earned; returns the ids completed
function S.RecordRun(P, R)
  if R.recorded or not R.over then return {} end
  R.recorded = true
  local st, C = P.stats, R.counts or {kills = 0, killsByKind = {}, elites = 0}
  st.runs = st.runs + 1
  if R.over == "victory" then st.wins = st.wins + 1 end
  st.kills = st.kills + (C.kills or 0)
  for k, n in pairs(C.killsByKind or {}) do st.killsByKind[k] = (st.killsByKind[k] or 0) + n end
  st.elites = st.elites + (C.elites or 0)
  st.itemsFound = st.itemsFound + #(R.found or {})
  st.goldEarned = st.goldEarned + (R.bankedGold or 0)
  st.maxLevel = max(st.maxLevel, R.level or 0)
  st.bestTime[R.heroKind] = max(st.bestTime[R.heroKind] or 0, floor(R.t or 0))
  if R.secretSolved and S.GrantSecret then S.GrantSecret(P, R.secretSolved) end
  local done = {}
  for _, c in ipairs(S.CHALLENGES) do
    if not S.ChallengeDone(P, c) and c.value(P) >= c.goal then
      P.unlocks[c.unlock] = true
      P.chEver[c.id] = true   -- its talent point stays, even after a reset
      done[#done + 1] = c.id
    end
  end
  return done
end

-- start the challenges over: unlocks and challenge progress go; gold, gear, talents and opened tiers stay
function S.ResetUnlocks(P)
  P.unlocks = {}
  P.chWins = {}
  local st = P.stats
  for _, k in ipairs({"runs", "wins", "kills", "itemsFound", "goldEarned", "elites", "maxLevel"}) do st[k] = 0 end
  st.killsByKind, st.bestTime = {}, {}
  if not S.Unlocked(P, "hero:" .. (P.hero or "")) then P.hero = "footman" end
end

-- the ones found so far, in order; a find is kept through a reset
function S.SecretsFound(P)
  local out = {}
  for _, id in ipairs(S.SECRET_ORDER) do if P and type(P.secrets) == "table" and P.secrets[id] then out[#out + 1] = id end end
  return out
end
function S.GrantSecret(P, id)
  if not (S.HEROES[id] and S.HEROES[id].secret) then return false end
  P.secrets = type(P.secrets) == "table" and P.secrets or {}
  if P.secrets[id] then return false end
  P.secrets[id] = true
  return true
end

function S.ChallengeById(id) for _, c in ipairs(S.CHALLENGES) do if c.id == id then return c end end end
