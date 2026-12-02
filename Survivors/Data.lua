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
  footman        = {race = "human", unit = "unit-footman", skill = "sword", name = "Footman", icon = "icon-footman", foes = HORDE,
                    passive = "shieldwall", ability = "shieldcharge", style = "Defender"},
  grunt          = {race = "orc", unit = "unit-grunt", skill = "cleave", name = "Grunt", icon = "icon-grunt", foes = ALLIANCE,
                    passive = "bloodlust", ability = "leapsmash", hp = 160, style = "Brawler"},
  archer         = {race = "human", unit = "unit-archer", skill = "arrows", name = "Elven Archer", icon = "icon-archer", foes = HORDE,
                    passive = "eagleeye", ability = "tumble", hp = 120, style = "Kiter"},
  axethrower     = {race = "orc", unit = "unit-axethrower", skill = "axes", name = "Troll Axethrower", icon = "icon-axethrower", foes = ALLIANCE,
                    passive = "ricochet", ability = "berserk", style = "Ricochet"},
  knight         = {race = "human", unit = "unit-knight", skill = "lance", name = "Knight", icon = "icon-knight", foes = HORDE,
                    passive = "momentum", ability = "charge", style = "Charger"},
  ogre           = {race = "orc", unit = "unit-ogre", skill = "club", name = "Ogre", icon = "icon-ogre", foes = ALLIANCE,
                    passive = "ogrehide", ability = "groundslam", hp = 170, style = "Juggernaut"},
  mage           = {race = "human", unit = "unit-mage", skill = "lightning", name = "Mage", icon = "icon-mage", foes = HORDE,
                    passive = "arcane", ability = "blink", hp = 110, style = "Glass cannon"},
  ["death-knight"] = {race = "orc", unit = "unit-death-knight", skill = "deathcoil", name = "Death Knight", icon = "icon-death-knight", foes = ALLIANCE,
                    passive = "unholy", ability = "deathdecay", style = "Lifesteal"},
}
S.HERO_ORDER = {"footman", "grunt", "archer", "axethrower", "knight", "ogre", "mage", "death-knight"}


-- enemies: WC2 unit, tier (1 fodder, 2 soldier, 3 brute), XP dropped
S.ENEMIES = {
  peon       = {unit = "unit-peon", tier = 1}, peasant = {unit = "unit-peasant", tier = 1},
  skeleton   = {unit = "unit-skeleton", tier = 1},
  grunt      = {unit = "unit-grunt", tier = 2}, footman = {unit = "unit-footman", tier = 2},
  axethrower = {unit = "unit-axethrower", tier = 2}, archer = {unit = "unit-archer", tier = 2},
  ogre       = {unit = "unit-ogre", tier = 3}, knight = {unit = "unit-knight", tier = 3},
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
  -- signature weapons: only their hero is offered them
  cleave    = {name = "Cleave", icon = "icon-battle-axe1", max = 8, signature = "grunt", desc = "A wide, heavy axe swing."},
  lance     = {name = "Lance", icon = "icon-knight", max = 8, signature = "knight", desc = "Thrusts far ahead, through every foe."},
  club      = {name = "Club", icon = "icon-ogre", max = 8, signature = "ogre", desc = "Slow, huge, knocks foes flying."},
  -- unlocked by challenges, then offered to everyone (the mage starts with chain lightning)
  lightning = {name = "Chain Lightning", icon = "icon-lightning", max = 8, spell = true, desc = "Strikes a foe and jumps to others."},
  blizzard  = {name = "Blizzard", icon = "icon-blizzard", max = 8, spell = true, desc = "Ice storms where the foes are."},
}
S.SKILLS.fireball.spell, S.SKILLS.deathcoil.spell = true, true
S.SKILL_ORDER = {"sword", "axes", "arrows", "fireball", "deathcoil", "whirlwind", "cleave", "lance", "club", "lightning", "blizzard"}

-- passives: max level 5; per-level effect
S.PASSIVES = {
  armor  = {name = "Thick Hide", icon = "icon-human-shield1", max = 5, per = 1, desc = "+1 armor"},
  damage = {name = "Sharpened Steel", icon = "icon-sword2", max = 5, per = 0.10, desc = "+10% damage"},
  haste  = {name = "Haste", icon = "icon-haste", max = 5, per = 0.10, desc = "+10% move speed"},
  frenzy = {name = "Bloodlust", icon = "icon-bloodlust", max = 5, per = 0.08, desc = "-8% cooldowns"},
  magnet = {name = "Rune of Reach", icon = "icon-runes", max = 5, per = 0.75, desc = "+0.75 pickup range"},
  regen  = {name = "Regeneration", icon = "icon-berserker-regeneration", max = 5, per = 0.3, desc = "+0.3 HP per second"},
}
S.PASSIVE_ORDER = {"armor", "damage", "haste", "frenzy", "magnet", "regen"}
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
