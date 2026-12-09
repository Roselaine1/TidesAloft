-- The Internment Years, the Alliance: Day of the Dragon (the Battle of Grim Batol, 10 years after the
-- Dark Portal opened). Lore as it happened, told in our own words. Maps: CustomMaps/src/cc_iy_a*.txt.
local ADDON, ns = ...
local K = ns.Kit

ns.DefineUnit("unit-cc-rhonin", {base = "unit-mage", name = "Rhonin", hp = 160, standin = "human/units/mage", file = "campaign/rhonin", hero = true})
ns.DefineUnit("unit-cc-vereesa", {base = "unit-female-hero", name = "Vereesa Windrunner", standin = "human/units/elven_archer", file = "campaign/vereesa", hero = true})
ns.DefineUnit("unit-cc-falstad", {base = "unit-flying-angel", name = "Falstad Wildhammer", standin = "human/units/gryphon_rider", file = "campaign/falstad", hero = true})
ns.DefineUnit("unit-cc-krasus", {base = "unit-mage", name = "Krasus", hp = 260, armor = 4, standin = "human/units/mage", file = "campaign/krasus", hero = true})
ns.DefineUnit("unit-cc-nekros", {base = "unit-death-knight", name = "Nekros Skullcrusher", hp = 360, armor = 4, standin = "orc/units/death_knight", file = "campaign/nekros", hero = true})
ns.DefineUnit("unit-cc-alexstrasza", {base = "unit-dragon", name = "Alexstrasza", hp = 1200, armor = 10, pierce = 30, standin = "orc/units/dragon", file = "campaign/alexstrasza", hero = true})
ns.DefineUnit("unit-cc-deathwing", {base = "unit-fire-breeze", name = "Deathwing", hp = 2000, armor = 15, pierce = 35, standin = "orc/units/dragon", file = "campaign/deathwing", hero = true})
ns.DefineUnit("unit-cc-demon-soul", {base = "unit-runestone", name = "The Demon Soul", hp = 900, indestructible = nil, standin = "neutral/buildings/runestone", file = "campaign/demon_soul"})

local HUMAN_ARMY = {"unit-footman", "unit-archer", "unit-knight", "unit-dwarves", "unit-gryphon-rider", "unit-mage", "unit-peasant"}
local function done(api, kind) return api.GetPlayerData(api.GetThisPlayer(), "UnitTypesCount", kind) end
-- 1. The New Camps
ns.DefineMission("cc_iy_a1", {
  title = "The New Camps",
  objectives = {"-Build a barracks and two farms for the camp", "-Bring at least 8 orc prisoners into the camp"},
  briefing = "In the years after the Second War, the internment camps of Lordaeron have filled to bursting. "
    .. "Orcs still wander the hills, listless and hungry, and King Terenas has ordered new camps raised on the "
    .. "plains south of the Alterac Mountains. The other kingdoms grumble at the tax he has laid on them to pay for it.\n\n"
    .. "You command the garrison sent to build one. Raise a barracks and farms to feed the guards, then round up the "
    .. "orcs sheltering in the foothills to the north-east. Most will come quietly. A few still carry their axes.",
  units = {"unit-peasant", "unit-footman", "unit-archer", "unit-farm", "unit-town-hall", "unit-human-barracks",
           "unit-elven-lumber-mill", "unit-human-blacksmith"},
  victory = function(api)
    return function()
      local G = ns.state()
      if done(api, "unit-human-barracks") < 1 or done(api, "unit-farm") < 2 then return false end
      local n = 0
      for _, e in pairs(G.units) do
        if not e.dead and e.kind == "unit-peon" and e.owner == G.human and e.rescued then
          for _, b in pairs(G.units) do
            if not b.dead and b.kind == "unit-human-barracks" and b.owner == G.human and (b.x - e.x) ^ 2 + (b.y - e.y) ^ 2 <= 64 then n = n + 1; break end
          end
        end
      end
      return n >= 8
    end
  end,
})

