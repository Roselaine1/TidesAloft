-- TidesAloft: Warcraft II engine (simulation; no WoW UI calls in here)
-- Game rules come from Rules.lua (extracted from Wargus' WC2 data scripts).
local ADDON, ns = ...
local R = ns.R
local floor, abs, sqrt, min, max, random = math.floor, math.abs, math.sqrt, math.min, math.max, math.random
local tinsert, tremove = table.insert, table.remove

local STEP = 0.05             -- simulation step (seconds)
local CYCLE = 1 / 30          -- one WC2 "cycle" at normal speed
local TIME_SCALE = 1 / 5      -- WC2 build/research time units -> seconds
ns.TIME_SCALE = TIME_SCALE
local MAX_MANA = 255

---------------------------------------------------------------------------
-- unit types
---------------------------------------------------------------------------
local T = {}
ns.T = T
for name, u in pairs(R.units) do
  local t = {}
  for k, v in pairs(u) do t[k] = v end
  t.key = name
  t.size = u.size or 1
  t.hp = u.hp or 1
  t.armor = u.armor or 0
  t.dmg, t.pierce = u.dmg or 0, u.pierce or 0
  t.range = u.range or 1
  t.sight = u.sight or 4
  t.layer = (u.type == "naval" and "sea") or ((u.type == "fly" or u.airunit) and "air") or "land"
  if t.building then t.layer = (u.type == "naval") and "sea" or "land" end
  t.iconIdx = R.icons[u.icon or ""] or 0
  t.race = name:find("human") and 0 or nil
  t.storeSet = {}
  for _, r in ipairs(u.store or {}) do t.storeSet[r] = true end
  t.gatherBy = {}
  for _, g in ipairs(u.gather or {}) do t.gatherBy[g.res] = g end
  t.worker = u.gather ~= nil and next(t.gatherBy) ~= nil
  t.mine = u.gives == "gold"
  t.oilpatch = name == "unit-oil-patch"
  t.platform = u.gives == "oil" and u.building and not t.oilpatch
  t.canAttack = (u.canattack or (t.dmg + t.pierce) > 0) and (u.canattack ~= false)
  t.transporter = (u.capacity or 0) > 0          -- Wargus MaxOnBoard: transports and the like
  T[name] = t
end
-- races (for sounds, AI and colours of the command card)
local HUMANISH = {"peasant", "footman", "archer", "ranger", "knight", "paladin", "mage", "ballista", "dwarves",
  "gryphon", "balloon", "human", "elven", "town-hall", "keep", "castle", "farm", "stables", "church", "inventor",
  "battleship", "female-hero", "flying-angel", "white-mage", "wise-man", "man-of-light", "knight-rider", "arthor"}
local ORCISH = {"peon", "grunt", "axethrower", "berserker", "ogre", "death-knight", "catapult", "goblin", "dragon",
  "zeppelin", "orc", "troll", "great-hall", "stronghold", "fortress", "pig-farm", "altar", "alchemist", "juggernaught",
  "evil-knight", "fad-man", "beast-cry", "quick-blade", "double-head", "ice-bringer", "sharp-axe", "fire-breeze"}
for name, t in pairs(T) do
  local r
  for _, s in ipairs(ORCISH) do if name:find(s, 1, true) then r = 1 end end
  for _, s in ipairs(HUMANISH) do if name:find(s, 1, true) then r = r or 0 end end
  t.race = r or 2
end

-- PUD unit type id -> type name (order of Wargus pud.cpp)
ns.PUD = {
  "unit-footman", "unit-grunt", "unit-peasant", "unit-peon", "unit-ballista", "unit-catapult",
  "unit-knight", "unit-ogre", "unit-archer", "unit-axethrower", "unit-mage", "unit-death-knight",
  "unit-paladin", "unit-ogre-mage", "unit-dwarves", "unit-goblin-sappers", "unit-attack-peasant",
  "unit-attack-peon", "unit-ranger", "unit-berserker", "unit-female-hero", "unit-evil-knight",
  "unit-flying-angel", "unit-fad-man", "unit-white-mage", "unit-beast-cry",
  "unit-human-oil-tanker", "unit-orc-oil-tanker", "unit-human-transport", "unit-orc-transport",
  "unit-human-destroyer", "unit-orc-destroyer", "unit-battleship", "unit-ogre-juggernaught", false,
  "unit-fire-breeze", false, false, "unit-human-submarine", "unit-orc-submarine", "unit-balloon",
  "unit-zeppelin", "unit-gryphon-rider", "unit-dragon", "unit-knight-rider", "unit-eye-of-vision",
  "unit-arthor-literios", "unit-quick-blade", false, "unit-double-head", "unit-wise-man",
  "unit-ice-bringer", "unit-man-of-light", "unit-sharp-axe", false, "unit-skeleton", "unit-daemon",
  "unit-critter", "unit-farm", "unit-pig-farm", "unit-human-barracks", "unit-orc-barracks",
  "unit-church", "unit-altar-of-storms", "unit-human-watch-tower", "unit-orc-watch-tower",
  "unit-stables", "unit-ogre-mound", "unit-inventor", "unit-alchemist", "unit-gryphon-aviary",
  "unit-dragon-roost", "unit-human-shipyard", "unit-orc-shipyard", "unit-town-hall",
  "unit-great-hall", "unit-elven-lumber-mill", "unit-troll-lumber-mill", "unit-human-foundry",
  "unit-orc-foundry", "unit-mage-tower", "unit-temple-of-the-damned", "unit-human-blacksmith",
  "unit-orc-blacksmith", "unit-human-refinery", "unit-orc-refinery", "unit-human-oil-platform",
  "unit-orc-oil-platform", "unit-keep", "unit-stronghold", "unit-castle", "unit-fortress",
  "unit-gold-mine", "unit-oil-patch", "unit-human-start-location", "unit-orc-start-location",
  "unit-human-guard-tower", "unit-orc-guard-tower", "unit-human-cannon-tower",
  "unit-orc-cannon-tower", "unit-circle-of-power", "unit-dark-portal", "unit-runestone",
  "unit-human-wall", "unit-orc-wall"}

-- "a keep counts as a town hall" etc. for requirements
local SATISFIES = {
  ["unit-keep"] = {"unit-town-hall"}, ["unit-castle"] = {"unit-town-hall", "unit-keep"},
  ["unit-stronghold"] = {"unit-great-hall"}, ["unit-fortress"] = {"unit-great-hall", "unit-stronghold"},
  ["unit-human-guard-tower"] = {"unit-human-watch-tower"}, ["unit-human-cannon-tower"] = {"unit-human-watch-tower"},
  ["unit-orc-guard-tower"] = {"unit-orc-watch-tower"}, ["unit-orc-cannon-tower"] = {"unit-orc-watch-tower"},
}

-- per-race "roles" used by the AI and starting kits
ns.RACE = {
  [0] = {worker="unit-peasant", farm="unit-farm", barracks="unit-human-barracks", hall="unit-town-hall",
         mill="unit-elven-lumber-mill", smith="unit-human-blacksmith", stables="unit-stables",
         tower="unit-human-watch-tower", church="unit-church", magetower="unit-mage-tower",
         aviary="unit-gryphon-aviary", shipyard="unit-human-shipyard", platform="unit-human-oil-platform",
         refinery="unit-human-refinery", foundry="unit-human-foundry", inventor="unit-inventor",
         keep="unit-keep", castle="unit-castle", tanker="unit-human-oil-tanker",
         melee="unit-footman", ranged="unit-archer", heavy="unit-knight", siege="unit-ballista",
         caster="unit-mage", flyer="unit-gryphon-rider", ship="unit-human-destroyer", bigship="unit-battleship"},
  [1] = {worker="unit-peon", farm="unit-pig-farm", barracks="unit-orc-barracks", hall="unit-great-hall",
         mill="unit-troll-lumber-mill", smith="unit-orc-blacksmith", stables="unit-ogre-mound",
         tower="unit-orc-watch-tower", church="unit-altar-of-storms", magetower="unit-temple-of-the-damned",
         aviary="unit-dragon-roost", shipyard="unit-orc-shipyard", platform="unit-orc-oil-platform",
         refinery="unit-orc-refinery", foundry="unit-orc-foundry", inventor="unit-alchemist",
         keep="unit-stronghold", castle="unit-fortress", tanker="unit-orc-oil-tanker",
         melee="unit-grunt", ranged="unit-axethrower", heavy="unit-ogre", siege="unit-catapult",
         caster="unit-death-knight", flyer="unit-dragon", ship="unit-orc-destroyer", bigship="unit-ogre-juggernaught"},
}

-- WC2 player colours by slot (first entry of each colour ramp)
ns.COLORS = {
  [0] = {0.64, 0, 0}, {0.05, 0.28, 0.8}, {0.17, 0.7, 0.58}, {0.6, 0.28, 0.69}, {0.97, 0.55, 0.08},
  {0.16, 0.16, 0.24}, {0.88, 0.88, 0.88}, {0.99, 0.99, 0.28},
}

---------------------------------------------------------------------------
-- state
---------------------------------------------------------------------------
local G
ns.state = function() return G end
ns.setState = function(s) G = s end

local B64 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
local B64V = {}
for i = 1, 64 do B64V[B64:byte(i)] = i - 1 end

local function idx(x, y) return y * G.w + x + 1 end
ns.idx = function(x, y) return y * G.w + x + 1 end
local function InBounds(x, y) return x >= 0 and y >= 0 and x < G.w and y < G.h end
ns.InBounds = InBounds

local function Event(kind, e, extra)
  local ev = G.events
  if #ev < 96 then ev[#ev + 1] = {kind, e, extra} end
end
ns.Event = Event

function ns.Msg(owner, text)
  if owner == G.human then
    tinsert(G.msgs, {text=text, t=5})
    if #G.msgs > 5 then tremove(G.msgs, 1) end
  end
end

---------------------------------------------------------------------------
-- terrain / movement layers
---------------------------------------------------------------------------
-- terrain codes: L land, C coast (walk, no build), W water, F forest, R rock, X wall
local function Passable(layer, x, y)
  if x < 0 or y < 0 or x >= G.w or y >= G.h then return false end
  if layer == "air" then return true end
  local i = y * G.w + x + 1
  local t = G.terr[i]
  local o = G.occ[i]
  if layer == "sea" then return t == "W" and not o end
  return (t == "L" or t == "C") and not o
end
ns.Passable = Passable
function ns.Walkable(x, y) return Passable("land", x, y) end

---------------------------------------------------------------------------
-- players, upgrades, requirements
---------------------------------------------------------------------------
local function Player(p) return G.players[p] end

-- effective stat including research bonuses
local function Stat(e, field)
  local v = e.k[field] or 0
  local pl = G.players[e.owner]
  local m = pl and pl.mods[e.kind]
  if m and m[field] then v = v + m[field] end
  return v
end
ns.Stat = Stat

function ns.Enemies(a, b)
  if a == b then return false end
  local pa, pb = G.players[a], G.players[b]
  if not pa or not pb then return false end
  if pa.neutral or pb.neutral or pa.rescue or pb.rescue then return false end
  if pa.team and pa.team == pb.team then return false end
  return true
end
local Enemies = ns.Enemies

local function Count(p, kind, completed)
  local n = 0
  for _, e in pairs(G.units) do
    if not e.dead and e.owner == p and (not completed or not e.building) then
      if e.kind == kind then n = n + 1
      else
        local s = SATISFIES[e.kind]
        if s and completed then for _, k in ipairs(s) do if k == kind then n = n + 1 end end end
      end
    end
  end
  return n
end
ns.Count = Count

-- is this unit type / upgrade allowed by the current mission?
-- (the minuteman and the attack peon are mission-only units: Wargus forbids
-- them unless a mission says otherwise, so they need an explicit yes; this
-- also covers games saved before that rule, which have no entry for them)
local MISSION_ONLY = {["unit-attack-peasant"] = true, ["unit-attack-peon"] = true}
local function Allowed(p, name)
  local pl = Player(p)
  if MISSION_ONLY[name] then return pl.allow ~= nil and pl.allow[name] == true end
  -- a converting research (Paladins, Ogre Mages) replaces the old unit for good
  -- (saves from before this was kept: work it out from the research done)
  if not pl.converts and pl.upgrades then
    for upg in pairs(pl.upgrades) do
      for _, m in ipairs(R.mods[upg] or {}) do
        if m.convert then
          pl.converts = pl.converts or {}
          for _, kind in ipairs(m.apply or {}) do pl.converts[kind] = m.convert end
        end
      end
    end
  end
  if pl.converts then
    if pl.converts[name] then return false end
    for _, to in pairs(pl.converts) do if to == name then return true end end
  end
  if pl.allow and pl.allow[name] == false then return false end
  return true
end
ns.Allowed = Allowed

local function HasUpgrade(p, name) return Player(p).upgrades[name] ~= nil end
ns.HasUpgrade = HasUpgrade

-- requirements: list of alternatives, each a list of unit/upgrade names
function ns.MeetsDeps(p, name)
  local deps = R.deps[name]
  if not deps or #deps == 0 then return true end
  for _, alt in ipairs(deps) do
    local ok = true
    for _, req in ipairs(alt) do
      if req:find("^upgrade%-") then
        if not HasUpgrade(p, req) then ok = false end
      elseif Count(p, req, true) == 0 then ok = false end
    end
    if ok then return true end
  end
  return false
end

function ns.MissingDeps(p, name)
  local deps = R.deps[name]
  if not deps or not deps[1] then return nil end
  local miss = {}
  for _, req in ipairs(deps[1]) do
    if req:find("^upgrade%-") then
      if not HasUpgrade(p, req) then miss[#miss + 1] = (R.upgrades[req] and req:gsub("^upgrade%-", ""):gsub("-", " ")) end
    elseif Count(p, req, true) == 0 then miss[#miss + 1] = T[req] and T[req].name or req end
  end
  return #miss > 0 and table.concat(miss, ", ") or nil
end

local function CanAfford(p, c)
  local pl = Player(p)
  return pl.gold >= (c.gold or 0) and pl.wood >= (c.wood or 0) and pl.oil >= (c.oil or 0)
end
local function Pay(p, c, sign)
  local pl = Player(p)
  sign = sign or 1
  pl.gold = pl.gold - sign * (c.gold or 0)
  pl.wood = pl.wood - sign * (c.wood or 0)
  pl.oil = pl.oil - sign * (c.oil or 0)
end
ns.CanAfford, ns.Pay = CanAfford, Pay

local function ShortOf(p, c)
  local pl = Player(p)
  if pl.gold < (c.gold or 0) then return "Not enough gold." end
  if pl.wood < (c.wood or 0) then return "Not enough lumber." end
  if pl.oil < (c.oil or 0) then return "Not enough oil." end
end

-- apply a finished research to a player
local function ApplyUpgrade(p, name, silent)
  local pl = Player(p)
  if pl.upgrades[name] then return end
  pl.upgrades[name] = true
  for _, m in ipairs(R.mods[name] or {}) do
    for _, kind in ipairs(m.apply or {}) do
      pl.mods[kind] = pl.mods[kind] or {}
      for stat, v in pairs(m.mods or {}) do
        local f = ({PiercingDamage="pierce", BasicDamage="dmg", Armor="armor", SightRange="sight",
                    AttackRange="range", HitPoints="hp", Speed="speed", RegenerationRate="regen"})[stat]
        if f then pl.mods[kind][f] = (pl.mods[kind][f] or 0) + (tonumber(v) or 0) end
      end
      if m.convert and T[m.convert] then
        pl.converts = pl.converts or {}
        pl.converts[kind] = m.convert
        for _, e in pairs(G.units) do
          if e.owner == p and e.kind == kind and not e.dead then ns.Transform(e, m.convert, true) end
          -- and the ones still in training come out converted
          if e.owner == p and e.queue then
            for _, q in ipairs(e.queue) do if q.kind == kind then q.kind = m.convert end end
          end
        end
      end
    end
  end
  if not silent then Event("research", {owner=p, x=0, y=0}, name) end
end
ns.ApplyUpgrade = ApplyUpgrade

---------------------------------------------------------------------------
-- occupancy & spawning
---------------------------------------------------------------------------
local function Occupy(e, val)
  local s = e.k.size
  for dy = 0, s - 1 do for dx = 0, s - 1 do
    local x, y = e.tx + dx, e.ty + dy
    if InBounds(x, y) then G.occ[idx(x, y)] = val end
  end end
end

local function MaxHP(e) return Stat(e, "hp") end

function ns.Spawn(kind, owner, tx, ty, complete)
  local k = T[kind]
  if not k then return nil end
  local e = {id=G.nextId, kind=kind, k=k, owner=owner, tx=tx, ty=ty, dir=4, cd=random() * 0.5, queue={}}
  G.nextId = G.nextId + 1
  local s = k.size
  if k.building then
    e.x, e.y = tx + s / 2, ty + s / 2
  else
    e.x, e.y = tx + s / 2, ty + s / 2
  end
  e.maxhp = MaxHP(e)
  e.hp = e.maxhp
  if k.mana then e.mana = 85 end
  if k.building and not k.nonsolid then
    -- oil platforms replace the patch underneath
    if k.platform then
      for _, o in pairs(G.units) do
        if o.k.oilpatch and not o.dead and o.tx == tx and o.ty == ty then
          e.oil = o.oil; o.dead = true; o.deathT = 99; Occupy(o, nil); G.units[o.id] = nil
        end
      end
    end
    Occupy(e, e)
    if not complete then e.building = true; e.hp = max(1, floor(e.maxhp * 0.1)); e.progress = 0 end
  end
  G.units[e.id] = e
  return e
end

function ns.Transform(e, kind, keepHp)
  local frac = e.hp / max(1, e.maxhp)
  e.kind = kind
  e.k = T[kind]
  e.maxhp = MaxHP(e)
  e.hp = keepHp and max(1, floor(e.maxhp * frac + 0.5)) or e.maxhp
  if e.k.mana and not e.mana then e.mana = 85 end
end

local function Unload(t, x, y) end -- forward

function ns.Kill(e, silent)
  if e.dead then return end
  e.dead = true
  e.deathT = 0
  e.order = nil
  if not silent then Event("death", e) end
  -- Wargus ExplodeWhenKilled: buildings, catapults and ballistas go up in an
  -- explosion where they stood
  if e.k.explode and not e.hidden and ns.ImpactEffect then ns.ImpactEffect(e.k.explode, e.x, e.y) end
  if e.k.building then
    Occupy(e, nil)
    e.deathT = 0
    if e.k.platform and (e.oil or 0) > 0 then   -- a dry well leaves nothing behind
      local p = ns.Spawn("unit-oil-patch", 15, e.tx, e.ty, true)
      if p then p.oil = e.oil end
    end
    -- leave rubble
    local site = e.k.corpse
    if site and T[site] and T[site].building then
      local r = ns.Spawn(site, 15, e.tx, e.ty, true)
      if r then
        Occupy(r, nil); r.rubble = true; r.age = 0
        -- the rubble's own animation: two stages of about 6.7 s each, then gone
        local an = R.anims[T[site].anim or ""]
        r.life = (an and an.Death) and ns.SeqTime(an.Death) or 13
      end
    end
  end
  if e.builder and not e.builder.dead then e.builder.hidden = nil; e.builder.order = nil end
  -- passengers go down with transports at sea
  if e.cargo then
    for _, u in ipairs(e.cargo) do
      if not e.k.seaunit or Passable("land", floor(e.x), floor(e.y)) then
        u.hidden, u.inside = nil, nil
      else
        u.hidden = nil; ns.Kill(u, true)
      end
    end
    e.cargo = nil
  end
  if e.inside and e.inside.cargo then
    for i, u in ipairs(e.inside.cargo) do if u == e then tremove(e.inside.cargo, i) break end end
  end
  G.supplyDirty = true
end

function ns.RecalcSupply()
  for p = 0, 15 do local pl = G.players[p]; pl.supply = 0; pl.used = 0 end
  for _, e in pairs(G.units) do
    if not e.dead then
      local pl = G.players[e.owner]
      if e.k.supply and not e.building then pl.supply = pl.supply + e.k.supply end
      if not e.k.building then pl.used = pl.used + (e.k.demand or 1) end
      for _, q in ipairs(e.queue) do if q.kind and T[q.kind] and not T[q.kind].building then pl.used = pl.used + 1 end end
    end
  end
  G.supplyDirty = nil
end

---------------------------------------------------------------------------
-- geometry
---------------------------------------------------------------------------
local function Rect(t)
  if t.k.building then return t.tx, t.ty, t.tx + t.k.size - 1, t.ty + t.k.size - 1 end
  local s = t.k.size or 1
  if s > 1 and t.tx then return t.tx, t.ty, t.tx + s - 1, t.ty + s - 1 end
  local x, y = floor(t.x), floor(t.y)
  return x, y, x, y
end
ns.Rect = Rect

-- distance edge to edge in tiles (Chebyshev)
local function Dist(a, b)
  local ax0, ay0, ax1, ay1 = Rect(a)
  local bx0, by0, bx1, by1 = Rect(b)
  local dx = max(0, bx0 - ax1, ax0 - bx1)
  local dy = max(0, by0 - ay1, ay0 - by1)
  return max(dx, dy)
end
ns.Dist = Dist

local function DistPoint(a, x, y)
  local ax0, ay0, ax1, ay1 = Rect(a)
  return max(max(0, x - ax1, ax0 - x), max(0, y - ay1, ay0 - y))
end

function ns.UnitAt(x, y, wantAir)
  local best, bd, bestAir
  for _, e in pairs(G.units) do
    if not e.dead and not e.hidden and not e.rubble and ns.Visible(e) then
      if e.k.building then
        if x >= e.tx and x < e.tx + e.k.size and y >= e.ty and y < e.ty + e.k.size and not best then best, bd = e, 99 end
      else
        -- hit test against the unit's selection box, like the original
        local ru = R.units[e.kind]
        local hw = (ru and ru.box and ru.box[1] or 31) / 64 + 0.05
        local hh = (ru and ru.box and ru.box[2] or 31) / 64 + 0.05
        local cy = e.k.layer == "air" and e.y - 0.25 or e.y
        local dx, dy = abs(e.x - x), abs(cy - y)
        if dx <= hw and dy <= hh then
          local d = dx + dy
          local air = e.k.layer == "air" and wantAir ~= false
          if not best or (air and not bestAir) or ((air == bestAir) and d < bd) or best.k.building then
            best, bd, bestAir = e, d, air
          end
        end
      end
    end
  end
  return best
end

---------------------------------------------------------------------------
-- unit occupancy: like Warcraft II, every unit owns its tile (2x2 for ships
-- and flyers).  A unit claims the next tile as it starts stepping onto it.
---------------------------------------------------------------------------
local function USize(e) return e.k.size or 1 end
local function FootOK(layer, x, y, s)
  for dy = 0, s - 1 do for dx = 0, s - 1 do
    if not Passable(layer, x + dx, y + dy) then return false end
  end end
  return true
end
local function CanBeAt(e, x, y)
  local s = USize(e)
  if not FootOK(e.k.layer, x, y, s) then return false end
  local m = G.uocc and G.uocc[e.k.layer]
  if not m then return true end
  for dy = 0, s - 1 do for dx = 0, s - 1 do
    local u = m[idx(x + dx, y + dy)]
    if u and u ~= e then return false, u end
  end end
  return true
end
ns.CanBeAt = CanBeAt
local function Claim(e, x, y)
  local m = G.uocc[e.k.layer]
  local s = USize(e)
  if e.otx then
    for dy = 0, s - 1 do for dx = 0, s - 1 do
      local i = idx(e.otx + dx, e.oty + dy)
      if m[i] == e then m[i] = nil end
    end end
  end
  e.tx, e.ty, e.otx, e.oty = x, y, x, y
  for dy = 0, s - 1 do for dx = 0, s - 1 do
    if InBounds(x + dx, y + dy) then m[idx(x + dx, y + dy)] = e end
  end end
end
local function IsMoving(u) return u.stepping or (u.path and #u.path > 0 and (u.blockT or 0) < 0.3) end
ns.IsMoving = IsMoving
local function FreeSpotFor(e, x, y, rad)
  for r = 0, rad do
    for dy = -r, r do for dx = -r, r do
      if max(abs(dx), abs(dy)) == r and CanBeAt(e, x + dx, y + dy) then return x + dx, y + dy end
    end end
  end
end
ns.FreeSpotFor = FreeSpotFor
local function OccOrder(a, b)
  local sa, sb = a.stepping and 0 or 1, b.stepping and 0 or 1
  if sa ~= sb then return sa < sb end
  return a.id < b.id
end
-- rebuilt every step from unit positions; anything that appeared on a taken
-- tile (trained, unloaded, left a mine...) moves to the nearest free one
local function RebuildOcc()
  G.uocc = {land = {}, sea = {}, air = {}}
  local list = {}
  for _, e in pairs(G.units) do
    if not e.dead and not e.hidden and not e.k.building and not e.rubble then list[#list + 1] = e end
  end
  table.sort(list, OccOrder)
  for _, e in ipairs(list) do
    local s = USize(e)
    local x, y
    if e.stepping then x, y = e.tx, e.ty
    else x, y = floor(e.x - s / 2 + 0.5), floor(e.y - s / 2 + 0.5) end
    if not CanBeAt(e, x, y) then
      local fx, fy = FreeSpotFor(e, x, y, 12)
      if fx then
        x, y = fx, fy
        e.stepping = nil
        e.x, e.y = fx + s / 2, fy + s / 2
        e.path = nil
      end
    end
    e.otx = nil
    Claim(e, x, y)
  end
end

-- an idle unit of the same side standing in the way steps aside
local function Nudge(b, mover)
  if b.stepping or b.k.building or b.owner ~= mover.owner or b.hidden then return end
  local o = b.order
  if o then
    -- a busy unit steps aside only when it isn't getting anywhere itself
    -- (held up in the same alley), and not while it chops or fights in reach
    if o.nudge or o.chop or IsMoving(b) or ((b.blocks or 0) < 2 and (b.stuck or 0) < 2) or (mover.blocks or 0) < 2 then return end
    -- woodcutters crowding the same trees sort themselves out by picking new ones
    if o.type == "harvest" and mover.order and mover.order.type == "harvest" then return end
    if o.type == "attack" and o.target and not o.target.dead and Dist(b, o.target) <= Stat(b, "range") + 1 then return end
  end
  local s = USize(b)
  -- off the mover's way altogether, not just off its next tile
  local onWay = {}
  for _, p in ipairs(mover.path or {}) do onWay[p[2] * G.w + p[1]] = true end
  for r = 1, 4 do
    for dy = -r, r do for dx = -r, r do
      if max(abs(dx), abs(dy)) == r then
        local x, y = b.tx + dx, b.ty + dy
        if CanBeAt(b, x, y) and not onWay[y * G.w + x] then
          -- carry on with its own order afterwards
          b.order = {type = "move", tx = x, ty = y, nudge = true, next = o}
          b.path = {{x, y}}
          return
        end
      end
    end end
  end
end

-- spread a group's destination over free tiles around the clicked one
function ns.SpreadTargets(units, tx, ty)
  local out, taken = {}, {}
  local list = {}
  for _, e in ipairs(units) do if not e.k.building then list[#list + 1] = e end end
  table.sort(list, function(a, b)
    return abs(a.x - tx) + abs(a.y - ty) < abs(b.x - tx) + abs(b.y - ty)
  end)
  local mine = {}
  for _, e in ipairs(list) do mine[e] = true end
  -- Warcraft II sends every unit to the clicked tile, and as they arrive they
  -- pack shoulder to shoulder into a line across the way they came. Give
  -- the single-tile units those places up front: the row (or column) through
  -- the click, filled outwards, then the one behind it (toward the group)
  local slots
  do
    local cx, cy, n = 0, 0, 0
    for _, e in ipairs(list) do if USize(e) == 1 then cx, cy, n = cx + e.x, cy + e.y, n + 1 end end
    if n > 1 then
      cx, cy = cx / n, cy / n
      local horiz = abs(cy - (ty + 0.5)) >= abs(cx - (tx + 0.5))
      local back = horiz and ((cy < ty + 0.5) and -1 or 1) or ((cx < tx + 0.5) and -1 or 1)
      slots = {}
      for row = 0, 3 do
        local ox, oy = horiz and 0 or row * back, horiz and row * back or 0
        local open = {[1] = true, [-1] = true}
        local function try(k)
          local x, y = tx + ox + (horiz and k or 0), ty + oy + (horiz and 0 or k)
          if not FootOK(list[1].k.layer, x, y, 1) then return false end
          local u = G.uocc and G.uocc[list[1].k.layer][idx(x, y)]
          if u and not mine[u] and not IsMoving(u) then return nil end
          slots[#slots + 1] = {x, y}
          return true
        end
        if try(0) == false and row == 0 then open = {} end
        for k = 1, 4 do
          for _, sg in ipairs({-1, 1}) do
            if open[sg] and #slots < n then
              if try(sg * k) == false then open[sg] = false end
            end
          end
        end
        if #slots >= n then break end
      end
      if #slots < n then slots = nil end
    end
  end
  local slotUsed = {}
  for _, e in ipairs(list) do
    local s = USize(e)
    local found
    if slots and s == 1 then
      -- nearest free slot to this unit, so units don't cross over
      local best, bd
      for i, sl in ipairs(slots) do
        if not slotUsed[i] then
          local d = (sl[1] + 0.5 - e.x) ^ 2 + (sl[2] + 0.5 - e.y) ^ 2 + i * 0.01
          if i == 1 then d = -1 end           -- the clicked tile goes to the nearest unit
          if not bd or d < bd then best, bd = i, d end
        end
      end
      if best then slotUsed[best] = true; found = slots[best] end
    end
    for r = 0, 8 do
      for dy = -r, r do
        for dx = -r, r do
          if not found and max(abs(dx), abs(dy)) == r then
            local x, y = tx + dx * s, ty + dy * s
            local ok = FootOK(e.k.layer, x, y, s)
            if ok then
              for cy = 0, s - 1 do for cx = 0, s - 1 do
                local key = e.k.layer .. ":" .. (x + cx) .. ":" .. (y + cy)
                local u = G.uocc and G.uocc[e.k.layer][idx(x + cx, y + cy)]
                if taken[key] or (u and not mine[u] and not IsMoving(u)) then ok = false end
              end end
            end
            if ok then found = {x, y} end
          end
        end
      end
      if found then break end
    end
    found = found or {tx, ty}
    for cy = 0, s - 1 do for cx = 0, s - 1 do taken[e.k.layer .. ":" .. (found[1] + cx) .. ":" .. (found[2] + cy)] = true end end
    out[e] = found
  end
  return out
end

---------------------------------------------------------------------------
-- pathfinding (A*, 8 directions, per movement layer)
---------------------------------------------------------------------------
local DIRS = {{0,-1},{1,-1},{1,0},{1,1},{0,1},{-1,1},{-1,0},{-1,-1}}

local function HeapPush(hn, hf, hs, node, f)
  local n = hs[1] + 1
  hs[1] = n
  while n > 1 do
    local p = floor(n / 2)
    if hf[p] <= f then break end
    hn[n], hf[n] = hn[p], hf[p]
    n = p
  end
  hn[n], hf[n] = node, f
end
local function HeapPop(hn, hf, hs)
  local sz = hs[1]
  local top = hn[1]
  local ln, lf = hn[sz], hf[sz]
  sz = sz - 1
  hs[1] = sz
  local n = 1
  while true do
    local l = n * 2
    if l > sz then break end
    local c = l
    if l + 1 <= sz and hf[l + 1] < hf[l] then c = l + 1 end
    if hf[c] >= lf then break end
    hn[n], hf[n] = hn[c], hf[c]
    n = c
  end
  hn[n], hf[n] = ln, lf
  return top
end

function ns.FindPath(layer, sx, sy, gx0, gy0, gx1, gy1, r, limit, self)
  local W, H = G.w, G.h
  local fs = self and USize(self) or 1
  -- (x, y) is the mover's top-left tile: a 2x2 ship has arrived when any part
  -- of its footprint is within reach, the same test as InReach. Checking
  -- only the top-left left ships unable to pull in beside a beach to their
  -- east or south: every spot that "counted" overlapped the land
  local e1 = fs - 1
  local function goal(x, y)
    return x + e1 >= gx0 - r and x <= gx1 + r and y + e1 >= gy0 - r and y <= gy1 + r
  end
  if goal(sx, sy) then return {}, true end
  local function hcost(x, y)
    local dx = max(0, gx0 - r - (x + e1), x - (gx1 + r))
    local dy = max(0, gy0 - r - (y + e1), y - (gy1 + r))
    return max(dx, dy) + 0.4 * min(dx, dy)
  end
  local start = sy * W + sx
  local gs, came = {[start] = 0}, {}
  local hn, hf, hs = {}, {}, {0}
  HeapPush(hn, hf, hs, start, hcost(sx, sy))
  local best, bestH = start, hcost(sx, sy)
  local expanded = 0
  limit = limit or 1800
  local found
  local closed = {}
  local terr, occ = G.terr, G.occ
  local uo = self and G.uocc and G.uocc[layer]
  local cell
  if layer == "sea" then
    cell = function(n) return terr[n + 1] == "W" and not occ[n + 1] end
  elseif layer == "air" then
    cell = function() return true end
  else
    cell = function(n) local t = terr[n + 1]; return (t == "L" or t == "C") and not occ[n + 1] end
  end
  -- units: standing ones block, moving ones cost a little (as in Stratagus)
  local extra = 0
  local function walk(n)
    extra = 0
    local x, y = n % W, floor(n / W)
    if x + fs > W or y + fs > H then return false end
    for dy = 0, fs - 1 do for dx = 0, fs - 1 do
      local m = n + dy * W + dx
      if not cell(m) then return false end
      local u = uo and uo[m + 1]
      if u and u ~= self then
        if IsMoving(u) then extra = extra + 1
        elseif goal(x, y) then extra = extra + 4
        -- one of ours standing in the way can be asked to step aside (two
        -- workers face to face in an alley between buildings otherwise wait
        -- for each other for good); costly, so open ground comes first
        elseif self and u.owner == self.owner and not u.k.building then extra = extra + 8
        else return false end
      end
    end end
    return true
  end
  while hs[1] > 0 do
    local cur = HeapPop(hn, hf, hs)
    if not closed[cur] then
      closed[cur] = true
      local cx, cy = cur % W, floor(cur / W)
      if goal(cx, cy) then found = cur; break end
      expanded = expanded + 1
      if expanded > limit then break end
      local g0 = gs[cur]
      for d = 1, 8 do
        local dx, dy = DIRS[d][1], DIRS[d][2]
        local nx, ny = cx + dx, cy + dy
        if nx >= 0 and ny >= 0 and nx < W and ny < H then
          local n = ny * W + nx
          local ok = not closed[n] and walk(n)
          local ex = extra
          if ok and dx ~= 0 and dy ~= 0 and fs == 1 and layer ~= "air" then
            local a, b = cell(cy * W + nx), cell(ny * W + cx)
            ok = a and b
          end
          if ok then
            local ng = g0 + ((dx ~= 0 and dy ~= 0) and 1.414 or 1) + ex
            local old = gs[n]
            if not old or ng < old then
              gs[n] = ng
              came[n] = cur
              local hh = hcost(nx, ny)
              if hh < bestH then best, bestH = n, hh end
              HeapPush(hn, hf, hs, n, ng + hh)
            end
          end
        end
      end
    end
  end
  local tail = found or best
  if tail == start then return nil end
  local path = {}
  while tail and tail ~= start do
    tinsert(path, 1, {tail % W, floor(tail / W)})
    tail = came[tail]
  end
  return path, found ~= nil
end

---------------------------------------------------------------------------
-- movement
---------------------------------------------------------------------------
local function Face(e, dx, dy)
  if abs(dx) + abs(dy) > 0.001 then
    e.dir = (floor(((math.atan2(dy, dx) + math.pi / 2) / (math.pi / 4)) + 0.5)) % 8
  end
end

-- tiles per second. In Stratagus a unit's walk is its Move animation: one
-- tile per pass through it (a footman's takes 16 cycles, 0.53 s at normal
-- speed), and a diagonal step takes as long as a straight one
local animSpeed = {}
local function Speed(e)
  local k = e.k
  local base = animSpeed[k]
  if not base then
    local a = R.anims[k.anim or ""]
    local w = 0
    if a and a.Move then for _, f in ipairs(a.Move) do w = w + (f[2] or 0) end end
    base = w > 0 and 1 / (w * CYCLE) or (k.speed or 10) / 6
    animSpeed[k] = base
  end
  -- upgrades or modifiers that change the speed stat scale the walk too
  local st, ks = Stat(e, "speed"), k.speed or 0
  local s = (ks > 0 and st ~= ks) and base * st / ks or base
  if e.slow and e.slow > 0 then s = s / 2 end
  if e.haste and e.haste > 0 then s = s * 2 end
  return s
end

local function Step(e, dt)
  local s = USize(e)
  if not e.stepping then
    local p = e.path and e.path[1]
    if not p then return true end
    if p[1] == e.tx and p[2] == e.ty then
      e.stepping = true
    elseif max(abs(p[1] - e.tx), abs(p[2] - e.ty)) > 1 then
      e.path = nil                       -- stale path
      return true
    elseif not FootOK(e.k.layer, p[1], p[2], s) then
      e.path = nil
      return true
    else
      local ok, blocker = CanBeAt(e, p[1], p[2])
      if not ok and blocker and blocker.owner == e.owner and not blocker.stepping and not blocker.k.building
         and not blocker.hidden and s == 1 and USize(blocker) == 1 and blocker.k.layer == e.k.layer then
        -- two of ours head to head (in an alley between buildings, say), each
        -- wanting the other's tile: they pass each other
        local bp = blocker.path and blocker.path[1]
        if bp and bp[1] == e.tx and bp[2] == e.ty then
          local ex, ey = e.tx, e.ty
          Claim(e, blocker.tx, blocker.ty)
          Claim(blocker, ex, ey)
          e.stepping, blocker.stepping = true, true
          e.blockT, blocker.blockT = 0, 0
          return false
        end
      end
      if not ok then
        -- wait for a moving unit; ask an idle friend to step aside; then re-route
        if blocker then Nudge(blocker, e) end
        e.blockT = (e.blockT or 0) + dt
        if e.blockT > (blocker and IsMoving(blocker) and 0.6 or 0.25) then
          e.blockT = 0
          e.blocks = (e.blocks or 0) + 1
          e.path = nil
          e.repath = 0
          if e.blocks > 3 then e.stuck = (e.stuck or 0) + 1 end
        end
        return false
      end
      Claim(e, p[1], p[2])
      e.stepping = true
      e.blockT = 0
    end
  end
  local cx, cy = e.tx + s / 2, e.ty + s / 2
  local dx, dy = cx - e.x, cy - e.y
  local d = sqrt(dx * dx + dy * dy)
  local stepLen = Speed(e) * dt
  if abs(dx) > 0.001 and abs(dy) > 0.001 then stepLen = stepLen * 1.41421356 end
  Face(e, dx, dy)
  e.moving = true
  if stepLen >= d then
    -- (a unit already standing at its tile's centre hasn't stepped anywhere:
    -- keep its count of hold-ups)
    if d > 0.001 or e.stepping then e.blocks = 0 end
    e.x, e.y = cx, cy
    e.stepping = nil
    local p = e.path and e.path[1]
    if p and p[1] == e.tx and p[2] == e.ty then tremove(e.path, 1) end
    -- keep walking with what's left of this tick's stride, straight into the
    -- next tile if it's free (otherwise a unit loses most of a tick at every
    -- tile and the walk visibly hitches, as Warcraft II's doesn't)
    local left = stepLen - d
    local q = e.path and e.path[1]
    if left > 0.001 and q and max(abs(q[1] - e.tx), abs(q[2] - e.ty)) == 1 and FootOK(e.k.layer, q[1], q[2], s)
       and CanBeAt(e, q[1], q[2]) then
      Claim(e, q[1], q[2])
      e.stepping = true
      local nx, ny = e.tx + s / 2 - e.x, e.ty + s / 2 - e.y
      local nd = sqrt(nx * nx + ny * ny)
      if nd > 0 then
        local m = min(left, nd)
        e.x, e.y = e.x + nx / nd * m, e.y + ny / nd * m
        Face(e, nx, ny)
      end
      return false
    end
    return not e.path or #e.path == 0
  end
  e.x, e.y = e.x + dx / d * stepLen, e.y + dy / d * stepLen
  return false
end

-- one greedy step toward the goal while a proper route is pending
local function StepToward(e, gx0, gy0, gx1, gy1)
  local x, y = e.tx or floor(e.x), e.ty or floor(e.y)
  local cx, cy = (gx0 + gx1) / 2, (gy0 + gy1) / 2
  local best, bd
  for _, d in ipairs(DIRS) do
    local nx, ny = x + d[1], y + d[2]
    local dd = abs(nx - cx) + abs(ny - cy)
    if dd < abs(x - cx) + abs(y - cy) and CanBeAt(e, nx, ny) and (not bd or dd < bd) then best, bd = {nx, ny}, dd end
  end
  if best then e.path = {best}; e.greedy = true end
end

local function RequestPath(e, gx0, gy0, gx1, gy1, r)
  if (e.repath or 0) > 0 then return false end
  if e.owner == G.human then
    if G.pathBudgetHuman <= 0 then return false end
    G.pathBudgetHuman = G.pathBudgetHuman - 1
  else
    if G.pathBudget <= 0 then return false end
    G.pathBudget = G.pathBudget - 1
  end
  local sx, sy = e.tx or floor(e.x), e.ty or floor(e.y)
  local far = max(abs(sx - gx0), abs(sy - gy0))
  local path, complete = ns.FindPath(e.k.layer, sx, sy, gx0, gy0, gx1, gy1, r, 1800 + far * 40, e)
  e.path = path
  e.pathComplete = complete
  if path == nil then
    e.stuck = (e.stuck or 0) + 1
    e.repath = 0.8 + random() * min(3, e.stuck or 1)
  elseif not complete then
    -- part of a long route: keep walking, it is progress, not a failure
    e.repath = 0.3
  else
    e.stuck = 0
    e.repath = 0.3 + random() * 0.3
  end
  return true
end

-- is the unit's footprint within r tiles of the rectangle?
local function InReach(e, gx0, gy0, gx1, gy1, r)
  local s = USize(e)
  local x, y = e.tx or floor(e.x), e.ty or floor(e.y)
  return x + s - 1 >= gx0 - r and x <= gx1 + r and y + s - 1 >= gy0 - r and y <= gy1 + r
end

-- move until within r tiles of the rectangle; true when there
local function GoTo(e, dt, gx0, gy0, gx1, gy1, r)
  if e.stepping then Step(e, dt); return false end
  if InReach(e, gx0, gy0, gx1, gy1, r) then
    e.path = nil
    local s = USize(e)
    local cx, cy = (e.tx or floor(e.x)) + s / 2, (e.ty or floor(e.y)) + s / 2
    if abs(e.x - cx) + abs(e.y - cy) < 0.05 then return true end
    e.path = {{e.tx, e.ty}}
    Step(e, dt)
    return false
  end
  if e.greedy and e.path and #e.path == 0 then e.path = nil end
  if not e.path or #e.path == 0 or (e.greedy and (e.repath or 0) <= 0) then
    local had = e.path
    if RequestPath(e, gx0, gy0, gx1, gy1, r) then
      e.greedy = nil
      if e.path and #e.path == 0 then return true end
    elseif not had or #had == 0 then
      StepToward(e, gx0, gy0, gx1, gy1)
    end
    if not e.path then return false end
  end
  Step(e, dt)
  return false
end
ns.GoTo = GoTo

---------------------------------------------------------------------------
-- visibility (fog of war) - only tracked for the human player
---------------------------------------------------------------------------
function ns.Visible(e)
  if not G.fog then return true end
  if e.owner == G.human then return true end
  if e.k.building then
    local i = idx(min(G.w - 1, e.tx), min(G.h - 1, e.ty))
    return G.explored[i] or (G.vis[i] or 0) > 0
  end
  local i = idx(min(G.w - 1, max(0, floor(e.x))), min(G.h - 1, max(0, floor(e.y))))
  if (G.vis[i] or 0) <= 0 then return false end
  if (e.invisible and e.invisible > 0) or e.k.permanentcloak then return (G.detect[i] or 0) > 0 end
  return true
end

local function UpdateFog()
  if not G.fog then return end
  local vis, det = {}, {}
  local W, H = G.w, G.h
  local ex = G.explored
  local changed = {}
  for _, e in pairs(G.units) do
    if not e.dead and not e.hidden and (e.owner == G.human or (G.players[e.owner].team and G.players[e.owner].team == G.players[G.human].team)) then
      local r = Stat(e, "sight")
      if e.building then r = 1 end
      -- Warcraft II's sight (Stratagus ProceedSimpleRadial): the unit's own rows
      -- see r tiles either side of it; a row dy above or below sees
      -- isqrt((r+1)^2 - dy^2 - 1) either side
      local x0, y0, x1, y1 = Rect(e)
      -- a walking unit already counts as on the tile it steps into (Stratagus moves
      -- its tile position at the start of the step), so sight leads, never lags
      if e.stepping and e.tx and not e.k.building and (e.k.size or 1) == 1 then x0, y0, x1, y1 = e.tx, e.ty, e.tx, e.ty end
      local d = e.k.detectcloak
      local R1 = (r + 1) * (r + 1)
      for y = max(0, y0 - r), min(H - 1, y1 + r) do
        local dy = y < y0 and (y0 - y) or (y > y1 and (y - y1) or 0)
        local half = dy == 0 and r or floor(sqrt(max(0, R1 - dy * dy - 1)))
        for x = max(0, x0 - half), min(W - 1, x1 + half) do
          local i = y * W + x + 1
          vis[i] = 1
          if d then det[i] = 1 end
          if not ex[i] then ex[i] = true; changed[#changed + 1] = i end
        end
      end
    end
  end
  for _, r in ipairs(G.revealers) do
    for y = max(0, floor(r.y - r.r)), min(H - 1, floor(r.y + r.r)) do
      for x = max(0, floor(r.x - r.r)), min(W - 1, floor(r.x + r.r)) do
        local i = y * W + x + 1
        vis[i] = 1
        if not ex[i] then ex[i] = true; changed[#changed + 1] = i end
      end
    end
  end
  G.vis, G.detect = vis, det
  G.fogVersion = (G.fogVersion or 0) + 1
  if #changed > 0 then G.exploredDirty = true end
end
ns.UpdateFog = UpdateFog

---------------------------------------------------------------------------
-- combat
---------------------------------------------------------------------------
local function CanTarget(e, t)
  if t.dead or t.hidden or t.rubble then return false end
  local k = e.k
  if t.k.indestructible then return false end
  if t.k.layer == "air" then if not k.cantargetair then return false end
  elseif t.k.layer == "sea" and not t.k.building then if not (k.cantargetsea or k.cantargetland) then return false end
  elseif not (k.cantargetland or k.building) then return false end
  if (t.invisible and t.invisible > 0) or t.k.permanentcloak then
    -- needs a detector nearby (towers, flyers, eye of kilrogg...)
    if e.owner == G.human then
      local i = idx(min(G.w - 1, max(0, floor(t.x))), min(G.h - 1, max(0, floor(t.y))))
      if G.fog and (G.detect[i] or 0) <= 0 then return false end
    else
      local seen = false
      for _, d in pairs(G.units) do
        if d.owner == e.owner and d.k.detectcloak and not d.dead and Dist(d, t) <= Stat(d, "sight") then seen = true; break end
      end
      if not seen then return false end
    end
  end
  return true
end
ns.CanTarget = CanTarget

local function Damage(src, tgt, base, pierce, div)
  if tgt.wall then
    local d = max(base - ns.WALL_ARMOR, 0) + pierce
    if src and src.bloodlust and src.bloodlust > 0 then d = d * 2 end
    d = max(1, floor(d * (0.5 + random() * 0.5) + 0.5))
    if div and div > 1 then d = max(1, floor(d / div)) end
    if not tgt.dead then ns.HitWall(tgt.wx, tgt.wy, d) end
    return
  end
  if tgt.dead or tgt.k.indestructible then return end
  if tgt.unholy and tgt.unholy > 0 then return end
  local armor = Stat(tgt, "armor")
  local d = max(base - armor, 0) + pierce
  if src and src.bloodlust and src.bloodlust > 0 then d = d * 2 end
  d = max(1, floor(d * (0.5 + random() * 0.5) + 0.5))
  if div and div > 1 then d = max(1, floor(d / div)) end   -- splash: a quarter one tile away
  ns.HitUnit(src, tgt, d)
end
ns.Damage = Damage

-- apply damage that's already worked out (Stratagus HitUnit): hurt alert,
-- kill credit and score
function ns.HitUnit(src, tgt, d)
  if tgt.dead or tgt.k.indestructible then return end
  if tgt.unholy and tgt.unholy > 0 then return end
  tgt.hp = tgt.hp - d
  tgt.flash = 0.15
  if src then
    tgt.lastHitBy = src
    if tgt.owner == G.human and Enemies(src.owner, tgt.owner) then Event("hurt", tgt) end
  end
  if tgt.hp <= 0 then
    if src and src.owner ~= tgt.owner then
      local sp = Player(src.owner)
      if tgt.k.building then sp.razings = (sp.razings or 0) + 1 else sp.kills = (sp.kills or 0) + 1 end
      sp.score = (sp.score or 0) + (tgt.k.points or 0)
    end
    ns.Kill(tgt)
  end
end

-- area damage around a point (catapults, cannons, spells, explosions)
local function Splash(src, x, y, radius, base, pierce, hurtsOwn)
  for _, t in pairs(G.units) do
    if not t.dead and not t.hidden and (hurtsOwn or not src or Enemies(src.owner, t.owner) or t.owner == 15) then
      if not t.k.indestructible and DistPoint(t, floor(x), floor(y)) <= radius then
        Damage(src, t, base, pierce)
      end
    end
  end
end
ns.Splash = Splash

local function FireMissile(src, mtype, tx, ty, target, dmg, pierce, opts)
  local m = R.missiles[mtype or ""] or {}
  local dx, dy = tx - src.x, ty - src.y
  local dist = sqrt(dx * dx + dy * dy)
  -- Stratagus: Speed pixels every Sleep cycles, 32 pixels to a tile
  local speed = (m.speed or 16) / 32 / ((m.sleep or 1) * CYCLE)   -- tiles per second
  local mis = {kind=mtype, def=m, x=src.x, y=src.y, sx=src.x, sy=src.y, tx=tx, ty=ty, t=0,
               dur=max(0.12, dist / max(1, speed)), target=target, src=src, dmg=dmg or 0, pierce=pierce or 0,
               splash=m.splash, arc=m.cls == "MissileParabolicClass"}
  if opts then for k, v in pairs(opts) do mis[k] = v end end
  -- siege and area shots (catapult, ballista, cannons, gryphon hammer, dragon
  -- breath) fly to where the target stood when fired, like Warcraft II: a unit
  -- that moves off that tile is missed. Arrows and axes still always hit.
  if m.splash and (m.range or 0) >= 2 and not mis.impactDmg then
    mis.area = true
    if target then
      if (target.k.size or 1) > 1 or target.k.building then
        mis.tx, mis.ty = target.x, target.y
      else
        mis.tx, mis.ty = floor(target.x) + 0.5, floor(target.y) + 0.5
      end
    end
  end
  tinsert(G.missiles, mis)
  return mis
end
ns.FireMissile = FireMissile

local function ImpactEffect(mtype, x, y)
  local m = R.missiles[mtype or ""]
  if m and m.file then tinsert(G.effects, {kind=mtype, def=m, x=x, y=y, t=0, dur=(m.frames or 5) * (m.sleep or 1) * 2 * CYCLE + 0.2}) end
end
ns.ImpactEffect = ImpactEffect

local function AnimSeq(e, name)
  local a = R.anims[e.k.anim or ""]
  return a and a[name]
end

local function SeqTime(seq)
  local t = 0
  for _, f in ipairs(seq) do t = t + (f[2] or 0) end
  return t * CYCLE
end
ns.SeqTime = SeqTime

-- duration of an attack (WC2 attack rate = attack animation length)
local function AttackTime(e)
  if e.k.building then return 1.6 end
  local seq = AnimSeq(e, "Attack")
  if not seq then return 1.2 end
  return max(0.5, SeqTime(seq))
end

local function StrikeDelay(e)
  local seq = AnimSeq(e, "Attack")
  if not seq then return 0.3 end
  local t = 0
  for _, f in ipairs(seq) do
    if f[3] then return t * CYCLE end
    t = t + (f[2] or 0)
  end
  return 0.3
end

local SPELL
local function Strike(e, t)
  local k = e.k
  if k.spells and k.spells[1] == "spell-suicide-bomber" then
    SPELL["spell-suicide-bomber"](e, t, t.x, t.y)
    return
  end
  local base, pierce = Stat(e, "dmg"), Stat(e, "pierce")
  local mt = k.missile
  if mt and mt ~= "missile-none" and R.missiles[mt] and R.missiles[mt].cls ~= "missile-class-none" then
    FireMissile(e, mt, t.x, t.y, t, base, pierce)
    Event("shoot", e)
  else
    Damage(e, t, base, pierce)
    Event("melee", e)
  end
end

local function Attack(e, t, dt)
  -- target gone (killed, hidden): back to what it was doing (an attack-move carries on)
  if not CanTarget(e, t) then e.order = e.order and e.order.next or nil; return end
  local range = Stat(e, "range")
  local d = Dist(e, t)
  local minr = e.k.minrange or 0
  if d <= range and d >= minr then
    e.path = nil
    Face(e, t.x - e.x, t.y - e.y)
    if e.strikeAt then
      e.strikeAt = e.strikeAt - dt
      if e.strikeAt <= 0 then e.strikeAt = nil; Strike(e, t) end
    elseif e.cd <= 0 then
      local at = AttackTime(e)
      e.cd = at
      e.attackAnim, e.attackDur = at, at
      e.strikeAt = StrikeDelay(e) - dt      -- this tick is the swing's first frame
    end
  elseif d < minr then
    -- too close for siege weapons: back off
    local ax, ay = e.x - t.x, e.y - t.y
    local l = sqrt(ax * ax + ay * ay) + 0.01
    local nx, ny = floor(e.x + ax / l * 2), floor(e.y + ay / l * 2)
    if Passable(e.k.layer, nx, ny) then e.path = {{nx, ny}}; Step(e, dt) end
  else
    local x0, y0, x1, y1 = Rect(t)
    -- chasing: keep walking the old route and refresh it when allowed,
    -- rather than dropping it (and standing still) every time the target moves
    if not t.k.building and e.path and #e.path > 0 and (e.repath or 0) <= 0 and not e.stepping then
      local last = e.path[#e.path]
      if max(abs(last[1] - x0), abs(last[2] - y0)) > range + 1 then e.path = nil end
    end
    GoTo(e, dt, x0, y0, x1, y1, range)
  end
end

local function AttackGround(e, o, dt)
  local range = Stat(e, "range")
  local d = max(abs(floor(e.x) - o.tx), abs(floor(e.y) - o.ty))
  if d <= range then
    e.path = nil
    Face(e, o.tx + 0.5 - e.x, o.ty + 0.5 - e.y)
    if e.cd <= 0 then
      local at = AttackTime(e)
      e.cd, e.attackAnim, e.attackDur = at, at, at
      FireMissile(e, e.k.missile, o.tx + 0.5, o.ty + 0.5, nil, Stat(e, "dmg"), Stat(e, "pierce"))
      Event("shoot", e)
    end
  else
    GoTo(e, dt, o.tx, o.ty, o.tx, o.ty, range)
  end
end

local function AutoTarget(e, radius)
  local person = not G.players[e.owner].ai
  if not radius then
    if person then radius = ns.PREACT and ns.PREACT[e.kind] or Stat(e, "sight")
    else radius = e.k.react or Stat(e, "sight") end
  end
  local vis = person and G.fog and G.vis
  local best, bs
  for _, t in pairs(G.units) do
    if not t.dead and not t.hidden and Enemies(e.owner, t.owner) and CanTarget(e, t)
       and (not vis or (vis[floor(t.y) * G.w + floor(t.x) + 1] or 0) > 0) then
      local d = Dist(e, t)
      if d <= radius then
        local score = d + (t.k.building and 6 or 0) + (t.k.canAttack and 0 or 2)
        if not bs or score < bs then best, bs = t, score end
      end
    end
  end
  return best
end
ns.AutoTarget = AutoTarget

-- the nearest enemy this unit can hit within r of a spot (and in sight, for a person)
ns.SWEEP_RADIUS = 6
function ns.AreaTarget(e, x, y, r)
  local vis = not G.players[e.owner].ai and G.fog and G.vis
  local best, bs
  for _, t in pairs(G.units) do
    if not t.dead and not t.hidden and Enemies(e.owner, t.owner) and CanTarget(e, t)
       and (not vis or (vis[floor(t.y) * G.w + floor(t.x) + 1] or 0) > 0) then
      local dx, dy = t.x - x, t.y - y
      if dx * dx + dy * dy <= r * r then
        local d = Dist(e, t) + (t.k.building and 6 or 0) + (t.k.canAttack and 0 or 2)
        if not bs or d < bs then best, bs = t, d end
      end
    end
  end
  return best
end

---------------------------------------------------------------------------
-- orders
---------------------------------------------------------------------------
function ns.Order(e, o)
  if e.dead or (e.k.building and not (o and o.type == "rally")) then return end
  if e.hidden and not (o == nil) then return end
  if o and o.type == "rally" then e.rally = {o.x, o.y}; return end
  -- Shift held when the order was given: it waits in line behind what the unit
  -- is doing now (an idle or standing unit just takes it)
  if ns.queueing and o and e.order and e.order.type ~= "stand" then
    e.oq = e.oq or {}
    if #e.oq < 16 then tinsert(e.oq, o) end
    return
  end
  if o == nil then e.oq = nil end
  e.order = o
  e.path = nil
  e.repath = 0
  e.stuck = 0
  e.strikeAt = nil
end

-- right-click default action
function ns.SmartOrder(e, x, y, target)
  target = target or ns.UnitAt(x, y)
  local tx, ty = floor(x), floor(y)
  local k = e.k
  if target and target ~= e then
    if Enemies(e.owner, target.owner) and k.canAttack and CanTarget(e, target) then
      return ns.Order(e, {type="attack", target=target})
    end
    if k.worker then
      if target.k.mine and k.gatherBy.gold then return ns.Order(e, {type="harvest", res="gold", src=target}) end
      if target.k.platform and k.gatherBy.oil and (target.owner == e.owner) and not target.building then
        return ns.Order(e, {type="harvest", res="oil", src=target})
      end
      if target.owner == e.owner and target.k.building then
        if e.carry and target.k.storeSet[e.carry] and not target.building then
          return ns.Order(e, {type="return", depot=target})
        end
        if target.building and not (target.builder and not target.builder.dead) then
          return ns.Order(e, {type="resume", site=target})
        end
        if target.hp < target.maxhp and k.gatherBy.gold then
          return ns.Order(e, {type="repair", target=target})
        end
      end
    end
    if k.transporter and target.owner == e.owner and not target.k.building and target.k.layer == "land" then
      return ns.BoardTransport(target, e)
    end
    if target.k.transporter and target.owner == e.owner and k.layer == "land" and not k.building then
      return ns.BoardTransport(e, target)
    end
    if target.owner == e.owner and not target.k.building and target ~= e then
      return ns.Order(e, {type="follow", target=target})
    end
  end
  if k.worker and k.gatherBy.wood and InBounds(tx, ty) and G.terr[idx(tx, ty)] == "F" then
    return ns.Order(e, {type="harvest", res="wood", tx=tx, ty=ty})
  end
  -- a loaded transport clicked onto the shore unloads there
  if k.transporter and e.cargo and #e.cargo > 0 and InBounds(tx, ty) and Passable("land", tx, ty) then
    return ns.Order(e, {type="unload", tx=tx, ty=ty})
  end
  ns.Order(e, {type="move", tx=tx, ty=ty})
end

---------------------------------------------------------------------------
-- resources
---------------------------------------------------------------------------
function ns.NearestDepot(e, res)
  local best, bd
  for _, d in pairs(G.units) do
    if not d.dead and not d.building and d.owner == e.owner and d.k.storeSet[res] then
      local dd = Dist(e, d)
      if not bd or dd < bd then best, bd = d, dd end
    end
  end
  return best
end

-- (avoidX, avoidY: a jammed tree; skip it and the trees right next to it.
-- taken: trees someone is already chopping, to skip)
local function NearestForest(x, y, rad, avoidX, avoidY, taken)
  for r = 0, rad do
    local best, bd
    for dy = -r, r do for dx = -r, r do
      if max(abs(dx), abs(dy)) == r then
        local tx, ty = x + dx, y + dy
        if InBounds(tx, ty) and G.terr[idx(tx, ty)] == "F"
           and not (avoidX and max(abs(tx - avoidX), abs(ty - avoidY)) <= 1)
           and not (taken and taken[idx(tx, ty)]) then
          for d = 1, 8 do
            if Passable("land", tx + DIRS[d][1], ty + DIRS[d][2]) then
              local dd = dx * dx + dy * dy
              if not bd or dd < bd then best, bd = {tx, ty}, dd end
              break
            end
          end
        end
      end
    end end
    if best then return best[1], best[2] end
  end
end
ns.NearestForest = NearestForest

-- Removing a tree or rock re-picks the edge graphics of the 8 neighbours from
-- the four tiles around each (Stratagus' FixTile / getTileBySurrounding), so a
-- forest keeps rounded edges instead of being cut in square blocks
local function FixTile(kind, x, y)
  if not InBounds(x, y) then return end
  local code = kind == "rock" and "R" or "F"
  local i = idx(x, y)
  if G.terr[i] ~= code then return end
  local fix = ns.TILEFIX and ns.TILEFIX[G.tileset]
  if not fix then return end
  local corner = fix.corner
  local function look(nx, ny)
    if not InBounds(nx, ny) then return 15 end
    return corner[G.gfx[idx(nx, ny)]] or 0
  end
  local up, right, down, left = look(x, y - 1), look(x + 1, y), look(x, y + 1), look(x - 1, y)
  local function has(v, bit) return floor(v / bit) % 2 == 1 end
  local t = 0
  if has(up, 1) and has(left, 4) then t = t + 8 end
  if has(up, 2) and has(right, 8) then t = t + 4 end
  if has(right, 1) and has(down, 4) then t = t + 2 end
  if has(left, 2) and has(down, 8) then t = t + 1 end
  -- a lone tree's top or bottom half next door is special
  if has(down, 16) then
    if has(left, 2) or has(left, 4) then t = (t % 2 == 1) and t or t + 1 end
    if has(right, 1) or has(right, 8) then t = has(t, 2) and t or t + 2 end
  end
  if has(up, 32) then
    if has(left, 2) or has(left, 4) then t = has(t, 8) and t or t + 8 end
    if has(right, 1) or has(right, 8) then t = has(t, 4) and t or t + 4 end
  end
  local tab = kind == "rock" and fix.rock or fix.wood
  local tile = tab[t + 1]
  if tile == -1 or tile == nil then
    tile = 16
    if has(up, 1) or has(up, 2) then tile = tile + 1 end
    if has(down, 4) or has(down, 8) then tile = tile + 2 end
    tile = tab[tile + 1]
  end
  if tile == -1 or not tile or tile == 0 then
    -- nothing left that can stand here: the tree (or rock) goes too
    G.gfx[i] = kind == "rock" and fix.removedRock or fix.removedTree
    G.terr[i] = "L"
    G.wood[i] = nil
  else
    G.gfx[i] = tile
  end
  G.changedTiles[i] = G.gfx[i]
  G.mapDirty = true
end

local function ClearTile(tx, ty, kind)
  local i = idx(tx, ty)
  local fix = ns.TILEFIX and ns.TILEFIX[G.tileset]
  G.terr[i] = "L"
  G.wood[i] = nil
  local sp = fix and (kind == "rock" and fix.removedRock or fix.removedTree)
    or (ns.special and ns.special[kind == "rock" and "removed-rock" or "removed-tree"])
  if sp then G.gfx[i] = sp end
  G.mapDirty = true
  G.changedTiles[i] = G.gfx[i]
  for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {-1, -1}, {-1, 1}, {1, -1}, {1, 1}}) do
    FixTile(kind == "rock" and "rock" or "tree", tx + d[1], ty + d[2])
  end
end
ns.ClearTile = ClearTile

---------------------------------------------------------------------------
-- walls: a wall is a map tile with 40 hit points and armor 20 (Wargus
-- unit-human-wall / unit-orc-wall, Stratagus HitWall). Below half it shows as
-- broken; at 0 it's rubble you can walk over, and the walls beside it are
-- redrawn to match (Stratagus MapFixWallTile)
---------------------------------------------------------------------------
local WALL_HP, WALL_ARMOR = 40, 20
ns.WALL_HP, ns.WALL_ARMOR = WALL_HP, WALL_ARMOR
local WALLK = {name = "Wall", building = true, size = 1, layer = "land", armor = WALL_ARMOR, wall = true,
               hp = WALL_HP, sight = 1}
local function IsWall(x, y) return InBounds(x, y) and G.terr[idx(x, y)] == "X" end
ns.IsWall = IsWall
local function WallRace(i)
  local W = ns.WALLS and ns.WALLS[G.tileset]
  return W and W.race[G.gfx[i]] or "h"
end
local WALL_DIRS = {{0, -1, 1}, {1, 0, 2}, {0, 1, 4}, {-1, 0, 8}}
-- the picture a standing wall should show, from its own state and its neighbours
local function WallPic(x, y)
  local W = ns.WALLS and ns.WALLS[G.tileset]
  if not W then return nil end
  local i = idx(x, y)
  local race = WallRace(i)
  local flags = 0
  for _, d in ipairs(WALL_DIRS) do
    local nx, ny = x + d[1], y + d[2]
    if not InBounds(nx, ny) or (G.terr[idx(nx, ny)] == "X" and WallRace(idx(nx, ny)) == race) then flags = flags + d[3] end
  end
  local set = W[race][flags]
  if not set then return nil end
  local hp = G.wallHP and G.wallHP[i] or WALL_HP
  return hp <= WALL_HP / 2 and set[2] or set[1], set
end
local function SetTilePic(i, g)
  if g and g ~= 0 then G.gfx[i] = g end
  G.changedTiles[i] = G.gfx[i]
  G.mapDirty = true
end

function ns.HitWall(x, y, dmg)
  if not IsWall(x, y) or dmg <= 0 then return end
  local i = idx(x, y)
  G.wallHP = G.wallHP or {}
  local hp = (G.wallHP[i] or WALL_HP) - dmg
  if hp <= 0 then
    local _, set = WallPic(x, y)
    G.wallHP[i] = nil
    G.terr[i] = "L"
    SetTilePic(i, set and set[3])
    G.terrainVer = (G.terrainVer or 0) + 1       -- routes and regions change
    local w = G.wallEnts and G.wallEnts[i]
    if w then w.dead = true; G.wallEnts[i] = nil end
    ImpactEffect("missile-explosion", x + 0.5, y + 0.5)
    for _, d in ipairs(WALL_DIRS) do
      local nx, ny = x + d[1], y + d[2]
      if IsWall(nx, ny) then SetTilePic(idx(nx, ny), (WallPic(nx, ny))) end
    end
  else
    G.wallHP[i] = hp
    SetTilePic(i, (WallPic(x, y)))
    local w = G.wallEnts and G.wallEnts[i]
    if w then w.hp = hp end
  end
end

-- a wall tile as something to attack (the orders and combat code treat it as a
-- one-tile neutral building)
function ns.WallTarget(x, y)
  if not IsWall(x, y) then return nil end
  local i = idx(x, y)
  G.wallEnts = G.wallEnts or {}
  local w = G.wallEnts[i]
  if not w or w.dead then
    w = {wall = true, id = -i, kind = "unit-wall", k = WALLK, owner = 15, x = x + 0.5, y = y + 0.5,
         tx = x, ty = y, wx = x, wy = y, maxhp = WALL_HP}
    G.wallEnts[i] = w
  end
  w.hp = G.wallHP and G.wallHP[i] or WALL_HP
  return w
end

local function ChopTree(tx, ty, amount)
  local i = idx(tx, ty)
  G.wood[i] = (G.wood[i] or 100) - amount
  if G.wood[i] <= 0 then ClearTile(tx, ty, "tree") end
end

-- a ship bigger than one tile (tankers, transports) comes out with its whole
-- footprint in free water beside the building, never half on the shore
local function ExitBig(e, b, gx, gy)
  local s = USize(e)
  local x0, y0, x1, y1 = Rect(b)
  for r = 1, 8 do
    local bx, by, bd
    for y = y0 - s - r + 1, y1 + r do for x = x0 - s - r + 1, x1 + r do
      local apart = x + s - 1 < x0 or x > x1 or y + s - 1 < y0 or y > y1
      if apart and CanBeAt(e, x, y) then
        local cx, cy = x + s / 2, y + s / 2
        local d = gx and ((cx - gx) ^ 2 + (cy - gy) ^ 2) or ((cx - (x0 + x1 + 1) / 2) ^ 2 + (cy - (y1 + 1)) ^ 2)
        if not bd or d < bd then bx, by, bd = x, y, d end
      end
    end end
    if bx then
      e.x, e.y = bx + s / 2, by + s / 2
      e.stepping, e.otx = nil, nil
      if G.uocc then Claim(e, bx, by) else e.tx, e.ty = bx, by end
      e.hidden, e.inside = nil, nil
      return true
    end
  end
  return false
end

local function Unhide(e, near)
  if USize(e) > 1 and ExitBig(e, near) then return end
  local x0, y0, x1, y1 = Rect(near)
  local fx, fy = ns.FindFreeNear(floor((x0 + x1) / 2), y1 + 1, 8, e.k.layer)
  if fx then
    e.x, e.y = fx + 0.5, fy + 0.5
    e.stepping, e.otx = nil, nil
    if G.uocc then Claim(e, fx, fy) end      -- taken now, so the next one out goes elsewhere
  end
  e.hidden = nil
  e.inside = nil
end

local function Deliver(e)
  local pl = Player(e.owner)
  local amt = 100
  if e.carry == "wood" and Count(e.owner, ns.RACE[pl.race == 1 and 1 or 0].mill, true) > 0 then amt = 125 end
  if e.carry == "oil" and Count(e.owner, ns.RACE[pl.race == 1 and 1 or 0].refinery, true) > 0 then amt = 125 end
  pl[e.carry] = (pl[e.carry] or 0) + amt
  pl.harvested = (pl.harvested or 0) + amt
  pl["got_" .. e.carry] = (pl["got_" .. e.carry] or 0) + amt
  e.carry = nil
end

-- come out of a building on the side facing where the worker is heading
-- (Stratagus DropOutNearest), or anywhere free next to it
local function ExitToward(e, b, gx, gy)
  if USize(e) > 1 and ExitBig(e, b, gx, gy) then return end
  local x0, y0, x1, y1 = Rect(b)
  local layer = e.k.layer
  local m = G.uocc and G.uocc[layer]
  local bx, by, bd
  for y = y0 - 1, y1 + 1 do for x = x0 - 1, x1 + 1 do
    if (x < x0 or x > x1 or y < y0 or y > y1) and InBounds(x, y) and Passable(layer, x, y) and not (m and m[idx(x, y)]) then
      local d = gx and ((x + 0.5 - gx) ^ 2 + (y + 0.5 - gy) ^ 2) or 0
      if not bd or d < bd then bx, by, bd = x, y, d end
    end
  end end
  if bx then
    e.x, e.y = bx + 0.5, by + 0.5
    e.stepping, e.otx = nil, nil
    if m then Claim(e, bx, by) end           -- taken now, so the next one out goes elsewhere
    e.hidden, e.inside = nil, nil
  else
    Unhide(e, b)
  end
end
ns.TestUnhide = function(e, b, gx, gy) return ExitToward(e, b, gx, gy) end   -- tests

-- the trees other workers are chopping right now (one chop fells a tree, so a
-- second worker on it would lose its strokes when the first one finishes)
local function TakenTrees(except)
  local t = {}
  for _, u in pairs(G.units) do
    local o = u.order
    if u ~= except and not u.dead and o and o.type == "harvest" and o.chop and o.tx then t[idx(o.tx, o.ty)] = true end
  end
  return t
end

-- Warcraft II timings (Wargus CanGatherResources, Stratagus action_resource):
-- wood: resource-step wood every wait-at-resource cycles until the load is full
-- gold/oil: wait-at-resource cycles inside the mine or platform
-- depot: the worker goes inside for wait-at-depot cycles, then comes back out
local function ChopTime(e)
  local g = e.k.gatherBy.wood
  if not g or not g.wait then return 8 end
  local cap, step = g.cap or 100, g.step or g.cap or 100
  return math.ceil(cap / step) * g.wait * CYCLE
end
ns.ChopTime = ChopTime

local function DoHarvest(e, o, dt)
  local res = o.res
  if e.depotT then
    local d = e.inside
    if not d or d.dead then e.depotT = nil; e.hidden, e.inside = nil, nil; ns.Kill(e, true); return end
    e.depotT = e.depotT - dt
    if e.depotT <= 0 then
      e.depotT = nil
      local gx, gy
      if res == "wood" then
        if o.tx then gx, gy = o.tx + 0.5, o.ty + 0.5 end
      elseif o.src and not o.src.dead then gx, gy = o.src.x, o.src.y end
      ExitToward(e, d, gx, gy)
    end
    return
  end
  if e.carry then
    local d = ns.NearestDepot(e, e.carry)
    if not d then ns.Msg(e.owner, "Nowhere to return " .. e.carry .. ". Build a depot."); e.order = nil; return end
    local x0, y0, x1, y1 = Rect(d)
    if GoTo(e, dt, x0, y0, x1, y1, 1) then
      local g = e.k.gatherBy[e.carry]
      Deliver(e)
      e.path = nil
      local w = g and g.depot or 150
      if w > 0 then
        e.hidden, e.inside, e.depotT = true, d, w * CYCLE
      elseif o.res == "gold" or o.res == "oil" then e.stayT = 0.5 end
    end
    return
  end
  if res == "wood" then
    if not o.tx or not InBounds(o.tx, o.ty) or G.terr[idx(o.tx, o.ty)] ~= "F" then
      local nx, ny = NearestForest(o.tx or floor(e.x), o.ty or floor(e.y), 14)
      if not nx then e.order = nil; return end
      o.tx, o.ty, o.chop = nx, ny, nil
    end
    if o.chop then
      o.chop = o.chop - dt
      if not (e.attackAnim and e.attackAnim > 0) then
        e.attackAnim, e.attackDur = 0.6, 0.6
        Event("chop", e)
      end
      if o.chop <= 0 then
        o.chop = nil
        e.carry = "wood"
        ChopTree(o.tx, o.ty, 100)
      end
      return
    end
    if GoTo(e, dt, o.tx, o.ty, o.tx, o.ty, 1) then
      local taken = TakenTrees(e)
      if taken[idx(o.tx, o.ty)] then
        -- someone's already on this tree: a free one close by
        local nx, ny = NearestForest(floor(e.x), floor(e.y), 4, nil, nil, taken)
        if nx then o.tx, o.ty, e.path = nx, ny, nil; return end
      end
      o.chop = ChopTime(e)
      Face(e, o.tx + 0.5 - e.x, o.ty + 0.5 - e.y)
    elseif (e.stuck or 0) > 3 or (e.blocks or 0) > 6 then
      -- can't get to this tree (every re-route clears "stuck", so a queue of
      -- workers at one tree shows up as "blocks"): try another one nearby
      local ax, ay = o.tx, o.ty
      o.tx, o.ty, e.stuck, e.blocks = nil, nil, 0, 0
      local nx, ny = NearestForest(floor(e.x), floor(e.y), 14, ax, ay, TakenTrees(e))
      if not nx then nx, ny = NearestForest(floor(e.x), floor(e.y), 14) end
      if nx then o.tx, o.ty = nx, ny else e.order = nil end
    end
    return
  end
  -- gold mine / oil platform: go inside for a while
  local src = o.src
  if not src or src.dead then
    if e.hidden then e.hidden = nil end
    -- look for another source of the same kind
    local best, bd
    for _, u in pairs(G.units) do
      if not u.dead and ((res == "gold" and u.k.mine) or (res == "oil" and u.k.platform and u.owner == e.owner and not u.building)) then
        local d = Dist(e, u)
        if not bd or d < bd then best, bd = u, d end
      end
    end
    if best and bd < 30 then o.src = best else e.order = nil end
    return
  end
  if e.hidden then
    e.mineT = e.mineT - dt
    if e.mineT <= 0 then
      local key = res == "gold" and "gold" or "oil"
      src[key] = (src[key] or 0) - 100
      e.carry = res
      Unhide(e, src)
      src.busy = max(0, (src.busy or 1) - 1)
      if (src[key] or 0) <= 0 then
        ns.Msg(e.owner, (res == "gold" and "Gold mine" or "Oil well") .. " depleted.")
        ns.Kill(src)
      end
    end
    return
  end
  local x0, y0, x1, y1 = Rect(src)
  if GoTo(e, dt, x0, y0, x1, y1, 1) then
    e.hidden, e.inside = true, src
    local g = e.k.gatherBy[res]
    e.mineT = (g and g.wait or 150) * CYCLE
    src.busy = (src.busy or 0) + 1
  end
end

---------------------------------------------------------------------------
-- building placement
---------------------------------------------------------------------------
-- (size: a unit bigger than one tile needs its whole footprint free, ships
-- especially: a 2x2 hull on the first free water tile could lie half ashore)
function ns.FindFreeNear(x, y, rad, layer, size)
  layer = layer or "land"
  size = size or 1
  local taken = {}
  local m = G.uocc and G.uocc[layer]
  if m then
    for i in pairs(m) do taken[i - 1] = true end
  else
    for _, u in pairs(G.units) do
      if not u.dead and not u.k.building and not u.hidden and u.k.layer == layer then
        taken[floor(u.y) * G.w + floor(u.x)] = true
      end
    end
  end
  for r = 0, rad do
    for dy = -r, r do for dx = -r, r do
      if max(abs(dx), abs(dy)) == r then
        local ok = true
        for sy = 0, size - 1 do for sx = 0, size - 1 do
          local xx, yy = x + dx + sx, y + dy + sy
          if not Passable(layer, xx, yy) or taken[yy * G.w + xx] then ok = false end
        end end
        if ok then return x + dx, y + dy end
      end
    end end
  end
end

local function RuleDistanceOK(kind, tx, ty, rule)
  local s = T[kind].size
  for _, u in pairs(G.units) do
    if not u.dead and u.kind == rule.Type then
      local us = u.k.size
      local dx = max(0, u.tx - (tx + s - 1), tx - (u.tx + us - 1))
      local dy = max(0, u.ty - (ty + s - 1), ty - (u.ty + us - 1))
      local d = max(dx, dy)
      if rule.DistanceType == ">" and d <= rule.Distance - 1 then return false end
      if rule.DistanceType == "<" and d >= rule.Distance then return false end
    end
  end
  return true
end

-- returns ok, ontopUnit
-- (unitsOK: don't count units standing on the site, only the ground and buildings)
function ns.CanPlace(kind, tx, ty, ignore, unitsOK)
  local k = T[kind]
  if not k then return false end
  local s = k.size
  -- oil platforms go exactly on an oil patch
  if k.platform then
    for _, u in pairs(G.units) do
      if not u.dead and u.k.oilpatch and u.tx == tx and u.ty == ty then return true, u end
    end
    return false
  end
  -- shore buildings (shipyard, foundry, refinery) stand in the water, as in
  -- WC2: every tile water, at least one of them the shoreline (Stratagus:
  -- land tiles are off limits, HasAtLeastOneCoastTile)
  local coast = false
  for dy = 0, s - 1 do for dx = 0, s - 1 do
    local x, y = tx + dx, ty + dy
    if not InBounds(x, y) then return false end
    local i = idx(x, y)
    local t = G.terr[i]
    if G.occ[i] then return false end
    if k.layer == "sea" then
      if t ~= "W" then return false end
    elseif k.shorebuilding then
      if t ~= "W" then return false end
      if not coast then
        for ny = y - 1, y + 1 do for nx = x - 1, x + 1 do
          if InBounds(nx, ny) and G.terr[idx(nx, ny)] ~= "W" then coast = true end
        end end
      end
    elseif t ~= "L" then
      return false
    end
  end end
  if k.shorebuilding and not coast then return false end
  if k.shorebuilding then
    -- no ship parked in the way
    for _, u in pairs(G.units) do
      if not u.dead and not u.hidden and u ~= ignore and u.k.layer == "sea" and not u.k.building then
        local ux, uy = floor(u.x), floor(u.y)
        local us = u.k.size or 1
        if ux < tx + s and ux + us > tx and uy < ty + s and uy + us > ty then return false end
      end
    end
  end
  for _, u in pairs(G.units) do
    if not unitsOK and not u.dead and not u.k.building and not u.hidden and u ~= ignore and u.k.layer == "land" then
      local ux, uy = floor(u.x), floor(u.y)
      if ux >= tx and ux < tx + s and uy >= ty and uy < ty + s then return false end
    end
  end
  for _, rule in ipairs(k.rules or {}) do
    if type(rule) == "table" then
      for i = 1, #rule, 2 do
        if rule[i] == "distance" and type(rule[i + 1]) == "table" then
          if not RuleDistanceOK(kind, tx, ty, rule[i + 1]) then return false end
        end
      end
    end
  end
  return true
end

function ns.FindBuildSpot(kind, cx, cy, rmin, rmax, owner)
  local k = T[kind]
  local s = k.size
  if k.platform then
    local best, bd
    for _, u in pairs(G.units) do
      if not u.dead and u.k.oilpatch then
        local d = abs(u.tx - cx) + abs(u.ty - cy)
        if not bd or d < bd then best, bd = u, d end
      end
    end
    if best then return best.tx, best.ty end
    return nil
  end
  -- sites already promised to a builder on its way count as taken, gap and
  -- all (otherwise two buildings picked a moment apart end up wall to wall
  -- and can shut a gold mine off from its hall)
  local planned = {}
  for _, u in pairs(G.units) do
    local o = u.order
    if not u.dead and o and o.type == "build" and o.tx and T[o.kind] and not T[o.kind].platform then
      local ps = T[o.kind].size or 1
      planned[#planned + 1] = {o.tx, o.ty, o.tx + ps - 1, o.ty + ps - 1}
    end
  end
  -- the ring of tiles round the footprint: if what can be walked on there
  -- comes in more than one piece, the building would close a way through
  -- (between a forest and a gold mine, say) - Stratagus's AiCheckSurrounding
  local function closesWay(tx, ty)
    local ring = {}
    for x = tx - 1, tx + s do ring[#ring + 1] = {x, ty - 1} end
    for y = ty, ty + s do ring[#ring + 1] = {tx + s, y} end
    for x = tx + s - 1, tx - 1, -1 do ring[#ring + 1] = {x, ty + s} end
    for y = ty + s - 1, ty, -1 do ring[#ring + 1] = {tx - 1, y} end
    local free = {}
    for i, q in ipairs(ring) do
      local x, y = q[1], q[2]
      local t = InBounds(x, y) and G.terr[idx(x, y)]
      free[i] = (t == "L" or t == "C") and not G.occ[idx(x, y)]
    end
    local runs = 0
    for i = 1, #ring do
      if not free[i] and free[i == 1 and #ring or i - 1] then runs = runs + 1 end
    end
    return runs > 1
  end
  local mines = {}
  for _, u in pairs(G.units) do if not u.dead and u.k.mine then mines[#mines + 1] = u end end
  local function nearMine(tx, ty)
    for _, m in ipairs(mines) do
      local ms = USize(m)
      if tx - 6 <= m.tx + ms - 1 and tx + s + 5 >= m.tx and ty - 6 <= m.ty + ms - 1 and ty + s + 5 >= m.ty then return true end
    end
  end
  for pass = 1, 2 do
  for r = rmin, rmax do
    for dy = -r, r do for dx = -r, r do
      if max(abs(dx), abs(dy)) == r then
        local tx, ty = cx + dx, cy + dy
        if ns.CanPlace(kind, tx, ty) then
          local ok = true
          -- (with nowhere better, a squeeze is allowed, but never by a gold mine)
          if not k.shorebuilding and (pass == 1 or nearMine(tx, ty)) and closesWay(tx, ty) then ok = false end
          if ok and not k.shorebuilding then
            for yy = ty - 1, ty + s do
              for xx = tx - 1, tx + s do
                if InBounds(xx, yy) and G.occ[idx(xx, yy)] then ok = false end
              end
            end
            for _, q in ipairs(planned) do
              if ok and tx - 1 <= q[3] and tx + s >= q[1] and ty - 1 <= q[4] and ty + s >= q[2] then ok = false end
            end
          end
          if ok then return tx, ty end
        end
      end
    end end
  end
  end
end

---------------------------------------------------------------------------
-- production & research
---------------------------------------------------------------------------
local function CostOf(name)
  if T[name] then return T[name] end
  return R.upgrades[name] or {}
end
ns.CostOf = CostOf

function ns.Train(b, kind)
  local p = b.owner
  local pl = Player(p)
  Allowed(p, kind)   -- fills in pl.converts for older saves
  if pl.converts and pl.converts[kind] then kind = pl.converts[kind] end   -- asked for a Knight after Paladins: a Paladin
  local k = T[kind]
  if b.building or b.dead then return false, "Not finished yet." end
  if b.upgrading then return false, "Busy upgrading." end
  if #b.queue >= 5 then return false, "Queue is full." end
  if not Allowed(p, kind) then return false, "Not available in this mission." end
  if not ns.MeetsDeps(p, kind) then return false, "Requires " .. (ns.MissingDeps(p, kind) or "more buildings") .. "." end
  local short = ShortOf(p, k)
  if short then return false, short end
  if pl.used + (k.demand or 1) > pl.supply then return false, "Not enough food. Build more farms." end
  Pay(p, k)
  tinsert(b.queue, {kind=kind, t=0, total=(k.time or 60) * TIME_SCALE})
  ns.RecalcSupply()
  return true
end

function ns.Research(b, upg)
  local u = R.upgrades[upg]
  local p = b.owner
  if not u then return false, "Unknown research." end
  if b.building or #b.queue > 0 then return false, "Busy." end
  if HasUpgrade(p, upg) then return false, "Already researched." end
  for _, o in pairs(G.units) do
    if o.owner == p and not o.dead and o.queue[1] and o.queue[1].research == upg then return false, "Already being researched." end
  end
  if not Allowed(p, upg) then return false, "Not available in this mission." end
  if not ns.MeetsDeps(p, upg) then return false, "Requires " .. (ns.MissingDeps(p, upg) or "more buildings") .. "." end
  local short = ShortOf(p, u)
  if short then return false, short end
  Pay(p, u)
  tinsert(b.queue, {research=upg, t=0, total=max(1, (u.time or 100) * TIME_SCALE)})
  return true
end

function ns.UpgradeTo(b, kind)
  local k = T[kind]
  local p = b.owner
  if b.building or #b.queue > 0 then return false, "Busy." end
  if not Allowed(p, kind) then return false, "Not available in this mission." end
  if not ns.MeetsDeps(p, kind) then return false, "Requires " .. (ns.MissingDeps(p, kind) or "more buildings") .. "." end
  local short = ShortOf(p, k)
  if short then return false, short end
  Pay(p, k)
  tinsert(b.queue, {upgradeTo=kind, t=0, total=(k.time or 200) * TIME_SCALE})
  b.upgrading = true
  return true
end

function ns.CancelQueue(b)
  local q = tremove(b.queue)
  if not q then return end
  Pay(b.owner, CostOf(q.kind or q.research or q.upgradeTo), -1)
  if q.upgradeTo then b.upgrading = nil end
  ns.RecalcSupply()
end
ns.CancelTrain = ns.CancelQueue

function ns.CancelBuild(b)
  if not b.building then return end
  Pay(b.owner, b.k, -1)
  if b.builder and not b.builder.dead then local w = b.builder; Unhide(w, b); w.order = nil end
  b.builder = nil
  ns.Kill(b, true)
  G.units[b.id] = nil
end

local function FinishQueue(e, q)
  local p = e.owner
  if q.kind then
    local k = T[q.kind]
    local x0, y0, x1, y1 = Rect(e)
    local fx, fy = ns.FindFreeNear(floor((x0 + x1) / 2), y1 + 1, 10, k.layer, k.size)
    if not fx then return false end
    local u = ns.Spawn(q.kind, p, fx, fy, true)
    ns.RecalcSupply()
    if u then
      local pl = Player(p)
      pl.unitsMade = (pl.unitsMade or 0) + 1
      pl.score = (pl.score or 0) + (u.k.points or 0)
      Event("ready", u)
      if e.rally then ns.SmartOrder(u, e.rally[1], e.rally[2]) end
    end
    return true
  elseif q.research then
    ApplyUpgrade(p, q.research)
    ns.Msg(p, "Research complete.")
    return true
  elseif q.upgradeTo then
    ns.Transform(e, q.upgradeTo, true)
    e.upgrading = nil
    ns.RecalcSupply()
    ns.Msg(p, T[q.upgradeTo].name .. " complete.")
    Event("built", e)
    return true
  end
  return true
end

---------------------------------------------------------------------------
-- worker build / repair / transport orders
---------------------------------------------------------------------------
-- our idle units standing on a building site step off it (to the nearest free
-- tile outside), as Stratagus' builders wait for the way to clear
local function ClearSite(builder, tx, ty, s)
  for _, u in pairs(G.units) do
    if not u.dead and not u.hidden and u ~= builder and u.owner == builder.owner and not u.k.building
       and u.k.layer == "land" and (not u.order or u.order.nudge) and not u.stepping then
      local ux, uy = floor(u.x), floor(u.y)
      if ux >= tx and ux < tx + s and uy >= ty and uy < ty + s then
        local best, bd
        for y = ty - 2, ty + s + 1 do for x = tx - 2, tx + s + 1 do
          local out = x < tx or x >= tx + s or y < ty or y >= ty + s
          if out and CanBeAt(u, x, y) then
            local d = (x - ux) ^ 2 + (y - uy) ^ 2
            if not bd or d < bd then best, bd = {x, y}, d end
          end
        end end
        if best then u.order = {type = "move", tx = best[1], ty = best[2], nudge = true}; u.path = nil; u.repath = 0 end
      end
    end
  end
end

local function DoBuild(e, o, dt)
  local k = T[o.kind]
  local s = k.size
  local pl = Player(e.owner)
  local layer = e.k.layer
  -- tankers build from the water next to the patch; workers walk next to the site
  if GoTo(e, dt, o.tx, o.ty, o.tx + s - 1, o.ty + s - 1, 1) then
    local ok = ns.CanPlace(o.kind, o.tx, o.ty, e)
    if not ok and layer == "land" and ns.CanPlace(o.kind, o.tx, o.ty, e, true) then
      -- only units in the way: ours are asked to move; wait a few seconds for them
      o.waitT = (o.waitT or 0) + dt
      if o.waitT < 6 then ClearSite(e, o.tx, o.ty, s); return end
    end
    if not ok then ns.Msg(e.owner, "Can't build there."); e.order = nil; Event("error", e); return end
    local short = ShortOf(e.owner, k)
    if short then ns.Msg(e.owner, short); e.order = nil; return end
    Pay(e.owner, k)
    local b = ns.Spawn(o.kind, e.owner, o.tx, o.ty, false)
    b.builder = e
    if layer == "land" then e.hidden = true; e.inside = b end
    e.order = {type="building", site=b}
    Event("place", b)
  elseif (e.stuck or 0) > 4 then
    ns.Msg(e.owner, "Can't reach the building site.")
    e.order = nil
  end
end

local function DoRepair(e, o, dt)
  local t = o.target
  if t.dead or t.hp >= t.maxhp or t.owner ~= e.owner then e.order = nil; return end
  local x0, y0, x1, y1 = Rect(t)
  if GoTo(e, dt, x0, y0, x1, y1, 1) then
    o.acc = (o.acc or 0) + dt
    if not (e.attackAnim and e.attackAnim > 0) then e.attackAnim, e.attackDur = 0.6, 0.6 end
    if o.acc >= 0.5 then
      o.acc = 0
      local pl = Player(e.owner)
      local hp = (t.k.repairhp or 4) * 2
      local cg, cw = 1, 1
      if pl.gold < cg or pl.wood < cw then ns.Msg(e.owner, "Not enough resources to repair."); e.order = nil; return end
      pl.gold, pl.wood = pl.gold - cg, pl.wood - cw
      t.hp = min(t.maxhp, t.hp + hp)
    end
  end
end

-- a beach for a transport: a land tile near (ux, uy) with room beside it in
-- the water for the whole ship (transports are 2x2, so a strip of water one
-- tile wide along a ragged shore isn't enough), nearest the spot asked for
-- every spot (top-left tile) the ship can sail to from where it is now, so a
-- beach on a pond or a cut-off inlet isn't chosen
local function SeaReach(tr)
  local layer, s = tr.k.layer, USize(tr)
  local W = G.w
  local sx, sy = tr.tx or floor(tr.x), tr.ty or floor(tr.y)
  local seen = {[sy * W + sx] = true}
  local q, qi = {sy * W + sx}, 1
  while q[qi] do
    local n = q[qi]; qi = qi + 1
    local x, y = n % W, floor(n / W)
    for d = 1, 8 do
      local nx, ny = x + DIRS[d][1], y + DIRS[d][2]
      local m = ny * W + nx
      if not seen[m] and nx >= 0 and ny >= 0 and FootOK(layer, nx, ny, s) then
        seen[m] = true
        q[#q + 1] = m
      end
    end
  end
  return seen
end

-- (avoid: beaches already tried and found jammed, {{x, y}, ...}: land somewhere
-- else along that coast)
function ns.ShoreSpot(tr, ux, uy, avoid)
  local layer, s = tr.k.layer, USize(tr)
  local reach = SeaReach(tr)
  local W, H = G.w, G.h
  local function shipFits(lx, ly)
    -- any ship position whose footprint touches this tile
    for sy = ly - s, ly + 1 do
      for sx = lx - s, lx + 1 do
        if sx >= 0 and sy >= 0 and reach[sy * W + sx] then return true end
      end
    end
  end
  -- the land the click is on, walking out from it (a beach on some other
  -- island that merely happens to be close is no use to troops sent here);
  -- no distance limit, so a click deep inland still lands them on its coast
  local land = {}
  if Passable("land", ux, uy) then
    land[uy * W + ux] = true
    local q, qi = {uy * W + ux}, 1
    while q[qi] do
      local n = q[qi]; qi = qi + 1
      local x, y = n % W, floor(n / W)
      for d = 1, 8 do
        local nx, ny = x + DIRS[d][1], y + DIRS[d][2]
        local m = ny * W + nx
        if not land[m] and nx >= 0 and ny >= 0 and nx < W and ny < H and Passable("land", nx, ny)
           and (DIRS[d][1] == 0 or DIRS[d][2] == 0 or (Passable("land", nx, y) and Passable("land", x, ny))) then
          land[m] = true
          q[#q + 1] = m
        end
      end
    end
  end
  local best, bd, bx, by
  local function consider(lx, ly)
    local d = max(abs(lx - ux), abs(ly - uy))
    if avoid then
      for _, a in ipairs(avoid) do if max(abs(lx - a[1]), abs(ly - a[2])) <= 2 then return end end
    end
    if (not bd or d < bd) and shipFits(lx, ly) then bd, bx, by = d, lx, ly end
  end
  if next(land) then
    for n in pairs(land) do consider(n % W, floor(n / W)) end
  end
  if not bx then
    -- clicked water or a spot with no reachable coast: the nearest beach
    for ly = max(0, uy - 14), min(H - 1, uy + 14) do
      for lx = max(0, ux - 14), min(W - 1, ux + 14) do
        if Passable("land", lx, ly) then consider(lx, ly) end
      end
    end
  end
  return bx, by
end

-- has the ship pulled in beside this beach tile?
local function AtBeach(tr, bx, by)
  local x0, y0, x1, y1 = Rect(tr)
  return not tr.stepping and max(0, bx - x1, x0 - bx) <= 1 and max(0, by - y1, y0 - by) <= 1
end

-- send the transport to a unit that wants to board (Stratagus has the
-- transport follow it), and the unit to the beach where they'll meet
function ns.BoardTransport(u, tr)
  local o = tr.order
  local bx, by
  if o and o.type == "shore" and max(abs(o.bx - floor(u.x)), abs(o.by - floor(u.y))) <= 6 then
    -- already coming in to a beach near this unit (a group was sent aboard):
    -- meet it there rather than turning the ship around for every soldier
    bx, by = o.bx, o.by
  else
    bx, by = ns.ShoreSpot(tr, floor(u.x), floor(u.y))
    if bx and not AtBeach(tr, bx, by) then
      ns.Order(tr, {type = "shore", bx = bx, by = by})
    end
  end
  return ns.Order(u, {type = "board", transport = tr, bx = bx, by = by})
end

local function DoShore(e, o, dt)
  if GoTo(e, dt, o.bx, o.by, o.bx, o.by, 1) or AtBeach(e, o.bx, o.by) or (e.stuck or 0) > 6 then
    e.order = nil
  end
end

-- the nearest free tile on the line through gx, gy that runs across the
-- unit's approach (a row if it came from above or below, else a column),
-- filling outwards from the spot without jumping over trees or rock
function ns.LineSpot(e, gx, gy)
  local layer = e.k.layer
  local m = G.uocc and G.uocc[layer]
  local function free(x, y)
    if not Passable(layer, x, y) then return false end
    if m and m[idx(x, y)] and m[idx(x, y)] ~= e then return nil end
    return true
  end
  local horiz = abs(e.y - (gy + 0.5)) >= abs(e.x - (gx + 0.5))
  local first = horiz and ((e.x < gx + 0.5) and -1 or 1) or ((e.y < gy + 0.5) and -1 or 1)
  local open = {[first] = true, [-first] = true}
  for k = 1, 8 do
    for _, sg in ipairs({first, -first}) do
      if open[sg] then
        local x, y = horiz and gx + sg * k or gx, horiz and gy or gy + sg * k
        local f = free(x, y)
        if f then return x, y end
        if f == false then open[sg] = false end      -- terrain ends the line this way
      end
    end
  end
end

Unload = function(t, x, y)
  if not t.cargo then return 0 end
  local n = 0
  for i = #t.cargo, 1, -1 do
    local u = t.cargo[i]
    local fx, fy = ns.FindFreeNear(x or floor(t.x), y or floor(t.y), 3, "land")
    if fx then
      u.x, u.y = fx + 0.5, fy + 0.5
      u.stepping, u.otx, u.path, u.order = nil, nil, nil, nil
      if G.uocc then Claim(u, fx, fy) end      -- its tile now: the next one ashore goes beside it
      u.hidden, u.inside = nil, nil
      tremove(t.cargo, i)
      n = n + 1
    end
  end
  return n
end

local function DoBoard(e, o, dt)
  local t = o.transport
  if t.dead or not t.k.transporter then e.order = nil; return end
  t.cargo = t.cargo or {}
  if #t.cargo >= (t.k.capacity or 6) then ns.Msg(e.owner, "Transport is full."); e.order = nil; return end
  if not e.stepping and Dist(e, t) <= 1 then
    e.hidden, e.inside = true, t
    e.order = nil
    e.path = nil
    tinsert(t.cargo, e)
    return
  end
  o.waitT = (o.waitT or 0) + dt
  if o.waitT > 120 then e.order = nil; return end
  local shipBusy = t.order and t.order.type == "shore"
  if o.bx and shipBusy then
    -- head for the beach and wait there for the ship to come in
    if max(abs(floor(e.x) - o.bx), abs(floor(e.y) - o.by)) > 1 or e.stepping then
      GoTo(e, dt, o.bx, o.by, o.bx, o.by, 1)
    end
    return
  end
  -- the ship is in (or wasn't sent anywhere): walk up to it
  local x0, y0, x1, y1 = Rect(t)
  GoTo(e, dt, x0, y0, x1, y1, 1)
  if (e.stuck or 0) > 6 and not o.called then
    -- can't reach it from here: call it to the nearest beach once more
    o.called, e.stuck = true, 0
    local bx, by = ns.ShoreSpot(t, floor(e.x), floor(e.y))
    if bx then o.bx, o.by = bx, by; ns.Order(t, {type = "shore", bx = bx, by = by}) end
  elseif (e.stuck or 0) > 12 then
    e.order = nil
  end
end

local function DoUnload(e, o, dt)
  if not e.cargo or #e.cargo == 0 then e.order = nil; return end
  -- sail in beside the beach nearest the spot that was clicked
  if not o.bx then
    local bx, by = ns.ShoreSpot(e, o.tx, o.ty, o.avoid)
    if not bx and o.avoid then bx, by = ns.ShoreSpot(e, o.tx, o.ty) end
    if not bx then e.order = nil; return end
    o.bx, o.by = bx, by
  end
  if AtBeach(e, o.bx, o.by) then
    Unload(e, o.bx, o.by)
    e.order = nil
    return
  end
  GoTo(e, dt, o.bx, o.by, o.bx, o.by, 1)
  -- (a ship held up by another one finds a route each time and so never
  -- counts as "stuck": its "blocks" climb instead, as with two transports
  -- sent to one beach)
  if (e.stuck or 0) > 6 or (e.blocks or 0) > 10 then
    -- held up: if the ship is already beside land near the spot that was
    -- clicked, put them ashore here (never on some other island on the way)
    e.stuck, e.blocks = 0, 0
    local x0, y0, x1, y1 = Rect(e)
    for y = y0 - 1, y1 + 1 do for x = x0 - 1, x1 + 1 do
      if Passable("land", x, y) and max(abs(x - o.bx), abs(y - o.by)) <= 3 then
        Unload(e, x, y); e.order = nil; return
      end
    end end
    o.avoid = o.avoid or {}                 -- try another beach next time round
    o.avoid[#o.avoid + 1] = {o.bx, o.by}
    o.bx = nil
    o.tries = (o.tries or 0) + 1
    if o.tries > 3 then e.order = nil; ns.Msg(e.owner, "The transport can't reach that shore.") end
  end
end
ns.Unload = Unload

---------------------------------------------------------------------------
-- spells (WC2 spell effects)
---------------------------------------------------------------------------
local SPELL_DEFAULT = {
  ["spell-blizzard"] = {manacost=25, range=12, target="position"},
  ["spell-death-and-decay"] = {manacost=25, range=12, target="position"},
  ["spell-raise-dead"] = {manacost=50, range=6, target="position"},
}
function ns.SpellInfo(name)
  local s = R.spells[name] or {}
  local d = SPELL_DEFAULT[name] or {}
  local range = tonumber(s.range) or d.range or 8
  if s.range == "infinite" then range = 999 end
  return {name=name, mana=tonumber(s.manacost) or d.manacost or 50, range=range, target=s.target or d.target or "unit",
          upgrade=s.depend_upgrade, label=(s.showname or name:gsub("^spell%-", ""):gsub("%-", " "))}
end

local function SpellAllowed(e, name)
  local info = ns.SpellInfo(name)
  if info.upgrade and not HasUpgrade(e.owner, info.upgrade) then return false, "Not researched yet." end
  return true
end
ns.SpellAllowed = SpellAllowed

local function AreaUnits(x, y, r, fn)
  for _, u in pairs(G.units) do
    if not u.dead and not u.hidden and abs(u.x - x) <= r + 0.5 and abs(u.y - y) <= r + 0.5 then fn(u) end
  end
end

SPELL = {}
SPELL["spell-fireball"] = function(e, t, x, y)
  FireMissile(e, "missile-fireball", x, y, nil, 20, 0, {splash=1, impactDmg=true})
end
SPELL["spell-death-coil"] = function(e, t, x, y)
  FireMissile(e, "missile-death-coil", x, y, nil, 0, 0, {deathcoil=true})
end
SPELL["spell-slow"] = function(e, t) t.slow = 30; t.haste = nil end
SPELL["spell-haste"] = function(e, t) t.haste = 30; t.slow = nil end
SPELL["spell-bloodlust"] = function(e, t) t.bloodlust = 30 end
SPELL["spell-bloodlust-double-head"] = SPELL["spell-bloodlust"]
SPELL["spell-invisibility"] = function(e, t) t.invisible = 60 end
SPELL["spell-unholy-armor"] = function(e, t) t.unholy = 15; t.hp = max(1, floor(t.hp / 2)) end
SPELL["spell-flame-shield"] = function(e, t) t.flameshield = 20 end
SPELL["spell-healing"] = function(e, t)
  local need = t.maxhp - t.hp
  local can = floor((e.mana or 0) / 6) + 1  -- 6 mana per hit point (first point paid by the cast)
  local heal = min(need, can)
  e.mana = max(0, (e.mana or 0) - (heal - 1) * 6)
  t.hp = t.hp + heal
end
SPELL["spell-exorcism"] = function(e, t)
  local dmg = min(t.hp, floor((e.mana or 0) / 4) + 1)
  e.mana = max(0, (e.mana or 0) - (dmg - 1) * 4)
  Damage(e, t, 0, dmg)
end
SPELL["spell-holy-vision"] = function(e, t, x, y)
  tinsert(G.revealers, {x=x, y=y, r=3, t=10})
end
SPELL["spell-eye-of-vision"] = function(e, t, x, y)
  local u = ns.Spawn("unit-eye-of-vision", e.owner, floor(x), floor(y), true)
  if u then u.life = 60 end
end
SPELL["spell-eye-of-vision-double-head"] = SPELL["spell-eye-of-vision"]
SPELL["spell-polymorph"] = function(e, t)
  if t.k.building then return end
  ns.Transform(t, "unit-critter")
  t.owner = 15
  t.order = nil
end
SPELL["spell-blizzard"] = function(e, t, x, y)
  tinsert(G.areas, {kind="blizzard", src=e, x=x, y=y, r=2, t=6, tick=0, dmg=10, mis="missile-blizzard"})
end
SPELL["spell-death-and-decay"] = function(e, t, x, y)
  tinsert(G.areas, {kind="decay", src=e, x=x, y=y, r=2, t=6, tick=0, dmg=10, mis="missile-death-and-decay"})
end
SPELL["spell-whirlwind"] = function(e, t, x, y)
  tinsert(G.areas, {kind="whirlwind", src=e, x=x, y=y, r=1, t=20, tick=0, dmg=12, mis="missile-whirlwind", wander=true})
end
SPELL["spell-runes"] = function(e, t, x, y)
  for _, d in ipairs({{0, 0}, {1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
    tinsert(G.runes, {src=e, owner=e.owner, x=floor(x) + d[1], y=floor(y) + d[2], t=60})
  end
end
SPELL["spell-runes-double-head"] = SPELL["spell-runes"]
SPELL["spell-raise-dead"] = function(e, t, x, y)
  local n = 0
  for i = #G.corpses, 1, -1 do
    local c = G.corpses[i]
    if abs(c.x - x) <= 2 and abs(c.y - y) <= 2 and n < 2 then
      ns.Spawn("unit-skeleton", e.owner, floor(c.x), floor(c.y), true)
      tremove(G.corpses, i)
      local body = c.id and G.units[c.id]
      if body and body.corpse then G.units[c.id] = nil end
      n = n + 1
    end
  end
  if n == 0 then e.mana = e.mana + 50; ns.Msg(e.owner, "No corpses nearby.") end
end
-- demolition squads / goblin sappers: Stratagus Spell_Demolish with Wargus
-- "range 3, damage 400": walls, rock and trees within a circle of radius 3
-- are cleared; every unit that isn't flying within 3 tiles takes 400 damage
-- (no armor), the sapper itself included
local DEMOLISH_RANGE, DEMOLISH_DAMAGE = 3, 400
SPELL["spell-suicide-bomber"] = function(e, t, x, y)
  if e.dead then return end
  local gx, gy = floor(e.x), floor(e.y)
  local r = DEMOLISH_RANGE
  for yy = gy - r, gy + r do
    for xx = gx - r, gx + r do
      if InBounds(xx, yy) and (xx - gx) ^ 2 + (yy - gy) ^ 2 <= r * r then
        local tt = G.terr[idx(xx, yy)]
        if tt == "F" then ClearTile(xx, yy, "tree") elseif tt == "R" then ClearTile(xx, yy, "rock")
        elseif tt == "X" then ClearTile(xx, yy, "wall") end
      end
    end
  end
  local hit = {}
  for _, u in pairs(G.units) do
    if u ~= e and not u.dead and not u.hidden and not u.k.indestructible and u.k.layer ~= "air"
       and DistPoint(u, gx, gy) <= r then
      hit[#hit + 1] = u
    end
  end
  for _, u in ipairs(hit) do ns.HitUnit(e, u, DEMOLISH_DAMAGE) end
  ImpactEffect("missile-explosion", e.x, e.y)
  ns.Kill(e)
end

local function DoCast(e, o, dt)
  local info = ns.SpellInfo(o.spell)
  local t = o.target
  if t and (t.dead or t.hidden) then e.order = nil; return end
  local x, y = o.x, o.y
  if t then x, y = t.x, t.y end
  local d = t and Dist(e, t) or max(abs(floor(e.x) - floor(x)), abs(floor(e.y) - floor(y)))
  if info.target == "self" then d = 0 end
  if d > info.range then
    if t then local x0, y0, x1, y1 = Rect(t); GoTo(e, dt, x0, y0, x1, y1, info.range)
    else GoTo(e, dt, floor(x), floor(y), floor(x), floor(y), info.range) end
    if (e.stuck or 0) > 4 then e.order = nil end
    return
  end
  e.path = nil
  if (e.mana or 0) < info.mana then ns.Msg(e.owner, "Not enough mana."); e.order = nil; return end
  local ok, why = SpellAllowed(e, o.spell)
  if not ok then ns.Msg(e.owner, why); e.order = nil; return end
  e.order = nil
  if (info.mana or 0) > 0 then e.mana = (e.mana or 0) - info.mana end
  Face(e, x - e.x, y - e.y)
  e.attackAnim, e.attackDur = 0.5, 0.5
  local fn = SPELL[o.spell]
  if fn then fn(e, t, x, y) end
  if info.target ~= "self" then ImpactEffect("missile-normal-spell", x, y) end
  Event("spell", e, o.spell)
end

function ns.Cast(e, spell, target, x, y)
  local info = ns.SpellInfo(spell)
  local ok, why = SpellAllowed(e, spell)
  if not ok then return false, why end
  if (e.mana or 0) < info.mana then return false, "Not enough mana." end
  if info.target == "unit" and not target then return false, "Pick a unit." end
  ns.Order(e, {type="cast", spell=spell, target=target, x=x or (target and target.x) or e.x, y=y or (target and target.y) or e.y})
  return true
end

---------------------------------------------------------------------------
-- per-unit update
---------------------------------------------------------------------------
local function Timers(e, dt)
  e.cd = e.cd - dt
  if e.flash then e.flash = e.flash - dt; if e.flash <= 0 then e.flash = nil end end
  if e.attackAnim then e.attackAnim = e.attackAnim - dt; if e.attackAnim <= 0 then e.attackAnim = nil end end
  if (e.repath or 0) > 0 then e.repath = e.repath - dt end
  if e.stayT then e.stayT = e.stayT - dt; if e.stayT <= 0 then e.stayT = nil end end
  for _, f in ipairs({"slow", "haste", "bloodlust", "invisible", "unholy", "flameshield"}) do
    if e[f] then e[f] = e[f] - dt; if e[f] <= 0 then e[f] = nil end end
  end
  if e.mana then e.mana = min(MAX_MANA, e.mana + dt * 1.0) end
  if e.k.regen and e.hp < e.maxhp then e.hp = min(e.maxhp, e.hp + e.k.regen * dt * 0.2) end
  if e.life then e.life = e.life - dt; if e.life <= 0 then ns.Kill(e, true) end end
  if e.flameshield then
    e.fsT = (e.fsT or 0) + dt
    if e.fsT > 0.5 then
      e.fsT = 0
      AreaUnits(e.x, e.y, 1, function(u) if u ~= e and Enemies(e.owner, u.owner) then Damage(e, u, 0, 1) end end)
    end
  end
end

local function UpdateBuilding(e, dt)
  local k = e.k
  if e.rubble then return end
  if e.building then
    local total = (k.time or 100) * TIME_SCALE
    local b = e.builder
    if b and not b.dead and (b.hidden or b.k.layer ~= "land") then
      e.progress = e.progress + dt / total
      e.hp = min(e.maxhp, e.hp + e.maxhp * 0.9 * dt / total)
      if e.progress >= 1 then
        e.building = nil
        do local pl = Player(e.owner); pl.buildingsMade = (pl.buildingsMade or 0) + 1; pl.score = (pl.score or 0) + (k.points or 0) end
        e.hp = max(e.hp, e.maxhp * 0.98)
        e.hp = e.maxhp
        ns.RecalcSupply()
        ns.Msg(e.owner, k.name .. " complete.")
        Event("built", e)
        if b.hidden then Unhide(b, e) end
        b.order = nil
        -- a finished platform puts its tanker straight to work
        if k.platform and b.k.gatherBy and b.k.gatherBy.oil then ns.Order(b, {type="harvest", res="oil", src=e}) end
      end
    end
    return
  end
  local q = e.queue[1]
  if q then
    q.t = q.t + dt
    if q.t >= q.total then
      if FinishQueue(e, q) then tremove(e.queue, 1) end
    end
  end
  -- towers and other armed buildings
  if k.canAttack and (Stat(e, "dmg") + Stat(e, "pierce")) > 0 and k.range and k.range > 1 then
    local o = e.order
    e.scanT = (e.scanT or 0) - dt
    if (not o or not o.target or o.target.dead or Dist(e, o.target) > Stat(e, "range") or not CanTarget(e, o.target)) and e.scanT <= 0 then
      e.scanT = 0.5
      local t = AutoTarget(e, Stat(e, "range"))
      e.order = t and {type="attack", target=t} or nil
    end
    if e.order and e.order.target and not e.order.target.dead then
      if e.cd <= 0 and Dist(e, e.order.target) <= Stat(e, "range") then
        e.cd = 1.6
        Strike(e, e.order.target)
      end
    end
  end
end

local function UpdateUnit(e, dt)
  Timers(e, dt)
  local k = e.k
  e.moving = false
  if k.building then return UpdateBuilding(e, dt) end
  if e.hidden then
    local ot = e.order and e.order.type
    if ot == "harvest" then DoHarvest(e, e.order, dt)
    elseif ot == "building" then
      if e.order.site.dead then e.hidden = nil; e.order = nil
      elseif not e.order.site.building then Unhide(e, e.order.site); e.order = nil end
    elseif not (e.inside and e.inside.k.transporter and not e.inside.dead) then
      -- inside a mine or a hall with nothing left to do there (its order was
      -- cleared or replaced): come back out. A unit left inside for good
      -- still counts for its side, so a mission could never be won
      e.depotT, e.mineT = nil, nil
      if e.inside then Unhide(e, e.inside) else e.hidden = nil end
    end
    return
  end
  -- runes underfoot
  if #G.runes > 0 and k.layer == "land" then
    for i = #G.runes, 1, -1 do
      local r = G.runes[i]
      if r.x == floor(e.x) and r.y == floor(e.y) and Enemies(r.owner, e.owner) then
        Damage(r.src, e, 0, 50); ImpactEffect("missile-explosion", e.x, e.y); tremove(G.runes, i)
      end
    end
  end
  -- a step once begun is always finished, whatever the order says now (or if it
  -- ended): a unit never stands between two tiles, where it would overlap the
  -- unit that walks into the tile it is leaving
  if e.stepping then
    -- (the order picks up again next tick, so walking speed is unchanged)
    Step(e, dt)
    -- ...except a fighter that has just stepped into reach swings straight away,
    -- as in Warcraft II, instead of standing a tick first
    local o = e.order
    if e.stepping or not o or o.type ~= "attack" or not o.target or o.target.dead
       or e.cd > 0 or Dist(e, o.target) > Stat(e, "range") then return end
  end
  if e.stayT then return end
  -- done: take the next order in line (Shift-queued)
  if not e.order and e.oq and e.oq[1] then ns.Order(e, tremove(e.oq, 1)) end
  local o = e.order
  if not o then
    -- critters wander
    if k.randommovementprobability and random() < 0.01 then
      local nx, ny = floor(e.x) + random(-2, 2), floor(e.y) + random(-2, 2)
      if Passable(k.layer, nx, ny) then ns.Order(e, {type="move", tx=nx, ty=ny, wander=true}) end
      return
    end
    e.scanT = (e.scanT or random() * 0.5) - dt
    if e.scanT > 0 then return end
    e.scanT = 0.5
    if k.canAttack and not k.worker and not k.coward and k.dmg + k.pierce > 0 then
      local t = AutoTarget(e)
      if t then e.order = {type="attack", target=t, auto=true, homeX=e.x, homeY=e.y} end
    elseif k.worker and e.lastHitBy and not e.lastHitBy.dead and Dist(e, e.lastHitBy) <= 1 then
      e.order = {type="attack", target=e.lastHitBy, auto=true}
    end
    return
  end
  local t = o.type
  if t == "move" then
    -- destination taken by a unit that is standing still: stopping next to it is arriving
    -- (a step aside goes to the very tile it was given, and its own hold-ups
    -- still count once it's back on its order)
    local near = not o.nudge and (e.blocks or 0) > 0 and e.tx and max(abs(e.tx - o.tx), abs(e.ty - o.ty)) <= 1 + (e.blocks or 0)
    if near and (o.lined or 0) < 10 and (e.k.size or 1) == 1 then
      -- as in Warcraft II, a group sent to one spot lines up shoulder to
      -- shoulder across it: take the next free tile along the row (or
      -- column) through the spot, across the way we came in
      local lx, ly = ns.LineSpot(e, o.tx, o.ty)
      if lx and (lx ~= o.tx or ly ~= o.ty) then
        o.lined = (o.lined or 0) + 1
        o.tx, o.ty = lx, ly
        e.path, e.blocks, near = nil, 0, false
      end
    end
    if near then e.path = nil; e.blocks = 0; e.order = o.next
    elseif GoTo(e, dt, o.tx, o.ty, o.tx, o.ty, 0) then e.order = o.next
    elseif (not e.path or #e.path == 0) and (e.stuck or 0) > 2 then e.order = o.nudge and o.next or nil end
    if e.path and #e.path == 0 and not e.pathComplete and not e.greedy then e.order = o.nudge and o.next or nil end
  elseif t == "attack" then
    Attack(e, o.target, dt)
    if o.auto and o.homeX and abs(e.x - o.homeX) + abs(e.y - o.homeY) > 14 then e.order = nil end
    if (e.stuck or 0) > 5 then e.order = nil
    elseif (e.blocks or 0) > 40 then
      -- crowded out of reach of the target (each re-route clears "stuck"):
      -- give it up and carry on with what we were doing before
      e.order, e.blocks, e.path = o.next, 0, nil
      e.gaveUp, e.gaveUpT = o.target, G.time
    end
  elseif t == "attackmove" then
    -- look around twice a second of game time (this runs between steps, so count by the clock)
    local tgt
    if G.time >= (e.amScanAt or 0) then e.amScanAt = G.time + 0.5; tgt = AutoTarget(e) end
    -- (not straight back at the one it just gave up on)
    if tgt and tgt == e.gaveUp and G.time - (e.gaveUpT or 0) < 15 then tgt = nil end
    local near = (e.blocks or 0) > 0 and e.tx and max(abs(e.tx - o.tx), abs(e.ty - o.ty)) <= 2 + (e.blocks or 0)
    if tgt then e.order = {type="attack", target=tgt, next=o}
    elseif near or GoTo(e, dt, o.tx, o.ty, o.tx, o.ty, 1) then
      -- there: clear the area of anything hostile before standing down
      e.order = {type="sweep", tx=o.tx, ty=o.ty}
      if near then e.path = nil; e.blocks = 0 end
    end
    if (e.stuck or 0) > 5 then e.order = nil end
  elseif t == "sweep" then
    if G.time >= (e.amScanAt or 0) then
      e.amScanAt = G.time + 0.5
      local tgt = ns.AreaTarget(e, o.tx, o.ty, ns.SWEEP_RADIUS)
      if tgt then e.order = {type="attack", target=tgt, next=o} else e.order = nil end
    end
  elseif t == "ground" then
    AttackGround(e, o, dt)
  elseif t == "patrol" then
    local gx, gy = o.tx, o.ty
    local tgt = AutoTarget(e)
    if tgt then e.order = {type="attack", target=tgt, next=o, auto=true, homeX=e.x, homeY=e.y}
    elseif GoTo(e, dt, gx, gy, gx, gy, 0) then o.tx, o.ty, o.bx, o.by = o.bx, o.by, gx, gy end
  elseif t == "stand" then
    local tgt = AutoTarget(e, Stat(e, "range"))
    if tgt then
      if e.cd <= 0 and Dist(e, tgt) <= Stat(e, "range") then
        Face(e, tgt.x - e.x, tgt.y - e.y)
        local at = AttackTime(e)
        e.cd, e.attackAnim, e.attackDur = at, at, at
        Strike(e, tgt)
      end
    end
  elseif t == "follow" then
    local f = o.target
    if f.dead or f.hidden then e.order = nil
    elseif Dist(e, f) > 2 then local x0, y0, x1, y1 = Rect(f); e.path = e.path; GoTo(e, dt, x0, y0, x1, y1, 1) end
  elseif t == "harvest" then DoHarvest(e, o, dt)
  elseif t == "return" then
    local d = o.depot
    if d.dead or not e.carry then e.order = nil; return end
    local x0, y0, x1, y1 = Rect(d)
    if GoTo(e, dt, x0, y0, x1, y1, 1) then Deliver(e); e.order = nil end
  elseif t == "build" then DoBuild(e, o, dt)
  elseif t == "building" then
    if o.site.dead or not o.site.building then e.order = nil end
  elseif t == "resume" then
    local b = o.site
    if b.dead or not b.building or (b.builder and not b.builder.dead and b.builder ~= e) then e.order = nil; return end
    local x0, y0, x1, y1 = Rect(b)
    if GoTo(e, dt, x0, y0, x1, y1, 1) then
      b.builder = e
      if e.k.layer == "land" then e.hidden = true; e.inside = b end
      e.order = {type="building", site=b}
    end
  elseif t == "repair" then DoRepair(e, o, dt)
  elseif t == "board" then DoBoard(e, o, dt)
  elseif t == "unload" then DoUnload(e, o, dt)
  elseif t == "shore" then DoShore(e, o, dt)
  elseif t == "cast" then DoCast(e, o, dt)
  else
    e.order = nil
  end
end

---------------------------------------------------------------------------
-- missiles, areas, effects
---------------------------------------------------------------------------
-- Stratagus MissileHit for missiles with a range: everything on the tiles
-- within range-1 of the impact tile takes damage, full on the impact tile and
-- divided by distance x SplashFactor further out. Your own units too.
local function AreaHit(m)
  local ix, iy = floor(m.tx), floor(m.ty)
  local r, f = (m.def.range or 2) - 1, m.def.splash or 1
  local sk = m.src.k
  for _, t in pairs(G.units) do
    if not t.dead and not t.hidden and not t.rubble and not t.k.indestructible then
      local lay = t.k.layer
      local can
      if lay == "air" then can = sk.cantargetair
      elseif lay == "sea" and not t.k.building then can = sk.cantargetsea or sk.cantargetland
      else can = sk.cantargetland or sk.cantargetsea end
      if can then
        local d = DistPoint(t, ix, iy)
        if d <= r then Damage(m.src, t, m.dmg, m.pierce, d > 0 and d * f or 1) end
      end
    end
  end
  if sk.cantargetland then
    for y = iy - r, iy + r do for x = ix - r, ix + r do
      if IsWall(x, y) then
        local d = max(abs(x - ix), abs(y - iy))
        Damage(m.src, ns.WallTarget(x, y), m.dmg, m.pierce, d > 0 and d * f or 1)
      end
    end end
  end
end

local function UpdateMissiles(dt)
  for i = #G.missiles, 1, -1 do
    local m = G.missiles[i]
    m.t = m.t + dt
    local f = min(1, m.t / m.dur)
    -- homing for unit targets
    if m.target and not m.area and not m.target.dead then m.tx, m.ty = m.target.x, m.target.y end
    m.x = m.sx + (m.tx - m.sx) * f
    m.y = m.sy + (m.ty - m.sy) * f
    if m.t >= m.dur then
      if m.deathcoil then
        local drained = 0
        AreaUnits(m.tx, m.ty, 1, function(u)
          if Enemies(m.src.owner, u.owner) and u.k.organic then
            local before = u.hp
            Damage(m.src, u, 0, 50)
            drained = drained + (before - max(0, u.hp))
          end
        end)
        if not m.src.dead then m.src.hp = min(m.src.maxhp, m.src.hp + drained) end
      elseif m.area then
        AreaHit(m)
      elseif m.splash and m.splash > 0 then
        local r = m.impactDmg and 1 or 1
        Splash(m.src, m.tx, m.ty, r, m.dmg, m.pierce)
      elseif m.target and not m.target.dead and not m.target.hidden then
        Damage(m.src, m.target, m.dmg, m.pierce)
      end
      if m.def and m.def.impact then ImpactEffect(m.def.impact, m.tx, m.ty) end
      Event("hit", m.src, m)
      tremove(G.missiles, i)
    end
  end
  for i = #G.effects, 1, -1 do
    local fx = G.effects[i]
    fx.t = fx.t + dt
    if fx.t >= fx.dur then tremove(G.effects, i) end
  end
  for i = #G.areas, 1, -1 do
    local a = G.areas[i]
    a.t = a.t - dt
    a.tick = a.tick - dt
    if a.wander and random() < 0.05 then
      a.x = max(0, min(G.w - 1, a.x + random(-1, 1)))
      a.y = max(0, min(G.h - 1, a.y + random(-1, 1)))
    end
    if a.tick <= 0 then
      a.tick = 0.6
      AreaUnits(a.x, a.y, a.r, function(u) if not u.k.building or a.kind ~= "whirlwind" then Damage(a.src, u, 0, a.dmg) end end)
      ImpactEffect(a.mis, a.x + random() * 2 - 1, a.y + random() * 2 - 1)
    end
    if a.t <= 0 then tremove(G.areas, i) end
  end
  for i = #G.revealers, 1, -1 do
    local r = G.revealers[i]
    r.t = r.t - dt
    if r.t <= 0 then tremove(G.revealers, i) end
  end
  for i = #G.runes, 1, -1 do
    local r = G.runes[i]
    r.t = r.t - dt
    if r.t <= 0 then tremove(G.runes, i) end
  end
end

---------------------------------------------------------------------------
-- rescue (campaign allies waiting to join you)
---------------------------------------------------------------------------
local function CheckRescue()
  -- Stratagus RescueUnits: each waiting unit joins you when one of your
  -- fighting units (anything that can attack) stands right next to it; a
  -- town hall that is reached brings its whole side over
  local joined
  for _, e in pairs(G.units) do
    if not e.dead and not e.hidden and G.players[e.owner].rescue then
      for _, h in pairs(G.units) do
        if not h.dead and not h.hidden and h.owner == G.human and h.k.canAttack and Dist(e, h) <= 1 then
          local from = e.owner
          if e.k.mainfacility or (e.k.stores and e.k.stores.gold) then
            for _, u in pairs(G.units) do
              if u.owner == from and not u.dead then u.owner = G.human; u.rescued = true; u.order = nil end
            end
          else
            e.owner, e.rescued, e.order = G.human, true, nil
          end
          joined = joined or h
          break
        end
      end
    end
  end
  if joined then
    Event("rescue", joined)
    ns.Msg(G.human, "Units rescued!")
    ns.RecalcSupply()
  end
end

---------------------------------------------------------------------------
-- crowd separation
---------------------------------------------------------------------------
local function SeparateUnits()
  local cell = {}
  local list = {}
  for _, e in pairs(G.units) do
    if not e.dead and not e.hidden and not e.k.building and e.k.layer ~= "air" then
      list[#list + 1] = e
      local key = floor(e.y) * G.w + floor(e.x)
      local c = cell[key]
      if not c then c = {}; cell[key] = c end
      c[#c + 1] = e
    end
  end
  for _, a in ipairs(list) do
    local ax, ay = floor(a.x), floor(a.y)
    for oy = -1, 1 do for ox = -1, 1 do
      local c = cell[(ay + oy) * G.w + ax + ox]
      for j = 1, c and #c or 0 do
        local b = c[j]
        if b.id > a.id and b.k.layer == a.k.layer then
          local dx, dy = b.x - a.x, b.y - a.y
          local lim = (a.k.layer == "sea") and 1.2 or 0.6
          if abs(dx) < lim and abs(dy) < lim and not a.moving and not b.moving then
            if dx == 0 and dy == 0 then dx = random() - 0.5; dy = random() - 0.5 end
            local d = sqrt(dx * dx + dy * dy)
            local push = (lim - d) * 0.25
            local nbx, nby = b.x + dx / d * push, b.y + dy / d * push
            if Passable(b.k.layer, floor(nbx), floor(nby)) then b.x, b.y = nbx, nby end
            local nax, nay = a.x - dx / d * push, a.y - dy / d * push
            if Passable(a.k.layer, floor(nax), floor(nay)) then a.x, a.y = nax, nay end
          end
        end
      end
    end end
  end
end

---------------------------------------------------------------------------
-- tick
---------------------------------------------------------------------------
function ns.Tick(realDt)
  if not G or G.over then return end
  G.acc = (G.acc or 0) + min(realDt, 0.25) * G.speed
  local steps = 0
  while G.acc >= STEP and steps < 8 do
    G.acc = G.acc - STEP
    steps = steps + 1
    local dt = STEP
    G.time = G.time + dt
    G.pathBudget = 8
    G.pathBudgetHuman = 6
    -- remember where everything was, so the screen can draw in between steps
    for _, e in pairs(G.units) do e.ox, e.oy = e.x, e.y end
    for _, m in ipairs(G.missiles) do m.ox, m.oy = m.x, m.y end
    RebuildOcc()
    local fallen
    for id, e in pairs(G.units) do
      if e.dead then
        e.deathT = (e.deathT or 0) + dt
        if e.deathT > ns.DeathTime(e) then
          G.units[id] = nil
          fallen = fallen or {}
          fallen[#fallen + 1] = e     -- (bodies are added after the loop)
        end
      elseif e.rubble then
        e.life = e.life - dt
        e.age = (e.age or 0) + dt
        if e.life <= 0 then G.units[id] = nil end
      else
        local ok, err = pcall(UpdateUnit, e, dt)
        if not ok then
          e.order, e.path = nil, nil
          G.errs = G.errs or {}
          if not G.errs[err] then
            G.errs[err] = true
            local h = geterrorhandler and geterrorhandler()
            if h then h(err) end
          end
        end
      end
    end
    if fallen then for _, e in ipairs(fallen) do ns.LeaveCorpse(e) end end
    for i = #G.corpses, 1, -1 do
      local c = G.corpses[i]
      c.t = c.t + dt
      if c.t > (c.life or 33) then tremove(G.corpses, i) end
    end
    UpdateMissiles(dt)
    for i = #G.msgs, 1, -1 do
      G.msgs[i].t = G.msgs[i].t - dt
      if G.msgs[i].t <= 0 then tremove(G.msgs, i) end
    end
    if G.supplyDirty then ns.RecalcSupply() end
    for p, st in pairs(G.aiState) do
      st.nextThink = st.nextThink - dt
      if st.nextThink <= 0 then
        st.nextThink = 1
        ns.AIThink(p, st)
      end
    end
    G.fogT = (G.fogT or 0) + dt
    if G.fogT > 0.1 then G.fogT = 0; UpdateFog() end   -- sight follows every step, as in Warcraft II
    G.endT = (G.endT or 0) + dt
    if G.endT > 1 then
      G.endT = 0
      CheckRescue()
      ns.CheckEnd()
    end
  end
  if G.acc > STEP then G.acc = STEP end   -- far behind (slow frame): don't pile up
  G.alpha = G.acc / STEP
end

---------------------------------------------------------------------------
-- animation frame for drawing: returns sheet frame index (before direction)
---------------------------------------------------------------------------
local function SeqFrame(seq, t, loop)
  local total = 0
  for _, f in ipairs(seq) do total = total + max(1, f[2] or 0) end
  local c = t / CYCLE
  if loop then c = c % max(1, total) end
  local acc = 0
  for _, f in ipairs(seq) do
    acc = acc + max(1, f[2] or 0)
    if c < acc then return f[1] end
  end
  return seq[#seq][1]
end

-- how long a dying unit stays before it's removed: its Death animation, as
-- in Stratagus (a footman falls and lies there ~3.5 s), then its corpse
-- type takes over
function ns.DeathTime(e)
  -- (Stratagus LetUnitDie: a building is replaced by its rubble at once, and
  -- a unit with no death animation, like a catapult, is simply gone, its
  -- explosion having played)
  if e.k.building then return 0 end
  local a = R.anims[e.k.anim or ""]
  if a and a.Death then return max(0.3, SeqTime(a.Death)) end
  return 0
end

-- the unit type's corpse (Wargus Corpse = "unit-human-dead-body" etc.): a
-- body left on the ground that decays through its frames for ~33 s, as in
-- Warcraft II, and that raise dead can use
function ns.LeaveCorpse(e)
  local kind = e.k.corpse
  local ck = kind and T[kind]
  if not ck or ck.building or e.k.building then return end
  local a = R.anims[ck.anim or ""]
  local life = (a and a.Death) and SeqTime(a.Death) or 30
  local b = {id=G.nextId, kind=kind, k=ck, owner=15, x=e.x, y=e.y, tx=floor(e.x), ty=floor(e.y),
             dir=e.dir or 4, hp=1, maxhp=1, rubble=true, corpse=true, life=life, age=0, queue={}}
  G.nextId = G.nextId + 1
  G.units[b.id] = b
  if e.k.organic and ck.layer == "land" then
    tinsert(G.corpses, {x=e.x, y=e.y, t=0, life=life, race=e.k.race, id=b.id})
    if #G.corpses > 80 then tremove(G.corpses, 1) end
  end
end

function ns.AnimFrame(e)
  local a = R.anims[e.k.anim or ""] or {}
  if e.dead then
    if a.Death then return SeqFrame(a.Death, e.deathT, false) end
    return 0
  end
  if e.corpse or e.rubble then
    if a.Death then return SeqFrame(a.Death, e.age or 0, false) end
    return 0
  end
  if e.attackAnim and e.attackDur then
    local seq = (e.order and e.order.type == "harvest" and a.Harvest_wood) or a.Attack or a.Repair
    if seq then
      local el = e.attackDur - e.attackAnim
      return SeqFrame(seq, el * (SeqTime(seq) / max(0.1, e.attackDur)) / max(0.0001, SeqTime(seq) / max(0.1, e.attackDur)), false)
    end
  end
  if e.moving and a.Move then return SeqFrame(a.Move, G.time * (Speed(e) / 1.7), true) end
  if a.Still and a.Still[1] then return a.Still[1][1] end
  return 0
end

-- legacy helper (row index for 5-column sheets)
function ns.AnimRow(e) return floor(ns.AnimFrame(e) / 5) end

-- the green cross Warcraft II draws where you right-click the ground
function ns.ClickMark(x, y)
  local m = R.missiles["missile-green-cross"]
  if m and m.file then
    -- one pulse: forward and back through the frames, then gone
    tinsert(G.effects, {kind = "mark", def = m, x = x, y = y, t = 0, dur = 2 * (m.frames or 4) * (m.sleep or 1) * 2 * CYCLE - 0.01})
  end
end

-- where to draw a unit or missile this frame: part way between its position
-- before and after the last simulation step (smooth at any refresh rate)
function ns.RP(e)
  local a, ox = G.alpha or 1, e.ox
  if not ox then return e.x, e.y end
  local dx, dy = e.x - ox, e.y - e.oy
  if dx > 1.5 or dx < -1.5 or dy > 1.5 or dy < -1.5 then return e.x, e.y end
  return ox + dx * a, e.oy + dy * a
end
