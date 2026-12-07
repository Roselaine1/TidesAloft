-- TidesAloft Survivors: the saved profile (TidesAloftDB.surv) — gold, stash, equipped gear, shop
local ADDON, ns = ...
local S = ns.SURV
local I = S.ITEMS
local floor = math.floor

S.STASH_MAX = 60
S.SHOP_SIZE = 6
S.START_GOLD = 100
S.SLOTS = {"weapon", "armor", "helm", "trinket1", "trinket2", "relic"}
S.SLOT_NAMES = {weapon = "Weapon", armor = "Armor", helm = "Helm", trinket1 = "Trinket", trinket2 = "Trinket", relic = "Relic"}

local function Valid(it)
  return type(it) == "table" and I.BASES[it.k] and I.RARITY[it.r] and type(it.il) == "number" and true or false
end

local function DeepCopy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = DeepCopy(v) end
  return o
end

-- the fresh start (profile version 2): the old profile is copied once, untouched, into
-- survArchive; heroes, skills and items unlocked, challenge progress and finds carry over
S.PROFILE_V = 2
local function Migrate(db, P)
  if next(P) ~= nil and db.survArchive == nil then db.survArchive = DeepCopy(P) end
  local N = {v = S.PROFILE_V,
             unlocks = type(P.unlocks) == "table" and P.unlocks or nil,
             chEver = type(P.chEver) == "table" and P.chEver or nil,
             secrets = type(P.secrets) == "table" and P.secrets or nil,
             hero = type(P.hero) == "string" and P.hero or nil}
  db.surv = N
  db.survSave = nil
  return N
end

-- put the archived profile back (for an older version of the addon to read); the new one is kept
-- aside in survArchiveV2. Until the reload, this version plays on a scratch profile it never saves.
local scratch
function S.RestoreArchive()
  local db = TidesAloftDB
  if type(db) ~= "table" or type(db.survArchive) ~= "table" then return false end
  db.survArchiveV2 = db.surv
  db.surv = DeepCopy(db.survArchive)
  db.survRestored = true
  db.survSave = nil
  scratch = nil
  return true
end

local function NextRng(P)
  P.seed = ((P.seed or 1) * 48271 + 12345) % 2147483647
  return I.NewRng(P.seed)
end

local function Tag(P, it)
  it.a = type(it.a) == "table" and it.a or {}
  if not it.id then it.id = P.nextId; P.nextId = P.nextId + 1 end
  return it
end

