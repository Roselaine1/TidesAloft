-- TidesAloft Survivors: spec trees. Every hero has two specs; each spec is a tree of five rows:
--   row 1 and row 3: stat nodes (four each, 5 ranks)
--   row 2 and row 4: a fork, pick one of two (5 ranks)
--   row 5: a capstone, pick one of two (1 rank), and Mastery training (10 ranks)
-- One pool of points (S.TalentPoints); every hero spends the whole pool in their own tree, and
-- switching spec is free. A spec also gives its Mastery effect for nothing.
local ADDON, ns = ...
local S = ns.SURV
local floor, max, min, random = math.floor, math.max, math.min, math.random
local sqrt, cos, sin, PI = math.sqrt, math.cos, math.sin, math.pi

S.TALENT_ROW_GATE = 3     -- a row needs 3 points per row above it, in the spec
S.REBUILD_FEE = 50
S.SPEC_ROWS = 5

---------------------------------------------------------------------------
-- stat nodes (the old shared tree's nodes): stat = gear-style stats per rank, rule = a run rule
---------------------------------------------------------------------------
S.SPEC_NODE = {
  blades    = {name = "Sharpened Blades", icon = "icon-sword2", ranks = 5, stat = {dmg = 0.04}, desc = "+4% damage per rank"},
  keen      = {name = "Keen Edge", icon = "icon-arrow2", ranks = 5, rule = "keen", desc = "+4% crit chance per rank"},
  strikes   = {name = "Swift Strikes", icon = "icon-battle-axe2", ranks = 5, stat = {cdr = 0.03}, desc = "-3% cooldowns per rank"},
  execute   = {name = "Executioner", icon = "icon-battle-axe3", ranks = 5, rule = "execute", desc = "+8% damage per rank to foes below 30% health"},
  slayer    = {name = "Giant Slayer", icon = "icon-ogre", ranks = 5, rule = "slayer", desc = "+8% damage per rank to elites and bosses"},
  precision = {name = "Deadly Precision", icon = "icon-ranger-marksmanship", ranks = 5, rule = "precision", desc = "Crits deal +20% more per rank"},
  barrage   = {name = "Barrage", icon = "icon-arrow3", ranks = 3, stat = {area = 0.08}, rule = "barrage", desc = "+8% area per rank; rank 3 also +1 projectile"},
  tough     = {name = "Toughness", icon = "icon-human-shield1", ranks = 5, stat = {hp = 25}, desc = "+25 Stamina per rank"},
  plating   = {name = "Plating", icon = "icon-orc-shield2", ranks = 5, stat = {armor = 1}, desc = "+1 armor per rank"},
  regen     = {name = "Regeneration", icon = "icon-berserker-regeneration", ranks = 5, stat = {regen = 0.12}, desc = "+0.12 health per second per rank"},
  thorns    = {name = "Thorns", icon = "icon-human-wall", ranks = 5, rule = "thorns", desc = "Foes that hit you in melee take 6 damage per rank"},
  ward      = {name = "Blast Ward", icon = "icon-flame-shield", ranks = 5, rule = "ward", desc = "-6% damage per rank from marked blasts and cursed ground"},
  laststand = {name = "Last Stand", icon = "icon-orc-shield3", ranks = 3, rule = "laststand", desc = "Below 25% health: +2 armor per rank"},
  recovery  = {name = "Quick Recovery", icon = "icon-heal", ranks = 3, rule = "recovery", desc = "+0.1 s untouchable after a hit, per rank"},
  reach     = {name = "Rune Reach", icon = "icon-runes", ranks = 5, stat = {magnet = 0.25}, desc = "+0.25 pickup range per rank"},
  fleet     = {name = "Fleet Foot", icon = "icon-haste", ranks = 5, stat = {speed = 0.03}, desc = "+3% move speed per rank"},
  rethink   = {name = "Second Thoughts", icon = "icon-holy-vision", ranks = 3, rule = "rerolls", desc = "+1 level-up reroll per run, per rank"},
  banish    = {name = "Banishment", icon = "icon-polymorph", ranks = 3, rule = "banishes", desc = "+1 level-up banish per run, per rank"},
  study     = {name = "Quick Study", icon = "icon-mage-tower", ranks = 5, rule = "study", desc = "+4% experience per rank"},
  escape    = {name = "Escape Artist", icon = "icon-invisibility", ranks = 5, rule = "escape", desc = "-8% dash and Space-ability cooldowns per rank"},
  treasure  = {name = "Treasure Hunter", icon = "icon-harvest", ranks = 5, rule = "treasure", desc = "8% chance per rank that a chest's item is one rarity higher"},
  salvage   = {name = "Salvage", icon = "icon-repair", ranks = 3, rule = "salvage", desc = "Keep 10% more of your gold when you lose, per rank"},
  merchant  = {name = "Merchant's Favour", icon = "icon-peasant", ranks = 2, rule = "merchant", desc = "Rank 1: one more shop item. Rank 2: the shop's rare can be epic"},
  hoarder   = {name = "Hoarder", icon = "icon-gold-mine", ranks = 5, stat = {gold = 0.10}, desc = "+10% gold found per rank"},
  secondwind = {name = "Second Wind", icon = "icon-exorcism", ranks = 1, rule = "secondwind", desc = "Once per run, get back up at half health"},
  training  = {name = "Mastery Training", icon = "icon-gnomish-inventor", ranks = 10, stat = {mastery = 15}, desc = "+15 Mastery per rank (and your spec's Mastery effect grows with it)"},
}

---------------------------------------------------------------------------
-- forks (rows 2 and 4): 5 ranks, "per rank"
---------------------------------------------------------------------------
S.SPEC_FX = {
  sigDmg   = {icon = "icon-sword3", desc = "+8% damage per rank with your weapon skill"},
  sigCd    = {icon = "icon-haste", desc = "-5% cooldown per rank on your weapon skill"},
  abDmg    = {icon = "icon-flame-shield", desc = "+12% damage per rank with your Space ability"},
  abCd     = {icon = "icon-invisibility", desc = "-6% cooldown per rank on your Space ability"},
  area     = {icon = "icon-blizzard", desc = "+5% area per rank"},
  crit     = {icon = "icon-arrow2", desc = "+20 Critical Strike per rank"},
  critDmg  = {icon = "icon-ranger-marksmanship", desc = "Crits deal +12% more per rank"},
  burn     = {icon = "icon-fireball", desc = "6% chance per rank that a hit sets the foe burning (40% of the hit over 3 s)"},
  chill    = {icon = "icon-slow", desc = "6% chance per rank that a hit slows the foe by half for 2 s"},
  kills    = {icon = "icon-heal", desc = "Each kill heals 0.3 health per rank"},
  petDmg   = {icon = "icon-skeleton", desc = "Your allies deal +25% damage per rank"},
  petHp    = {icon = "icon-human-shield2", desc = "Your allies have +20% health and last 10% longer per rank"},
  petCount = {icon = "icon-footman", desc = "Rank 3 and rank 5: one more ally each time allies are called"},
  guard    = {icon = "icon-human-shield3", desc = "-3% damage taken per rank"},
  elite    = {icon = "icon-ogre", desc = "+8% damage per rank to elites and bosses"},
  dash     = {icon = "icon-quick-blade", desc = "-8% dash cooldown per rank; your dash cuts through foes for 15 damage per rank"},
}

---------------------------------------------------------------------------
-- capstones (row 5): each changes how the hero plays
---------------------------------------------------------------------------
S.SPEC_CAP = {
  echo      = {icon = "icon-sword3", desc = "Your weapon skill strikes again a moment later, at 60%."},
  nova      = {icon = "icon-fire-breeze", desc = "Every 20 kills, a nova bursts from you, hitting everything close."},
  banner    = {icon = "icon-human-wall", desc = "Your Space ability plants a banner for 8 s: near it you deal +40% damage, and allies +60%."},
  legion    = {icon = "icon-footman", desc = "Three guards fight beside you all run long; a fallen guard returns 15 s later.", pet = true},
  martyr    = {icon = "icon-death-coil", desc = "Your allies deal +30% damage and explode when they fall or leave.", pet = true},
  bloodpact = {icon = "icon-bloodlust", desc = "5% of the damage you deal heals you (no cap), but 15% less max health."},
  stand     = {icon = "icon-human-stand-ground", desc = "Standing still: +50% damage and 30% less damage taken. Moving loses it."},
  momentum  = {icon = "icon-haste", desc = "Moving builds up to +60% damage over 4 s; stopping loses it."},
  shatter   = {icon = "icon-blizzard", desc = "Slowed and burning foes take +50% damage, and your crits on them burst."},
  duelist   = {icon = "icon-quick-blade", desc = "+60% damage to elites and bosses, but 20% less area."},
  storm     = {icon = "icon-lightning", desc = "Every third weapon strike also calls lightning down on four foes."},
  phoenix   = {icon = "icon-heal", desc = "Once a round, a killing blow instead leaves you at 40% health in a burst of fire."},
  overdrive = {icon = "icon-berserker", desc = "Your Space ability comes back 45% sooner, but each use costs 6% of your health."},
  aura      = {icon = "icon-flame-shield", desc = "Foes within 2.5 tiles of you burn twice a second."},
}

---------------------------------------------------------------------------
-- Mastery effects: a base, and more per point of Mastery rating
---------------------------------------------------------------------------
S.SPEC_MASTERY = {
  skill   = {base = 0.15, per = 0.001,  text = "+%d%% damage with your weapon skill"},
  ability = {base = 0.20, per = 0.0012, text = "+%d%% damage with your Space ability"},
  pet     = {base = 0.50, per = 0.002,  text = "Allies: +%d%% damage and health"},
  burn    = {base = 0.15, per = 0.0008, text = "Every hit burns for %d%% more over 3 s"},
  heal    = {base = 0.30, per = 0.0015, text = "+%d%% healing, and +%d%% damage while above 80%% health"},
  crit    = {base = 0.20, per = 0.001,  text = "Crits deal +%d%% more"},
  area    = {base = 0.10, per = 0.0005, text = "+%d%% area"},
  guard   = {base = 0.06, per = 0.0003, cap = 0.3, text = "-%d%% damage taken"},
  speed   = {base = 0.06, per = 0.0005, text = "+%d%% move speed"},
}
function S.MasteryValue(kind, rating)
  local M = S.SPEC_MASTERY[kind]
  if not M then return 0 end
  local v = M.base + M.per * (rating or 0)
  if M.cap then v = min(M.cap, v) end
  return v
end

---------------------------------------------------------------------------
-- the trees: per hero, two specs. r1/r3: stat nodes; r2/r4: forks {fx, fx}; caps: {cap, cap}.
-- Names: a fork or capstone can carry its own name ("fx=Name"); secret heroes' names come from the codex.
---------------------------------------------------------------------------
local T = {}
S.SPECS = T
local function spec(id, name, mastery, r1, r2, r3, r4, caps, desc, pets)
  return {id = id, name = name, mastery = mastery, r1 = r1, r2 = r2, r3 = r3, r4 = r4, caps = caps, desc = desc, pets = pets}
end
T.footman = {
  spec("protection", "Protection", "guard", {"tough", "plating", "regen", "thorns"}, {"guard=Shield Block", "abDmg=Shield Slam"},
       {"ward", "laststand", "rethink", "banish"}, {"kills=Victory Rush", "elite=Shield of the Realm"}, {"stand=Last Bastion", "phoenix=Hold the Line"},
       "Danath holds: harder to kill the longer he stands."),
  spec("arms", "Arms", "skill", {"blades", "keen", "strikes", "execute"}, {"sigDmg=Mortal Strike", "sigCd=Swift Steel"},
       {"precision", "slayer", "tough", "fleet"}, {"critDmg=Deep Wounds", "burn=Rend"}, {"echo=Sweeping Strikes", "duelist=Colossus Smash"},
       "Danath attacks: bigger, faster swings."),
}
T.grunt = {
  spec("fury", "Fury", "crit", {"blades", "keen", "strikes", "fleet"}, {"sigCd=Flurry", "crit=Rampage"},
       {"precision", "execute", "regen", "tough"}, {"kills=Bloodthirst", "critDmg=Raging Blow"}, {"momentum=Unstoppable Fury", "bloodpact=Blood Frenzy"},
       "Grom's blood runs hot: crits and speed."),
  spec("warbringer", "Warbringer", "ability", {"tough", "plating", "blades", "escape"}, {"abDmg=Heroic Leap", "abCd=Warbringer"},
       {"strikes", "slayer", "thorns", "regen"}, {"area=Shockwave", "guard=Iron Skin"}, {"overdrive=Endless Leap", "nova=War Cry"},
       "Grom leaps into the fight, again and again."),
}
T.archer = {
  spec("marksman", "Marksman", "crit", {"keen", "blades", "precision", "reach"}, {"sigDmg=Aimed Shot", "critDmg=Lethal Shots"},
       {"slayer", "execute", "fleet", "tough"}, {"elite=Hunter's Mark", "crit=Trueshot"}, {"duelist=Kill Shot", "storm=Trueshot Volley"},
       "Alleria picks her mark and never misses."),
  spec("ranger", "Ranger", "area", {"barrage", "strikes", "fleet", "reach"}, {"area=Volley", "sigCd=Rapid Fire"},
       {"blades", "keen", "escape", "rethink"}, {"chill=Concussive Shot", "dash=Disengage"}, {"echo=Multi-Shot", "momentum=Skirmisher"},
       "Alleria rains arrows on the whole field."),
}
T.axethrower = {
  spec("headhunter", "Headhunter", "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg=Heavy Axes", "sigCd=Quick Throw"},
       {"slayer", "execute", "fleet", "tough"}, {"critDmg=Headhunt", "elite=Trophy Hunter"}, {"echo=Twin Axes", "duelist=The Last Head"},
       "Zul'jin throws harder, faster, and at the biggest target."),
  spec("berserker", "Berserker", "speed", {"fleet", "regen", "strikes", "tough"}, {"abCd=Endless Rage", "abDmg=Berserker Fury"},
       {"blades", "keen", "escape", "thorns"}, {"kills=Troll Blood", "guard=Hardened Skin"}, {"overdrive=Frenzy", "bloodpact=Blood Ritual"},
       "Zul'jin goes berserk more often, and heals as he kills."),
}
T.knight = {
  spec("vanguard", "Vanguard", "ability", {"blades", "fleet", "escape", "tough"}, {"abDmg=Thundering Charge", "dash=Trample"},
       {"strikes", "slayer", "plating", "regen"}, {"guard=Mounted Armor", "elite=Lance of the Realm"}, {"momentum=Unstoppable", "banner=Standard of the Alliance"},
       "Turalyon never stops moving: charge, trample, charge."),
  spec("crusader", "Crusader", "heal", {"tough", "regen", "plating", "blades"}, {"kills=Holy Vigor", "guard=Blessed Plate"},
       {"ward", "recovery", "strikes", "keen"}, {"burn=Holy Fire", "area=Crusader Aura"}, {"aura=Consecration", "phoenix=Divine Shield"},
       "Turalyon fights in the Light: he heals, and the ground burns his foes."),
}
T.ogre = {
  spec("juggernaut", "Juggernaut", "guard", {"tough", "plating", "thorns", "regen"}, {"guard=Thick Hide", "kills=Feast"},
       {"laststand", "ward", "blades", "recovery"}, {"area=Wide Swing", "abDmg=Crushing Slam"}, {"stand=Immovable", "aura=Crushing Presence"},
       "Dentarg plants his feet and lets the horde break on him."),
  spec("brute", "Brute", "crit", {"blades", "keen", "strikes", "tough"}, {"critDmg=Skull Cracker", "sigDmg=Bigger Club"},
       {"precision", "slayer", "execute", "fleet"}, {"abCd=Ground Pounder", "elite=Giant Killer"}, {"nova=Earthshaker", "echo=Double Smash"},
       "Dentarg hits so hard the ground answers."),
}
T.mage = {
  spec("frost", "Frost", "area", {"barrage", "strikes", "keen", "reach"}, {"chill=Frostbolt", "area=Cone of Cold"},
       {"blades", "precision", "escape", "tough"}, {"sigCd=Brain Freeze", "crit=Ice Lance"}, {"shatter=Shatter", "storm=Comet Storm"},
       "Khadgar slows the horde, then breaks it."),
  spec("fire", "Fire", "burn", {"blades", "keen", "precision", "barrage"}, {"burn=Ignite", "sigDmg=Pyroblast"},
       {"strikes", "execute", "escape", "tough"}, {"critDmg=Hot Streak", "area=Flamestrike"}, {"nova=Combustion", "echo=Twin Pyres"},
       "Khadgar sets the field on fire and lets it spread."),
}
T["death-knight"] = {
  spec("necromancer", "Necromancer", "pet", {"tough", "blades", "strikes", "regen"}, {"petCount=Raise Dead", "petHp=Bone Armor"},
       {"keen", "ward", "fleet", "plating"}, {"petDmg=Unholy Frenzy", "kills=Death Pact"}, {"legion=Army of the Dead", "martyr=Corpse Explosion"},
       "Teron's dead stay up, and there are more of them.", true),
  spec("reaper", "Reaper", "heal", {"blades", "keen", "regen", "tough"}, {"kills=Soul Harvest", "sigDmg=Death Coil"},
       {"strikes", "execute", "plating", "ward"}, {"burn=Plague", "abDmg=Death and Decay"}, {"bloodpact=Soul Reaper", "aura=Death's Embrace"},
       "Teron drinks the life of everything he kills."),
}
T.uther = {
  spec("holy", "Holy", "heal", {"tough", "regen", "plating", "strikes"}, {"kills=Beacon of Light", "guard=Devotion Aura"},
       {"ward", "recovery", "blades", "reach"}, {"sigCd=Holy Shock", "area=Light of Dawn"}, {"aura=Consecration", "phoenix=Lay on Hands"},
       "Uther outlasts anything: the Light keeps him standing."),
  spec("retribution", "Retribution", "ability", {"blades", "keen", "strikes", "tough"}, {"abDmg=Exorcism", "abCd=Art of War"},
       {"precision", "slayer", "regen", "fleet"}, {"critDmg=Templar's Verdict", "burn=Judgement"}, {"overdrive=Avenging Wrath", "nova=Divine Storm"},
       "Uther takes the Light to the horde."),
}
T.lothar = {
  spec("commander", "Commander", "pet", {"tough", "blades", "regen", "plating"}, {"petCount=Call to Arms", "petHp=Shield Wall"},
       {"strikes", "keen", "fleet", "ward"}, {"petDmg=Battle Drill", "guard=Rally the Line"}, {"banner=Banner of Lordaeron", "legion=March of the Alliance"},
       "Lothar leads: his footmen are many, and they last.", true),
  spec("champion", "Champion", "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg=Runeblade", "critDmg=Lion's Strike"},
       {"slayer", "execute", "tough", "fleet"}, {"elite=Regent's Challenge", "kills=Valor"}, {"duelist=Lion's Duel", "echo=Twin Arcs"},
       "Lothar fights alone, and the blade does the talking."),
}
T.kurdan = {
  spec("stormhammer", "Stormhammer", "skill", {"blades", "keen", "strikes", "barrage"}, {"sigDmg=Storm Hammer", "sigCd=Quick Throws"},
       {"precision", "execute", "fleet", "tough"}, {"crit=Thunder Clap", "chill=Dazing Blow"}, {"storm=Stormcall", "echo=Twin Hammers"},
       "Kurdan's hammers call the storm."),
  spec("skyrider", "Skyrider", "speed", {"fleet", "escape", "blades", "reach"}, {"abCd=Swoop", "dash=Talon Rake"},
       {"strikes", "keen", "rethink", "regen"}, {"abDmg=Diving Strike", "area=Wingbeat"}, {"momentum=Diving Talons", "overdrive=Endless Dive"},
       "Sky'ree never lands for long."),
}
T.chogall = {
  spec("runecaster", "Runecaster", "area", {"barrage", "blades", "strikes", "reach"}, {"area=Wide Runes", "sigCd=Quick Runes"},
       {"keen", "precision", "escape", "banish"}, {"burn=Fire Runes", "chill=Frost Runes"}, {"echo=Two Heads, Two Spells", "storm=Rune Storm"},
       "Cho'gall's runes cover the field."),
  spec("warmonger", "Warmonger", "ability", {"blades", "strikes", "tough", "regen"}, {"abCd=Endless Lust", "abDmg=Twilight Fury"},
       {"keen", "slayer", "fleet", "plating"}, {"kills=Blood Feast", "crit=Two Minds"}, {"overdrive=Bloodlust Unending", "bloodpact=Twilight Pact"},
       "Cho'gall feeds the bloodlust, and it feeds him."),
}
T.korgath = {
  spec("blademaster", "Blademaster", "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg=Critical Strike", "crit=Perfect Form"},
       {"slayer", "execute", "strikes", "tough"}, {"elite=Duel", "sigDmg=Honed Blade"}, {"duelist=Mirror Strike", "echo=Double Spin"},
       "Korgath's blade finds every opening."),
  spec("stormblade", "Stormblade", "ability", {"blades", "strikes", "fleet", "tough"}, {"abDmg=Bladestorm", "abCd=Restless Blade"},
       {"keen", "regen", "escape", "thorns"}, {"area=Whirlwind", "kills=Blood Price"}, {"momentum=Wind Walk", "aura=Blade Wind"},
       "Korgath is a whirlwind that never stops."),
}
T.deathwing = {
  spec("cataclysm", "Cataclysm", "ability", {"blades", "strikes", "tough", "plating"}, {"abDmg=World Breaker", "abCd=Endless Ruin"},
       {"keen", "slayer", "regen", "ward"}, {"burn=Molten Earth", "area=Shattered Ground"}, {"nova=Shattered World", "overdrive=Endless Cataclysm"},
       "Deathwing breaks the world, again and again."),
  spec("destroyer", "Destroyer", "burn", {"blades", "keen", "barrage", "tough"}, {"burn=Black Fire", "sigDmg=Searing Breath"},
       {"precision", "execute", "plating", "regen"}, {"critDmg=Molten Fury", "elite=Aspect's Wrath"}, {"aura=Molten Hide", "bloodpact=Black Blood"},
       "Deathwing burns everything that comes near."),
}
-- the rest of the Second War roster
T.orgrim = {
  spec("warchief", "Warchief", "skill", {"blades", "strikes", "tough", "keen"}, {"sigDmg=Heavier Hammer", "sigCd=Quick Return"},
       {"slayer", "execute", "plating", "regen"}, {"elite=Bring Them Down", "area=Wide Swing"}, {"echo=Second Throw", "duelist=Doom of Kings"},
       "Orgrim's hammer never misses a king."),
  spec("blackrock", "Blackrock", "guard", {"tough", "plating", "thorns", "regen"}, {"guard=Blackrock Plate", "abDmg=Doom Strike"},
       {"ward", "laststand", "blades", "recovery"}, {"kills=Warchief's Due", "abCd=Endless War"}, {"stand=Hold the Pass", "nova=Shatter the Line"},
       "Orgrim stands in the way, and the horde breaks on him."),
}
T.guldan = {
  spec("felfire", "Felfire", "burn", {"blades", "keen", "strikes", "precision"}, {"burn=Fel Flame", "sigDmg=Searing Beam"},
       {"execute", "slayer", "escape", "tough"}, {"area=Wider Corruption", "critDmg=Fel Surge"}, {"shatter=Rot", "storm=Fel Rain"},
       "Gul'dan burns the horde from the inside."),
  spec("demonology", "Demonology", "pet", {"tough", "blades", "regen", "strikes"}, {"petDmg=Demonic Strength", "petHp=Fel Armor"},
       {"keen", "ward", "fleet", "plating"}, {"abCd=Quicker Summons", "kills=Soul Feast"}, {"martyr=Demonic Sacrifice", "bloodpact=Dark Pact"},
       "Gul'dan's daemon stays longer and hits harder.", true),
}
T.kilrogg = {
  spec("bleedinghollow", "Bleeding Hollow", "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg=Gaping Wounds", "sigCd=Quick Cleavers"},
       {"slayer", "execute", "strikes", "tough"}, {"kills=Blood Drinker", "elite=Deadeye"}, {"echo=Twin Cleavers", "momentum=Blood Trail"},
       "Kilrogg cuts deep and never stops moving."),
  spec("seer", "Seer", "guard", {"tough", "regen", "plating", "escape"}, {"guard=Seen It Coming", "abCd=Longer Visions"},
       {"ward", "recovery", "blades", "keen"}, {"chill=Death Foretold", "abDmg=Vision of Blood"}, {"phoenix=Not This Day", "aura=Dread"},
       "Kilrogg has seen his death, and it isn't today."),
}
T.nerzhul = {
  spec("shadowcouncil", "Shadow Council", "ability", {"blades", "strikes", "escape", "tough"}, {"abCd=The Council Gathers", "abDmg=Shade Strikes"},
       {"keen", "regen", "plating", "ward"}, {"area=Long Chains", "kills=Soul Price"}, {"overdrive=Endless Council", "storm=Dark Portal"},
       "Ner'zhul's shades stand with him more often."),
  spec("spiritbinder", "Spirit Binder", "skill", {"blades", "keen", "strikes", "barrage"}, {"sigDmg=Heavy Chains", "chill=Binding"},
       {"precision", "execute", "escape", "tough"}, {"sigCd=Quick Binding", "critDmg=Soul Rend"}, {"echo=Double Binding", "shatter=Shatter the Bound"},
       "Ner'zhul binds the horde and breaks it."),
}
T.zuluhed = {
  spec("dragonmaw", "Dragonmaw", "pet", {"tough", "blades", "strikes", "regen"}, {"petCount=More Whelps", "petHp=Tough Scales"},
       {"keen", "fleet", "ward", "plating"}, {"petDmg=Fire Breath", "kills=Feed the Brood"}, {"legion=The Brood", "martyr=Burning Whelps"},
       "Zuluhed raises a sky full of dragons.", true),
  spec("whacked", "The Whacked", "speed", {"fleet", "escape", "blades", "keen"}, {"abCd=Quick Nets", "abDmg=Barbed Nets"},
       {"strikes", "execute", "tough", "regen"}, {"chill=Tangled", "area=Wide Nets"}, {"momentum=Mad Dash", "overdrive=Net Everything"},
       "Zuluhed runs mad among the horde, netting all of it."),
}
T.rendmaim = {
  spec("brotherhood", "Brotherhood", "pet", {"tough", "plating", "blades", "regen"}, {"petHp=Blackrock Brother", "petDmg=Twin Fury"},
       {"thorns", "ward", "keen", "fleet"}, {"guard=Back to Back", "abCd=Quick Swaps"}, {"banner=Blackrock Banner", "phoenix=Never Alone"},
       "The brothers fight as one, and cover each other."),
  spec("spearmasters", "Spearmasters", "skill", {"blades", "keen", "strikes", "barrage"}, {"sigDmg=Heavy Spears", "area=Wide Cross"},
       {"precision", "slayer", "fleet", "tough"}, {"critDmg=Spear Through", "elite=Hunt the Big"}, {"echo=Second Cross", "storm=Rain of Spears"},
       "Spears from two sides, and then two more."),
}
T.thoras = {
  spec("stromgarde", "Stromgarde", "skill", {"blades", "strikes", "tough", "keen"}, {"sigDmg=Steel Jaws", "sigCd=Quick Snares"},
       {"execute", "slayer", "plating", "regen"}, {"elite=Troll Hunter", "chill=Crippling Jaws"}, {"nova=Sprung Field", "shatter=Break the Caught"},
       "Thoras lays a field of traps and leads the horde through it."),
  spec("trollbane", "Trollbane", "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg=First Blood", "abCd=Deeper Pits"},
       {"slayer", "execute", "strikes", "tough"}, {"abDmg=Spiked Pit", "kills=Trophy"}, {"duelist=Bane of Trolls", "momentum=The Hunt"},
       "Thoras hunts: every first blow is a killing one."),
}
T.daelin = {
  spec("admiral", "Admiral", "ability", {"blades", "strikes", "tough", "escape"}, {"abDmg=Full Broadside", "abCd=Fleet in Reserve"},
       {"keen", "slayer", "plating", "regen"}, {"area=Heavy Shot", "elite=Flagship Target"}, {"overdrive=Every Ship We Have", "banner=Kul Tiran Colors"},
       "Daelin brings the fleet, again and again."),
  spec("gunner", "Master Gunner", "area", {"barrage", "blades", "keen", "reach"}, {"sigCd=Fast Reload", "sigDmg=Heavy Powder"},
       {"precision", "execute", "fleet", "tough"}, {"burn=Fire Shot", "critDmg=Powder Keg"}, {"storm=Rolling Fire", "echo=Second Salvo"},
       "Daelin's cannon never stops."),
}
T.antonidas = {
  spec("dalaran", "Dalaran", "skill", {"blades", "keen", "strikes", "barrage"}, {"sigDmg=Arcane Power", "sigCd=Arcane Haste"},
       {"precision", "execute", "escape", "tough"}, {"area=Wider Orb", "crit=Arcane Insight"}, {"echo=Twin Orbs", "storm=Arcane Storm"},
       "Antonidas fills the sky with arcane light."),
  spec("kirintor", "Kirin Tor", "guard", {"tough", "regen", "plating", "reach"}, {"abCd=Quick Teleports", "guard=Arcane Ward"},
       {"ward", "recovery", "blades", "keen"}, {"chill=Slowing Field", "kills=Arcane Siphon"}, {"aura=Arcane Field", "phoenix=Contingency"},
       "Antonidas controls the field: nothing reaches him for long."),
}
T.magni = {
  spec("mountainking", "Mountain King", "guard", {"tough", "plating", "thorns", "regen"}, {"guard=Stoneform", "abCd=Avatar Again"},
       {"laststand", "ward", "blades", "recovery"}, {"abDmg=Thunder Steps", "kills=Hearty Dwarf"}, {"stand=Stand of Ironforge", "aura=Shaking Ground"},
       "Magni is a mountain, and the horde breaks on him."),
  spec("forgemaster", "Forgemaster", "skill", {"blades", "keen", "strikes", "barrage"}, {"sigDmg=Heavy Anvils", "sigCd=Quick Forge"},
       {"precision", "slayer", "execute", "tough"}, {"area=Wide Anvils", "burn=Molten Iron"}, {"nova=Forge Blast", "echo=Second Anvil"},
       "Magni's anvils fall like rain."),
}
T.gavinrad = {
  spec("dire", "The Dire", "heal", {"tough", "plating", "regen", "thorns"}, {"guard=Shield of Faith", "kills=Righteous Fury"},
       {"ward", "laststand", "blades", "recovery"}, {"abCd=Swift Judgement", "area=Holy Wrath"}, {"phoenix=Divine Intervention", "aura=Light's Wrath"},
       "Gavinrad takes the blows, and the Light gives them back."),
  spec("silverhand", "Silver Hand", "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg=Avenging Bolts", "sigCd=Swift Retribution"},
       {"slayer", "execute", "tough", "fleet"}, {"elite=Hammer of the Order", "critDmg=Righteous Strike"}, {"echo=Twice Avenged", "duelist=Champion of the Light"},
       "Gavinrad answers every blow with two."),
}
T.anasterian = {
  spec("sunstrider", "Sunstrider", "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg=Phoenix Edge", "sigCd=Swift Lunge"},
       {"slayer", "execute", "strikes", "tough"}, {"dash=Blade Dance", "elite=King's Duel"}, {"momentum=Endless Dance", "duelist=Felo'melorn's Fury"},
       "Anasterian never stops moving, and every lunge finds its mark."),
  spec("quelthalas", "Quel'Thalas", "guard", {"tough", "regen", "plating", "escape"}, {"guard=Sunwell Shield", "abCd=Ward Again"},
       {"ward", "recovery", "blades", "keen"}, {"kills=Sunwell's Gift", "burn=Sunfire"}, {"aura=Phoenix Fire", "stand=The Sunwell Holds"},
       "Anasterian's shield is the kingdom's."),
}
-- (their names live in the codex)
T.x01 = {
  spec("x01a", nil, "area", {"barrage", "strikes", "blades", "reach"}, {"area", "abCd"}, {"keen", "tough", "escape", "regen"}, {"burn", "chill"}, {"storm", "aura"}),
  spec("x01b", nil, "speed", {"blades", "keen", "fleet", "tough"}, {"sigDmg", "crit"}, {"strikes", "regen", "plating", "execute"}, {"kills", "guard"}, {"momentum", "nova"}),
}
T.x02 = {
  spec("x02a", nil, "area", {"barrage", "strikes", "keen", "reach"}, {"chill", "sigCd"}, {"blades", "precision", "escape", "tough"}, {"area", "crit"}, {"shatter", "storm"}),
  spec("x02b", nil, "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg", "critDmg"}, {"slayer", "execute", "escape", "tough"}, {"elite", "burn"}, {"echo", "nova"}),
}
T.x03 = {
  spec("x03a", nil, "pet", {"tough", "blades", "strikes", "fleet"}, {"petHp", "petCount"}, {"keen", "regen", "escape", "ward"}, {"petDmg", "kills"}, {"legion", "martyr"}, nil, true),
  spec("x03b", nil, "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg", "sigCd"}, {"slayer", "execute", "strikes", "tough"}, {"elite", "chill"}, {"duelist", "echo"}),
}
T.x04 = {
  spec("x04a", nil, "guard", {"tough", "plating", "thorns", "regen"}, {"guard", "abDmg"}, {"laststand", "ward", "blades", "recovery"}, {"kills", "elite"}, {"stand", "banner"}),
  spec("x04b", nil, "crit", {"blades", "keen", "strikes", "precision"}, {"sigDmg", "crit"}, {"slayer", "execute", "fleet", "tough"}, {"critDmg", "area"}, {"echo", "duelist"}),
}
T.x05 = {
  spec("x05a", nil, "pet", {"tough", "blades", "strikes", "regen"}, {"petCount", "petHp"}, {"keen", "plating", "ward", "fleet"}, {"petDmg", "chill"}, {"legion", "martyr"}, nil, true),
  spec("x05b", nil, "heal", {"blades", "keen", "regen", "tough"}, {"kills", "sigDmg"}, {"strikes", "execute", "plating", "ward"}, {"chill", "critDmg"}, {"shatter", "bloodpact"}),
}
T.x06 = {
  spec("x06a", nil, "guard", {"tough", "plating", "thorns", "regen"}, {"guard", "abDmg"}, {"laststand", "ward", "blades", "recovery"}, {"kills", "elite"}, {"stand", "nova"}),
  spec("x06b", nil, "skill", {"blades", "strikes", "tough", "keen"}, {"sigDmg", "sigCd"}, {"slayer", "execute", "plating", "regen"}, {"elite", "critDmg"}, {"duelist", "echo"}),
}
T.x07 = {
  spec("x07a", nil, "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg", "sigCd"}, {"execute", "slayer", "escape", "tough"}, {"area", "critDmg"}, {"storm", "echo"}),
  spec("x07b", nil, "heal", {"tough", "regen", "blades", "strikes"}, {"abCd", "guard"}, {"ward", "plating", "escape", "recovery"}, {"kills", "burn"}, {"bloodpact", "aura"}),
}
T.x08 = {
  spec("x08a", nil, "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg", "sigCd"}, {"slayer", "execute", "strikes", "tough"}, {"elite", "area"}, {"duelist", "echo"}),
  spec("x08b", nil, "heal", {"tough", "regen", "blades", "strikes"}, {"abDmg", "abCd"}, {"ward", "plating", "escape", "fleet"}, {"burn", "kills"}, {"aura", "nova"}),
}
T.x09 = {
  spec("x09a", nil, "area", {"barrage", "strikes", "keen", "reach"}, {"area", "sigCd"}, {"blades", "precision", "escape", "tough"}, {"burn", "crit"}, {"storm", "nova"}),
  spec("x09b", nil, "guard", {"tough", "plating", "regen", "strikes"}, {"abCd", "guard"}, {"ward", "laststand", "blades", "recovery"}, {"chill", "elite"}, {"stand", "shatter"}),
}
T.x10 = {
  spec("x10a", nil, "speed", {"blades", "keen", "fleet", "tough"}, {"sigDmg", "crit"}, {"strikes", "regen", "plating", "execute"}, {"kills", "critDmg"}, {"momentum", "duelist"}),
  spec("x10b", nil, "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg", "sigCd"}, {"slayer", "execute", "strikes", "tough"}, {"elite", "area"}, {"echo", "momentum"}),
}
T.x11 = {
  spec("x11a", nil, "heal", {"tough", "regen", "blades", "strikes"}, {"abCd", "guard"}, {"ward", "plating", "escape", "recovery"}, {"kills", "burn"}, {"aura", "bloodpact"}),
  spec("x11b", nil, "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg", "sigCd"}, {"execute", "slayer", "escape", "tough"}, {"area", "critDmg"}, {"echo", "storm"}),
}
T.x12 = {
  spec("x12a", nil, "area", {"barrage", "strikes", "keen", "reach"}, {"area", "sigCd"}, {"blades", "precision", "escape", "tough"}, {"burn", "crit"}, {"nova", "storm"}),
  spec("x12b", nil, "heal", {"tough", "regen", "plating", "strikes"}, {"abCd", "guard"}, {"ward", "laststand", "blades", "recovery"}, {"kills", "elite"}, {"aura", "stand"}),
}
T.x13 = {
  spec("x13a", nil, "guard", {"tough", "plating", "thorns", "regen"}, {"guard", "abCd"}, {"laststand", "ward", "blades", "recovery"}, {"kills", "area"}, {"stand", "nova"}),
  spec("x13b", nil, "area", {"blades", "strikes", "barrage", "tough"}, {"sigDmg", "area"}, {"slayer", "execute", "plating", "regen"}, {"elite", "critDmg"}, {"shatter", "echo"}),
}
T.x14 = {
  spec("x14a", nil, "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg", "sigCd"}, {"slayer", "execute", "strikes", "tough"}, {"elite", "area"}, {"duelist", "echo"}),
  spec("x14b", nil, "speed", {"blades", "keen", "fleet", "tough"}, {"sigDmg", "crit"}, {"strikes", "regen", "plating", "escape"}, {"kills", "abDmg"}, {"momentum", "duelist"}),
}
T.x15 = {
  spec("x15a", nil, "guard", {"tough", "plating", "thorns", "regen"}, {"guard", "abDmg"}, {"laststand", "ward", "blades", "recovery"}, {"kills", "chill"}, {"stand", "shatter"}),
  spec("x15b", nil, "skill", {"blades", "strikes", "tough", "keen"}, {"sigDmg", "sigCd"}, {"slayer", "execute", "plating", "regen"}, {"area", "elite"}, {"nova", "echo"}),
}
T.x16 = {
  spec("x16a", nil, "skill", {"blades", "keen", "strikes", "precision"}, {"sigDmg", "critDmg"}, {"slayer", "execute", "escape", "tough"}, {"area", "burn"}, {"echo", "nova"}),
  spec("x16b", nil, "guard", {"tough", "plating", "regen", "strikes"}, {"abCd", "guard"}, {"ward", "laststand", "blades", "recovery"}, {"burn", "elite"}, {"stand", "storm"}),
}
T.x17 = {
  spec("x17a", nil, "heal", {"tough", "regen", "plating", "blades"}, {"guard", "abCd"}, {"ward", "laststand", "strikes", "recovery"}, {"kills", "elite"}, {"aura", "stand"}),
  spec("x17b", nil, "area", {"blades", "strikes", "barrage", "tough"}, {"sigDmg", "area"}, {"slayer", "execute", "plating", "regen"}, {"elite", "critDmg"}, {"nova", "echo"}),
}
T.x18 = {
  spec("x18a", nil, "speed", {"blades", "keen", "fleet", "tough"}, {"sigDmg", "crit"}, {"strikes", "regen", "plating", "execute"}, {"kills", "abCd"}, {"momentum", "duelist"}),
  spec("x18b", nil, "crit", {"keen", "blades", "precision", "fleet"}, {"critDmg", "area"}, {"slayer", "execute", "strikes", "tough"}, {"elite", "abDmg"}, {"echo", "shatter"}),
}
T.x19 = {
  spec("x19a", nil, "burn", {"blades", "keen", "strikes", "precision"}, {"burn", "sigDmg"}, {"execute", "slayer", "escape", "tough"}, {"area", "critDmg"}, {"storm", "nova"}),
  spec("x19b", nil, "heal", {"tough", "regen", "blades", "strikes"}, {"abCd", "guard"}, {"ward", "plating", "escape", "recovery"}, {"kills", "burn"}, {"bloodpact", "aura"}),
}
T.x20 = {
  spec("x20a", nil, "skill", {"blades", "keen", "strikes", "precision"}, {"sigCd", "sigDmg"}, {"execute", "slayer", "escape", "tough"}, {"area", "critDmg"}, {"echo", "storm"}),
  spec("x20b", nil, "area", {"barrage", "strikes", "keen", "reach"}, {"area", "abCd"}, {"blades", "precision", "escape", "tough"}, {"chill", "crit"}, {"nova", "shatter"}),
}

