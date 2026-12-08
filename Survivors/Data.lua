-- TidesAloft Survivors: content tables (heroes, skills, passives, enemies, waves)
local ADDON, ns = ...
local S = ns.SURV or {}
ns.SURV = S

S.ARENA = 96          -- arena is ARENA x ARENA tiles
S.STEP = 0.05         -- fixed simulation step
S.MAXSTEPS = 5        -- at most this many steps per Tick call
S.CAP = 400           -- live enemy cap
S.RING = 14           -- spawn ring radius (tiles from the hero)
S.RUNTIME = 900       -- 15:00 alive is a victory
S.HERO_HP = 120
S.BASE_REGEN = 0.25   -- HP per second; stray hits wear off between fights

-- heroes: WC2 unit, starting skill, the enemies they face
local HORDE = {"peon", "grunt", "axethrower", "ogre", "skeleton"}      -- who the Alliance heroes fight
local ALLIANCE = {"peasant", "footman", "archer", "knight", "skeleton"} -- who the Horde heroes fight
S.HEROES = {
  footman        = {main = "str", race = "human", unit = "unit-footman", skill = "sword", name = "Danath", title = "Footman", icon = "icon-ugly-guy", foes = HORDE,
                    passive = "shieldwall", ability = "shieldcharge", style = "Defender"},
  grunt          = {main = "str", race = "orc", unit = "unit-grunt", skill = "cleave", name = "Grom Hellscream", title = "Grunt", icon = "icon-beast-cry", foes = ALLIANCE,
                    passive = "bloodlust", ability = "leapsmash", hp = 160, style = "Brawler"},
  archer         = {main = "agi", race = "human", unit = "unit-archer", skill = "arrows", name = "Alleria", title = "Elven Archer", icon = "icon-female-hero", foes = HORDE,
                    passive = "eagleeye", ability = "tumble", hp = 120, style = "Kiter"},
  axethrower     = {main = "agi", race = "orc", unit = "unit-axethrower", skill = "axes", name = "Zul'jin", title = "Troll Axethrower", icon = "icon-sharp-axe", foes = ALLIANCE,
                    passive = "ricochet", ability = "berserk", style = "Ricochet"},
  knight         = {main = "str", race = "human", unit = "unit-knight", skill = "lance", name = "Turalyon", title = "Knight", icon = "icon-knight-rider", foes = HORDE,
                    passive = "momentum", ability = "charge", style = "Charger"},
  ogre           = {main = "str", race = "orc", unit = "unit-ogre", skill = "club", name = "Dentarg", title = "Ogre", icon = "icon-fad-man", foes = ALLIANCE,
                    passive = "ogrehide", ability = "groundslam", hp = 170, style = "Juggernaut"},
  mage           = {main = "int", race = "human", unit = "unit-mage", skill = "lightning", name = "Khadgar", title = "Mage", icon = "icon-white-mage", foes = HORDE,
                    passive = "arcane", ability = "blink", hp = 110, style = "Glass cannon"},
  ["death-knight"] = {main = "int", race = "orc", unit = "unit-death-knight", skill = "deathcoil", name = "Teron Gorefiend", title = "Death Knight", icon = "icon-evil-knight", foes = ALLIANCE,
                    passive = "unholy", ability = "deathdecay", style = "Lifesteal"},
  -- heroes of the Second War, unlocked by challenges
  uther          = {main = "str", race = "human", unit = "unit-paladin", skill = "holylight", name = "Uther Lightbringer", title = "Paladin", icon = "icon-man-of-light",
                    foes = HORDE, passive = "devotion", ability = "exorcism", hp = 140, style = "Healer"},
  lothar         = {main = "str", race = "human", unit = "unit-knight", skill = "sword", name = "Lothar", title = "Regent Lord", icon = "icon-wise-man",
                    foes = HORDE, passive = "commander", ability = "rally", hp = 150, style = "Commander"},
  kurdan         = {main = "agi", race = "human", unit = "unit-gryphon-rider", skill = "hammer", name = "Kurdan and Sky'ree", title = "Gryphon Rider", icon = "icon-flying-angel",
                    foes = HORDE, passive = "skyrider", ability = "dive", hp = 120, style = "Skirmisher"},
  chogall        = {main = "int", race = "orc", unit = "unit-ogre-mage", skill = "runes", name = "Cho'gall", title = "Ogre Mage", icon = "icon-double-head",
                    foes = ALLIANCE, passive = "twoheads", ability = "ogrelust", hp = 150, style = "Rune caster"},
  korgath        = {main = "str", race = "orc", unit = "unit-grunt", skill = "whirlwind", name = "Korgath Bladefist", title = "Blademaster", icon = "icon-quick-blade",
                    foes = ALLIANCE, passive = "bladefist", ability = "bladestorm", hp = 150, style = "Duelist"},
  deathwing      = {main = "int", race = "orc", unit = "unit-dragon", skill = "breath", name = "Deathwing", title = "Black Dragon", icon = "icon-fire-breeze",
                    foes = ALLIANCE, passive = "aspect", ability = "cataclysm", hp = 200, style = "Destroyer"},
}
-- five more, never in the hero order: their names and words come from the codex
S.HEROES.x01 = {race = "orc", unit = "unit-grunt", skill = "s01", ability = "a01", passive = "q01", icon = "icon-grunt",
                foes = ALLIANCE, hp = 160, secret = true, tint = {0.55, 0.75, 1}, style = ""}
