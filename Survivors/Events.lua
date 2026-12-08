-- TidesAloft Survivors: arena events (one run in three hides one, on its own arena; the camp points the way)
local ADDON, ns = ...
local S = ns.SURV
local floor, sqrt, min, max, random = math.floor, math.sqrt, math.min, math.max, math.random
local cos, sin, PI = math.cos, math.sin, math.pi

S.SECRET_CHANCE = 1 / 3
local SPAWN_MIN, SPAWN_MAX, EDGE, FROM_CENTRE = 150, 560, 4, 20   -- (a forced one: in pace, rounds 2 to 4)
-- a rolled one: on its home arena, this long into the horde there (seconds of pace), never before HOME_MIN
local HOME_MIN, HOME_WAIT, HOME_SPREAD = 60, 20, 40

local function Cfg(ev) return S.CodexText and S.CodexText(S.EVENTS[ev.id].hero .. ".puzzle") or {} end
S.EventCfg = Cfg

-- a free spot: inside the edges, off cursed ground; far from the centre when asked
local function Free(R, x, y)
  if x < EDGE or y < EDGE or x > S.ARENA - EDGE or y > S.ARENA - EDGE then return false end
  for _, z in ipairs(R.zones or {}) do
    if (x - z.x) ^ 2 + (y - z.y) ^ 2 < (z.r + 0.5) ^ 2 then return false end
  end
  return true
end
function S.EventSpot(R, cx, cy, rMin, rMax)
  local mid = S.ARENA / 2
  for _ = 1, 200 do
    local x, y
    if cx then
      local a, r = random() * 2 * PI, rMin + random() * (rMax - rMin)
      x, y = cx + cos(a) * r, cy + sin(a) * r
    else
      x, y = EDGE + random() * (S.ARENA - 2 * EDGE), EDGE + random() * (S.ARENA - 2 * EDGE)
    end
    if Free(R, x, y) and (cx or (x - mid) ^ 2 + (y - mid) ^ 2 >= FROM_CENTRE ^ 2) then return x, y end
  end
  -- (a crowded arena: the corner nearest a free spot will do)
  return EDGE + 1, EDGE + 1
end

-- a puzzle's gate: its tier (and hero, when it names one); one waits for every other find
local function AllOthers(P, hero)
  if not P then return false end
  for _, id in ipairs(S.SECRET_ORDER or {}) do
    if id ~= hero and not S.Unlocked(P, "hero:" .. id) then return false end
  end
  return true
end
local function Gate(hero)
  return function(R)
    local c = S.CodexText and S.CodexText(hero .. ".puzzle") or {}
    if (R.tier or 1) < (c.tier or 99) or (c.hero and R.heroKind ~= c.hero) then return false end
    return not c.last or AllOthers(R.profile, hero)
  end
