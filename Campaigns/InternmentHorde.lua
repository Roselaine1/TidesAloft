-- The Internment Years, the Orcs: Lord of the Clans (the liberation of the internment camps, 15 to 18
-- years after the Dark Portal opened). Lore as it happened, told in our own words.
-- Maps: CustomMaps/src/cc_iy_h*.txt.
local ADDON, ns = ...
local K = ns.Kit

ns.DefineUnit("unit-cc-thrall", {base = "unit-grunt", name = "Thrall", hp = 400, armor = 6, dmg = 16, standin = "orc/units/grunt", file = "campaign/thrall", hero = true})
ns.DefineUnit("unit-cc-grom", {base = "unit-beast-cry", name = "Grom Hellscream", hp = 300, standin = "orc/units/grunt", file = "campaign/grom", hero = true})
ns.DefineUnit("unit-cc-doomhammer", {base = "unit-grunt", name = "Orgrim Doomhammer", hp = 420, armor = 8, dmg = 18, standin = "orc/units/grunt", file = "campaign/doomhammer", hero = true})
ns.DefineUnit("unit-cc-drekthar", {base = "unit-death-knight", name = "Drek'Thar", hp = 200, standin = "orc/units/death_knight", file = "campaign/drekthar", hero = true})
ns.DefineUnit("unit-cc-blackmoore", {base = "unit-knight", name = "Aedelas Blackmoore", hp = 360, armor = 8, standin = "human/units/knight", file = "campaign/blackmoore", hero = true})
ns.DefineUnit("unit-cc-taretha", {base = "unit-peasant", name = "Taretha Foxton", standin = "human/units/peasant", file = "campaign/taretha"})

local ORC_ARMY = {"unit-grunt", "unit-ogre", "unit-catapult", "unit-peon"}
local function heroAt(G, kind)
  for _, e in pairs(G.units) do if e.kind == kind and not e.dead then return e end end
end
local function computer(G, p, race)
  local pl = G.players[p]
  pl.active, pl.ai, pl.aiKind, pl.passive, pl.race = true, true, "passive", true, race
  G.aiState[p] = G.aiState[p] or {nextThink = 0, nextAttack = 1e9, wave = 0}
end

-- 1. Escape from Durnholde
ns.DefineMission("cc_iy_h1", {
  title = "Escape from Durnholde",
  objectives = {"-Get Thrall out of Durnholde Keep", "-Reach the cave in the hills to the north-east", "-Thrall must survive"},
  briefing = "Aedelas Blackmoore, chief warden of the internment camps, found an orc infant among his dead parents and "
    .. "raised him in Durnholde Keep as a slave and a gladiator. He named him Thrall.\n\n"
    .. "Thrall is grown now, and he has had enough. Taretha Foxton, the one human in Durnholde who ever treated him as a "
    .. "friend, has promised a distraction. When it comes, slip out of the keep and make for the cave in the hills, "
    .. "where she will meet you with supplies. Thrall can fight, but not the whole garrison, and the north gate is watched.",
  units = {}, heroes = {"unit-cc-thrall"},
  setup = function(G)
    K.Spawn(G, "unit-cc-thrall", 0, 36, 36)
    K.Spawn(G, "unit-cc-taretha", 15, 58, 12)
  end,
  events = {
    {when = function(api, G) return K.Time(G) > 3 end, run = function(G)
      K.Say(G, "Shouts from the stables: Taretha's diversion. The guards by the gate run to see.")
      for _, e in pairs(G.units) do
        if e.owner == 1 and not e.dead and e.kind == "unit-footman" and e.y > 36 then ns.Order(e, {type = "move", tx = 14, ty = 46}) end
      end
    end},
    -- (the north gate is watched: run past it and the alarm goes up, and riders cut the road to the hills)
    {when = function(api, G) return K.Near(G, "unit-cc-thrall", 46, 20, 9) end, run = function(G)
      K.Say(G, "A horn on the north wall: the guards have seen you. Riders are cutting the road to the hills!")
      K.Raid(G, 1, {"unit-knight", "unit-knight", "unit-knight"}, 54, 9, 57, 12)
    end},
  },
  victory = function(api) return function() return K.Near(ns.state(), "unit-cc-thrall", 57, 12, 3) end end,
})

