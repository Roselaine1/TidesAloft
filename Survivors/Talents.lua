-- TidesAloft Survivors: build talents. Points are earned once for the whole profile
-- (first wins of each hero on each tier, challenges, 3 to start); every hero spends
-- that full total on their own build. Either/or pairs force a choice.
local ADDON, ns = ...
local S = ns.SURV
local floor, max, min = math.floor, math.max, math.min

S.TALENT_BRANCHES = {"might", "bulwark", "cunning"}
S.TALENT_BRANCH_NAMES = {might = "Might", bulwark = "Bulwark", cunning = "Cunning"}
S.TALENT_ROW_GATE = 3     -- a row needs 3 points per row above it, in its branch
S.REBUILD_FEE = 50        -- taking points back: once per visit to the Talents page
S.TALENT_START = 3
S.TALENT_MAX = 61         -- points stop here, however many heroes and challenges there are

-- stat: per-rank gear-style stats; rule: a named run rule (rank sum) the sim reads
S.TALENTS = {
  -- Might: damage, crits, execute
  {id = "blades", branch = "might", row = 1, name = "Sharpened Blades", icon = "icon-sword2", ranks = 5, stat = {dmg = 0.04}, desc = "+4% damage per rank"},
  {id = "keen", branch = "might", row = 1, name = "Keen Edge", icon = "icon-arrow2", ranks = 5, rule = "keen", desc = "+4% chance per rank to crit (double damage)"},
  {id = "strikes", branch = "might", row = 2, name = "Swift Strikes", icon = "icon-battle-axe2", ranks = 5, stat = {cdr = 0.03}, desc = "-3% cooldowns per rank"},
  {id = "execute", branch = "might", row = 2, name = "Executioner", icon = "icon-battle-axe3", ranks = 5, rule = "execute", desc = "+8% damage per rank to foes below 30% health"},
  {id = "glass", branch = "might", row = 3, pair = "A", name = "Glass Cannon", icon = "icon-fireball", ranks = 1, stat = {dmg = 0.40, hpMul = -0.30}, desc = "+40% damage, but 30% less health"},
  {id = "ironhide", branch = "might", row = 3, pair = "A", name = "Ironhide", icon = "icon-human-shield3", ranks = 1, stat = {hpMul = 0.30, speed = -0.15}, desc = "+30% health, but 15% slower"},
  {id = "slayer", branch = "might", row = 3, name = "Giant Slayer", icon = "icon-ogre", ranks = 5, rule = "slayer", desc = "+8% damage per rank to elites and bosses"},
  {id = "precision", branch = "might", row = 4, name = "Deadly Precision", icon = "icon-ranger-marksmanship", ranks = 5, rule = "precision", desc = "Crits deal +20% more per rank"},
  {id = "barrage", branch = "might", row = 4, name = "Barrage", icon = "icon-arrow3", ranks = 3, stat = {area = 0.08}, rule = "barrage", desc = "+8% area per rank; rank 3 also +1 projectile"},
  {id = "rage", branch = "might", row = 5, pair = "B", name = "Berserker Rage", icon = "icon-berserker", ranks = 1, rule = "rage", desc = "Below half health: +40% damage and 25% faster cooldowns"},
  {id = "archmage", branch = "might", row = 5, pair = "B", name = "Archmage", icon = "icon-mage", ranks = 1, stat = {proj = 1, area = 0.15, cdr = -0.10}, desc = "+1 projectile and +15% area, but cooldowns 10% slower"},
  -- Bulwark: armor, healing, thorns, Second Wind
  {id = "tough", branch = "bulwark", row = 1, name = "Toughness", icon = "icon-human-shield1", ranks = 5, stat = {hp = 8}, desc = "+8 max health per rank"},
  {id = "plating", branch = "bulwark", row = 1, name = "Plating", icon = "icon-orc-shield2", ranks = 5, stat = {armor = 1}, desc = "+1 armor per rank"},
  {id = "regen", branch = "bulwark", row = 2, name = "Regeneration", icon = "icon-berserker-regeneration", ranks = 5, stat = {regen = 0.12}, desc = "+0.12 health per second per rank"},
  {id = "thorns", branch = "bulwark", row = 2, name = "Thorns", icon = "icon-human-wall", ranks = 5, rule = "thorns", desc = "Foes that hit you in melee take 6 damage per rank"},
  {id = "bloodthirst", branch = "bulwark", row = 3, pair = "C", name = "Bloodthirst", icon = "icon-bloodlust", ranks = 1, rule = "bloodthirst", desc = "Every kill heals 0.2 health"},
  {id = "fortitude", branch = "bulwark", row = 3, pair = "C", name = "Fortitude", icon = "icon-human-stand-ground", ranks = 1, rule = "fortitude", desc = "+1 health per second, doubled while standing still"},
  {id = "ward", branch = "bulwark", row = 3, name = "Blast Ward", icon = "icon-flame-shield", ranks = 5, rule = "ward", desc = "-6% damage per rank from marked blasts and cursed ground"},
  {id = "laststand", branch = "bulwark", row = 4, name = "Last Stand", icon = "icon-orc-shield3", ranks = 3, rule = "laststand", desc = "Below 25% health: +2 armor per rank"},
  {id = "recovery", branch = "bulwark", row = 4, name = "Quick Recovery", icon = "icon-heal", ranks = 3, rule = "recovery", desc = "+0.1 s untouchable after a hit, per rank"},
  {id = "secondwind", branch = "bulwark", row = 5, pair = "D", name = "Second Wind", icon = "icon-exorcism", ranks = 1, rule = "secondwind", desc = "Once per run, get back up at half health"},
  {id = "unbreakable", branch = "bulwark", row = 5, pair = "D", name = "Unbreakable", icon = "icon-paladin", ranks = 1, stat = {hpMul = 0.50}, rule = "noheal", desc = "+50% health, but no healing of any kind"},
  -- Cunning: cooldowns, rerolls and banishes, magnet, gold
  {id = "reach", branch = "cunning", row = 1, name = "Rune Reach", icon = "icon-runes", ranks = 5, stat = {magnet = 0.25}, desc = "+0.25 pickup range per rank"},
  {id = "fleet", branch = "cunning", row = 1, name = "Fleet Foot", icon = "icon-haste", ranks = 5, stat = {speed = 0.03}, desc = "+3% move speed per rank"},
  {id = "rethink", branch = "cunning", row = 2, name = "Second Thoughts", icon = "icon-holy-vision", ranks = 3, rule = "rerolls", desc = "+1 level-up reroll per run, per rank"},
  {id = "banish", branch = "cunning", row = 2, name = "Banishment", icon = "icon-polymorph", ranks = 3, rule = "banishes", desc = "+1 level-up banish per run, per rank"},
  {id = "study", branch = "cunning", row = 2, name = "Quick Study", icon = "icon-mage-tower", ranks = 5, rule = "study", desc = "+4% experience per rank"},
  {id = "tactician", branch = "cunning", row = 3, pair = "E", name = "Tactician", icon = "icon-ranger-scouting", ranks = 1, rule = "tactician", desc = "+1 reroll every level-up (you hold at most 3)"},
  {id = "hoarder", branch = "cunning", row = 3, pair = "E", name = "Hoarder", icon = "icon-gold-mine", ranks = 1, stat = {gold = 0.50}, desc = "+50% gold found"},
  {id = "escape", branch = "cunning", row = 3, name = "Escape Artist", icon = "icon-invisibility", ranks = 5, rule = "escape", desc = "-8% dash and Space-ability cooldowns per rank"},
  {id = "treasure", branch = "cunning", row = 4, name = "Treasure Hunter", icon = "icon-harvest", ranks = 5, rule = "treasure", desc = "8% chance per rank that a chest's item is one rarity higher"},
  {id = "salvage", branch = "cunning", row = 4, name = "Salvage", icon = "icon-repair", ranks = 3, rule = "salvage", desc = "Keep 10% more of your gold when you lose, per rank"},
  {id = "merchant", branch = "cunning", row = 4, name = "Merchant's Favour", icon = "icon-peasant", ranks = 2, rule = "merchant", desc = "Rank 1: one more shop item. Rank 2: the shop's rare can be epic"},
  {id = "prodigy", branch = "cunning", row = 5, pair = "F", name = "Prodigy", icon = "icon-gnomish-inventor", ranks = 1, rule = "prodigy", desc = "+25% experience; your weapon starts at level 2"},
  {id = "fortune", branch = "cunning", row = 5, pair = "F", name = "Fortune", icon = "icon-alchemist", ranks = 1, rule = "fortune", desc = "Elites drop two chests; magnets are twice as likely"},
}

