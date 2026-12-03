---------------------------------------------------------------------------
-- Hold the Line: a tower defense mode (rules data). Waves come down several
-- lanes into your hall; you build anywhere beside the roads and upgrade each
-- tower along four paths. Pure Lua, no WoW API.
---------------------------------------------------------------------------
local _, ns = ...
local TD = {}
ns.TD = TD

TD.STEP = 0.05
TD.MAXSTEPS = 8
TD.LIVES = 20
TD.START_GOLD = 300
TD.LAST_WAVE = 60
TD.SELL = 0.75
TD.GROWTH = 1.066           -- wave health grows by this each wave
TD.ENDLESS_GROWTH = 1.15    -- and by this each wave past 60
TD.HP_SCALE = 0.45          -- all foe health, for tuning
TD.BOSS_SCALE = 0.5         -- bosses on top of that
function TD.Bounty(n) return 3 + math.floor(n / 3) end
function TD.ClearGold(n) return 60 + 10 * n end

TD.DIFF = {
  {name = "Normal", hpMul = 1, shift = 0, blurb = "The waves as they come."},
  {name = "Hard", hpMul = 1.5, shift = 5, blurb = "Tougher by wave 20; traits come five waves sooner."},
  {name = "Nightmare", hpMul = 2.2, shift = 10, blurb = "Twice as tough by wave 20; traits come ten waves sooner."},
}

---------------------------------------------------------------------------
-- maps: roads (polylines in tiles on a 20 x 11 field) that end at the hall.
-- Flyers start at flyFrom and go straight for the hall.
---------------------------------------------------------------------------
TD.FIELD_W, TD.FIELD_H = 20, 11
TD.MAPS = {
  long = {hpMul = 1, name = "The Long Road", tiles = "summer", desc = "One long road winding back and forth. The place to learn your towers.",
    hall = {x = 17.7, y = 8.0},
    roads = {{{-0.6, 1.4}, {17.6, 1.4}, {17.6, 4.7}, {2.4, 4.7}, {2.4, 8.0}, {16.2, 8.0}}},
    flyFrom = {{-0.6, 9.5}, {10, -0.6}}},
  fronts = {hpMul = 0.68, name = "Two Fronts", tiles = "winter", desc = "Two roads from either side join halfway to your portal.",
    hall = {x = 10.3, y = 9.6},
    roads = {{{-0.6, 2.0}, {5.6, 2.0}, {5.6, 5.5}, {10.3, 5.5}, {10.3, 8.2}},
             {{20.6, 2.0}, {15.0, 2.0}, {15.0, 5.5}, {10.3, 5.5}, {10.3, 8.2}}},
    flyFrom = {{-0.6, 9.0}, {20.6, 9.0}}},
  cross = {hpMul = 0.66, name = "Crossroads", tiles = "wasteland", desc = "Three lanes that cross on the way in. A tower at a crossing covers two.",
    hall = {x = 10.0, y = 9.7},
    roads = {{{-0.6, 2.0}, {15.4, 2.0}, {15.4, 6.0}, {11.2, 8.6}},
             {{20.6, 5.2}, {4.6, 5.2}, {4.6, 8.6}, {8.8, 8.6}},
             {{10.0, -0.6}, {10.0, 8.3}}},
    flyFrom = {{-0.6, 9.5}, {20.6, 9.5}, {-0.6, -0.6}}},
  siege = {hpMul = 0.6, name = "Siege", tiles = "swamp", desc = "Four short lanes from every side. Cover them all.",
    hall = {x = 10.0, y = 5.5},
    roads = {{{3.0, -0.6}, {3.0, 2.0}, {10.0, 2.0}, {10.0, 4.0}},
             {{20.6, 2.0}, {17.0, 2.0}, {17.0, 5.5}, {11.6, 5.5}},
             {{17.0, 11.7}, {17.0, 9.0}, {10.0, 9.0}, {10.0, 7.0}},
             {{-0.6, 9.0}, {3.0, 9.0}, {3.0, 5.5}, {8.4, 5.5}}},
    flyFrom = {{-0.6, -0.6}, {20.6, -0.6}, {20.6, 11.7}, {-0.6, 11.7}}},
}
TD.MAP_ORDER = {"long", "fronts", "cross", "siege"}