S.HEROES.x02 = {race = "human", unit = "unit-mage", skill = "s02", ability = "a02", passive = "q02", icon = "icon-mage",
                foes = HORDE, hp = 110, secret = true, tint = {0.8, 0.95, 1}, style = ""}
S.HEROES.x03 = {race = "orc", unit = "unit-archer", skill = "s03", ability = "a03", passive = "q03", icon = "icon-ranger",
                foes = ALLIANCE, hp = 120, secret = true, tint = {0.55, 0.5, 0.75}, style = ""}
S.HEROES.x04 = {race = "human", unit = "unit-footman", skill = "s04", ability = "a04", passive = "q04", icon = "icon-footman",
                foes = HORDE, hp = 160, secret = true, tint = {1, 0.85, 0.45}, style = ""}
S.HEROES.x05 = {race = "human", unit = "unit-death-knight", skill = "s05", ability = "a05", passive = "q05", icon = "icon-death-knight",
                foes = HORDE, hp = 150, secret = true, tint = {0.7, 0.9, 1}, style = ""}
S.HEROES.x06 = {race = "orc", unit = "unit-grunt", skill = "s06", ability = "a06", passive = "q06", icon = "icon-battle-axe3",
                foes = ALLIANCE, hp = 170, secret = true, tint = {0.8, 0.55, 0.4}, style = ""}
S.HEROES.x07 = {race = "orc", unit = "unit-axethrower", skill = "s07", ability = "a07", passive = "q07", icon = "icon-berserker",
                foes = ALLIANCE, hp = 120, secret = true, tint = {0.45, 0.75, 0.85}, style = ""}
S.HEROES.x08 = {race = "human", unit = "unit-archer", skill = "s08", ability = "a08", passive = "q08", icon = "icon-ranger-marksmanship",
                foes = HORDE, hp = 120, secret = true, tint = {0.72, 0.66, 1}, style = ""}
S.HEROES.x09 = {race = "human", unit = "unit-mage", skill = "s09", ability = "a09", passive = "q09", icon = "icon-wise-man",
                foes = HORDE, hp = 125, secret = true, tint = {0.5, 0.9, 0.55}, style = ""}
S.HEROES.x10 = {race = "human", unit = "unit-footman", skill = "s10", ability = "a10", passive = "q10", icon = "icon-beast-cry",
                foes = HORDE, hp = 155, secret = true, tint = {0.62, 0.62, 0.68}, style = ""}
S.HEROES.x11 = {race = "human", unit = "unit-mage", skill = "s11", ability = "a11", passive = "q11", icon = "icon-heal",
                foes = HORDE, hp = 125, secret = true, tint = {1, 0.95, 0.75}, style = ""}
S.HEROES.x12 = {race = "human", unit = "unit-mage", skill = "s12", ability = "a12", passive = "q12", icon = "icon-man-of-light",
                foes = HORDE, hp = 125, secret = true, tint = {0.75, 0.8, 1}, style = ""}
S.HEROES.x13 = {race = "orc", unit = "unit-ogre", skill = "s13", ability = "a13", passive = "q13", icon = "icon-orc-shield3",
                foes = ALLIANCE, hp = 185, secret = true, tint = {0.8, 0.65, 0.5}, style = ""}
