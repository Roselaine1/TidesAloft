---------------------------------------------------------------------------
-- Hold the Line: the 24 towers. Each has four upgrade paths of five tiers;
-- one path may reach tier 5 and one other tier 2. Every tier is data: a name,
-- a line of text, and effects (fx) the sim folds into the tower's stats.
-- Tier costs come from the tower's cost (x0.5, 0.9, 1.8, 4, 10) unless set.
---------------------------------------------------------------------------
local _, ns = ...
local TD = ns.TD

local function T(name, text, fx) return {name = name, text = text, fx = fx or {}} end
local function P(name, tiers, look, costMul) return {name = name, tiers = tiers, look = look, costMul = costMul} end
local function A(kind, value, range) return {kind = kind, value = value, range = range} end   -- an aura
local function E(id, t) t.id = id; return t end                                            -- a periodic trick

TD.TOWERS = {}
local function Tower(id, t) t.id = id; TD.TOWERS[id] = t end

---------------------------------------------------------------------------
Tower("archer", {name = "Elven Archer", icon = "icon-archer", unit = "unit-archer", cost = 60, role = "Fast arrows; hits flyers",
  base = {kind = "shot", baseDmg = 8, baseRate = 1.2, range = 3.6, air = true, missile = "missile-arrow"},
  paths = {
    P("Marksman", {
      T("Keen Sight", "+0.6 reach", {range = 0.6}),
      T("Piercing Arrows", "Arrows go through 2 more foes", {pierce = 2}),
      T("Elven Eyes", "Sees invisible foes", {detect = true}),
      T("Bodkin Points", "Arrows ignore 4 armor", {armorPierce = 4}),
      T("Windrunner", "Every 4th arrow hits five times as hard", {every = {n = 4, mul = 5}}),
    }),
    P("Volley", {
      T("Double Shot", "Two arrows at two foes", {shots = 1}),
      T("Triple Shot", "Three arrows", {shots = 1}),
      T("Splitting Arrows", "Each arrow splits into 2 on a hit", {frag = 2}),
      T("Quick Draw", "+30% attack speed", {rate = 0.3}),
      T("Rain of Arrows", "Every 8 s, 20 arrows on the thickest crowd", {periodic = {E("rain", {kind = "volley", every = 8, n = 20})}}),
    }),
    P("Ranger", {
      T("Steel Tips", "+6 damage", {dmg = 6}),
      T("Skyward", "+50% damage to flyers", {vs = {flying = 0.5}}),
      T("Barbed Arrows", "Hits bleed for 3 s", {bleed = {dps = 0.4, t = 3}}),
      T("Deep Wounds", "Bleeding stacks three times", {bleed = {dps = 0.4, t = 3, stacks = 3}}),
      T("Shadowstalker", "Kills any foe under 12% health outright (not bosses)", {execute = 0.12}),
    }, {tier = 3, unit = "unit-ranger"}),
    P("Scout", {
      T("Lookout", "+0.5 reach", {range = 0.5}),
      T("Signal Horn", "Towers in reach get +0.4 reach", {aura = {A("range", 0.4)}}),
      T("Watchful", "Sees invisible, and towers in reach do too", {detect = true, aura = {A("detect", 1)}}),
      T("Rally", "Towers in reach attack 10% faster", {aura = {A("speed", 0.1)}}),
      T("Eagle Eye", "Towers in 4 tiles see invisible and hit flyers", {aura = {A("detect", 1, 4), A("air", 1, 4)}}),
    }),
  }})

Tower("axe", {name = "Troll Axethrower", icon = "icon-axethrower", unit = "unit-axethrower", cost = 70, role = "Heavy axes; hits flyers",
  base = {kind = "shot", baseDmg = 13, baseRate = 0.9, range = 3.3, air = true, missile = "missile-axe"},
  paths = {
    P("Berserker", {
      T("Sharp Axes", "+6 damage", {dmg = 6}),
      T("Last Stand", "+30% speed while at half lives or less", {lowLives = 0.3}),
      T("Bloodthirst", "+3% damage per kill for 4 s, up to 10", {rage = {per = 0.03, max = 10, t = 4}}),
      T("Frenzy", "+25% attack speed", {rate = 0.25}),
      T("Berserker Rage", "Every 10 s, triple speed for 4 s", {periodic = {E("rage", {kind = "frenzy", every = 10, rate = 2, t = 4})}}),
    }, {tier = 3, unit = "unit-berserker"}),
    P("Ricochet", {
      T("Ricochet", "Axes bounce to one more foe", {bounce = 1}),
      T("Double Bounce", "Axes bounce twice; +4 damage", {bounce = 1, dmg = 4}),
      T("Hunter's Throw", "Bounces seek the toughest foe", {bounceStrong = true}),
      T("Whirling Axes", "Axes bounce four times", {bounce = 2}),
      T("Whirling Death", "Axes come back, hitting all they pass", {boomerang = true}),
    }),
    P("Headhunter", {
      T("Trophies", "+1 gold from its kills", {bountyKill = 1}),
      T("Big Game", "+30% damage to bosses", {vs = {boss = 0.3}}),
      T("Hack", "Each hit strips 2 armor (to 6)", {shred = 2, shredMax = 6}),
      T("Cleave Armor", "Strips 3 armor a hit", {shred = 1}),
      T("Zul'jin's Fury", "Hits on bosses also deal 2% of their health", {bossPct = 0.02}),
    }),
    P("Shaman", {
      T("War Drums", "Towers in reach +5% damage", {aura = {A("damage", 0.05)}}),
      T("Hex", "Hits slow 15% for 2 s", {slow = {pct = 0.15, t = 2}}),
      T("Venom", "Hits poison for 3 s", {poison = {dps = 0.3, t = 3}}),
      T("Plague", "Poison spreads when its foe dies", {poison = {dps = 0.3, t = 3, spread = true}}),
      T("Voodoo", "Hit foes take 25% more from everything", {mark = 0.25}),
    }),
  }})

Tower("guard", {name = "Guard Tower", icon = "icon-human-guard-tower", unit = "unit-human-watch-tower", cost = 90, role = "Long range, steady; hits flyers",
  base = {kind = "shot", baseDmg = 12, baseRate = 0.9, range = 4.4, air = true, missile = "missile-arrow"},
  paths = {
    P("Sentry", {
      T("High Post", "+0.5 reach and +3 damage", {range = 0.5, dmg = 3}),
      T("Higher Post", "+0.5 reach and +4 damage", {range = 0.5, dmg = 4}),
      T("Watchfires", "Sees invisible", {detect = true}),
      T("Signal Fires", "+0.5 reach, +20% speed", {range = 0.5, rate = 0.2}),
      T("Watchtower Network", "Towers in its reach see what it sees", {aura = {A("detect", 1)}}),
    }, {tier = 1, unit = "unit-human-guard-tower"}),
    P("Rapid Fire", {
      T("Crank", "+25% attack speed", {rate = 0.25}),
      T("Better Crank", "+30% attack speed", {rate = 0.3}),
      T("Twin Bolts", "Shoots two foes at once", {shots = 1}),
      T("Oiled Gears", "+30% attack speed", {rate = 0.3}),
      T("Arrow Storm", "Shoots four foes at once", {shots = 2}),
    }, {tier = 1, unit = "unit-human-guard-tower"}),
    P("Heavy Bolts", {
      T("Heavy Bolts", "+8 damage", {dmg = 8}),
      T("Steel Heads", "Bolts ignore 3 armor", {armorPierce = 3}),
      T("Armor Breaker", "+50% damage to armored foes", {vs = {armored = 0.5}}),
      T("Impact", "Hits knock foes back 0.3 tiles", {knock = 0.3}),
      T("Ironwood", "Ignores all armor and stuns 0.2 s", {ignoreArmor = true, stun = {t = 0.2}}),
    }, {tier = 3, unit = "unit-human-guard-tower-super"}),
    P("Fortified", {
      T("Quartermaster", "Upgrades in its reach cost 5% less", {aura = {A("discount", 0.05)}}),
      T("Supply Depot", "Upgrades in its reach cost 10% less", {aura = {A("discount", 0.1)}}),
      T("Lookouts", "Towers in reach +0.5 reach", {aura = {A("range", 0.5)}}),
      T("Toll", "+10 gold each wave", {goldWave = 10}),
      T("Keep", "Towers in reach +15% damage", {aura = {A("damage", 0.15)}}),
    }, {tier = 3, unit = "unit-human-guard-tower-super"}),
  }})