local BYID = {}
for i, t in ipairs(S.TALENTS) do BYID[t.id] = t; t.order = i end
S.TALENT_BY_ID = BYID

---------------------------------------------------------------------------
-- points
---------------------------------------------------------------------------
function S.TalentPoints(P)
  local n = S.TALENT_START
  for _, wins in pairs(P and type(P.tierWins) == "table" and P.tierWins or {}) do
    if type(wins) == "table" then for _, v in pairs(wins) do if v == true then n = n + 1 end end end
  end
  for _, c in ipairs(S.CHALLENGES or {}) do
    if S.ChallengeDone(P, c) or (type(P.chEver) == "table" and P.chEver[c.id]) then n = n + 1 end
  end
  for _, v in pairs(P and type(P.secrets) == "table" and P.secrets or {}) do if v == true then n = n + 1 end end
  return math.min(n, S.TALENT_MAX)
end

local function HeroOf(P, hero) return hero or (P and P.hero) or "footman" end

function S.Build(P, hero)
  hero = HeroOf(P, hero)
  P.builds = type(P.builds) == "table" and P.builds or {}
  local b = P.builds[hero]
  if type(b) ~= "table" then b = {}; P.builds[hero] = b end
  return b
end

local function Rank(P, id, hero)
  local b = P and type(P.builds) == "table" and P.builds[HeroOf(P, hero)]
  return (type(b) == "table" and b[id]) or 0