-- towers stand clear of the roads, of each other and of the hall
TD.PLACE = {road = 1.0, apart = 1.3, hall = 1.7, left = 0.6, right = 19.4, top = 0.6, bottom = 10.0}

---------------------------------------------------------------------------
-- foes. Each kind has a human and an orc look; a run's waves are one side.
---------------------------------------------------------------------------
TD.FOES = {
  peasant  = {human = "unit-peasant", orc = "unit-peon", hp = 16, speed = 1.4, armor = 0, living = true},
  footman  = {human = "unit-footman", orc = "unit-grunt", hp = 30, speed = 1.3, armor = 1, living = true},
  skeleton = {human = "unit-skeleton", orc = "unit-skeleton", hp = 10, speed = 1.8, armor = 0, undead = true},
  knight   = {human = "unit-knight", orc = "unit-ogre", hp = 60, speed = 1.9, armor = 2, living = true},
  siege    = {human = "unit-ballista", orc = "unit-catapult", hp = 130, speed = 0.8, armor = 4},
  caster   = {human = "unit-mage", orc = "unit-death-knight", hp = 40, speed = 1.3, armor = 0, living = true},
  flyer    = {human = "unit-gryphon-rider", orc = "unit-dragon", hp = 28, speed = 1.25, armor = 0, flying = true, living = true},
  balloon  = {human = "unit-balloon", orc = "unit-zeppelin", hp = 14, speed = 1.5, armor = 0, flying = true},
}
TD.BOSSES = {
  [10] = {{name = "Grom Hellscream", unit = "unit-beast-cry", hp = 300, speed = 1.2, armor = 3, living = true}},
  [20] = {{name = "Zul'jin", unit = "unit-sharp-axe", hp = 330, speed = 1.1, armor = 4, living = true, regen = true}},
  [30] = {{name = "Teron Gorefiend", unit = "unit-evil-knight", hp = 360, speed = 1.05, armor = 5, undead = true, splits = 6}},
  [40] = {{name = "Cho'gall", unit = "unit-double-head", hp = 380, speed = 1.0, armor = 6, living = true, shielded = true, healer = true}},
  [50] = {{name = "Deathwing", unit = "unit-dragon", hp = 320, speed = 1.0, armor = 5, flying = true, size = 1.6}},
  [60] = {{name = "Uther Lightbringer", unit = "unit-man-of-light", hp = 200, speed = 1.0, armor = 7, living = true, healer = true},
          {name = "Turalyon", unit = "unit-knight-rider", hp = 200, speed = 1.05, armor = 7, living = true}},
}

-- wave traits, the wave each first comes on Normal, and what it does
TD.TRAITS = {
  swarm =     {from = 4,  name = "Swarm", desc = "Three times as many, a third as tough."},
  fast =      {from = 6,  name = "Fast", desc = "Much quicker, a little frailer."},
  armored =   {from = 8,  name = "Armored", desc = "Four more armor: small hits do little."},
  healer =    {from = 16, name = "Healers", desc = "Heal the foes around them."},
  splitter =  {from = 18, name = "Splitters", desc = "Split into two skeletons when they fall."},
  invisible = {from = 23, name = "Invisible", desc = "Every other one is invisible: only towers that see invisible can hit those."},
  shielded =  {from = 28, name = "Shielded", desc = "Take half damage for a moment after each hit."},
  regen =     {from = 33, name = "Regenerating", desc = "Heal themselves while they walk."},
}
TD.TRAIT_ORDER = {"swarm", "fast", "armored", "healer", "splitter", "invisible", "shielded", "regen"}