Tower("cannon", {name = "Cannon Tower", icon = "icon-human-cannon-tower", unit = "unit-human-cannon-tower", cost = 110, role = "Splash; can't hit flyers",
  base = {kind = "splash", baseDmg = 18, baseRate = 0.55, range = 3.8, splash = 1.0, air = false, missile = "missile-small-cannon", missileSpeed = 9},
  paths = {
    P("Big Guns", {
      T("Wider Blast", "+0.3 splash", {splash = 0.3}),
      T("Heavy Shells", "+12 damage", {dmg = 12}),
      T("Concussion", "Splash stuns 0.3 s", {splashStun = 0.3}),
      T("Bigger Blast", "+0.3 splash", {splash = 0.3}),
      T("Siege Cannon", "Shells leave burning ground for 2 s", {patch = {r = 1, dps = 0.5, t = 2}, boom = "missile-big-cannon"}),
    }, {tier = 3, unit = "unit-human-cannon-tower-super"}),
    P("Rapid Battery", {
      T("Fast Reload", "+25% attack speed", {rate = 0.25}),
      T("Faster Reload", "+30% attack speed", {rate = 0.3}),
      T("Double Shot", "Fires at two foes", {shots = 1}),
      T("Gun Crew", "+30% attack speed", {rate = 0.3}),
      T("Barrage", "Every 3 s, 6 shells at the thickest crowd", {periodic = {E("barrage", {kind = "volley", every = 3, n = 6, splash = true})}}),
    }),
    P("Shrapnel", {
      T("Shrapnel", "Shells burst into 2 fragments", {frag = 2}),
      T("More Shrapnel", "3 fragments", {frag = 1}),
      T("Razor Shards", "Fragments go through a foe", {pierce = 1}),
      T("Skyward Shrapnel", "Can aim at flyers; fragments hit them", {air = true}),
      T("Flak", "Splash hurts flyers fully", {splashAir = true}),
    }),
    P("Demolition", {
      T("Sappers' Powder", "+50% damage to armored foes", {vs = {armored = 0.5}}),
      T("Shatter", "Splash strips 2 armor", {shred = 2, shredMax = 6}),
      T("Siege Shells", "+50% damage to bosses", {vs = {boss = 0.5}}),
      T("Wide Charge", "+0.4 splash", {splash = 0.4}),
      T("Breaching Charge", "The first hit on a foe tears off all its armor", {breach = true}),
    }),
  }})

Tower("ballista", {name = "Ballista", icon = "icon-ballista", unit = "unit-ballista", cost = 120, role = "Bolts pierce every foe in a line",
  base = {kind = "pierce", baseDmg = 44, baseRate = 0.38, range = 4.6, air = false, missile = "missile-ballista-bolt"},
  paths = {
    P("Long Bolt", {
      T("Long Arms", "+0.6 reach", {range = 0.6}),
      T("Long Bolt", "Bolts fly 1.5 tiles further", {boltLen = 1.5}),
      T("Heavy Bolt", "+25% damage", {dmgMul = 0.25}),
      T("Longer Arms", "+0.6 reach", {range = 0.6}),
      T("Spear of Light", "Bolts cross the whole field", {boltLen = 30, range = 2}),
    }),
    P("Repeater", {
      T("Winch", "+30% attack speed", {rate = 0.3}),
      T("Better Winch", "+30% attack speed", {rate = 0.3}),
      T("Repeater", "+50% attack speed", {rate = 0.5}),
      T("Magazine", "+60% attack speed", {rate = 0.6}),
      T("Scorpion", "Fires rapidly", {rate = 1.5}),
    }),
    P("Barbed", {
      T("Barbs", "Hits bleed for 3 s", {bleed = {dps = 0.3, t = 3}}),
      T("Hooks", "Hits slow 20%", {slow = {pct = 0.2, t = 2}}),
      T("Serrated", "Bleeding stacks three times", {bleed = {dps = 0.3, t = 3, stacks = 3}}),
      T("Pinning Bolt", "Every 3rd bolt pins its foes for 1 s", {stun = {every = 3, t = 1}}),
      T("Harpoon", "Hits drag foes a tile back down the road", {knock = 1}),
    }),
    P("Siege Engineer", {
      T("Tempered Heads", "+50% damage to armored foes", {vs = {armored = 0.5}}),
      T("Armor Piercing", "Ignores 4 armor", {armorPierce = 4}),
      T("Giant Slayer", "+50% damage to bosses", {vs = {boss = 0.5}}),
      T("Explosive Tips", "Bolts explode at the end of their flight", {boltBoom = 1.2}),
      T("Dwarven Engineering", "+50% damage; bolts ignore shields", {dmgMul = 0.5, ignoreShield = true}),
    }),
  }})

Tower("catapult", {name = "Catapult", icon = "icon-catapult", unit = "unit-catapult", cost = 130, role = "Big, slow splash; not close or flying foes",
  base = {kind = "splash", baseDmg = 32, baseRate = 0.3, range = 5.2, splash = 1.3, minRange = 1.5, air = false,
    missile = "missile-catapult-rock", missileSpeed = 7, boom = "missile-explosion"},
  paths = {
    P("Boulder", {
      T("Bigger Rocks", "+20 damage", {dmg = 20}),
      T("Heavy Load", "+0.3 splash", {splash = 0.3}),
      T("Crushing", "Splash stuns 0.5 s", {splashStun = 0.5}),
      T("Boulders", "+40 damage", {dmg = 40}),
      T("Earthshaker", "Each hit slows all within 3 tiles 40% for 3 s", {patch = {r = 3, dps = 0, t = 3, slow = 0.4}}),
    }),
    P("Fire Pots", {
      T("Fire Pots", "Hits burn for 3 s", {burn = {dps = 0.3, t = 3}}),
      T("Burning Pitch", "Leaves burning ground for 3 s", {patch = {r = 1, dps = 0.4, t = 3}}),
      T("Sticky Fire", "Burning stacks three times", {burn = {dps = 0.3, t = 3, stacks = 3}}),
      T("Hotter Fire", "Burning hits harder", {burn = {dps = 0.5, t = 3, stacks = 3}}),
      T("Napalm", "Burning ground lasts 6 s, and fire spreads", {patch = {r = 1.5, dps = 0.6, t = 6}, burn = {dps = 0.5, t = 3, stacks = 3, spread = true}}),
    }),
    P("Scatter Shot", {
      T("Scatter", "Two extra rocks fly off each hit", {frag = 2}),
      T("Wide Scatter", "Two more", {frag = 2}),
      T("Jagged Stones", "Rocks go through 2 foes", {pierce = 2}),
      T("Quick Loader", "+30% attack speed", {rate = 0.3}),
      T("Hail of Stone", "Eight rocks fly off each hit", {frag = 4}),
    }),
    P("Long Arm", {
      T("Long Arm", "+1 reach", {range = 1}),
      T("Adjustable", "No minimum reach", {minRange = 0}),
      T("Longer Arm", "+1 reach", {range = 1}),
      T("Siege Stones", "+50% damage to bosses", {vs = {boss = 0.5}}),
      T("Trebuchet", "Reaches the whole field", {range = 30}),
    }),
  }})