S.HEROES.x14 = {race = "human", unit = "unit-archer", skill = "s14", ability = "a14", passive = "q14", icon = "icon-ranger-scouting",
                foes = HORDE, hp = 125, secret = true, tint = {1, 0.7, 0.45}, style = ""}
S.HEROES.x15 = {race = "human", unit = "unit-dwarves", skill = "s15", ability = "a15", passive = "q15", icon = "icon-human-shield2",
                foes = HORDE, hp = 175, secret = true, tint = {0.65, 0.75, 1}, style = ""}
S.HEROES.x16 = {race = "orc", unit = "unit-mage", skill = "s16", ability = "a16", passive = "q16", icon = "icon-flame-shield",
                foes = ALLIANCE, hp = 115, secret = true, tint = {1, 0.55, 0.3}, style = ""}
S.HEROES.x17 = {race = "human", unit = "unit-paladin", skill = "s17", ability = "a17", passive = "q17", icon = "icon-human-stand-ground",
                foes = HORDE, hp = 180, secret = true, tint = {1, 0.9, 0.7}, style = ""}
S.HEROES.x18 = {race = "orc", unit = "unit-death-knight", skill = "s18", ability = "a18", passive = "q18", icon = "icon-evil-knight",
                foes = ALLIANCE, hp = 150, secret = true, tint = {0.55, 1, 0.5}, style = ""}
S.HEROES.x19 = {race = "human", unit = "unit-dragon", skill = "s19", ability = "a19", passive = "q19", icon = "icon-fire-breeze",
                foes = HORDE, hp = 160, secret = true, tint = {1, 0.5, 0.45}, style = ""}
S.HEROES.x20 = {race = "orc", unit = "unit-mage", skill = "s20", ability = "a20", passive = "q20", icon = "icon-invisibility",
                foes = ALLIANCE, hp = 120, secret = true, tint = {0.62, 0.55, 0.9}, style = ""}
S.SECRET_ORDER = {"x01", "x02", "x03", "x04", "x05", "x06", "x07", "x08", "x09", "x10", "x11", "x12", "x13", "x14", "x15",
                  "x16", "x17", "x18", "x19", "x20"}
S.HERO_ORDER = {"footman", "grunt", "archer", "axethrower", "knight", "ogre", "mage", "death-knight",
                "uther", "chogall", "lothar", "korgath", "kurdan", "deathwing"}


-- enemies: WC2 unit, tier (1 fodder, 2 soldier, 3 brute), XP dropped
S.ENEMIES = {
  peon       = {unit = "unit-peon", tier = 1}, peasant = {unit = "unit-peasant", tier = 1},
  skeleton   = {unit = "unit-skeleton", tier = 1},
  grunt      = {unit = "unit-grunt", tier = 2}, footman = {unit = "unit-footman", tier = 2},
  axethrower = {unit = "unit-axethrower", tier = 2}, archer = {unit = "unit-archer", tier = 2},
  ogre       = {unit = "unit-ogre", tier = 3}, knight = {unit = "unit-knight", tier = 3},
  -- round bosses only
  deathknight = {unit = "unit-death-knight", tier = 3}, goblin = {unit = "unit-goblin-sappers", tier = 3},
  daemon     = {unit = "unit-daemon", tier = 3}, dragon = {unit = "unit-dragon", tier = 3},
}
S.TIER_XP = {2, 4, 12}
S.TIER_SPEED = {0.75, 0.7, 0.62}  -- multiplier on the unit's own walk speed; never above 80% of the hero's, so you can always break away

