---------------------------------------------------------------------------
-- Hold the Line: a tower defense mode (rules data). Waves walk a lap round
-- the block and into your hall; you build on fixed pads. Pure Lua, no WoW API.
---------------------------------------------------------------------------
local _, ns = ...
local TD = {}
ns.TD = TD

TD.STEP = 0.05
TD.MAXSTEPS = 8
TD.LIVES = 20
TD.START_GOLD = 100
TD.FIRST_WAVE = 30          -- seconds of building before wave 1
TD.LAST_WAVE = 60
TD.PICK_EVERY = 5
TD.FIRST_FLYERS = 13
TD.SELL = 0.75
TD.GROWTH = 1.075           -- wave health grows by this each wave
function TD.WaveTime(n) return n <= 10 and 30 or 35 end
function TD.Bounty(n) return 3 + math.floor(n / 3) end
function TD.ClearGold(n) return 25 + 6 * n end

TD.DIFF = {
  {name = "Normal", hpMul = 1},
  {name = "Hard", hpMul = 1.5},
  {name = "Nightmare", hpMul = 2.2},
}

-- the map, in tiles (32 px) across a 20 x 11 field: in at the top left, a lap clockwise
-- round the block, and in at the door of the hall on the left
TD.FIELD_W, TD.FIELD_H = 20, 11
TD.PATH = {{-0.6, 1.6}, {18.2, 1.6}, {18.2, 9.4}, {2.4, 9.4}, {2.4, 5.5}, {1.6, 5.5}}
TD.HALL = {x = 1.0, y = 5.5}
TD.GOBLIN = {x = 10.4, y = 5.5}   -- the slot machine's goblin (release 2); no pad here
TD.PADS = {}
do
  local cols = {4.4, 6.4, 8.4, 10.4, 12.4, 14.4, 16.4}
  for _, y in ipairs({3.4, 5.5, 7.6}) do
    for _, x in ipairs(cols) do
      if not (y == 5.5 and x == 10.4) then TD.PADS[#TD.PADS + 1] = {x = x, y = y} end
    end
  end
  for _, x in ipairs({5.4, 8.4, 11.4, 14.4}) do TD.PADS[#TD.PADS + 1] = {x = x, y = 10.45} end
  for _, y in ipairs({4.4, 6.8}) do TD.PADS[#TD.PADS + 1] = {x = 19.35, y = y} end
end

---------------------------------------------------------------------------
-- foes. Each kind has a human and an orc look; a run's waves are one side.
---------------------------------------------------------------------------
TD.FOES = {
  peasant  = {human = "unit-peasant", orc = "unit-peon", hp = 16, speed = 1.4, armor = 0},
  footman  = {human = "unit-footman", orc = "unit-grunt", hp = 30, speed = 1.3, armor = 1},
  skeleton = {human = "unit-skeleton", orc = "unit-skeleton", hp = 10, speed = 1.8, armor = 0, swarm = true},
  knight   = {human = "unit-knight", orc = "unit-ogre", hp = 60, speed = 1.9, armor = 2},
  siege    = {human = "unit-ballista", orc = "unit-catapult", hp = 130, speed = 0.8, armor = 4},
  flyer    = {human = "unit-gryphon-rider", orc = "unit-dragon", hp = 45, speed = 1.6, armor = 0, flying = true},
  balloon  = {human = "unit-balloon", orc = "unit-zeppelin", hp = 20, speed = 2.2, armor = 0, flying = true},
}
TD.BOSSES = {
  [10] = {{name = "Grom Hellscream", unit = "unit-beast-cry", hp = 500, speed = 1.3, armor = 3}},
  [20] = {{name = "Zul'jin", unit = "unit-sharp-axe", hp = 560, speed = 1.15, armor = 4}},
  [30] = {{name = "Teron Gorefiend", unit = "unit-evil-knight", hp = 620, speed = 1.1, armor = 5}},
  [40] = {{name = "Cho'gall", unit = "unit-double-head", hp = 680, speed = 1.0, armor = 7}},
  [50] = {{name = "Deathwing", unit = "unit-dragon", hp = 600, speed = 1.1, armor = 6, flying = true, size = 1.6}},
  [60] = {{name = "Uther Lightbringer", unit = "unit-man-of-light", hp = 330, speed = 1.0, armor = 8},
          {name = "Turalyon", unit = "unit-knight-rider", hp = 330, speed = 1.1, armor = 8}},
}

-- what wave n is: a list of groups {kind or boss, count, hp, speed, armor, flying, gap}
function TD.Wave(n, diff)
  -- a harder setting's extra health builds up over the first twenty waves, so its first waves are fair
  local extra = TD.DIFF[diff or 1].hpMul - 1
  local mul = TD.GROWTH ^ (n - 1) * (1 + extra * math.min(1, n / 20))
  local groups = {}
  local function add(kind, count, gap)
    local f = TD.FOES[kind]
    groups[#groups + 1] = {kind = kind, count = count, gap = gap or 0.8,
      hp = math.floor(f.hp * mul + 0.5), dps = f.hp * mul * 0.08, speed = f.speed, armor = f.armor + math.floor(n / 15), flying = f.flying}
  end
  local base = 8 + math.floor(n / 3)
  local boss = TD.BOSSES[n]
  if boss then
    add(n >= 30 and "knight" or "footman", 6, 1)
    for _, b in ipairs(boss) do
      groups[#groups + 1] = {boss = b, count = 1, gap = 2, hp = math.floor(b.hp * mul + 0.5), dps = b.hp * mul * 0.08, speed = b.speed,
        armor = b.armor + math.floor(n / 15), flying = b.flying}
    end
  elseif n <= 3 then add("peasant", base)
  elseif n >= TD.FIRST_FLYERS and n % 5 == 3 then
    add(n % 10 == 3 and "flyer" or "balloon", n % 10 == 3 and base or math.floor(base * 1.5), 0.7)
  else
    local r = n % 4
    if r == 0 and n >= 8 then add("siege", math.max(3, math.floor(base / 2)), 1.4)
    elseif r == 1 and n >= 4 then add("skeleton", base * 3, 0.3)
    elseif r == 2 and n >= 6 then add("knight", base, 0.7)
    else add("footman", base) end
  end
  return groups
end

---------------------------------------------------------------------------
-- tower lines. Each level: cost (to reach it), dmg, rate (attacks a second), range (tiles), unit (look).
-- kind: shot, splash, pierce, melee, slow, decay, blockers.  air: can hit flyers (true), only flyers ("only").
---------------------------------------------------------------------------
TD.LINES = {
  archer = {name = "Elven Archer", icon = "icon-archer", role = "Fast shots; extra damage to flyers", kind = "shot", air = true,
    missile = "missile-arrow", airMul = 1.5,
    levels = {{cost = 50, dmg = 8, rate = 1.2, range = 3.6, unit = "unit-archer"},
              {cost = 70, dmg = 17, rate = 1.25, range = 3.8, unit = "unit-archer"},
              {cost = 140, dmg = 38, rate = 1.3, range = 4.0, unit = "unit-ranger", title = "Ranger"},
              {cost = 280, dmg = 80, rate = 1.5, range = 4.3, unit = "unit-ranger", title = "Ranger"}}},
  axe = {name = "Troll Axethrower", icon = "icon-axethrower", role = "Axes; from level 3 they bounce to a second foe", kind = "shot", air = true,
    missile = "missile-axe",
    levels = {{cost = 55, dmg = 12, rate = 0.9, range = 3.3, unit = "unit-axethrower"},
              {cost = 75, dmg = 25, rate = 0.95, range = 3.4, unit = "unit-axethrower"},
              {cost = 150, dmg = 52, rate = 1.0, range = 3.6, unit = "unit-berserker", title = "Berserker", bounce = 1},
              {cost = 290, dmg = 105, rate = 1.1, range = 3.8, unit = "unit-berserker", title = "Berserker", bounce = 2}}},
  watch = {name = "Watch Tower", icon = "icon-human-watch-tower", role = "Long range; at level 2 becomes a Guard Tower or a Cannon Tower",
    kind = "shot", air = true, missile = "missile-arrow",
    levels = {{cost = 60, dmg = 13, rate = 1.0, range = 4.2, unit = "unit-human-watch-tower"}},
    branch = {
      guard = {name = "Guard Tower", icon = "icon-human-guard-tower", role = "Long range, hits flyers", kind = "shot", air = true, missile = "missile-arrow",
        levels = {{cost = 90, dmg = 24, rate = 0.9, range = 4.6, unit = "unit-human-guard-tower"},
                  {cost = 170, dmg = 52, rate = 1.0, range = 4.9, unit = "unit-human-guard-tower-super"},
                  {cost = 320, dmg = 110, rate = 1.1, range = 5.2, unit = "unit-human-guard-tower-super"}}},
      cannon = {name = "Cannon Tower", icon = "icon-human-cannon-tower", role = "Splash damage; can't hit flyers", kind = "splash", air = false,
        missile = "missile-small-cannon", splash = 1.0,
        levels = {{cost = 100, dmg = 22, rate = 0.55, range = 3.8, unit = "unit-human-cannon-tower"},
                  {cost = 180, dmg = 48, rate = 0.6, range = 4.0, unit = "unit-human-cannon-tower-super", splash = 1.15},
                  {cost = 330, dmg = 100, rate = 0.65, range = 4.2, unit = "unit-human-cannon-tower-super", splash = 1.3}}},
    }},
  barracks = {name = "Footman Barracks", icon = "icon-human-barracks", role = "Footmen hold foes on the road while your towers work", kind = "blockers", air = false,
    levels = {{cost = 60, dmg = 10, rate = 1, range = 2.6, unit = "unit-human-barracks", men = 2, manHp = 70},
              {cost = 80, dmg = 12, rate = 1, range = 2.8, unit = "unit-human-barracks", men = 3, manHp = 130},
              {cost = 150, dmg = 24, rate = 1, range = 3.0, unit = "unit-human-barracks", men = 3, manHp = 290},
              {cost = 280, dmg = 48, rate = 1, range = 3.2, unit = "unit-human-barracks", men = 4, manHp = 640}}},
  inventor = {name = "Gnomish Inventor", icon = "icon-gnomish-inventor", role = "Flying machines: fast shots at flyers only", kind = "shot", air = "only",
    missile = "missile-arrow",
    levels = {{cost = 50, dmg = 14, rate = 1.6, range = 4.2, unit = "unit-inventor"},
              {cost = 70, dmg = 30, rate = 1.7, range = 4.4, unit = "unit-inventor"},
              {cost = 140, dmg = 64, rate = 1.8, range = 4.7, unit = "unit-balloon", title = "Flying Machine"},
              {cost = 260, dmg = 130, rate = 2.0, range = 5.0, unit = "unit-balloon", title = "Flying Machine"}}},
  ballista = {name = "Ballista", icon = "icon-ballista", role = "Bolts pierce every foe in a line", kind = "pierce", air = false,
    missile = "missile-ballista-bolt",
    levels = {{cost = 90, dmg = 40, rate = 0.35, range = 4.6, unit = "unit-ballista"},
              {cost = 120, dmg = 85, rate = 0.37, range = 4.8, unit = "unit-ballista"},
              {cost = 220, dmg = 180, rate = 0.4, range = 5.0, unit = "unit-ballista"},
              {cost = 400, dmg = 380, rate = 0.42, range = 5.3, unit = "unit-ballista"}}},
  catapult = {name = "Catapult", icon = "icon-catapult", role = "Big splash, slow; can't hit close or flying foes", kind = "splash", air = false,
    missile = "missile-catapult-rock", splash = 1.3, minRange = 1.5,
    levels = {{cost = 100, dmg = 34, rate = 0.3, range = 5.2, unit = "unit-catapult"},
              {cost = 130, dmg = 72, rate = 0.31, range = 5.4, unit = "unit-catapult"},
              {cost = 240, dmg = 150, rate = 0.32, range = 5.6, unit = "unit-catapult", splash = 1.5},
              {cost = 420, dmg = 310, rate = 0.34, range = 5.9, unit = "unit-catapult", splash = 1.7}}},
  knight = {name = "Knight", icon = "icon-knight", role = "Cleaves every foe in reach; build it next to the road", kind = "melee", air = false,
    arc = true,
    levels = {{cost = 70, dmg = 18, rate = 1.0, range = 2.0, unit = "unit-knight"},
              {cost = 90, dmg = 38, rate = 1.0, range = 2.1, unit = "unit-knight"},
              {cost = 170, dmg = 80, rate = 1.05, range = 2.2, unit = "unit-paladin", title = "Paladin"},
              {cost = 320, dmg = 165, rate = 1.1, range = 2.3, unit = "unit-paladin", title = "Paladin"}}},
  ogre = {name = "Ogre", icon = "icon-ogre", role = "Heavy blows; every fourth one stuns", kind = "melee", air = false, stunEvery = 4, stun = 0.8,
    levels = {{cost = 70, dmg = 30, rate = 0.7, range = 2.0, unit = "unit-ogre"},
              {cost = 90, dmg = 62, rate = 0.7, range = 2.1, unit = "unit-ogre"},
              {cost = 170, dmg = 130, rate = 0.75, range = 2.2, unit = "unit-ogre-mage", title = "Ogre Mage"},
              {cost = 320, dmg = 270, rate = 0.8, range = 2.3, unit = "unit-ogre-mage", title = "Ogre Mage"}}},
  mage = {name = "Mage", icon = "icon-mage", role = "Bolts that slow; hits flyers", kind = "slow", air = true, missile = "missile-lightning",
    levels = {{cost = 80, dmg = 8, rate = 0.8, range = 3.6, unit = "unit-mage", slow = 0.3, slowT = 2},
              {cost = 90, dmg = 16, rate = 0.85, range = 3.8, unit = "unit-mage", slow = 0.35, slowT = 2.2},
              {cost = 170, dmg = 34, rate = 0.9, range = 4.0, unit = "unit-mage", slow = 0.4, slowT = 2.4},
              {cost = 300, dmg = 70, rate = 1.0, range = 4.3, unit = "unit-mage", slow = 0.45, slowT = 2.6}}},
  deathknight = {name = "Death Knight", icon = "icon-death-knight", role = "Death and Decay: a pool that burns all who walk through", kind = "decay", air = false,
    missile = "missile-death-and-decay",
    levels = {{cost = 90, dmg = 9, rate = 0.33, range = 3.6, unit = "unit-death-knight", pool = 1.1, poolT = 3},
              {cost = 110, dmg = 19, rate = 0.33, range = 3.8, unit = "unit-death-knight", pool = 1.2, poolT = 3},
              {cost = 200, dmg = 40, rate = 0.36, range = 4.0, unit = "unit-death-knight", pool = 1.3, poolT = 3.2},
              {cost = 360, dmg = 84, rate = 0.4, range = 4.2, unit = "unit-death-knight", pool = 1.45, poolT = 3.4}}},
  gryphon = {name = "Gryphon Aviary", icon = "icon-gryphon-aviary", role = "Storm hammers; double damage to flyers", kind = "shot", air = true,
    missile = "missile-griffon-hammer", airMul = 2,
    levels = {{cost = 110, dmg = 20, rate = 0.7, range = 4.0, unit = "unit-gryphon-aviary"},
              {cost = 130, dmg = 42, rate = 0.72, range = 4.2, unit = "unit-gryphon-aviary"},
              {cost = 240, dmg = 88, rate = 0.75, range = 4.5, unit = "unit-gryphon-rider", title = "Gryphon Rider"},
              {cost = 420, dmg = 180, rate = 0.8, range = 4.8, unit = "unit-gryphon-rider", title = "Gryphon Rider"}}},
}
TD.BASIC = {"archer", "axe", "watch", "barracks"}
TD.LINE_ORDER = {"archer", "axe", "watch", "barracks", "inventor", "ballista", "catapult", "knight", "ogre", "mage", "deathknight", "gryphon"}
TD.TARGETS = {"first", "strongest", "fastest", "flying"}
TD.TARGET_NAMES = {first = "First", strongest = "Strongest", fastest = "Fastest", flying = "Flyers first"}