end
S.TalentRank = Rank

local function Spent(b)
  local n = 0
  for _, r in pairs(b) do n = n + r end
  return n
end
function S.PointsSpent(P, hero) return Spent(S.Build(P, hero)) end
function S.PointsFree(P, hero) return S.TalentPoints(P) - S.PointsSpent(P, hero) end

-- points in a branch's rows above `row`
local function Above(b, branch, row)
  local n = 0
  for _, t in ipairs(S.TALENTS) do
    if t.branch == branch and t.row < row then n = n + (b[t.id] or 0) end
  end
  return n
end
local function RowOpen(b, t) return Above(b, t.branch, t.row) >= S.TALENT_ROW_GATE * (t.row - 1) end

-- every talent with ranks still has its row open
local function BuildValid(b)
  for _, t in ipairs(S.TALENTS) do
    if (b[t.id] or 0) > 0 and not RowOpen(b, t) then return false end
  end
  return true
end

local function PairTaken(b, t)
  if not t.pair then return nil end
  for _, o in ipairs(S.TALENTS) do
    if o.pair == t.pair and o.id ~= t.id and (b[o.id] or 0) > 0 then return o end
  end
end
S.TalentPairTaken = function(P, id, hero) local t = BYID[id]; return t and PairTaken(S.Build(P, hero), t) end

function S.CanAddTalent(P, id, hero)
  local t = BYID[id]
  if not t then return false, "none" end
  local b = S.Build(P, hero)
  if (b[id] or 0) >= t.ranks then return false, "max" end
  if PairTaken(b, t) then return false, "pair" end
  if not RowOpen(b, t) then return false, "row" end
  if S.PointsFree(P, hero) <= 0 then return false, "points" end
  return true
end

function S.AddTalent(P, id, hero)
  local ok, why = S.CanAddTalent(P, id, hero)
  if not ok then return false, why end
  local b = S.Build(P, hero)
  b[id] = (b[id] or 0) + 1
  return true
end

function S.CanRemoveTalent(P, id, hero)
  local t = BYID[id]
  if not t then return false, "none" end
  local b = S.Build(P, hero)
  local r = b[id] or 0
  if r <= 0 then return false, "empty" end
  b[id] = r - 1
  local ok = BuildValid(b)
  b[id] = r
  if not ok then return false, "needed" end
  P.rebuildPaid = type(P.rebuildPaid) == "table" and P.rebuildPaid or {}
  if not P.rebuildPaid[HeroOf(P, hero)] and (P.gold or 0) < S.REBUILD_FEE then return false, "gold" end
  return true
end

function S.RemoveTalent(P, id, hero)
  local ok, why = S.CanRemoveTalent(P, id, hero)
  if not ok then return false, why end
  hero = HeroOf(P, hero)
  if not P.rebuildPaid[hero] then
    P.gold = P.gold - S.REBUILD_FEE
    P.rebuildPaid[hero] = true
  end
  local b = S.Build(P, hero)
  b[id] = b[id] - 1
  if b[id] <= 0 then b[id] = nil end
  return true
end

-- leaving the Talents page: the next removal pays the fee again
function S.TalentVisitEnd(P) P.rebuildPaid = nil end

---------------------------------------------------------------------------
-- what a run gets
---------------------------------------------------------------------------
function S.TalentStats(P, hero)
  local st = {}
  local b = P and type(P.builds) == "table" and P.builds[HeroOf(P, hero)] or {}
  for _, t in ipairs(S.TALENTS) do
    local r = b[t.id] or 0
    if r > 0 and t.stat then
      for k, v in pairs(t.stat) do st[k] = (st[k] or 0) + v * r end
    end
  end
  return st
end

function S.TalentRule(P, rule, hero)
  local n = 0
  for _, t in ipairs(S.TALENTS) do if t.rule == rule then n = n + Rank(P, t.id, hero) end end
  return n
end

---------------------------------------------------------------------------
-- repair: unknown talents out, ranks capped, one side of a pair, then trim
-- from the highest rows until the build fits the points and row rules
---------------------------------------------------------------------------
function S.RepairBuilds(P)
  local out = {}
  local points = S.TalentPoints(P)
  for hero, b in pairs(type(P.builds) == "table" and P.builds or {}) do
    if type(hero) == "string" and type(b) == "table" then
      local nb = {}
      for _, t in ipairs(S.TALENTS) do
        local r = b[t.id]
        if type(r) == "number" and r >= 1 then
          r = min(t.ranks, floor(r))
          if not PairTaken(nb, t) then nb[t.id] = r end
        end
      end
      while Spent(nb) > points or not BuildValid(nb) do
        local last
        for i = #S.TALENTS, 1, -1 do
          local t = S.TALENTS[i]
          if (nb[t.id] or 0) > 0 and (not last or t.row > last.row) then last = t end
        end
        if not last then break end
        nb[last.id] = nb[last.id] - 1
        if nb[last.id] <= 0 then nb[last.id] = nil end
      end
      out[hero] = nb
    end
  end
  P.builds = out
end
