-- TidesAloft Survivors: the difficulty ladder (six tiers, each keeps the mechanics below it)
local ADDON, ns = ...
local S = ns.SURV

S.TIERS = {
  {id = "normal",    name = "Normal",    hpMul = 1.0, spawnMul = 1.0, foeDmg = 1.0, goldMul = 1.0, desc = "The arena as you know it."},
  {id = "veteran",   name = "Veteran",   hpMul = 2.4, spawnMul = 1.15, foeDmg = 1.2, goldMul = 1.3, desc = "Elites come in packs, and every pack makes the horde faster."},
  {id = "champion",  name = "Champion",  hpMul = 4.0, spawnMul = 1.3, foeDmg = 1.4, goldMul = 1.6, desc = "Cursed ground drains you; catapults fire more often."},
  {id = "warlord",   name = "Warlord",   hpMul = 8.0, spawnMul = 2.0, foeDmg = 2.2, goldMul = 2.0, desc = "A warlord joins the fight every three minutes."},
  {id = "nightmare", name = "Nightmare", hpMul = 8.6, spawnMul = 1.7, foeDmg = 1.75, goldMul = 2.5, desc = "Healing is halved and the dead explode."},
  {id = "doom",      name = "Doom",      hpMul = 10.0, spawnMul = 1.8, foeDmg = 1.7, goldMul = 3.0, desc = "Survive to 15:00, then kill the final boss."},
}
S.TIER_COUNT = #S.TIERS

local function WonTier(P, n)
  for _, wins in pairs(P and type(P.tierWins) == "table" and P.tierWins or {}) do
    if type(wins) == "table" and wins[n] then return true end
  end
  return false
end

-- Normal is open; each tier opens on the first win of the one below (any hero)
function S.TierUnlocked(P, n)
  if n == 1 then return true end
  if type(n) ~= "number" or n < 1 or n > S.TIER_COUNT then return false end
  return WonTier(P, n - 1)
end

function S.BestTier(P)
  for n = S.TIER_COUNT, 1, -1 do if WonTier(P, n) then return n end end
  return 0
end

-- a run two or more tiers below your best pays half
function S.TierGoldMul(P, n)
  local T = S.TIERS[n] or S.TIERS[1]
  local m = T.goldMul
  if (n or 1) <= S.BestTier(P) - 2 then m = m * 0.5 end
  return m
end

-- a won run: returns whether it was this hero's first win on this tier, and the tier it opened
function S.RecordTierWin(P, heroKind, n)
  P.tierWins = type(P.tierWins) == "table" and P.tierWins or {}
  local wins = P.tierWins[heroKind] or {}
  P.tierWins[heroKind] = wins
  if wins[n] then
    P.chWins = type(P.chWins) == "table" and P.chWins or {}
    P.chWins[heroKind] = P.chWins[heroKind] or {}
    P.chWins[heroKind][n] = true
    return false, nil
  end
  local nextLocked = n < S.TIER_COUNT and not S.TierUnlocked(P, n + 1)
  P.chWins = type(P.chWins) == "table" and P.chWins or {}
  P.chWins[heroKind] = P.chWins[heroKind] or {}
  P.chWins[heroKind][n] = true   -- the challenges' copy (a reset clears it)
  wins[n] = true
  return true, nextLocked and n + 1 or nil
end