---------------------------------------------------------------------------
-- the nodes of a spec, as the UI and the rules see them: {id, row, kind = "stat"|"fork"|"cap"|"training", ...}
---------------------------------------------------------------------------
local NODES = {}     -- [specId] = list
local BY_ID = {}     -- [specId][nodeId] = node
S.SPEC_BY_ID = {}

local function Split(s)
  local fx, name = s:match("^([%w]+)=(.+)$")
  return fx or s, name
end

local function Codex(path) return S.CodexText and S.CodexText(path) or nil end

local function MakeNodes(hero, sp)
  local list = {}
  local function add(n) n.order = #list + 1; list[#list + 1] = n end
  for _, id in ipairs(sp.r1) do local d = S.SPEC_NODE[id]; add({id = id, row = 1, kind = "stat", def = d, ranks = d.ranks}) end
  for k, s in ipairs(sp.r2) do
    local fx, name = Split(s)
    add({id = sp.id .. ".f2." .. fx, row = 2, kind = "fork", fx = fx, fname = name, pair = "f2", ranks = 5, side = k})
  end
  for _, id in ipairs(sp.r3) do local d = S.SPEC_NODE[id]; add({id = id, row = 3, kind = "stat", def = d, ranks = d.ranks}) end
  for k, s in ipairs(sp.r4) do
    local fx, name = Split(s)
    add({id = sp.id .. ".f4." .. fx, row = 4, kind = "fork", fx = fx, fname = name, pair = "f4", ranks = 5, side = k})
  end
  for k, s in ipairs(sp.caps) do
    local cap, name = Split(s)
    add({id = sp.id .. ".cap." .. cap, row = 5, kind = "cap", cap = cap, fname = name, pair = "cap", ranks = 1, side = k})
  end
  -- Mastery training takes whatever the rest leaves, so every tree holds the whole pool
  local cap = 0
  for _, n in ipairs(list) do if n.kind == "stat" or n.kind == "fork" then cap = cap + n.ranks elseif n.side == 1 then cap = cap + n.ranks end end
  for _, n in ipairs(list) do if n.kind == "fork" and n.side == 2 then cap = cap - n.ranks end end
  add({id = "training", row = 5, kind = "stat", def = S.SPEC_NODE.training, ranks = max(S.SPEC_NODE.training.ranks, S.TALENT_MAX - cap)})
  return list