-- the shop: 3 common, 2 uncommon, 1 rare, new every run
function S.RestockShop(P, rng)
  rng = rng or NextRng(P)
  P.shop = {}
  local m = S.TalentRule and S.TalentRule(P, "merchant") or 0
  local rar = {1, 1, 1, 2, 2, 3}
  if m >= 1 then table.insert(rar, 5, 2) end                        -- Merchant's Favour: one more uncommon
  if m >= 2 and rng() < 0.5 then rar[#rar] = 4 end                  -- and the rare may be epic
  -- stocked at the item level of the highest tier won
  local top = 1
  for _, wins in pairs(type(P.tierWins) == "table" and P.tierWins or {}) do
    for n, v in pairs(type(wins) == "table" and wins or {}) do if v == true and type(n) == "number" and n > top then top = n end end
  end
  for _, r in ipairs(rar) do P.shop[#P.shop + 1] = Tag(P, I.Roll(nil, r, rng, P, I.ItemLevel(top, r, 0))) end
end

-- profiles repaired this session (kept out of the saved table, so every login repairs again)
local repaired = setmetatable({}, {__mode = "k"})

-- the profile, created or repaired: missing parts filled in, items from unknown kinds dropped
function S.Profile()
  local db = TidesAloftDB
  if type(db) ~= "table" then TidesAloftDB = {}; db = TidesAloftDB end
  if db.survRestored then
    -- restored for an older version: leave it be
    if not scratch then scratch = {v = S.PROFILE_V} end
    local P = scratch
    if repaired[P] then return P end
    return S.RepairProfile(P)
  end
  local P = db.surv
  if type(P) ~= "table" then P = {}; db.surv = P end
  if repaired[P] then return P end
  if P.v ~= S.PROFILE_V then P = Migrate(db, P) end
  return S.RepairProfile(P)
end

---------------------------------------------------------------------------
-- profiles: three of them. The one in use lives at TidesAloftDB.surv (with its saved run at
-- survSave); the others wait in survSlots. A reset starts the one in use over, keeping a backup.
---------------------------------------------------------------------------
S.PROFILE_SLOTS = 3
function S.ProfileSlot()
  local db = TidesAloftDB or {}
  return type(db.survSlot) == "number" and db.survSlot or 1
end
local function Busy()
  return (type(TidesAloftDB) == "table" and TidesAloftDB.survRestored) or (S.run and not S.run.over)
end
function S.SwitchProfile(n)
  local db = TidesAloftDB
  local cur = S.ProfileSlot()
  if type(n) ~= "number" or n < 1 or n > S.PROFILE_SLOTS or n == cur or Busy() then return false end
  db.survSlots = type(db.survSlots) == "table" and db.survSlots or {}
  db.survSlots[cur] = {surv = db.surv, save = db.survSave}
  local nxt = db.survSlots[n] or {}
  db.survSlots[n] = nil
  db.surv = type(nxt.surv) == "table" and nxt.surv or {v = S.PROFILE_V}
  db.survSave = nxt.save
  db.survSlot = n
  S.run = nil
  return true
end
function S.ResetProfile()
  local db = TidesAloftDB
  if Busy() then return false end
  db.survResetBackup = {surv = db.surv, save = db.survSave, slot = S.ProfileSlot()}
  db.surv = {v = S.PROFILE_V}
  db.survSave = nil
  S.run = nil
  return true
end

function S.RepairProfile(P)
  P.gold = type(P.gold) == "number" and floor(P.gold) or S.START_GOLD
  P.nextId = type(P.nextId) == "number" and P.nextId or 1
  local stash = {}
  for _, it in ipairs(type(P.stash) == "table" and P.stash or {}) do
    if Valid(it) and #stash < S.STASH_MAX then stash[#stash + 1] = it end
  end
  P.stash = stash
  local eq = {}
  if type(P.equipped) == "table" then
    for _, k in ipairs(S.SLOTS) do if Valid(P.equipped[k]) then eq[k] = P.equipped[k] end end
  end
  P.equipped = eq
  local shop = {}
  for _, it in ipairs(type(P.shop) == "table" and P.shop or {}) do if Valid(it) then shop[#shop + 1] = it end end
  P.shop = shop
  for _, it in ipairs(P.stash) do if not it.id or it.id >= P.nextId then it.id = nil end end
  for _, it in ipairs(P.stash) do Tag(P, it); S.ITEMS.FitUnique(it) end
  for _, k in ipairs(S.SLOTS) do if eq[k] then Tag(P, eq[k]); S.ITEMS.FitUnique(eq[k]) end end
  for _, it in ipairs(P.shop) do Tag(P, it); S.ITEMS.FitUnique(it) end
  if #P.shop == 0 then S.RestockShop(P) end
  P.hero = S.HEROES[P.hero or ""] and P.hero or "footman"
  -- phase 3: career stats, unlocks and talents
  local st = type(P.stats) == "table" and P.stats or {}
  for _, k in ipairs({"runs", "wins", "kills", "itemsFound", "goldEarned", "elites", "maxLevel", "bosses"}) do
    st[k] = type(st[k]) == "number" and st[k] or 0
  end
  st.killsByKind = type(st.killsByKind) == "table" and st.killsByKind or {}
  st.bestTime = type(st.bestTime) == "table" and st.bestTime or {}
  P.stats = st
  P.unlocks = type(P.unlocks) == "table" and P.unlocks or {}
  local found = {}
  for id, v in pairs(type(P.secrets) == "table" and P.secrets or {}) do
    if v == true and S.HEROES[id] and S.HEROES[id].secret then found[id] = true end
  end
  P.secrets = found
  if S.Unlocked and not S.Unlocked(P, "hero:" .. P.hero) then P.hero = "footman" end
  -- the difficulty ladder: wins per hero and tier, and the last tier picked
  local tw = {}
  for hero, wins in pairs(type(P.tierWins) == "table" and P.tierWins or {}) do
    if type(hero) == "string" and type(wins) == "table" then
      local w = {}
      for n, v in pairs(wins) do if v == true and type(n) == "number" and S.TIERS[n] then w[n] = true end end
      tw[hero] = w
    end
  end
  P.tierWins = tw
  -- the challenges' own copy of the wins (a reset clears it); older saves start from the real ones
  if type(P.chWins) ~= "table" then
    P.chWins = {}
    for hero, w in pairs(tw) do local c = {} for n in pairs(w) do c[n] = true end P.chWins[hero] = c end
  end
  P.chEver = type(P.chEver) == "table" and P.chEver or {}
  for _, c in ipairs(S.CHALLENGES or {}) do if S.ChallengeDone(P, c) then P.chEver[c.id] = true end end
  if not (type(P.tier) == "number" and S.TIERS[P.tier] and S.TierUnlocked(P, P.tier)) then P.tier = 1 end
  -- release 2: gold talents become build talents. The gold comes back in full; old wins
  -- with no hero recorded count as one Normal win for the Footman
  if P.talentsV ~= 2 then
    P.gold = P.gold + (type(P.talentSpent) == "number" and floor(P.talentSpent) or 0)
    P.talents, P.talentSpent = nil, nil
    if (P.wins or 0) > 0 and next(P.tierWins) == nil then P.tierWins.footman = {[1] = true} end
    P.talentsV = 2
  end
  P.rebuildPaid = nil
  if S.RepairBuilds then S.RepairBuilds(P) end
  P.ok = nil
  repaired[P] = true
  return P
end

-- which slot an item goes in: trinkets fill the empty trinket slot first
function S.SlotFor(P, it)
  local s = I.BASES[it.k].slot
  if s ~= "trinket" then return s end
  if not P.equipped.trinket1 then return "trinket1" end
  if not P.equipped.trinket2 then return "trinket2" end
  return "trinket1"
end

function S.Equip(P, i)
  local it = P.stash[i]
  if not it then return false, "none" end
  local slot = S.SlotFor(P, it)
  table.remove(P.stash, i)
  local old = P.equipped[slot]
  P.equipped[slot] = it
  if old then table.insert(P.stash, i, old) end   -- the swapped item takes its place in the stash
  return true, slot
end

function S.Unequip(P, slot)
  local it = P.equipped[slot]
  if not it then return false, "none" end
  if #P.stash >= S.STASH_MAX then return false, "full" end
  P.equipped[slot] = nil
  P.stash[#P.stash + 1] = it
  return true
end

function S.Sell(P, i)
  local it = P.stash[i]
  if not it then return 0 end
  table.remove(P.stash, i)
  local v = I.SellValue(it)
  P.gold = P.gold + v
  return v
end

-- every stash item below a rarity, sold at once: how many and for how much
function S.SellBelow(P, rarity)
  local n, gold = 0, 0
  for i = #P.stash, 1, -1 do
    if P.stash[i].r < rarity then gold = gold + S.Sell(P, i); n = n + 1 end
  end
  return n, gold
end
function S.CountBelow(P, rarity)
  local n, gold = 0, 0
  for _, it in ipairs(P.stash) do if it.r < rarity then n, gold = n + 1, gold + I.SellValue(it) end end
  return n, gold
end

-- false, "gold" | "full" | "none" when it can't be bought
function S.CanBuy(P, i)
  local it = P.shop[i]
  if not it then return false, "none" end
  if P.gold < I.Price(it) then return false, "gold" end
  if #P.stash >= S.STASH_MAX then return false, "full" end
  return true
end

function S.Buy(P, i)
  local ok, why = S.CanBuy(P, i)
  if not ok then return false, why end
  local it = table.remove(P.shop, i)
  P.gold = P.gold - I.Price(it)
  P.stash[#P.stash + 1] = it
  return true
end

function S.EquippedList(P)
  local out = {}
  for _, k in ipairs(S.SLOTS) do if P.equipped[k] then out[#out + 1] = P.equipped[k] end end
  return out
end

-- a finished run comes home: a win brings all its gold and items (what doesn't fit the stash is
-- sold), a loss or an abandoned run brings a quarter of the gold and no items. Then the shop restocks.
S.LOSS_GOLD = 0.25
function S.Bank(P, R)
  local rep = {won = R.over == "victory", goldFound = R.goldFound or 0, goldKept = 0, items = {}, autoSold = 0, autoSoldGold = 0}
  if R.banked or not R.over then return rep end
  R.banked = true
  rep.tierMul = S.TierGoldMul and S.TierGoldMul(P, R.tier or 1) or 1
  if rep.won then
    rep.goldKept = floor(rep.goldFound * rep.tierMul)
    for _, it in ipairs(R.found or {}) do
      if #P.stash < S.STASH_MAX then
        P.stash[#P.stash + 1] = Tag(P, it)
        rep.items[#rep.items + 1] = it
      else
        local v = I.SellValue(it)
        rep.autoSold, rep.autoSoldGold = rep.autoSold + 1, rep.autoSoldGold + v
      end
    end
  else
    rep.goldKept = floor(rep.goldFound * (R.lossShare or S.LOSS_GOLD) * rep.tierMul)
  end
  P.gold = P.gold + rep.goldKept + rep.autoSoldGold
  R.bankedGold = rep.goldKept + rep.autoSoldGold
  P.runs = (P.runs or 0) + 1
  if rep.won then
    P.wins = (P.wins or 0) + 1
    if S.RecordTierWin then rep.firstWin, rep.tierUnlocked = S.RecordTierWin(P, R.heroKind, R.tier or 1) end
  end
  S.RestockShop(P)
  return rep
end