-- the traits a wave carries: every fourth wave none; a trait always shows in the waves just after it
-- unlocks (sooner on harder settings); from wave 30 (25, 20) often two
function TD.TraitsFor(n, diff)
  local shift = TD.DIFF[diff or 1].shift
  local open, fresh = {}, {}
  for _, id in ipairs(TD.TRAIT_ORDER) do
    local intro = math.max(1, TD.TRAITS[id].from - shift)
    if n >= intro then
      open[#open + 1] = id
      if n - intro <= 4 then fresh[#fresh + 1] = id end
    end
  end
  local out = {}
  if #open == 0 or n % 4 == 0 or n % 10 == 0 then return out end
  if #fresh > 0 then out[fresh[(n - 1) % #fresh + 1]] = true
  else out[open[(n * 7) % #open + 1]] = true end
  if n >= 30 - shift and #open > 1 then out[open[(n * 13 + 3) % #open + 1]] = true end
  return out
end

-- the boss of wave n (every tenth; endless goes round the list again)
function TD.BossFor(n)
  if n % 10 ~= 0 then return nil end
  return TD.BOSSES[((n / 10 - 1) % 6 + 1) * 10]
end

-- what wave n is: a list of groups {kind or boss, count, hp, speed, armor, flying, traits, gap}
function TD.Wave(n, diff, map)
  diff = diff or 1
  local extra = TD.DIFF[diff].hpMul - 1
  local mul = TD.HP_SCALE * (map and TD.MAPS[map].hpMul or 1) * TD.GROWTH ^ (math.min(n, TD.LAST_WAVE) - 1) * (1 + extra * math.min(1, n / 20))
  if n > TD.LAST_WAVE then mul = mul * TD.ENDLESS_GROWTH ^ (n - TD.LAST_WAVE) end
  local traits = TD.TraitsFor(n, diff)
  local groups = {}
  local function add(kind, count, gap, tr)
    local f = TD.FOES[kind]
    local hp, speed = f.hp * mul, f.speed
    tr = tr or traits
    if tr.swarm then count, hp = count * 3, hp * 0.35 end
    if tr.fast then speed, hp = speed * 1.6, hp * 0.7 end
    groups[#groups + 1] = {kind = kind, count = math.floor(count), gap = tr.swarm and gap * 0.4 or gap,
      hp = math.max(1, math.floor(hp + 0.5)), dps = f.hp * mul * 0.08, speed = speed,
      armor = f.armor + math.floor(math.min(n, 90) / 15) + (tr.armored and (diff >= 2 and 6 or 4) or 0), flying = f.flying,
      traits = tr, undead = f.undead, living = f.living}
  end
  local base = 8 + math.floor(math.min(n, 90) / 3)
  local boss = TD.BossFor(n)
  if boss then
    add(n >= 30 and "knight" or "footman", 6, 1, {})
    for _, b in ipairs(boss) do
      groups[#groups + 1] = {boss = b, count = 1, gap = 2, hp = math.floor(b.hp * mul * TD.BOSS_SCALE + 0.5), dps = b.hp * mul * 0.08, speed = b.speed,
        armor = b.armor + math.floor(math.min(n, 90) / 15), flying = b.flying, undead = b.undead, living = b.living,
        traits = {regen = b.regen, shielded = b.shielded, healer = b.healer, splitter = b.splits and true or nil}, splits = b.splits}
    end
  elseif n <= 3 then add("peasant", base, 0.8)
  elseif n >= 13 and n % 5 == 3 then
    -- flyers don't split (their skeletons would have nowhere to land)
    local tr = {}
    for k, v in pairs(traits) do if k ~= "splitter" then tr[k] = v end end
    if n % 10 == 3 then add("flyer", base * 0.6, 0.9, tr) else add("balloon", base * 0.7, 0.8, tr) end
  else
    local r = n % 5
    if r == 0 and n >= 8 then add("siege", math.max(3, math.floor(base / 2)), 1.4)
    elseif r == 1 and n >= 4 then add("skeleton", base * 2, 0.4)
    elseif r == 2 and n >= 6 then add("knight", base, 0.7)
    elseif r == 4 and n >= 11 then add("caster", base, 0.8)
    else add("footman", base, 0.8) end
  end
  return groups, traits
end
