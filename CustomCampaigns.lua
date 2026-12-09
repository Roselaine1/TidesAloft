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
  for _, kind in ipairs(def.research or {}) do allow[#allow + 1] = {"one", kind, "R"} end
  local triggers = {}
  if def.victory then triggers[#triggers + 1] = {action = "ActionVictory", build = def.victory} end
  triggers[#triggers + 1] = {action = "ActionDefeat", build = def.defeat or function(api)
    return function() return api.GetPlayerData(api.GetThisPlayer(), "TotalNumUnits") == 0 end end}
  ns.CAMPAIGNS[id] = {allow = allow, triggers = triggers, custom = true}
  TidesAloftData = TidesAloftData or {}
  TidesAloftData.texts = TidesAloftData.texts or {}
  TidesAloftData.texts[id] = {title = def.title, objectives = def.objectives or {}, briefing = def.briefing or ""}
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
