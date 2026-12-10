-- The lore campaigns: Warcraft's own history after the Second War, told from both sides.
-- Missions register into the same tables Warcraft II's missions use (ns.CAMPAIGNS for the rules and
-- victory, TidesAloftData.texts for the briefing), under ids starting "cc_" so they never mix with
-- Warcraft II's "levelNN" missions. Their maps come from CustomMaps.lua (tools/mapgen.py).
local ADDON, ns = ...
ns.CAMPAIGNS = ns.CAMPAIGNS or {}
ns.CUSTOM = {order = {}, campaigns = {}}

-- a mission: def = {title, objectives = {...}, briefing, units = {allowed unit and upgrade kinds},
--                   research = {upgrades known from the start}, victory = fn(api) -> fn() -> bool,
--                   defeat = fn(api) -> fn() -> bool (default: you have nothing left)}
function ns.DefineMission(id, def)
  assert(id:find("^cc_"), "lore mission ids start cc_")
  local allow = {}
  local R = ns.R or {}
  -- everything off, then what this mission allows (the Wargus allow-list form)
  for kind in pairs(R.units or {}) do allow[#allow + 1] = {"one", kind, "F"} end
  for kind in pairs(R.upgrades or {}) do allow[#allow + 1] = {"one", kind, "F"} end
  for _, kind in ipairs(def.units or {}) do allow[#allow + 1] = {"one", kind, "A"} end
  -- research: "A" can be researched, "R" starts done. Unless a mission names its own, every upgrade can be
  -- researched (a building's buttons only show when you may build it), as in Warcraft II's later missions
  if def.research then
    for _, kind in ipairs(def.research) do allow[#allow + 1] = {"one", kind, "A"} end
  else
    for kind in pairs(R.upgrades or {}) do allow[#allow + 1] = {"one", kind, "A"} end
  end
  -- every Warcraft II mission starts with these spells known
  for _, kind in ipairs({"upgrade-holy-vision", "upgrade-fireball", "upgrade-eye-of-kilrogg", "upgrade-death-coil"}) do
    if (R.upgrades or {})[kind] then allow[#allow + 1] = {"one", kind, "R"} end
  end
  for _, kind in ipairs(def.researched or {}) do allow[#allow + 1] = {"one", kind, "R"} end
  local triggers = {}
  if def.victory then triggers[#triggers + 1] = {action = "ActionVictory", build = def.victory} end
  triggers[#triggers + 1] = {action = "ActionDefeat", build = def.defeat or function(api)
    return function() return api.GetPlayerData(api.GetThisPlayer(), "TotalNumUnits") == 0 end end}
  ns.CAMPAIGNS[id] = {allow = allow, triggers = triggers, custom = true,
                      setup = def.setup, events = def.events, heroes = def.heroes, teams = def.teams}
  TidesAloftData = TidesAloftData or {}
  TidesAloftData.texts = TidesAloftData.texts or {}
  TidesAloftData.texts[id] = {title = def.title, objectives = def.objectives or {}, briefing = def.briefing or ""}
end

-- a unit of the lore campaigns, built on a Warcraft II one:
-- def = {base = <unit kind>, name, hp, dmg, armor, pierce, speed, sight, range, spells,
--        file = "campaign/<name>" (Rose's sheet, when drawn), standin = <Warcraft II sprite>, hero}
-- (called before Core.lua builds the unit table, so the unit is a full unit from the start)
function ns.DefineUnit(kind, def)
  local R = ns.R
  local base = assert(R.units[def.base], "no unit " .. tostring(def.base))
  local u = {}
  for k, v in pairs(base) do u[k] = v end
  for k, v in pairs(def) do if k ~= "base" then u[k] = v end end
  if def.file then u.files = nil end
  u.standin = def.standin or base.file
  R.units[kind] = u
  return u
end

-- the mission kit: helpers for setup, events and objectives (all take the game)
local Kit = {}
ns.Kit = Kit
local function Mine(G, e) return not e.dead and e.owner == G.human end
function Kit.Time(G) return G.time - ((G.kit and G.kit.t0) or 0) end
function Kit.Alive(G, kind)
  for _, e in pairs(G.units) do if e.kind == kind and Mine(G, e) then return true end end
  return false
end
function Kit.Near(G, kind, x, y, r)
  for _, e in pairs(G.units) do
    if e.kind == kind and Mine(G, e) and (e.x - x) ^ 2 + (e.y - y) ^ 2 <= r * r then return true end
  end
  return false
end
function Kit.Count(G, player, kind)
  local n = 0
  for _, e in pairs(G.units) do if not e.dead and e.owner == player and (not kind or e.kind == kind) then n = n + 1 end end
  return n
end
function Kit.Rescued(G)
  local n = 0
  for _, e in pairs(G.units) do if Mine(G, e) and e.rescued then n = n + 1 end end
  return n
end
function Kit.Say(G, text) ns.Msg(G.human, text) end
function Kit.Spawn(G, kind, player, x, y) return ns.Spawn(kind, player, x, y, true) end
function Kit.Give(G, kind, player)
  for _, e in pairs(G.units) do if e.kind == kind and not e.dead then e.owner, e.order = player, nil end end
end
-- a band that appears at one place and attack-moves on another; returns its units
function Kit.Raid(G, player, kinds, fx, fy, tx, ty)
  local out = {}
  for i, kind in ipairs(kinds) do
    local e = ns.Spawn(kind, player, fx + (i - 1) % 3, fy + math.floor((i - 1) / 3), true)
    if e then ns.Order(e, {type = "attackmove", tx = tx, ty = ty}); out[#out + 1] = e end
  end
  return out
end
-- a death the story calls for: it doesn't count as losing a hero
function Kit.Kill(G, kind)
  if G.kit then G.kit.scripted[kind] = true end
  for _, e in pairs(G.units) do if e.kind == kind and not e.dead then ns.Kill(e) end end
end

-- at the start of a lore mission (a new game, not a loaded one)
function ns.KitStart(G, campaign)
  G.kit = {fired = {}, seen = {}, scripted = {}, t0 = G.time}
  for p, team in pairs(campaign.teams or {}) do if G.players[p] then G.players[p].team = team end end
  if campaign.setup then
    local ok, err = pcall(campaign.setup, G)
    if not ok and geterrorhandler then geterrorhandler()(err) end
  end
  for _, kind in ipairs(campaign.heroes or {}) do if Kit.Alive(G, kind) then G.kit.seen[kind] = true end end
end

-- every check: story events (each once), and a fallen hero ends the mission
function ns.KitStep(G, campaign)
  local kit = G.kit
  for i, ev in ipairs(campaign.events or {}) do
    if not kit.fired[i] then
      local ok, yes = pcall(ev.when, ns.CampaignAPI, G)
      if ok and yes then
        kit.fired[i] = true
        local ok2, err = pcall(ev.run, G, ns.CampaignAPI)
        if not ok2 and geterrorhandler then geterrorhandler()(err) end
      end
    end
  end
  for _, kind in ipairs(campaign.heroes or {}) do
    if Kit.Alive(G, kind) then kit.seen[kind] = true
    elseif kit.seen[kind] and not kit.scripted[kind] then
      ns.Msg(G.human, ((ns.T[kind] and ns.T[kind].name) or kind) .. " has fallen.")
      G.over = "defeat"
      return true
    end
  end
end

-- a campaign: def = {title, side (shown beside the title), race (0 human, 1 orc), missions = {ids in order}}
function ns.DefineCampaign(key, def)
  if not ns.CUSTOM.campaigns[key] then ns.CUSTOM.order[#ns.CUSTOM.order + 1] = key end
  ns.CUSTOM.campaigns[key] = def
end

-- which campaign a mission belongs to, and where in it
function ns.CustomCampaignOf(id)
  for _, key in ipairs(ns.CUSTOM.order) do
    for n, m in ipairs(ns.CUSTOM.campaigns[key].missions) do if m == id then return key, n end end
  end
end

-- the proof mission: a test of the campaign tools, in no campaign (started with /tides proof)
ns.DefineMission("cc_proof_01", {
  title = "Proving Grounds",
  objectives = {"-Destroy the enemy barracks"},
  briefing = "A test of the lore campaigns' tools: a map made by tools/mapgen.py, a briefing, and a victory "
    .. "rule of its own.\n\nRaise an army and destroy the barracks to the north-east.",
  units = {"unit-peasant", "unit-farm", "unit-town-hall", "unit-human-barracks", "unit-footman", "unit-archer",
           "unit-elven-lumber-mill", "unit-human-blacksmith", "upgrade-sword1", "upgrade-arrow1"},
  victory = function(api)
    return function() return api.GetPlayerData(1, "UnitTypesCount", "unit-orc-barracks") == 0 end
  end,
})
