-- TidesAloft: game setup, computer AI, campaign missions, save/load
local ADDON, ns = ...
local R, T = ns.R, ns.T
local floor, abs, min, max, random = math.floor, math.abs, math.min, math.max, math.random
local tinsert, tremove = table.insert, table.remove

local B64 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"
local B64V = {}
for i = 1, 64 do B64V[B64:byte(i)] = i - 1 end

-- PUD player types
local P_NEUTRAL, P_NOBODY, P_COMPUTER, P_PERSON, P_RESCUE_P, P_RESCUE_A = 2, 3, 4, 5, 6, 7

---------------------------------------------------------------------------
-- buttons (command card definitions) indexed by unit type
---------------------------------------------------------------------------
local byUnit
-- withGroup: also the race's shared buttons, which Warcraft II (Stratagus
-- botpanel) offers only when units of different kinds are selected together
function ns.ButtonsFor(kind, race, withGroup)
  if not byUnit then
    byUnit = {}
    for _, b in ipairs(R.buttons) do
      for _, f in ipairs(b["for"] or {}) do
        byUnit[f] = byUnit[f] or {}
        tinsert(byUnit[f], b)
      end
    end
  end
  local out = {}
  for _, b in ipairs(byUnit[kind] or {}) do out[#out + 1] = b end
  local group = race == 1 and "orc-group" or (race == 0 and "human-group" or nil)
  if withGroup and group and not T[kind].building then
    for _, b in ipairs(byUnit[group] or {}) do out[#out + 1] = b end
  end
  return out
end

---------------------------------------------------------------------------
-- new game
---------------------------------------------------------------------------
local function BlankState(map, opts)
  local G = {map=map, mapName=map.name, w=map.w, h=map.h, tileset=map.tileset, time=0, units={}, nextId=1,
             players={}, missiles={}, effects={}, areas={}, revealers={}, runes={}, corpses={}, msgs={}, events={},
             changedTiles={}, aiState={}, pathBudget=0, speed=opts.speed or 1, fog=opts.fog ~= false,
             explored={}, vis={}, detect={}}
  G.gfx, G.terr, G.occ, G.wood = {}, {}, {}, {}
  local gfx, terr = map.gfx, map.terr
  for i = 1, map.w * map.h do
    G.gfx[i] = B64V[gfx:byte(i * 2 - 1)] * 64 + B64V[gfx:byte(i * 2)]
    G.terr[i] = terr:sub(i, i)
    if G.terr[i] == "F" then G.wood[i] = 100 end
  end
  return G
end

local function LevelKey(map)
  local key = (map.name or ""):match("Campaign:%s*([%w_]+)")
  return key and key:lower()
end
ns.LevelKey = LevelKey

-- Warcraft II puts a map's units in the race each player chose: each human unit
-- and its orc counterpart (heroes and neutral units stay as they are)
local PAIRS = {
  {"unit-footman", "unit-grunt"}, {"unit-peasant", "unit-peon"}, {"unit-ballista", "unit-catapult"},
  {"unit-knight", "unit-ogre"}, {"unit-archer", "unit-axethrower"}, {"unit-mage", "unit-death-knight"},
  {"unit-paladin", "unit-ogre-mage"}, {"unit-dwarves", "unit-goblin-sappers"},
  {"unit-attack-peasant", "unit-attack-peon"}, {"unit-ranger", "unit-berserker"},
  {"unit-human-oil-tanker", "unit-orc-oil-tanker"}, {"unit-human-transport", "unit-orc-transport"},
  {"unit-human-destroyer", "unit-orc-destroyer"}, {"unit-battleship", "unit-ogre-juggernaught"},
  {"unit-human-submarine", "unit-orc-submarine"}, {"unit-balloon", "unit-zeppelin"},
  {"unit-gryphon-rider", "unit-dragon"}, {"unit-farm", "unit-pig-farm"},
  {"unit-human-barracks", "unit-orc-barracks"}, {"unit-church", "unit-altar-of-storms"},
  {"unit-human-watch-tower", "unit-orc-watch-tower"}, {"unit-stables", "unit-ogre-mound"},
  {"unit-inventor", "unit-alchemist"}, {"unit-gryphon-aviary", "unit-dragon-roost"},
  {"unit-human-shipyard", "unit-orc-shipyard"}, {"unit-town-hall", "unit-great-hall"},
  {"unit-elven-lumber-mill", "unit-troll-lumber-mill"}, {"unit-human-foundry", "unit-orc-foundry"},
  {"unit-mage-tower", "unit-temple-of-the-damned"}, {"unit-human-blacksmith", "unit-orc-blacksmith"},
  {"unit-human-refinery", "unit-orc-refinery"}, {"unit-human-oil-platform", "unit-orc-oil-platform"},
  {"unit-keep", "unit-stronghold"}, {"unit-castle", "unit-fortress"},
  {"unit-human-guard-tower", "unit-orc-guard-tower"}, {"unit-human-cannon-tower", "unit-orc-cannon-tower"},
}
local TO_RACE = {[0] = {}, [1] = {}}
for _, p in ipairs(PAIRS) do
  TO_RACE[0][p[2]] = p[1]
  TO_RACE[1][p[1]] = p[2]
end
function ns.InRace(kind, race) return TO_RACE[race] and TO_RACE[race][kind] or kind end

ns.MAPSWAP = {level10h = {[4] = {["unit-peasant"] = "unit-attack-peasant"}}}

function ns.NewGame(map, opts)
  opts = opts or {}
  local G = BlankState(map, opts)
  ns.setState(G)
  local level = LevelKey(map)
  local campaign = level and ns.CAMPAIGNS and ns.CAMPAIGNS[level]
  G.level, G.campaign = level, campaign and true or false

  local owns = {}
  for _, u in ipairs(map.units) do owns[u[2]] = true end
  local human
  for p = 0, 15 do
    local pd = map.players[p + 1]
    G.players[p] = {id=p, race=(pd.race == 1) and 1 or 0, gold=pd.gold or 0, wood=pd.wood or 0, oil=pd.oil or 1000,
                    type=pd.type, start=pd.start, active=false, ai=false, supply=0, used=0, upgrades={}, mods={},
                    allow=nil, kills=0, harvested=0, color=ns.COLORS[p % 8]}
    if human == nil and pd.type == P_PERSON then human = p end
  end
  if human == nil then
    for p = 0, 14 do if owns[p] or (map.players[p + 1].start[1] or -1) >= 0 then human = p; break end end
  end
  human = human or 0
  G.human = human
  local hp = G.players[human]
  if opts.race and not campaign then hp.race = opts.race end
  hp.active, hp.team = true, "you"

  local enemies = {}
  if campaign then
    for p = 0, 14 do
      local t = map.players[p + 1].type
      if p ~= human and owns[p] then
        if t == P_RESCUE_P or t == P_RESCUE_A then
          G.players[p].active, G.players[p].rescue = true, true
        elseif t == P_NEUTRAL then
          G.players[p].active, G.players[p].neutral = true, true
        else
          tinsert(enemies, p)
        end
      end
    end
  else
    local want = opts.opponents or 1
    local function consider(p)
      if p ~= human and #enemies < want then
        local pd = map.players[p + 1]
        if owns[p] or (pd.start[1] or -1) >= 0 then tinsert(enemies, p) end
      end
    end
    for p = 0, 14 do if map.players[p + 1].type == P_COMPUTER then consider(p) end end
    for p = 0, 14 do if map.players[p + 1].type == P_PERSON then consider(p) end end
    for p = 0, 14 do if map.players[p + 1].type ~= P_COMPUTER and map.players[p + 1].type ~= P_PERSON then consider(p) end end
  end
  local gtype = not campaign and opts.gametype or nil
  if opts.ffa then gtype = "ffa" end
  -- which half of the map a player starts in (for the team game types)
  local function Half(p)
    local st = map.players[p + 1].start or {}
    local x, y = st[1] or -1, st[2] or -1
    if x < 0 then
      local n, sx, sy = 0, 0, 0
      for _, u in ipairs(map.units) do if u[2] == p then n, sx, sy = n + 1, sx + u[3], sy + u[4] end end
      if n > 0 then x, y = sx / n, sy / n else x, y = 0, 0 end
    end
    if gtype == "tvb" then return y < map.h / 2 end
    return x < map.w / 2
  end
  for _, p in ipairs(enemies) do
    local pl = G.players[p]
    pl.active, pl.ai = true, true
    if gtype == "ffa" then pl.team = "ai" .. p
    elseif gtype == "tvb" or gtype == "lvr" then pl.team = (Half(p) == Half(human)) and "you" or "ai"
    else pl.team = "ai" end
  end
  G.players[15].active, G.players[15].neutral = true, true
  -- neutral critters etc. on campaign slot types
  for p = 0, 14 do
    if map.players[p + 1].type == P_NEUTRAL and owns[p] then G.players[p].active, G.players[p].neutral = true, true end
  end

  -- the "minuteman" / attack peon only exist as mission units: Wargus has a
  -- barracks button for them but forbids them unless a mission allows them
  -- (a mission's own DefineAllow below still can)
  for p = 0, 15 do
    G.players[p].allow = {["unit-attack-peasant"] = false, ["unit-attack-peon"] = false}
  end
  -- mission restrictions (what can be built / researched)
  if campaign then
    for p = 0, 15 do
      local pl = G.players[p]
      pl.allow = {["unit-attack-peasant"] = false, ["unit-attack-peon"] = false}
      for _, a in ipairs(campaign.allow or {}) do
        local name, flag = a[2], a[3]
        if flag == "F" then pl.allow[name] = false
        elseif flag == "A" then pl.allow[name] = true
        elseif flag == "R" then pl.allow[name] = true; pl.preResearch = pl.preResearch or {}; tinsert(pl.preResearch, name) end
      end
    end
  end

  -- mission scripts that replace units as the map is placed (Wargus level10h: player 4's
  -- peasants are the minutemen you must rescue)
  local swap = level and ns.MAPSWAP[level]
  for _, u in ipairs(map.units) do
    local t, p, x, y, data = u[1], u[2], u[3], u[4], u[5]
    local kind = ns.PUD[t + 1]
    if swap and swap[p] and swap[p][kind] then kind = swap[p][kind] end
    -- custom games: a player's units in the race they play
    if not campaign and kind and G.players[p] and p < 15 then kind = ns.InRace(kind, G.players[p].race) end
    local onePeasant = opts.units == "one" and not campaign and p < 15 and T[kind or ""] and not (T[kind].mine or T[kind].oilpatch)
    if kind and T[kind] and G.players[p] and G.players[p].active and not kind:find("start%-location") and not kind:find("%-wall$")
       and not onePeasant then
      local k = T[kind]
      if k.mine or k.oilpatch then p = 15 end
      local e = ns.Spawn(kind, p, x, y, true)
      if e and k.mine then e.gold = max(2500, (data or 0) * 2500) end
      if e and (k.oilpatch or k.platform) then e.oil = max(2500, (data or 0) * 2500) end
    end
  end
  for p = 0, 15 do
    local pl = G.players[p]
    for _, upg in ipairs(pl.preResearch or {}) do if R.upgrades[upg] then ns.ApplyUpgrade(p, upg, true) end end
    -- each caster's first spell is known from the start (Wargus
    -- DefineAllowHumanAlways / OrcAlways: holy vision, fireball, eye of
    -- Kilrogg, death coil), in custom games too, and even where a mission's
    -- list happens to name one as merely "allowed" (orc 14 does, for death
    -- coil, though no building can research it)
    for _, upg in ipairs({"upgrade-holy-vision", "upgrade-fireball", "upgrade-eye-of-kilrogg", "upgrade-death-coil"}) do
      if R.upgrades[upg] and not ns.HasUpgrade(p, upg) then ns.ApplyUpgrade(p, upg, true) end
    end
  end

  -- skirmish: give players without a base a hall, a farm and workers
  if not campaign then
    for p = 0, 14 do
      local pl = G.players[p]
      if pl.active then
        -- the map's own units are what Warcraft II gives; only a player the map gives
        -- nothing at all (a start location alone) gets a starting base
        local hasHall = false
        for _, e in pairs(G.units) do if e.owner == p then hasHall = true end end
        if opts.units == "one" and pl.start[1] and pl.start[1] >= 0 then
          -- Warcraft II's "One Peasant Only": a single worker at the start location
          local wx, wy = ns.FindFreeNear(pl.start[1], pl.start[2], 12)
          if wx then ns.Spawn(ns.RACE[pl.race].worker, p, wx, wy, true) end
          -- (enough for a town hall: a map made for full bases can start you on 1000 gold, and a
          --  lone worker with no hall can never bring any back)
          pl.gold = max(pl.gold, 2000); pl.wood = max(pl.wood, 1000); pl.oil = max(pl.oil, 1000)
        elseif not hasHall and pl.start[1] and pl.start[1] >= 0 then
          local sx, sy = pl.start[1], pl.start[2]
          local RR = ns.RACE[pl.race]
          local fx, fy = ns.FindBuildSpot(RR.hall, sx - 1, sy - 1, 0, 24, p)
          if fx then
            ns.Spawn(RR.hall, p, fx, fy, true)
            sx, sy = fx + 1, fy + 4
            local ax, ay = ns.FindBuildSpot(RR.farm, fx + 1, fy + 1, 3, 10, p)
            if ax then ns.Spawn(RR.farm, p, ax, ay, true) end
          end
          for _ = 1, 3 do
            local wx, wy = ns.FindFreeNear(sx, sy, 12)
            if wx then ns.Spawn(RR.worker, p, wx, wy, true) end
          end
          pl.gold = max(pl.gold, 2000); pl.wood = max(pl.wood, 1000); pl.oil = max(pl.oil, 1000)
        end
      end
    end
  end
  -- Warcraft II's Resources setting (Wargus values); Map Default keeps the map's own
  local RES = {low = {2000, 1000, 1000}, medium = {5000, 2000, 2000}, high = {10000, 5000, 5000}}
  local rs = not campaign and RES[opts.resources or ""]
  if rs then
    for p = 0, 14 do
      local pl = G.players[p]
      if pl.active then pl.gold, pl.wood, pl.oil = rs[1], rs[2], rs[3] end
    end
  end
  G.gametype = gtype
  ns.RecalcSupply()
  ns.UpdateFog()
  -- camera on our stuff
  local cx, cy = hp.start[1] or 0, hp.start[2] or 0
  for _, e in pairs(G.units) do
    if e.owner == human and not e.dead then
      cx, cy = e.x, e.y
      if e.k.mainfacility then break end
    end
  end
  G.camX, G.camY = cx, cy
  for _, p in ipairs(enemies) do
    G.aiState[p] = {nextThink=random() * 2, nextAttack=opts.firstAttack or (campaign and 300 or 240), wave=0}
    -- the map's AI setting for this player (AIPL): passive players never
    -- attack, their units only fight what comes to them (Wargus AiPassive).
    -- Maps converted before this was read: a computer that starts with no
    -- town hall and no workers can't build an army, so it's a garrison.
    local pl = G.players[p]
    local kind, name = ns.ResolveAI(map, p, level, campaign)
    pl.aiKind, pl.aiName = kind, name
    pl.passive = (kind == "passive") or nil
    if kind == "script" and not ns.AIScriptSetup(G, p, G.aiState[p], name) and not pl.passive then pl.aiKind = "land" end
  end
  -- campaign victory / defeat conditions
  if campaign then
    G.triggers = {}
    for _, t in ipairs(campaign.triggers) do
      local ok, fn = pcall(t.build, ns.CampaignAPI)
      if ok and fn then tinsert(G.triggers, {fn=fn, action=t.action}) end
    end
    if campaign.custom and ns.KitStart then ns.KitStart(G, campaign) end
  end
  return G
end

---------------------------------------------------------------------------
-- campaign trigger API (what the mission scripts can ask)
---------------------------------------------------------------------------
local function compare(a, op, b)
  if op == ">=" then return a >= b elseif op == ">" then return a > b elseif op == "<=" then return a <= b
  elseif op == "<" then return a < b elseif op == "==" or op == "=" then return a == b
  elseif op == "~=" or op == "!=" then return a ~= b end
  return a >= b
end

local function MatchType(e, t)
  if t == "any" then return true end
  if t == "units" then return not e.k.building end
  if t == "buildings" then return e.k.building end
  return e.kind == t
end

local function PlayerArg(p)
  local G = ns.state()
  if p == "this" or p == nil then return G.human end
  return p
end

ns.CampaignAPI = {
  GetThisPlayer = function() return ns.state().human end,
  GetPlayerData = function(p, what, arg)
    local G = ns.state()
    p = PlayerArg(p)
    local pl = G.players[p]
    if not pl then return 0 end
    if what == "UnitTypesCount" then
      local n = 0
      for _, e in pairs(G.units) do
        if not e.dead and e.owner == p and e.kind == arg and not e.building then n = n + 1 end
      end
      return n
    elseif what == "TotalNumUnits" then
      local n = 0
      for _, e in pairs(G.units) do if not e.dead and e.owner == p and not e.rubble then n = n + 1 end end
      return n
    elseif what == "Resources" then return pl[arg] or 0
    elseif what == "UnitsKilled" then return pl.kills or 0
    elseif what == "RaceName" then return pl.race == 1 and "orc" or "human"
    elseif what == "Name" then return "Player " .. p end
    return 0
  end,
  GetNumOpponents = function(p)
    local G = ns.state()
    p = PlayerArg(p)
    local alive = {}
    for _, e in pairs(G.units) do if not e.dead and not e.rubble then alive[e.owner] = true end end
    local n = 0
    for q = 0, 14 do
      if q ~= p and alive[q] and ns.Enemies(p, q) then n = n + 1 end
    end
    return n
  end,
  IfNearUnit = function(p, op, n, kind, near)
    local G = ns.state()
    p = PlayerArg(p)
    local c = 0
    for _, e in pairs(G.units) do
      if not e.dead and e.owner == p and MatchType(e, kind) then
        for _, f in pairs(G.units) do
          if not f.dead and f ~= e and MatchType(f, near) and ns.Dist(e, f) <= 1 then c = c + 1; break end
        end
      end
    end
    return compare(c, op, n)
  end,
  IfRescuedNearUnit = function(p, op, n, kind, near)
    local G = ns.state()
    p = PlayerArg(p)
    local c = 0
    for _, e in pairs(G.units) do
      if not e.dead and e.owner == p and e.rescued and MatchType(e, kind) then
        for _, f in pairs(G.units) do
          if not f.dead and f ~= e and MatchType(f, near) and ns.Dist(e, f) <= 1 then c = c + 1; break end
        end
      end
    end
    return compare(c, op, n)
  end,
  GetNumUnitsAt = function(p, kind, a, b)
    local G = ns.state()
    p = PlayerArg(p)
    local c = 0
    local x0, y0, x1, y1 = min(a[1], b[1]), min(a[2], b[2]), max(a[1], b[1]), max(a[2], b[2])
    for _, e in pairs(G.units) do
      if not e.dead and (p == -1 or e.owner == p) and MatchType(e, kind) then
        local x, y = floor(e.x), floor(e.y)
        if x >= x0 and x <= x1 and y >= y0 and y <= y1 then c = c + 1 end
      end
    end
    return c
  end,
  GetUnits = function(p)
    local G = ns.state()
    p = PlayerArg(p)
    local out = {}
    for id, e in pairs(G.units) do if not e.dead and e.owner == p then out[#out + 1] = id end end
    return out
  end,
  GetUnitVariable = function(id, var)
    local e = ns.state().units[id]
    if not e then return nil end
    if var == "Ident" then return e.kind elseif var == "HitPoints" then return e.hp
    elseif var == "Player" then return e.owner elseif var == "PosX" then return floor(e.x)
    elseif var == "PosY" then return floor(e.y) end
    return 0
  end,
}

function ns.CheckEnd()
  local G = ns.state()
  if G.over then return end
  local alive = {}
  for _, e in pairs(G.units) do
    if not e.dead and not e.rubble then alive[e.owner] = true end
  end
  -- (a lore mission: its story events, and its heroes)
  local camp = G.kit and G.level and ns.CAMPAIGNS and ns.CAMPAIGNS[G.level]
  if camp and ns.KitStep(G, camp) then return end
  if G.over then return end
  if G.triggers then
    for _, t in ipairs(G.triggers) do
      local ok, res = pcall(t.fn)
      if ok and res then
        G.over = (t.action == "ActionVictory") and "victory" or "defeat"
        return
      end
    end
    if not alive[G.human] then G.over = "defeat" end
    return
  end
  if not alive[G.human] then G.over = "defeat"; return end
  for p = 0, 14 do
    if p ~= G.human and G.players[p].ai and alive[p] and ns.Enemies(G.human, p) then return end
  end
  G.over = "victory"
end

---------------------------------------------------------------------------
-- computer AI
---------------------------------------------------------------------------
local function Mine(p, list, kind)
  local G = ns.state()
  local out = {}
  for _, u in pairs(G.units) do
    if not u.dead and u.owner == p and (not kind or u.kind == kind) then out[#out + 1] = u end
  end
  return out
end

local function Try(p, kind)
  return ns.Allowed(p, kind) and ns.MeetsDeps(p, kind) and ns.CanAfford(p, ns.CostOf(kind))
end

-- can land units get from a to any enemy building?
local function LandReach(G, a, p)
  for _, t in pairs(G.units) do
    if not t.dead and t.k.building and ns.Enemies(p, t.owner) then
      local x0, y0, x1, y1 = ns.Rect(t)
      local path, complete = ns.FindPath("land", floor(a.x), floor(a.y) + 3, x0, y0, x1, y1, 1, 6000)
      return complete and true or false
    end
  end
  return true
end

local function Research(p, b)
  for _, btn in ipairs(ns.ButtonsFor(b.kind)) do
    if btn.action == "research" and btn.value and not ns.HasUpgrade(p, btn.value) and Try(p, btn.value) then
      if ns.Research(b, btn.value) then return true end
    end
  end
end

local function CastAI(G, e, p)
  for _, sp in ipairs(e.k.spells or {}) do
    local info = ns.SpellInfo(sp)
    if (e.mana or 0) >= info.mana + 10 and ns.SpellAllowed(e, sp) then
      local target
      if sp:find("bloodlust") or sp:find("haste") then
        for _, u in pairs(G.units) do
          if u.owner == p and not u.dead and not u.k.building and u.order and u.order.type == "attack"
             and not u.bloodlust and not u.haste and ns.Dist(e, u) <= info.range then target = u; break end
        end
        if target then return ns.Cast(e, sp, target) end
      elseif sp:find("healing") then
        for _, u in pairs(G.units) do
          if u.owner == p and not u.dead and not u.k.building and u.k.organic and u.hp < u.maxhp * 0.6 and ns.Dist(e, u) <= info.range then target = u; break end
        end
        if target then return ns.Cast(e, sp, target) end
      elseif sp:find("fireball") or sp:find("death%-coil") or sp:find("blizzard") or sp:find("decay") then
        local t = ns.AutoTarget(e, info.range)
        if t and not t.k.building then return ns.Cast(e, sp, nil, t.x, t.y) end
      end
    end
  end
end

function ns.AIThink(p, st)
  local G = ns.state()
  local pl = G.players[p]
  if pl.passive then return end
  if st.sa then return ns.AIScriptThink(p, st) end
  local RR = ns.RACE[pl.race == 1 and 1 or 0]
  local hall, workers, army, idle, mines, buildings = nil, {}, {}, {}, {}, {}
  local busy, orphan = false, nil
  local have = {}
  for _, u in pairs(G.units) do
    if not u.dead then
      if u.owner == p then
        have[u.kind] = (have[u.kind] or 0) + 1
        if u.k.mainfacility and not u.building then hall = hall or u end
        if u.k.building then
          tinsert(buildings, u)
          if u.building then
            if u.builder and not u.builder.dead and (u.builder.hidden or u.builder.k.layer ~= "land") then busy = true else orphan = u end
          end
        elseif u.k.worker then
          if u.k.layer == "land" then
            tinsert(workers, u)
            if not u.order then tinsert(idle, u) end
          elseif not u.order then
            -- tankers: go fetch oil
            local plat
            for _, b in pairs(G.units) do
              if b.owner == p and b.k.platform and not b.building and not b.dead then plat = b; break end
            end
            if plat then ns.Order(u, {type="harvest", res="oil", src=plat}) end
          end
        elseif u.k.canAttack then
          tinsert(army, u)
          if u.k.spells then CastAI(G, u, p) end
        end
      elseif u.k.mine then
        tinsert(mines, u)
      end
    end
  end
  local function count(kind) return have[kind] or 0 end
  if not hall then
    local w = idle[1] or workers[1]
    if w and not busy and Try(p, RR.hall) then
      local mine
      for _, m in ipairs(mines) do if not mine or ns.Dist(w, m) < ns.Dist(w, mine) then mine = m end end
      local cx, cy = floor(w.x), floor(w.y)
      if mine then cx, cy = mine.tx, mine.ty end
      local bx, by = ns.FindBuildSpot(RR.hall, cx, cy, 3, 16, p)
      if bx then ns.Order(w, {type="build", kind=RR.hall, tx=bx, ty=by}) end
    end
  else
    if st.landReach == nil then st.landReach = LandReach(G, hall, p) end
    -- economy
    local cap = G.time > 300 and 15 or 10
    if #workers < cap and #hall.queue == 0 and Try(p, RR.worker) then ns.Train(hall, RR.worker) end
    local nGold, nWood = 0, 0
    for _, w in ipairs(workers) do
      if w.order and w.order.type == "harvest" then
        if w.order.res == "gold" then nGold = nGold + 1 else nWood = nWood + 1 end
      end
    end
    local mine
    for _, m in ipairs(mines) do if not mine or ns.Dist(hall, m) < ns.Dist(hall, mine) then mine = m end end
    -- keep the stockpiles balanced: move a worker between lumber and gold
    if mine then
      local from, to
      if pl.wood > pl.gold * 1.5 + 600 and nWood > 1 then from, to = "wood", "gold"
      elseif pl.gold > pl.wood * 3 + 800 and nGold > 2 then from, to = "gold", "wood"
      -- nobody on one resource and too little of it for a farm: with the food
      -- full no more workers come, so move one over (or it waits forever)
      elseif nWood == 0 and nGold > 0 and pl.wood < (T[RR.farm].wood or 250) and pl.gold >= 400 then from, to = "gold", "wood"
      elseif nGold == 0 and nWood > 0 and pl.gold < (T[RR.farm].gold or 500) and pl.wood >= 400 and mine then from, to = "wood", "gold" end
      if from then
        for _, w in ipairs(workers) do
          if not w.hidden and not w.carry and w.order and w.order.type == "harvest" and w.order.res == from then
            if to == "gold" then ns.Order(w, {type="harvest", res="gold", src=mine})
            else
              local fx, fy = ns.NearestForest(hall.tx + 2, hall.ty + 2, 45)
              if fx then ns.Order(w, {type="harvest", res="wood", tx=fx, ty=fy}) end
            end
            break
          end
        end
      end
    end
    -- what to build next (first match wins)
    local want
    local t = G.time
    local plan = {
      {pl.used >= pl.supply - 2, RR.farm},
      {count(RR.barracks) == 0, RR.barracks},
      {t > 120 and count(RR.mill) == 0, RR.mill},
      {t > 200 and count(RR.smith) == 0, RR.smith},
      {t > 260 and not st.landReach and count(RR.shipyard) == 0, RR.shipyard},
      {t > 300 and count(RR.stables) == 0, RR.stables},
      {t > 320 and count(RR.tower) + count(RR.tower:gsub("watch", "guard")) < 2, RR.tower},
      {t > 380 and count(RR.barracks) < 2, RR.barracks},
      {t > 420 and count(RR.church) == 0, RR.church},
      {t > 460 and count(RR.magetower) == 0, RR.magetower},
      {t > 500 and (count(RR.shipyard) > 0) and count(RR.platform) == 0, RR.platform},
      {t > 520 and count(RR.inventor) == 0, RR.inventor},
      {t > 560 and count(RR.aviary) == 0, RR.aviary},
      {t > 600 and count(RR.shipyard) > 0 and count(RR.foundry) == 0, RR.foundry},
    }
    local saving
    for _, step in ipairs(plan) do
      if step[1] and ns.Allowed(p, step[2]) and ns.MeetsDeps(p, step[2]) then
        if want then saving = step[2]; break end      -- the step after a farm: save for it
        if Try(p, step[2]) then want = step[2] else saving = step[2]; break end
        if step[2] ~= RR.farm then break end
      end
    end
    if want and not busy and #workers > 0 then
      local k = T[want]
      local bx, by
      if k.platform then bx, by = ns.FindBuildSpot(want, hall.tx, hall.ty, 0, 0, p)
      else bx, by = ns.FindBuildSpot(want, hall.tx + 2, hall.ty + 2, 4, k.shorebuilding and 30 or 16, p) end
      if bx then
        local builder
        if k.platform then
          for _, u in pairs(G.units) do if u.owner == p and u.kind == RR.tanker and not u.dead then builder = u; break end end
          if not builder then
            for _, b in ipairs(buildings) do if b.kind == RR.shipyard and not b.building and #b.queue == 0 then ns.Train(b, RR.tanker) end end
          end
        else
          builder = tremove(idle)
          if not builder then
            for _, c in ipairs(workers) do
              if not c.hidden and not c.carry and c.order and c.order.type == "harvest" then builder = c; break end
            end
          end
        end
        if builder then ns.Order(builder, {type="build", kind=want, tx=bx, ty=by}) end
      end
    end
    if orphan and #idle > 0 then ns.Order(tremove(idle), {type="resume", site=orphan}) end
    for _, w in ipairs(idle) do
      if mine and (nGold <= nWood * 2 or nWood >= 4) then
        ns.Order(w, {type="harvest", res="gold", src=mine}); nGold = nGold + 1
      else
        st.forest = st.forest or {}
        local fx, fy = ns.NearestForest(hall.tx + 2, hall.ty + 2, 45)
        if fx then ns.Order(w, {type="harvest", res="wood", tx=fx, ty=fy}); nWood = nWood + 1
        elseif mine then ns.Order(w, {type="harvest", res="gold", src=mine}) end
      end
    end
    -- town hall upgrades and research
    if #hall.queue == 0 and t > 300 then
      if hall.kind == RR.hall and Try(p, RR.keep) then ns.UpgradeTo(hall, RR.keep)
      elseif hall.kind == RR.keep and t > 650 and Try(p, RR.castle) then ns.UpgradeTo(hall, RR.castle) end
    end
    for _, b in ipairs(buildings) do
      if not b.building and #b.queue == 0 and pl.gold > 1500 then
        if b.kind == RR.tower and t > 400 then
          local g = RR.tower:gsub("watch", "guard")
          if Try(p, g) then ns.UpgradeTo(b, g) end
        elseif not b.k.mainfacility and b.kind ~= RR.barracks then
          Research(p, b)
        end
      end
    end
    -- army production
    local pick = {}
    for _, b in ipairs(buildings) do
      if not b.building and #b.queue < 2 then
        for _, btn in ipairs(ns.ButtonsFor(b.kind)) do
          if btn.action == "train-unit" and btn.value and T[btn.value] and not T[btn.value].worker
             and T[btn.value].canAttack and Try(p, btn.value) then
            pick[#pick + 1] = {b, btn.value}
          end
        end
      end
    end
    -- save up for the next building unless we have almost no army
    local hold = saving and #army >= 6 + st.wave
    if hold then
      local k = T[saving]
      local pl2 = G.players[p]
      hold = pl2.gold < (k.gold or 0) or pl2.wood < (k.wood or 0) or pl2.oil < (k.oil or 0)
    end
    if #pick > 0 and #army < 40 and not hold then
      -- prefer variety: pick the type we have fewest of
      table.sort(pick, function(a, b2) return count(a[2]) < count(b2[2]) end)
      local choice = pick[1]
      if (not st.landReach) and T[choice[2]].layer == "land" and #pick > 1 then
        for _, c in ipairs(pick) do if T[c[2]].layer ~= "land" then choice = c; break end end
      end
      ns.Train(choice[1], choice[2])
    end
  end
  -- after the first wave, idle soldiers away from home keep pushing on
  if st.wave > 0 and hall then
    local tgt
    for _, u in ipairs(army) do
      if not u.order and not u.hidden and ns.Dist(u, hall) > 14 and (st.landReach ~= false or u.k.layer ~= "land") then
        if not tgt then
          local best
          for _, o in pairs(G.units) do
            if not o.dead and not o.hidden and ns.Enemies(p, o.owner) and not G.players[o.owner].neutral then
              local d = abs(o.x - u.x) + abs(o.y - u.y)
              if not best or d < best then tgt, best = o, d end
            end
          end
        end
        if tgt and ns.CanTarget(u, tgt) then ns.Order(u, {type="attackmove", tx=floor(tgt.x), ty=floor(tgt.y)}) end
      end
    end
  end
  -- attack waves
  if G.time >= st.nextAttack and #army >= 4 + st.wave then
    local ax, ay = 0, 0
    for _, u in ipairs(army) do ax, ay = ax + u.x, ay + u.y end
    ax, ay = ax / #army, ay / #army
    local target, best
    for _, u in pairs(G.units) do
      if not u.dead and not u.hidden and ns.Enemies(p, u.owner) and not G.players[u.owner].neutral then
        local d = abs(u.x - ax) + abs(u.y - ay) + (u.k.building and 0 or 10)
        if not best or d < best then target, best = u, d end
      end
    end
    if target then
      for _, u in ipairs(army) do
        if not u.order and (st.landReach ~= false or u.k.layer ~= "land") and ns.CanTarget(u, target) then
          ns.Order(u, {type="attackmove", tx=floor(target.x), ty=floor(target.y)})
        end
      end
      st.wave = st.wave + 1
      st.nextAttack = G.time + max(60, 150 - st.wave * 8)
      local tp = G.players[target.owner]
      if target.owner == G.human or (tp.team and tp.team == G.players[G.human].team) then ns.Msg(G.human, "Enemy forces are attacking!") end
    end
  end
end

---------------------------------------------------------------------------
-- scripted mission AI: the Wargus campaign AI scripts (AIScripts.lua) run
-- unchanged in a sandbox; these are Stratagus's AI commands they call and
-- the per-second managers around them (ai.cpp AiEachSecond: script, unit
-- requests, resources, forces, magic). Units, timings and force sizes are
-- the scripts' own.
---------------------------------------------------------------------------
do
  local SCRIPT_CYCLE = 1 / 30           -- AiSleep counts game cycles
  local FORCES = 10

  -- what counts as a unit of kind k (a keep counts as a town hall, a ranger as an archer)
  local countsAs = {}
  local function Equivs(kind)
    local c = countsAs[kind]
    if c then return c end
    c = {kind}
    for _, o in ipairs(ns.AIEQUIV and ns.AIEQUIV[kind] or {}) do c[#c + 1] = o end
    countsAs[kind] = c
    return c
  end
  local function BaseOf(kind)
    -- force slots use the plain type (paladin fills a knight slot)
    for base, others in pairs(ns.AIEQUIV or {}) do
      for _, o in ipairs(others) do if o == kind and not base:find("hall") and not base:find("keep")
        and not base:find("great") and not base:find("stronghold") then return base end end
    end
    return kind
  end

  ---------------------------------------------------------------------------
  -- which script a computer player runs
  ---------------------------------------------------------------------------
  local GENERIC = {["wc2-land-attack"] = "land", land = "land", ["wc2-sea-attack"] = "sea", sea = "sea",
                   ["wc2-air-attack"] = "air", air = "air"}
  -- returns kind ("passive", "land", "sea", "air", "script"), script name
  function ns.ResolveAI(map, p, level, campaign)
    if not campaign then return "land" end
    local forced = level and ns.AIFORCED and ns.AIFORCED[level] and ns.AIFORCED[level][p]
    local name = forced or (map.players[p + 1] and map.players[p + 1].ai)
    if name == "passive" or name == "wc2-passive" or name == "ai-passive" then return "passive" end
    local base = false
    for _, u in ipairs(map.units) do
      if u[2] == p then
        local k = T[ns.PUD[u[1] + 1] or ""]
        -- (an oil tanker is a worker too, but it can't build a town hall or a barracks)
        if k and (k.mainfacility or (k.worker and k.layer == "land")) then base = true; break end
      end
    end
    -- a generic "land attack" computer with no town hall and no workers can
    -- never raise the force its script waits for, so in Stratagus (and the
    -- original) it never marches on you: its soldiers hold their ground and
    -- fight whatever comes near. Human mission 2's orcs guarding Tarren Mill
    -- are this; treating them as an attacker sent them at your base early
    if GENERIC[name] then return base and GENERIC[name] or "passive" end
    if name and name ~= "script" and ns.AINAMES and ns.AINAMES[name] then return "script", name end
    -- data converted before the map's AI names were kept: a player with no
    -- town hall and no workers is a garrison; otherwise this mission's own
    -- script if it has exactly one
    if not base then return "passive" end
    if level and ns.AINAMES then
      local only, n = nil, 0
      for nm, lv in pairs(ns.AINAMES) do
        if lv == level and not nm:find("peasant") then only, n = nm, n + 1 end
      end
      if n == 1 then return "script", only end
    end
    return "land"
  end

  ---------------------------------------------------------------------------
  -- the sandbox each player's script runs in
  ---------------------------------------------------------------------------
  local envs = setmetatable({}, {__mode = "k"})   -- runtime only, rebuilt after loading a save

  local function NewEnv(G, p, sa)
    local pl = G.players[p]
    local env = {table = table, math = math, string = string, pairs = pairs, ipairs = ipairs,
                 tostring = tostring, tonumber = tonumber, type = type, unpack = unpack, select = select}
    local race = pl.race == 1 and 2 or 1
    for name, pair in pairs(ns.AIHELP or {}) do
      env[name] = function(r)
        if r == "human" then return pair[1] elseif r == "orc" then return pair[2] end
        return pair[race]
      end
    end
    env.DebugPrint, env.DebugMessage, env.print = function() end, function() end, function() end
    env.AiPlayer = function() return p end
    env.AiGetRace = function() return race == 1 and "human" or "orc" end
    env.stratagus = {gameData = {AIState = {index = sa.index, loop_index = sa.loop}}}
    env.GameCycle = 0
    env._defs = {}
    env.DefineAi = function(name, _, _, fn) env._defs[name] = fn end
    env.SetAiType = function() end
    env.Load, env.DefinePlayerTypes = function() end, function() end   -- map lines inside level08h
    env.AiPassive = function() return true end
    -- AiLoop (Wargus ai.lua, without the difficulty adjustments): run steps
    -- until one blocks; the index lives in the saved state
    env.AiLoop = function(funcs, indexes)
      local pi = p + 1
      for _ = 1, 64 do
        local i = indexes[pi] or 1
        local f = funcs[i]
        if not f then return true end
        if f() then break end
        indexes[pi] = (indexes[pi] or 1) + 1
      end
      return true
    end
    env.AiSleep = function(cycles)
      if sa.sleep or cycles == 0 then
        if (sa.sleep or 0) <= G.time then sa.sleep = nil; return false end
      else
        sa.sleep = G.time + cycles * SCRIPT_CYCLE
      end
      return true
    end
    env.AiNeed = function(kind) if kind then sa.req[#sa.req + 1] = {kind, 1} end return false end
    env.AiSet = function(kind, n)
      if not kind then return false end
      for _, r in ipairs(sa.req) do if r[1] == kind then r[2] = n; return false end end
      sa.req[#sa.req + 1] = {kind, n}
      return false
    end
    env.AiWait = function(kind)
      local have = ns.AICount(p, kind)
      local want
      for _, r in ipairs(sa.req) do if r[1] == kind then want = (want or 0) + r[2] end end
      if not want then
        if have > 0 then return false end
        return sa.upto[kind] and true or false
      end
      return have < want
    end
    env.AiForce = function(n, list, reset)
      local f = sa.forces[n] or {want = {}, units = {}, role = n == 0 and "defend" or "attack"}
      sa.forces[n] = f
      if reset then f.want = {} end
      for i = 1, #list, 2 do
        local kind, cnt = list[i], list[i + 1]
        if kind and cnt then
          kind = BaseOf(kind)
          local found
          for _, w in ipairs(f.want) do if w[1] == kind then w[2] = cnt; found = true end end
          if not found then f.want[#f.want + 1] = {kind, cnt} end
        end
      end
      f.completed = false
      return false
    end
    env.AiForceRole = function(n, role)
      sa.forces[n] = sa.forces[n] or {want = {}, units = {}}
      sa.forces[n].role = role
      return false
    end
    env.AiWaitForce = function(n)
      local f = sa.forces[n]
      return not (f and f.completed)
    end
    env.AiAttackWithForce = function(n)
      local f = sa.forces[n]
      if not f then return false end
      local units = {}
      for _, u in ipairs(f.units) do if not u.dead then units[#units + 1] = u end end
      if #units > 0 then sa.attacks[#sa.attacks + 1] = {units = units, state = "start", from = n} end
      sa.forces[n] = {want = {}, units = {}, role = f.role}
      return false
    end
    env.AiReleaseForce = function(n)
      for i = #sa.attacks, 1, -1 do if sa.attacks[i].from == n then table.remove(sa.attacks, i) end end
      return false
    end
    env.AiResearch = function(upg) if upg then sa.research[upg] = true end return false end
    env.AiUpgradeTo = function(kind) if kind then sa.upto[kind] = true end return false end
    env.AiSetCollect = function(t) sa.collect = t; return false end
    env.AiSetBuildDepots = function() return false end
    env.AiSetReserve = function() return {} end
    env.AiDump = function() end
    env.AiCheat = function() end
    env.AiSpeed = function() end
    env.AiCalc = function(num) return num end
    return env
  end

  -- units of kind (and its equivalents) the player has, finished
  function ns.AICount(p, kind, pending)
    local G = ns.state()
    local n = 0
    local eq = Equivs(kind)
    for _, u in pairs(G.units) do
      if u.owner == p and not u.dead then
        for _, k in ipairs(eq) do
          if u.kind == k and (pending or not u.building) then n = n + 1; break end
        end
        if pending then
          for _, q in ipairs(u.queue or {}) do
            for _, k in ipairs(eq) do if q.kind == k or q.upgradeTo == k then n = n + 1 end end
          end
        end
      end
    end
    return n
  end

  local function Script(G, p, st)
    local sa = st.sa
    local env = envs[sa]
    if env then return env end
    local lv = ns.AINAMES and ns.AINAMES[sa.name]
    local chunk = lv and ns.AIMISSION and ns.AIMISSION[lv]
    if not chunk then return nil end
    env = NewEnv(G, p, sa)
    -- the chunk's first line, setfenv(1, env), rebinds the chunk itself: put the real
    -- globals back each time, or the next AI (second player, restart, load) can't run it
    setfenv(chunk, getfenv(0))
    local ok = pcall(chunk, env)
    if not ok then return nil end
    env._main = env._defs[sa.name]
    envs[sa] = env
    return env
  end

  function ns.AIScriptSetup(G, p, st, name)
    st.sa = {name = name, index = {}, loop = {}, req = {}, upto = {}, research = {}, forces = {}, attacks = {}}
    for i = 1, 16 do st.sa.index[i], st.sa.loop[i] = 1, 1 end
    local env = Script(G, p, st)
    if not env or not env._main then st.sa = nil; return false end
    if env._main == env.AiPassive then st.sa = nil; G.players[p].passive = true; G.players[p].aiKind = "passive" end
    return true
  end

  ---------------------------------------------------------------------------
  -- land / sea regions, for "can these units get there"
  ---------------------------------------------------------------------------
  local function Regions(G)
    if G.regionsT and G.time - G.regionsT < 20 and G.regions and G.regionsVer == G.terrainVer then return G.regions end
    local W, H = G.w, G.h
    local reg, n = {}, 0
    local function kindOf(i)
      local t = G.terr[i]
      if t == "L" or t == "C" then return "land" elseif t == "W" then return "sea" end
    end
    for i = 1, W * H do
      if not reg[i] and kindOf(i) then
        n = n + 1
        local kd = kindOf(i)
        local stack = {i}
        reg[i] = n
        while #stack > 0 do
          local j = stack[#stack]; stack[#stack] = nil
          local x, y = (j - 1) % W, floor((j - 1) / W)
          for dy = -1, 1 do for dx = -1, 1 do
            local xx, yy = x + dx, y + dy
            if xx >= 0 and yy >= 0 and xx < W and yy < H then
              local k = yy * W + xx + 1
              if not reg[k] and kindOf(k) == kd then reg[k] = n; stack[#stack + 1] = k end
            end
          end end
        end
      end
    end
    G.regions, G.regionsT, G.regionsVer = reg, G.time, G.terrainVer
    return reg
  end
  local function RegionAt(G, x, y)
    if x < 0 or y < 0 or x >= G.w or y >= G.h then return nil end
    return Regions(G)[floor(y) * G.w + floor(x) + 1]
  end
  -- regions touching a unit or building (the tiles around it)
  local function TouchRegions(G, t)
    local x0, y0, x1, y1 = ns.Rect(t)
    local set = {}
    for y = y0 - 1, y1 + 1 do for x = x0 - 1, x1 + 1 do
      local r = RegionAt(G, x, y)
      if r then set[r] = true end
    end end
    local r = RegionAt(G, t.x, t.y)
    if r then set[r] = true end
    return set
  end

  local function Reachable(G, u, t)
    if u.k.layer == "air" then return true end
    local r = RegionAt(G, u.x, u.y)
    return r and TouchRegions(G, t)[r] or false
  end

  local function Enemy(G, p, o)
    return not o.dead and not o.hidden and ns.Enemies(p, o.owner) and not G.players[o.owner].neutral
  end

  -- Stratagus AiForceEnemyFinder: land forces go for buildings they can
  -- reach, ships and flyers for anything
  local function FindTarget(G, p, units, buildingsFirst)
    local cx, cy, n = 0, 0, 0
    for _, u in ipairs(units) do if not u.dead then cx, cy, n = cx + u.x, cy + u.y, n + 1 end end
    if n == 0 then return nil end
    cx, cy = cx / n, cy / n
    local lead
    for _, u in ipairs(units) do if not u.dead and u.k.canAttack then lead = u; break end end
    lead = lead or units[1]
    local best, bd
    for pass = 1, 2 do
      for _, o in pairs(G.units) do
        if Enemy(G, p, o) and (pass == 2 or not buildingsFirst or o.k.building) and ns.CanTarget(lead, o)
           and Reachable(G, lead, o) then
          local d = (o.x - cx) ^ 2 + (o.y - cy) ^ 2
          if not bd or d < bd then best, bd = o, d end
        end
      end
      if best then return best end
    end
    -- walled off: break through the wall nearest the enemy (Stratagus AiFindWall)
    if lead.k.layer == "land" and lead.k.cantargetland then return ns.AIWallInTheWay(G, p, lead, cx, cy) end
  end

  -- regions with walls counted as ground: who could reach whom once walls fall
  local function WallRegions(G)
    if G.wregions and G.wregionsVer == G.terrainVer and G.time - (G.wregionsT or -99) < 20 then return G.wregions end
    local W, H = G.w, G.h
    local reg, n = {}, 0
    local function land(i) local t = G.terr[i]; return t == "L" or t == "C" or t == "X" end
    for i = 1, W * H do
      if not reg[i] and land(i) then
        n = n + 1
        local stack = {i}
        reg[i] = n
        while #stack > 0 do
          local j = stack[#stack]; stack[#stack] = nil
          local x, y = (j - 1) % W, floor((j - 1) / W)
          for dy = -1, 1 do for dx = -1, 1 do
            local xx, yy = x + dx, y + dy
            if xx >= 0 and yy >= 0 and xx < W and yy < H then
              local k = yy * W + xx + 1
              if not reg[k] and land(k) then reg[k] = n; stack[#stack + 1] = k end
            end
          end end
        end
      end
    end
    G.wregions, G.wregionsVer, G.wregionsT = reg, G.terrainVer, G.time
    return reg
  end

  function ns.AIWallInTheWay(G, p, lead, cx, cy)
    local W = G.w
    local reg, wreg = Regions(G), WallRegions(G)
    local li = floor(lead.y) * W + floor(lead.x) + 1
    local mine, wmine = reg[li], wreg[li]
    if not mine then return nil end
    -- the nearest enemy that walls alone keep us from
    local foe, fd
    for _, o in pairs(G.units) do
      if Enemy(G, p, o) and o.k.layer ~= "air" then
        local oi = floor(o.y) * W + floor(o.x) + 1
        if wreg[oi] == wmine and reg[oi] ~= mine then
          local d = (o.x - cx) ^ 2 + (o.y - cy) ^ 2
          if not fd or d < fd then foe, fd = o, d end
        end
      end
    end
    if not foe then return nil end
    -- a wall on our side (next to ground we can stand on), closest to that enemy
    local best, bd
    for i = 1, W * G.h do
      if G.terr[i] == "X" and wreg[i] == wmine then
        local x, y = (i - 1) % W, floor((i - 1) / W)
        local ours = false
        for dy = -1, 1 do for dx = -1, 1 do
          local xx, yy = x + dx, y + dy
          if xx >= 0 and yy >= 0 and xx < W and yy < G.h and reg[yy * W + xx + 1] == mine then ours = true end
        end end
        if ours then
          local d = (x + 0.5 - foe.x) ^ 2 + (y + 0.5 - foe.y) ^ 2
          if not bd or d < bd then best, bd = i, d end
        end
      end
    end
    if not best then return nil end
    return ns.WallTarget((best - 1) % W, floor((best - 1) / W))
  end

  ---------------------------------------------------------------------------
  -- attacks: rally near the target, attack, find the next target, go home
  ---------------------------------------------------------------------------
  local function Alive(list)
    local out = {}
    for _, u in ipairs(list) do if not u.dead then out[#out + 1] = u end end
    return out
  end

  local function LandingSpot(G, target, seaRegion)
    -- a water tile in the transports' sea next to land the target's on
    local want = TouchRegions(G, target)
    local best, bd, bw
    local W = G.w
    for i, r in pairs(Regions(G)) do
      if r == seaRegion then
        local x, y = (i - 1) % W, floor((i - 1) / W)
        for dy = -1, 1 do for dx = -1, 1 do
          local lr = RegionAt(G, x + dx, y + dy)
          if lr and want[lr] and G.terr[(y + dy) * W + x + dx + 1] ~= "W" then
            local d = (x - target.x) ^ 2 + (y - target.y) ^ 2
            if not bd or d < bd then best, bd, bw = {x + dx, y + dy}, d, {x, y} end
          end
        end end
      end
    end
    return best, bw
  end

  local function UpdateAttack(G, p, a, home)
    a.units = Alive(a.units)
    if #a.units == 0 then return false end
    local fighters, ships, transports, flyers, land = {}, {}, {}, {}, {}
    for _, u in ipairs(a.units) do
      if u.k.transporter then transports[#transports + 1] = u
      elseif u.k.layer == "sea" then ships[#ships + 1] = u
      elseif u.k.layer == "air" then flyers[#flyers + 1] = u
      else land[#land + 1] = u end
      if u.k.canAttack then fighters[#fighters + 1] = u end
    end
    if a.target and (a.target.dead or a.target.hidden) then a.target = nil; a.state = "next" end
    if a.state == "start" or a.state == "next" then
      local t = FindTarget(G, p, #land > 0 and land or a.units, #land > 0)
      if not t and #land > 0 and #transports > 0 then
        -- across the water: Stratagus PlanAttack with transporters
        local any
        for _, o in pairs(G.units) do if Enemy(G, p, o) and o.k.building then any = o; break end end
        if any then
          local spot = LandingSpot(G, any, RegionAt(G, transports[1].x, transports[1].y))
          local sea = RegionAt(G, transports[1].x, transports[1].y)
          local cx, cy = 0, 0
          for _, u in ipairs(land) do cx, cy = cx + u.x, cy + u.y end
          local beach, water = LandingSpot(G, {x = cx / #land, y = cy / #land, k = land[1].k, size = 1}, sea)
          if spot and beach then
            a.state, a.target, a.landing, a.boardT = "board", any, spot, G.time
            a.beach, a.pickup = beach, water
            for _, t in ipairs(transports) do ns.Order(t, {type = "move", tx = water[1], ty = water[2]}) end
            for _, u in ipairs(land) do ns.Order(u, {type = "move", tx = beach[1], ty = beach[2]}) end
          end
        end
        if a.state ~= "board" then a.state = "home" end
      elseif not t and #ships + #flyers > 0 then
        t = FindTarget(G, p, #ships > 0 and ships or flyers, false)
      end
      if t then
        a.target = t
        if a.state == "start" and #land > 0 then
          -- rally point: a little short of the target, on the way
          local cx, cy = 0, 0
          for _, u in ipairs(land) do cx, cy = cx + u.x, cy + u.y end
          cx, cy = cx / #land, cy / #land
          local dx, dy = t.x - cx, t.y - cy
          local d = math.sqrt(dx * dx + dy * dy)
          if d > 16 then
            local rx, ry = floor(t.x - dx / d * 10), floor(t.y - dy / d * 10)
            local fx, fy = ns.FindFreeNear(rx, ry, 6, "land")
            if fx then
              a.rally, a.state, a.rallyT = {fx, fy}, "rally", G.time
              for _, u in ipairs(land) do ns.Order(u, {type = "move", tx = fx, ty = fy}) end
              for _, u in ipairs(ships) do ns.Order(u, {type = "attackmove", tx = floor(t.x), ty = floor(t.y)}) end
              for _, u in ipairs(flyers) do ns.Order(u, {type = "attackmove", tx = floor(t.x), ty = floor(t.y)}) end
              return true
            end
          end
        end
        a.state = "attack"
        for _, u in ipairs(a.units) do
          if t.wall and not u.k.transporter and u.k.canAttack and ns.CanTarget(u, t) then
            -- a wall in the way: knock it down (anyone attacked meanwhile still fights back)
            ns.Order(u, {type = "attack", target = t})
          elseif not u.k.transporter and u.k.canAttack then ns.Order(u, {type = "attackmove", tx = floor(t.x), ty = floor(t.y)})
          elseif not u.k.transporter then ns.Order(u, {type = "move", tx = floor(t.x), ty = floor(t.y)}) end
        end
      elseif a.state ~= "board" then
        a.state = "home"
      end
    elseif a.state == "rally" then
      local there = 0
      for _, u in ipairs(land) do
        if math.abs(u.x - a.rally[1]) + math.abs(u.y - a.rally[2]) < 6 or not u.order then there = there + 1 end
      end
      if there >= #land * 0.75 or G.time - a.rallyT > 40 then
        a.state = "attack"
        for _, u in ipairs(a.units) do
          if u.k.canAttack and not u.k.transporter then
            ns.Order(u, {type = "attackmove", tx = floor(a.target.x), ty = floor(a.target.y)})
          end
        end
      end
    elseif a.state == "attack" then
      local busy = false
      for _, u in ipairs(a.units) do if u.order and not u.k.transporter then busy = true; break end end
      if not busy then a.state = "next" end
    elseif a.state == "board" then
      local loaded, space = true, false
      for _, u in ipairs(land) do
        if not (u.inside and u.inside.k.transporter) then
          loaded = false
          if not u.order or u.order.type ~= "board" then
            -- board a transport that has reached the beach (Wargus: the ship comes to the troops)
            local tr
            for _, t in ipairs(transports) do
              if #(t.cargo or {}) < (t.k.capacity or 6) and not t.order and ns.Dist(t, u) < 8 then tr = t; space = true; break end
            end
            if tr then ns.Order(u, {type = "board", transport = tr})
            elseif not u.order and a.beach and ns.Dist(u, {x = a.beach[1] + 0.5, y = a.beach[2] + 0.5, k = u.k, size = 1}) > 4 then
              ns.Order(u, {type = "move", tx = a.beach[1], ty = a.beach[2]})
            end
          end
        end
      end
      for _, t in ipairs(transports) do
        if not t.order and a.pickup and ns.Dist(t, {x = a.pickup[1] + 0.5, y = a.pickup[2] + 0.5, k = t.k, size = 1}) > 3 then
          ns.Order(t, {type = "move", tx = a.pickup[1], ty = a.pickup[2]})
        end
      end
      if loaded or G.time - a.boardT > 120 then
        a.state = "sail"
        for _, t in ipairs(transports) do
          if t.cargo and #t.cargo > 0 then ns.Order(t, {type = "unload", tx = a.landing[1], ty = a.landing[2]}) end
        end
      end
    elseif a.state == "sail" then
      local carrying = false
      for _, t in ipairs(transports) do if t.cargo and #t.cargo > 0 then carrying = true end end
      if not carrying then
        local h = home
        for _, t in ipairs(transports) do
          if h then ns.Order(t, {type = "move", tx = floor(h.x), ty = floor(h.y)}) end
        end
        a.units = Alive(land)
        a.state = "next"
      end
    elseif a.state == "home" then
      if home then
        for _, u in ipairs(a.units) do
          if not u.order and ns.Dist(u, home) > 10 then ns.Order(u, {type = "move", tx = floor(home.x), ty = floor(home.y) + 4}) end
        end
      end
      return false
    end
    return true
  end

  ---------------------------------------------------------------------------
  -- the per-second managers
  ---------------------------------------------------------------------------
  local function Producers(G, p, kind)
    local out = {}
    for _, b in pairs(G.units) do
      if b.owner == p and not b.dead and b.k.building and not b.building and not b.upgrading then
        for _, btn in ipairs(ns.ButtonsFor(b.kind)) do
          if btn.action == "train-unit" and btn.value == kind then out[#out + 1] = b; break end
        end
      end
    end
    return out
  end

  function ns.AIScriptThink(p, st)
    local G = ns.state()
    local pl = G.players[p]
    local sa = st.sa
    local env = Script(G, p, st)
    if not env or not env._main then st.sa = nil; return end
    env.GameCycle = floor(G.time / SCRIPT_CYCLE)
    -- 1. advance the script
    local ok, err = pcall(env._main)
    if not ok then
      G.errs = G.errs or {}
      if not G.errs[err] then G.errs[err] = true; local h = geterrorhandler and geterrorhandler(); if h then h(err) end end
    end

    local RR = ns.RACE[pl.race == 1 and 1 or 0]
    local hall, workers, idleW, mines, army, buildings = nil, {}, {}, {}, {}, {}
    local inForce = {}
    for n, f in pairs(sa.forces) do
      f.units = Alive(f.units)
      for _, u in ipairs(f.units) do inForce[u] = n end
    end
    for _, a in ipairs(sa.attacks) do for _, u in ipairs(a.units) do if not u.dead then inForce[u] = "attack" end end end
    for _, u in pairs(G.units) do
      if not u.dead then
        if u.owner == p then
          if u.k.mainfacility and not u.building then hall = hall or u end
          if u.k.building then buildings[#buildings + 1] = u
          elseif u.k.worker and u.k.layer == "land" then
            workers[#workers + 1] = u
            if not u.order and not u.hidden then idleW[#idleW + 1] = u end
          elseif u.k.worker then
            if not u.order then
              local plat
              for _, b in ipairs(buildings) do if b.k.platform and not b.building then plat = b end end
              if not plat then for _, b in pairs(G.units) do if b.owner == p and b.k.platform and not b.building and not b.dead then plat = b; break end end end
              if plat then ns.Order(u, {type = "harvest", res = "oil", src = plat}) end
            end
          else
            army[#army + 1] = u
            if u.k.spells then CastAI(G, u, p) end
          end
        elseif u.k.mine then
          mines[#mines + 1] = u
        end
      end
    end
    local home = hall or buildings[1] or workers[1]

    -- 2. forces take free units of the types they want (in force order)
    for n = 0, FORCES - 1 do
      local f = sa.forces[n]
      if f and #f.want > 0 then
        local done = true
        for _, w in ipairs(f.want) do
          local have = 0
          local eq = Equivs(w[1])
          for _, u in ipairs(f.units) do for _, k in ipairs(eq) do if u.kind == k then have = have + 1; break end end end
          if have < w[2] then
            for _, u in ipairs(army) do
              if have >= w[2] then break end
              if not inForce[u] and not u.building then
                for _, k in ipairs(eq) do
                  if u.kind == k then f.units[#f.units + 1] = u; inForce[u] = n; have = have + 1; break end
                end
              end
            end
          end
          if have < w[2] then done = false end
        end
        f.completed = done
      end
    end

    -- 3. attacks in progress
    for i = #sa.attacks, 1, -1 do
      if not UpdateAttack(G, p, sa.attacks[i], home) then table.remove(sa.attacks, i) end
    end

    -- 4. home defence: everything not attacking answers an intruder
    if home then
      local threat
      for _, o in pairs(G.units) do
        if Enemy(G, p, o) and not o.k.building then
          for _, b in ipairs(buildings) do
            if math.abs(o.x - b.x) < 9 and math.abs(o.y - b.y) < 9 then threat = o; break end
          end
          if threat then break end
        end
      end
      if threat then
        for _, u in ipairs(army) do
          if inForce[u] ~= "attack" and u.k.canAttack and ns.CanTarget(u, threat) and not u.order
             and ns.Dist(u, threat) < 24 and Reachable(G, u, threat) then
            ns.Order(u, {type = "attackmove", tx = floor(threat.x), ty = floor(threat.y)})
          end
        end
      end
    end

    -- 5. what the script asked for, minus what exists or is on the way
    local want = {}
    for _, r in ipairs(sa.req) do want[r[1]] = (want[r[1]] or 0) + r[2] end
    local attacking = {}
    for _, a in ipairs(sa.attacks) do for _, u in ipairs(a.units) do if not u.dead then attacking[BaseOf(u.kind)] = (attacking[BaseOf(u.kind)] or 0) + 1 end end end
    for _, f in pairs(sa.forces) do
      for _, w in ipairs(f.want) do want[w[1]] = (want[w[1]] or 0) + w[2] end
    end
    for kind, n in pairs(want) do
      if attacking[kind] and not T[kind].building then want[kind] = n + attacking[kind] end
    end
    -- food first (Stratagus AiRequestSupply)
    if pl.used >= pl.supply - 1 then want[RR.farm] = math.max(want[RR.farm] or 0, ns.AICount(p, RR.farm, true) + 1) end

    local function Build(kind)
      if not T[kind] or not Try(p, kind) then return end
      local k = T[kind]
      local cx, cy = home and floor(home.x) or 0, home and floor(home.y) or 0
      local bx, by
      if k.platform then bx, by = ns.FindBuildSpot(kind, cx, cy, 0, 0, p)
      else bx, by = ns.FindBuildSpot(kind, cx + 1, cy + 1, k.mainfacility and 3 or 4, k.shorebuilding and 30 or 18, p) end
      if not bx then return end
      local builder
      if k.platform then
        for _, u in pairs(G.units) do if u.owner == p and u.k.worker and u.k.layer == "sea" and not u.dead then builder = u; break end end
      else
        builder = tremove(idleW)
        if not builder then
          for _, c in ipairs(workers) do
            if not c.hidden and not c.carry and c.order and c.order.type == "harvest" then builder = c; break end
          end
        end
      end
      if builder then ns.Order(builder, {type = "build", kind = kind, tx = bx, ty = by}); return true end
    end
    local building = false
    for _, b in ipairs(buildings) do if b.building then building = true end end
    -- buildings one at a time, in the order asked; then units
    local order = {}
    for _, r in ipairs(sa.req) do order[#order + 1] = r[1] end
    for _, f in pairs(sa.forces) do for _, w in ipairs(f.want) do order[#order + 1] = w[1] end end
    if want[RR.farm] then table.insert(order, 1, RR.farm) end
    local seen = {}
    for _, kind in ipairs(order) do
      if not seen[kind] and T[kind] then
        seen[kind] = true
        local short = (want[kind] or 0) - ns.AICount(p, kind, true)
        if short > 0 then
          local k = T[kind]
          if k.building then
            if not building and Build(kind) then building = true end
          else
            for _, b in ipairs(Producers(G, p, kind)) do
              if short <= 0 then break end
              if #b.queue == 0 and Try(p, kind) and ns.Train(b, kind) then short = short - 1 end
            end
          end
        end
      end
    end
    -- town hall / tower upgrades and research the script asked for
    for kind in pairs(sa.upto) do
      if ns.AICount(p, kind, true) == 0 then
        for _, b in ipairs(buildings) do
          if not b.building and #b.queue == 0 then
            for _, btn in ipairs(ns.ButtonsFor(b.kind)) do
              if btn.action == "upgrade-to" and btn.value == kind and Try(p, kind) then ns.UpgradeTo(b, kind) end
            end
          end
        end
      end
    end
    for upg in pairs(sa.research) do
      if not ns.HasUpgrade(p, upg) then
        for _, b in ipairs(buildings) do
          if not b.building and #b.queue == 0 then
            for _, btn in ipairs(ns.ButtonsFor(b.kind)) do
              if btn.action == "research" and btn.value == upg and Try(p, upg) then ns.Research(b, upg) end
            end
          end
        end
      end
    end

    -- 6. workers: finish orphaned buildings, then gold / wood (AiSetCollect)
    for _, b in ipairs(buildings) do
      if b.building and not (b.builder and not b.builder.dead) and #idleW > 0 then
        ns.Order(tremove(idleW), {type = "resume", site = b})
      end
    end
    local mine
    if home then for _, m in ipairs(mines) do if not mine or ns.Dist(home, m) < ns.Dist(home, mine) then mine = m end end end
    local nGold, nWood = 0, 0
    for _, w in ipairs(workers) do
      if w.order and w.order.type == "harvest" then if w.order.res == "gold" then nGold = nGold + 1 else nWood = nWood + 1 end end
    end
    local c = sa.collect or {0, 50, 50}
    local gw, ww = c[2] or 50, c[3] or 50
    for _, w in ipairs(idleW) do
      local wantGold = mine and gw > 0 and (ww == 0 or nGold * ww <= nWood * gw)
      if wantGold then ns.Order(w, {type = "harvest", res = "gold", src = mine}); nGold = nGold + 1
      else
        local fx, fy = ns.NearestForest(home and floor(home.x) or floor(w.x), home and floor(home.y) or floor(w.y), 45)
        if fx then ns.Order(w, {type = "harvest", res = "wood", tx = fx, ty = fy}); nWood = nWood + 1
        elseif mine then ns.Order(w, {type = "harvest", res = "gold", src = mine}) end
      end
    end
  end
end

---------------------------------------------------------------------------
-- save / load (stored in SavedVariables; survives /reload and logout)
---------------------------------------------------------------------------
local SKIP = {k=true, tex=true, mtex=true, ftex=true, path=true}

local function Pack(v, depth)
  if type(v) ~= "table" then
    if type(v) == "function" then return nil end
    return v
  end
  if v.id and v.kind and v.k and depth > 0 then return {__u=v.id} end
  if depth > 6 then return nil end
  local out = {}
  for k, x in pairs(v) do
    if not SKIP[k] and type(x) ~= "function" then out[k] = Pack(x, depth + 1) end
  end
  return out
end

local function Unpack(v, units)
  if type(v) ~= "table" then return v end
  if v.__u then return units[v.__u] end
  for k, x in pairs(v) do v[k] = Unpack(x, units) end
  return v
end

function ns.SaveGame()
  local G = ns.state()
  if not G or G.over then return nil end
  local s = {map=G.mapName, time=G.time, nextId=G.nextId, human=G.human, level=G.level, speed=G.speed, fog=G.fog,
             camX=G.camX, camY=G.camY, units={}, players={}, aiState={}, tiles={}, explored={}, kit=G.kit}
  for id, e in pairs(G.units) do
    if not e.dead then s.units[#s.units + 1] = Pack(e, 0) end
  end
  for p = 0, 15 do s.players[p + 1] = Pack(G.players[p], 1) end
  for p, st in pairs(G.aiState) do s.aiState[#s.aiState + 1] = {p=p, st=Pack(st, 1)} end
  for i, g in pairs(G.changedTiles) do s.tiles[#s.tiles + 1] = {i, g, G.terr[i], G.wallHP and G.wallHP[i]} end
  local bits = {}
  for i = 1, G.w * G.h do bits[i] = G.explored[i] and "1" or "0" end
  s.explored = table.concat(bits)
  return s
end

-- saves are plain data (no cycles); loading builds the game from a copy, so the
-- stored save stays intact and can be loaded again
local function Copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = Copy(x) end
  return out
end

function ns.LoadGame(s, maps)
  s = Copy(s)
  local map
  for _, m in ipairs(maps or {}) do if m.name == s.map then map = m; break end end
  if not map then return nil, "The saved map is no longer available." end
  local G = BlankState(map, {speed=s.speed, fog=s.fog})
  ns.setState(G)
  G.time, G.nextId, G.human, G.level = s.time, s.nextId, s.human, s.level
  G.camX, G.camY = s.camX, s.camY
  for p = 0, 15 do
    G.players[p] = s.players[p + 1] or {id=p, gold=0, wood=0, oil=0, upgrades={}, mods={}, start={-1, -1}}
    G.players[p].color = ns.COLORS[p % 8]
  end
  for _, t in ipairs(s.tiles or {}) do
    G.gfx[t[1]] = t[2]; G.terr[t[1]] = t[3] or "L"; G.changedTiles[t[1]] = t[2]
    if t[4] then G.wallHP = G.wallHP or {}; G.wallHP[t[1]] = t[4] end
  end
  for _, u in ipairs(s.units) do
    u.k = T[u.kind]
    if u.k then G.units[u.id] = u end
  end
  for _, u in pairs(G.units) do Unpack(u, G.units) end
  -- rebuild occupancy
  for _, u in pairs(G.units) do
    if u.k.building and not u.rubble then
      for dy = 0, u.k.size - 1 do for dx = 0, u.k.size - 1 do
        local x, y = u.tx + dx, u.ty + dy
        if x < G.w and y < G.h then G.occ[y * G.w + x + 1] = u end
      end end
    end
  end
  for _, a in ipairs(s.aiState or {}) do G.aiState[a.p] = Unpack(a.st, G.units) end
  local ex = s.explored or ""
  for i = 1, #ex do if ex:sub(i, i) == "1" then G.explored[i] = true end end
  local level = LevelKey(map)
  -- saves from before computer behaviour was read from the map
  for p = 0, 14 do
    local pl = G.players[p]
    if pl.ai and pl.aiKind == nil then
      local kind = ns.ResolveAI(map, p, level, level and ns.CAMPAIGNS and ns.CAMPAIGNS[level] and true)
      -- (a mission script can't pick up halfway through an old save: generic AI)
      pl.aiKind = kind == "script" and "land" or kind
      pl.passive = (pl.aiKind == "passive") or nil
    end
  end
  G.kit = s.kit   -- (a lore mission's fired events and fallen heroes)
  if level and ns.CAMPAIGNS and ns.CAMPAIGNS[level] then
    G.triggers = {}
    for _, t in ipairs(ns.CAMPAIGNS[level].triggers) do
      local ok, fn = pcall(t.build, ns.CampaignAPI)
      if ok and fn then tinsert(G.triggers, {fn=fn, action=t.action}) end
    end
  end
  -- (games saved before every caster knew its first spell)
  for p = 0, 15 do
    if G.players[p] then
      for _, upg in ipairs({"upgrade-holy-vision", "upgrade-fireball", "upgrade-eye-of-kilrogg", "upgrade-death-coil"}) do
        if R.upgrades[upg] and not ns.HasUpgrade(p, upg) then ns.ApplyUpgrade(p, upg, true) end
      end
    end
  end
  ns.RecalcSupply()
  ns.UpdateFog()
  return G
end