-- 2. The Road to Khaz Modan
ns.DefineMission("cc_iy_a2", {
  title = "The Road to Khaz Modan",
  objectives = {"-Bring Rhonin through the mountain pass in the east", "-Rhonin must survive"},
  briefing = "Krasus, a mage of the Kirin Tor's inner council, has given the young Rhonin a task few would take: go "
    .. "into Khaz Modan and learn what the Dragonmaw clan is doing at Grim Batol. The Dragonmaw still hold the red "
    .. "dragonflight in chains, and while they do, the Horde is not truly beaten.\n\n"
    .. "A small escort will see Rhonin across the Wetlands to the eastern mountains. The marsh roads are watched.",
  units = HUMAN_ARMY, heroes = {"unit-cc-rhonin"},
  setup = function(G) K.Spawn(G, "unit-cc-rhonin", 0, 16, 82) end,
  events = {
    -- (the lore: a red dragon carries off Rhonin's horse and supplies; it doesn't stay to fight)
    {when = function(api, G) return K.Time(G) > 20 end, run = function(G)
      K.Say(G, "A red dragon drops out of the clouds with a Dragonmaw rider on its back.")
      K.Say(G, "It snatches up Rhonin's horse and supplies and wheels away east, toward Grim Batol.")
      for _, e in pairs(G.units) do
        if e.kind == "unit-cc-rhonin" and not e.dead then
          local d = K.Spawn(G, "unit-dragon", 1, math.floor(e.x) + 4, math.floor(e.y) - 3)
          if d then d.passing = true; ns.Order(d, {type = "move", tx = 94, ty = 4}) end
        end
      end
    end},
    {when = function(api, G) return K.Time(G) > 45 end, run = function(G)
      for _, e in pairs(G.units) do if e.passing and not e.dead then ns.Kill(e, true) end end
    end},
  },
  victory = function(api) return function() return K.Near(ns.state(), "unit-cc-rhonin", 92, 40, 4) end end,
})

-- 3. Allies of the Air
ns.DefineMission("cc_iy_a3", {
  title = "Allies of the Air",
  objectives = {"-Find Vereesa Windrunner in the woods to the north-west", "-Join Falstad's gryphon riders in the north-east",
                "-Destroy the Dragonmaw roost", "-Rhonin, Vereesa and Falstad must survive"},
  briefing = "Rhonin does not go on alone. The high elf ranger Vereesa Windrunner waits in the woods to the north-west, "
    .. "and Falstad of the Wildhammer clan has brought his gryphon riders down from their aerie to hunt the dragons "
    .. "that harry his people.\n\n"
    .. "Gather them both. Then strike the roost where the Dragonmaw keep their dragons.",
  units = HUMAN_ARMY, heroes = {"unit-cc-rhonin", "unit-cc-vereesa", "unit-cc-falstad"},
  setup = function(G)
    K.Spawn(G, "unit-cc-rhonin", 0, 6, 32)
    K.Spawn(G, "unit-cc-vereesa", 2, 12, 10)
    K.Spawn(G, "unit-cc-falstad", 2, 50, 10)
  end,
  victory = function(api)
    return function()
      local G = ns.state()
      return K.Alive(G, "unit-cc-vereesa") and K.Alive(G, "unit-cc-falstad") and K.Count(G, 1, "unit-dragon-roost") == 0
    end
  end,
})