end

-- names and texts, read when shown (a secret hero's come from the codex)
function S.SpecName(hero, sp)
  if sp.name then return sp.name end
  return Codex(hero .. ".spec." .. sp.id:sub(-1) .. ".name") or "Spec"
end
function S.SpecDesc(hero, sp)
  if sp.desc then return sp.desc end
  return Codex(hero .. ".spec." .. sp.id:sub(-1) .. ".desc") or ""
end
function S.NodeName(hero, sp, n)
  if n.kind == "stat" then return n.def.name end
  if n.fname then return n.fname end
  if n.kind == "cap" then return Codex(hero .. ".spec." .. sp.id:sub(-1) .. ".cap" .. n.side) or n.cap end
  return n.fx
end
function S.NodeDesc(n)
  if n.kind == "stat" then return n.def.desc end
  if n.kind == "fork" then return S.SPEC_FX[n.fx].desc end
  return S.SPEC_CAP[n.cap].desc
end
function S.NodeIcon(n)
  if n.kind == "stat" then return n.def.icon end
  if n.kind == "fork" then return S.SPEC_FX[n.fx].icon end
  return S.SPEC_CAP[n.cap].icon
end
function S.MasteryText(sp, rating)
  local M = S.SPEC_MASTERY[sp.mastery]
  local v = floor(S.MasteryValue(sp.mastery, rating) * 100 + 0.5)
  return "Mastery: " .. M.text:format(v, v)
end

for hero, specs in pairs(T) do
  for _, sp in ipairs(specs) do
    sp.hero = hero
    NODES[sp.id] = MakeNodes(hero, sp)
    BY_ID[sp.id] = {}
    for _, n in ipairs(NODES[sp.id]) do BY_ID[sp.id][n.id] = n end
    S.SPEC_BY_ID[sp.id] = sp
  end
end

---------------------------------------------------------------------------
-- builds: P.builds[hero] = {spec = "protection", protection = {[nodeId] = rank}, arms = {...}}
---------------------------------------------------------------------------
local function HeroOf(P, hero) return hero or (P and P.hero) or "footman" end

function S.SpecsOf(hero) return T[hero] or T.footman end

local function Root(P, hero)
  hero = HeroOf(P, hero)
  P.builds = type(P.builds) == "table" and P.builds or {}
  local b = P.builds[hero]
  if type(b) ~= "table" then b = {}; P.builds[hero] = b end
  local specs = S.SpecsOf(hero)
  local ok = false
  for _, sp in ipairs(specs) do if b.spec == sp.id then ok = true end end
  if not ok then b.spec = specs[1].id end
  return b, hero
end

function S.Spec(P, hero)
  local b, h = Root(P, hero)
  return S.SPEC_BY_ID[b.spec], h
end

function S.SetSpec(P, specId, hero)
  local b, h = Root(P, hero)
  for _, sp in ipairs(S.SpecsOf(h)) do
    if sp.id == specId then b.spec = specId; return true end
  end
  return false
end

-- the active spec's ranks
function S.Build(P, hero)
  local b = Root(P, hero)
  if type(b[b.spec]) ~= "table" then b[b.spec] = {} end
  return b[b.spec]
end

function S.SpecNodes(P, hero)
  local sp = S.Spec(P, hero)
  return NODES[sp.id], sp
end

local function Node(P, id, hero)
  local sp = S.Spec(P, hero)
  return BY_ID[sp.id][id], sp
end
S.SpecNode = Node

local function Rank(P, id, hero)
  if not P then return 0 end
  local b = S.Build(P, hero)
  return b[id] or 0
end
S.TalentRank = Rank

local function Spent(b)
  local n = 0
  for _, r in pairs(b) do if type(r) == "number" then n = n + r end end
  return n
end
function S.PointsSpent(P, hero) return Spent(S.Build(P, hero)) end
function S.PointsFree(P, hero) return S.TalentPoints(P) - S.PointsSpent(P, hero) end

local function Above(nodes, b, row)
  local n = 0
  for _, x in ipairs(nodes) do if x.row < row then n = n + (b[x.id] or 0) end end
  return n
end
local function RowOpen(nodes, b, x) return Above(nodes, b, x.row) >= S.TALENT_ROW_GATE * (x.row - 1) end
local function BuildValid(nodes, b)
  for _, x in ipairs(nodes) do
    if (b[x.id] or 0) > 0 and not RowOpen(nodes, b, x) then return false end
  end
  return true
end
local function PairTaken(nodes, b, x)
  if not x.pair then return nil end
  for _, o in ipairs(nodes) do
    if o.pair == x.pair and o.id ~= x.id and (b[o.id] or 0) > 0 then return o end
  end
end
S.TalentPairTaken = function(P, id, hero)
  local nodes = S.SpecNodes(P, hero)
  local x = Node(P, id, hero)
  return x and PairTaken(nodes, S.Build(P, hero), x)
end
S.TalentRowOpen = function(P, id, hero)
  local nodes = S.SpecNodes(P, hero)
  local x = Node(P, id, hero)
  return x and RowOpen(nodes, S.Build(P, hero), x)
end

function S.CanAddTalent(P, id, hero)
  local x = Node(P, id, hero)
  if not x then return false, "none" end
  local nodes = S.SpecNodes(P, hero)
  local b = S.Build(P, hero)
  if (b[id] or 0) >= x.ranks then return false, "max" end
  if PairTaken(nodes, b, x) then return false, "pair" end
  if not RowOpen(nodes, b, x) then return false, "row" end
  if S.PointsFree(P, hero) <= 0 then return false, "points" end
  return true
end

function S.AddTalent(P, id, hero)
  local ok, why = S.CanAddTalent(P, id, hero)
  if not ok then return false, why end
  local b = S.Build(P, hero)
  b[id] = (b[id] or 0) + 1
  return true
end

function S.CanRemoveTalent(P, id, hero)
  local x = Node(P, id, hero)
  if not x then return false, "none" end
  local nodes = S.SpecNodes(P, hero)
  local b = S.Build(P, hero)
  local r = b[id] or 0
  if r <= 0 then return false, "empty" end
  b[id] = r - 1
  local ok = BuildValid(nodes, b)
  b[id] = r
  if not ok then return false, "needed" end
  P.rebuildPaid = type(P.rebuildPaid) == "table" and P.rebuildPaid or {}
  if not P.rebuildPaid[HeroOf(P, hero)] and (P.gold or 0) < S.REBUILD_FEE then return false, "gold" end
  return true
end

function S.RemoveTalent(P, id, hero)
  local ok, why = S.CanRemoveTalent(P, id, hero)
  if not ok then return false, why end
  hero = HeroOf(P, hero)
  if not P.rebuildPaid[hero] then
    P.gold = P.gold - S.REBUILD_FEE
    P.rebuildPaid[hero] = true
  end
  local b = S.Build(P, hero)
  b[id] = b[id] - 1
  if b[id] <= 0 then b[id] = nil end
  return true
end

function S.TalentVisitEnd(P) P.rebuildPaid = nil end

---------------------------------------------------------------------------
-- what a run gets from the build
---------------------------------------------------------------------------
function S.TalentStats(P, hero)
  local st = {}
  if not P then return st end
  local nodes = S.SpecNodes(P, hero)
  local b = S.Build(P, hero)
  for id, r in pairs(b) do
    local d = S.SPEC_NODE[id]
    if d and d.stat and type(r) == "number" and r > 0 then
      for k, v in pairs(d.stat) do st[k] = (st[k] or 0) + v * r end
    end
  end
  for _, x in ipairs(nodes) do
    local r = b[x.id] or 0
    if r > 0 and x.fx == "crit" then st.crit = (st.crit or 0) + 20 * r end
    if r > 0 and x.cap == "bloodpact" then st.hpMul = (st.hpMul or 0) - 0.15 end
  end
  return st
end

function S.TalentRule(P, rule, hero)
  if not P then return 0 end
  local n = 0
  for id, r in pairs(S.Build(P, hero)) do
    local d = S.SPEC_NODE[id]
    if d and d.rule == rule and type(r) == "number" then n = n + r end
  end
  return n
end

-- the run's spec: forks by fx with ranks, the capstone, the mastery
function S.SpecRun(P, hero)
  local fx = {}
  if not P then return nil end
  local nodes, sp = S.SpecNodes(P, hero)
  local b = S.Build(P, hero)
  local cap
  for _, x in ipairs(nodes) do
    local r = b[x.id] or 0
    if r > 0 and x.kind == "fork" then fx[x.fx] = (fx[x.fx] or 0) + r end
    if r > 0 and x.kind == "cap" then cap = x.cap end
  end
  return {id = sp.id, mastery = sp.mastery, fx = fx, cap = cap, pets = sp.pets}
end

---------------------------------------------------------------------------
-- repair: unknown nodes out, ranks capped, one side of a pair, trim from the top rows
---------------------------------------------------------------------------
function S.RepairBuilds(P)
  local out = {}
  local points = S.TalentPoints(P)
  for hero, b in pairs(type(P.builds) == "table" and P.builds or {}) do
    if type(hero) == "string" and type(b) == "table" and T[hero] then
      local nb = {}
      for _, sp in ipairs(T[hero]) do
        local old = type(b[sp.id]) == "table" and b[sp.id] or {}
        local nodes, keep = NODES[sp.id], {}
        for _, x in ipairs(nodes) do
          local r = old[x.id]
          if type(r) == "number" and r >= 1 then
            r = min(x.ranks, floor(r))
            if not PairTaken(nodes, keep, x) then keep[x.id] = r end
          end
        end
        while Spent(keep) > points or not BuildValid(nodes, keep) do
          local last
          for i = #nodes, 1, -1 do
            local x = nodes[i]
            if (keep[x.id] or 0) > 0 and (not last or x.row > last.row) then last = x end
          end
          if not last then break end
          keep[last.id] = keep[last.id] - 1
          if keep[last.id] <= 0 then keep[last.id] = nil end
        end
        nb[sp.id] = keep
        if b.spec == sp.id then nb.spec = sp.id end
      end
      nb.spec = nb.spec or T[hero][1].id
      out[hero] = nb
    end
  end
  P.builds = out
end

---------------------------------------------------------------------------
-- in a run: R.spec = {fx = {name = ranks}, cap = name, mastery = kind, pets = bool}
---------------------------------------------------------------------------
local function F(R, name) return R.spec and R.spec.fx[name] or 0 end
local function Cap(R, name) return R.spec and R.spec.cap == name end
local function MV(R, kind)
  if not R.spec or R.spec.mastery ~= kind then return 0 end
  local T = R.statT
  return S.MasteryValue(kind, T and T.mastery or 0)
end
S.SpecMastery = MV

function S.SpecStart(R, P)
  R.spec = S.SpecRun(P, R.heroKind)
  if not R.spec then return end
  R.burning, R.kills20, R.castN = {}, 0, 0
  if Cap(R, "legion") then R.guards = {} ; R.guardT = 0.5 end
  R.critMul0 = R.critMul or 2
end

-- after the stats: the spec's numbers
function S.SpecRecalc(R)
  if not R.spec then return end
  local h = R.hero
  R.areaMul = (R.areaMul or 1) * (1 + 0.05 * F(R, "area") + MV(R, "area")) * (Cap(R, "duelist") and 0.8 or 1)
  R.critMul = (R.critMul0 or 2) + 0.12 * F(R, "critDmg") + MV(R, "crit")
  R.speedMul = R.speedMul * (1 + MV(R, "speed"))
  R.guard = min(0.6, 0.03 * F(R, "guard") + MV(R, "guard"))
  R.healMul = 1 + MV(R, "heal")
  if R.healMul > 1 and h.hp > h.maxhp * 0.8 then R.dmgMul = R.dmgMul * R.healMul end
  R.skillCdMul = 1 - 0.05 * F(R, "sigCd")
  R.abCdMul = (1 - 0.06 * F(R, "abCd")) * (Cap(R, "overdrive") and 0.55 or 1)
  R.dashMul = 1 - 0.08 * F(R, "dash")
  R.petMul = 1 + 0.25 * F(R, "petDmg") + MV(R, "pet") + (Cap(R, "martyr") and 0.3 or 0)
  R.petHpMul = 1 + 0.2 * F(R, "petHp") + MV(R, "pet")
  if Cap(R, "stand") and (R.standT or 0) >= 0.5 then R.dmgMul = R.dmgMul * 1.5 end
  if Cap(R, "momentum") then R.dmgMul = R.dmgMul * (1 + 0.6 * min(1, (R.moveT or 0) / 4)) end
  if R.bannerT and R.bannerT > 0 and R.banner then
    local dx, dy = h.x - R.banner.x, h.y - R.banner.y
    if dx * dx + dy * dy < 16 then R.dmgMul = R.dmgMul * 1.4 end
  end
end

-- a hit on a foe: the spec's damage share, burns, slows and shatters
function S.SpecHurt(R, e, dmg, src, crit)
  if not R.spec then return dmg end
  local m = 1
  local sig = R.sigSrc
  if not sig then sig = "sk:" .. tostring(R.H.skill); R.sigSrc = sig end
  if src == sig then m = m + 0.08 * F(R, "sigDmg") + MV(R, "skill") end
  if R.abSrc == nil then R.abSrc = "ab:" .. tostring(R.H.ability) end
  if src == R.abSrc then m = m + 0.12 * F(R, "abDmg") + MV(R, "ability") end
  if R.petHit then m = m * (R.petMul or 1) end
  if e.elite or e.boss then m = m + 0.08 * F(R, "elite") + (Cap(R, "duelist") and 0.6 or 0) end
  local now = R.t
  local cold = e.chill and e.chill > now
  local hot = e.burnT and e.burnT > now
  if Cap(R, "shatter") and (cold or hot) then
    m = m + 0.5
    if crit and not R.inShatter then
      R.inShatter = true
      local x, y, d = e.x, e.y, dmg * 0.5
      S.ForNear(R, x, y, 1.5, function(o) if o ~= e then S.Hurt(R, o, d, "spec:shatter") end end)
      R.inShatter = nil
    end
  end
  if R.bannerT and R.bannerT > 0 and R.petHit and R.banner then
    local dx, dy = e.x - R.banner.x, e.y - R.banner.y
    if dx * dx + dy * dy < 16 then m = m + 0.6 end
  end
  dmg = dmg * m
  -- burns: a chance from the fork, always a little with the burn Mastery
  if src ~= "spec:burn" then
    local bc = 0.06 * F(R, "burn")
    local bm = MV(R, "burn")
    if bm > 0 or (bc > 0 and random() < bc) then
      local share = (bc > 0 and 0.4 or 0) + bm
      e.burnT = now + 3
      e.burnDps = max(e.burnDps or 0, dmg * share / 3)
      if not e.burnListed then e.burnListed = true; R.burning[#R.burning + 1] = e end
    end
    local cc = 0.06 * F(R, "chill")
    if cc > 0 and random() < cc then e.chill = now + 2 end
  end
  if Cap(R, "bloodpact") and dmg > 0 then S.Heal(R, min(dmg, e.hp) * 0.05) end
  return dmg
end

-- a foe hits the hero
function S.SpecHeroHurt(R, dmg)
  if not R.spec then return dmg end
  dmg = dmg * (1 - (R.guard or 0))
  if Cap(R, "stand") and (R.standT or 0) >= 0.5 then dmg = dmg * 0.7 end
  return dmg
end

-- the killing blow: once a round, the phoenix
function S.SpecSave(R)
  if not Cap(R, "phoenix") then return false end
  local key = R.round or floor(R.t / 150)
  if R.phoenixUsed == key then return false end
  R.phoenixUsed = key
  local h = R.hero
  h.hp = max(1, floor(h.maxhp * 0.4))
  h.safe = R.t + 1.5
  local d = (40 + 6 * R.level) * R.dmgMul
  S.ForNear(R, h.x, h.y, 3, function(e) S.Hurt(R, e, d, "spec:phoenix") end)
  S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.8, missile = "missile-explosion", r = 3})
  if S.Sfx then S.Sfx("explosion") end
  return true
