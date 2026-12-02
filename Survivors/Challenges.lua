-- TidesAloft Survivors: career stats and challenges (each unlocks a hero, a skill or an item)
local ADDON, ns = ...
local S = ns.SURV
local floor, max = math.floor, math.max

-- what everyone has from the start
local ALWAYS = {["hero:footman"] = true, ["hero:grunt"] = true}
for _, id in ipairs({"sword", "axes", "arrows", "fireball", "deathcoil", "whirlwind"}) do ALWAYS["skill:" .. id] = true end

function S.Unlocked(P, id)
  if ALWAYS[id] then return true end
  if id:find("^item:") and S.ITEMS and S.ITEMS.BASES[id:sub(6)] and not S.ITEMS.BASES[id:sub(6)].locked then return true end
  return P and P.unlocks and P.unlocks[id] and true or false
end

local function best(P, hero) return P.stats.bestTime[hero] or 0 end
local function bestAny(P) local b = 0 for _, t in pairs(P.stats.bestTime) do b = max(b, t) end return b end

-- {id, name, desc, unlock, goal, value(P)}
S.CHALLENGES = {
  {id = "archer-eye", name = "Archer's Eye", desc = "Survive 5:00 as the Footman", unlock = "hero:archer", goal = 300, value = function(P) return best(P, "footman") end, time = true},
  {id = "troll-blood", name = "Troll Blood", desc = "Survive 5:00 as the Grunt", unlock = "hero:axethrower", goal = 300, value = function(P) return best(P, "grunt") end, time = true},
  {id = "steel-spur", name = "Steel and Spur", desc = "Reach level 15 in one run", unlock = "hero:knight", goal = 15, value = function(P) return P.stats.maxLevel end},
  {id = "ogre-strength", name = "Ogre Strength", desc = "Slay 2,000 foes", unlock = "hero:ogre", goal = 2000, value = function(P) return P.stats.kills end},
  {id = "violet-citadel", name = "The Violet Citadel", desc = "Win a run", unlock = "hero:mage", goal = 1, value = function(P) return P.stats.wins end},
  {id = "necrolyte", name = "Necrolyte", desc = "Slay 500 skeletons", unlock = "hero:death-knight", goal = 500, value = function(P) return P.stats.killsByKind.skeleton or 0 end},
  {id = "storm-caller", name = "Storm Caller", desc = "Slay 10 elites", unlock = "skill:lightning", goal = 10, value = function(P) return P.stats.elites end},
  {id = "northrend-winter", name = "Northrend Winter", desc = "Survive 10:00 with any hero", unlock = "skill:blizzard", goal = 600, value = bestAny, time = true},
  {id = "dwarven-craft", name = "Dwarven Craft", desc = "Find 15 items", unlock = "item:hammer", goal = 15, value = function(P) return P.stats.itemsFound end},
  {id = "gnomish-ingenuity", name = "Gnomish Ingenuity", desc = "Bring home 3,000 gold", unlock = "item:gyro", goal = 3000, value = function(P) return P.stats.goldEarned end},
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
  local done = {}
  for _, c in ipairs(S.CHALLENGES) do
    if not S.ChallengeDone(P, c) and c.value(P) >= c.goal then
      P.unlocks[c.unlock] = true
      done[#done + 1] = c.id
    end
  end
  return done
end

function S.ChallengeById(id) for _, c in ipairs(S.CHALLENGES) do if c.id == id then return c end end end