-- 4. The Black Wing
ns.DefineMission("cc_iy_a4", {
  title = "The Black Wing",
  objectives = {"-Destroy the Dragonmaw's great hall, barracks and roost before Grim Batol", "-The black dragon is no friend of yours"},
  briefing = "Rhonin's warning has done its work. Believing an Alliance army is on the march, Nekros Skullcrusher has "
    .. "sent most of the Dragonmaw out of Grim Batol toward Dun Algaz, and the works before the fortress are thinly held.\n\n"
    .. "The dwarves of the resistance have watched Grim Batol for years, waiting for a chance like this. Strike now, "
    .. "while the clan is away. Something else has seen the opening too.",
  units = {"unit-peasant", "unit-footman", "unit-archer", "unit-dwarves", "unit-gryphon-rider", "unit-farm", "unit-town-hall",
           "unit-human-barracks", "unit-elven-lumber-mill", "unit-human-blacksmith", "unit-gryphon-aviary", "unit-inventor"},
  teams = {[3] = 3},
  setup = function(G)
    local pl = G.players[3]
    pl.active, pl.ai, pl.aiKind, pl.passive, pl.race = true, true, "passive", true, 1
    G.aiState[3] = G.aiState[3] or {nextThink = 0, nextAttack = 1e9, wave = 0}
  end,
  events = {
    {when = function(api, G) return K.Time(G) > 2 end, run = function(G)
      K.Say(G, "Most of the Dragonmaw have marched south-west for Dun Algaz. The works before Grim Batol are held by few.")
    end},
    {when = function(api, G) return K.Time(G) > 90 end, run = function(G)
      K.Say(G, "A vast black dragon falls on the Dragonmaw works. It is not here for you, but it will not spare you either.")
      K.Spawn(G, "unit-cc-deathwing", 3, 80, 30)
    end},
    {when = function(api, G) return K.Time(G) > 330 end, run = function(G)
      K.Say(G, "The black dragon rises over Grim Batol and is gone into the east. Whatever he wanted here, he has it.")
      G.kit.scripted["unit-cc-deathwing"] = true
      for _, e in pairs(G.units) do if e.kind == "unit-cc-deathwing" and not e.dead then ns.Kill(e, true) end end
    end},
  },
  victory = function(api)
    return function()
      local G = ns.state()
      return K.Count(G, 1, "unit-great-hall") == 0 and K.Count(G, 1, "unit-orc-barracks") == 0 and K.Count(G, 1, "unit-dragon-roost") == 0
    end
  end,
})

-- 5. The Battle of Grim Batol
ns.DefineMission("cc_iy_a5", {
  title = "The Battle of Grim Batol",
  objectives = {"-Break through the gate of Grim Batol", "-Destroy the Demon Soul",
                "-Rhonin, Vereesa, Falstad and Krasus must survive"},
  briefing = "With the Dragonmaw scattered, Grim Batol lies open. In its depths Nekros Skullcrusher keeps the Demon Soul, "
    .. "the artifact that holds the Dragonqueen Alexstrasza and her consorts in bondage.\n\n"
    .. "Krasus fights at Rhonin's side now, and he no longer pretends this is only the Kirin Tor's business. "
    .. "Take the gate, find the Demon Soul, and break it.",
  units = HUMAN_ARMY, heroes = {"unit-cc-rhonin", "unit-cc-vereesa", "unit-cc-falstad", "unit-cc-krasus"},
  setup = function(G)
    K.Spawn(G, "unit-cc-rhonin", 0, 7, 47)
    K.Spawn(G, "unit-cc-vereesa", 0, 7, 49)
    K.Spawn(G, "unit-cc-falstad", 0, 3, 48)
    K.Spawn(G, "unit-cc-krasus", 0, 8, 48)
    K.Spawn(G, "unit-cc-demon-soul", 1, 80, 46)
    K.Spawn(G, "unit-cc-nekros", 1, 78, 50)
  end,
  events = {
    {when = function(api, G) return K.Count(G, 1, "unit-cc-demon-soul") == 0 end, run = function(G)
      K.Say(G, "The Demon Soul shatters. Alexstrasza rises free, and her dragons turn on their masters.")
      K.Spawn(G, "unit-cc-alexstrasza", G.human, 80, 44)
      K.Give(G, "unit-dragon", G.human)
      K.Kill(G, "unit-cc-nekros")
    end},
  },
  victory = function(api)
    return function()
      local G = ns.state()
      return G.kit and G.kit.fired[1] and K.Count(G, 1, "unit-cc-nekros") == 0
    end
  end,
})

ns.DefineCampaign("cc_iy_alliance", {title = "The Internment Years", side = "Alliance", race = 0,
  missions = {"cc_iy_a1", "cc_iy_a2", "cc_iy_a3", "cc_iy_a4", "cc_iy_a5"}})