end
S.EVENTS = {}
local ORDER = {}
function S.AddPuzzle(id, hero)
  S.EVENTS[id] = {hero = hero, gate = Gate(hero)}
  ORDER[#ORDER + 1] = id
  return S.EVENTS[id]
end
for i = 1, 5 do S.AddPuzzle(("p%02d"):format(i), ("x%02d"):format(i)) end
local function Near(ax, ay, bx, by, r) return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r end
local function Gone(R, ev)
  R.carry, R.spawnSide = nil, nil
  for _, p in ipairs(ev.pieces or {}) do
    if p.guard and not p.guard.dead then p.guard.guard = nil end
  end
end

S.EVENTS.p01.spawn = function(R, ev)
  local c = Cfg(ev)
  local ax, ay = S.EventSpot(R)
  ev.pieces = {{kind = "anvil", x = ax, y = ay}}
  local placed = {}
  for i = 1, c.shards or 3 do
    local x, y
    for _ = 1, 60 do
      x, y = S.EventSpot(R)
      local ok = not Near(x, y, ax, ay, 10)
      for _, q in ipairs(placed) do if Near(x, y, q[1], q[2], c.apart or 25) then ok = false end end
      if ok then break end
    end
    placed[#placed + 1] = {x, y}
    local g = S.Spawn(R, i == 3 and "ogre" or (i == 2 and "grunt" or "footman"), x + 1, y, 3)
    g.elite = true
    local p = {kind = "shard", x = x, y = y, guard = g}
    ev.pieces[#ev.pieces + 1] = p
  end
end
S.EVENTS.p01.tick = function(R, ev)
  local c, h = Cfg(ev), R.hero
  if ev.t > (c.time or 240) or R.over then Gone(R, ev); return "failed" end
  local anvil, left = ev.pieces[1], 0
  for i = 2, #ev.pieces do
    local p = ev.pieces[i]
    if not p.placed then
      left = left + 1
      if R.carry == p then p.x, p.y = h.x, h.y - 0.6 end
      if not R.carry and p.guard.dead and Near(h.x, h.y, p.x, p.y, 1) then R.carry = p end
    end
  end
  if R.carry and Near(h.x, h.y, anvil.x, anvil.y, 1.5) then
    local p = R.carry
    p.placed, R.carry = true, nil
    p.x, p.y = anvil.x, anvil.y
    left = left - 1
  end
  if left == 0 then Gone(R, ev); return "solved" end
end

S.EVENTS.p02.spawn = function(R, ev)
  local c = Cfg(ev)
  local x, y = S.EventSpot(R)
  ev.pieces = {{kind = "anchor", x = x, y = y, r = c.radius or 4}}
  ev.kills = 0
end
S.EVENTS.p02.kill = function(R, ev, e)
  local a = ev.pieces[1]
  if Near(e.x, e.y, a.x, a.y, a.r) then ev.kills = ev.kills + 1 end
end
S.EVENTS.p02.tick = function(R, ev)
  local c, a, h = Cfg(ev), ev.pieces[1], R.hero
  if Near(h.x, h.y, a.x, a.y, a.r) then return "failed" end
  if ev.kills >= (c.kills or 100) then return "solved" end
  if ev.t > (c.time or 90) then return "failed" end
end

S.EVENTS.p03.spawn = function(R, ev)
  local c = Cfg(ev)
  local near = c.near or 8
  local x, y = S.EventSpot(R)
  x, y = max(12, min(S.ARENA - 12, x)), max(12, min(S.ARENA - 12, y))
  ev.pieces = {{kind = "grave", x = x, y = y}, {kind = "echo", x = x, y = y}}
  for i = 1, c.marks or 3 do
    local a = (i / (c.marks or 3)) * 2 * PI + random() * 1.2
    local mx, my = S.EventSpot(R, x, y, 3, near)
    ev.pieces[#ev.pieces + 1] = {kind = "moon", x = mx, y = my, held = 0}
  end
end
S.EVENTS.p03.tick = function(R, ev, dt)
  local c, h = Cfg(ev), R.hero
  local g, echo = ev.pieces[1], ev.pieces[2]
  echo.x = max(0.5, min(S.ARENA - 0.5, 2 * g.x - h.x))
  echo.y = max(0.5, min(S.ARENA - 0.5, 2 * g.y - h.y))
  local left = 0
  for i = 3, #ev.pieces do
    local m = ev.pieces[i]
    if not m.done then
      if Near(echo.x, echo.y, m.x, m.y, c.tol or 0.7) then
        m.held = m.held + dt
        if m.held >= (c.hold or 2) then m.done = true end
      else
        m.held = 0
      end
      if not m.done then left = left + 1 end
    end
  end
  if left == 0 then return "solved" end
  if ev.t > (c.time or 120) then return "failed" end
end

S.EVENTS.p04.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  ev.pieces = {{kind = "shield", x = x, y = y}}
end
local CHAMPS = {"footman", "grunt", "ogre"}
S.EVENTS.p04.tick = function(R, ev)
  local c, h, sh = Cfg(ev), R.hero, ev.pieces[1]
  if not ev.gauntlet then
    if Near(h.x, h.y, sh.x, sh.y, 1) then
      ev.gauntlet, ev.hits0, ev.n = true, R.hitCount or 0, 0
      R.spawnSide = random() * 2 * PI
      sh.taken = true
    end
    return
  end
  sh.x, sh.y = h.x, h.y
  if (R.hitCount or 0) > ev.hits0 or R.over then Gone(R, ev); return "failed" end
  local ch = ev.champion
  if not ch or ch.dead then
    if ev.n >= (c.champions or 3) then Gone(R, ev); return "solved" end
    ev.n = ev.n + 1
    local a = R.spawnSide
    ch = S.Spawn(R, CHAMPS[(ev.n - 1) % 3 + 1], h.x + cos(a) * 6, h.y + sin(a) * 6, c.hp or 2.5)
    ch.elite = true
    ev.champion = ch
  end
end

S.EVENTS.p05.spawn = function(R, ev)
  local x, y = S.EventSpot(R)
  ev.pieces = {{kind = "cart", x = x, y = y}}
  ev.out, ev.felled = 0, 0
end
S.EVENTS.p05.kill = function(R, ev, e)
  if e.villager then ev.felled = ev.felled + 1 end
end
S.EVENTS.p05.tick = function(R, ev)
  local c, cart = Cfg(ev), ev.pieces[1]
  local total = c.villagers or 12
  if not ev.opened then
    if not Near(R.hero.x, R.hero.y, cart.x, cart.y, 3) then return end
    ev.opened, ev.t0 = true, ev.t
  end
  while ev.out < total do
    ev.out = ev.out + 1
    local a = random() * 2 * PI
    local v = S.Spawn(R, "peasant", cart.x + cos(a) * (0.6 + random()), cart.y + sin(a) * (0.6 + random()))
    v.villager, v.flee, v.harmless, v.turnAt = true, true, true, ev.t + (c.turn or 20)
    ev.list = ev.list or {}
    ev.list[#ev.list + 1] = v
  end
  for _, v in ipairs(ev.list or {}) do
    if not v.dead and ev.t >= v.turnAt then
      v.dead, v.converted, v.deathT, v.villager = true, true, 0, nil
      S.Spawn(R, "skeleton", v.x, v.y)
      for _, o in ipairs(ev.list) do if not o.dead then o.flee, o.villager = nil, nil end end
      return "failed"
    end
  end
  if ev.felled >= total then return "solved" end
end
function S.EventKill(R, e)
  local ev = R.event
  if ev and ev.pieces and not ev.fade and S.EVENTS[ev.id].kill then S.EVENTS[ev.id].kill(R, ev, e) end
end

for _, id in ipairs(ORDER) do
  local E = S.EVENTS[id]
  E.spawn = E.spawn or function(R, ev) ev.pieces = {{kind = "mark"}}; ev.pieces[1].x, ev.pieces[1].y = S.EventSpot(R) end
  E.tick = E.tick or function() end
end

-- (its own dice, seeded from the run: rolling for an event leaves the run's own dice untouched)
local function Dice(R)
  if not R.eventRng then R.eventRng = S.ITEMS.NewRng((R.seed or 1) * 7 + 13 + floor((R.tier or 1) * 101)) end
  return R.eventRng
end
function S.EventForce(R, id)
  R.event = {id = id, at = SPAWN_MIN + Dice(R)() * (SPAWN_MAX - SPAWN_MIN)}
end
-- each secret's home arena (from the codex)
function S.EventHome(id)
  local E = S.EVENTS[id]
  local c = E and S.CodexText and S.CodexText(E.hero .. ".puzzle") or {}
  return c.arena and S.ARENAS and S.ARENAS[c.arena] and c.arena or nil
end
-- a rolled secret still waiting to show: its home arena (the camp offers it)
function S.EventWaiting(R)
  local ev = R.event
  if ev and ev.home and not ev.pieces and not ev.fade then return ev.home end
end
function S.EventRoll(R)
  R.event = nil
  if (R.tier or 1) < 2 or Dice(R)() >= S.SECRET_CHANCE then return end
  local P = R.profile
  local can = {}
  for _, id in ipairs(ORDER) do
    local E = S.EVENTS[id]
    if E.gate(R) and not (P and S.Unlocked(P, "hero:" .. E.hero)) then can[#can + 1] = id end
  end
  if #can == 0 then return end
  local id = can[Dice(R)(#can)]
  R.event = {id = id, home = S.EventHome(id) or "fields"}
end
-- the units a puzzle put on the field are its own
local function Mark(R, id0)
  local E = R.ents
  for i = #E, 1, -1 do
    local e = E[i]
    if e.id < id0 then break end
    e.eventPiece = true
  end
end

function S.EventSpawn(R)
  local ev = R.event
  if not ev or ev.pieces then return end
  ev.t = 0
  local id0 = R.nextId
  S.EVENTS[ev.id].spawn(R, ev)
  Mark(R, id0)
end

-- a puzzle waits out the boss and the camp: its timer stops, and its own units step off the field
function S.EventStash(R)
  local ev = R.event
  if not ev or ev.stash then return end
  ev.stash = {}
  local E = R.ents
  for i = #E, 1, -1 do
    local e = E[i]
    if e.eventPiece and not e.dead then
      table.remove(E, i)
      if e.ranged then R.nRanged = (R.nRanged or 1) - 1 end
      ev.stash[#ev.stash + 1] = e
    end
  end
end
function S.EventUnstash(R)
  local ev = R.event
  if not ev or not ev.stash then return end
  for _, e in ipairs(ev.stash) do
    R.ents[#R.ents + 1] = e
    if e.ranged then R.nRanged = (R.nRanged or 0) + 1 end
  end
  ev.stash = nil
end

function S.EventTick(R, dt)
  local ev = R.event
  if not ev then return end
  if R.round and R.phase ~= "horde" then return end
  if ev.fade then
    ev.fade = ev.fade - dt
    if ev.fade <= 0 then R.event = nil end
    return
  end
  if not ev.pieces then
    local now = R.pace or R.t
    if ev.home then
      -- only on its own arena: a while into the horde there
      if (R.arena or "fields") ~= ev.home then ev.at = nil; return end
      ev.at = ev.at or max(now, HOME_MIN) + HOME_WAIT + Dice(R)() * HOME_SPREAD
    end
    if now >= ev.at then
      S.EventSpawn(R)
      if ev.home and S.OnSecret then S.OnSecret(R, ev, S.ARENAS[ev.home]) end
    end
    return
  end
  ev.t = ev.t + dt
  local id0 = R.nextId
  local res = S.EVENTS[ev.id].tick(R, ev, dt)
  Mark(R, id0)
  if res == "solved" then
    R.secretSolved = S.EVENTS[ev.id].hero
    S.AddFx(R, {kind = "omen", x = R.hero.x, y = R.hero.y, life = 1.2})
    if S.Sfx then S.Sfx("omen") end
    ev.fade = 1
  elseif res == "failed" then
    ev.fade = 1
  end
end
