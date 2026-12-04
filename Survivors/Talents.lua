-- TidesAloft Survivors: talent points. Points are earned once for the whole profile
-- (first wins of each hero on each tier, challenges, secrets found, 3 to start); every hero
-- spends that full total in their own spec tree (Specs.lua).
local ADDON, ns = ...
local S = ns.SURV
local floor, max, min = math.floor, math.max, math.min

S.TALENT_START = 3
S.TALENT_MAX = 61         -- points stop here, however many heroes and challenges there are
-- (the trees themselves are in Specs.lua: each hero's own two specs)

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

