-- TidesAloft Survivors: the arena simulation (no frames; ticked by the view or by tests)
local ADDON, ns = ...
local S = ns.SURV
local R_ = ns.R
local floor, sqrt, min, max, abs, random = math.floor, math.sqrt, math.min, math.max, math.abs, math.random
local atan2, cos, sin, PI = math.atan2, math.cos, math.sin, math.pi
local CYCLE = 1 / 30

---------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------
local walkCache = {}
local function WalkSpeed(u)
  local s = walkCache[u]
  if s then return s end
  local a = R_.anims[u.anim or ""]
  local w = 0
  if a and a.Move then for _, f in ipairs(a.Move) do w = w + (f[2] or 0) end end
  s = w > 0 and 1 / (w * CYCLE) or (u.speed or 10) / 6
  walkCache[u] = s
  return s
end
S.WalkSpeed = WalkSpeed

local function SeqLen(u, name)
  local a = R_.anims[u.anim or ""]
  local seq = a and a[name]
  if not seq then return 0 end
  local t = 0
  for _, f in ipairs(seq) do t = t + max(1, f[2] or 0) end
  return t * CYCLE
end
S.SeqLen = SeqLen

-- WC2 facing 0..7 = N NE E SE S SW W NW from a direction vector
local function Facing(dx, dy, old)
  if dx == 0 and dy == 0 then return old or 4 end
  local a = atan2(dx, -dy)
  if a < 0 then a = a + 2 * PI end
  return floor(a / (PI / 4) + 0.5) % 8
end
S.Facing = Facing

-- WC2 damage: max(0, basic - armor) + piercing, then 50-100 %
local function WCDamage(basic, pierce, armor)
  local d = max(0, (basic or 0) - (armor or 0)) + (pierce or 0)
  return max(1, floor(d * (0.5 + random() * 0.5) + 0.5))
end
S.WCDamage = WCDamage

local function Clamp(v) return max(0.5, min(S.ARENA - 0.5, v)) end

---------------------------------------------------------------------------
-- spatial grid (cell = 2 tiles), rebuilt each step; linked lists through ent.gnext
---------------------------------------------------------------------------
local CELL = 2
local NC = S.ARENA / CELL
local function CellOf(x, y)
  local cx, cy = floor(x / CELL), floor(y / CELL)
  if cx < 0 then cx = 0 elseif cx >= NC then cx = NC - 1 end
  if cy < 0 then cy = 0 elseif cy >= NC then cy = NC - 1 end
  return cy * NC + cx, cx, cy
end

local function BuildGrid(R)
  local head, stamp = R.ghead, R.gstamp
  local st = R.gs + 1
  R.gs = st
  local ents = R.ents
  for i = 1, #ents do
    local e = ents[i]
    local c = CellOf(e.x, e.y)
    if stamp[c] ~= st then stamp[c] = st; head[c] = nil end
    e.gnext = head[c]
    head[c] = e
  end
end

-- calls fn(e, dx, dy, d2) for live enemies within r of (x, y); stops if fn returns true
local function ForNear(R, x, y, r, fn)
  local head, stamp, st = R.ghead, R.gstamp, R.gs
  local x0, y0 = max(0, floor((x - r) / CELL)), max(0, floor((y - r) / CELL))
  local x1, y1 = min(NC - 1, floor((x + r) / CELL)), min(NC - 1, floor((y + r) / CELL))
  local r2 = r * r
  for cy = y0, y1 do
    for cx = x0, x1 do
      local c = cy * NC + cx
      if stamp[c] == st then
        local e = head[c]
        while e do
          if not e.dead then
            local dx, dy = e.x - x, e.y - y
            local d2 = dx * dx + dy * dy
            if d2 <= r2 and fn(e, dx, dy, d2) then return end
          end
          e = e.gnext
        end
      end
    end
  end
end
S.ForNear = ForNear

