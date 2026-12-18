-- Tides Aloft: the Hold the Line (tower defence) screens (moved out of UI.lua; what it uses from there comes in ns.UIKit).
local _, ns = ...
local K = ns.UIKit
local DB, IconSlot, Label, NewText, PaintFrame, R, Screen, SetFrame, Sprite, WButton, screens = K.DB, K.IconSlot, K.Label, K.NewText, K.PaintFrame, K.R, K.Screen, K.SetFrame, K.Sprite, K.WButton, K.screens

---------------------------------------------------------------------------
-- Hold the Line: the tower defense screens (setup, the field, the build bar,
-- the four-path upgrade panel, results). Drawn with Warcraft II's own sprites
-- and UI art from the player's files.
---------------------------------------------------------------------------
; (function()
local TD = ns.TD
if not TD then return end
local floor, min, max, sqrt = math.floor, math.min, math.max, math.sqrt
local SW, SH = 640, 480
local TOP, PANEL_H = 28, 112
local FIELD_H = SH - TOP - PANEL_H    -- the field sits between the top bar and the bottom panel
local YELLOW, GREY, WHITE, GREEN, RED = {0.97, 0.89, 0.13}, {0.62, 0.62, 0.62}, {1, 1, 1}, {0.47, 1, 0.47}, {1, 0.35, 0.3}
-- ground and road tiles for each tile set
local TILES = {
  summer = {g = {356, 357, 358, 359}, r = {345, 346, 347, 336}},
  winter = {g = {356, 357, 358, 359}, r = {240, 241, 242, 243}, tint = {0.66, 0.7, 0.8}},   -- trodden snow
  wasteland = {g = {356, 357, 358, 359}, r = {180, 181, 190, 336}},
  swamp = {g = {356, 357, 358, 359}, r = {336, 340, 180, 181}},
}
-- who flies or walks for a tower's drones
local DRONE_UNIT = {barracks = "unit-archer", gryphon = "unit-gryphon-rider", dragon = "unit-dragon", inventor = "unit-balloon"}
local U   -- Survivors' shared drawing helpers (ns.SURVUI), filled at build time

local setup, scr, field, hud, panel, ended, pauseO
local sel        -- the selected tower
local placing    -- the tower you're about to build: a ghost follows the cursor until you click
local lastMap, lastDiff = "long", 1
local tab = 1         -- the build tray's open tab
local hoverLine       -- the tower card under the cursor (the info card shows it)
local hoverPath       -- the upgrade path under the cursor (the field shows its reach)
-- the build tray's tabs (keys 1-6)
local TABS = {
  {name = "Ranged",  ids = {"archer", "axe", "guard", "ballista"}},
  {name = "Siege",   ids = {"cannon", "catapult", "demolition", "sappers"}},
  {name = "Melee",   ids = {"barracks", "knight", "ogre"}},
  {name = "Magic",   ids = {"mage", "ogremage", "deathknight", "temple"}},
  {name = "Air",     ids = {"dragon", "gryphon", "inventor", "zeppelin"}},
  {name = "Support", ids = {"church", "altar", "blacksmith", "lumbermill", "goldmine"}},
}
local toastT

local function Run() return TD.run end
-- best wave per map and difficulty (release 1 kept one number per difficulty: start over)
local function Best()
  local d = DB()
  d.td = d.td or {}
  local b = d.td.best
  if type(b) ~= "table" or b[1] ~= nil then b = {}; d.td.best = b end
  return b
end
local function BestOf(map, diff) local b = Best()[map]; return b and b[diff] end

-- a unit or building's sprite (buildings have one per tileset)
local function UFile(name, tiles)
  local u = R.units[name or ""]
  return u and (u.file or (u.files and (u.files[tiles or "summer"] or u.files.summer))), u
end
local function AirText(air) return air == "only" and "Flyers only" or (air and "Hits flyers" or "Ground only") end

---------------------------------------------------------------------------
-- drawing
---------------------------------------------------------------------------
local alpha = 1
local tilesNow = "summer"
local function IX(e) local o = e.ox or e.x; return o + (e.x - o) * alpha end
local function IY(e) local o = e.oy or e.y; return o + (e.y - o) * alpha end

local function Place(t, px, py)
  px, py = floor(px + 0.5), floor(py + 0.5)
  if t.px ~= px or t.py ~= py then
    t:ClearAllPoints(); t:SetPoint("CENTER", field, "TOPLEFT", px, -py)
    t.px, t.py = px, py
  end
end

-- one unit or building: walking, swinging or standing, facing its way
local function DrawUnit(unitName, x, y, o)
  local file, u = UFile(unitName, tilesNow)
  local sp = Sprite(file)
  local t, m = U.Use(field.units), U.Use(field.masks)
  local px, py = x * 32, y * 32
  if sp then
    local base, d = 0, o.dir or 4
    if not u.building then
      local a = R.anims[u.anim or ""]
      if o.dead then base = (a and a.Death) and U.SeqFrame(a.Death, o.animT or 0, false) or 0
      elseif o.atkT and a and a.Attack then base = U.SeqFrame(a.Attack, o.atkT, false)
      elseif o.moving and a and a.Move then base = U.SeqFrame(a.Move, o.animT or 0, true) end
    end
    local col, mirror = d, false
    if d > 4 then col, mirror = 8 - d, true end
    SetFrame(t, sp, base + (sp.cols == 5 and col or 0), sp.cols == 5 and mirror, m)
    local w, h = sp.fw * (o.scale or 1), sp.fh * (o.scale or 1)
    if t.w ~= w then t:SetSize(w, h); m:SetSize(w, h); t.w = w end
  else
    t:SetColorTexture(0.6, 0.6, 0.6, 1); t:SetSize(20, 20); t.w, t.path = nil, nil; m:Hide()
  end
  Place(t, px, py); Place(m, px, py)
  local sub = o.top and 6 or max(-7, min(5, floor(py / FIELD_H * 13) - 7))
  if t.sub ~= sub then t:SetDrawLayer("ARTWORK", sub); m:SetDrawLayer("ARTWORK", sub + 1); t.sub = sub end
  local c = o.color
  if m.vc ~= c then m:SetVertexColor(c[1], c[2], c[3]); m.vc = c end
  local fl = o.flash and "f" or (o.ghostly and "g" or "")
  if t.fl ~= fl then
    if fl == "f" then t:SetVertexColor(1, 0.45, 0.45); t:SetAlpha(1)
    elseif fl == "g" then t:SetVertexColor(0.8, 0.8, 1); t:SetAlpha(0.45)
    else t:SetVertexColor(1, 1, 1); t:SetAlpha(1) end
    t.fl = fl
  end
end

local function DrawMissile(name, x, y, dx, dy, age)
  local def = R.missiles[name or ""]
  local sp = Sprite(def and def.file)
  local tex = U.Use(field.fx)
  local px, py = x * 32, y * 32
  if not sp then tex:SetColorTexture(0.95, 0.8, 0.4, 1); tex:SetSize(6, 6); tex.w, tex.path = nil, nil; Place(tex, px, py); return end
  local frames = def.frames or sp.count
  local dirs = def.dirs or 1
  local steps = dirs > 1 and max(1, floor(frames / 5)) or frames
  local step = floor((age or 0) / ((def.sleep or 1) * 2 / 30))
  if def.cls == "missile-class-cycle-once" then step = step < steps and step or max(0, 2 * steps - 1 - step)
  else step = step % max(1, steps) end
  local f, mirror = step, false
  if dirs > 1 then
    local d = (floor(((math.atan2(dy or 0, dx or 0) + math.pi / 2) / (math.pi / 4)) + 0.5)) % 8
    local col = d
    if d > 4 then col, mirror = 8 - d, true end
    f = step * 5 + col
  end
  SetFrame(tex, sp, f, mirror)
  if tex.w ~= sp.fw then tex:SetSize(sp.fw, sp.fh); tex.w = sp.fw end
  Place(tex, px, py)
end

local function Bar(px, py, w, frac, r, g, b)
  local bg = U.Use(field.bars)
  bg:SetColorTexture(0, 0, 0, 0.8); bg:SetSize(w + 2, 4)
  bg:ClearAllPoints(); bg:SetPoint("TOPLEFT", field, "TOPLEFT", floor(px - w / 2 - 1), -floor(py)); bg.px = nil
  local fg = U.Use(field.barsFg)
  fg:SetColorTexture(r, g, b, 1); fg:SetSize(max(1, w * frac), 2)
  fg:ClearAllPoints(); fg:SetPoint("TOPLEFT", field, "TOPLEFT", floor(px - w / 2), -floor(py) - 1); fg.px = nil
end

-- a circle on the ground: a tower's reach, a pool, a trap
local function Circle(x, y, r, c, a, filled)
  local t = U.Use(field.warn)
  if t.path ~= U.TELEGRAPH then t:SetTexture(U.TELEGRAPH, nil, nil, "LINEAR"); t.path = U.TELEGRAPH end
  if filled then t:SetTexCoord(0.5, 1, 0, 1) else t:SetTexCoord(0, 0.5, 0, 1) end
  t:SetVertexColor(c[1], c[2], c[3]); t:SetAlpha(a)
  t:SetSize(r * 64, r * 64)
  Place(t, x * 32, y * 32)
end

-- each lane's colour, for its arrows and its entrance marker; flyers come in sky blue
local LANE_COL = {{1, 0.82, 0.2}, {0.45, 0.85, 1}, {1, 0.5, 0.85}, {0.6, 1, 0.45}}
local SKY = {0.65, 0.85, 1}
local entrances, critters = {}, {}

-- a tree (or rock) tile in a patch of scenery, its edge picked from the cells around it
-- the way Warcraft II does it (Stratagus' FixTile), so patches have rounded edges
local function SceneryTile(fix, kind, S, i, j)
  local function look(x, y)
    if x < 0 or y < 0 or x > 19 or y > 11 then return 15 end
    return S[y * 20 + x] and 15 or 0
  end
  local up, right, down, left = look(i, j - 1), look(i + 1, j), look(i, j + 1), look(i - 1, j)
  local function has(v, bit) return floor(v / bit) % 2 == 1 end
  local t = 0
  if has(up, 1) and has(left, 4) then t = t + 8 end
  if has(up, 2) and has(right, 8) then t = t + 4 end
  if has(right, 1) and has(down, 4) then t = t + 2 end
  if has(left, 2) and has(down, 8) then t = t + 1 end
  local tab = kind == "rock" and fix.rock or fix.wood
  local tile = tab[t + 1]
  if tile == -1 or tile == nil then
    local k = 16
    if has(up, 1) or has(up, 2) then k = k + 1 end
    if has(down, 4) or has(down, 8) then k = k + 2 end
    tile = tab[k + 1]
  end
  if not tile or tile == -1 or tile == 0 then tile = kind == "rock" and fix.removedRock or fix.removedTree end
  return tile
end

-- the first spot of a line that's on the field (where foes come into view)
local function FirstOnField(fn, len)
  for d = 0, len, 0.1 do
    local x, y = fn(d)
    if x > 0.4 and y > 0.4 and x < 19.6 and y < FIELD_H / 32 - 0.4 then return x, y end
  end
end

local function DrawGround(R)
  tilesNow = R.M.tiles
  local ts = K.assets().tilesets[tilesNow] or K.assets().tilesets.summer
  local set = TILES[tilesNow] or TILES.summer
  local S = TD.Scenery(R.map)
  local fix = ns.TILEFIX and ns.TILEFIX[tilesNow]
  local kind = TD.SCENERY_KIND[tilesNow] or "tree"
  local isRoad = {}
  for j = 0, 11 do
    for i = 0, 19 do
      local _, _, dist = TD.NearestRoad(R, i + 0.5, j + 0.5)
      isRoad[j * 20 + i] = dist < 0.75
    end
  end
  local n = 0
  for j = 0, 11 do
    for i = 0, 19 do
      n = n + 1
      local t = field.tiles[n]
      local h = (i * 92821 + j * 68917 + i * j * 31) % 1009
      local road = isRoad[j * 20 + i]
      local g = road and set.r[h % #set.r + 1] or set.g[floor(h / 7) % #set.g + 1]
      if S[j * 20 + i] and fix then g = SceneryTile(fix, kind, S, i, j) end
      local tint = road and set.tint
      if t.tint ~= tint then
        if tint then t:SetVertexColor(tint[1], tint[2], tint[3]) else t:SetVertexColor(1, 1, 1) end
        t.tint = tint
      end
      if ts then
        -- half a texel in from the edges, so neighbours in the sheet don't bleed in
        local tp, l, r, tt, b = ns.TileUV(ts, g, 0.5)
        if t.path ~= tp then t:SetTexture(tp, nil, nil, ns.TEXF); t.path = tp end
        t:SetTexCoord(l, r, tt, b)
      else
        if road then t:SetColorTexture(0.42, 0.3, 0.16, 1) else t:SetColorTexture(0.12, 0.3, 0.1, 1) end
      end
    end
  end
  -- the roads: a dark edge where they meet the ground, so you can see where they run
  for j = 0, 11 do
    for i = 0, 19 do
      if isRoad[j * 20 + i] then
        local function edge(x, y, w, h)
          local e = U.Use(field.edges)
          e:SetColorTexture(0.08, 0.05, 0.02, 0.7); e:SetSize(w, h)
          e:ClearAllPoints(); e:SetPoint("TOPLEFT", field, "TOPLEFT", x, -y)
        end
        if j > 0 and not isRoad[(j - 1) * 20 + i] then edge(i * 32, j * 32, 32, 2) end
        if j < 11 and not isRoad[(j + 1) * 20 + i] then edge(i * 32, j * 32 + 30, 32, 2) end
        if i > 0 and not isRoad[j * 20 + i - 1] then edge(i * 32, j * 32, 2, 32) end
        if i < 19 and not isRoad[j * 20 + i + 1] then edge(i * 32 + 30, j * 32, 2, 32) end
      end
    end
  end
  U.Finish(field.edges)
  -- arrows down each lane, in its colour, pointing the way the foes walk
  local function chevron(x, y, dx, dy, c, a)
    for side = -1, 1, 2 do
      -- each arm runs back from the tip at 40 degrees off the way it points
      local ca, sa = math.cos(0.7 * side), math.sin(0.7 * side)
      local bx, by = -(dx * ca - dy * sa), -(dx * sa + dy * ca)
      local arm = U.Use(field.chev)
      bx, by = bx * 1.3, by * 1.3
      arm:SetColorTexture(c[1], c[2], c[3], a); arm:SetSize(12, 3)
      if arm.SetRotation then arm:SetRotation(-math.atan2(by, bx)) end
      arm:ClearAllPoints(); arm:SetPoint("CENTER", field, "TOPLEFT", floor(x * 32 + bx * 4), -floor(y * 32 + by * 4))
    end
  end
  wipe(entrances)
  for ri, road in ipairs(R.roads) do
    local c = LANE_COL[(ri - 1) % #LANE_COL + 1]
    for d = 1.0, road.len - 1.2, 1.4 do
      local x, y = TD.PathPos(R, ri, d)
      local x2, y2 = TD.PathPos(R, ri, d + 0.1)
      local dx, dy = x2 - x, y2 - y
      local l = sqrt(dx * dx + dy * dy)
      if l > 0 and x > 0.3 and y > 0.3 and x < 19.7 and y < FIELD_H / 32 - 0.2 then chevron(x, y, dx / l, dy / l, c, 0.85) end
    end
    local ex, ey = FirstOnField(function(d) return TD.PathPos(R, ri, d) end, road.len)
    if ex then entrances[#entrances + 1] = {x = ex, y = ey, c = c} end
  end
  for _, src in ipairs(R.M.flyFrom) do
    local dx, dy = R.hall.x - src[1], R.hall.y - src[2]
    local len = sqrt(dx * dx + dy * dy)
    local ex, ey = FirstOnField(function(d) return src[1] + dx / len * d, src[2] + dy / len * d end, len)
    if ex then entrances[#entrances + 1] = {x = ex, y = ey, c = SKY, air = true} end
  end
  U.Finish(field.chev)
  -- a few critters (sheep, pigs, seals, boars by the land) wandering the open ground
  wipe(critters)
  local spots = {}
  for j = 1, 9 do
    for i = 1, 18 do
      local x, y = i + 0.5, j + 0.5
      local _, _, d = TD.NearestRoad(R, x, y)
      if d > 1.4 and not S[j * 20 + i] and (x - R.hall.x) ^ 2 + (y - R.hall.y) ^ 2 > 9 then spots[#spots + 1] = {x, y} end
    end
  end
  for k = 1, min(5, #spots) do
    local sp = spots[((k * 7919 + #R.map * 31) % #spots) + 1]
    critters[k] = {x = sp[1], y = sp[2], tx = sp[1], ty = sp[2], wait = k * 0.7, dir = (k * 3) % 8, animT = 0}
  end
end
function ns.TDRetile() if TD.run and TD.run.M then DrawGround(TD.run) end end

-- a critter's next stroll: a few tiles off, on open ground
local function CritterStep(R, c, dt)
  if c.wait > 0 then
    c.wait = c.wait - dt
    if c.wait <= 0 then
      for _ = 1, 8 do
        local a = math.random() * 6.283
        local x, y = c.x + math.cos(a) * 1.8, c.y + math.sin(a) * 1.8
        local _, _, d = TD.NearestRoad(R, x, y)
        if x > 0.8 and y > 0.8 and x < 19.2 and y < FIELD_H / 32 - 0.6 and d > 1.2 and not TD.OnScenery(R.map, x, y)
           and (x - R.hall.x) ^ 2 + (y - R.hall.y) ^ 2 > 6 then c.tx, c.ty = x, y; break end
      end
    end
    return false
  end
  local dx, dy = c.tx - c.x, c.ty - c.y
  local l = sqrt(dx * dx + dy * dy)
  if l < 0.05 then c.wait = 1.5 + math.random() * 3; return false end
  local step = min(l, 0.45 * dt)
  c.x, c.y = c.x + dx / l * step, c.y + dy / l * step
  c.dir = floor((math.atan2(dx, -dy) / 6.283) * 8 + 0.5) % 8
  c.animT = c.animT + dt
  return true
end

-- the field spot (in tiles) under the cursor, or nil when it's off the field
local function CursorSpot()
  if not field:IsMouseOver() then return nil end
  local cx, cy = GetCursorPosition()
  local sc = field:GetEffectiveScale()
  local px, py = cx / sc - (field:GetLeft() or 0), (field:GetTop() or 0) - cy / sc
  return px / 32, py / 32
end

local TRAP_COLOR = {mine = {0.35, 0.25, 0.1}, charge = {1, 0.55, 0.1}, rune = {0.7, 0.3, 1}, stake = {0.55, 0.4, 0.2}}

local function DrawWorld(R)
  alpha = max(0, min(1, (R.acc or 0) / TD.STEP))
  if R.over or R.paused then alpha = 1 end
  local us, them = ns.COLORS[1], ns.COLORS[0]
  -- the flyers' lines in, faint
  for _, src in ipairs(R.M.flyFrom) do
    local dx, dy = R.hall.x - src[1], R.hall.y - src[2]
    local len = sqrt(dx * dx + dy * dy)
    for k = 1, floor(len / 0.8) - 1 do
      local x, y = src[1] + dx / len * k * 0.8, src[2] + dy / len * k * 0.8
      if x > 0 and y > 0 and x < 20 and y < 11.2 then Circle(x, y, 0.09, SKY, 0.45, true) end
    end
  end
  -- where each lane (and each flight) comes in: a pulsing mark in its colour
  local pulse = 0.25 + 0.2 * math.sin((GetTime and GetTime() or R.t) * 4)
  for _, e in ipairs(entrances) do
    Circle(e.x, e.y, 0.75, e.c, pulse, true)
    Circle(e.x, e.y, 0.75, e.c, 0.8)
  end
  -- the critters stroll while the game runs
  local dtc = R.t - (critters.t or R.t)
  critters.t = R.t
  for _, c in ipairs(critters) do
    local moving = CritterStep(R, c, dtc)
    DrawUnit("unit-critter", c.x, c.y, {color = {0.7, 0.7, 0.7}, dir = c.dir, moving = moving, animT = c.animT})
  end
  DrawUnit("unit-dark-portal", R.hall.x, R.hall.y, {color = us, scale = 0.75})
  -- the reach of the selected tower
  if sel then
    local s = sel.st or sel.own
    if s.range and s.range > 0 and s.range < 20 then Circle(sel.x, sel.y, s.range, YELLOW, 0.6) end
    Circle(sel.x, sel.y + 0.25, 0.75, YELLOW, 0.9)
    -- pointing at an upgrade that changes the reach: a second ring where it would reach
    if hoverPath and sel.tiers[hoverPath] < 5 then
      local pv = TD.PreviewStats(R, sel, hoverPath)
      if pv.range and s.range and math.abs(pv.range - s.range) > 0.01 and pv.range < 20 then Circle(sel.x, sel.y, pv.range, WHITE, 0.5) end
    end
  end
  -- the tower you're placing: green where it can stand, red where it can't
  local gx, gy, gok
  local verdict = field.verdict
  if placing then
    gx, gy = CursorSpot()
    if gx then
      local why
      gok, why = TD.CanPlace(R, gx, gy, placing)
      -- beside the ghost: what it is and what it costs, or why it can't go here
      local cost = TD.BuildCost(R, placing, gx, gy)
      local short = R.gold < cost
      verdict.text:SetColors((gok and not short) and GREEN or RED)
      verdict.text:SetText(TD.TOWERS[placing].name .. ": " .. cost .. "\n" ..
        ((not gok) and (why or "Can't build here") or (short and ("Need " .. (cost - R.gold) .. " more gold") or "Click to build, right-click cancels")))
      local w, h = verdict.text:Width() + 8, verdict.text:Height() + 6
      local px = gx * 32 + 22
      if px + w > SW - 4 then px = gx * 32 - 22 - w end
      local py = max(2, min(FIELD_H - h - 2, gy * 32 - h - 8))
      verdict:ClearAllPoints(); verdict:SetPoint("TOPLEFT", field, "TOPLEFT", floor(px), -floor(py)); verdict:SetSize(w, h)
      verdict:Show()
      local c = gok and {0.3, 1, 0.3} or {1, 0.25, 0.2}
      local r = TD.TOWERS[placing].base.range or 0
      if r > 0 then Circle(gx, gy, r, c, 0.55) end
      Circle(gx, gy + 0.25, 0.75, c, 0.9)
    end
  end
  if not gx and verdict:IsShown() then verdict:Hide() end
  for i = 1, #R.pools do
    local p = R.pools[i]
    Circle(p.x, p.y, p.r, {0.5, 0.15, 0.6}, p.forever and 0.4 or 0.45 * min(1, (p.life - p.t) / 0.5), true)
  end
  for i = 1, #R.objs do
    local o = R.objs[i]
    if o.kind == "patch" then
      local c = (o.dps or 0) == 0 and {0.6, 0.5, 0.3} or {1, 0.4, 0.05}
      Circle(o.x, o.y, o.r, c, 0.35 * min(1, ((o.life or 3) - o.t) / 0.5), true)
    else
      local c = TRAP_COLOR[o.kind] or TRAP_COLOR.mine
      local r = o.kind == "stake" and o.r or 0.28
      Circle(o.x, o.y, r, c, o.t < 0 and 0.3 or 0.85, o.kind ~= "stake")
    end
  end
  U.Finish(field.warn)
  for i = 1, #R.corpses do
    local e = R.corpses[i]
    DrawUnit(e.unit, e.x, e.y, {color = them, dead = true, animT = e.animT, dir = e.dir, scale = e.size})
  end
  for _, t in ipairs(R.towers) do
    local s = t.own
    local _, u = UFile(s.unit, tilesNow)
    DrawUnit(s.unit, t.x, t.y, {color = us, dir = t.dir, atkT = t.atkT, scale = (u and u.building) and 0.75 or 1})
    -- its drones circle it
    local du = (s.drones or 0) > 0 and DRONE_UNIT[t.line]
    if du then
      for k = 1, s.drones do
        local ang = R.t * 0.8 + k * 2 * math.pi / s.drones
        DrawUnit(du, t.x + math.cos(ang) * 1.2, t.y + math.sin(ang) * 0.9, {color = us, dir = floor((ang / (math.pi / 4)) + 4.5) % 8,
          moving = true, animT = R.t, top = true, scale = 0.8})
      end
    end
  end
  for i = 1, #R.allies do
    local a = R.allies[i]
    if not a.dead then
      DrawUnit(a.unit, a.x, a.y - 0.2, {color = us, dir = a.dir, atkT = a.engaged and a.atkT or nil, moving = a.moving, animT = a.animT})
    end
  end
  for i = 1, #R.foes do
    local e = R.foes[i]
    DrawUnit(e.unit, IX(e), IY(e), {color = them, dir = e.dir, moving = e.moving, animT = e.animT, flash = e.flash,
      atkT = e.heldBy and e.atkT or nil, scale = e.size, top = e.flying, ghostly = e.invisible})
  end
  U.Finish(field.units); U.Finish(field.masks)
  if gx then
    local unit = TD.TOWERS[placing].unit
    local file, u = UFile(unit, tilesNow)
    local t = U.Use(field.ghost)
    local sp = Sprite(file)
    if sp then
      SetFrame(t, sp, (u and not u.building and sp.cols == 5) and 4 or 0, false)
      local k = (u and u.building) and 0.75 or 1
      if t.w ~= sp.fw * k then t:SetSize(sp.fw * k, sp.fh * k); t.w = sp.fw * k end
    end
    t:SetAlpha(0.6)
    if gok then t:SetVertexColor(0.7, 1, 0.7) else t:SetVertexColor(1, 0.5, 0.5) end
    Place(t, gx * 32, gy * 32)
  end
  U.Finish(field.ghost)
  for i = 1, #R.shots do
    local s = R.shots[i]
    DrawMissile(s.missile, IX(s), IY(s), s.vx, s.vy, s.age)
  end
  for i = 1, #R.fx do
    local f = R.fx[i]
    if f.kind == "boom" then DrawMissile(f.missile, f.x, f.y, 0, 1, f.t)
    elseif f.kind == "bolt" then DrawMissile("missile-lightning", (f.x + f.x2) / 2, (f.y + f.y2) / 2, f.x2 - f.x, f.y2 - f.y, f.t)
    elseif f.kind == "breath" then
      DrawMissile(f.missile or "missile-dragon-breath", f.x + math.cos(f.ang) * f.r * 0.5, f.y + math.sin(f.ang) * f.r * 0.5,
        math.cos(f.ang), math.sin(f.ang), f.t)
    elseif f.kind == "swing" or f.kind == "wave" then
      local t = U.Use(field.swing)
      local cell = f.kind == "wave" and 5 or (f.cell or 1)
      local path = U.SWING .. cell
      if t.path ~= path then t:SetTexture(path, nil, nil, "LINEAR"); t.path = path end
      local k = min(1, f.t / f.life)
      local size = 64 * f.r * (f.kind == "wave" and (0.35 + 0.65 * k) or 1)
      t:SetSize(size, size)
      if t.SetRotation then t:SetRotation(-(f.ang or 0)) end
      t:SetVertexColor(1, 1, 1); t:SetAlpha(0.8 * (1 - k))
      Place(t, f.x * 32, f.y * 32)
    end
  end
  U.Finish(field.swing)
  U.Finish(field.fx)
  for i = 1, #R.foes do
    local e = R.foes[i]
    if e.hp < e.maxhp then Bar(IX(e) * 32, IY(e) * 32 + (e.boss and 26 or 16), e.boss and 40 or 24, max(0, e.hp / e.maxhp), 0.85, 0.15, 0.1) end
  end
  for i = 1, #R.allies do
    local a = R.allies[i]
    if not a.dead and a.hp < a.maxhp then Bar(a.x * 32, (a.y - 0.2) * 32 + 14, 20, max(0, a.hp / a.maxhp), 0.16, 0.8, 0.16) end
  end
  U.Finish(field.bars); U.Finish(field.barsFg)
end


local function StatsTip(tw)
  local s = tw.st or tw.own
  local d = TD.TOWERS[tw.line]
  local lines = {}
  if s.kind ~= "none" then
    lines[#lines + 1] = ("Damage %d, %.2g a second, reach %.1f"):format(floor(s.realDmg or s.baseDmg or 0), s.realRate or 1, s.range or 0)
    lines[#lines + 1] = AirText(s.air) .. (s.detect and ", sees invisible" or "")
  end
  for p, pa in ipairs(d.paths) do
    for k = 1, tw.tiers[p] do lines[#lines + 1] = "~<" .. pa.tiers[k].name .. ":~> " .. pa.tiers[k].text end
  end
  lines[#lines + 1] = ("Kills %d, damage dealt %d"):format(tw.kills or 0, floor(tw.dealt or 0))
  return d.name, nil, table.concat(lines, "\n")
end

local function TierTip(tw, p)
  local R = Run()
  local d = TD.TOWERS[tw.line]
  local pa = d.paths[p]
  local k = tw.tiers[p] + 1
  if k > 5 then return pa.name .. ": done", GREEN, "All five tiers bought." end
  local ti = pa.tiers[k]
  local can, why = TD.CanUpgrade(tw, p)
  local body = ti.text .. "\n~<Cost " .. TD.UpgradeCost(R, tw, p) .. "~>"
  if not can then body = body .. "\n" .. why end
  if k < 5 then body = body .. "\nLeads to: " .. pa.tiers[5].name end
  return ("%s %d: %s"):format(pa.name, k, ti.name), nil, body
end

-- the top bar's line on the next wave: what it is, in a few words ("Next: 7 Dragons · Fast")
local function NextSummary(R)
  local n = R.wave + 1
  if R.wave >= TD.LAST_WAVE and not R.endless then return "The last wave" end
  local groups, traits = TD.Wave(n, R.diff, R.map)
  local parts = {}
  for _, g in ipairs(groups) do
    if #parts < 2 then
      if g.boss then parts[#parts + 1] = g.boss.name
      else
        local _, u = UFile(TD.FOES[g.kind][R.foeRace])
        parts[#parts + 1] = g.count .. " " .. (u and u.name or g.kind) .. (g.count > 1 and "s" or "")
      end
    end
  end
  local tr = {}
  for _, id in ipairs(TD.TRAIT_ORDER) do if traits[id] then tr[#tr + 1] = TD.TRAITS[id].name end end
  local waiting = not TD.WaveRunning(R)
  local head = (waiting and "Next" or "Then") .. " (" .. n .. "): "
  local txt = head .. table.concat(parts, ", ") .. (#tr > 0 and (" - " .. table.concat(tr, ", ")) or "")
  if #txt > 40 then txt = head .. parts[1] .. (#parts > 1 and " +" or "") .. (#tr > 0 and (" - " .. tr[1]) or "") end
  return txt
end

local function WaveTip()
  local R = Run()
  if not R then return end
  local n = R.wave + 1
  if R.wave >= TD.LAST_WAVE and not R.endless then return "The last wave", nil, "Hold until the road is clear." end
  local groups, traits = TD.Wave(n, R.diff, R.map)
  local parts = {}
  for _, g in ipairs(groups) do
    if g.boss then parts[#parts + 1] = "~<" .. g.boss.name .. "~>"
    else
      local _, u = UFile(TD.FOES[g.kind][R.foeRace])
      parts[#parts + 1] = g.count .. " " .. (u and u.name or g.kind) .. (g.count > 1 and "s" or "") .. (g.flying and " (flying)" or "")
    end
  end
  local body = table.concat(parts, ", ")
  for _, id in ipairs(TD.TRAIT_ORDER) do
    if traits[id] then body = body .. "\n~<" .. TD.TRAITS[id].name .. ":~> " .. TD.TRAITS[id].desc end
  end
  return "Wave " .. n, nil, body
end

-- what a tower does, in short lines (from its stats: the base for the tray, the live ones for a tower)
local function HitsText(s) return s.air == "only" and "flyers only" or (s.air and "ground and flyers" or "ground only") end
local function StatLines(s, short)
  local out = {}
  if s.kind ~= "none" and (s.baseDmg or 0) > 0 then
    local dmg = floor((s.realDmg or ((s.baseDmg or 0) + (s.dmg or 0))) + 0.5)
    local rate = s.realRate or s.baseRate or 1
    local fires = rate >= 1 and ("%.1f a second"):format(rate) or ("every %.1f s"):format(1 / rate)
    if short then
      -- the tower card is narrow: two lines
      out[#out + 1] = ("Damage %d%s, %s"):format(dmg, s.splash and " splash" or "", rate >= 1 and ("%.1f/s"):format(rate) or fires)
      out[#out + 1] = ("Reach %.1f, %s"):format(s.range or 0, s.air == "only" and "flyers only" or (s.air and "flyers too" or "ground only"))
      return out
    end
    out[#out + 1] = ("Damage %d%s"):format(dmg, s.splash and " splash" or (s.kind == "pierce" and ", pierces" or ""))
    out[#out + 1] = "Fires " .. fires
    out[#out + 1] = ("Reach %.1f, hits %s"):format(s.range or 0, HitsText(s))
  elseif (s.range or 0) > 0 then
    out[#out + 1] = ("Reach %.1f tiles"):format(s.range)
  end
  return out
end
local function Short(n)
  n = floor(n or 0)
  if n >= 10000 then return ("%.0fk"):format(n / 1000) end
  if n >= 1000 then return ("%.1fk"):format(n / 1000) end
  return tostring(n)
end

-- the info card beside the tray: the tower under the cursor, or the one you're placing
local function RefreshInfo(R)
  local id = hoverLine or placing
  local info = panel.info
  if not id then
    info.title:SetText("Build")
    info.body:SetPoint("TOPLEFT", info, "TOPLEFT", 5, -20)
    info.body:SetColors(GREY)
    info.body:SetText("Pick a tower, then click the field to build it. Shift-click builds several. 1-6 switch tabs; right-click or Esc cancels.")
    return
  end
  local d = TD.TOWERS[id]
  info.title:SetText(d.name)
  info.body:SetPoint("TOPLEFT", info, "TOPLEFT", 5, -(4 + info.title:Height() + 3))
  local lines = {d.role}
  for _, l in ipairs(StatLines(d.base)) do lines[#lines + 1] = l end
  local names = {}
  for _, pa in ipairs(d.paths) do names[#names + 1] = pa.name end
  local paths = "Paths: " .. table.concat(names, ", ")
  if placing == id and not hoverLine then lines[#lines + 1] = "~<Click the field to build it~>" end
  info.body:SetColors(WHITE)
  info.body:SetText(table.concat(lines, "\n") .. "\n" .. paths)
  -- too tall for the card: the paths go first, then the role
  local room = 96 - (4 + info.title:Height() + 3)
  if info.body:Height() > room then info.body:SetText(table.concat(lines, "\n")) end
  if info.body:Height() > room then table.remove(lines, 1); info.body:SetText(table.concat(lines, "\n")) end
end

-- one tower card in the tray
local function FillCard(R, c, id, w)
  local d = TD.TOWERS[id]
  local cost = TD.BuildCost(R, id)
  local short = R.gold < cost
  c.line = id
  c:SetWidth(w)
  U.SetSlot(c.icon, d.icon)
  c.price:SetWrap(w - 40)
  c.price:SetFont(short and "small" or "game")
  c.price:SetColors(short and RED or YELLOW)
  c.price:SetText(short and (cost .. "\nneed " .. (cost - R.gold)) or tostring(cost))
  c.name:SetWrap(w - 6); c.name:SetText(d.name)
  c.role:SetWrap(w - 6); c.role:SetText(d.role)
  c.role:SetPoint("TOPLEFT", c, "TOPLEFT", 3, -(32 + c.name:Height() + 2))
  local on = (id == placing) or (id == hoverLine)
  c:SetEdge(on and YELLOW or nil)
  c:SetAlpha(short and 0.6 or 1)
  c:Show()
end

local function RefreshPanel()
  local R = Run()
  if not R then return end
  local tw = sel
  if not tw then
    panel.tower:Hide(); panel.tray:Show()
    for i, t in ipairs(panel.tabs) do t:SetOn(i == tab) end
    local ids = TABS[tab].ids
    local w = floor((446 - 4 * (#ids - 1)) / #ids)
    for i, c in ipairs(panel.cards) do
      if ids[i] then
        c:ClearAllPoints(); c:SetPoint("TOPLEFT", panel.tray, "TOPLEFT", 6 + (i - 1) * (w + 4), -24)
        FillCard(R, c, ids[i], w)
      else c.line = nil; c:Hide() end
    end
    RefreshInfo(R)
    return
  end
  panel.tray:Hide(); panel.tower:Show()
  local d = TD.TOWERS[tw.line]
  local s = tw.st or tw.own
  local L = panel.left
  U.SetSlot(L.icon, d.icon)
  L.name:SetFont("game"); L.name:SetText(d.name)
  if L.name:Height() > 20 then L.name:SetFont("small") end
  local got = {}
  for p, pa in ipairs(d.paths) do if tw.tiers[p] > 0 then got[#got + 1] = pa.name .. " " .. tw.tiers[p] end end
  L.sub:SetText(#got > 0 and table.concat(got, ", ") or "No upgrades yet")
  if L.sub:Height() > 10 then
    local best, bp = 0, 1
    for p = 1, 4 do if tw.tiers[p] > best then best, bp = tw.tiers[p], p end end
    L.sub:SetText(d.paths[bp].name .. " " .. best)
  end
  L.sub:SetPoint("TOPLEFT", L, "TOPLEFT", 44, -(5 + L.name:Height() + 1))
  local lines = StatLines(s, true)
  if #lines == 0 then lines[1] = d.role end
  if s.detect then lines[#lines + 1] = "Sees invisible foes" end
  L.stats:SetText(table.concat(lines, "\n"))
  local sy = max(36, 5 + L.name:Height() + 1 + L.sub:Height() + 3)
  L.stats:SetPoint("TOPLEFT", L, "TOPLEFT", 5, -sy)
  L.record:SetText(("Dealt %s, %d kills"):format(Short(tw.dealt), tw.kills or 0))
  L.record:SetPoint("TOPLEFT", L, "TOPLEFT", 5, -max(70, sy + L.stats:Height() + 2))
  panel.sell:SetLabel("Sell " .. TD.SellValue(R, tw))
  if (tw.own.kind or "none") ~= "none" or (tw.own.drones or 0) > 0 then
    panel.target:SetLabel(TD.TARGET_NAMES[tw.target]); panel.target:Show()
  else panel.target:Hide() end
  -- the other two paths' names, for a locked card's reason
  local chosen = {}
  for p, pa in ipairs(d.paths) do if tw.tiers[p] > 0 then chosen[#chosen + 1] = pa.name end end
  for p, c in ipairs(panel.cols) do
    local pa = d.paths[p]
    local have = tw.tiers[p]
    local k = have + 1
    local can, why = TD.CanUpgrade(tw, p)
    local capped = why and why:find("tier 2")
    local locked = not can and k <= 5 and not capped
    c.name:SetText(pa.name)
    for i = 1, 5 do
      local pip = c.pips[i]
      if i <= have then pip:SetColorTexture(0.97, 0.89, 0.13, 1)
      elseif locked or (capped and i > 2) or (have >= 2 and i > 2 and not can and capped) then pip:SetColorTexture(0.1, 0.1, 0.1, 1)
      else pip:SetColorTexture(0.3, 0.3, 0.3, 1) end
    end
    c.has:SetText(have > 0 and (have .. " of 5: " .. pa.tiers[have].name) or (locked and "Locked" or "Not started"))
    if c.has:Height() > 10 then c.has:SetText(have .. " of 5") end   -- one line: the box sits right under it
    c.next:SetFont("game")
    if k > 5 then
      c.next:SetColors(GREEN); c.next:SetText("All five bought")
      c.what:SetText(pa.tiers[5].text)
      c.buy:Hide()
    elseif locked then
      c.next:SetColors(GREY); c.next:SetText(pa.tiers[k].name)
      c.what:SetText("Locked: you picked " .. table.concat(chosen, " and "))
      c.buy:Hide()
    elseif capped then
      c.next:SetColors(GREY); c.next:SetText("Stops here")
      c.what:SetText("Another path is past tier 2, so this one can't go further.")
      c.buy:Hide()
    else
      local cost = TD.UpgradeCost(R, tw, p)
      c.next:SetColors(WHITE); c.next:SetText(pa.tiers[k].name)
      c.what:SetText(pa.tiers[k].text)
      local shortBy = cost - R.gold
      c.buy:SetLabel(shortBy > 0 and (cost .. " (need " .. shortBy .. ")") or ("Buy " .. cost))
      c.buy:SetDisabled(shortBy > 0)
      c.buy:Show()
    end
    -- a long tier name drops to the small font; the effect sits under it
    if c.next:Width() > 100 or c.next:Height() > 20 then c.next:SetFont("small") end
    -- a long effect takes the title's room: the title drops to the small font
    if c.next:GetFont() == "game" and 35 + c.next:Height() + 2 + c.what:Height() > 81 then c.next:SetFont("small") end
    c.what:SetPoint("TOPLEFT", c, "TOPLEFT", 6, -(35 + c.next:Height() + 2))
    c:SetAlpha((locked or capped) and 0.65 or 1)
    c:Show()
  end
end

local function Toast(text, color, secs)
  hud.toast:SetColors(color or YELLOW); hud.toast:SetText(text); hud.toast:Show(); toastT = secs or 2
end

local function Select(tw)
  if sel ~= tw then ns.PlayUI("click") end
  sel = tw
  if tw then placing = nil end
  U.HideTip()
  RefreshPanel()
end

-- pick a tower from the build bar; the next click on the field puts it down
local function StartPlacing(id)
  local R = Run()
  if not R or not id then return end
  if R.gold < TD.BuildCost(R, id) then Toast("Not enough gold.", RED, 1.2); return end
  sel = nil
  placing = id
  ns.PlayUI("click")
  RefreshPanel()
end

-- a click on the field at (x, y) in tiles
local function FieldClick(x, y, button, shift)
  local R = Run()
  if not R or R.over or R.paused then return end
  if button == "RightButton" then
    if placing then placing = nil; RefreshPanel() else Select(nil) end
    return
  end
  if placing then
    local tw, err = TD.Build(R, x, y, placing)
    if tw then
      ns.PlayUI("click")
      if not shift or R.gold < TD.BuildCost(R, placing) then placing = nil end
      RefreshPanel()
    elseif err then Toast(err, RED, 1.2) end
    return
  end
  Select(TD.TowerAt(R, x, y))
end

local function DoUpgrade(p)
  local R = Run()
  if not (R and sel) then return end
  local ok, err = TD.Upgrade(R, sel, p)
  if ok then ns.PlayUI("click"); U.HideTip(); RefreshPanel() elseif err then Toast(err, RED, 1.2) end
end

local function DoSell()
  local R = Run()
  if not (R and sel) then return end
  TD.Sell(R, sel)
  sel = nil
  ns.PlayUI("click")
  RefreshPanel()
end

---------------------------------------------------------------------------
-- the end, the pause
---------------------------------------------------------------------------
local function ShowEnd(R)
  DB().tdSave = nil   -- over (or won: Endless saves again when it's put away)
  if DB().lastMode == "td" then DB().lastMode = nil end
  local b = Best()
  b[R.map] = b[R.map] or {}
  local reached = R.cleared or 0
  local was = b[R.map][R.diff] or 0
  b[R.map][R.diff] = max(was, reached)
  ended.title:SetText(R.over == "victory" and "Victory!" or "The portal has fallen")
  ended.stats[1][1]:SetText(tostring(reached)); ended.stats[1][2]:SetText("waves held")
  ended.stats[2][1]:SetText(tostring(R.kills)); ended.stats[2][2]:SetText("foes slain")
  ended.stats[3][1]:SetText(tostring(max(reached, was))); ended.stats[3][2]:SetText("best here")
  ended.where:SetText(R.M.name .. ", " .. TD.DIFF[R.diff].name)
  ended.news:SetText(reached > was and was > 0 and "A new best!" or "")
  if R.over == "victory" then ended.endless:Show() else ended.endless:Hide() end
  hud.toast:Hide(); toastT = nil
  ended:Show()
  if ns.PlaySoundGroup then ns.PlaySoundGroup(R.over == "victory" and "basic human voices victory" or "basic human voices defeat", false, 0.5) end
end

local function Leave()
  TD.run = nil
  DB().tdSave = nil
  if DB().lastMode == "td" then DB().lastMode = nil end
  ns.uiRaceOverride = nil   -- the menus go back to your own side's stone
  ended:Hide(); pauseO:Hide()
  ns.ShowScreen("tdSetup")
end

local function TogglePause(on)
  local R = Run()
  if not R or R.over then return end
  if on == nil then on = not pauseO:IsShown() end
  R.paused = on or nil
  if on then pauseO:Show() else pauseO:Hide() end
end

---------------------------------------------------------------------------
-- building the screens
---------------------------------------------------------------------------
local function BuildSetup()
  setup = Screen(K.menu(), "ui/Menu_background_without_title")
  screens.tdSetup = setup
  setup.title = Label(setup.stage, "large", 320, 22, "Hold the Line", "CENTER")
  setup.title:SetColors(YELLOW)
  setup.sub = NewText(setup.stage, "game"); setup.sub:SetWrap(560, "CENTER")
  setup.sub:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 40, -46)
  setup.sub:SetText("Build towers beside the roads and upgrade each along four paths. Hold sixty waves.")
  setup.map, setup.diff = lastMap, lastDiff
  setup.maps = {}
  for i, id in ipairs(TD.MAP_ORDER) do
    local M = TD.MAPS[id]
    local c = CreateFrame("Button", nil, setup.stage)
    c:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 14 + (i - 1) * 154, -76)
    c:SetSize(148, 176)
    c.bg = U.StonePanel(c, 0, 0, 148, 176, true, 0.75)
    c.name = NewText(c.bg, "game"); c.name:SetWrap(136, "CENTER"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -8)
    c.name:SetColors(YELLOW); c.name:SetText(M.name)
    -- a little picture of the roads
    local W, H = 124, 68
    U.Line(c.bg, 12, 28, W, H, 0.1, 0.16, 0.08, "ARTWORK")
    for _, pts in ipairs(M.roads) do
      for k = 1, #pts - 1 do
        local a, b = pts[k], pts[k + 1]
        local len = sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        for s = 0, len, 0.35 do
          local x = a[1] + (b[1] - a[1]) * s / len
          local y = a[2] + (b[2] - a[2]) * s / len
          if x >= 0 and y >= 0 and x <= 20 and y <= 11 then
            U.Line(c.bg, 12 + floor(x / 20 * (W - 3)), 28 + floor(y / 11 * (H - 3)), 3, 3, 0.62, 0.45, 0.24, "ARTWORK", 1)
          end
        end
      end
    end
    U.Line(c.bg, 12 + floor(M.hall.x / 20 * W) - 4, 28 + floor(M.hall.y / 11 * H) - 4, 8, 8, 0.97, 0.89, 0.13, "ARTWORK", 2)
    c.lanes = NewText(c.bg, "small"); c.lanes:SetWrap(136, "CENTER"); c.lanes:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -102)
    c.lanes:SetText(#M.roads == 1 and "One lane" or (#M.roads .. " lanes"))
    c.desc = NewText(c.bg, "small"); c.desc:SetWrap(132, "CENTER"); c.desc:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -114)
    c.desc:SetText(M.desc); c.desc:SetColors(GREY)
    c.best = NewText(c.bg, "small"); c.best:SetWrap(136, "CENTER"); c.best:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -150)
    c.key = NewText(c.bg, "small"); c.key:SetWrap(148, "CENTER"); c.key:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 0, -164)
    c.key:SetText("[" .. i .. "]")
    c.fn = function() setup.map = id; lastMap = id; ns.PlayUI("click"); setup:Refresh() end
    c:SetScript("OnClick", c.fn)
    setup.maps[i] = c
  end
  setup.diffs = {}
  for i, d in ipairs(TD.DIFF) do
    local b = WButton(setup.stage, "medium", d.name, function() setup.diff = i; lastDiff = i; ns.PlayUI("click"); setup:Refresh() end)
    b:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 52 + (i - 1) * 182, -266)
    setup.diffs[i] = b
  end
  setup.diffText = NewText(setup.stage, "game"); setup.diffText:SetWrap(560, "CENTER")
  setup.diffText:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 40, -300)
  setup.go = WButton(setup.stage, "large", "~!Start", function() ns.TD.Start(setup.map, setup.diff) end, "S")
  setup.go:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 208, -340)
  setup.back = WButton(setup.stage, "large", "~!Back", function() ns.ShowScreen("main") end, "B")
  setup.back:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 208, -376)
  setup.keys = NewText(setup.stage, "small"); setup.keys:SetWrap(560, "CENTER")
  setup.keys:SetPoint("TOPLEFT", setup.stage, "TOPLEFT", 40, -416)
  setup.keys:SetText("1-4 choose a map, D changes difficulty, Enter starts")
  function setup:Refresh()
    self:SetBackground("ui/Menu_background_without_title")
    for i, c in ipairs(self.maps) do
      local id = TD.MAP_ORDER[i]
      local on = id == self.map
      c.bg:Trim(on); c.bg.dim = on and 1 or 0.6; c.bg:Skin()
      local parts = {}
      for k = 1, 3 do local b = BestOf(id, k); parts[k] = b and tostring(b) or "-" end
      c.best:SetColors(BestOf(id, 1) and GREEN or GREY)
      c.best:SetText("Best " .. table.concat(parts, " / "))
    end
    for i, b in ipairs(self.diffs) do
      b:SetLabel(i == self.diff and ("> " .. TD.DIFF[i].name .. " <") or TD.DIFF[i].name)
      b:Skin()
    end
    self.diffText:SetText(TD.DIFF[self.diff].blurb)
    self.go:Skin(); self.back:Skin()
  end
end

local function BuildPlay()
  scr = Screen(K.menu(), nil)
  screens.td = scr
  scr:SetBackground(nil)
  local stage = scr.stage
  field = CreateFrame("Frame", nil, stage)
  field:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -TOP)
  field:SetSize(SW, FIELD_H)
  field:SetClipsChildren(true)
  local ground = CreateFrame("Frame", nil, field)
  ground:SetAllPoints(field)
  ground:SetFrameLevel(field:GetFrameLevel() + 1)
  field.tiles = {}
  for j = 0, 11 do
    for i = 0, 19 do
      local t = ground:CreateTexture(nil, "BACKGROUND")
      t:SetSize(32, 32); t:SetPoint("TOPLEFT", ground, "TOPLEFT", i * 32, -j * 32)
      field.tiles[#field.tiles + 1] = t
    end
  end
  field.edges = U.NewPool(ground, "BORDER")      -- the roads' edges
  field.chev = U.NewPool(ground, "ARTWORK")      -- the lane arrows
  local actors = CreateFrame("Frame", nil, field)
  actors:SetAllPoints(field)
  actors:SetFrameLevel(field:GetFrameLevel() + 3)
  field.warn = U.NewPool(actors, "BORDER", -4)
  field.ghost = U.NewPool(actors, "ARTWORK", 6)
  field.units = U.NewPool(actors, "ARTWORK")
  field.masks = U.NewPool(actors, "ARTWORK")
  field.fx = U.NewPool(actors, "OVERLAY")
  field.swing = U.NewPool(actors, "OVERLAY", -3)
  field.bars = U.NewPool(actors, "OVERLAY", 2)
  field.barsFg = U.NewPool(actors, "OVERLAY", 4)
  -- the label beside the tower you're placing
  local verdict = CreateFrame("Frame", nil, field)
  verdict:SetFrameLevel(field:GetFrameLevel() + 6)
  verdict.bg = verdict:CreateTexture(nil, "BACKGROUND"); verdict.bg:SetAllPoints(verdict); verdict.bg:SetColorTexture(0.05, 0.05, 0.05, 0.85)
  verdict.text = NewText(verdict, "small"); verdict.text:SetPoint("TOPLEFT", verdict, "TOPLEFT", 4, -3)
  verdict:Hide()
  field.verdict = verdict
  field:EnableMouse(true)
  field:SetScript("OnMouseDown", function(_, button)
    local x, y = CursorSpot()
    if x then FieldClick(x, y, button or "LeftButton", IsShiftKeyDown and IsShiftKeyDown()) end
  end)

  -- the top bar: the wave, lives, gold (and what the wave will pay), what's next, and the run's buttons
  hud = CreateFrame("Frame", nil, stage)
  hud:SetAllPoints(stage)
  hud:SetFrameLevel(stage:GetFrameLevel() + 10)
  hud.top = U.StonePanel(hud, 0, 0, SW, TOP)
  hud.wave = Label(hud.top, "game", 8, 5, ""); hud.wave:SetColors(YELLOW)
  U.Line(hud.top, 8, 21, 66, 2, 0.1, 0.1, 0.1, "ARTWORK")
  hud.waveBar = U.Line(hud.top, 8, 21, 1, 2, 0.85, 0.7, 0.23, "OVERLAY")
  hud.lives = Label(hud.top, "game", 86, 8, "")
  hud.goldIcon = hud.top:CreateTexture(nil, "ARTWORK")
  hud.goldIcon:SetSize(14, 14); hud.goldIcon:SetPoint("TOPLEFT", hud.top, "TOPLEFT", 140, -7)
  hud.gold = Label(hud.top, "game", 157, 8, ""); hud.gold:SetColors(YELLOW)
  hud.reward = NewText(hud.top, "small"); hud.reward:SetColors(GREEN)
  hud.next = NewText(hud.top, "small"); hud.next:SetWrap(150, "LEFT")
  hud.nextHover = CreateFrame("Frame", nil, hud.top)
  hud.nextHover:SetSize(156, 28)
  hud.nextHover.tipRight = true
  U.Hover(hud.nextHover, function() local t, c, b = WaveTip(); return t, c, b, true end)
  hud.toast = NewText(hud, "large"); hud.toast:SetWrap(SW, "CENTER"); hud.toast:SetPoint("TOPLEFT", hud, "TOPLEFT", 0, -150)
  hud.toast:Hide()
  panel = {}
  -- add to a frame's script, keeping what it already did
  local function Chain(f, ev, fn)
    local old = f:GetScript(ev)
    f:SetScript(ev, function(...) if old then old(...) end fn(...) end)
  end
  local function TopButton(x, w, label, fn, tip)
    local b = WButton(hud.top, "thin-small", label, fn)
    b:SetSize(w, 20); b:SetPoint("TOPLEFT", hud.top, "TOPLEFT", x, -4)
    if tip then
      U.Hover(b, function() return tip[1], nil, tip[2], true end)
      Chain(b, "OnLeave", function(self) self.hover = nil; self:Skin() end)
    end
    return b
  end
  panel.start = TopButton(388, 86, "Start wave", function() ns.TD.Go() end, {"Start the next wave (Space)", "Hover over the wave text to see what's coming."})
  panel.auto = TopButton(480, 64, "Auto off", function()
    local R = Run(); if not R then return end
    R.auto = not R.auto or nil
    panel.auto:SetLabel(R.auto and "Auto on" or "Auto off")
  end, {"Auto (A)", "Starts each wave as soon as the last one is cleared."})
  panel.speed = TopButton(550, 30, "1x", function()
    local R = Run(); if not R then return end
    R.speed = R.speed == 2 and 1 or 2
    panel.speed:SetLabel(R.speed .. "x")
  end, {"Speed (F)", "Normal or double speed."})
  panel.menu = TopButton(586, 50, "Menu", function() TogglePause() end, {"Menu (Esc)", "Pause, or leave the run."})

  -- the bottom panel: the build tray (tabs, cards, info card), or the selected tower
  local box = U.StonePanel(hud, 0, SH - PANEL_H, SW, PANEL_H)
  panel.box = box
  local function Frame(parent, x, y, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y); f:SetSize(w, h)
    return f
  end
  -- a dark card with a thin edge (gold when it's the one you're on)
  local function Card(f, a)
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(f); f.bg:SetColorTexture(0.06, 0.06, 0.06, a or 0.7)
    f.edges = {}
    for i, pt in ipairs({{"TOPLEFT", "TOPRIGHT", 0, 1}, {"BOTTOMLEFT", "BOTTOMRIGHT", 0, 1}, {"TOPLEFT", "BOTTOMLEFT", 1, 0}, {"TOPRIGHT", "BOTTOMRIGHT", 1, 0}}) do
      local e = f:CreateTexture(nil, "BORDER")
      e:SetPoint(pt[1], f, pt[1]); e:SetPoint(pt[2], f, pt[2])
      if pt[3] == 1 then e:SetWidth(1) else e:SetHeight(1) end
      f.edges[i] = e
    end
    function f:SetEdge(c)
      for _, e in ipairs(self.edges) do
        if c then e:SetColorTexture(c[1], c[2], c[3], 1) else e:SetColorTexture(0.35, 0.35, 0.35, 1) end
      end
    end
    f:SetEdge(nil)
    return f
  end

  -- the tray
  local tray = Frame(box, 0, 0, SW, PANEL_H)
  panel.tray = tray
  panel.tabs = {}
  for i, t in ipairs(TABS) do
    local b = Card(CreateFrame("Button", nil, tray), 0.8)
    b:SetPoint("TOPLEFT", tray, "TOPLEFT", 6 + (i - 1) * 73, -4); b:SetSize(70, 16)
    b.label = NewText(b, "small"); b.label:SetWrap(66, "CENTER"); b.label:SetPoint("TOP", b, "TOP", 0, -4)
    b.label:SetText(t.name .. "  " .. i)
    function b:SetOn(on)
      self.on = on
      self.bg:SetColorTexture(on and 0.55 or 0.06, on and 0.45 or 0.06, on and 0.08 or 0.06, on and 1 or 0.8)
      self:SetEdge(on and YELLOW or nil)
      self.label:SetColors(on and WHITE or YELLOW)
    end
    b.fn = function() tab = i; hoverLine = nil; RefreshPanel() end
    b:SetScript("OnClick", function() ns.PlayUI("click"); b.fn() end)
    panel.tabs[i] = b
  end
  panel.cards = {}
  for i = 1, 5 do
    local c = Card(CreateFrame("Button", nil, tray))
    c:SetSize(100, 84)
    local K = 0.7
    c.icon = IconSlot(c, 3 / K, 3 / K); c.icon:SetScale(K); c.icon:Show()
    c.price = NewText(c, "game"); c.price:SetPoint("TOPLEFT", c, "TOPLEFT", 37, -6)
    c.name = NewText(c, "small"); c.name:SetPoint("TOPLEFT", c, "TOPLEFT", 3, -32); c.name:SetColors(YELLOW)
    c.role = NewText(c, "small"); c.role:SetColors(GREY)
    c.fn = function() StartPlacing(c.line) end
    c:SetScript("OnClick", c.fn)
    c:SetScript("OnEnter", function() hoverLine = c.line; RefreshPanel() end)
    c:SetScript("OnLeave", function() if hoverLine == c.line then hoverLine = nil end; RefreshPanel() end)
    c:Hide()
    panel.cards[i] = c
  end
  panel.build = panel.cards   -- (older name, kept for keys and tests)
  local info = Card(Frame(tray, 456, 6, 178, 100))
  info.title = NewText(info, "game"); info.title:SetWrap(170, "LEFT"); info.title:SetPoint("TOPLEFT", info, "TOPLEFT", 5, -4)
  info.title:SetColors(YELLOW)
  info.body = NewText(info, "small"); info.body:SetWrap(168, "LEFT"); info.body:SetPoint("TOPLEFT", info, "TOPLEFT", 5, -20)
  panel.info = info

  -- the selected tower: who it is, then its four paths
  local tower = Frame(box, 0, 0, SW, PANEL_H)
  panel.tower = tower
  tower:Hide()
  local L = Card(Frame(tower, 4, 4, 160, 104))
  panel.left = L
  local K = 0.8
  L.icon = IconSlot(L, 4 / K, 4 / K); L.icon:SetScale(K); L.icon:Show()
  panel.icon = L.icon
  U.Hover(L.icon, function() if sel then return StatsTip(sel) end end)
  L.name = NewText(L, "game"); L.name:SetWrap(112, "LEFT"); L.name:SetPoint("TOPLEFT", L, "TOPLEFT", 44, -5); L.name:SetColors(YELLOW)
  panel.name = L.name
  L.sub = NewText(L, "small"); L.sub:SetWrap(112, "LEFT"); L.sub:SetColors(GREY)
  L.stats = NewText(L, "small"); L.stats:SetWrap(152, "LEFT"); L.stats:SetPoint("TOPLEFT", L, "TOPLEFT", 5, -38)
  L.record = NewText(L, "small"); L.record:SetWrap(152, "LEFT"); L.record:SetPoint("TOPLEFT", L, "TOPLEFT", 5, -70)
  L.record:SetColors(GREEN)
  panel.sell = WButton(L, "thin-small", "Sell", DoSell, "S")
  panel.sell:SetSize(74, 18); panel.sell:SetPoint("TOPLEFT", L, "TOPLEFT", 82, -83)
  U.Hover(panel.sell, function() return "Sell (S)", nil, "Get back three quarters of what you spent on it." end)
  panel.target = WButton(L, "thin-small", "First", function()
    if sel then TD.CycleTarget(sel); ns.PlayUI("click"); RefreshPanel() end
  end)
  panel.target:SetSize(74, 18); panel.target:SetPoint("TOPLEFT", L, "TOPLEFT", 4, -83)
  U.Hover(panel.target, function() return "Aim (Tab)", nil, "What this tower shoots at first: First, Last, Strongest, Fastest or Flyers." end)
  panel.cols = {}
  for p = 1, 4 do
    local c = Card(Frame(tower, 168 + (p - 1) * 117, 4, 113, 104))
    c.name = NewText(c, "small"); c.name:SetWrap(90, "LEFT"); c.name:SetPoint("TOPLEFT", c, "TOPLEFT", 5, -4); c.name:SetColors(YELLOW)
    c.key = NewText(c, "small"); c.key:SetWrap(16, "RIGHT"); c.key:SetPoint("TOPRIGHT", c, "TOPRIGHT", -4, -4); c.key:SetColors(GREY)
    c.key:SetText(tostring(p))
    c.pips = {}
    for k = 1, 5 do c.pips[k] = U.Line(c, 5 + (k - 1) * 21, 14, 19, 4, 0.3, 0.3, 0.3, "ARTWORK") end
    c.has = NewText(c, "small"); c.has:SetWrap(104, "LEFT"); c.has:SetPoint("TOPLEFT", c, "TOPLEFT", 5, -21); c.has:SetColors(GREY)
    c.box = U.Line(c, 3, 32, 107, 49, 0.02, 0.02, 0.02, "BORDER"); c.box:SetAlpha(0.85)
    c.next = NewText(c, "game"); c.next:SetWrap(101, "LEFT"); c.next:SetPoint("TOPLEFT", c, "TOPLEFT", 6, -35)
    c.what = NewText(c, "small"); c.what:SetWrap(101, "LEFT"); c.what:SetColors(WHITE)
    c.buy = WButton(c, "thin-small", "", function() DoUpgrade(p) end)
    c.buy:SetSize(105, 18); c.buy:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -83)
    -- pointing at a path shows its next tier in full, and the field shows the reach it would give
    local function enter(self) hoverPath = p; if sel then return TierTip(sel, p) end end
    local function leave(self) if hoverPath == p then hoverPath = nil end; U.HideTip() end
    c.hover = CreateFrame("Frame", nil, c); c.hover:SetAllPoints(c)
    U.Hover(c.hover, enter); c.hover:SetScript("OnLeave", leave)
    U.Hover(c.buy, enter)
    c.buy:SetScript("OnLeave", function(self) leave(self); self.hover = nil; self:Skin() end)
    c.buy:SetFrameLevel(c.hover:GetFrameLevel() + 2)   -- above the card's hover area, so it gets the click
    c:Hide()
    panel.cols[p] = c
  end

  -- the end of a run
  ended = U.Overlay(stage, 440, 236)
  ended.stats = {}
  for i = 1, 3 do
    local x = 74 + (i - 1) * 146
    local v = Label(ended.panel, "large", x, 52, "", "CENTER"); v:SetColors(YELLOW)
    local c = Label(ended.panel, "small", x, 78, "", "CENTER")
    ended.stats[i] = {v, c}
  end
  ended.where = NewText(ended.panel, "game"); ended.where:SetWrap(420, "CENTER")
  ended.where:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 10, -98)
  ended.news = NewText(ended.panel, "game"); ended.news:SetWrap(420, "CENTER")
  ended.news:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 10, -118)
  ended.news:SetColors(GREEN)
  ended.endless = WButton(ended.panel, "medium", "Play on: ~!Endless", function()
    local R = Run(); if not R then return end
    TD.Continue(R); ended:Hide()
  end, "E")
  ended.endless:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 138, -146)
  ended.again = WButton(ended.panel, "medium", "~!Play Again", function() local R = Run(); ns.TD.Start(R and R.map or lastMap, R and R.diff or lastDiff) end, "P")
  ended.again:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 46, -190)
  ended.menu = WButton(ended.panel, "medium", "~!Menu", Leave, "M")
  ended.menu:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 230, -190)

  pauseO = U.Overlay(stage, 300, 150)
  pauseO.title:SetText("Paused")
  pauseO.resume = WButton(pauseO.panel, "medium", "~!Resume", function() TogglePause(false) end, "R")
  pauseO.resume:SetPoint("TOPLEFT", pauseO.panel, "TOPLEFT", 68, -56)
  pauseO.quit = WButton(pauseO.panel, "medium", "~!Leave the Run", function()
    local R = Run()
    if R then R.paused = nil; R.over = "defeat"; pauseO:Hide(); ShowEnd(R) end
  end, "L")
  pauseO.quit:SetPoint("TOPLEFT", pauseO.panel, "TOPLEFT", 68, -96)

  scr:SetScript("OnHide", function() U.HideTip() end)
  function scr:Tick(dt) ns.TD.Frame(dt) end
end

---------------------------------------------------------------------------
-- the run
---------------------------------------------------------------------------
local SetupRunScreen
function TD.Start(map, diff)
  map, diff = map or lastMap, diff or lastDiff
  lastMap, lastDiff = map, diff
  TD.run = TD.NewRun(floor((GetTime and GetTime() or 0) * 1000) % 2147483647, diff, map)
  DB().tdSave = nil
  SetupRunScreen()
end

-- the hooks and the screen for the run in TD.run (a new one, or one brought back)
SetupRunScreen = function()
  sel, placing, toastT = nil, nil, nil
  TD.OnBoss = function(_, b)
    Toast(b.name .. " comes!", RED, 2.5)
    if ns.PlaySoundGroup then ns.PlaySoundGroup("explosion", false, 0.2, nil, 2) end
  end
  TD.OnLeak = function()
    if ns.PlaySoundGroup then ns.PlaySoundGroup("basic human voices dead", false, 0.3) end
  end
  TD.OnKill = function(_, e)
    if ns.PlaySoundGroup then ns.PlaySoundGroup(e.unit:find("skeleton") and "skeleton-dead" or "basic orc voices dead", false, 0.15) end
  end
  TD.OnWave = function(_, n, traits)
    if n % 10 == 0 then return end
    local names = {}
    for _, id in ipairs(TD.TRAIT_ORDER) do if traits and traits[id] then names[#names + 1] = TD.TRAITS[id].name end end
    Toast("Wave " .. n .. (#names > 0 and (": " .. table.concat(names, ", ")) or ""), YELLOW, 1.4)
  end
  ns.uiRaceOverride = TD.run.foeRace == "orc" and "human" or "orc"
  ended:Hide(); pauseO:Hide(); hud.toast:Hide()
  hud.top:Skin(); panel.box:Skin(); ended.panel:Skin(); pauseO.panel:Skin()
  for _, b in ipairs({panel.sell, panel.target, panel.start, panel.auto, panel.speed, panel.menu,
                      ended.endless, ended.again, ended.menu, pauseO.resume, pauseO.quit}) do b:Skin() end
  for _, c in ipairs(panel.cols) do c.buy:Skin() end
  panel.speed:SetLabel("1x"); panel.auto:SetLabel("Auto off")
  hoverLine, hoverPath = nil, nil
  hud.goldSet = nil
  DrawGround(TD.run)
  U.TipTo(scr.stage)
  ns.ShowScreen("td")
  RefreshPanel()
  if ns.StartPlaylist then ns.StartPlaylist(ns.uiRaceOverride) end
end

-- the window closing (a flight landing, Esc, logging out): pause the run and save it.
-- Mid-wave the save is the wave's start. True when there was a run to keep.
function TD.PutAway()
  local R = TD.run
  if not R or R.over then return false end
  TogglePause(true)
  DB().tdSave = TD.SaveState(R)
  DB().lastMode = "td"
  return true
end
function TD.CanResume()
  return (TD.run and not TD.run.over) or DB().tdSave ~= nil
end
-- back to the run, paused: the one still in memory if there is one, else the saved one
function TD.Resume()
  local R = TD.run
  if not (R and not R.over) then
    R = TD.Restore(DB().tdSave)
    if not R then DB().tdSave = nil; return false end
    TD.run = R
    lastMap, lastDiff = R.map, R.diff
    SetupRunScreen()
    if R.auto then panel.auto:SetLabel("Auto on") end
  else
    ns.uiRaceOverride = R.foeRace == "orc" and "human" or "orc"
    ns.ShowScreen("td")
    if ns.StartPlaylist then ns.StartPlaylist(ns.uiRaceOverride) end
  end
  TogglePause(true)
  return true
end

-- Start Wave
function TD.Go()
  local R = Run()
  if not R or R.over then return end
  if TD.StartWave(R) then ns.PlayUI("click") end
end

local panelAcc = 0
function TD.Frame(dt)
  local R = Run()
  if not R then return end
  local gold, wasOver = R.gold, R.over
  TD.Tick(R, dt)
  if R.over and not wasOver and not ended:IsShown() then ShowEnd(R) end
  DrawWorld(R)
  if not hud.goldSet then hud.goldSet = PaintFrame(hud.goldIcon, "ui/gold,wood,oil,mana", 0) or hud.goldIcon:SetColorTexture(1, 0.85, 0, 1) or true end
  hud.wave:SetText(R.endless and ("Wave " .. R.wave) or ("Wave %d / %d"):format(R.wave, TD.LAST_WAVE))
  hud.waveBar:SetWidth(max(1, 66 * min(1, R.wave / TD.LAST_WAVE)))
  hud.lives:SetText("Lives " .. R.lives)
  hud.lives:SetColors(R.lives <= 5 and RED or WHITE)
  hud.gold:SetText(tostring(R.gold))
  -- lay the readouts out left to right by their widths
  local x = 8 + max(hud.wave:Width(), 66) + 12
  if hud.livesX ~= x then hud.livesX = x; hud.lives:SetPoint("TOPLEFT", hud.top, "TOPLEFT", x, -8) end
  x = x + hud.lives:Width() + 12
  if hud.goldX ~= x then
    hud.goldX = x
    hud.goldIcon:SetPoint("TOPLEFT", hud.top, "TOPLEFT", x, -7)
    hud.gold:SetPoint("TOPLEFT", hud.top, "TOPLEFT", x + 17, -8)
  end
  hud.reward:SetPoint("TOPLEFT", hud.top, "TOPLEFT", x + 17 + hud.gold:Width() + 14, -10)
  hud.reward:SetText("+" .. TD.WaveReward(R, (TD.WaveRunning(R) and R.wave or R.wave + 1)))
  local waiting = not TD.WaveRunning(R)
  if hud.nextFor ~= R.wave .. (waiting and "w" or "r") then
    hud.nextFor = R.wave .. (waiting and "w" or "r")
    hud.next:SetColors(waiting and GREEN or GREY)
    hud.next:SetText(NextSummary(R))
  end
  -- the next-wave line takes the room between the gold and the buttons
  local nx = hud.goldX + 31 + hud.gold:Width() + hud.reward:Width() + 12
  if hud.nextX ~= nx then
    hud.nextX = nx
    hud.next:SetWrap(382 - nx, "LEFT"); hud.next:SetPoint("TOPLEFT", hud.top, "TOPLEFT", nx, -10)
    hud.nextHover:SetPoint("TOPLEFT", hud.top, "TOPLEFT", nx - 4, 0); hud.nextHover:SetWidth(386 - nx)
  end
  if toastT then toastT = toastT - dt; if toastT <= 0 then toastT = nil; hud.toast:Hide() end end
  -- the panel follows the gold (prices go red and back)
  panelAcc = panelAcc + dt
  if gold ~= R.gold or panelAcc > 0.5 then panelAcc = 0; RefreshPanel() end
end

---------------------------------------------------------------------------
-- keys
---------------------------------------------------------------------------
function TD.Key(key, down)
  if setup and setup:IsShown() then
    if not down then return false end
    if key == "ESCAPE" then ns.ShowScreen("main"); return true end
    local n = tonumber(key)
    if n and setup.maps[n] then setup.maps[n].fn(); return true end
    if key == "D" then setup.diffs[setup.diff % 3 + 1].fn(); return true end
    if key == "ENTER" then setup.go.fn(); return true end
    for _, b in ipairs({setup.go, setup.back}) do if b.hotkey == key then b.fn(); return true end end
    return false
  end
  if not (scr and scr:IsShown()) then return false end
  if not down then return true end
  local R = Run()
  if not R then return true end
  if ended:IsShown() then
    for _, b in ipairs({ended.again, ended.menu, ended.endless}) do if b:IsShown() and b.hotkey == key then b.fn(); return true end end
    if key == "ESCAPE" or key == "ENTER" then Leave() end
    return true
  end
  if pauseO:IsShown() then
    if key == "ESCAPE" then TogglePause(false); return true end
    for _, b in ipairs({pauseO.resume, pauseO.quit}) do if b.hotkey == key then b.fn(); return true end end
    return true
  end
  if key == "ESCAPE" then
    if placing then placing = nil; RefreshPanel() elseif sel then Select(nil) else TogglePause(true) end
    return true
  end
  if key == "SPACE" then TD.Go(); return true end
  if key == "F" then panel.speed.fn(); return true end
  if key == "A" then panel.auto.fn(); return true end
  if sel then
    if key == "TAB" and panel.target:IsShown() then panel.target.fn(); return true end
    if key == "S" then DoSell(); return true end
    local p = tonumber(key)
    if p and p >= 1 and p <= 4 then DoUpgrade(p); return true end
  else
    local n = tonumber(key)
    if n and panel.tabs[n] then panel.tabs[n].fn(); return true end
  end
  return key ~= "F11"
end

function ns.BuildTD()
  U = ns.SURVUI
  if not U then return end
  BuildSetup()
  BuildPlay()
  ns.Debug.td = function()
    return {setup = setup, screen = scr, hud = hud, panel = panel, ended = ended, pause = pauseO, field = field,
      select = Select, sel = function() return sel end, placing = function() return placing end,
      click = FieldClick, place = StartPlacing, refresh = RefreshPanel}
  end
end
---------------------------------------------------------------------------
-- putting a run away when the window closes, and bringing it back when it opens
---------------------------------------------------------------------------
-- the window closing: pause and save the Hold the Line or Survivors run on screen (true if there was one)
function ns.PutAwayRuns()
  if screens.td and screens.td:IsShown() then return TD.PutAway() end
  if screens.surv and screens.surv:IsShown() and ns.SURV.PutAway then return ns.SURV.PutAway() end
  return false
end
function ns.CanResumeRun()
  local m = DB().lastMode
  if m == "td" then return TD.CanResume() end
  if m == "surv" then return ns.SURV.CanResume and ns.SURV.CanResume() end
  return false
end
function ns.ResumeRun()
  local m = DB().lastMode
  if m == "td" then return TD.Resume() end
  if m == "surv" then return ns.SURV.Resume and ns.SURV.Resume() end
  return false
end

end)()