end

local function Nova(R)
  local h = R.hero
  local d = (60 + 8 * R.level) * R.dmgMul
  S.ForNear(R, h.x, h.y, 4 * (R.areaMul or 1), function(e) S.Hurt(R, e, d, "spec:nova") end)
  S.AddFx(R, {kind = "boom", x = h.x, y = h.y, life = 0.6, missile = "missile-explosion", r = 4})
  if S.Sfx then S.Sfx("explosion") end
end

function S.SpecKill(R, e)
  if not R.spec then return end
  local k = F(R, "kills")
  if k > 0 then S.Heal(R, 0.3 * k) end
  if Cap(R, "nova") then
    R.kills20 = (R.kills20 or 0) + 1
    if R.kills20 >= 20 then R.kills20 = 0; Nova(R) end
  end
end

-- a weapon skill fired: the echo and the storm
function S.SpecCast(R, id, lv)
  if not R.spec or id ~= R.H.skill then return end
  if Cap(R, "echo") then R.echo = {t = 0.35, id = id, lv = lv} end
  if Cap(R, "storm") then
    R.castN = (R.castN or 0) + 1
    if R.castN >= 3 then
      R.castN = 0
      local h = R.hero
      local d = (30 + 5 * R.level) * R.dmgMul
      local list = S.Near and S.Near(R, h.x, h.y, 7) or {}
      for i = 1, min(4, #list) do
        local e = list[random(#list)]
        S.Hurt(R, e, d, "spec:storm")
        S.AddFx(R, {kind = "boom", x = e.x, y = e.y, life = 0.4, missile = "missile-lightning"})
      end
    end
  end
end

-- the Space ability was used
function S.SpecAbility(R)
  if not R.spec then return end
  local h = R.hero
  if Cap(R, "banner") then R.banner, R.bannerT = {x = h.x, y = h.y}, 8 end
  if Cap(R, "overdrive") then h.hp = max(1, h.hp - h.hp * 0.06) end
end

-- allies called up: count, health and life
function S.SpecAlly(R, al)
  if not R.spec then return end
  if R.spec.pets or R.guards then
    al.maxhp = floor((30 + 4 * R.level) * (R.petHpMul or 1))
    al.hp = al.maxhp
    al.life = al.life * (1 + 0.1 * F(R, "petHp"))
  end
end
function S.SpecAllyCount(R)
  local c = F(R, "petCount")
  return (c >= 5 and 2) or (c >= 3 and 1) or 0
end

local function AllyGone(R, a)
  if Cap(R, "martyr") and not a.blown then
    a.blown = true
    local d = (40 + 6 * R.level) * R.dmgMul * (R.petMul or 1)
    S.ForNear(R, a.x, a.y, 3, function(e) S.Hurt(R, e, d, "spec:martyr") end)
    S.AddFx(R, {kind = "boom", x = a.x, y = a.y, life = 0.6, missile = "missile-explosion"})
  end
  if a.guard and R.guards then R.guardT = 15 end
end
S.SpecAllyGone = AllyGone

function S.SpecTick(R, dt)
  if not R.spec then return end
  local h, now = R.hero, R.t
  -- standing and moving
  if h.moving then R.standT, R.moveT = 0, (R.moveT or 0) + dt
  else R.standT, R.moveT = (R.standT or 0) + dt, 0 end
  -- burns
  local B = R.burning
  for i = #B, 1, -1 do
    local e = B[i]
    if e.dead or not e.burnT or e.burnT <= now then
      e.burnListed, e.burnDps = nil, nil
      table.remove(B, i)
    else
      S.Hurt(R, e, (e.burnDps or 0) * dt, "spec:burn")
    end
  end
  -- the echo
  if R.echo then
    R.echo.t = R.echo.t - dt
    if R.echo.t <= 0 then
      local E = R.echo
      R.echo = nil
      local sk = S.SKILLS[E.id]
      if sk and sk.fire then
        local mul = R.dmgMul
        R.dmgMul = R.dmgMul * 0.6
        R.src = "sk:" .. E.id
        sk.fire(R, E.lv)
        R.src = nil
        R.dmgMul = mul
      end
    end
  end
  -- the aura
  if Cap(R, "aura") then
    R.auraT = (R.auraT or 0) - dt
    if R.auraT <= 0 then
      R.auraT = 0.5
      local d = (10 + 1.5 * R.level) * R.dmgMul
      S.ForNear(R, h.x, h.y, 2.5 * (R.areaMul or 1), function(e) S.Hurt(R, e, d, "spec:aura") end)
    end
  end
  if R.bannerT then R.bannerT = R.bannerT - dt; if R.bannerT <= 0 then R.bannerT, R.banner = nil, nil end end
  -- the guards: three, and a fallen one comes back 15 s later
  if R.guards then
    local n = 0
    for _, a in ipairs(R.allies) do if a.guard then n = n + 1 end end
    R.guardT = (R.guardT or 0) - dt
    if n < 3 and R.guardT <= 0 then
      R.guardT = 1
      local unit = (R.H.race == "orc" or R.heroKind == "death-knight" or R.heroKind == "x05" or R.heroKind == "x03") and "unit-skeleton" or "unit-footman"
      if R.heroKind == "x05" or R.heroKind == "death-knight" or R.heroKind == "x03" then unit = "unit-skeleton" end
      S.AddAlly(R, unit, 1e9, {kind = unit == "unit-skeleton" and "skeleton" or "footman", guard = true, dmg = 12 + 1.5 * R.level, src = "spec:legion"})
    end
  end
  -- allies with health: foes in contact wear them down
  if R.spec.pets or R.guards then
    for _, a in ipairs(R.allies) do
      if a.hp and a.life > 0 then
        local hit = 0
        S.ForNear(R, a.x, a.y, 0.9, function(e) if not e.harmless then hit = hit + (e.u.dmg or 6) end end)
        if hit > 0 then
          a.hp = a.hp - hit * 0.5 * dt * (R.T and R.T.foeDmg or 1)
          if a.hp <= 0 then a.life = 0 end
        end
      end
    end
  end
end