Tower("barracks", {name = "Footman Barracks", icon = "icon-human-barracks", unit = "unit-human-barracks", cost = 80, nearRoad = 2.8,
  role = "Footmen hold foes on the road",
  base = {kind = "none", baseDmg = 10, range = 3, men = 2, manHp = 70, manDmg = 10},
  paths = {
    P("Shield Wall", {
      T("Shields", "+80 footman health", {manHp = 80}),
      T("Mail", "Footmen +2 armor", {manArmor = 2}),
      T("Another Shield", "+1 footman", {men = 1}),
      T("Plate", "Footmen +2 armor and +150 health", {manArmor = 2, manHp = 150}),
      T("Phalanx", "Footmen can't fall while another stands", {manImmune = true}),
    }),
    P("Swordsmen", {
      T("Sharp Swords", "+10 footman damage", {manDmg = 10}),
      T("Sweep", "Footmen hit the foes beside theirs too", {manCleave = true}),
      T("Veterans", "+20 footman damage", {manDmg = 20}),
      T("Masters", "+30 footman damage", {manDmg = 30}),
      T("Champions", "Knights instead: +60 damage, +200 health", {manDmg = 60, manHp = 200, manUnit = "unit-knight"}),
    }),
    P("Muster", {
      T("Drill", "Fallen footmen return 3 s sooner", {respawn = -3}),
      T("Recruits", "+1 footman", {men = 1}),
      T("Field Dressing", "Footmen heal 5% a second", {manHeal = 0.05}),
      T("Levy", "+1 footman", {men = 1}),
      T("Rally", "Every 8 s, two footmen charge up the road", {periodic = {E("rally", {kind = "raise", every = 8, n = 2, unit = "unit-footman", hp = 4, dmg = 1.5, life = 8})}}),
    }),
    P("Militia Archers", {
      T("Archer", "An archer behind the line shoots too", {drones = 1, drone = {mul = 1, air = false, missile = "missile-arrow"}}),
      T("Archers", "Two archers", {drones = 1}),
      T("Watchmen", "The archers see invisible", {detect = true}),
      T("Skyward", "The archers hit flyers", {drone = {mul = 1, air = true, missile = "missile-arrow"}}),
      T("Garrison", "Four archers and four footmen", {drones = 2, men = 2}),
    }),
  }})

Tower("knight", {name = "Knight", icon = "icon-knight", unit = "unit-knight", cost = 90, nearRoad = 1.8, role = "Cleaves every foe in reach; build it by the road",
  base = {kind = "melee", cleave = true, baseDmg = 18, baseRate = 1.0, range = 2.0, air = false},
  paths = {
    P("Paladin", {
      T("Blessed Blade", "+10 damage", {dmg = 10}),
      T("Lay on Hands", "Footmen and skeletons in reach heal 5% a second", {aura = {A("manHeal", 0.05)}}),
      T("Holy Strike", "Double damage to the undead", {vs = {undead = 1}}),
      T("Devotion", "Towers in reach +10% damage", {aura = {A("manHeal", 0.05), A("damage", 0.1)}}),
      T("Holy Avenger", "Its kills give back a life (once a wave)", {avenger = true}),
    }, {tier = 3, unit = "unit-paladin"}),
    P("Charger", {
      T("Long Lance", "+0.3 reach", {range = 0.3}),
      T("Charge", "Every 6 s, charges for triple damage", {periodic = {E("charge", {kind = "dash", every = 6, mul = 3})}}),
      T("Trample", "The charge knocks back a tile", {periodic = {E("charge", {kind = "dash", every = 6, mul = 3, knock = 1})}}),
      T("Warhorse", "Charges every 4 s", {periodic = {E("charge", {kind = "dash", every = 4, mul = 3, knock = 1})}}),
      T("Cavalry", "The charge hits every foe in the lane near it", {periodic = {E("charge", {kind = "dash", every = 4, mul = 3, knock = 1, line = true})}}),
    }),
    P("Champion", {
      T("Training", "+15 damage", {dmg = 15}),
      T("Mastery", "+25 damage", {dmg = 25}),
      T("Precise Strikes", "20% chance to hit three times as hard", {crit = {chance = 0.2, mul = 3}}),
      T("Deadly", "35% chance", {crit = {chance = 0.35, mul = 3}}),
      T("Lothar's Blade", "Every 5th swing hits six times as hard", {every = {n = 5, mul = 6}}),
    }),
    P("Guardian", {
      T("Warhammer", "Ignores 3 armor", {armorPierce = 3}),
      T("Shield Bash", "Every hit stuns 0.3 s", {stun = {t = 0.3}}),
      T("Hamstring", "Hits slow 30%", {slow = {pct = 0.3, t = 1.5}}),
      T("Long Reach", "+0.4 reach", {range = 0.4}),
      T("Bulwark", "Hits slow 50%", {slow = {pct = 0.5, t = 2}}),
    }),
  }})

Tower("ogre", {name = "Ogre", icon = "icon-ogre", unit = "unit-ogre", cost = 90, nearRoad = 1.8, role = "Heavy blows; every fourth one stuns; build it by the road",
  base = {kind = "melee", baseDmg = 30, baseRate = 0.7, range = 2.0, air = false, stun = {every = 4, t = 0.8}},
  paths = {
    P("Brute", {
      T("Big Fists", "+20 damage", {dmg = 20}),
      T("Bigger Fists", "+30 damage", {dmg = 30}),
      T("Thunder Clap", "Every 3rd blow stuns", {stun = {every = 3, t = 0.8}}),
      T("Concussive", "Stuns last 1 s", {stun = {every = 3, t = 1}}),
      T("Juggernaut", "Blows splash a tile around", {meleeSplash = 1}),
    }),
    P("Ogre Mage", {
      T("Bloodlust", "Towers in reach attack 10% faster", {aura = {A("speed", 0.1, 3)}}),
      T("Strong Bloodlust", "15% faster", {aura = {A("speed", 0.15, 3)}}),
      T("Battle Cry", "Towers in reach +10% damage", {aura = {A("speed", 0.15, 3), A("damage", 0.1, 3)}}),
      T("Wide Bloodlust", "The auras reach 4 tiles", {aura = {A("speed", 0.15, 4), A("damage", 0.1, 4)}}),
      T("Cho'gall's Blessing", "Every 20 s, towers in reach attack twice as fast for 5 s",
        {periodic = {E("bless", {kind = "burst", every = 20, aura = "speed", value = 1, t = 5})}}),
    }, {tier = 1, unit = "unit-ogre-mage"}),
    P("Two Heads", {
      T("Two Heads", "Hits two foes at once; +10 damage", {heads = 2, dmg = 10}),
      T("Three Fists", "Three foes", {heads = 1}),
      T("Quick Fists", "+30% attack speed", {rate = 0.3}),
      T("Crippling Blows", "Hits slow 20%", {slow = {pct = 0.2, t = 1.5}}),
      T("Twin Fury", "Twice as many blows", {rate = 1}),
    }),
    P("Rune Caster", {
      T("Rune", "Lays a rune on the road every 8 s", {trapKind = "rune", trapMax = 1, trapMul = 2, trapSplash = 1,
        periodic = {E("rune", {kind = "place", every = 8})}}),
      T("Wide Runes", "Runes burst wider", {trapSplash = 0.5}),
      T("Twin Runes", "Two runes at a time", {trapMax = 1, trapN = 1}),
      T("Stunning Runes", "Runes stun 1 s", {trapStun = 1}),
      T("Runic Field", "Lays four runes at once, up to eight", {trapMax = 6, trapN = 2}),
    }),
  }})