-- skills: max level 8; numbers per level are in Skills.lua
S.SKILLS = {
  sword     = {name = "Sword", icon = "icon-sword1", max = 8, desc = "Slashes the foes in front of you."},
  axes      = {name = "Throwing Axes", icon = "icon-throwing-axe3", max = 8, desc = "Throws axes that bounce once."},
  arrows    = {name = "Arrows", icon = "icon-arrow1", max = 8, desc = "Shoots the nearest foe."},
  fireball  = {name = "Fireball", icon = "icon-fireball", max = 8, desc = "A fireball that bursts on impact."},
  deathcoil = {name = "Death Coil", icon = "icon-death-coil", max = 8, desc = "A homing coil that pierces foes."},
  whirlwind = {name = "Whirlwind", icon = "icon-whirlwind", max = 8, desc = "A storm that wanders and shreds."},
  -- their own weapons (names and words from the codex)
  s01 = {icon = "icon-runestone", max = 8, signature = "x01"},
  s02 = {icon = "icon-ice-bringer", max = 8, signature = "x02", spell = true},
  s03 = {icon = "icon-longbow", max = 8, signature = "x03"},
  s04 = {icon = "icon-sword3", max = 8, signature = "x04"},
  s05 = {icon = "icon-touch-of-darkness", max = 8, signature = "x05"},
  s06 = {icon = "icon-sharp-axe", max = 8, signature = "x06"},
  s07 = {icon = "icon-ugly-guy", max = 8, signature = "x07", spell = true},
  s08 = {icon = "icon-arrow3", max = 8, signature = "x08"},
  s09 = {icon = "icon-runes", max = 8, signature = "x09", spell = true},
  s10 = {icon = "icon-quick-blade", max = 8, signature = "x10"},
  s11 = {icon = "icon-exorcism", max = 8, signature = "x11", spell = true},
  s12 = {icon = "icon-holy-vision", max = 8, signature = "x12", spell = true},
  s13 = {icon = "icon-battle-axe1", max = 8, signature = "x13"},
  s14 = {icon = "icon-arrow2", max = 8, signature = "x14"},
  s15 = {icon = "icon-lightning", max = 8, signature = "x15"},
  s16 = {icon = "icon-fireball", max = 8, signature = "x16", spell = true},
  s17 = {icon = "icon-sword2", max = 8, signature = "x17"},
  s18 = {icon = "icon-touch-of-darkness", max = 8, signature = "x18"},
  s19 = {icon = "icon-fire-breeze", max = 8, signature = "x19", spell = true},
  s20 = {icon = "icon-polymorph", max = 8, signature = "x20", spell = true},
  -- signature weapons: only their hero is offered them
  cleave    = {name = "Cleave", icon = "icon-battle-axe1", max = 8, signature = "grunt", desc = "A wide, heavy axe swing."},
  lance     = {name = "Lance", icon = "icon-knight", max = 8, signature = "knight", desc = "Thrusts far ahead, through every foe."},
  club      = {name = "Club", icon = "icon-ogre", max = 8, signature = "ogre", desc = "Slow, huge, knocks foes flying."},
  -- unlocked by challenges, then offered to everyone (the mage starts with chain lightning)
  lightning = {name = "Chain Lightning", icon = "icon-lightning", max = 8, spell = true, desc = "Strikes a foe and jumps to others."},
  blizzard  = {name = "Blizzard", icon = "icon-blizzard", max = 8, spell = true, desc = "Ice storms where the foes are."},
  -- spells and engines of the Second War (Arsenal.lua)
  hammer      = {name = "Gryphon Hammer", icon = "icon-gryphon-rider", max = 8, desc = "A storm hammer that bounces down a line of foes."},
  breath      = {name = "Dragon Breath", icon = "icon-dragon", max = 8, desc = "A cone of fire in front of you."},
  bolt        = {name = "Ballista Bolt", icon = "icon-ballista", max = 8, desc = "A slow, huge bolt through everything in its path."},
  runes       = {name = "Runes", icon = "icon-runes", max = 8, spell = true, desc = "Lays runes that burst under the foes."},
  flameshield = {name = "Flame Shield", icon = "icon-flame-shield", max = 8, spell = true, desc = "Fire circles you, burning what it touches."},
  polymorph   = {name = "Polymorph", icon = "icon-polymorph", max = 8, spell = true, desc = "Turns the toughest nearby foe into a harmless critter."},
  sappers     = {name = "Goblin Sappers", icon = "icon-goblin-sappers", max = 8, desc = "Sappers run at the foes and blow up."},
  holylight   = {name = "Holy Light", icon = "icon-heal", max = 8, spell = true, desc = "Heals you and sears the foes around you."},
  slow        = {name = "Slow", icon = "icon-slow", max = 8, spell = true, desc = "Foes near you move slower and wither."},
}
S.SKILLS.fireball.spell, S.SKILLS.deathcoil.spell = true, true
S.SKILL_ORDER = {"sword", "axes", "arrows", "fireball", "deathcoil", "whirlwind", "cleave", "lance", "club", "lightning", "blizzard",
                 "hammer", "breath", "bolt", "runes", "flameshield", "polymorph", "sappers", "holylight", "slow"}