-- 2. The Warsong
ns.DefineMission("cc_iy_h2", {
  title = "The Warsong",
  objectives = {"-Escape the camp", "-Find Grom Hellscream in the hills to the north-east", "-Beat off Blackmoore's riders", "-Thrall must survive"},
  briefing = "Free at last, Thrall went looking for his own people, and was caught and thrown into an internment camp "
    .. "like any other orc. The orcs here barely lift their heads. They have forgotten how to be anything but prisoners.\n\n"
    .. "One of them still remembers a chieftain who never surrendered: Grom Hellscream of the Warsong clan, still free in "
    .. "the hills. And word has come that Blackmoore is on his way, looking for his runaway gladiator.",
  units = {}, heroes = {"unit-cc-thrall"},
  setup = function(G)
    K.Spawn(G, "unit-cc-thrall", 0, 16, 46)
    K.Spawn(G, "unit-cc-grom", 2, 51, 10)
  end,
  events = {
    {when = function(api, G) return K.Time(G) > 20 end, run = function(G)
      K.Say(G, "Horses at the gate: Blackmoore has come for you, and his riders are on your trail.")
      local t = heroAt(G, "unit-cc-thrall")
      for i, kind in ipairs({"unit-cc-blackmoore", "unit-knight", "unit-knight"}) do
        local e = K.Spawn(G, kind, 1, 9 + i * 2, 55)
        if e and t then ns.Order(e, {type = "attack", target = t}) end
      end
    end},
    {when = function(api, G) return K.Alive(G, "unit-cc-grom") end, run = function(G)
      K.Say(G, "Grom Hellscream laughs at the riders on Thrall's heels. The Warsong take up their axes.")
      for _, e in pairs(G.units) do if e.owner == 2 and not e.dead then e.owner, e.rescued, e.order = G.human, true, nil end end
    end},
    -- (Blackmoore is no fighter when it goes badly: hurt, he rides back to Durnholde)
    {when = function(api, G) local b = heroAt(G, "unit-cc-blackmoore"); return b and b.hp < b.k.hp * 0.5 end, run = function(G)
      K.Say(G, "Blackmoore wheels his horse and rides for Durnholde, cursing.")
      G.kit.scripted["unit-cc-blackmoore"] = true
      local b = heroAt(G, "unit-cc-blackmoore"); if b then ns.Kill(b, true) end   -- (gone from the field, not dead)
    end},
  },
  victory = function(api) return function()
    local G = ns.state()
    return K.Alive(G, "unit-cc-grom") and G.kit.fired[1] and K.Count(G, 1, "unit-knight") == 0
  end end,
})

-- 3. The Frostwolves
local h3events = {
  {when = function(api, G) return K.Alive(G, "unit-cc-drekthar") end, run = function(G)
    K.Say(G, "The blind shaman Drek'Thar knows the cloth Thrall was wrapped in as a baby: he is Go'el, son of Durotan and Draka.")
    local t = heroAt(G, "unit-cc-thrall")
    if t then t.hp = t.k.hp end   -- (the Frostwolves take him in and nurse him back)
    K.Say(G, "A cloaked stranger mocks the Frostwolves and their new son, and challenges Thrall.")
    computer(G, 1, 1)
    K.Spawn(G, "unit-cc-doomhammer", 1, 48, 26)
  end},
  {when = function(api, G)
    local d = heroAt(G, "unit-cc-doomhammer")
    return d and d.owner == 1 and d.hp < d.k.hp * 0.7   -- (Thrall wins the duel, as he did)
  end, run = function(G)
    local d = heroAt(G, "unit-cc-doomhammer")
    K.Say(G, "Beaten, and spared, the stranger throws back his cloak. He is Orgrim Doomhammer, Warchief of the Horde.")
    K.Give(G, "unit-cc-doomhammer", G.human)
    if d then d.hp = d.k.hp end
  end},
}
-- (the cold: Thrall tires on the trek until the Frostwolves find him)
for i = 1, 14 do
  table.insert(h3events, 1, {when = function(api, G) return K.Time(G) > i * 15 and not K.Alive(G, "unit-cc-drekthar") end,
    run = function(G)
      local t = heroAt(G, "unit-cc-thrall")
      if t and t.owner == G.human then t.hp = math.max(25, t.hp - 15) end
      if i == 1 then K.Say(G, "The cold bites. Thrall is weakening; he must find shelter.") end
    end})