Tower("demolition", {name = "Dwarven Demolition Squad", icon = "icon-dwarves", unit = "unit-dwarves", cost = 100,
  role = "Charges on the road that blow up under foes",
  base = {kind = "none", baseDmg = 24, range = 3.2, trapKind = "charge", trapMul = 3, trapSplash = 1.2, trapMax = 2,
    periodic = {E("charges", {kind = "place", every = 4, everyStat = "trapEvery"})}},
  paths = {
    P("Big Charges", {
      T("More Powder", "+15 damage", {dmg = 15}),
      T("Wide Blast", "+0.4 blast size", {trapSplash = 0.4}),
      T("Concussion", "Blasts stun 0.5 s", {trapStun = 0.5}),
      T("Even More Powder", "+30 damage", {dmg = 30}),
      T("Mountain Breaker", "Every 15 s, one huge charge (ten times the blast)",
        {periodic = {E("huge", {kind = "bomb", every = 15, mul = 10, splash = 2})}}),
    }),
    P("Quick Fuse", {
      T("Quick Fuse", "Charges come 20% faster", {trapEvery = -0.2}),
      T("Bundles", "Lays two at a time, up to four", {trapN = 1, trapMax = 2}),
      T("Quicker Fuse", "Charges come faster still", {trapEvery = -0.2}),
      T("Bigger Bundles", "Three at a time, up to six", {trapN = 1, trapMax = 2}),
      T("Chain Blast", "A blast sets off every charge near it", {trapChain = true}),
    }),
    P("Shaped Charge", {
      T("Shaped Charge", "+50% damage to armored foes", {vs = {armored = 0.5}}),
      T("Armor Breaker", "Blasts tear off all armor", {trapArmorGone = true}),
      T("Giant Killer", "+50% damage to bosses", {vs = {boss = 0.5}}),
      T("Steady Hands", "Ignores shields", {ignoreShield = true}),
      T("Bunker Buster", "Blasts hit bosses for 10% of their health", {trapBossPct = 0.1}),
    }),
    P("Prospectors", {
      T("Prospecting", "Kills in its reach pay +1 gold", {bountyRange = 1}),
      T("Nuggets", "+1 more", {bountyRange = 1}),
      T("Digging", "+20 gold each wave", {goldWave = 20}),
      T("Deeper", "+20 more each wave", {goldWave = 20}),
      T("Mother Lode", "+60 more each wave", {goldWave = 60}),
    }),
  }})

Tower("sappers", {name = "Goblin Sappers", icon = "icon-goblin-sappers", unit = "unit-goblin-sappers", cost = 90,
  role = "Mines on the road", base = {kind = "none", baseDmg = 26, range = 3.5, trapKind = "mine", trapMul = 2, trapSplash = 1, trapMax = 3,
    periodic = {E("mines", {kind = "place", every = 4, everyStat = "trapEvery"})}},
  paths = {
    P("Minefield", {
      T("More Mines", "Up to 5 mines", {trapMax = 2}),
      T("Even More", "Up to 7", {trapMax = 2}),
      T("Re-arm", "Mines go off twice", {trapRearm = 1}),
      T("Minefield", "Up to 9", {trapMax = 2}),
      T("No Man's Land", "Mines re-arm again and again", {trapRearm = 99}),
    }),
    P("Volatile", {
      T("Volatile", "+0.4 blast size", {trapSplash = 0.4}),
      T("Very Volatile", "+0.4 more", {trapSplash = 0.4}),
      T("Incendiary", "Blasts set foes burning", {trapBurn = 0.4}),
      T("Blasting Oil", "+25 damage", {dmg = 25}),
      T("Big Boom", "Mines hit four times as hard and slow", {trapMul = 6, trapSlow = 0.3}),
    }),
    P("Smart Mines", {
      T("Better Powder", "+10 damage", {dmg = 10}),
      T("Quick Laying", "Mines come 30% faster", {trapEvery = -0.3}),
      T("Boss Mines", "Double damage to bosses", {vs = {boss = 1}}),
      T("Goblin Craft", "+15 damage", {dmg = 15}),
      T("Goblin Ingenuity", "Mines hit bosses for 15% of their health", {trapBossPct = 0.15}),
    }),
    P("Shrapnel Mines", {
      T("Shrapnel", "+0.5 blast size and +8 damage", {trapSplash = 0.5, dmg = 8}),
      T("Caltrops", "Blasts slow 20%", {trapSlow = 0.2}),
      T("Razor Shards", "+0.5 blast size and +10 damage", {trapSplash = 0.5, dmg = 10}),
      T("Sky Mines", "Mines hit flyers", {trapAir = true}),
      T("Floating Death", "Triple damage", {trapMul = 4}),
    }),
  }})

Tower("mage", {name = "Mage", icon = "icon-mage", unit = "unit-mage", cost = 100, role = "Bolts; hits flyers",
  base = {kind = "shot", baseDmg = 10, baseRate = 0.9, range = 3.6, air = true, missile = "missile-lightning"},
  paths = {
    P("Frost", {
      T("Chill", "Hits slow 30%; +4 damage", {slow = {pct = 0.3, t = 2}, dmg = 4}),
      T("Frostbite", "Hits slow 40%", {slow = {pct = 0.4, t = 2}}),
      T("Freeze", "Every 4th bolt freezes its foe 0.8 s", {freeze = {every = 4, t = 0.8}}),
      T("Deep Cold", "Slows last 4 s; +6 damage", {slow = {pct = 0.4, t = 4}, dmg = 6}),
      T("Blizzard", "Every 3 s, ice falls over its whole reach", {periodic = {E("blizzard", {kind = "nova", every = 3, mul = 1, slow = 0.5, air = true})}}),
    }),
    P("Fire", {
      T("Fireball", "Bolts become fireballs that splash", {kind = "splash", splash = 0.8, splashAir = true, missile = "missile-fireball", missileSpeed = 10}),
      T("Burning", "Hits burn for 3 s", {burn = {dps = 0.3, t = 3}}),
      T("Bigger Fireballs", "+0.4 splash", {splash = 0.4}),
      T("Inferno", "Burning hits harder", {burn = {dps = 0.5, t = 3}}),
      T("Flamestrike", "Every 4 s, a pillar of fire on the road that leaves it burning",
        {periodic = {E("flame", {kind = "bomb", every = 4, mul = 4, splash = 1.5})}, patch = {r = 1.2, dps = 0.5, t = 3}}),
    }),
    P("Polymorph", {
      T("Polymorph", "Every 12 s, a foe is a slow, frail critter for 5 s (not bosses)", {periodic = {E("poly", {kind = "polymorph", every = 12, n = 1})}}),
      T("Quicker Spell", "Every 10 s", {periodic = {E("poly", {kind = "polymorph", every = 10, n = 1})}}),
      T("Twin Spell", "Two foes at once", {periodic = {E("poly", {kind = "polymorph", every = 10, n = 2})}}),
      T("Fat Critters", "Critters pay double gold", {periodic = {E("poly", {kind = "polymorph", every = 10, n = 2, bounty = 2})}}),
      T("Mass Polymorph", "Four foes every 10 s", {periodic = {E("poly", {kind = "polymorph", every = 10, n = 4, bounty = 2})}}),
    }),
    P("Arcane", {
      T("True Sight", "Sees invisible", {detect = true}),
      T("Revealing Light", "Towers in reach see invisible", {detect = true, aura = {A("detect", 1)}}),
      T("Arcane Power", "+10 damage", {dmg = 10}),
      T("Chain Lightning", "Bolts jump to 3 more foes", {chain = 3}),
      T("Khadgar's Arcana", "Jumps to 8; reveals invisible within 5 tiles", {chain = 5, aura = {A("detect", 1, 5)}}),
    }),
  }})