-- evolutions: a skill at its top level, plus the passive named here (any rank), offers the evolved
-- skill at level-up; it replaces the skill and is far stronger (Arsenal.lua)
-- evolutions open from this run level; their power is the higher of the run's damage multiplier
-- and this floor by time (seconds, multiplier; straight lines between), then better a rank up to 5
S.EVO_LEVEL = 20
S.EVO_FLOOR = {{0, 1.0}, {300, 1.35}, {600, 1.8}, {900, 2.3}}
-- (each rank past the first: +12% damage and fires 7% sooner)
S.EVO_RANKS, S.EVO_RANK, S.EVO_HASTE = 5, 0.12, 0.07
S.EVOLUTIONS = {
  {from = "sword",       passive = "damage", to = "runeblade",   name = "Runeblade",          icon = "icon-sword3",          desc = "Lothar's runed blade: two great sweeping arcs."},
  {from = "axes",        passive = "frenzy", to = "axestorm",    name = "Berserker Storm",    icon = "icon-berserker",       desc = "A whirl of axes that ricochet through the crowd."},
  {from = "arrows",      passive = "magnet", to = "volley",      name = "Ranger's Volley",    icon = "icon-ranger",          desc = "Arrows rain on everything in range."},
  {from = "fireball",    passive = "haste",  to = "firestorm",   name = "Firestorm",          icon = "icon-fireball",        desc = "Fireballs in every direction."},
  {from = "deathcoil",   passive = "regen",  to = "soulharvest", name = "Soul Harvest",       icon = "icon-death-coil",      desc = "Coils that seek out every foe nearby."},
  {from = "lightning",   passive = "keen",   to = "thunder",     name = "Kirin Tor's Wrath", icon = "icon-lightning",         desc = "Lightning that never stops jumping."},
  {from = "blizzard",    passive = "armor",  to = "winter",      name = "Endless Winter",     icon = "icon-blizzard",        desc = "The whole field freezes."},
  {from = "whirlwind",   passive = "damage", to = "maelstrom",   name = "Maelstrom",          icon = "icon-whirlwind",       desc = "Storms that tear through the horde."},
  {from = "hammer",      passive = "keen",   to = "stormhammer", name = "Stormhammer",        icon = "icon-flying-angel",    desc = "Hammers that thunder from foe to foe."},
  {from = "breath",      passive = "regen",  to = "inferno",     name = "Inferno",            icon = "icon-fire-breeze",     desc = "Deathwing's own fire."},
  {from = "flameshield", passive = "armor",  to = "ringoffire",  name = "Ring of Fire",       icon = "icon-flame-shield",    desc = "A wall of flame that never goes out."},
  {from = "runes",       passive = "magnet", to = "runefield",   name = "Rune Field",         icon = "icon-runes",           desc = "Runes everywhere the foes walk."},
}

-- passives: max level 5; per-level effect
S.PASSIVES = {
  armor  = {name = "Thick Hide", icon = "icon-human-shield1", max = 5, per = 1, desc = "+1 armor"},
  damage = {name = "Sharpened Steel", icon = "icon-sword2", max = 5, stat = "main", per = 100, desc = "+100 main stat (+10% damage)"},
  haste  = {name = "Haste", icon = "icon-haste", max = 5, stat = "speed", per = 100, desc = "+100 Speed (+10% move speed)"},
  frenzy = {name = "Bloodlust", icon = "icon-bloodlust", max = 5, stat = "haste", per = 80, desc = "+80 Haste (-8% cooldowns)"},
  magnet = {name = "Rune of Reach", icon = "icon-runes", max = 5, per = 0.75, desc = "+0.75 pickup range"},
  regen  = {name = "Regeneration", icon = "icon-berserker-regeneration", max = 5, per = 0.3, desc = "+0.3 HP per second"},
  keen   = {name = "Keen Eye", icon = "icon-ranger-marksmanship", max = 5, stat = "crit", per = 40, desc = "+40 Crit (+4% crit chance; crits deal double)"},
  pierce = {name = "Piercing Shots", icon = "icon-arrow3", max = 3, per = 1, desc = "Your missiles pass through 1 more foe"},
  tome   = {name = "Tome of Knowledge", icon = "icon-mage-tower", max = 5, per = 0.08, desc = "+8% experience"},
  -- the schools' own (Themes.lua): +10% to that school's skills a rank, and a twist at rank 3
  weaponry     = {name = "Weaponry",     icon = "icon-sword3",          max = 5, per = 0.10, school = "steel",  desc = "+10% Steel skill damage"},
  pyromancy    = {name = "Pyromancy",    icon = "icon-fireball",        max = 5, per = 0.10, school = "fire",   desc = "+10% Fire skill damage"},
  frostcraft   = {name = "Frostcraft",   icon = "icon-blizzard",        max = 5, per = 0.10, school = "frost",  desc = "+10% Frost skill damage"},
  stormcalling = {name = "Stormcalling", icon = "icon-lightning",       max = 5, per = 0.10, school = "storm",  desc = "+10% Storm skill damage"},
  arcana       = {name = "Arcana",       icon = "icon-runes",           max = 5, per = 0.10, school = "arcane", desc = "+10% Arcane skill damage"},
  necromancy   = {name = "Necromancy",   icon = "icon-death-coil",      max = 5, per = 0.10, school = "shadow", desc = "+10% Shadow skill damage"},
  faith        = {name = "Faith",        icon = "icon-holy-vision",     max = 5, per = 0.10, school = "holy",   desc = "+10% Holy skill damage"},
}
S.PASSIVE_ORDER = {"armor", "damage", "haste", "frenzy", "magnet", "regen", "keen", "pierce", "tome",
                   "weaponry", "pyromancy", "frostcraft", "stormcalling", "arcana", "necromancy", "faith"}