end
ns.DefineMission("cc_iy_h3", {
  title = "The Frostwolves",
  objectives = {"-Cross the Alterac Mountains to the Frostwolf village", "-Answer the stranger's challenge", "-Thrall must survive"},
  briefing = "Grom Hellscream taught Thrall the orcish tongue and the old ways, and told him the cloth he was found in "
    .. "bears the mark of the Frostwolf clan, exiled long ago to the Alterac Mountains.\n\n"
    .. "Thrall goes north alone, through the snow, to find them. The mountains do not care who he is.",
  units = {}, heroes = {"unit-cc-thrall", "unit-cc-doomhammer"},
  setup = function(G)
    K.Spawn(G, "unit-cc-thrall", 0, 48, 90)
    K.Spawn(G, "unit-cc-drekthar", 2, 48, 20)
  end,
  events = h3events,
  victory = function(api) return function() return K.Alive(ns.state(), "unit-cc-doomhammer") end end,
})

-- 4. The Lethargic
ns.DefineMission("cc_iy_h4", {
  title = "The Lethargic",
  objectives = {"-Free the orcs of all three camps", "-Thrall, Grom and Doomhammer must survive"},
  briefing = "Doomhammer has a plan, and Thrall is at its heart. Dressed as one more listless prisoner, Thrall slips into "
    .. "the camps and calls on the spirits in front of his people, and the orcs remember what they were.\n\n"
    .. "Three camps stand on the plains. Reach the prisoners in each and they will rise.",
  units = ORC_ARMY, heroes = {"unit-cc-thrall", "unit-cc-grom", "unit-cc-doomhammer"},
  setup = function(G)
    K.Spawn(G, "unit-cc-thrall", 0, 12, 48)
    K.Spawn(G, "unit-cc-grom", 0, 12, 46)
    K.Spawn(G, "unit-cc-doomhammer", 0, 12, 50)
  end,
  victory = function(api)
    return function()
      local G = ns.state()
      return K.Count(G, 2) + K.Count(G, 3) + K.Count(G, 4) == 0
    end
  end,
})

-- 5. Hammerfall
ns.DefineMission("cc_iy_h5", {
  title = "Hammerfall",
  objectives = {"-Take the camp in the north-eastern highlands", "-Thrall and Grom must survive"},
  briefing = "Camp after camp has fallen, and the Alliance has noticed. At the fifth camp, up in the Arathi Highlands, "
    .. "knights from Durnholde are waiting.\n\n"
    .. "Doomhammer leads the attack himself.",
  units = ORC_ARMY, heroes = {"unit-cc-thrall", "unit-cc-grom", "unit-cc-doomhammer"},
  setup = function(G)
    K.Spawn(G, "unit-cc-thrall", 0, 18, 84)
    K.Spawn(G, "unit-cc-grom", 0, 18, 82)
    K.Spawn(G, "unit-cc-doomhammer", 0, 18, 86)
  end,
  events = {
    {when = function(api, G) return K.Count(G, 1, "unit-human-barracks") == 0 end, run = function(G)
      K.Say(G, "A knight's lance finds Doomhammer. Dying, he gives Thrall his hammer and his black armor,")
      K.Say(G, "and names him Warchief of the Horde.")
      K.Kill(G, "unit-cc-doomhammer")
    end},
  },
  victory = function(api)
    return function()
      local G = ns.state()
      return G.kit and G.kit.fired[1] and K.Count(G, 1, "unit-knight") == 0 and K.Count(G, 1, "unit-stables") == 0
    end
  end,
})

-- 6. The Fall of Durnholde
ns.DefineMission("cc_iy_h6", {
  title = "The Fall of Durnholde",
  objectives = {"-Storm Durnholde Keep", "-Kill Aedelas Blackmoore", "-Thrall and Grom must survive"},
  briefing = "As Warchief, Thrall means to end the camps for good, and every camp answers to Durnholde.\n\n"
    .. "He will offer Blackmoore a parley first. Taretha is still inside those walls.",
  units = ORC_ARMY, heroes = {"unit-cc-thrall", "unit-cc-grom"},
  setup = function(G)
    K.Spawn(G, "unit-cc-thrall", 0, 40, 82)
    K.Spawn(G, "unit-cc-grom", 0, 42, 82)
    K.Spawn(G, "unit-cc-blackmoore", 1, 58, 40)
  end,
  events = {
    {when = function(api, G) return K.Time(G) > 3 end, run = function(G)
      K.Say(G, "Thrall asks for a parley. Blackmoore's answer is Taretha Foxton's death.")
      K.Say(G, "There will be no parley now.")
    end},
  },
  victory = function(api) return function() return K.Count(ns.state(), 1, "unit-cc-blackmoore") == 0 end end,
})

ns.DefineCampaign("cc_iy_horde", {title = "The Internment Years", side = "Horde", race = 1,
  missions = {"cc_iy_h1", "cc_iy_h2", "cc_iy_h3", "cc_iy_h4", "cc_iy_h5", "cc_iy_h6"}})