Tower("ogremage", {name = "Ogre Mage", icon = "icon-ogre-mage", unit = "unit-ogre-mage", cost = 110, role = "Magic support: bloodlust, runes, sight",
  base = {kind = "none", baseDmg = 14, range = 3.5},
  paths = {
    P("Bloodlust", {
      T("Bloodlust", "Towers in reach attack 10% faster", {aura = {A("speed", 0.1)}}),
      T("Strong Bloodlust", "20% faster", {aura = {A("speed", 0.2)}}),
      T("Far Bloodlust", "The aura reaches 4.5 tiles", {aura = {A("speed", 0.2, 4.5)}}),
      T("Battle Fury", "Towers in reach +10% damage too", {aura = {A("speed", 0.2, 4.5), A("damage", 0.1, 4.5)}}),
      T("Blood Frenzy", "Every 20 s, towers in reach +50% speed for 6 s",
        {periodic = {E("frenzy", {kind = "burst", every = 20, aura = "speed", value = 0.5, t = 6})}}),
    }),
    P("Runes", {
      T("Runes", "A rune on the road every 6 s", {trapKind = "rune", trapMax = 1, trapMul = 3, trapSplash = 1, periodic = {E("runes", {kind = "place", every = 6})}}),
      T("Twin Runes", "Two at a time", {trapMax = 1, trapN = 1}),
      T("Stunning Runes", "Runes stun 1 s", {trapStun = 1}),
      T("Burning Runes", "Runes set foes burning", {trapBurn = 0.4}),
      T("Rune Lattice", "Four at a time, up to eight", {trapMax = 6, trapN = 2}),
    }),
    P("Eye of Kilrogg", {
      T("Eye of Kilrogg", "Sees invisible; so do towers in reach", {detect = true, aura = {A("detect", 1)}}),
      T("Far Eye", "+0.8 reach", {range = 0.8}),
      T("Watching Eyes", "Towers in reach +0.2 reach", {aura = {A("detect", 1), A("range", 0.2)}}),
      T("Many Eyes", "Towers in reach +0.3 reach", {aura = {A("detect", 1), A("range", 0.3)}}),
      T("All-Seeing", "Invisible foes are revealed everywhere", {revealAll = true}),
    }),
    P("Gul'dan's Pact", {
      T("Blood Price", "Costs a life: every tower +10% damage", {damageAll = 0.1, lifeCost = 1}),
      T("Deeper Pact", "Costs a life: +5% more", {damageAll = 0.05, lifeCost = 1}),
      T("Dark Bargain", "Costs a life: +5% more", {damageAll = 0.05, lifeCost = 1}),
      T("Soul Price", "Costs a life: +5% more", {damageAll = 0.05, lifeCost = 1}),
      T("Demonic Pact", "Costs 3 lives: +15% more (+40% in all)", {damageAll = 0.15, lifeCost = 3}),
    }),
  }})

Tower("deathknight", {name = "Death Knight", icon = "icon-death-knight", unit = "unit-death-knight", cost = 120, role = "Death and Decay: a pool that burns",
  base = {kind = "pool", baseDmg = 18, baseRate = 0.33, range = 3.6, splash = 1.1, poolT = 3, air = false, missile = "missile-death-and-decay"},
  paths = {
    P("Decay", {
      T("Rot", "+6 damage a second", {dmg = 6}),
      T("Spreading Rot", "+0.3 pool size", {splash = 0.3}),
      T("Lingering", "Pools last 1.5 s longer", {poolT = 1.5}),
      T("Two Pools", "Keeps two pools going", {pools = 1}),
      T("Death and Decay", "Pools never fade", {poolForever = true}),
    }),
    P("Unholy", {
      T("Raise Dead", "Every 8 s, a skeleton walks up the road into the foes", {skelHp = 3, skelDmg = 1, periodic = {E("raise", {kind = "raise", every = 8, everyStat = "skelEvery"})}}),
      T("More Dead", "Skeletons come 25% faster", {skelEvery = -0.25}),
      T("Strong Dead", "Skeletons twice as tough", {skelHp = 3}),
      T("Bursting Dead", "Skeletons explode when they fall", {skelExplode = 0.5}),
      T("Army of the Dead", "Three skeletons at a time", {skelN = 2}),
    }),
    P("Death Coil", {
      T("Death Coil", "Throws coils too; they hit flyers", {drones = 1, drone = {mul = 1, air = true, missile = "missile-death-coil"}}),
      T("Life Drain", "+50% damage to the living", {vs = {living = 0.5}}),
      T("Far Coil", "+0.5 reach", {range = 0.5}),
      T("Quick Coil", "Coils fly 50% faster", {drone = {mul = 1, air = true, missile = "missile-death-coil", rate = 1.5}}),
      T("Teron's Coil", "Two coils at a time", {drones = 1}),
    }),
    P("Unholy Armor", {
      T("Unholy Armor", "Footmen and skeletons in reach +2 armor", {aura = {A("manArmor", 2)}}),
      T("Dark Mending", "They heal 10% a second", {aura = {A("manArmor", 2), A("manHeal", 0.1)}}),
      T("Wide Ward", "+0.6 reach", {range = 0.6}),
      T("Thick Bone", "+3 armor", {aura = {A("manArmor", 5), A("manHeal", 0.1)}}),
      T("Unholy Ward", "They can't fall while another stands", {aura = {A("manArmor", 5), A("manHeal", 0.1), A("manImmune", 1)}}),
    }),
  }})

Tower("dragon", {name = "Dragon Roost", icon = "icon-dragon-roost", unit = "unit-dragon-roost", cost = 160, role = "Fire breath in a cone; hits flyers",
  base = {kind = "cone", cone = 50, baseDmg = 12, baseRate = 0.6, range = 3.2, air = true, missile = "missile-dragon-breath"},
  paths = {
    P("Breath", {
      T("Wide Breath", "A wider cone", {cone = 20}),
      T("Hot Breath", "+10 damage", {dmg = 10}),
      T("Searing", "Hits burn for 3 s", {burn = {dps = 0.3, t = 3}}),
      T("Long Breath", "+0.6 reach", {range = 0.6}),
      T("Inferno", "Breath leaves the road burning", {patch = {r = 1.2, dps = 0.5, t = 3}}),
    }),
    P("Dragon", {
      T("Whelp", "A dragon patrols and breathes on its own", {drones = 1, drone = {mul = 1, air = true, missile = "missile-fireball"}}),
      T("Grown Dragon", "+8 damage", {dmg = 8}),
      T("Sky Hunter", "Its dragons hit flyers twice as hard", {drone = {mul = 1, air = true, missile = "missile-fireball", airMul = 2}}),
      T("Mate", "Two dragons", {drones = 1}),
      T("Deathwing's Brood", "Three dragons", {drones = 1}),
    }, {tier = 3, unit = "unit-dragon"}),
    P("Ember", {
      T("Embers", "Burning spreads when its foe dies", {burn = {dps = 0.3, t = 3, spread = true}}),
      T("Stoked", "Burning stacks three times", {burn = {dps = 0.3, t = 3, spread = true, stacks = 3}}),
      T("White Heat", "Burning hits harder", {burn = {dps = 0.5, t = 3, spread = true, stacks = 3}}),
      T("Shield Melt", "Burning ignores shields", {burn = {dps = 0.5, t = 3, spread = true, stacks = 3, ignoreShield = true}}),
      T("Firestorm", "Burning foes explode when they fall", {burn = {dps = 0.5, t = 3, spread = true, stacks = 3, ignoreShield = true, explode = 0.6}}),
    }),
    P("Black Scale", {
      T("Melt", "+50% damage to armored foes", {vs = {armored = 0.5}}),
      T("Slag", "Strips 2 armor a hit", {shred = 2, shredMax = 6}),
      T("Molten", "Strips 4 a hit", {shred = 2}),
      T("Longer Neck", "+0.5 reach", {range = 0.5}),
      T("Black Dragon", "Tears off all armor; foes in reach can't heal", {breach = true, curse = {mul = 0, noHeal = true}}),
    }),
  }})

