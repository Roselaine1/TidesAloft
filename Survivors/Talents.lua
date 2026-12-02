-- TidesAloft Survivors: the talent tree (bought with gold, refundable for a fee)
local ADDON, ns = ...
local S = ns.SURV
local floor, max, min = math.floor, math.max, math.min

-- row 1-3 and the keystone (row 4) of each branch; a row needs a rank in the row above
-- stat: per-rank gear-style stats; rule: a named run rule the sim reads (rank = strength)
S.TALENT_BRANCHES = {"might", "arcane", "survival"}
S.TALENT_BRANCH_NAMES = {might = "Might", arcane = "Arcane", survival = "Survival"}
S.TALENTS = {
  {id = "blades", branch = "might", row = 1, name = "Sharpened Blades", icon = "icon-sword2", ranks = 5, cost = {60, 90, 130, 180, 240}, stat = {dmg = 0.04}, desc = "+4% damage per rank"},
  {id = "strikes", branch = "might", row = 2, name = "Swift Strikes", icon = "icon-battle-axe2", ranks = 5, cost = {80, 120, 170, 230, 300}, stat = {cdr = 0.03}, desc = "-3% cooldowns per rank"},
  {id = "hardened", branch = "might", row = 3, name = "Battle Hardened", icon = "icon-human-shield2", ranks = 3, cost = {150, 250, 400}, stat = {armor = 1}, desc = "+1 armor per rank"},
  {id = "berserker", branch = "might", row = 4, keystone = true, name = "Berserker", icon = "icon-berserker", ranks = 1, cost = {1200}, stat = {dmg = 0.25, hpMul = -0.2}, desc = "+25% damage, but 20% less health"},
  {id = "reach", branch = "arcane", row = 1, name = "Rune Reach", icon = "icon-runes", ranks = 4, cost = {50, 80, 120, 170}, stat = {magnet = 0.25}, desc = "+0.25 pickup range per rank"},
  {id = "wider", branch = "arcane", row = 2, name = "Wider Spells", icon = "icon-blizzard", ranks = 5, cost = {80, 120, 170, 230, 300}, stat = {area = 0.04}, desc = "+4% area per rank"},
  {id = "rethink", branch = "arcane", row = 3, name = "Second Thoughts", icon = "icon-holy-vision", ranks = 3, cost = {200, 350, 550}, rule = "rerolls", desc = "+1 level-up reroll per run, per rank"},
  {id = "banish", branch = "arcane", row = 3, name = "Banishment", icon = "icon-exorcism", ranks = 3, cost = {200, 350, 550}, rule = "banishes", desc = "+1 level-up banish per run, per rank"},
  {id = "archmage", branch = "arcane", row = 4, keystone = true, name = "Archmage", icon = "icon-mage", ranks = 1, cost = {1500}, stat = {proj = 1, area = 0.15, cdr = -0.10}, desc = "+1 projectile and +15% area, but cooldowns 10% slower"},
  {id = "tough", branch = "survival", row = 1, name = "Toughness", icon = "icon-human-shield1", ranks = 5, cost = {50, 80, 120, 170, 230}, stat = {hp = 8}, desc = "+8 max health per rank"},
  {id = "fleet", branch = "survival", row = 2, name = "Fleet Foot", icon = "icon-haste", ranks = 4, cost = {70, 110, 160, 220}, stat = {speed = 0.03}, desc = "+3% move speed per rank"},
  {id = "salvage", branch = "survival", row = 3, name = "Salvage", icon = "icon-gold-mine", ranks = 3, cost = {120, 200, 320}, rule = "salvage", desc = "Keep 10% more of your gold when you lose, per rank"},
  {id = "merchant", branch = "survival", row = 3, name = "Merchant's Favour", icon = "icon-peasant", ranks = 2, cost = {250, 600}, rule = "merchant", desc = "Rank 1: one more shop item. Rank 2: the shop's rare can be epic"},
  {id = "secondwind", branch = "survival", row = 4, keystone = true, name = "Second Wind", icon = "icon-heal", ranks = 1, cost = {1300}, rule = "secondwind", desc = "Once per run, get back up at half health"},
}
S.REFUND_FEE = 0.10

local BYID = {}
for _, t in ipairs(S.TALENTS) do BYID[t.id] = t end
S.TALENT_BY_ID = BYID

local function Rank(P, id) return (P and P.talents and P.talents[id]) or 0 end
S.TalentRank = Rank

local function RowOpen(P, t)
  if t.row == 1 then return true end
  for _, o in ipairs(S.TALENTS) do
    if o.branch == t.branch and o.row == t.row - 1 and Rank(P, o.id) > 0 then return true end
  end
  return false
end

-- the next rank's cost, or nil (and why) when it can't be bought
function S.TalentCost(P, id)
  local t = BYID[id]
  if not t then return nil, "none" end
  local r = Rank(P, id)
  if r >= t.ranks then return nil, "max" end
  if not RowOpen(P, t) then return nil, "locked" end
  return t.cost[r + 1]
end

function S.BuyTalent(P, id)
  local cost, why = S.TalentCost(P, id)
  if not cost then return false, why end
  if P.gold < cost then return false, "gold" end
  P.gold = P.gold - cost
  P.talents[id] = Rank(P, id) + 1
  P.talentSpent = (P.talentSpent or 0) + cost
  return true
end

function S.RefundTalents(P)
  local back = floor((P.talentSpent or 0) * (1 - S.REFUND_FEE))
  P.gold = P.gold + back
  P.talents, P.talentSpent = {}, 0
  return back
end

-- summed stats from every bought rank (same keys as gear, plus hpMul)
function S.TalentStats(P)
  local st = {}
  for _, t in ipairs(S.TALENTS) do
    local r = Rank(P, t.id)
    if r > 0 and t.stat then
      for k, v in pairs(t.stat) do st[k] = (st[k] or 0) + v * r end
    end
  end
  return st
end

-- the rank of the talent carrying a named rule (0 when none bought)
function S.TalentRule(P, rule)
  local n = 0
  for _, t in ipairs(S.TALENTS) do if t.rule == rule then n = n + Rank(P, t.id) end end
  return n
end