S.MAXOWNED = 6
-- elites: one at 1:00, then every 2:30 (six in a full run), the wave's toughest kind with 8x health; they drop a chest
S.ELITE = {start = 60, gap = 150, hpMul = 8, chestGold = 15}
-- gold piles: chance per kill (times the foe's tier) and gold per tier
S.GOLD_DROP = {chance = 0.07, perTier = 3}
-- dash (Space): a quick burst with a moment of invulnerability
S.DASH = {dist = 3.5, time = 0.18, cd = 2.5, safe = 0.35}
-- brutes (ogres, knights) wind up a slam you can see coming
S.SLAM = {range = 2.4, radius = 1.6, delay = 1.0, cd = 6}
-- catapult barrages: patterns of marked blasts, every 32-44 s from 2:00; they hurt foes too
S.BARRAGE = {start = 120, gapMin = 32, gapMax = 44}
-- the magnet: a rare drop that pulls every orb and gold pile on the field to you
S.MAGNET_CHANCE = 0.004   -- per kill, times the foe's tier
S.MAGNET_GAP = 45         -- seconds after one is picked up before another can drop

-- XP needed to go from level L to L+1
function S.XPNEED(L)
  if L < 20 then return 5 + 10 * (L - 1) end
  return 185 + 13 * (L - 19)
end

-- waves, one row per minute: which enemies (by slot in the hero's foes list), spawns per second, HP multiplier
-- foe slots: 1 fodder worker, 2 soldier, 3 ranged, 4 brute, 5 skeleton
S.WAVES = {
  {minute = 0,  kinds = {1},          perSecond = 0.6,  hpMul = 1.0},
  {minute = 1,  kinds = {1, 5},       perSecond = 0.9,  hpMul = 1.0},
  {minute = 2,  kinds = {1, 2, 5},    perSecond = 1.2,  hpMul = 1.1},
  {minute = 3,  kinds = {2, 5},       perSecond = 1.6,  hpMul = 1.2},
  {minute = 4,  kinds = {2, 3, 5},    perSecond = 2.0,  hpMul = 1.3},
  {minute = 5,  kinds = {1, 2, 3, 4}, perSecond = 2.5,  hpMul = 1.5},
  {minute = 6,  kinds = {2, 3, 5},    perSecond = 3.0,  hpMul = 1.7},
  {minute = 7,  kinds = {2, 4, 5},    perSecond = 3.6,  hpMul = 1.9},
  {minute = 8,  kinds = {2, 3, 4},    perSecond = 4.2,  hpMul = 2.2},
  {minute = 9,  kinds = {1, 2, 3, 4, 5}, perSecond = 5.0, hpMul = 2.5},
  {minute = 10, kinds = {2, 3, 4},    perSecond = 7.0, hpMul = 3.2},
  {minute = 11, kinds = {3, 4, 5},    perSecond = 9.0, hpMul = 3.8},
  {minute = 12, kinds = {2, 4, 5},    perSecond = 11.0, hpMul = 4.6},
  {minute = 13, kinds = {2, 3, 4},    perSecond = 14.0, hpMul = 5.5},
  {minute = 14, kinds = {2, 3, 4, 5}, perSecond = 18.0, hpMul = 6.5},
}