Tower("gryphon", {name = "Gryphon Aviary", icon = "icon-gryphon-aviary", unit = "unit-gryphon-aviary", cost = 150, role = "Storm hammers; double damage to flyers",
  base = {kind = "shot", baseDmg = 20, baseRate = 0.7, range = 4.0, air = true, airMul = 2, missile = "missile-griffon-hammer"},
  paths = {
    P("Hammer", {
      T("Heavy Hammers", "+10 damage", {dmg = 10}),
      T("Bounce", "Hammers bounce to another foe", {bounce = 1}),
      T("Double Bounce", "Bounce twice", {bounce = 1}),
      T("Quick Throw", "+30% attack speed", {rate = 0.3}),
      T("Thunder Hammer", "Hammers chain lightning to 4 foes", {chain = 4}),
    }),
    P("Gryphon Rider", {
      T("Rider", "A gryphon rider patrols and throws hammers", {drones = 1, drone = {mul = 0.85, air = true}}),
      T("Wingmate", "Two riders", {drones = 1}),
      T("Keen Riders", "Riders see invisible", {drone = {mul = 0.85, air = true, detect = true}}),
      T("Swift Wings", "Riders throw 50% faster", {drone = {mul = 0.85, air = true, detect = true, rate = 1.5}}),
      T("Wildhammer Squadron", "Four riders", {drones = 2}),
    }, {tier = 3, unit = "unit-gryphon-rider"}),
    P("Sky Hunter", {
      T("Sky Hunter", "Triple damage to flyers", {airMul = 3}),
      T("Talons", "Four times to flyers", {airMul = 4}),
      T("High Flight", "+0.8 reach and +8 damage", {range = 0.8, dmg = 8}),
      T("Dive", "Hits stun 0.5 s", {stun = {t = 0.5}}),
      T("Kurdran's Eyrie", "Hit foes take 50% more from everything", {mark = 0.5}),
    }),
    P("Storm", {
      T("Static", "Hits slow 15%", {slow = {pct = 0.15, t = 1.5}}),
      T("Shock", "Hits jump to a foe nearby", {chain = 1}),
      T("Arcing", "Jump to two", {chain = 1}),
      T("Thunderhead", "+15 damage", {dmg = 15}),
      T("Stormcaller", "Every 3 s, lightning strikes the toughest foe anywhere",
        {periodic = {E("storm", {kind = "strike", every = 3, mul = 3, global = true})}}),
    }),
  }})

Tower("inventor", {name = "Gnomish Inventor", icon = "icon-gnomish-inventor", unit = "unit-inventor", cost = 80, role = "Flying machines: fast shots at flyers only",
  base = {kind = "shot", baseDmg = 14, baseRate = 1.6, range = 4.2, air = "only", missile = "missile-arrow"},
  paths = {
    P("Flying Machine", {
      T("Better Guns", "+6 damage", {dmg = 6}),
      T("Gears", "+30% attack speed", {rate = 0.3}),
      T("Big Guns", "+14 damage", {dmg = 14}),
      T("Spotter Scope", "+0.6 reach", {range = 0.6}),
      T("Gnomish Air Fleet", "Two more machines fire on their own", {drones = 2, drone = {mul = 0.8, air = "only"}}),
    }, {tier = 1, unit = "unit-balloon"}),
    P("Ground Gunner", {
      T("Ground Gunner", "Can hit ground foes too, for half damage", {air = true, dmgMul = -0.5, vs = {flying = 1}}),
      T("Bigger Shells", "+8 damage", {dmg = 8}),
      T("Penetrators", "Shots go through 2 more foes", {pierce = 2}),
      T("Steam Valve", "+30% attack speed", {rate = 0.3}),
      T("Steam Tank", "+30 damage; ignores 6 armor", {dmg = 30, armorPierce = 6}),
    }),
    P("Spotter", {
      T("Spotter", "Sees invisible", {detect = true}),
      T("Signal Mirrors", "Towers in reach see invisible", {detect = true, aura = {A("detect", 1)}}),
      T("Long Mirrors", "+1 reach", {range = 1}),
      T("Sky Charts", "Towers in reach hit flyers", {aura = {A("detect", 1), A("air", 1)}}),
      T("Goblin Radar", "Every 15 s, reveals invisible everywhere for 5 s", {periodic = {E("radar", {kind = "reveal", every = 15, t = 5})}}),
    }),
    P("Salvage", {
      T("Salvage", "Towers sell back for 85%", {sellRate = 0.85}),
      T("Scrap Dealer", "90%", {sellRate = 0.9}),
      T("Patents", "+25 gold each wave", {goldWave = 25}),
      T("Royalties", "+25 more each wave", {goldWave = 25}),
      T("Gnomish Bank", "5% interest on your gold each wave (up to 200)", {interest = {pct = 0.05, cap = 200}}),
    }),
  }})

Tower("zeppelin", {name = "Zeppelin Post", icon = "icon-zeppelin", unit = "unit-zeppelin", cost = 100, role = "Marks foes so they take more; hits flyers",
  base = {kind = "mark", baseDmg = 12, baseRate = 1, range = 4.0, air = true, mark = 0.1},
  paths = {
    P("Lookout", {
      T("Lookout", "Sees and reveals invisible", {detect = true, reveal = true}),
      T("High Flight", "+0.8 reach", {range = 0.8}),
      T("Higher Flight", "+0.8 reach", {range = 0.8}),
      T("Signal Lamps", "Towers in reach see invisible", {aura = {A("detect", 1)}}),
      T("Sky Watch", "Invisible foes are revealed everywhere", {revealAll = true}),
    }),
    P("Spotlight", {
      T("Spotlight", "Marked foes take 15% more", {mark = 0.15}),
      T("Brighter", "20% more", {mark = 0.2}),
      T("Twin Lights", "Marks two foes", {marks = 1}),
      T("Blinding", "25% more", {mark = 0.25}),
      T("Target Painting", "Marks every foe in reach", {marks = 20}),
    }),
    P("Bombardier", {
      T("Bombs", "Drops a bomb every 6 s", {periodic = {E("bombs", {kind = "bomb", every = 6, mul = 1.5, splash = 1})}}),
      T("Bigger Bombs", "+15 damage", {dmg = 15}),
      T("Bomb Bay", "Two bombs", {periodic = {E("bombs", {kind = "bomb", every = 6, mul = 1.5, splash = 1, n = 2})}}),
      T("Firebombs", "Wider blasts", {periodic = {E("bombs", {kind = "bomb", every = 6, mul = 1.5, splash = 1.5, n = 2})}}),
      T("Carpet Bombing", "Eight bombs anywhere on the roads", {periodic = {E("bombs", {kind = "bomb", every = 6, mul = 1.5, splash = 1.5, n = 8, lanes = true})}}),
    }),
    P("Supply Drop", {
      T("Supply Drop", "+20 gold each wave", {goldWave = 20}),
      T("Provisions", "Towers in reach attack 5% faster", {aura = {A("speed", 0.05)}}),
      T("More Supplies", "+20 more each wave", {goldWave = 20}),
      T("Rations", "Towers in reach 10% faster", {aura = {A("speed", 0.1)}}),
      T("Supply Line", "20% faster, and +20 more gold", {aura = {A("speed", 0.2)}, goldWave = 20}),
    }),
  }})