function S.Near(R, x, y, r, out)
  out = out or {}
  for i = #out, 1, -1 do out[i] = nil end
  ForNear(R, x, y, r, function(e) out[#out + 1] = e end)
  return out
end

-- nearest live enemy to (x, y) within r (excluding `skip` set)
function S.Nearest(R, x, y, r, skip)
  local best, bd = nil, r * r + 1
  ForNear(R, x, y, r, function(e, dx, dy, d2)
    if d2 < bd and not (skip and skip[e]) then best, bd = e, d2 end
  end)
  return best
end

---------------------------------------------------------------------------
-- run creation
---------------------------------------------------------------------------
function S.Recalc(R)
  local h = R.hero
  S.ApplyStats(R)
  if S.HeroRecalc then S.HeroRecalc(R) end   -- hero passives that change with level, kills or movement
  if R.spec then S.SpecRecalc(R) end
  if R.roster then S.RosterRecalc(R) end
  local tal = R.tal
  if tal then
    if tal.rage > 0 and h.hp < h.maxhp * 0.5 then R.dmgMul, R.cdMul = R.dmgMul * 1.4, R.cdMul * 0.75 end
    if tal.laststand > 0 and h.hp < h.maxhp * 0.25 then h.armor = h.armor + 2 * tal.laststand end
    if tal.fortitude > 0 then R.regen = R.regen + (h.moving and 1 or 2) end
  end
  R.cdMul = max(0.3, R.cdMul)   -- however bonuses stack, cooldowns stop at 30%
end

function S.NewRun(heroKind, seed, gearItems, P, tier)
  local H = S.HEROES[heroKind]
  assert(H, "unknown hero " .. tostring(heroKind))
  if math.randomseed then math.randomseed(seed or 1) end   -- WoW has no randomseed (tests do)
  local u = R_.units[H.unit]
  local mid = S.ARENA / 2
  local R = {
    heroKind = heroKind, H = H, seed = seed,
    hero = {x = mid, y = mid, vx = 0, vy = 0, hp = S.HERO_HP, maxhp = S.HERO_HP, kind = heroKind,
            k = H, u = u, dir = 4, animT = 0, atkT = nil, speed = WalkSpeed(u)},
    ents = {}, corpses = {}, shots = {}, pickups = {}, fx = {},
    t = 0, acc = 0, level = 1, xp = 0, kills = 0, gold = 0,
    skills = {[H.skill] = 1}, passives = {}, cds = {}, pending = {},
    move = {x = 0, y = 0}, spawnAcc = 0, hurtBy = {},
    gearItems = gearItems or {}, gear = S.ITEMS and S.ITEMS.Stats(gearItems, S.MainOf and S.MainOf(H)) or {},
    found = {}, goldFound = 0, nextElite = S.ELITE.start,
    counts = {kills = 0, killsByKind = {}, elites = 0},
    profile = P, banished = {},
    dangers = {}, zones = {}, trail = {}, dashCD = 0, nextBarrage = S.BARRAGE.start,
    ghead = {}, gstamp = {}, gs = 0, nextId = 1,
  }
  -- talents add to the gear's stats; their rules set up the run
  if P and S.TalentStats then
    R.talGear = S.TalentStats(P, heroKind)
    R.rerolls, R.banishes = S.TalentRule(P, "rerolls", heroKind), S.TalentRule(P, "banishes", heroKind)
    R.secondWind = S.TalentRule(P, "secondwind", heroKind) > 0
    R.lossShare = (S.LOSS_GOLD or 0.25) + 0.10 * S.TalentRule(P, "salvage", heroKind)
  end
  -- build talents: the rules the run reads (rank sums; 0 when not taken)
  local tal = {}
  for _, rule in ipairs({"keen", "execute", "slayer", "precision", "rage", "thorns", "bloodthirst", "fortitude", "ward",
                         "laststand", "recovery", "noheal", "study", "tactician", "escape", "treasure", "prodigy", "fortune", "barrage"}) do
    tal[rule] = (P and S.TalentRule) and S.TalentRule(P, rule, heroKind) or 0
  end
  R.tal = tal
  R.critBase, R.critMul = 0.04 * tal.keen, 2 + 0.2 * tal.precision
  if S.SpecStart then S.SpecStart(R, P) end
  if S.RosterStart then S.RosterStart(R) end
  R.noHeal = tal.noheal > 0
  R.xpBase = 1 + 0.04 * tal.study + 0.25 * tal.prodigy
  -- legendary item effects worn into the run
  R.uniq = {}
  for _, it in ipairs(R.gearItems or {}) do if it.u then R.uniq[it.u] = true end end
  if R.uniq.alleria then R.gear.proj = (R.gear.proj or 0) + 1 end
  R.pw = S.PowersFrom and S.PowersFrom(R.gearItems) or {}
  R.evolvedFrom = {}
  R.iframes = S.IFRAMES + 0.1 * tal.recovery
  if tal.barrage >= 3 then R.gear.proj = (R.gear.proj or 0) + 1 end
  if tal.prodigy > 0 then R.skills[H.skill] = 2 end
  R.rerolls, R.banishes = R.rerolls or 0, R.banishes or 0
  R.rerollsMax, R.banishesMax = R.rerolls, R.banishes
  R.allies, R.abilityCD = {}, 0
  -- the difficulty tier: 1 (Normal) to 6 (Doom)
  R.tier = (type(tier) == "number" and tier >= 1 and tier <= #S.TIERS) and floor(tier) or 1
  R.T = S.TIERS[R.tier]
  R.hero.maxhp = nil   -- the stats set it, full
  S.Recalc(R)
  S.run = R
  if S.EventRoll then S.EventRoll(R) end
  if S.RoundInit then S.RoundInit(R) end
  return R
end

-- a save of a run's progress for the saved variables: the hero, the time, the build, the haul.
-- Not the field: enemies, shots and effects are dropped (a boss that was out comes back).
local RUN_SKIP = {src = true, nCritFx = true, acc = true, paused = true, menuPaused = true, over = true, inQuake = true,
                  sec = true, lastHurtBy = true, nRanged = true, recorded = true, banked = true, bankedGold = true,
                  spawnSide = true, challengeT = true, veiled = true, veilT = true, frozenSeen = true, seizeAt = true}
local RUN_TABLES = {"skills", "passives", "cds", "evolvedFrom", "counts", "found", "banished", "pending", "meter", "lust", "boonGear", "boons"}
local function Plain(v, depth)
  local t = type(v)
  if t == "number" or t == "string" or t == "boolean" then return v end
  if t ~= "table" or depth > 6 or getmetatable(v) then return nil end
  local out = {}
  for k, x in pairs(v) do
    local kt = type(k)
    if kt == "string" or kt == "number" then out[k] = Plain(x, depth + 1) end
  end
  return out
end
function S.SaveRun(R)
  if not R or R.over then return nil end
  local s = {v = 1, heroKind = R.heroKind, tier = R.tier, seed = R.seed, gearItems = Plain(R.gearItems, 0) or {},
             hp = R.hero.hp, scalars = {}, tables = {}, bosses = {}}
  for k, v in pairs(R) do
    local t = type(v)
    if (t == "number" or t == "string" or t == "boolean") and not RUN_SKIP[k] then s.scalars[k] = v end
  end
  for _, k in ipairs(RUN_TABLES) do if R[k] ~= nil then s.tables[k] = Plain(R[k], 0) end end
  for _, e in ipairs(R.ents) do
    if e.boss and not e.dead and e.boss ~= "final" then s.bosses[#s.bosses + 1] = e.boss end
  end
  return s
end
function S.LoadRun(s, P)
  if type(s) ~= "table" or s.v ~= 1 or not S.HEROES[s.heroKind] then return nil end
  local R = S.NewRun(s.heroKind, s.seed, s.gearItems, P, s.tier)
  R.event = nil   -- a resumed run doesn't roll again, and a live event is gone
  for k, v in pairs(s.scalars or {}) do
    if not RUN_SKIP[k] and type(R[k]) ~= "table" and type(R[k]) ~= "function" then R[k] = v end
  end
  for _, k in ipairs(RUN_TABLES) do if type((s.tables or {})[k]) == "table" then R[k] = s.tables[k] end end
  S.Recalc(R)
  R.hero.hp = min(R.hero.maxhp, max(1, s.hp or R.hero.maxhp))
  for _, b in ipairs(s.bosses or {}) do if b ~= "final" and type(S.BOSS[b]) == "table" then S.SpawnBoss(R, b) end end
  if R.round and S.RoundResume then S.RoundResume(R) end
  if R.pending and R.pending[1] then R.paused = true end   -- a level-up choice that was waiting waits again
  return R
end

---------------------------------------------------------------------------
-- enemies
---------------------------------------------------------------------------
-- an enemy's speed: slower than the hero (80%); Veteran packs raise both, never past 95% of the hero
function S.FoeSpeed(R, base)
  local fs = (R.foeSpeed or 1) * (S.FoeSpeedArena and S.FoeSpeedArena(R) or 1)
  return min(base * fs, R.hero.speed * min(0.95, 0.8 * fs))
end

function S.Spawn(R, kind, x, y, hpMul)
  local k = S.ENEMIES[kind]
  assert(k, "unknown enemy " .. tostring(kind))
  local u = R_.units[k.unit]
  local hp = floor((u.hp or 30) * (hpMul or 1) * (R.T and R.T.hpMul or 1) + 0.5)
  local e = {x = Clamp(x), y = Clamp(y), vx = 0, vy = 0, hp = hp, maxhp = hp, kind = kind, k = k, u = u,
             dir = 4, animT = random() * 0.5, dead = false, deathT = 0, tier = k.tier,
             speed = S.FoeSpeed(R, WalkSpeed(u) * (S.TIER_SPEED[k.tier] or 1)), hitCD = 0, id = R.nextId,
             ranged = (u.range or 1) > 1, range = u.range or 1, atkLen = max(0.5, SeqLen(u, "Attack"))}
  R.nextId = R.nextId + 1
  if e.ranged then R.nRanged = (R.nRanged or 0) + 1 end
  R.ents[#R.ents + 1] = e
  if R.gs > 0 then -- make it findable before the next grid rebuild
    local c = CellOf(e.x, e.y)
    if R.gstamp[c] ~= R.gs then R.gstamp[c] = R.gs; R.ghead[c] = nil end
    e.gnext = R.ghead[c]; R.ghead[c] = e
  end
  return e
end

-- Nightmare and up: all healing is halved
function S.HealMul(R) return (R.tier or 1) >= 5 and 0.5 or 1 end

-- the only way health goes up during a run
function S.Heal(R, n)
  local h = R.hero
  if not n or n <= 0 or h.hp <= 0 or R.noHeal then return end
  if R.H.passive == "devotion" then n = n * 1.5 end   -- Uther: every heal is stronger
  n = n * (R.healMul or 1)   -- a healing spec's Mastery
  if S.ThemeHeal then n = S.ThemeHeal(R, n) end
  h.hp = min(h.maxhp, h.hp + n * S.HealMul(R))
end

-- gold found this run (what goes home): R.gold is the same number, shown in the HUD
local function AddGold(R, n)
  R.gold = R.gold + n
  R.goldFound = (R.goldFound or 0) + n
end
S.AddGold = AddGold

local function DropPickup(R, x, y, kind, value)
  local P = R.pickups
  if #P >= 300 and kind ~= "magnet" and kind ~= "chest" then -- fold into an existing gem rather than piling up more
    local p = P[random(#P)]
    if p.kind == kind then p.value = p.value + value; return end
  end
  P[#P + 1] = {x = x, y = y, kind = kind, value = value, fly = false}
end

S.DropPickup = function(R, x, y, kind, value) return DropPickup(R, x, y, kind, value) end
local function AddFx(R, fx)
  local F = R.fx
  if #F >= 64 then
    local old = table.remove(F, 1)
    if old.kind == "crit" then R.nCritFx = (R.nCritFx or 1) - 1 end
  end
  fx.t = 0
  F[#F + 1] = fx
  return fx
end
S.AddFx = AddFx

-- the damage meter: what each source has done this run, and over the last 10 seconds
-- (sources: "sk:<skill>", "ab:<ability>", "hero:<passive>", "item:<legendary>", "tal:<talent>", "other")
S.METER_WINDOW = 10
local function NewMeter(R)
  return {total = 0, hits = 0, crits = 0, max = 0, bt = {}, bd = {}, first = R.t, sec = floor(R.t), cur = 0}
end
-- a source's running second goes into its 10-second ring when the clock moves on
local function RollMeter(m, sec)
  local k = m.sec % S.METER_WINDOW + 1
  m.bt[k], m.bd[k] = m.sec, m.cur
  m.sec, m.cur = sec, 0
end
-- damage a second from one source over the last 10 seconds (or since it first hit, if sooner)
function S.MeterDPS(R, m)
  local sec = floor(R.t)
  if not m.sec then m.sec, m.cur = sec, 0 end
  if m.sec ~= sec then RollMeter(m, sec) end
  local sum = m.cur
  for k = 1, S.METER_WINDOW do
    local t = m.bt[k]
    if t and t ~= sec and sec - t < S.METER_WINDOW then sum = sum + m.bd[k] end
  end
  return sum / max(1, min(S.METER_WINDOW, R.t - m.first))
end

function S.Hurt(R, e, dmg, src)
  if e.dead or e.aloft then return end
  local tal = R.tal
  local crit = false
  if tal then
    if tal.execute > 0 and e.hp < e.maxhp * 0.3 then dmg = dmg * (1 + 0.08 * tal.execute) end
    if tal.slayer > 0 and (e.elite or e.boss) then dmg = dmg * (1 + 0.08 * tal.slayer) end
    if (R.crit or 0) > 0 and random() < R.crit then dmg = dmg * (R.critMul or 2); e.crit = true; crit = true end
  end
  src = src or R.src or "other"
  if S.ThemeHurt then dmg = S.ThemeHurt(R, e, dmg, src) end
  if R.spec then dmg = S.SpecHurt(R, e, dmg, src, crit) end
  if R.roster then dmg = S.RosterHurt(R, e, dmg, src) end
  if S.ArsenalHit then dmg = S.ArsenalHit(R, e, dmg) end
  -- the meter: only the health it takes counts (an overkill doesn't pad it). Kept inline: this runs every hit.
  local M = R.meter
  if not M then M = {}; R.meter = M end
  local m = M[src]
  if not m then m = NewMeter(R); M[src] = m end
  local taken = dmg < e.hp and dmg or (e.hp > 0 and e.hp or 0)
  m.total, m.hits = m.total + taken, m.hits + 1
  if R.leech and R.leech > 0 then S.Leech(R, taken) end
  if taken > m.max then m.max = taken end
  if crit then m.crits = m.crits + 1 end
  local sec = R.sec or floor(R.t)
  if m.sec ~= sec then RollMeter(m, sec) end
  m.cur = m.cur + taken
  if crit then
    -- the crit's impact: a burst and a number on the foe (the screen draws them; capped so a crowd can't flood it)
    e.critT = 0.18
    R.nCritFx = R.nCritFx or 0
    if R.nCritFx < 12 then
      R.nCritFx = R.nCritFx + 1
      AddFx(R, {kind = "crit", x = e.x, y = e.y - 0.4, life = 0.75, n = floor(dmg + 0.5), big = e.hp > 0 and dmg >= e.maxhp * 0.5})
    end
  end
  e.hp = e.hp - dmg
  e.flash = 0.12
  if S.KitHit then S.KitHit(R, e, dmg, src) end
  if e.hp <= 0 and not e.dead then
    e.dead = true
    e.ox, e.oy = nil, nil
    if e.ranged then R.nRanged = (R.nRanged or 1) - 1 end
    e.deathT = max(0.3, SeqLen(e.u, "Death"))
    e.animT = 0
    R.kills = R.kills + 1
    local C = R.counts
    if C then
      C.kills = C.kills + 1
      C.killsByKind[e.kind] = (C.killsByKind[e.kind] or 0) + 1
      if e.elite then C.elites = C.elites + 1 end
    end
    DropPickup(R, e.x, e.y, "xp", S.TIER_XP[e.tier] or 1)
    if random() < S.GOLD_DROP.chance * e.tier then DropPickup(R, e.x + 0.3, e.y, "gold", e.tier * S.GOLD_DROP.perTier) end
    if e.elite then
      DropPickup(R, e.x, e.y - 0.3, "chest", e.tier)
      if tal and tal.fortune > 0 then DropPickup(R, e.x + 0.4, e.y - 0.3, "chest", e.tier) end
    end
    if tal and tal.bloodthirst > 0 then S.Heal(R, 0.2) end
    -- Nightmare and up: one in six of the dead burst a moment later
    if (R.tier or 1) >= 5 and not e.boss and random() < 1 / 6 then
      S.Danger(R, e.x, e.y, 1.2, 1.0, 8 + floor(R.t / 60), 0, "burst")
    end
    if not R.magnetOut and R.t - (R.lastMagnet or -1e9) >= S.MAGNET_GAP and random() < S.MAGNET_CHANCE * e.tier * ((tal and tal.fortune > 0) and 2 or 1) then
      R.magnetOut = true
      DropPickup(R, e.x, e.y + 0.3, "magnet", 1)
    end
    if S.HeroKill then S.HeroKill(R, e) end
    if R.spec then S.SpecKill(R, e) end
    if R.roster then S.RosterKill(R, e) end
    if S.ArsenalKill then S.ArsenalKill(R, e) end
    if S.ThemeKill then S.ThemeKill(R, e) end
    if S.PowerKill then S.PowerKill(R, e) end
    if S.OnKill then S.OnKill(R, e) end
    if S.EventKill then S.EventKill(R, e) end
  end
end

S.IFRAMES = 0.35   -- after a hit the hero can't be hurt again for a moment, so a crowd can't land everything at once
function S.HurtHero(R, dmg, src)
  local h = R.hero
  if R.god or (h.safe or 0) > R.t then return end
  if S.HeroBlock and S.HeroBlock(R, dmg) then return end
  R.hitCount = (R.hitCount or 0) + 1
  dmg = dmg * (R.T and R.T.foeDmg or 1)   -- harder tiers hit harder
  if R.H.passive == "aspect" then dmg = dmg * 0.85 end   -- Deathwing's hide
  if S.KitHeroHurt then dmg = S.KitHeroHurt(R, dmg) end
  if R.spec then dmg = S.SpecHeroHurt(R, dmg) end
  if R.roster then dmg = S.RosterHeroHurt(R, dmg); if dmg <= 0 then return end end
  if R.versTaken and R.versTaken > 0 then dmg = dmg * (1 - R.versTaken) end
  if R.holyShield then dmg = S.ThemeShield(R, dmg) end
  h.hp = h.hp - dmg
  if src then R.hurtBy[src] = (R.hurtBy[src] or 0) + dmg; R.lastHurtBy = src end
  h.flash = 0.12
  h.safe = R.t + (R.iframes or S.IFRAMES)
end

---------------------------------------------------------------------------
-- shots: {x, y, vx, vy, dmg, radius, pierce, life, missile, splash, home, bounce, tick, foe}
---------------------------------------------------------------------------
function S.Shot(R, s)
  s.radius = s.radius or 0.3
  s.pierce = s.pierce or 0
  if not s.foe and (R.pierceBonus or 0) > 0 then s.pierce = s.pierce + R.pierceBonus end
  s.life = s.life or 2
  s.hit = s.hit or {}
  s.age = 0
  s.src = s.src or R.src
  R.shots[#R.shots + 1] = s
  return s
end

local function Explode(R, s)
  if s.onBurst then s.onBurst(R, s) end
  local r = s.splash
  ForNear(R, s.x, s.y, r + 0.4, function(e) S.Hurt(R, e, s.dmg, s.src) end)
  if S.Sfx then S.Sfx("fireball hit") end
  AddFx(R, {kind = "boom", x = s.x, y = s.y, life = 0.6, missile = s.boom or "missile-explosion", r = r})
end

local function UpdateShot(R, s, dt)
  if s.foe and R.foeTime then dt = dt * R.foeTime end
  s.age = s.age + dt
  if s.onTick and s.onTick(R, s, dt) == false then return false end
  -- (skill powers: a storm that walks with the hero, a whirl that circles him)
  if s.follow then s.x, s.y = R.hero.x + s.follow[1], R.hero.y + s.follow[2] end
  if s.orbit then
    local o = s.orbit
    o.a = o.a + o.w * dt
    s.x, s.y, s.vx, s.vy = R.hero.x + cos(o.a) * o.r, R.hero.y + sin(o.a) * o.r, 0, 0
  end
  if s.back then   -- a boomerang: out to its range, then home to the hero, hitting again on the way back
    if not s.returning and s.age >= s.back then
      s.returning, s.hit = true, {}
    end
    if s.returning then
      local h = R.hero
      local dx, dy = h.x - s.x, h.y - s.y
      local d = sqrt(dx * dx + dy * dy)
      local sp = sqrt(s.vx * s.vx + s.vy * s.vy)
      if d < 0.5 then return false end
      s.vx, s.vy = dx / d * sp, dy / d * sp
      s.life = max(s.life, 1)
    end
  end
  if s.home and not s.home.dead then
    local dx, dy = s.home.x - s.x, s.home.y - s.y
    local d = sqrt(dx * dx + dy * dy)
    if d > 0.01 then
      local sp = sqrt(s.vx * s.vx + s.vy * s.vy)
      local tx, ty = dx / d * sp, dy / d * sp
      local k = min(1, dt * (s.turn or 6))
      s.vx, s.vy = s.vx + (tx - s.vx) * k, s.vy + (ty - s.vy) * k
    end
  elseif s.home and s.home.dead then
    s.home = s.rehome and S.Nearest(R, s.x, s.y, 6, s.hit) or nil
  end
  if s.wander then
    s.wt = (s.wt or 0) - dt
    if s.wt <= 0 then
      s.wt = 0.6 + random() * 0.6
      local h = R.hero
      local a = atan2(h.y - s.y, h.x - s.x) + (random() - 0.5) * 3.2
      local d2 = (h.x - s.x) ^ 2 + (h.y - s.y) ^ 2
      if d2 < 9 then a = a + PI end -- drift away from the hero, out into the crowd
      s.vx, s.vy = cos(a) * s.speed, sin(a) * s.speed
    end
  end
  s.x, s.y = s.x + s.vx * dt, s.y + s.vy * dt
  s.life = s.life - dt
  if s.wallBounce and s.wallBounce > 0 and (s.x < 0 or s.y < 0 or s.x > S.ARENA or s.y > S.ARENA) then
    s.wallBounce = s.wallBounce - 1   -- off the wall and back in
    if s.x < 0 or s.x > S.ARENA then s.vx = -s.vx; s.x = max(0, min(S.ARENA, s.x)) end
    if s.y < 0 or s.y > S.ARENA then s.vy = -s.vy; s.y = max(0, min(S.ARENA, s.y)) end
  end
  if s.x < 0 or s.y < 0 or s.x > S.ARENA or s.y > S.ARENA then s.life = 0 end
  if s.life <= 0 then
    if s.splash and s.burstOnEnd then Explode(R, s) end
    if s.onEnd then s.onEnd(R, s) end
    return false
  end
  if s.foe then
    local h = R.hero
    local dx, dy = h.x - s.x, h.y - s.y
    if dx * dx + dy * dy < (s.radius + 0.35) ^ 2 then
      R.attacker = s.fromEnt
      S.HurtHero(R, s.heroDmg or max(1, floor(WCDamage(s.basic, s.pierceDmg, h.armor) * 0.6 + 0.5)), s.from)
      R.attacker = nil
      return false
    end
    return true
  end
  local alive = true
  if s.tick then -- area that hurts everything inside every `tick` seconds
    local now = R.t
    ForNear(R, s.x, s.y, s.radius + 0.35, function(e)
      local nt = s.hit[e]
      if not nt or now >= nt then s.hit[e] = now + s.tick; S.Hurt(R, e, s.dmg, s.src) end
    end)
    return true
  end
  ForNear(R, s.x, s.y, s.radius + 0.35, function(e)
    if s.hit[e] then return end
    if s.splash then Explode(R, s); alive = false; return true end
    s.hit[e] = true
    S.Hurt(R, e, S.ShotDamage(R, s, e), s.src)
    if s.onHit then s.onHit(R, s, e) end
    if s.bounce and s.bounce > 0 then
      s.bounce = s.bounce - 1
      if s.ricochet then s.dmg = s.dmg * 1.15 end
      local n = S.Nearest(R, s.x, s.y, 5, s.hit)
      if n then
        local dx, dy = n.x - s.x, n.y - s.y
        local d = max(0.01, sqrt(dx * dx + dy * dy))
        local sp = sqrt(s.vx * s.vx + s.vy * s.vy)
        s.vx, s.vy = dx / d * sp, dy / d * sp
        s.life = max(s.life, d / sp + 0.2)
        return true
      end
    end
    if s.pierce > 0 then s.pierce = s.pierce - 1; return end
    alive = false
    return true
  end)
  return alive
end

-- what a shot does to one foe (the archer's arrows hit harder from far away)
function S.ShotDamage(R, s, e)
  local d = s.dmg
  if s.kind == "arrow" and R.H.passive == "eagleeye" then
    local h = R.hero
    d = d * (1 + 0.03 * sqrt((e.x - h.x) ^ 2 + (e.y - h.y) ^ 2))
  end
  return d
end

-- push a foe away from (x, y) by dist tiles
function S.Knock(R, e, x, y, dist)
  local dx, dy = e.x - x, e.y - y
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then dx, dy, d = 1, 0, 1 end
  e.x, e.y = Clamp(e.x + dx / d * dist), Clamp(e.y + dy / d * dist)
  e.ox, e.oy = e.x, e.y
end

-- fire a shot from the hero toward (tx, ty)
function S.ShootAt(R, tx, ty, speed, s)
  local h = R.hero
  if R.mspeed and R.mspeed > 0 and R.src and R.src:sub(1, 3) == "sk:" then speed = speed * (1 + R.mspeed) end
  local dx, dy = tx - h.x, ty - h.y
  local d = max(0.01, sqrt(dx * dx + dy * dy))
  s.x, s.y = h.x, h.y
  s.vx, s.vy = dx / d * speed, dy / d * speed
  return S.Shot(R, s)
end

---------------------------------------------------------------------------
-- marked blasts: a circle fills on the ground, then it goes off
---------------------------------------------------------------------------
function S.Danger(R, x, y, r, delay, heroDmg, foeDmg, kind)
  if R.roster and (heroDmg or 0) > 0 and S.RosterWarn then delay = S.RosterWarn(R, delay) end
  local d = {x = Clamp(x), y = Clamp(y), r = r, t = 0, delay = delay, heroDmg = heroDmg or 0, foeDmg = foeDmg or 0, kind = kind, src = R.src or ("env:" .. (kind or "blast"))}
  R.dangers[#R.dangers + 1] = d
  return d
end

local function Blast(R, d)
  local h = R.hero
  local dx, dy = h.x - d.x, h.y - d.y
  if d.heroDmg > 0 and dx * dx + dy * dy < (d.r + 0.25) ^ 2 then S.HurtHero(R, d.heroDmg * (1 - 0.06 * (R.tal and R.tal.ward or 0)) * (1 - (R.avoid or 0)), d.kind) end
  if d.foeDmg > 0 then ForNear(R, d.x, d.y, d.r + 0.3, function(e) S.Hurt(R, e, d.foeDmg, d.src) end) end
  if d.chain then   -- (Chain Glyphs: a bursting rune sets off its neighbours)
    for _, o in ipairs(R.dangers) do
      if o ~= d and o.chain and o.t < o.delay and (o.x - d.x) ^ 2 + (o.y - d.y) ^ 2 <= 2.25 then
        o.t, o.r, o.foeDmg = o.delay, o.r * 1.3, o.foeDmg * 1.2
      end
    end
  end
  AddFx(R, {kind = "boom", x = d.x, y = d.y, life = 0.6, missile = "missile-explosion", r = d.r})
  if d.r > 1.3 then
    AddFx(R, {kind = "boom", x = d.x + d.r * 0.45, y = d.y - d.r * 0.3, life = 0.6, missile = "missile-explosion"})
    AddFx(R, {kind = "boom", x = d.x - d.r * 0.45, y = d.y + d.r * 0.3, life = 0.6, missile = "missile-explosion"})
  end
  if S.Sfx then S.Sfx("explosion") end
end

local function UpdateDangers(R, dt)
  if R.foeTime then dt = dt * R.foeTime end
  local D = R.dangers
  local i = 1
  while i <= #D do
    local d = D[i]
    d.t = d.t + dt
    if d.t >= d.delay then
      table.remove(D, i)
      Blast(R, d)
    else
      i = i + 1
    end
  end
end

-- a catapult barrage around the hero, in one of three patterns
function S.Barrage(R, pattern)
  local h = R.hero
  local minute = floor(R.t / 60)
  local w = S.WAVES[min(#S.WAVES, minute + 1)]
  local hd, fd = 10 + floor(1.5 * minute), floor(50 * w.hpMul)
  pattern = pattern or ({"ring", "sweep", "rain"})[random(3)]
  if pattern == "ring" then
    -- a ring closes on you, then the middle goes: slip out through a gap, or dash
    for k = 0, 9 do
      local a = k / 10 * 2 * PI
      S.Danger(R, h.x + cos(a) * 3.2, h.y + sin(a) * 3.2, 1.1, 1.6, hd, fd, "catapult")
    end
    S.Danger(R, h.x, h.y, 1.6, 2.4, hd, fd, "catapult")
  elseif pattern == "sweep" then
    -- rows of blasts march across the field toward and past you
    local a = random(0, 3) * PI / 2
    local fx, fy = cos(a), sin(a)          -- marching direction
    local px, py = -fy, fx                 -- along a row
    for row = 0, 7 do
      for k = -3, 3 do
        local along = -6 + row * 1.7
        S.Danger(R, h.x + fx * along + px * k * 1.6, h.y + fy * along + py * k * 1.6, 1.0, 1.2 + row * 0.3, hd, fd, "catapult")
      end
    end
  else
    -- scattered blasts, some aimed where you'll be
    for k = 1, 14 do
      local a, r = random() * 2 * PI, 0.5 + random() * 4.5
      S.Danger(R, h.x + cos(a) * r, h.y + sin(a) * r, 1.2, 1.0 + k * 0.15, hd, fd, "catapult")
    end
    for k = 1, 3 do
      S.Danger(R, h.x + h.vx * k * 0.5, h.y + h.vy * k * 0.5, 1.3, 1.2 + k * 0.6, hd, fd, "catapult")
    end
  end
  if S.Sfx then S.Sfx("catapult-ballista attack") end
  if S.OnBarrage then S.OnBarrage(R, pattern) end
end

-- dash toward (dx, dy), or the way the hero faces
local DIRV = {[0] = {0, -1}, {0.7071, -0.7071}, {1, 0}, {0.7071, 0.7071}, {0, 1}, {-0.7071, 0.7071}, {-1, 0}, {-0.7071, -0.7071}}
-- move the hero dist tiles toward (dx, dy) over time seconds, untouchable for safe seconds;
-- onStep(R) runs every step of the move and onEnd(R) when it lands
function S.DashMove(R, dx, dy, dist, time, safe, onStep, onEnd)
  local h = R.hero
  dx, dy = dx or 0, dy or 0
  local d = sqrt(dx * dx + dy * dy)
  if d < 0.01 then dx, dy = DIRV[h.dir or 4][1], DIRV[h.dir or 4][2]; d = 1 end
  if S.ArsenalDash then S.ArsenalDash(R, h.x, h.y) end   -- a Demolition Charge stays where the dash began
  local v = dist / time
  h.dashT, h.dvx, h.dvy = time, dx / d * v, dy / d * v
  h.dashStep, h.dashEnd, h.dashSrc = onStep, onEnd, R.src
  h.dir = Facing(dx, dy, h.dir)
  h.safe = max(h.safe or 0, R.t + (safe or time))
  R.moveTarget = nil
  if S.OnDash then S.OnDash(R) end
  return true
end

function S.Dash(R, dx, dy)
  if R.over or R.paused or (R.dashCD or 0) > 0 then return false end
  local legs = R.H.passive == "sealegs"   -- Daelin: further and sooner
  R.dashCD = S.DASH.cd * (1 - 0.08 * (R.tal and R.tal.escape or 0)) * (R.dashMul or 1) * (legs and 0.7 or 1)
  local step
  local cut = R.spec and R.spec.fx.dash
  if cut and cut > 0 then   -- the dash fork: cut through what you pass
    local hit = {}
    step = function(R2)
      local h = R2.hero
      local d = 15 * cut * R2.dmgMul
      S.ForNear(R2, h.x, h.y, 1.0, function(e) if not hit[e] then hit[e] = true; S.Hurt(R2, e, d, "spec:dash") end end)
    end
  end
  return S.DashMove(R, dx, dy, S.DASH.dist * (legs and 1.5 or 1), S.DASH.time * (legs and 1.2 or 1), S.DASH.safe, step)
end

---------------------------------------------------------------------------
-- XP, level-ups, choices
---------------------------------------------------------------------------
local function OwnedCount(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local function MakeOffer(R)
  local cands = {}
  local ban = R.banished or {}
  local nsk, npa = OwnedCount(R.skills), OwnedCount(R.passives)
  for _, id in ipairs(S.SKILL_ORDER) do
    local lv = R.skills[id]
    local sk = S.SKILLS[id]
    local allowed = (R.evolvedFrom and R.evolvedFrom[id]) and false or lv or (sk.signature and sk.signature == R.heroKind) or
      (not sk.signature and (not R.profile or not S.Unlocked or S.Unlocked(R.profile, "skill:" .. id)))
    if not allowed then
    elseif lv then
      if lv < S.SKILLS[id].max then cands[#cands + 1] = {type = "skill", id = id, level = lv + 1} end
    elseif nsk < S.MAXOWNED then
      cands[#cands + 1] = {type = "skill", id = id, level = 1}
    end
  end
  -- an evolution's next rank
  for id, lv in pairs(R.skills) do
    local sk = S.SKILLS[id]
    if sk and sk.evolved and lv < sk.max and not ban["skill" .. id] then cands[#cands + 1] = {type = "skill", id = id, level = lv + 1} end
  end
  for _, id in ipairs(S.PASSIVE_ORDER) do
    local lv = R.passives[id]
    if lv then
      if lv < S.PASSIVES[id].max then cands[#cands + 1] = {type = "passive", id = id, level = lv + 1} end
    elseif npa < S.MAXOWNED then
      cands[#cands + 1] = {type = "passive", id = id, level = 1}
    end
  end
  for i = #cands, 1, -1 do
    local c = cands[i]
    if ban[c.type .. (c.id or "")] then table.remove(cands, i) end
  end
  local offer = {}
  local evo = S.EvolutionOffers and S.EvolutionOffers(R) or {}
  if evo[1] then offer[1] = evo[random(#evo)] end   -- a ready evolution is always on offer
  -- cards of the schools you hold weigh more (Themes.lua); the last card is always a fair draw
  while #offer < 3 and #cands > 0 do
    local pick = random(#cands)
    if #offer < 2 and S.OfferWeight then
      local tot = 0
      for _, c in ipairs(cands) do tot = tot + S.OfferWeight(R, c) end
      local x = random() * tot
      for i, c in ipairs(cands) do
        x = x - S.OfferWeight(R, c)
        if x <= 0 then pick = i break end
      end
    end
    offer[#offer + 1] = table.remove(cands, pick)
  end
  if #offer < 3 then offer[#offer + 1] = {type = "gold", level = 25} end
  if #offer < 3 then offer[#offer + 1] = R.noHeal and {type = "gold", level = 30} or {type = "heal", level = 30} end
  return offer
end
S.MakeOffer = MakeOffer

function S.GainXP(R, n)
  R.xp = R.xp + n * (R.xpMul or 1)
  while R.xp >= S.XPNEED(R.level) do
    R.xp = R.xp - S.XPNEED(R.level)
    R.level = R.level + 1
    if R.tal and R.tal.tactician > 0 and (R.rerolls or 0) < 3 then R.rerolls = R.rerolls + 1 end   -- Tactician
    R.pending[#R.pending + 1] = MakeOffer(R)
    if S.HeroLevel then S.HeroLevel(R) end
    if S.OnLevel then S.OnLevel(R) end
  end
  R.paused = #R.pending > 0 or R.menuPaused or nil
end

-- an offer made earlier may be stale (e.g. the same skill picked twice in a row from queued offers)
local function Apply(R, ch)
  if ch.type == "skill" then
    local lv = R.skills[ch.id]
    if not lv and OwnedCount(R.skills) >= S.MAXOWNED then AddGold(R, 25); return end
    R.skills[ch.id] = min(S.SKILLS[ch.id].max, (lv or 0) + 1)
    if (lv or 0) >= S.SKILLS[ch.id].max then AddGold(R, 25) end
  elseif ch.type == "passive" then
    local lv = R.passives[ch.id]
    if not lv and OwnedCount(R.passives) >= S.MAXOWNED then AddGold(R, 25); return end
    if (lv or 0) >= S.PASSIVES[ch.id].max then AddGold(R, 25); return end
    R.passives[ch.id] = (lv or 0) + 1
    S.Recalc(R)
  elseif ch.type == "evolve" then
    R.skills[ch.from] = nil
    R.skills[ch.id] = 1
    R.cds[ch.id] = 0
    R.evolvedFrom[ch.from] = true
    if S.Sfx then S.Sfx("holy vision") end
  elseif ch.type == "gold" then
    AddGold(R, ch.level)
  elseif ch.type == "heal" then
    S.Heal(R, ch.level)
  end
end

function S.Choose(R, i)
  local offer = R.pending[1]
  if not offer then return end
  local ch = offer[i]
  if not ch then return end
  table.remove(R.pending, 1)
  Apply(R, ch)
  -- re-roll the next queued offer so it reflects what was just taken
  if R.pending[1] then R.pending[1] = MakeOffer(R) end
  R.paused = #R.pending > 0 or R.menuPaused or nil
  if S.OnChoose then S.OnChoose(R, ch) end
end

-- talents: a reroll replaces the whole offer; a banish removes a choice for the rest of the run
function S.Reroll(R)
  if (R.rerolls or 0) <= 0 or not R.pending[1] then return false end
  R.rerolls = R.rerolls - 1
  R.pending[1] = MakeOffer(R)
  return true
end

function S.Banish(R, i)
  local offer = R.pending[1]
  local ch = offer and offer[i]
  if (R.banishes or 0) <= 0 or not ch or (ch.type ~= "skill" and ch.type ~= "passive") then return false end
  R.banishes = R.banishes - 1
  R.banished[ch.type .. (ch.id or "")] = true
  R.pending[1] = MakeOffer(R)
  return true
end

function S.SetMenuPause(R, on)
  R.menuPaused = on or nil
  R.paused = #R.pending > 0 or R.menuPaused or nil
end

---------------------------------------------------------------------------
-- the step
---------------------------------------------------------------------------
local function SpawnWave(R, dt)
  if R.phase and R.phase ~= "horde" then return end   -- no horde during a boss or a camp
  local pace = R.pace or R.t
  local w = S.WAVES[min(#S.WAVES, floor(pace / 60) + 1)]
  -- Doom's overtime: the last wave, 40% stronger and denser every minute past 15:00 (never with rounds)
  local grow = (not R.round and pace > S.RUNTIME) and 1.4 ^ floor((pace - S.RUNTIME) / 60 + 1) or 1
  -- rounds: each round's horde is tougher and thicker than the last (the hero comes back stronger from every camp)
  local roundUp = R.round and (R.tier or 1) >= 2 and (R.round - 1) or 0
  grow = grow * (1 + S.ROUND_HORDE_HP * roundUp)
  R.spawnAcc = R.spawnAcc + w.perSecond * grow * (R.T and R.T.spawnMul or 1) * (1 + S.ROUND_HORDE_RATE * roundUp) / (1 + S.ROUND_HORDE_HP * roundUp) * (R.round and S.ROUND_SPAWN[R.tier or 1] or 1) * dt
  local h = R.hero
  local foes = R.H.foes
  while R.spawnAcc >= 1 do
    R.spawnAcc = R.spawnAcc - 1
    if #R.ents >= S.CAP then R.spawnAcc = 0; break end
    local kind = foes[w.kinds[random(#w.kinds)]]
    -- ranged foes harass; only a few at a time (3 + 1 per minute), the rest of the wave walks in
    if S.ENEMIES[kind] and (R_.units[S.ENEMIES[kind].unit].range or 1) > 1 and (R.nRanged or 0) >= 3 + floor((R.pace or R.t) / 60) + (R.arena == "zuldare" and 3 or 0) then
      kind = foes[2]
    end
    local x, y
    for _ = 1, 6 do
      local a = R.spawnSide and (R.spawnSide + (random() - 0.5) * 1.2) or random() * 2 * PI
      x, y = Clamp(h.x + cos(a) * S.RING), Clamp(h.y + sin(a) * S.RING)
      if (x - h.x) ^ 2 + (y - h.y) ^ 2 > 64 then break end
    end
    S.Spawn(R, kind, x, y, w.hpMul * grow)
  end
end

local SEP, SEP2 = 0.8, 0.64
local function MoveEnemies(R, dt)
  if R.foeTime then dt = dt * R.foeTime end
  local h = R.hero
  local hx, hy = h.x, h.y
  local ents = R.ents
  local touchR2 = 0.75 * 0.75
  for i = 1, #ents do
    local e = ents[i]
    local dx, dy = hx - e.x, hy - e.y
    local d2 = dx * dx + dy * dy
    local d = sqrt(d2)
    local mvx, mvy = 0, 0
    -- brutes wind up a slam: they stop, a circle fills, then it lands
    if e.slamCD then e.slamCD = e.slamCD - dt end
    local charging = false
    local stunned = e.stun and e.stun > 0
    if stunned then e.stun = e.stun - dt; charging = true end   -- a stunned foe does nothing
    if stunned or e.harmless then
    elseif e.charge then
      e.charge = e.charge - dt
      charging = true
      if e.charge <= 0 then e.charge = nil; e.atkT = 0 end
    elseif e.boss and not e.roundBoss and d < S.BOSS.slamRange and (e.slamCD or 0) <= 0 then
      e.charge, e.slamCD = S.BOSS.slamDelay, S.BOSS.slamCD
      S.Danger(R, e.x + dx * 0.5, e.y + dy * 0.5, S.BOSS.slamRadius, S.BOSS.slamDelay, 25 + 2 * floor(R.t / 60), 0, e.kind)
      charging = true
    elseif e.tier == 3 and not e.ranged and d < S.SLAM.range and (e.slamCD or 0) <= 0 then
      e.charge, e.slamCD = S.SLAM.delay, S.SLAM.cd + random() * 2
      local reach = min(d, 1.2) / max(d, 0.001)
      S.Danger(R, e.x + dx * reach, e.y + dy * reach, S.SLAM.radius, S.SLAM.delay,
               floor(WCDamage(e.u.dmg, e.u.pierce, h.armor) * 2.5), 0, e.kind)
      charging = true
    end
    local held = S.KitHold and S.KitHold(R, e, dt)
    if held then charging = true end
    if e.scatter or e.act then charging = true end
    if d > 0.001 and not charging then
      local want = true
      if e.ranged and d < e.range - 0.5 then want = false end
      if d2 < touchR2 then want = false end
      if want then
        local sp = e.speed
        if R.slowR and d < R.slowR then sp = sp * R.slowMul end   -- the Slow aura
        if e.chillT and e.chillT > 0 then sp = sp * S.ThemeSpeed(R, e) end   -- (a Frost chill)
        mvx, mvy = dx / d * sp, dy / d * sp
      end
    end
    if S.KitSteer and not held then mvx, mvy = S.KitSteer(R, e, mvx, mvy, dx, dy, d, dt) end
    if e.scatter and d > 0.001 then mvx, mvy = -dx / d * e.speed * 1.6, -dy / d * e.speed * 1.6 end   -- off the field
    e.dir = Facing(dx, dy, e.dir)
    -- separation from neighbours
    local px, py = 0, 0
    local ex, ey = e.x, e.y
    ForNear(R, ex, ey, SEP, function(o, ox, oy, od2)
      if o ~= e and od2 < SEP2 then
        if od2 < 1e-6 then ox, oy, od2 = (e.id % 7 - 3) * 0.01 + 0.005, (e.id % 5 - 2) * 0.01, 1e-4 end
        local od = sqrt(od2)
        local push = (SEP - od) / od
        px, py = px - ox * push, py - oy * push
      end
    end)
    if held or e.flies then px, py = 0, 0 end
    e.moving = (mvx ~= 0 or mvy ~= 0)
    e.vx, e.vy = mvx, mvy
    e.x = Clamp(ex + mvx * dt + px * 0.5)
    e.y = Clamp(ey + mvy * dt + py * 0.5)
    if S.KitAfterMove and not held then S.KitAfterMove(R, e, ex, ey) end
    -- don't stand inside the hero
    local qx, qy = e.x - hx, e.y - hy
    local q2 = qx * qx + qy * qy
    if q2 < 0.36 and q2 > 1e-6 then
      local q = sqrt(q2)
      e.x, e.y = Clamp(hx + qx / q * 0.6), Clamp(hy + qy / q * 0.6)
    end
    if e.moving then e.animT = e.animT + dt end
    if e.flash then e.flash = e.flash - dt; if e.flash <= 0 then e.flash = nil end end
    if e.critT then e.critT = e.critT - dt; if e.critT <= 0 then e.critT = nil end end
    -- attacks: contact for melee, missiles for ranged
    e.hitCD = e.hitCD - dt
    if e.atkT then e.atkT = e.atkT + dt; if e.atkT > e.atkLen then e.atkT = nil end end
    if e.hitCD <= 0 and not charging and not e.harmless and not (S.KitCalm and S.KitCalm(R, e)) then   -- critters never attack
      if d2 < 1.0 and not e.ranged then
        e.hitCD = max(1.0, e.atkLen)
        e.atkT = 0
        local before = h.hp
        R.attacker = e
        S.HurtHero(R, WCDamage(e.u.dmg, e.u.pierce, h.armor), e.kind)
        R.attacker = nil
        if R.tal and R.tal.thorns > 0 and h.hp < before then S.Hurt(R, e, 6 * R.tal.thorns, "tal:thorns") end
      elseif e.ranged and d < e.range + 0.5 then
        e.hitCD = max(2.6, e.atkLen) + random() * 1.0   -- ranged foes harass; they don't out-damage the crowd
        e.atkT = 0
        local sp = 5   -- slow enough to sidestep
        S.Shot(R, {x = e.x, y = e.y, vx = dx / d * sp, vy = dy / d * sp, foe = true, life = e.range / sp + 0.4,
                   basic = e.u.dmg, pierceDmg = e.u.pierce, missile = e.u.missile, radius = 0.25, from = e.kind, fromEnt = e})
      end
    end
  end
end

local function MoveHero(R, dt)
  local h = R.hero
  R.dashCD = max(0, (R.dashCD or 0) - dt)
  local T = R.trail
  for i = #T, 1, -1 do T[i].age = T[i].age + dt; if T[i].age > 0.3 then table.remove(T, i) end end
  if h.dashT and h.dashT > 0 then
    h.dashT = h.dashT - dt
    T[#T + 1] = {x = h.x, y = h.y, dir = h.dir, age = 0}
    h.vx, h.vy = h.dvx, h.dvy
    h.x, h.y = Clamp(h.x + h.dvx * dt), Clamp(h.y + h.dvy * dt)
    h.animT = h.animT + dt
    h.moving = true
    R.src = h.dashSrc
    if h.dashStep then h.dashStep(R) end
    if h.dashT <= 1e-6 then   -- (0.35 s in 0.05 s steps leaves a rounding crumb)
      h.dashT = nil
      local e = h.dashEnd
      h.dashStep, h.dashEnd = nil, nil
      if e then e(R) end
      h.dashSrc = nil
    end
    R.src = nil
    if R.regen > 0 then S.Heal(R, R.regen * dt) end
    return
  end
  local mx, my = R.move.x or 0, R.move.y or 0
  local m = sqrt(mx * mx + my * my)
  local sp = h.speed * R.speedMul
  local tg = R.moveTarget
  if m > 0.001 then
    R.moveTarget = nil   -- the keys take over from a click
  elseif tg then
    -- click to move: walk to the spot, stopping on it
    local dx, dy = tg.x - h.x, tg.y - h.y
    local d = sqrt(dx * dx + dy * dy)
    if d < 0.1 then R.moveTarget = nil
    else
      mx, my, m = dx, dy, d
      if d < sp * dt then sp = d / dt end
    end
  end
  if m > 0.001 then
    h.vx, h.vy = mx / m * sp, my / m * sp
    h.x, h.y = Clamp(h.x + h.vx * dt), Clamp(h.y + h.vy * dt)
    h.dir = Facing(mx, my, h.dir)
    h.animT = h.animT + dt
    h.moving = true
  else
    h.vx, h.vy, h.moving = 0, 0, false
  end
  if h.atkT then h.atkT = h.atkT + dt; if h.atkT > max(0.3, SeqLen(h.u, "Attack")) then h.atkT = nil end end
  if h.flash then h.flash = h.flash - dt; if h.flash <= 0 then h.flash = nil end end
  if R.regen > 0 then S.Heal(R, R.regen * dt) end
end

-- an elite's chest: one item, rarer as the run goes on, and some gold
function S.OpenChest(R, tier)
  local I = S.ITEMS
  local r = I.ChestRarity(floor(R.t / 60), random, R.tier)
  -- Treasure Hunter: a chance at one rarity higher (Legendary only where chests can drop it)
  if R.tal and R.tal.treasure > 0 and random() < 0.08 * R.tal.treasure then r = min(r + 1, (R.tier or 1) >= 3 and 5 or 4) end
  local it = I.Roll(nil, r, random, R.profile, I.ItemLevel(R.tier, r, R.round or 0))
  R.found[#R.found + 1] = it
  AddGold(R, floor(S.ELITE.chestGold * (tier or 1) * (R.goldMul or 1) + 0.5))
  if S.Sfx then S.Sfx("statsthump") end
  if S.OnChest then S.OnChest(R, it) end
  return it
end

local function Toughest(R)
  local w = S.WAVES[min(#S.WAVES, floor((R.pace or R.t) / 60) + 1)]
  local foes, best, bt = R.H.foes, nil, -1
  for _, slot in ipairs(w.kinds) do
    local k = foes[slot]
    local t = S.ENEMIES[k].tier
    if t > bt then best, bt = k, t end
  end
  return best, w
end

-- a boss: "mini" (Warlord and up, every 3 minutes) or "final" (Doom, at 15:00)
S.BOSS = {mini = {hp = 4, size = 1.5}, final = {hp = 45, size = 2.0},
          slamRange = 3, slamRadius = 2.2, slamDelay = 1.2, slamCD = 5, barrageGap = 15}
function S.SpawnBoss(R, kind)
  local best, w = Toughest(R)
  local B = S.BOSS[kind]
  local h = R.hero
  local a = random() * 2 * PI
  local e = S.Spawn(R, best, h.x + cos(a) * S.RING, h.y + sin(a) * S.RING, (w.hpMul or 1) * S.ELITE.hpMul * B.hp)
  e.elite, e.boss, e.size, e.slamCD = true, kind, B.size, 2
  if kind == "final" then R.finalBoss, R.nextBossBarrage = e, R.t + S.BOSS.barrageGap end
  if S.OnBoss then S.OnBoss(R, e) end
  return e
end

-- an elite: the current wave's toughest kind, much tougher, from the spawn ring
function S.SpawnElite(R)
  local best, w = Toughest(R)
  local h = R.hero
  local a = random() * 2 * PI
  local first
  -- Veteran and up: a pack of three, and every pack makes the horde a little faster
  for i = 1, (R.tier or 1) >= 2 and 3 or 1 do
    local ai = a + (i - 1) * 2 * PI / 3
    local e = S.Spawn(R, best, h.x + cos(ai) * S.RING, h.y + sin(ai) * S.RING, (w.hpMul or 1) * S.ELITE.hpMul)
    e.elite = true
    first = first or e
  end
  if (R.tier or 1) >= 2 then
    R.foeSpeed = (R.foeSpeed or 1) + 0.04
    for _, e in ipairs(R.ents) do
      e.speed = S.FoeSpeed(R, WalkSpeed(e.u) * (S.TIER_SPEED[e.tier] or 1))
    end
  end
  return first
end

-- the magnet: everything on the field flies to the hero
function S.Vacuum(R)
  R.magnetOut, R.lastMagnet = nil, R.t
  for _, p in ipairs(R.pickups) do p.fly, p.fast = true, true end
  if S.Sfx then S.Sfx("holy vision") end
  if S.OnVacuum then S.OnVacuum(R) end
end

local function UpdatePickups(R, dt)
  local h = R.hero
  local P = R.pickups
  local mag2 = R.magnet * R.magnet
  local i = 1
  while i <= #P do
    local p = P[i]
    local dx, dy = h.x - p.x, h.y - p.y
    local d2 = dx * dx + dy * dy
    if d2 < mag2 then p.fly = true end
    local taken = false
    if p.fly then
      local d = sqrt(d2)
      if d < 0.4 then
        taken = true
      else
        local sp = (p.fast and 20 or 9) * dt
        p.x, p.y = p.x + dx / d * min(d, sp), p.y + dy / d * min(d, sp)
      end
    end
    if taken then
      P[i] = P[#P]; P[#P] = nil
      if p.kind == "xp" then S.GainXP(R, p.value)
      elseif p.kind == "magnet" then S.Vacuum(R)
      elseif p.kind == "chest" then S.OpenChest(R, p.value)
      elseif p.kind == "blood" then S.Heal(R, p.value)
      else AddGold(R, floor(p.value * (R.goldMul or 1) + 0.5)) end
    else
      i = i + 1
    end
  end
end

local function UpdateCorpses(R, dt)
  local ents, C = R.ents, R.corpses
  local i = 1
  while i <= #ents do
    local e = ents[i]
    if e.dead then ents[i] = ents[#ents]; ents[#ents] = nil; C[#C + 1] = e else i = i + 1 end
  end
  i = 1
  while i <= #C do
    local e = C[i]
    e.animT = e.animT + dt
    if e.animT >= e.deathT then C[i] = C[#C]; C[#C] = nil else i = i + 1 end
  end
  if #C > 120 then table.remove(C, 1) end
end

local function UpdateSkills(R, dt)
  local cds = R.cds
  for id, lv in pairs(R.skills) do
    local sk = S.SKILLS[id]
    if sk.fire then
      cds[id] = (cds[id] or 0) - dt
      if cds[id] <= 0 then
        R.src = "sk:" .. id
        local am = R.areaMul
        if S.FormArea then R.areaMul = S.FormArea(R, id) end
        local ok = sk.fire(R, lv)
        R.areaMul = am
        R.src = nil
        cds[id] = ok == false and 0.2 or sk.cd(lv) * R.cdMul * ((sk.spell and R.H.passive == "twoheads") and 0.8 or 1) * (S.SetCd and S.SetCd(R, id) or 1)
        if R.roster and ok ~= false then S.RosterCast(R, id, lv) end
        if R.spec and ok ~= false then
          if id == R.H.skill then cds[id] = cds[id] * (R.skillCdMul or 1) end
          S.SpecCast(R, id, lv)
        end
      end
    end
  end
end

-- Champion and up: cursed ground. A patch every 20 s from 1:00, near the hero; it fades in
-- for 1.5 s, then drains health while stood in (a slow drain: i-frames don't stop it, a dash does)
S.ZONE = {start = 60, gap = 20, r = 2, life = 12, fade = 1.5, near = 6}
local function UpdateZones(R, dt)
  local Z = R.zones
  if ((R.tier or 1) >= 3 or R.arena == "steppes") and R.t >= (R.nextZone or S.ZONE.start) and (not R.phase or R.phase == "horde") then
    R.nextZone = (R.nextZone or S.ZONE.start) + S.ZONE.gap
    local h = R.hero
    local a, d = random() * 2 * PI, random() * S.ZONE.near
    Z[#Z + 1] = {x = Clamp(h.x + cos(a) * d), y = Clamp(h.y + sin(a) * d), r = S.ZONE.r, t = 0, life = S.ZONE.life,
                 dps = 4 + 0.5 * floor(R.t / 60)}
  end
  local h = R.hero
  local i = 1
  while i <= #Z do
    local z = Z[i]
    z.t = z.t + dt
    if z.t >= z.life then
      table.remove(Z, i)
    else
      local flier = R.H.passive == "skyrider" or R.H.passive == "aspect"   -- fliers pass over cursed ground
      if z.t >= S.ZONE.fade and not R.god and not flier and (h.safe or 0) <= R.t and h.hp > 0 then
        local dx, dy = h.x - z.x, h.y - z.y
        if dx * dx + dy * dy < z.r * z.r then h.hp = max(0, h.hp - z.dps * (1 - 0.06 * (R.tal and R.tal.ward or 0)) * (1 - (R.avoid or 0)) * dt) end
      end
      i = i + 1
    end
  end
end

local function Step(R, dt)
  -- where everything was at the start of the step: the view blends toward the new spot
  local h = R.hero
  h.ox, h.oy = h.x, h.y
  for i = 1, #R.ents do local e = R.ents[i]; e.ox, e.oy = e.x, e.y end
  for i = 1, #R.shots do local s = R.shots[i]; s.ox, s.oy = s.x, s.y end
  R.t = R.t + dt
  R.sec = floor(R.t)   -- the damage meter's clock
  local horde = not R.phase or R.phase == "horde"
  if horde and R.t >= (R.nextElite or 1e9) then
    R.nextElite = R.nextElite + (S.EliteGap and S.EliteGap(R) or S.ELITE.gap)
    S.SpawnElite(R)
  end
  if not R.round and (R.tier or 1) >= 4 and R.t >= (R.nextBoss or 180) and (R.nextBoss or 180) <= 720 then
    R.nextBoss = (R.nextBoss or 180) + 180
    S.SpawnBoss(R, "mini")
  end
  if not R.round and (R.tier or 1) >= 6 and R.t >= S.RUNTIME and not R.finalBoss then S.SpawnBoss(R, "final") end
  if R.finalBoss and not R.finalBoss.dead and R.t >= R.nextBossBarrage then
    R.nextBossBarrage = R.t + S.BOSS.barrageGap
    S.Barrage(R)
  end
  if horde and R.t >= R.nextBarrage then
    local lo, hi = S.BARRAGE.gapMin, S.BARRAGE.gapMax
    if (R.tier or 1) >= 3 then lo, hi = 22, 30 end   -- Champion and up: catapults fire more often
    local bm = S.Arena and S.Arena(R).barrage   -- (Dun Algaz: catapult nests)
    if bm then lo, hi = lo * bm, hi * bm end
    R.nextBarrage = R.t + lo + random() * (hi - lo)
    S.Barrage(R)
  end
  SpawnWave(R, dt)
  BuildGrid(R)
  MoveHero(R, dt)
  UpdateZones(R, dt)
  if S.ArsenalTick then S.ArsenalTick(R, dt) end
  if S.ThemeTick then S.ThemeTick(R, dt) end
  if S.PowerTick then S.PowerTick(R, dt) end
  if S.RoundTick then S.RoundTick(R, dt) end
  if S.EventTick then S.EventTick(R, dt) end
  MoveEnemies(R, dt)
  BuildGrid(R)
  if S.HeroTick then S.HeroTick(R, dt) end
  S.Recalc(R)
  UpdateSkills(R, dt)
  local sh = R.shots
  local i = 1
  while i <= #sh do
    if UpdateShot(R, sh[i], dt) then i = i + 1 else sh[i] = sh[#sh]; sh[#sh] = nil end
  end
  UpdateDangers(R, dt)
  UpdateCorpses(R, dt)
  UpdatePickups(R, dt)
  local F = R.fx
  i = 1
  while i <= #F do
    local f = F[i]
    f.t = f.t + dt
    if f.t >= f.life then
      if f.kind == "crit" then R.nCritFx = (R.nCritFx or 1) - 1 end
      table.remove(F, i)
    else i = i + 1 end
  end
end

local function CheckEnd(R)
  if R.over then return true end
  if R.hero.hp <= 0 and R.spec and S.SpecSave(R) then return false end
  if R.hero.hp <= 0 and R.secondWind and not R.windUsed then
    -- Second Wind: back up once, at half health, with a moment nothing can touch you
    R.windUsed = true
    R.hero.hp = max(1, floor(R.hero.maxhp * 0.5 * S.HealMul(R)))
    R.hero.safe = R.t + 2
    AddFx(R, {kind = "boom", x = R.hero.x, y = R.hero.y, life = 0.6, missile = "missile-heal-effect"})
    if S.OnSecondWind then S.OnSecondWind(R) end
    return false
  end
  if R.hero.hp <= 0 then
    R.hero.hp = 0
    R.over = "defeat"
  elseif R.round then
    if R.won then R.over = "victory" end   -- rounds: the last boss's death wins
  elseif (R.tier or 1) >= 6 then
    if R.finalBoss and R.finalBoss.dead then R.over = "victory" end   -- Doom: only the boss's death wins
  elseif R.t >= S.RUNTIME - 1e-9 then
    R.over = "victory"
  end
  if R.over and S.OnOver then S.OnOver(R) end
  return R.over ~= nil
end

function S.Tick(R, dt)
  if CheckEnd(R) then return end
  if R.paused or R.phase == "camp" then return end
  R.acc = min(R.acc + dt, S.STEP * S.MAXSTEPS)
  local n = 0
  while R.acc >= S.STEP - 1e-9 and n < S.MAXSTEPS do
    R.acc = R.acc - S.STEP
    n = n + 1
    R.tierC = {}   -- (themes: each school's set tier, counted once a step)
    Step(R, S.STEP)
    R.tierC = nil
    if CheckEnd(R) or R.paused then R.acc = 0; break end
  end
  if R.acc < 0 then R.acc = 0 end
end