Tower("church", {name = "Church", icon = "icon-church", unit = "unit-church", cost = 120, role = "Holy support",
  base = {kind = "none", baseDmg = 15, range = 3.5},
  paths = {
    P("Healing", {
      T("Healing", "Footmen and skeletons in reach heal 5% a second", {aura = {A("manHeal", 0.05)}}),
      T("Greater Healing", "10% a second", {aura = {A("manHeal", 0.1)}}),
      T("Prayer", "+1 life every 10 waves", {lifeEvery = 10}),
      T("Devout", "+2 lives every 10 waves", {lifeEvery = 10, lifeAmount = 2}),
      T("Sanctuary", "Footmen and skeletons in reach can't fall while another stands", {aura = {A("manHeal", 0.1), A("manImmune", 1)}}),
    }),
    P("Exorcism", {
      T("Exorcism", "Every 6 s, smites all in reach (triple to the undead)", {periodic = {E("exorcise", {kind = "nova", every = 6, mul = 1, undead = 3, air = true})}}),
      T("Righteous", "+10 damage", {dmg = 10}),
      T("Holy Light", "Sees invisible; so do towers in reach", {detect = true, aura = {A("detect", 1)}}),
      T("Judgement", "+50% damage to bosses", {vs = {boss = 0.5}}),
      T("Wrath", "Smites every 4 s, twice as hard", {periodic = {E("exorcise", {kind = "nova", every = 4, mul = 2, undead = 3, air = true})}}),
    }),
    P("Inspiration", {
      T("Inspiration", "Towers in reach +5% damage", {aura = {A("damage", 0.05)}}),
      T("Zeal", "+10%", {aura = {A("damage", 0.1)}}),
      T("Wide Blessing", "+0.6 reach", {range = 0.6}),
      T("Fervor", "+15%", {aura = {A("damage", 0.15)}}),
      T("Crusade", "+25% damage and 10% speed in reach", {aura = {A("damage", 0.25), A("speed", 0.1)}}),
    }),
    P("Blessing", {
      T("Blessed Arms", "Towers in reach ignore 1 armor", {aura = {A("armorPierce", 1)}}),
      T("Holy Edge", "Ignore 2", {aura = {A("armorPierce", 2)}}),
      T("Sacred Steel", "Ignore 3", {aura = {A("armorPierce", 3)}}),
      T("Shieldbreaker", "Towers in reach ignore shields", {aura = {A("armorPierce", 3), A("shield", 1)}}),
      T("Divine Light", "Towers in reach ignore all armor and shields", {aura = {A("allArmor", 1), A("shield", 1)}}),
    }),
  }})

Tower("altar", {name = "Altar of Storms", icon = "icon-altar-of-storms", unit = "unit-altar-of-storms", cost = 120, role = "Horde magic support",
  base = {kind = "none", baseDmg = 10, range = 3.5},
  paths = {
    P("Haste", {
      T("Haste", "Towers in reach attack 8% faster", {aura = {A("speed", 0.08)}}),
      T("Quickening", "15% faster", {aura = {A("speed", 0.15)}}),
      T("Storm Haste", "20% faster", {aura = {A("speed", 0.2)}}),
      T("Wide Storm", "+0.6 reach", {range = 0.6}),
      T("Unholy Frenzy", "35% faster", {aura = {A("speed", 0.35)}}),
    }),
    P("Runic Power", {
      T("Runic Power", "Splash in reach 15% wider", {aura = {A("splash", 0.15)}}),
      T("Strong Runes", "30% wider", {aura = {A("splash", 0.3)}}),
      T("Thunder Runes", "Splash in reach stuns 0.15 s", {aura = {A("splash", 0.3), A("splashStun", 0.15)}}),
      T("Wide Runes", "+0.6 reach", {range = 0.6}),
      T("Storm Runes", "45% wider; stuns 0.25 s", {aura = {A("splash", 0.45), A("splashStun", 0.25)}}),
    }),
    P("Blood Pact", {
      T("Blood Oath", "Towers in reach +8% damage", {aura = {A("damage", 0.08)}}),
      T("Blood Oath II", "+12%", {aura = {A("damage", 0.12)}}),
      T("Blood Oath III", "+15%", {aura = {A("damage", 0.15)}}),
      T("Wide Oath", "+0.6 reach", {range = 0.6}),
      T("Blood Pact", "Every 30 s, +40% damage in reach for 10 s",
        {periodic = {E("pact", {kind = "burst", every = 30, aura = "damage", value = 0.4, t = 10})}}),
    }),
    P("Dark Ritual", {
      T("Dark Ritual", "Kills in reach pay +2 gold", {bountyRange = 2}),
      T("Dark Tithe", "+3", {bountyRange = 1}),
      T("Dark Harvest", "+4", {bountyRange = 1}),
      T("Wide Ritual", "+0.6 reach", {range = 0.6}),
      T("Gul'dan's Altar", "Every 100 kills in reach give a life", {lifeKills = 100}),
    }),
  }})

Tower("blacksmith", {name = "Blacksmith", icon = "icon-human-blacksmith", unit = "unit-human-blacksmith", cost = 110, role = "Weapons and armor for the towers near it",
  base = {kind = "none", range = 3.5},
  paths = {
    P("Armor-Piercing", {
      T("Whetstone", "Towers in reach ignore 1 armor", {aura = {A("armorPierce", 1)}}),
      T("Hardened", "Ignore 2", {aura = {A("armorPierce", 2)}}),
      T("Steel", "Ignore 3", {aura = {A("armorPierce", 3)}}),
      T("Dwarven Steel", "Ignore 5", {aura = {A("armorPierce", 5)}}),
      T("Mithril", "Towers in reach ignore all armor", {aura = {A("allArmor", 1)}}),
    }),
    P("Sharpened", {
      T("Sharpened", "Towers in reach +5% damage", {aura = {A("damage", 0.05)}}),
      T("Honed", "+10%", {aura = {A("damage", 0.1)}}),
      T("Keen", "+15%", {aura = {A("damage", 0.15)}}),
      T("Wide Forge", "+0.6 reach", {range = 0.6}),
      T("Master Smith", "+25%", {aura = {A("damage", 0.25)}}),
    }),
    P("Forge", {
      T("Forge", "Upgrades in reach cost 10% less", {aura = {A("discount", 0.1)}}),
      T("Bellows", "15% less", {aura = {A("discount", 0.15)}}),
      T("Anvils", "20% less", {aura = {A("discount", 0.2)}}),
      T("Smithy", "25% less", {aura = {A("discount", 0.25)}}),
      T("Guild", "35% less", {aura = {A("discount", 0.35)}}),
    }),
    P("Barding", {
      T("Barding", "Footmen and skeletons in reach +1 armor", {aura = {A("manArmor", 1)}}),
      T("Mail Barding", "+2 armor", {aura = {A("manArmor", 2)}}),
      T("Field Repairs", "They heal 5% a second", {aura = {A("manArmor", 2), A("manHeal", 0.05)}}),
      T("Plate Barding", "+3 armor", {aura = {A("manArmor", 3), A("manHeal", 0.05)}}),
      T("Full Plate", "+5 armor: they take half damage", {aura = {A("manArmor", 5), A("manHeal", 0.05)}}),
    }),
  }})

Tower("lumbermill", {name = "Lumber Mill", icon = "icon-elven-lumber-mill", unit = "unit-elven-lumber-mill", cost = 100, role = "Reach and gold",
  base = {kind = "none", baseDmg = 10, range = 3.5},
  paths = {
    P("Longbows", {
      T("Yew", "Towers in reach +0.2 reach", {aura = {A("range", 0.2)}}),
      T("Better Yew", "+0.4", {aura = {A("range", 0.4)}}),
      T("Ironwood", "+0.6", {aura = {A("range", 0.6)}}),
      T("Heartwood", "+0.8", {aura = {A("range", 0.8)}}),
      T("Elven Craft", "+1.4 reach", {aura = {A("range", 1.4)}}),
    }),
    P("Logging", {
      T("Logging", "+20 gold each wave", {goldWave = 20}),
      T("Sawmill", "+20 more", {goldWave = 20}),
      T("Timber Trade", "+20 more", {goldWave = 20}),
      T("Lumber Barons", "+40 more", {goldWave = 40}),
      T("Timber Empire", "+100 more", {goldWave = 100}),
    }),
    P("Scaffolding", {
      T("Scaffolding", "Towers built in reach cost 10% less", {aura = {A("buildDiscount", 0.1)}}),
      T("Cranes", "15% less", {aura = {A("buildDiscount", 0.15)}}),
      T("Reclaim", "Towers sell back for 90%", {sellRate = 0.9}),
      T("Full Reclaim", "Towers sell back for everything", {sellRate = 1}),
      T("Master Builder", "Towers built in reach cost 25% less", {aura = {A("buildDiscount", 0.25)}}),
    }),
    P("Stakes", {
      T("Stakes", "Sets stakes on the road that slow 10%", {trapKind = "stake", trapMax = 2, trapSlow = 0.1,
        periodic = {E("stakes", {kind = "place", every = 5})}}),
      T("Sharper Stakes", "Slow 20%", {trapSlow = 0.1}),
      T("Spikes", "Stakes hurt foes walking through", {trapMul = 0.5}),
      T("Thicket", "Slow 30%; up to 4 stakes", {trapSlow = 0.1, trapMax = 2}),
      T("Palisade", "Stakes stop foes for 2 s (once every 6 s each)", {trapStun = 2}),
    }),
  }})

Tower("temple", {name = "Temple of the Damned", icon = "icon-temple-of-the-damned", unit = "unit-temple-of-the-damned", cost = 130,
  role = "Skeletons that walk the road against the foes",
  base = {kind = "none", baseDmg = 10, range = 3.5, skelHp = 4, skelDmg = 1.5, periodic = {E("raise", {kind = "raise", every = 6, everyStat = "skelEvery"})}},
  paths = {
    P("Raise Dead", {
      T("Restless Dead", "Skeletons come 25% faster", {skelEvery = -0.25}),
      T("Restless Dead II", "25% faster again", {skelEvery = -0.2}),
      T("Strong Bones", "Skeletons twice as tough", {skelHp = 3}),
      T("Pairs", "Two at a time", {skelN = 1}),
      T("Legion", "Every 15 s, a skeleton army of eight", {periodic = {E("legion", {kind = "raise", every = 15, n = 8})}}),
    }),
    P("Death Coil", {
      T("Death Coil", "Throws coils; they hit flyers", {drones = 1, drone = {mul = 1, air = true, missile = "missile-death-coil"}}),
      T("Dark Power", "+8 damage", {dmg = 8}),
      T("Quick Coil", "Coils come 50% faster", {drone = {mul = 1, air = true, missile = "missile-death-coil", rate = 1.5}}),
      T("Twin Coil", "Two coils", {drones = 1}),
      T("Necromancer", "Three coils and more skeletons", {drones = 1, skelN = 1}),
    }),
    P("Bone Shield", {
      T("Thick Bones", "Skeletons +50% tougher", {skelHp = 1.5}),
      T("Hard Bones", "+50% more", {skelHp = 1.5}),
      T("Bursting Bones", "Skeletons explode when they fall", {skelExplode = 0.5}),
      T("Bone Shards", "Explosions stun 0.5 s", {skelStun = 0.5}),
      T("Bone Shield", "Bigger explosions that stun 1 s", {skelExplode = 0.5, skelStun = 0.5}),
    }),
    P("Cursed", {
      T("Curse", "Foes in reach take 2% more", {curse = {mul = 0.02}}),
      T("Deeper Curse", "4% more", {curse = {mul = 0.04}}),
      T("Withering", "Foes in reach can't heal", {curse = {mul = 0.04, noHeal = true}}),
      T("Wide Curse", "+0.6 reach", {range = 0.6}),
      T("Curse of the Damned", "10% more, and no healing", {curse = {mul = 0.1, noHeal = true}}),
    }),
  }})

Tower("goldmine", {name = "Gold Mine", icon = "icon-gold-mine", unit = "unit-gold-mine", cost = 150, role = "Gold", base = {kind = "none", range = 2},
  paths = {
    P("Deep Shafts", {
      T("Shaft", "+30 gold each wave", {goldWave = 30}),
      T("Deeper Shaft", "+30 more", {goldWave = 30}),
      T("Rich Vein", "+40 more", {goldWave = 40}),
      T("Deep Vein", "+60 more", {goldWave = 60}),
      T("Mother Lode", "+140 more", {goldWave = 140}),
    }),
    P("Interest", {
      T("Savings", "2% interest on your gold each wave (up to 50)", {interest = {pct = 0.02, cap = 50}}),
      T("Bank", "3% (up to 100)", {interest = {pct = 0.03, cap = 100}}),
      T("Vault", "4% (up to 200)", {interest = {pct = 0.04, cap = 200}}),
      T("Treasury", "5% (up to 300)", {interest = {pct = 0.05, cap = 300}}),
      T("Royal Treasury", "8% (up to 600)", {interest = {pct = 0.08, cap = 600}}),
    }),
    P("Peon Labour", {
      T("Peons", "Every kill pays +1 gold", {bountyAll = 1}),
      T("More Peons", "+1 more", {bountyAll = 1}),
      T("Overseers", "Kills pay 20% more", {bountyMul = 0.2}),
      T("Taskmasters", "40% more", {bountyMul = 0.2}),
      T("Gold Rush", "Every 2 minutes, kills pay double for 30 s", {periodic = {E("rush", {kind = "rush", every = 120, t = 30})}}),
    }),
    P("Investment", {
      T("Investment", "Towers sell back for 85%", {sellRate = 0.85}),
      T("Shares", "90%", {sellRate = 0.9}),
      T("Bonds", "95%", {sellRate = 0.95}),
      T("Full Value", "Towers sell back for everything", {sellRate = 1}),
      T("Free Market", "Every upgrade costs 10% less", {discountAll = 0.1}),
    }),
  }})

TD.TOWER_ORDER = {"archer", "axe", "guard", "cannon", "ballista", "catapult", "barracks", "knight",
  "ogre", "demolition", "sappers", "mage", "ogremage", "deathknight", "dragon", "gryphon",
  "inventor", "zeppelin", "church", "altar", "blacksmith", "lumbermill", "temple", "goldmine"}
