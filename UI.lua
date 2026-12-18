-- TidesAloft: WoW UI layer (rendering, input, command card, menus, briefings, flight hook)
local ADDON, ns = ...
local R, T = ns.R, ns.T
local floor, min, max, abs, ceil = math.floor, math.min, math.max, math.abs, math.ceil
local tinsert = table.insert

local TS = 32                  -- tile size in pixels
local MM = 128                 -- minimap size (Warcraft II: 128x128 at 24,26)

local main, view, world, fogFrame, overlayLayer, minimap, menu
local gameMenu, objDialog, saveDialog, edgeDir, UpdatePanel
local clickFlash             -- {unit=, t=} the unit you just right-clicked blinks
local viewW, viewH = 640, 416
local zoom = 1
local vw, vh = viewW, viewH
local tiles, fogTiles = {}, {}
local pools = {}
local sel = {}
local groups = {}
local placing                  -- unit type being placed
local targeting                -- {act=..., spell=...} while waiting for a map click
local cardLevel = 0
local drag, pan
local camPX, camPY = 0, 0
local lastCamX, lastCamY, tileKey, fogKey
local keysHeld = {}
local rendered = {}
local assets
local G

local function DB() return TidesAloftDB end
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Tides Aloft:|r " .. msg) end

---------------------------------------------------------------------------
-- texture pools
---------------------------------------------------------------------------
local function Pool(name, parent, layer, sub)
  local p = {free = {}, used = {}, parent = parent, layer = layer, sub = sub or 0}
  pools[name] = p
  return p
end
local function Take(p)
  local t = table.remove(p.free)
  if not t then t = p.parent:CreateTexture(nil, p.layer, nil, p.sub) end
  t:Show()
  return t
end
local function Give(p, t)
  t:Hide()
  t:ClearAllPoints()
  t:SetVertexColor(1, 1, 1, 1)
  t:SetAlpha(1)
  t.path, t.l, t.r, t.tp, t.b, t.sub, t.px, t.py, t.w, t.a, t.fl, t.vc = nil -- luacheck: ignore 532 (all cleared)
  p.free[#p.free + 1] = t
end
local function Acquire(p)
  local t = Take(p)
  p.used[#p.used + 1] = t
  return t
end
local function ReleaseAll(p)
  for i = #p.used, 1, -1 do
    Give(p, p.used[i])
    p.used[i] = nil
  end
end

---------------------------------------------------------------------------
-- sprites
---------------------------------------------------------------------------
local function Sprite(path) return path and assets.sprites[path] end

local SpriteFor
do
local function SiteSprite(e)
  local ts = G.tileset
  local race = e.k.race == 1 and "orc" or "human"
  local base = e.kind:match("(%a+)$")
  local cands
  if e.k.platform then
    cands = {"tilesets/" .. ts .. "/" .. race .. "/buildings/oil_well_construction_site",
             "tilesets/" .. ts .. "/" .. race .. "/buildings/oil_platform_construction_site",
             "tilesets/summer/" .. race .. "/buildings/oil_well_construction_site"}
  elseif base == "shipyard" or base == "foundry" or base == "refinery" then
    cands = {"tilesets/" .. ts .. "/" .. race .. "/buildings/" .. base .. "_construction_site",
             race .. "/buildings/" .. base .. "_construction_site"}
  else
    cands = {"tilesets/" .. ts .. "/neutral/buildings/land_construction_site", "neutral/buildings/land_construction_site"}
  end
  for _, c in ipairs(cands) do if assets.sprites[c] then return assets.sprites[c] end end
end

local function RubbleSprite(e)
  if e.corpse then return Sprite(e.k.file) end
  local name = (e.k.size or 1) >= 3 and "destroyed_site" or "small_destroyed_site"
  return Sprite("tilesets/" .. G.tileset .. "/neutral/buildings/" .. name) or Sprite("tilesets/summer/neutral/buildings/" .. name)
end

-- your own hero sheet that secretart.py noted for a lore unit (a lore.txt in its folder, kept on your PC)
function ns.LoreArt(kind)
  local all = TidesAloftData and TidesAloftData.secretArt or {}
  local id = ns.LORE_ART and ns.LORE_ART[kind]   -- (Campaigns/LoreArt.lua: the links shared through the repo)
  if id and all[id] and all[id].sheet then return all[id].sheet end
  for _, art in pairs(all) do
    if art.sheet and type(art.lore) == "table" then
      for _, l in ipairs(art.lore) do if l == kind then return art.sheet end end
    end
  end
end

SpriteFor = function(e)
  local k = e.k
  if e.rubble then return RubbleSprite(e) end
  if k.building and e.building and e.progress < 0.5 then return SiteSprite(e) end
  if e.carry and k.gatherBy[e.carry] and k.gatherBy[e.carry].file then
    local s = Sprite(k.gatherBy[e.carry].file)
    if s then return s end
  end
  if k.files then
    local s = Sprite(k.files[G.tileset]) or Sprite(k.files.summer)
    if s then return s end
  end
  -- (a lore campaign's unit: its own sheet, else one of your private hero sheets noted for it, else its stand-in)
  return Sprite(k.file) or ns.LoreArt(e.kind) or Sprite(k.standin)
end
end

local SetFrame
do
local function PageFor(sp, f)
  local row = floor(f / sp.cols)
  local page = sp.pages[1]
  if #sp.pages > 1 then
    for i = 1, #sp.pages do
      local pg = sp.pages[i]
      if row >= pg.row0 and row < pg.row0 + pg.rows then page = pg end
    end
  end
  return page, row
end

-- a tile's texture and corners: from the sharper pages when the game is using them
ns.TEXF = ns.TEXF or "NEAREST"
function ns.TileUV(ts, g, inset)
  local col, row = g % 16, floor(g / 16)
  local d = inset or 0
  local tw, th, path, r0 = ts.tw, ts.th, ts.path, 0
  if ts.pages then
    for _, p in ipairs(ts.pages) do
      if row >= p.row0 and row < p.row0 + p.rows then tw, th, path, r0 = p.tw, p.th, p.path, p.row0 break end
    end
  end
  row = row - r0
  return path, (col * 32 + d) / tw, ((col + 1) * 32 - d) / tw, (row * 32 + d) / th, ((row + 1) * 32 - d) / th
end

-- show frame f of sprite sp on texture t (and its team-colour mask on m)
SetFrame = function(t, sp, f, mirror, m)
  f = max(0, min(f, sp.count - 1))
  local page, row = PageFor(sp, f)
  local col = f % sp.cols
  if row >= page.row0 + page.rows then row = page.row0 + page.rows - 1 end
  local x0, y0 = col * sp.fw, (row - page.row0) * sp.fh
  local l, r = x0 / page.tw, (x0 + sp.fw) / page.tw
  local tp, b = y0 / page.th, (y0 + sp.fh) / page.th
  if mirror then l, r = r, l end
  -- a pooled texture may have shown another sprite last frame: a new file, or any changed edge, sets all four
  if t.path ~= page.path then t:SetTexture(page.path, nil, nil, ns.TEXF); t.path = page.path; t.l = nil end
  if t.l ~= l or t.tp ~= tp or t.r ~= r or t.b ~= b then t:SetTexCoord(l, r, tp, b); t.l, t.r, t.tp, t.b = l, r, tp, b end
  if m then
    if page.mask then
      if m.path ~= page.mask then m:SetTexture(page.mask, nil, nil, ns.TEXF); m.path = page.mask; m.l = nil end
      if m.l ~= l or m.tp ~= tp or m.r ~= r or m.b ~= b then m:SetTexCoord(l, r, tp, b); m.l, m.r, m.tp, m.b = l, r, tp, b end
      m:Show()
    else
      m:Hide()
    end
  end
end
end

local function IconSprite()
  return assets.icons[G and G.tileset or "summer"] or assets.icons.summer
end

---------------------------------------------------------------------------
-- coordinates / camera
---------------------------------------------------------------------------
local function CursorInView()
  local x, y = GetCursorPosition()
  local s = view:GetEffectiveScale()
  return x / s - view:GetLeft(), view:GetTop() - y / s
end
local function ViewToMap(px, py)
  return (camPX + px / zoom) / TS, (camPY + py / zoom) / TS
end
local function ClampCam()
  camPX = max(0, min(camPX, G.w * TS - vw))
  camPY = max(0, min(camPY, G.h * TS - vh))
end
function ns.InView(x, y)
  local px, py = x * TS, y * TS
  return px >= camPX - TS and px <= camPX + vw + TS and py >= camPY - TS and py <= camPY + vh + TS
end
local function CenterOn(tx, ty)
  camPX, camPY = tx * TS - vw / 2, ty * TS - vh / 2
  ClampCam()
end

-- the game as it stands, camera included, ready to keep (nil if there's nothing to keep)
local function Snapshot()
  if not (G and not G.over and G.w) then return nil end
  G.camX, G.camY = (camPX + vw / 2) / TS, (camPY + vh / 2) / TS
  return ns.SaveGame()
end

---------------------------------------------------------------------------
-- terrain + fog
---------------------------------------------------------------------------
local function PlaceWorld()
  camPX, camPY = floor(camPX + 0.5), floor(camPY + 0.5)
  if camPX ~= lastCamX or camPY ~= lastCamY then
    world:ClearAllPoints()
    world:SetPoint("TOPLEFT", view, "TOPLEFT", -camPX, camPY)
    lastCamX, lastCamY = camPX, camPY
  end
end

local DrawTiles
do
-- fog: each tile shows one of 16 rounded shapes for black (never seen) and
-- one for dimmed (seen before, out of sight now), picked from which of its four
-- corners touch such ground, so the edges run smoothly from tile to tile
local FOG_TEX = "Interface\\AddOns\\TidesAloft\\Media\\fog"
local FOG_DIM = 0.5
local function Unseen(x, y)
  if x < 0 or y < 0 or x >= G.w or y >= G.h then return nil end
  return not G.explored[y * G.w + x + 1]
end
local function Dim(x, y)
  if x < 0 or y < 0 or x >= G.w or y >= G.h then return nil end
  return (G.vis[y * G.w + x + 1] or 0) <= 0
end
local function Corner(f, x, y)       -- the corner at the top-left of tile x, y
  return f(x - 1, y - 1) or f(x, y - 1) or f(x - 1, y) or f(x, y)
end
local function FogCode(f, x, y)
  return (Corner(f, x, y) and 1 or 0) + (Corner(f, x + 1, y) and 2 or 0)
       + (Corner(f, x + 1, y + 1) and 4 or 0) + (Corner(f, x, y + 1) and 8 or 0)
end
-- the shapes sheet: 16 per row, row 0 for black (firm edge), row 1 for
-- dimmed (soft edge), as Remastered draws them
-- rows 2 and 3 are the original DOS look: hard edges and a checkerboard for
-- dimmed ground, drawn pixel for pixel (Options -> Fog Style)
local function SetFogShape(t, code, a, band)
  if code == 0 then
    if t.code ~= 0 then t.code = 0; t:Hide() end
    return
  end
  local style = DB().fogStyle
  local classic = style ~= "smooth"
  if classic then
    -- out of sight: the dithered style uses the checkerboard row as is; the
    -- classic one darkens evenly with the solid shape (no grain)
    if band == 1 and style == "dither" then band, a = 3, 1 else band = 2 end
  end
  if t.code ~= code or t.band ~= band then
    t.code, t.band = code, band
    if t.classic ~= classic then
      t.classic = classic
      t:SetTexture(FOG_TEX, nil, nil, classic and "NEAREST" or "LINEAR")
    end
    local e, v = 0.5 / 1024, band * 0.25
    t:SetTexCoord(code / 16 + e, (code + 1) / 16 - e, v + 0.5 / 256, v + 0.25 - 0.5 / 256)
    t:Show()
  end
  if t.a ~= a then t.a = a; t:SetAlpha(a) end
end

function ns.RedrawFog() fogKey = nil end

DrawTiles = function(force)
  local bx, by = floor(camPX / TS), floor(camPY / TS)
  local cols, rows = ceil(vw / TS) + 1, ceil(vh / TS) + 1
  local key = bx .. ":" .. by .. ":" .. cols .. ":" .. rows
  local fkey = key .. ":" .. (G.fogVersion or 0)
  local retile = force or key ~= tileKey or G.mapDirty
  local refog = retile or fkey ~= fogKey
  if not retile and not refog then return end
  local ts = assets.tilesets[G.tileset]
  local fog = G.fog
  local n = 0
  for j = 0, rows - 1 do
    for i = 0, cols - 1 do
      n = n + 1
      local tx, ty = bx + i, by + j
      local inside = tx < G.w and ty < G.h
      local t = tiles[n]
      if not t then t = world:CreateTexture(nil, "BACKGROUND"); t:SetSize(TS + 0.6, TS + 0.6); tiles[n] = t end
      local q = fogTiles[n]
      if not q then
        q = {}
        for k = 1, 2 do         -- 1 dimmed, 2 black (drawn over it)
          local f = fogFrame:CreateTexture(nil, "OVERLAY", nil, k)
          f:SetTexture(FOG_TEX)
          -- no overlap: half-dark pieces that overlap draw darker lines along
          -- the tile edges, so each piece meets the next on the same edge
          if f.SetSnapToPixelGrid then f:SetSnapToPixelGrid(false); f:SetTexelSnappingBias(0) end
          f:Hide()
          f.code, f.a = 0, -1
          q[k] = f
        end
        fogTiles[n] = q
      end
      if retile then
        if inside then
          local g = G.gfx[ty * G.w + tx + 1]
          local tp, l, r, tt, b = ns.TileUV(ts, g)
          if t.path ~= tp then t:SetTexture(tp, nil, nil, ns.TEXF); t.path = tp end
          t:SetTexCoord(l, r, tt, b)
          t:ClearAllPoints()
          t:SetPoint("TOPLEFT", world, "TOPLEFT", tx * TS, -ty * TS)
          t:Show()
          for k = 1, 2 do
            q[k]:ClearAllPoints()
            q[k]:SetPoint("TOPLEFT", world, "TOPLEFT", tx * TS, -ty * TS)
            q[k]:SetPoint("BOTTOMRIGHT", world, "TOPLEFT", (tx + 1) * TS, -(ty + 1) * TS)
          end
        else
          t:Hide()
        end
      end
      if inside and fog then
        SetFogShape(q[1], FogCode(Dim, tx, ty), FOG_DIM, 1)
        SetFogShape(q[2], FogCode(Unseen, tx, ty), 1, 0)
      else
        SetFogShape(q[1], 0); SetFogShape(q[2], 0)
      end
    end
  end
  for i = n + 1, #tiles do
    tiles[i]:Hide()
    if fogTiles[i] then for k = 1, 2 do SetFogShape(fogTiles[i][k], 0) end end
  end
  tileKey, fogKey = key, fkey
  G.mapDirty = nil
end
end

---------------------------------------------------------------------------
-- units
---------------------------------------------------------------------------
local function IsSelected(e)
  for i = 1, #sel do if sel[i] == e then return true end end
  return false
end

local function PoolOf(e)
  if e.k.layer == "air" then return pools.air, pools.airm end
  if e.k.building or e.rubble then return pools.bld, pools.bldm end
  return pools.units, pools.unitsm
end

local function DropTexture(e)
  if e.tex then
    local p, pm = PoolOf(e)
    Give(p, e.tex)
    if e.mtex then Give(pm, e.mtex) end
    e.tex, e.mtex = nil, nil
  end
  rendered[e] = nil
end

local function DrawUnit(e)
  local k = e.k
  local sp = SpriteFor(e)
  local t = e.tex
  if not t then
    local p, pm = PoolOf(e)
    t = Take(p)
    e.tex = t
    e.mtex = Take(pm)
    rendered[e] = true
  end
  local m = e.mtex
  if sp then
    local f, mirror = 0, false
    if k.building or e.rubble then
      if e.corpse then
        local d = e.dir or 4
        local col = d
        if d > 4 then col, mirror = 8 - d, true end
        f = ns.AnimFrame(e) + (sp.cols == 5 and col or 0)
        if sp.cols ~= 5 then mirror = false end
      elseif e.rubble then f = ns.AnimFrame(e)     -- fresh rubble, then settled (Wargus destroyed-place)
      elseif e.building then
        if e.progress < 0.5 then f = e.progress < 0.25 and 0 or 1 else f = 1 end
      elseif (k.mine or k.platform) and (e.busy or 0) > 0 then f = 1 end
    else
      local base = ns.AnimFrame(e)
      local d = e.dir or 4
      local col = d
      if d > 4 then col, mirror = 8 - d, true end
      f = base + col
      if sp.cols ~= 5 then f = base; mirror = false end
    end
    SetFrame(t, sp, f, mirror, (G.players[e.owner] and not G.players[e.owner].neutral) and m or nil)
    if t.w ~= sp.fw then t:SetSize(sp.fw, sp.fh); m:SetSize(sp.fw, sp.fh); t.w = sp.fw end
    if G.players[e.owner].neutral or e.owner == 15 then m:Hide() end
  elseif t.w ~= -1 then
    t:SetColorTexture(0.6, 0.6, 0.6, 1)
    t:SetSize(20, 20)
    m:Hide()
    t.w, t.path = -1, nil
  end
  local rx, ry = ns.RP(e)
  local px, py = floor(rx * TS + 0.5), floor(ry * TS + 0.5)
  if k.layer == "air" then py = py - 8 end
  if px ~= t.px or py ~= t.py then
    t:ClearAllPoints(); t:SetPoint("CENTER", world, "TOPLEFT", px, -py)
    m:ClearAllPoints(); m:SetPoint("CENTER", world, "TOPLEFT", px, -py)
    t.px, t.py = px, py
    if not k.building and k.layer ~= "air" then
      local sub = max(-7, min(6, floor((py - camPY) / max(1, vh) * 13) - 7))
      if sub ~= t.sub then t:SetDrawLayer("ARTWORK", sub); m:SetDrawLayer("ARTWORK", sub + 1); t.sub = sub end
    end
  end
  local c = G.players[e.owner].color or ns.COLORS[0]
  if m.vc ~= c then m:SetVertexColor(c[1], c[2], c[3]); m.vc = c end
  local a = 1
  -- units with a death animation fall and lie there, then leave a corpse (no
  -- fading, as in Warcraft II); anything without one fades out
  if e.dead and not (e.k.building and false) then
    local an = ns.R.anims[e.k.anim or ""]
    if not (an and an.Death) then a = 0 end      -- (gone the moment it dies)
  end
  if (e.invisible and e.invisible > 0) or (e.k.permanentcloak) then a = a * 0.5 end
  if a ~= (t.a or 1) then t:SetAlpha(a); m:SetAlpha(a); t.a = a end
  local fl = (e.flash and "f") or (e.unholy and "u") or (e.bloodlust and "b") or (e.haste and "h") or (e.slow and "s") or ""
  if fl ~= (t.fl or "") then
    if fl == "f" then t:SetVertexColor(1, 0.5, 0.5)
    elseif fl == "u" then t:SetVertexColor(0.6, 0.6, 1)
    elseif fl == "b" then t:SetVertexColor(1, 0.7, 0.7)
    elseif fl == "h" then t:SetVertexColor(1, 1, 0.7)
    elseif fl == "s" then t:SetVertexColor(0.7, 0.7, 1)
    else t:SetVertexColor(1, 1, 1) end
    t.fl = fl
  end
end

local function DrawBox(pool, parent, x, y, w, h, r, g, b)
  local edges = {x, y, w, 1, x, y - h + 1, w, 1, x, y, 1, h, x + w - 1, y, 1, h}
  for i = 1, 16, 4 do
    local t = Acquire(pool)
    t:SetColorTexture(r, g, b, 1)
    t:SetSize(edges[i + 2], edges[i + 3])
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", edges[i], edges[i + 1])
  end
end

-- animated missile / effect sprite
local function DrawMissileSprite(def, x, y, dx, dy, t)
  local sp = Sprite(def and def.file)
  local tex = Acquire(pools.fx)
  if not sp then
    tex:SetColorTexture(0.9, 0.8, 0.5, 1); tex:SetSize(5, 5)
    tex:SetPoint("CENTER", world, "TOPLEFT", x * TS, -y * TS)
    return
  end
  local frames = def.frames or sp.count
  local dirs = def.dirs or 1
  local f
  local mirror = false
  local steps = dirs > 1 and max(1, floor(frames / 5)) or frames
  local step = floor((t or 0) / ((def.sleep or 1) * 2 / 30))
  if def.cls == "missile-class-cycle-once" then
    -- Stratagus' cycle-once: forward through the frames, back again, done
    step = step < steps and step or max(0, 2 * steps - 1 - step)
  else
    step = step % max(1, steps)
  end
  if dirs > 1 then
    local d = (floor(((math.atan2(dy, dx) + math.pi / 2) / (math.pi / 4)) + 0.5)) % 8
    local col = d
    if d > 4 then col, mirror = 8 - d, true end
    f = step * 5 + col
  else
    f = step
  end
  SetFrame(tex, sp, f, mirror)
  tex:SetSize(sp.fw, sp.fh)
  tex:SetPoint("CENTER", world, "TOPLEFT", floor(x * TS + 0.5), -floor(y * TS + 0.5))
end

local function DrawScene()
  local x0, y0 = camPX - 128, camPY - 128
  local x1, y1 = camPX + vw + 128, camPY + vh + 128
  for e in pairs(rendered) do
    if G.units[e.id] ~= e or e.hidden then DropTexture(e) end
  end
  for _, e in pairs(G.units) do
    if not e.hidden then
      local px, py = e.x * TS, e.y * TS
      if px > x0 and px < x1 and py > y0 and py < y1 and ns.Visible(e) then DrawUnit(e)
      elseif e.tex then DropTexture(e) end
    end
  end
  ReleaseAll(pools.fx); ReleaseAll(pools.ov)
  -- burning buildings
  for _, e in pairs(G.units) do
    if e.k.building and not e.dead and not e.building and not e.rubble and e.tex and e.hp < e.maxhp * 0.75 and e.maxhp > 0 then
      local big = e.hp < e.maxhp * 0.5
      local def = R.missiles[big and "missile-big-fire" or "missile-small-fire"]
      if def then DrawMissileSprite(def, e.x, e.y - 0.3, 0, -1, G.time) end
    end
  end
  for i = 1, #sel do
    local e = sel[i]
    if not e.dead and not e.hidden and e.tex then
      local ru = R.units[e.kind]
      local bw = ru and ru.box and ru.box[1] or (e.k.building and e.k.size * TS - 1 or 31)
      local bh = ru and ru.box and ru.box[2] or bw
      local size = bw
      local rx, ry = ns.RP(e)
      local sx, sy = floor(rx * TS + 0.5), -floor(ry * TS + 0.5)
      if e.k.layer == "air" then sy = sy + 8 end
      local c = (e.owner == G.human) and {0, 252 / 255, 0} or (ns.Enemies(G.human, e.owner) and {252 / 255, 0, 0} or {252 / 255, 252 / 255, 0})
      DrawBox(pools.fx, world, floor(sx - bw / 2), floor(sy + bh / 2), bw, bh, c[1], c[2], c[3])
      if DB().unitBars then
      local bar = Acquire(pools.fx)
      bar:SetColorTexture(0, 0, 0, 0.7)
      bar:SetSize(size, 4)
      bar:SetPoint("TOPLEFT", world, "TOPLEFT", sx - size / 2, sy + size / 2 + 6)
      local hp = Acquire(pools.fx)
      local f = max(0, e.hp / max(1, e.maxhp))
      hp:SetColorTexture(f > 0.5 and 0 or 1, f > 0.25 and 0.8 or 0, 0, 1)
      hp:SetSize(max(1, size * f), 4)
      hp:SetPoint("TOPLEFT", bar, "TOPLEFT")
      if e.mana then
        local mb = Acquire(pools.fx)
        mb:SetColorTexture(0.2, 0.4, 1, 1)
        mb:SetSize(max(1, size * e.mana / 255), 2)
        mb:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
      end
      end
    end
  end
  if clickFlash then
    clickFlash.t = clickFlash.t + (clickFlash.dt or 0)
    local u = clickFlash.unit
    if clickFlash.t > 0.9 or u.dead or u.hidden or not u.tex then clickFlash = nil
    elseif floor(clickFlash.t / 0.15) % 2 == 0 then
      local ru = R.units[u.kind]
      local bw = ru and ru.box and ru.box[1] or 31
      local bh = ru and ru.box and ru.box[2] or bw
      local rx, ry = ns.RP(u)
      local sx, sy = floor(rx * TS + 0.5), -floor(ry * TS + 0.5)
      if u.k.layer == "air" then sy = sy + 8 end
      local c = ns.Enemies(G.human, u.owner) and {252 / 255, 0, 0} or {0, 252 / 255, 0}
      DrawBox(pools.fx, world, floor(sx - bw / 2), floor(sy + bh / 2), bw, bh, c[1], c[2], c[3])
    end
  end
  for _, m in ipairs(G.missiles) do
    local lift = m.arc and math.sin(math.pi * min(1, m.t / m.dur)) * 1.2 or 0
    local rx, ry = ns.RP(m)
    if ns.InView(rx, ry) then DrawMissileSprite(m.def, rx, ry - lift, m.tx - m.sx, m.ty - m.sy, m.t) end
  end
  for _, fx in ipairs(G.effects) do
    if ns.InView(fx.x, fx.y) then DrawMissileSprite(fx.def, fx.x, fx.y, 0, 1, fx.t) end
  end
  for _, a in ipairs(G.areas) do
    if ns.InView(a.x, a.y) and R.missiles[a.mis] then DrawMissileSprite(R.missiles[a.mis], a.x, a.y, 0, 1, G.time) end
  end
  for _, r in ipairs(G.runes) do
    if r.owner == G.human and ns.InView(r.x, r.y) and R.missiles["missile-rune"] then
      DrawMissileSprite(R.missiles["missile-rune"], r.x + 0.5, r.y + 0.5, 0, 1, G.time)
    end
  end
  if drag then
    local cx, cy = CursorInView()
    local x, y = min(drag[1], cx), min(drag[2], cy)
    local w, h = abs(cx - drag[1]), abs(cy - drag[2])
    if w > 3 or h > 3 then DrawBox(pools.ov, overlayLayer, x, -y, w, h, 0, 1, 0) end
  end
  if placing then
    local cx, cy = CursorInView()
    local mx, my = ViewToMap(cx, cy)
    local k = T[placing]
    local s = k.size
    local tx, ty = floor(mx - s / 2 + 0.5), floor(my - s / 2 + 0.5)
    if k.platform then
      local u = ns.UnitAt(mx, my)
      if u and u.k.oilpatch then tx, ty = u.tx, u.ty end
    end
    local ok = ns.CanPlace(placing, tx, ty, sel[1])
    local sp = Sprite(k.files and (k.files[G.tileset] or k.files.summer) or k.file)
    local t = Acquire(pools.fx)
    if sp then SetFrame(t, sp, 0, false); t:SetSize(sp.fw, sp.fh) else t:SetColorTexture(1, 1, 1); t:SetSize(s * TS, s * TS) end
    t:SetPoint("TOPLEFT", world, "TOPLEFT", tx * TS, -ty * TS)
    t:SetVertexColor(ok and 0.5 or 1, ok and 1 or 0.3, ok and 0.5 or 0.3, 0.7)
  end
end

---------------------------------------------------------------------------
-- minimap
---------------------------------------------------------------------------
local mmCells, mmStep, mmCell = {}, 1, 1
local BuildMinimap, RecolorMinimap
do
local TERR = {
  summer    = {L={0.25,0.5,0.15}, C={0.55,0.45,0.25}, W={0.1,0.2,0.55}, F={0.05,0.25,0.05}, R={0.4,0.38,0.35}, X={0.6,0.6,0.6}},
  winter    = {L={0.82,0.85,0.9}, C={0.62,0.64,0.7}, W={0.12,0.22,0.5}, F={0.08,0.28,0.22}, R={0.45,0.45,0.5}, X={0.7,0.7,0.7}},
  wasteland = {L={0.55,0.4,0.22}, C={0.45,0.35,0.25}, W={0.18,0.14,0.1}, F={0.25,0.28,0.08}, R={0.35,0.3,0.25}, X={0.6,0.6,0.6}},
  swamp     = {L={0.3,0.36,0.18}, C={0.35,0.32,0.2}, W={0.12,0.2,0.2}, F={0.1,0.22,0.08}, R={0.35,0.35,0.3}, X={0.6,0.6,0.6}},
}
local function MMColor(i)
  local pal = TERR[G.tileset] or TERR.summer
  local c = pal[G.terr[i]] or pal.L
  if G.fog then
    if not G.explored[i] then return 0, 0, 0 end
    if (G.vis[i] or 0) <= 0 then return c[1] * 0.55, c[2] * 0.55, c[3] * 0.55 end
  end
  return c[1], c[2], c[3]
end

BuildMinimap = function()
  for _, t in ipairs(mmCells) do t:Hide() end
  local big = max(G.w, G.h)
  mmStep = max(1, ceil(big / 64))
  mmCell = MM / (big / mmStep)
  local n = 0
  for y = 0, G.h - 1, mmStep do
    for x = 0, G.w - 1, mmStep do
      n = n + 1
      local t = mmCells[n]
      if not t then t = minimap:CreateTexture(nil, "BACKGROUND"); mmCells[n] = t end
      t:ClearAllPoints()
      t:SetSize(mmCell + 0.5, mmCell + 0.5)
      t:SetPoint("TOPLEFT", minimap, "TOPLEFT", x / mmStep * mmCell, -y / mmStep * mmCell)
      t.mx, t.my, t.c = x, y, nil
      t:Show()
    end
  end
  minimap.count = n
end

RecolorMinimap = function()
  for i = 1, minimap.count or 0 do
    local t = mmCells[i]
    local r, g, b = MMColor(t.my * G.w + t.mx + 1)
    local c = r * 1e6 + g * 1e3 + b
    if c ~= t.c then t:SetColorTexture(r, g, b, 1); t.c = c end
  end
end
end

local function DrawMinimapUnits()
  ReleaseAll(pools.mm)
  local scale = mmCell / mmStep
  for _, e in pairs(G.units) do
    if not e.dead and not e.hidden and not e.rubble and ns.Visible(e) then
      local t = Acquire(pools.mm)
      local s = (e.k.size or 1) * scale
      if e.k.mine then t:SetColorTexture(1, 0.85, 0, 1)
      elseif e.k.oilpatch then t:SetColorTexture(0.1, 0.1, 0.1, 1)
      else
        local c = G.players[e.owner].color or {0.7, 0.7, 0.7}
        if G.players[e.owner].neutral then c = {0.75, 0.75, 0.75} end
        t:SetColorTexture(c[1], c[2], c[3], 1)
      end
      t:SetSize(max(2, s), max(2, s))
      local x = e.k.building and e.tx or (e.x - 0.5)
      local y = e.k.building and e.ty or (e.y - 0.5)
      t:SetPoint("TOPLEFT", minimap, "TOPLEFT", x * scale, -y * scale)
    end
  end
  local vx, vy = camPX / TS * scale, camPY / TS * scale
  local w, h = vw / TS * scale, vh / TS * scale
  for _, ed in ipairs({{vx, vy, w, 1}, {vx, vy + h, w, 1}, {vx, vy, 1, h}, {vx + w, vy, 1, h}}) do
    local t = Acquire(pools.mm)
    t:SetColorTexture(1, 1, 1, 1)
    t:SetSize(max(1, ed[3]), max(1, ed[4]))
    t:SetPoint("TOPLEFT", minimap, "TOPLEFT", ed[1], -ed[2])
  end
end


---------------------------------------------------------------------------
-- Warcraft II skin: the game's own panels, buttons, fonts and cursors
-- (all converted from the player's copy; plain fallbacks when missing)
---------------------------------------------------------------------------
local UIA = {}
local WHITE = {1, 1, 1}
local YELLOW = {0.97, 0.89, 0.13}
local GREY = {0.55, 0.55, 0.55}

local function RaceName()
  if ns.uiRaceOverride then return ns.uiRaceOverride end
  if G and G.players and G.players[G.human] then return G.players[G.human].race == 1 and "orc" or "human" end
  return DB().menuRace == 1 and "orc" or "human"
end

-- sharper art (tools\hires.py): 2x and 3x copies of the pictures. The game uses the one that
-- fits how big it's drawing the pixels, so each texel lands on whole screen pixels; when the
-- pixels aren't a whole size (Fill), it smooths only the small leftover.
local HI0 = {}
local function HiSwap(t, hp, k, ext)
  if type(t) ~= "table" then return end
  local o = HI0[t]
  if not o then o = {pages = t.pages, path = t.path, tw = t.tw, th = t.th}; HI0[t] = o end
  local function copy(list, div)
    local out = {}
    for i, p in ipairs(list) do
      out[i] = {path = p.path .. ext, mask = p.mask and p.mask .. ext, tw = p.tw / div, th = p.th / div, row0 = p.row0, rows = p.rows}
    end
    return out
  end
  if hp and hp.pages then
    t.pages = copy(hp.pages, k)
  elseif hp and hp.path then
    t.path, t.tw, t.th = hp.path .. ext, hp.tw / k, hp.th / k
  else
    t.pages = o.pages and (ext == "" and o.pages or copy(o.pages, 1)) or nil
    if o.path then t.path, t.tw, t.th = o.path .. ext, o.tw, o.th end
  end
end
function ns.HiresChoice(n, have, on)
  local whole = abs(n - floor(n + 0.5)) < 0.02
  local k = 1
  if on then
    for _, c in ipairs({3, 2}) do
      if have[c] and ((whole and floor(n + 0.5) % c == 0) or (not whole and n >= c - 0.01)) then k = c; break end
    end
  end
  return k, (not whole and k > 1) and "LINEAR" or "NEAREST"
end
function ns.UpdateHires(force)
  local H = TidesAloftData and TidesAloftData.hires or {}
  local k, filt = ns.HiresChoice(ns.pixelN or 1, H, DB() and DB().hires ~= false)
  local ext = filt == "LINEAR" and ".tga" or ""
  if not force and ns.hiK == k and ns.TEXF == filt then return end
  ns.hiK, ns.TEXF = k, filt
  local Hk = (k > 1 and H[k]) or {}
  local A = assets or {}
  for key, sp in pairs(A.sprites or {}) do HiSwap(sp, Hk.sprites and Hk.sprites[key], k, ext) end
  for key, sp in pairs(A.icons or {}) do HiSwap(sp, Hk.icons and Hk.icons[key], k, ext) end
  for key, ts in pairs(A.tilesets or {}) do HiSwap(ts, Hk.tilesets and Hk.tilesets[key], k, ext) end
  local tex = Hk.tex or {}
  local ui = A.ui or {}
  for _, F in pairs(ui.fonts or {}) do HiSwap(F, tex[(HI0[F] or F).path], k, ext) end
  for _, fr in pairs(ui.frames or {}) do HiSwap(fr, tex[(HI0[fr] or fr).path], k, ext) end
  for _, set in pairs(ui.widgets or {}) do for _, w in pairs(set) do HiSwap(w, tex[(HI0[w] or w).path], k, ext) end end
  for hid, art in pairs(TidesAloftData and TidesAloftData.secretArt or {}) do
    local hs = Hk.secret and Hk.secret[hid] or {}
    for _, part in ipairs({"sheet", "stand", "portrait"}) do
      if type(art[part]) == "table" and art[part].pages then HiSwap(art[part], hs[part], k, ext) end
    end
  end
  tileKey = nil
  if ns.SurvRetile then ns.SurvRetile() end
  if ns.TDRetile then ns.TDRetile() end
end

local function Img(key) return UIA.images and UIA.images[key] end

-- put a converted image on a texture; false (and a plain colour) when missing
local function Paint(tex, key, r, g, b)
  local im = Img(key)
  if im then
    tex:SetTexture(im.path, nil, nil, ns.TEXF)
    tex:SetTexCoord(0, im.w / im.tw, 0, im.h / im.th)
    tex:SetVertexColor(1, 1, 1, 1)
    return im
  end
  tex:SetColorTexture(r or 0.16, g or 0.12, b or 0.08, 1)
  return false
end

local function PaintFrame(tex, key, i)
  local fr = UIA.frames and UIA.frames[key]
  if not fr then return false end
  i = min(i or 0, fr.count - 1)
  tex:SetTexture(fr.path, nil, nil, ns.TEXF)
  tex:SetTexCoord(0, fr.fw / fr.tw, i * fr.fh / fr.th, (i + 1) * fr.fh / fr.th)
  return fr
end

local function Widget(name)
  local set = UIA.widgets and UIA.widgets[RaceName()]
  return set and set[name]
end

local function PaintWidget(tex, name)
  local w = Widget(name)
  if not w then return false end
  tex:SetTexture(w.path, nil, nil, ns.TEXF)
  tex:SetTexCoord(0, w.w / w.tw, 0, w.h / w.th)
  tex:SetVertexColor(1, 1, 1, 1)
  return w
end

---------------------------------------------------------------------------
-- bitmap text in the game's fonts.  Markup as in Warcraft II / Wargus:
--   ~!x   highlight one character (hotkeys)     ~< ... ~>  highlight a run
---------------------------------------------------------------------------
local Text = {}
Text.__index = Text
local NewText
do
local FALLBACK = {game = "GameFontHighlightSmall", small = "GameFontHighlightExtraSmall", large = "GameFontHighlight",
                  large_episode_titles = "GameFontNormalHuge", small_episode_titles = "GameFontNormalLarge"}

NewText = function(parent, font, layer)
  local o = setmetatable({}, Text)
  o.f = CreateFrame("Frame", nil, parent)
  o.f:SetSize(1, 1)
  o.font, o.layer, o.glyphs, o.n = font or "game", layer or "OVERLAY", {}, 0
  o.color, o.hl = WHITE, YELLOW
  return o
end

function Text:SetColors(base, hl)
  if base == self.color and (hl or self.hl) == self.hl then return end
  self.color, self.hl = base, hl or self.hl
  self:SetText(self.text, true)
end
function Text:SetFont(font) if font ~= self.font then self.font = font; self:SetText(self.text, true) end end
function Text:GetFont() return self.font end
function Text:SetWrap(width, justify) self.maxw, self.justify = width, justify; self:SetText(self.text, true) end
function Text:SetPoint(...) self.f:ClearAllPoints(); self.f:SetPoint(...) end
function Text:Show() self.f:Show() end
function Text:Hide() self.f:Hide() end
function Text:Width() return self.w or 0 end
function Text:Height() return self.h or 0 end

local function Plain(s)
  return (s:gsub("~!(.)", "|cffffd100%1|r"):gsub("~<", "|cffffd100"):gsub("~>", "|r"))
end

-- split into lines of {char, highlighted} honouring \n and an optional width
local function Layout(s, F, maxw)
  local lines, cur, curw = {}, {}, 0
  local word, wordw = {}, 0
  local hl, i = false, 1
  local adv = F.adv
  local function cw(c)
    local a = adv[c:byte() - 31] or adv[32] or F.cw
    return a + 1
  end
  local function pushWord()
    if maxw and curw + wordw > maxw and #cur > 0 then
      while #cur > 0 and cur[#cur][1] == " " do curw = curw - cw(" "); cur[#cur] = nil end
      lines[#lines + 1] = {cur, curw}
      cur, curw = {}, 0
      while #word > 0 and word[1][1] == " " do wordw = wordw - cw(" "); table.remove(word, 1) end
    end
    for _, g in ipairs(word) do cur[#cur + 1] = g end
    curw = curw + wordw
    word, wordw = {}, 0
  end
  while i <= #s do
    local c = s:sub(i, i)
    local nxt = s:sub(i + 1, i + 1)
    if c == "~" and nxt == "!" then
      local ch = s:sub(i + 2, i + 2)
      if ch ~= "" then word[#word + 1] = {ch, true}; wordw = wordw + cw(ch) end
      i = i + 3
    elseif c == "~" and nxt == "<" then hl = true; i = i + 2
    elseif c == "~" and nxt == ">" then hl = false; i = i + 2
    elseif c == "~" and nxt == "|" then i = i + 2
    elseif c == "\n" then
      pushWord()
      lines[#lines + 1] = {cur, curw}
      cur, curw = {}, 0
      i = i + 1
    else
      local b = c:byte()
      if b < 32 or b > 31 + #adv then c = "?" end
      if c == " " then pushWord() end
      word[#word + 1] = {c, hl}
      wordw = wordw + cw(c)
      i = i + 1
    end
  end
  pushWord()
  lines[#lines + 1] = {cur, curw}
  return lines
end

function Text:SetText(s, force)
  s = s or ""
  if s == self.text and not force then return end
  self.text = s
  self.f._text = s   -- read by the layout checks
  local F = UIA.fonts and UIA.fonts[self.font]
  if not F then
    if not self.fs then
      self.fs = self.f:CreateFontString(nil, "OVERLAY", FALLBACK[self.font] or "GameFontHighlightSmall")
      self.fs:SetPoint("TOPLEFT")
    end
    if self.maxw then self.fs:SetWidth(self.maxw); self.fs:SetJustifyH(self.justify or "LEFT") end
    self.fs:SetTextColor(self.color[1], self.color[2], self.color[3])
    self.fs:SetText(Plain(s))
    self.w = self.fs:GetStringWidth() or #s * 6
    local _, nl = s:gsub("\n", "")
    self.h = self.fs:GetStringHeight() or ((nl + 1 + (self.maxw and floor(#s * 6 / self.maxw) or 0)) * 13)
    self.f:SetSize(max(1, self.maxw or self.w), max(1, self.h))
    return
  end
  local lines = Layout(s, F, self.maxw)
  local lh = F.ch + 1
  local n, wmax = 0, 0
  for li, line in ipairs(lines) do
    local x = 0
    if self.maxw and self.justify == "CENTER" then x = floor((self.maxw - line[2]) / 2)
    elseif self.maxw and self.justify == "RIGHT" then x = self.maxw - line[2] end
    for _, g in ipairs(line[1]) do
      local idx = g[1]:byte() - 32
      if g[1] ~= " " then
        n = n + 1
        local t = self.glyphs[n]
        if not t then
          t = self.f:CreateTexture(nil, self.layer)
          t:SetTexture(F.path, nil, nil, ns.TEXF)
          self.glyphs[n] = t
        end
        if t.path ~= F.path then t:SetTexture(F.path, nil, nil, ns.TEXF); t.path = F.path end
        local col, row = idx % 15, floor(idx / 15)
        t:SetTexCoord(col * F.cw / F.tw, (col + 1) * F.cw / F.tw, row * F.ch / F.th, (row + 1) * F.ch / F.th)
        t:SetSize(F.cw, F.ch)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, -(li - 1) * lh)
        local c = g[2] and self.hl or self.color
        t:SetVertexColor(c[1], c[2], c[3])
        t:Show()
      end
      x = x + (F.adv[idx + 1] or F.cw) + 1
    end
    wmax = max(wmax, x)
  end
  for i = n + 1, self.n do self.glyphs[i]:Hide() end
  self.n = max(self.n, n)
  self.w, self.h = wmax, #lines * lh
  self.f:SetSize(max(1, self.maxw or wmax), max(1, self.h))
end


end

-- a label anchored by one of its points (LEFT / CENTER / RIGHT along the top)
local function Label(parent, font, x, y, s, align, layer)
  local t = NewText(parent, font, layer)
  local pt = align == "CENTER" and "TOP" or (align == "RIGHT" and "TOPRIGHT" or "TOPLEFT")
  t:SetPoint(pt, parent, "TOPLEFT", x, -y)
  t:SetText(s or "")
  return t
end

---------------------------------------------------------------------------
-- Warcraft II buttons (widgets from rezdat; plain boxes if missing)
---------------------------------------------------------------------------
local WButton
do
local WSIZE = {large = {224, 28}, medium = {164, 28}, small = {106, 28}, ["thin-medium"] = {128, 20},
               ["thin-small"] = {80, 20}, verythin = {80, 15}}

WButton = function(parent, kind, label, onClick, hotkey)
  local sz = WSIZE[kind] or WSIZE.large
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(sz[1], sz[2])
  b.kind, b.hotkey = kind, hotkey and hotkey:upper()
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.label = NewText(b, "game", "OVERLAY")
  b.label:SetColors(YELLOW, WHITE)
  b.label:SetText(label or "")
  b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.state = "normal"
  function b:Skin()
    local name = "button-" .. self.kind .. "-" .. (self.disabled and "grayed" or self.state)
    if not PaintWidget(self.bg, name) then
      local d = self.state == "pressed" and 0.6 or 1
      self.bg:SetColorTexture(0.30 * d, 0.22 * d, 0.12 * d, 1)
    end
    local dx = self.state == "pressed" and 2 or 0
    self.label:SetPoint("CENTER", self, "CENTER", dx, -dx)
    if self.disabled then self.label:SetColors(GREY, GREY)
    elseif self.hover then self.label:SetColors(WHITE, WHITE)
    else self.label:SetColors(YELLOW, WHITE) end
  end
  function b:SetLabel(s) self.label:SetText(s) end
  function b:SetDisabled(v) self.disabled = v and true or nil; if v then self:Disable() else self:Enable() end; self:Skin() end
  b:SetScript("OnMouseDown", function(self) if not self.disabled then self.state = "pressed"; self:Skin() end end)
  b:SetScript("OnMouseUp", function(self) self.state = "normal"; self:Skin() end)
  b:SetScript("OnEnter", function(self) self.hover = true; self:Skin() end)
  b:SetScript("OnLeave", function(self) self.hover = nil; self.state = "normal"; self:Skin() end)
  b:SetScript("OnClick", function(self)
    if self.disabled then return end
    ns.PlayUI("click")
    if onClick then onClick(self) end
  end)
  b.fn = function() if onClick then onClick(b) end end   -- keys and tests press it directly
  b:Skin()
  return b
end

end
-- full-window screen with a Warcraft II background, holding a centred 640x480 stage
local function Screen(parent, bgKey)
  local s = CreateFrame("Frame", nil, parent)
  s:SetAllPoints(parent)
  s:EnableMouse(true)
  s:SetClipsChildren(true)
  s:RegisterForDrag("LeftButton")
  s:SetScript("OnDragStart", function() if not DB().fullscreen then main:StartMoving() end end)
  s:SetScript("OnDragStop", function() main:StopMovingOrSizing() end)
  s.black = s:CreateTexture(nil, "BACKGROUND", nil, -8)
  s.black:SetAllPoints()
  s.black:SetColorTexture(0, 0, 0, 1)
  s.bg = s:CreateTexture(nil, "BACKGROUND")
  s.stage = CreateFrame("Frame", nil, s)
  s.stage:SetSize(640, 480)
  s.stage:SetPoint("CENTER")
  function s:SetBackground(key)
    self.bgKey = key
    local im = key and Paint(self.bg, key)
    if not im then self.bg:SetColorTexture(0.08, 0.06, 0.04, 1) end
    self:Fit()
  end
  function s:Fit()
    local W, H = self:GetWidth(), self:GetHeight()
    if not W or W < 1 then
      W, H = main:GetWidth(), main:GetHeight()
    end
    if not W or W < 1 then return end
    -- Warcraft II's art and its 640x480 layout are one picture: scale both
    -- together to fit (black bars on wide windows), each game pixel a whole
    -- number of screen pixels where that's possible
    local n = ns.pixelN or 1
    local kr = min(W / 640, H / 480)
    local k = floor(kr * n + 1e-6) / n
    if k <= 0 or k < kr * 0.9 then k = kr end   -- don't shrink much just for whole pixels
    self.bg:ClearAllPoints()
    self.bg:SetSize(640 * k, 480 * k)
    self.bg:SetPoint("CENTER")
    self.stage:SetScale(k)
    self.stage:ClearAllPoints()
    self.stage:SetPoint("CENTER", self, "CENTER", 0, 0)
  end
  s:SetScript("OnSizeChanged", function(self) self:Fit() end)
  s:SetBackground(bgKey)
  s:Hide()
  return s
end

local function ListRows(parent, x, y, w, n, pitch, font, onPick)
  local rows = {}
  for i = 1, n do
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, pitch)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -(y + (i - 1) * pitch))
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.sel:SetColorTexture(0, 0, 0, 0.45)
    b.sel:Hide()
    b.text = NewText(b, font)
    b.text:SetPoint("LEFT", b, "LEFT", 4, 0)
    b:SetScript("OnClick", function(self) if self.value then ns.PlayUI("click"); onPick(self.value) end end)
    b:SetScript("OnEnter", function(self) if self.value and not self.selected then self.text:SetColors(WHITE, YELLOW) end end)
    b:SetScript("OnLeave", function(self) if self.value and not self.selected then self.text:SetColors(YELLOW, WHITE) end end)
    rows[i] = b
  end
  return rows
end

local function FillRows(rows, items, page, selected, label)
  for i, r in ipairs(rows) do
    local it = items[page * #rows + i]
    if it then
      r.value = it
      r.selected = (it == selected) or (type(it) == "table" and selected ~= nil and selected == it.i)
      r.text:SetText(label(it))
      r.text:SetColors(r.selected and WHITE or YELLOW, WHITE)
      if r.selected then r.sel:Show() else r.sel:Hide() end
      r:Show()
    else
      r.value = nil
      r:Hide()
    end
  end
end

-- a dialog on one of the game's panel images (panel_1 .. panel_5)
local Dialog
do
local PANEL_SIZE = {{256, 288}, {288, 256}, {384, 256}, {288, 128}, {352, 352}}
Dialog = function(parent, n)
  local d = CreateFrame("Frame", nil, parent)
  d:EnableMouse(true)
  d.n = n
  d.bg = d:CreateTexture(nil, "BACKGROUND")
  d.bg:SetAllPoints()
  function d:Skin()
    local im = Paint(self.bg, "ui/" .. RaceName() .. "/panel_" .. self.n, 0.12, 0.09, 0.06)
    local sz = im and {im.w, im.h} or PANEL_SIZE[self.n]
    self:SetSize(sz[1], sz[2])
  end
  d:Skin()
  d:Hide()
  return d
end

end
---------------------------------------------------------------------------
-- cursors (SetCursor works only over UI frames, which is all we need)
---------------------------------------------------------------------------
local curKind, curT = nil, 0
-- WoW will not load cursor art from an addon (it shows a black square), so the
-- Warcraft II cursor states map onto WoW's own built-in cursors
local WOW_CURSOR = {target = "CAST_CURSOR", enemy = "ATTACK_CURSOR", friend = "INTERACT_CURSOR",
                    glass = "INSPECT_CURSOR", nope = "CAST_ERROR_CURSOR"}
local function SetCur(kind, dt)
  curT = curT - (dt or 0)
  if kind == curKind and curT > 0 then return end
  curKind, curT = kind, 0.3
  local token = kind and DB().wc2cursor ~= false and WOW_CURSOR[kind]
  SetCursor(token or nil)
end

local buttons = {}

local function Mine(e) return e and e.owner == G.human and not e.dead end

local function CleanSelection()
  for i = #sel, 1, -1 do
    local e = sel[i]
    if e.dead or e.hidden or (e.owner ~= G.human and not ns.Visible(e)) then table.remove(sel, i) end
  end
end



local function Researching(p, upg)
  for _, o in pairs(G.units) do
    if o.owner == p and not o.dead and o.queue[1] and o.queue[1].research == upg then return true end
  end
end

local function ButtonVisible(b, e)
  local p = G.human
  local a = b.action
  if a == "explore" then return false end
  local al = b.allowed or "check-true"
  if al == "check-network" or al == "check-debug" then return false end
  if al == "check-upgrade" then
    for _, u in ipairs(b.allowarg or {}) do if not ns.HasUpgrade(p, u) then return false end end
  elseif al == "check-single-research" then
    if ns.HasUpgrade(p, b.value) or Researching(p, b.value) then return false end
  elseif al == "check-no-research" then
    if e.queue and e.queue[1] then return false end
  elseif al == "check-upgrade-to" then
    if e.upgrading or e.building then return false end
  elseif al == "check-units-or" then
    local any = false
    for _, u in ipairs(b.allowarg or {}) do if ns.Count(p, u, true) > 0 then any = true end end
    if not any then return false end
  end
  if a == "train-unit" or a == "build" or a == "research" or a == "upgrade-to" then
    if not ns.Allowed(p, b.value) or not ns.MeetsDeps(p, b.value) then return false end
    if a ~= "build" and (e.building) then return false end
  end
  if a == "cast-spell" then
    if not ns.SpellAllowed(e, b.value) then return false end
  end
  if a == "cancel-train-unit" or a == "cancel-upgrade" then
    return e.queue and #e.queue > 0
  end
  if a == "cancel-build" then return e.building end
  if e.building and a ~= "cancel-build" then return false end
  -- Unload is always on a transport's card in Warcraft II (empty, it does nothing)
  if a == "return-goods" then return e.carry ~= nil end
  return true
end

local function SelectedOfKind(kind)
  local out = {}
  for _, s in ipairs(sel) do if s.kind == kind and Mine(s) then out[#out + 1] = s end end
  return out
end

local function RunButton(b)
  local p = G.human
  local a, v = b.action, b.value
  local e = sel[1]
  if not Mine(e) then return end
  if a == "move" or a == "attack" or a == "patrol" or a == "attack-ground" or a == "repair" or a == "harvest" then
    targeting = {act = a}; placing = nil
  elseif a == "stop" then
    for _, s in ipairs(sel) do if Mine(s) then ns.Order(s, nil) end end
  elseif a == "stand-ground" then
    for _, s in ipairs(sel) do if Mine(s) and not s.k.building then s.oq = nil; ns.Order(s, {type="stand"}) end end
  elseif a == "return-goods" then
    for _, s in ipairs(sel) do
      if Mine(s) and s.carry then
        local d = ns.NearestDepot(s, s.carry)
        if d then ns.Order(s, {type="return", depot=d}) end
      end
    end
  elseif a == "build" then
    placing = v; targeting = nil
  elseif a == "button" then
    cardLevel = tonumber(v) or 0; placing, targeting = nil, nil
  elseif a == "cancel" then
    cardLevel = 0; placing, targeting = nil, nil
  elseif a == "train-unit" then
    -- spread across all selected buildings of this type
    local best
    for _, s in ipairs(SelectedOfKind(e.kind)) do if not best or #s.queue < #best.queue then best = s end end
    local ok, why = ns.Train(best or e, v)
    if not ok then ns.Msg(p, why); ns.PlayUI("error") end
  elseif a == "research" then
    local ok, why = ns.Research(e, v)
    if not ok then ns.Msg(p, why); ns.PlayUI("error") end
  elseif a == "upgrade-to" then
    local ok, why = ns.UpgradeTo(e, v)
    if not ok then ns.Msg(p, why); ns.PlayUI("error") end
  elseif a == "cancel-train-unit" or a == "cancel-upgrade" then
    ns.CancelQueue(e)
  elseif a == "cancel-build" then
    ns.CancelBuild(e)
  elseif a == "unload" then
    targeting = {act = "unload"}
  elseif a == "cast-spell" then
    local info = ns.SpellInfo(v)
    if info.target == "self" then
      for _, s in ipairs(sel) do if Mine(s) then ns.Cast(s, v, s) end end
    else
      targeting = {act = "cast", spell = v}
    end
  end
end


local GROUP_ACTIONS = {move=true, stop=true, attack=true, patrol=true, ["stand-ground"]=true}

local rpan
local lastClick
---------------------------------------------------------------------------
-- input
---------------------------------------------------------------------------
local function SelectAt(mx, my, additive, sameType)
  local e = ns.UnitAt(mx, my)
  if not additive then wipe(sel) end
  cardLevel = 0
  if not e then return end
  if sameType and Mine(e) then
    for _, u in pairs(G.units) do
      if Mine(u) and u.kind == e.kind and not u.hidden and ns.InView(u.x, u.y) and #sel < 9 and not IsSelected(u) then tinsert(sel, u) end
    end
  elseif additive and IsSelected(e) then
    for i, s in ipairs(sel) do if s == e then table.remove(sel, i); break end end
  elseif not additive or (Mine(e) and not e.k.building) then
    tinsert(sel, e)
  end
  ns.PlaySelect(e)
end

local function SelectBox(ax, ay, bx, by, additive)
  local x0, x1 = min(ax, bx), max(ax, bx)
  local y0, y1 = min(ay, by), max(ay, by)
  if not additive then wipe(sel) end
  for _, e in pairs(G.units) do
    if Mine(e) and not e.hidden and not e.k.building and e.x >= x0 and e.x <= x1 and e.y >= y0 and e.y <= y1 then
      if not IsSelected(e) and #sel < 9 then tinsert(sel, e) end
    end
  end
  cardLevel = 0
  if #sel == 0 then SelectAt((ax + bx) / 2, (ay + by) / 2, false)
  else ns.PlaySelect(sel[1]) end
end

-- a group sent to one spot spreads over the free tiles around it
local function Spread(mx, my)
  local mobile = {}
  for _, e in ipairs(sel) do if Mine(e) and not e.k.building then mobile[#mobile + 1] = e end end
  if #mobile < 2 then return nil end
  local tx, ty = floor(mx), floor(my)
  if not (ns.Passable("land", tx, ty) or ns.Passable("sea", tx, ty)) then return nil end
  return ns.SpreadTargets(mobile, tx, ty)
end

local function Confirm(target, mx, my)
  if target then clickFlash = {unit = target, t = 0} else ns.ClickMark(mx, my) end
end

-- Shift held: orders go in line behind what each unit is doing (ns.Order);
-- without it, a new order replaces the line
local function StartQueue(on)
  ns.queueing = on or nil
  if not on then for _, e in ipairs(sel) do if Mine(e) then e.oq = nil end end end
end

local function IssueSmart(mx, my)
  local any
  StartQueue(IsShiftKeyDown())
  local target = ns.UnitAt(mx, my)
  local spread = not target and Spread(mx, my)
  for _, e in ipairs(sel) do
    if Mine(e) then
      if e.k.building then e.rally = {mx, my}
      else
        local d = spread and spread[e]
        if d then ns.SmartOrder(e, d[1] + 0.5, d[2] + 0.5, nil) else ns.SmartOrder(e, mx, my, target) end
        any = any or e
      end
    end
  end
  ns.queueing = nil
  if any then ns.PlayAck(any); Confirm(target, mx, my) end
end

local function ApplyTarget(mx, my)
  local t = ns.UnitAt(mx, my)
  local act = targeting.act
  local any
  -- Attack on a wall goes for the wall, as in Warcraft II
  local wall = act == "attack" and not t and ns.WallTarget(floor(mx), floor(my))
  local spread = (act == "move" or act == "patrol" or (act == "attack" and not t and not wall)) and Spread(mx, my)
  local queue = IsShiftKeyDown() and act ~= "cast"
  StartQueue(queue)
  for _, e in ipairs(sel) do
    if Mine(e) and not e.k.building then
      local tx, ty = floor(mx), floor(my)
      if spread and spread[e] then tx, ty = spread[e][1], spread[e][2] end
      if act == "move" then ns.Order(e, {type="move", tx=tx, ty=ty})
      elseif act == "attack" then
        if t and t ~= e and ns.CanTarget(e, t) then ns.Order(e, {type="attack", target=t})
        elseif wall then
          if ns.CanTarget(e, wall) then ns.Order(e, {type="attack", target=wall}) end
        else ns.Order(e, {type="attackmove", tx=tx, ty=ty}) end
      elseif act == "patrol" then ns.Order(e, {type="patrol", tx=tx, ty=ty, bx=floor(e.x), by=floor(e.y)})
      elseif act == "attack-ground" then ns.Order(e, {type="ground", tx=tx, ty=ty})
      elseif act == "repair" then if t and t.owner == G.human then ns.Order(e, {type="repair", target=t}) end
      elseif act == "harvest" then ns.SmartOrder(e, mx, my, t)
      elseif act == "unload" then ns.Order(e, {type="unload", tx=tx, ty=ty})
      elseif act == "cast" then
        local info = ns.SpellInfo(targeting.spell)
        if e.k.spells then
          local ok, why
          if info.target == "unit" then
            if t then ok, why = ns.Cast(e, targeting.spell, t) else ok, why = false, "Pick a unit." end
          else ok, why = ns.Cast(e, targeting.spell, nil, mx, my) end
          if not ok then ns.Msg(G.human, why); ns.PlayUI("error") end
        end
      end
      any = any or e
    end
  end
  ns.queueing = nil
  if any then ns.PlayAck(any); Confirm(t and act ~= "move" and act ~= "patrol" and t or nil, mx, my) end
  -- holding Shift keeps the command armed for the next waypoint
  if not queue then targeting = nil end
end

local function OnViewDown(_, btn)
  if not G or G.over or menu:IsShown() then return end
  local px, py = CursorInView()
  local mx, my = ViewToMap(px, py)
  if btn == "MiddleButton" then pan = {px, py, camPX, camPY}; return end
  if btn == "LeftButton" then
    if placing then
      local k = T[placing]
      local s = k.size
      local tx, ty = floor(mx - s / 2 + 0.5), floor(my - s / 2 + 0.5)
      if k.platform then
        local u = ns.UnitAt(mx, my)
        if u and u.k.oilpatch then tx, ty = u.tx, u.ty end
      end
      local builder
      for _, e in ipairs(sel) do
        if Mine(e) then
          for _, b in ipairs(ns.ButtonsFor(e.kind, e.k.race)) do
            if b.action == "build" and b.value == placing then builder = e end
          end
        end
        if builder then break end
      end
      if builder then
        local short = not ns.CanAfford(G.human, k)
        if short then ns.Msg(G.human, "Not enough resources."); ns.PlayUI("error")
        elseif not ns.CanPlace(placing, tx, ty, builder) then ns.Msg(G.human, "Can't build there."); ns.PlayUI("error"); return
        else
          ns.Order(builder, {type="build", kind=placing, tx=tx, ty=ty})
          ns.PlayUI("place")
          ns.PlayAck(builder)
        end
      end
      if not IsShiftKeyDown() then placing = nil; cardLevel = 0 end
      return
    end
    if targeting then ApplyTarget(mx, my); return end
    drag = {px, py}
  elseif btn == "RightButton" then
    if placing or targeting then placing, targeting = nil, nil; return end
    if DB().rdrag then rpan = {px, py, camPX, camPY}; return end
    IssueSmart(mx, my)
  end
end

local function OnViewUp(_, btn)
  if btn == "MiddleButton" then pan = nil; return end
  if btn == "RightButton" then
    if rpan and not rpan.moved and G then IssueSmart(ViewToMap(CursorInView())) end
    rpan = nil
    return
  end
  if btn ~= "LeftButton" or not drag or not G then drag = nil; return end
  local px, py = CursorInView()
  local add = IsShiftKeyDown()
  if abs(px - drag[1]) < 4 and abs(py - drag[2]) < 4 then
    local mx, my = ViewToMap(px, py)
    local u = ns.UnitAt(mx, my)
    local now = GetTime()
    local double = u and lastClick and lastClick.unit == u and now - lastClick.t < 0.4
    lastClick = {unit = u, t = now}
    SelectAt(mx, my, add, IsControlKeyDown() or double)
  else
    local ax, ay = ViewToMap(drag[1], drag[2])
    local bx, by = ViewToMap(px, py)
    SelectBox(ax, ay, bx, by, add)
  end
  drag = nil
end

local edgeT = 0
local function Scroll(dt)
  -- A held past a tap: now it scrolls
  local tap = ns.wasdTap
  if tap and not tap.held and GetTime() - tap.t >= 0.2 then tap.held = true; keysHeld[tap.key] = true end
  local sp = (DB().scrollSpeed or 900) * dt
  local dx, dy = 0, 0
  if keysHeld.LEFT or keysHeld.A then dx = dx - 1 end
  if keysHeld.RIGHT or keysHeld.D then dx = dx + 1 end
  if keysHeld.UP or keysHeld.W then dy = dy - 1 end
  if keysHeld.DOWN or keysHeld.S then dy = dy + 1 end
  if pan then
    if not IsMouseButtonDown("MiddleButton") then pan = nil else
      local px, py = CursorInView()
      camPX, camPY = pan[3] - (px - pan[1]), pan[4] - (py - pan[2])
    end
  end
  -- right-drag panning (option): a drag pans, a click still gives the order
  if rpan then
    if not IsMouseButtonDown("RightButton") then rpan = nil else
      local px, py = CursorInView()
      if not rpan.moved and abs(px - rpan[1]) + abs(py - rpan[2]) > 6 then rpan.moved = true end
      if rpan.moved then camPX, camPY = rpan[3] - (px - rpan[1]), rpan[4] - (py - rpan[2]) end
    end
  end
  local edge = false
  edgeDir = nil
  if not pan and DB().edgeScroll ~= false and not drag and not IsMouseButtonDown("LeftButton")
     and not gameMenu:IsShown() and not objDialog:IsShown() and not (saveDialog and saveDialog:IsShown()) then
    -- Warcraft II: the margins are the outer edges of the whole screen (panel
    -- side included), 15-16 game pixels wide; buttons and the minimap there
    -- take the mouse first. Past the edge (bezel, or outside the window) keeps
    -- scrolling, standing in for the original's cursor that couldn't leave.
    local x, y = GetCursorPosition()
    local s = main:GetEffectiveScale()
    local mx, my = x / s - (main:GetLeft() or 0), (main:GetTop() or 0) - y / s
    local W, H = main:GetWidth(), main:GetHeight()
    local oL, oT, oR, oB = ns.EdgeOvershoot()
    local inside = mx >= 0 and mx <= W and my >= 0 and my <= H
    if mx > -oL and mx < W + oR and my > -oT and my < H + oB
       and not (inside and ns.OverControl()) and not ns.OverBezelControl() then
      local ex = mx < 15 and -1 or (mx > W - 16 and 1 or 0)
      local ey = my < 15 and -1 or (my > H - 16 and 1 or 0)
      if ex ~= 0 or ey ~= 0 then
        dx, dy = dx + ex, dy + ey
        edgeDir = (ey < 0 and "N" or (ey > 0 and "S" or "")) .. (ex < 0 and "W" or (ex > 0 and "E" or ""))
        edge = true
      end
    end
  end
  -- edge scrolling starts gently and speeds up while you hold it there
  if edge then edgeT = edgeT + dt else edgeT = 0 end
  local f = edge and (0.35 + 0.65 * min(1, edgeT / 0.6)) or 1
  camPX, camPY = camPX + dx * sp * f, camPY + dy * sp * f
  ClampCam()
end

local mmPoint     -- (tests: a map spot to click instead of the cursor)
local function MinimapPoint()
  if mmPoint then return mmPoint[1], mmPoint[2] end
  local x, y = GetCursorPosition()
  local s = minimap:GetEffectiveScale()
  local scale = mmCell / mmStep
  return (x / s - minimap:GetLeft()) / scale, (minimap:GetTop() - y / s) / scale
end

local KEYMAP = {dir = {LEFT=true, RIGHT=true, UP=true, DOWN=true}, wasd = {W=true, A=true, S=true, D=true}, mark = {F2=1, F3=2, F4=3}}
local function OnKeyDown(self, key)
  local use = false
  if ns.TD and ns.TD.Key and ns.TD.Key(key, true) then
    use = true
  elseif ns.SURV and ns.SURV.Key and ns.SURV.Key(key, true) then
    use = true
  elseif key == "F11" then
    ns.SetFullscreen(not DB().fullscreen); use = true
  elseif ns.CinemaKey and ns.CinemaKey(key) then
    use = true
  elseif ns.SaveDialogKey and ns.SaveDialogKey(key) then
    use = true
  elseif G and G.w and not G.over and menu and not menu:IsShown() and (gameMenu:IsShown() or objDialog:IsShown()) then
    if key == "ESCAPE" then
      if objDialog:IsShown() then objDialog:Hide() else gameMenu:Hide() end
      G.paused = gameMenu.wasPaused
      use = true
    end
  elseif G and G.w and not G.over and menu and not menu:IsShown() then
    if KEYMAP.dir[key] then keysHeld[key] = true; use = true
    -- WASD scrolls (option); Shift+W/A/S/D then reaches those command hotkeys
    elseif KEYMAP.wasd[key] and DB().wasd and not IsShiftKeyDown() and not IsControlKeyDown() then
      use = true
      -- A with Attack on the panel: a quick tap gives Attack, holding it scrolls
      -- (after a moment, so a tap never moves the view). W, S and D just scroll
      local atk
      if key == "A" then
        UpdatePanel()
        for _, b in ipairs(buttons) do
          if b:IsShown() and b.hotkey == key and b.fn and b.def and b.def.action == "attack" then atk = b; break end
        end
      end
      if atk then ns.wasdTap = {key = key, t = GetTime(), b = atk} else keysHeld[key] = true end
    elseif key == "F10" then ns.OpenGameMenu(); use = true
    elseif KEYMAP.mark[key] then
      G.bookmarks = G.bookmarks or {}
      local n = KEYMAP.mark[key]
      if IsControlKeyDown() then
        G.bookmarks[n] = {camPX, camPY}
        ns.Msg(G.human, "View " .. n .. " saved. Press " .. key .. " to return here.")
      elseif G.bookmarks[n] then
        camPX, camPY = G.bookmarks[n][1], G.bookmarks[n][2]; ClampCam()
      end
      use = true
    elseif key == "BACKSPACE" and ns.lastAlert then CenterOn(ns.lastAlert[1], ns.lastAlert[2]); use = true
    elseif key == "ESCAPE" and (placing or targeting or cardLevel ~= 0) then
      placing, targeting, cardLevel = nil, nil, 0; use = true
    elseif key == "SPACE" and sel[1] then CenterOn(sel[1].x, sel[1].y); use = true
    elseif key == "PAUSE" or (key == "P" and IsAltKeyDown()) then
      G.paused = not G.paused; use = true
      ns.Msg(G.human, G.paused and "Game paused. Press Pause (or Alt+P) to continue." or "Game resumed.")
    elseif key:match("^%d$") and key ~= "0" then
      local n = tonumber(key)
      if IsControlKeyDown() then
        groups[n] = {}
        for _, e in ipairs(sel) do tinsert(groups[n], e) end
        ns.Msg(G.human, "Group " .. n .. " set.")
      elseif groups[n] then
        wipe(sel)
        for _, e in ipairs(groups[n]) do if not e.dead then tinsert(sel, e) end end
        if sel[1] then ns.PlaySelect(sel[1]) end
        cardLevel = 0
      end
      use = true
    elseif #key == 1 and not IsControlKeyDown() and not IsAltKeyDown() then
      UpdatePanel()
      for _, b in ipairs(buttons) do
        if b:IsShown() and b.hotkey == key and b.fn then b.fn(); use = true; UpdatePanel(); break end
      end
    end
  end
  if not InCombatLockdown() then self:SetPropagateKeyboardInput(not use) end
end
local function OnKeyUp(self, key)
  if ns.TD and ns.TD.Key then ns.TD.Key(key, false) end
  if ns.SURV and ns.SURV.Key then ns.SURV.Key(key, false) end
  if KEYMAP.dir[key] or KEYMAP.wasd[key] then keysHeld[key] = nil end
  local tap = ns.wasdTap
  if tap and tap.key == key then
    ns.wasdTap = nil
    if not tap.held and tap.b:IsShown() and G and G.w and not G.over then
      tap.b.fn(); UpdatePanel()
    end
  end
end


---------------------------------------------------------------------------
-- in-game screen: Warcraft II layout (640x480 coordinates, window grows)
---------------------------------------------------------------------------
local LEFT, TOPB, RIGHTB, BOTB = 176, 16, 16, 16
local winW, winH = 800, 480
local skin = {}            -- left column / bars textures
local res = {}             -- resource bar
local status = {}          -- status line
local msgs = {}            -- message lines on the map
local I = {}               -- info panel elements
local hoverBtn

local function TitleCase(h)
  if not h then return "" end
  return (h:gsub("(%a)(%a*)", function(a, b) return a .. b:lower() end):gsub("~<Esc~>", "~<ESC~>"))
end

local function SetIconTex(t, idx)
  local sp = IconSprite()
  if not sp then t:SetColorTexture(0.2, 0.2, 0.2, 1); return end
  SetFrame(t, sp, idx or 0, false)
end

local IconSlot
do
-- an icon slot: 46x38, framed exactly like Stratagus' Warcraft II icons
-- (IconsShift): white top/left edge, two-pixel grey bottom/right edge,
-- a double black outline that turns grey on hover, and a one-pixel shift when pressed
local C_WHITE, C_GRAY, C_DARK = {252 / 255, 248 / 255, 240 / 255}, {0.5, 0.5, 0.5}, {0.25, 0.25, 0.25}
IconSlot = function(parent, x, y, clickable)
  local b = CreateFrame(clickable and "Button" or "Frame", nil, parent)
  b:SetSize(46, 38)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  local function line(set, lx, ly, w, h, c)
    local t = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    t:SetPoint("TOPLEFT", b, "TOPLEFT", lx, -ly)
    t:SetSize(w, h)
    t:SetColorTexture(c[1], c[2], c[3], 1)
    set[#set + 1] = t
    return t
  end
  local function rect(set, lx, ly, w, h, c)
    line(set, lx, ly, w, 1, c); line(set, lx, ly + h - 1, w, 1, c)
    line(set, lx, ly, 1, h, c); line(set, lx + w - 1, ly, 1, h, c)
  end
  b.up, b.down, b.inner, b.outer = {}, {}, {}, {}
  line(b.up, -1, -1, 49, 1, C_WHITE); line(b.up, -1, 0, 1, 40, C_WHITE)
  line(b.up, 0, 38, 1, 2, C_WHITE); line(b.up, 46, 0, 2, 1, C_WHITE)
  line(b.up, 1, 38, 47, 1, C_GRAY); line(b.up, 1, 39, 47, 1, C_GRAY)
  line(b.up, 46, 1, 1, 37, C_GRAY); line(b.up, 47, 1, 1, 37, C_GRAY)
  rect(b.down, 0, 0, 48, 40, C_GRAY)
  line(b.down, -1, -1, 1, 40, C_DARK); line(b.down, -1, -1, 49, 1, C_DARK); line(b.down, -1, 39, 2, 1, C_DARK)
  rect(b.inner, -3, -3, 52, 44, {0, 0, 0})
  rect(b.outer, -4, -4, 54, 46, {0, 0, 0})
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(46, 38)
  b.icon:SetPoint("TOPLEFT")
  function b:Bevel(pressed, hover)
    for _, t in ipairs(self.up) do if pressed then t:Hide() else t:Show() end end
    for _, t in ipairs(self.down) do if pressed then t:Show() else t:Hide() end end
    local c = (hover or pressed) and C_GRAY or {0, 0, 0}
    for _, t in ipairs(self.outer) do t:SetColorTexture(c[1], c[2], c[3], 1) end
    self.icon:SetPoint("TOPLEFT", pressed and 1 or 0, pressed and -1 or 0)
  end
  b:Bevel(false)
  b.hl = {Show = function() b.hover = true; b:Bevel(b.pressed, true) end,
          Hide = function() b.hover = nil; b:Bevel(b.pressed, false) end}
  function b:SetIcon(idx) if self.idx ~= idx then SetIconTex(self.icon, idx); self.idx = idx end end
  if clickable then
    b:SetScript("OnEnter", function(self) self.hl.Show() end)
    b:SetScript("OnLeave", function(self) self.pressed = nil; self.hl.Hide() end)
    b:SetScript("OnMouseDown", function(self) self.pressed = true; self:Bevel(true, self.hover) end)
    b:SetScript("OnMouseUp", function(self) self.pressed = nil; self:Bevel(false, self.hover) end)
  end
  b:Hide()
  return b
end

end
local function Bar(parent, x, y, w, h, r, g, b, border, nobg)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, nobg and 0 or 1)
  if border then
    local bd = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    bd:SetPoint("TOPLEFT", -1, 1); bd:SetPoint("BOTTOMRIGHT", 1, -1)
    bd:SetColorTexture(0.84, 0.84, 0.84, 1)
  end
  f.fill = f:CreateTexture(nil, "ARTWORK")
  f.fill:SetPoint("TOPLEFT")
  f.fill:SetHeight(h)
  f.fill:SetColorTexture(r, g, b, 1)
  f.w = w
  function f:Set(frac, r2, g2, b2)
    self.fill:SetWidth(max(0.01, self.w * max(0, min(1, frac))))
    if r2 then self.fill:SetColorTexture(r2, g2, b2, 1) end
  end
  f:Hide()
  return f
end

-- Stratagus life bar colours: dark green >= 75%, yellow >= 50%, orange >= 25%, red
local function HPColor(f)
  if f >= 0.75 then return 0, 0.56, 0 elseif f >= 0.5 then return 0.99, 0.99, 0.28
  elseif f >= 0.25 then return 0.97, 0.55, 0.08 end
  return 0.64, 0, 0
end

---------------------------------------------------------------------------
-- info panel (positions from Wargus' ui.lua, relative to 0,160)
---------------------------------------------------------------------------
local BuildInfo
do
local STAT_Y = {71, 86, 102, 118, 133, 148}
BuildInfo = function(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(176, 176)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -160)
  I.frame = f
  I.icon = IconSlot(f, 9, 9, true)
  I.icon:SetScript("OnClick", function() if sel[1] then CenterOn(sel[1].x, sel[1].y) end end)
  I.name = NewText(f, "game"); I.name:SetWrap(110, "CENTER"); I.name:SetPoint("TOP", f, "TOPLEFT", 114, -11)
  I.hp = Bar(f, 7, 50, 50, 7, 0, 0.56, 0, false, true)
  I.hpText = Label(f, "small", 35, 61, "", "CENTER")
  I.labels, I.values = {}, {}
  for i, y in ipairs(STAT_Y) do
    I.labels[i] = Label(f, "game", 100, y, "", "RIGHT")
    I.values[i] = Label(f, "game", 100, y, "", "LEFT")
  end
  I.center = Label(f, "game", 88, 86, "", "CENTER")
  I.left = Label(f, "game", 16, 71, "", "LEFT")
  I.mana = Bar(f, 103, 148, 60, 14, 0, 0.58, 0.99, true)
  I.prog = Bar(f, 12, 153, 152, 14, 48 / 255, 100 / 255, 4 / 255)
  I.progText = Label(f, "game", 50, 154, "", "LEFT")
  I.qicon = IconSlot(f, 110, 81)
  I.queue = {}
  for i = 1, 6 do
    I.queue[i] = IconSlot(f, 9 + ((i - 1) % 3) * 56, 59 + floor((i - 1) / 3) * 47, true)
    I.queue[i]:SetScript("OnClick", function() if sel[1] and sel[1].queue[i] and Mine(sel[1]) then ns.CancelQueue(sel[1], i) end end)
  end
  I.multi = {}
  for i = 1, 9 do
    local m = IconSlot(f, 9 + ((i - 1) % 3) * 56, 9 + floor((i - 1) / 3) * 54, true)
    m.slot = m:CreateTexture(nil, "BACKGROUND", nil, 2)
    m.slot:SetPoint("TOPLEFT", m, "TOPLEFT", -4, -40)
    m.slot:SetSize(54, 10)
    m.slot:SetColorTexture(0, 0, 0, 1)
    m.bar = Bar(m, -2, 42, 50, 6, 0, 0.56, 0, false, true)
    m:SetScript("OnClick", function(self)
      if not self.unit then return end
      if IsShiftKeyDown() then
        for k, s in ipairs(sel) do if s == self.unit then table.remove(sel, k); break end end
      else wipe(sel); tinsert(sel, self.unit) end
      cardLevel = 0
    end)
    I.multi[i] = m
  end
end

end
local function StatValue(e, field, base)
  local v = ns.Stat(e, field)
  local b = base or e.k[field] or v
  if v > b then return b .. "~<+" .. (v - b) .. "~>" end
  return tostring(v)
end

-- each refresh marks what it shows; whatever is left unmarked is hidden after.
-- (hiding and re-showing a button would cancel a click in progress)
local infoGen = 0
local function Keep(el) el._keep = infoGen; if not el:IsShown() then el:Show() end end
local function HideInfo()
  infoGen = infoGen + 1
  I.name:SetText(""); I.hpText:SetText(""); I.progText:SetText(""); I.center:SetText(""); I.left:SetText("")
  for i = 1, 6 do I.labels[i]:SetText(""); I.values[i]:SetText("") end
end
local function SweepInfo()
  local all = {I.icon, I.hp, I.mana, I.prog, I.qicon}
  for i = 1, 6 do all[#all + 1] = I.queue[i] end
  for i = 1, 9 do all[#all + 1] = I.multi[i]; all[#all + 1] = I.multi[i].bar end
  for _, el in ipairs(all) do if el._keep ~= infoGen and el:IsShown() then el:Hide() end end
end


local function InfoFrame(i)
  if I.frameIdx == i then return end
  I.frameIdx = i
  if not PaintFrame(skin.info, "ui/" .. RaceName() .. "/infopanel", i) then skin.info:SetColorTexture(0.16, 0.12, 0.08, 1) end
end

local function UnitUnderMouse()
  if not view:IsMouseOver() then return nil end
  local px, py = CursorInView()
  local u = ns.UnitAt(ViewToMap(px, py))
  if u and not u.hidden and not u.dead and not u.rubble and ns.Visible(u) then return u end
end

local function UpdateInfoBody()
  local e = sel[1]
  if not e then
    -- Warcraft II shows the unit under the mouse when nothing is selected
    e = UnitUnderMouse()
    if not e then InfoFrame(0); return end
  end
  local pl = G.players[G.human]
  if #sel > 1 then
    InfoFrame(0)
    for i, s in ipairs(sel) do
      local m = I.multi[i]
      if m then
        m:SetIcon(s.k.iconIdx)
        local f = max(0, s.hp / max(1, s.maxhp))
        m.bar:Set(f, HPColor(f)); Keep(m.bar)
        m.unit = s
        Keep(m)
      end
    end
    return
  end
  local k = e.k
  local mine = e.owner == G.human
  local neutral = G.players[e.owner].neutral
  local q0 = e.queue and e.queue[1]
  InfoFrame(not (mine or not ns.Enemies(G.human, e.owner)) and 0 or neutral and 0
    or ((e.building or q0) and 3 or (e.mana and 2 or 1)))
  I.icon:SetIcon(k.iconIdx); Keep(I.icon)
  I.name:SetText(k.name or e.kind)
  if not neutral then
    local f = max(0, e.hp / max(1, e.maxhp))
    I.hp:Set(f, HPColor(f)); Keep(I.hp)
    I.hpText:SetText(("%d/%d"):format(max(0, floor(e.hp)), e.maxhp))
  end
  local function stat(i, label, value) I.labels[i]:SetText(label .. ": "); I.values[i]:SetText(value) end
  if k.mine then I.center:SetText("Gold Left: " .. (e.gold or 0)); return end
  if k.oilpatch or k.platform and not mine then I.center:SetText("Oil Left: " .. (e.oil or 0)); return end
  if not mine then return end
  if e.building then
    I.prog:Set(e.progress); Keep(I.prog)
    I.progText:SetText("% Complete")
    if e.builder and not e.builder.dead then I.qicon:SetIcon(e.builder.k.iconIdx); Keep(I.qicon) end
    return
  end
  local q = e.queue and e.queue[1]
  if q then
    local frac = q.t / max(0.01, q.total)
    I.prog:Set(frac); Keep(I.prog)
    I.progText:SetText("% Complete")
    if q.research then
      I.labels[2]:SetText("Researching:")
      I.qicon:SetIcon(R.icons[(R.upgrades[q.research] or {}).icon or ""] or 0); Keep(I.qicon)
    elseif q.upgradeTo then
      I.labels[2]:SetText("Upgrading:")
      I.qicon:SetIcon(T[q.upgradeTo].iconIdx); Keep(I.qicon)
    elseif #e.queue == 1 then
      I.qicon:SetIcon(T[q.kind].iconIdx); Keep(I.qicon)
    else
      for i = 1, min(6, #e.queue) do
        local it = e.queue[i]
        I.queue[i]:SetIcon(it.kind and T[it.kind].iconIdx or 0); Keep(I.queue[i])
      end
    end
    return
  end
  if k.platform then stat(2, "Oil Left", tostring(e.oil or 0)); return end
  if k.mainfacility or k.storeSet and (k.storeSet.gold or k.storeSet.wood or k.storeSet.oil) then
    local race = ns.RACE[pl.race == 1 and 1 or 0]
    I.left:SetText("Production")
    if k.storeSet.gold then I.labels[2]:SetText("Gold: "); I.values[2]:SetText("100") end
    if k.storeSet.wood then
      I.labels[3]:SetText("Lumber: ")
      I.values[3]:SetText(ns.Count(G.human, race.mill, true) > 0 and "100~<+25~>" or "100")
    end
    if k.storeSet.oil then
      I.labels[4]:SetText("Oil: ")
      I.values[4]:SetText(ns.Count(G.human, race.refinery, true) > 0 and "100~<+25~>" or "100")
    end
    return
  end
  if k.supply and k.supply > 0 and k.building then
    I.labels[1]:SetText("Usage")
    stat(2, "Supply", tostring(pl.supply))
    stat(3, "Demand", pl.used > pl.supply and ("~<" .. pl.used .. "~>") or tostring(pl.used))
    return
  end
  if e.cargo and #e.cargo > 0 then
    for i, c in ipairs(e.cargo) do
      if I.queue[i] then I.queue[i]:SetIcon(c.k.iconIdx); Keep(I.queue[i]) end
    end
    return
  end
  local dmg, pierce = ns.Stat(e, "dmg"), ns.Stat(e, "pierce")
  if k.building then
    if pierce > 0 then
      stat(1, "Armor", StatValue(e, "armor"))
      stat(2, "Damage", floor(pierce / 2) .. "-" .. (pierce + dmg))
      stat(3, "Range", StatValue(e, "range"))
      stat(4, "Sight", StatValue(e, "sight"))
    end
    return
  end
  stat(1, "Armor", StatValue(e, "armor"))
  if dmg + pierce > 0 then
    local base = (k.pierce or 0) + (k.dmg or 0)
    local bonus = (pierce + dmg) - base
    stat(2, "Damage", floor((k.pierce or 0) / 2) .. "-" .. base .. (bonus > 0 and ("~<+" .. bonus .. "~>") or ""))
    stat(3, "Range", StatValue(e, "range"))
  end
  stat(4, "Sight", StatValue(e, "sight"))
  stat(5, "Speed", StatValue(e, "speed"))
  if e.mana then
    I.labels[6]:SetText("Mana: ")
    I.mana:Set(e.mana / 255); Keep(I.mana)
  end
  if e.carry then
    I.center:SetText("")
  end
end

---------------------------------------------------------------------------
-- command card (positions from Wargus' ui.lua)
---------------------------------------------------------------------------
local function UpdateInfo()
  HideInfo()
  UpdateInfoBody()
  SweepInfo()
end

local CARD_POS = {{9, 340}, {65, 340}, {121, 340}, {9, 387}, {65, 387}, {121, 387}, {9, 434}, {65, 434}, {121, 434}}

local function CostLine(c)
  return {c.gold or 0, c.wood or 0, c.oil or 0}
end

local function SetButton(i, b, e)
  local btn = buttons[i]
  btn.def = b
  btn.fn = function() RunButton(b) end
  btn.hotkey = b.key and b.key:upper()
  btn.hint = TitleCase(b.hint)
  local v = b.value
  btn.cost, btn.mana = nil, nil
  if b.action == "train-unit" or b.action == "build" or b.action == "upgrade-to" then
    if T[v] then btn.cost = CostLine(T[v]) end
  elseif b.action == "research" and R.upgrades[v] then
    btn.cost = CostLine(R.upgrades[v])
  elseif b.action == "cast-spell" then
    btn.mana = ns.SpellInfo(v).mana
  end
  btn:SetIcon(R.icons[b.icon or ""] or 0)
  if not btn:IsShown() then btn:Show() end
end

local function UpdateCard()
  local e = sel[1]
  local used = {}
  local function sweep()
    for i, b in ipairs(buttons) do if not used[i] and b:IsShown() then b:Hide(); b.hotkey = nil end end
  end
  if not e or not Mine(e) then cardLevel = 0; sweep(); return end
  local mixed = false
  for _, s in ipairs(sel) do if s.kind ~= e.kind then mixed = true end end
  local list = ns.ButtonsFor(e.kind, e.k.race, mixed)
  for _, b in ipairs(list) do
    local pos = b.pos
    if pos and pos >= 1 and pos <= 9 and (b.level or 0) == cardLevel and not used[pos]
       and (not mixed or GROUP_ACTIONS[b.action]) and ButtonVisible(b, e) then
      used[pos] = true
      SetButton(pos, b, e)
    end
  end
  sweep()
end

UpdatePanel = function()
  CleanSelection()
  UpdateInfo()
  UpdateCard()
end

---------------------------------------------------------------------------
-- status line: hint of the hovered button and its costs
---------------------------------------------------------------------------
local function UpdateStatus()
  local b = hoverBtn
  if b and b:IsShown() and b.hint then
    status.text:SetText(b.hint)
    local vals = {}
    if b.cost then vals = {b.cost[1], b.cost[2], b.cost[3], 0} end
    if b.mana then vals = {0, 0, 0, b.mana} end
    local x = LEFT + 2 + max(status.text:Width() + 24, floor((winW - LEFT - RIGHTB) * 0.5))
    for i = 1, 4 do
      local v = vals[i] or 0
      local ic, tx = status.icons[i], status.vals[i]
      if v > 0 then
        ic:ClearAllPoints(); ic:SetPoint("TOPLEFT", main, "BOTTOMLEFT", x, 15); ic:Show()
        tx:SetPoint("TOPLEFT", main, "BOTTOMLEFT", x + 16, 14); tx:SetText(tostring(v)); tx:Show()
        x = x + 24 + tx:Width()
      else
        ic:Hide(); tx:Hide()
      end
    end
  else
    status.text:SetText(placing and "Choose a place for the building." or (targeting and "Choose a target." or ""))
    for i = 1, 4 do status.icons[i]:Hide(); status.vals[i]:Hide() end
  end
end

---------------------------------------------------------------------------
-- skin + layout
---------------------------------------------------------------------------
local function ApplySkin()
  local race = RaceName()
  local function place(t, key, x, y, w, h)
    local im = Paint(t, key)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", main, "TOPLEFT", x, -y)
    t:SetSize(w or (im and im.w) or 176, h or (im and im.h) or 24)
  end
  place(skin.menu, "ui/" .. race .. "/menubutton", 0, 0, 176, 24)
  place(skin.minimap, "ui/" .. race .. "/minimap", 0, 24, 176, 136)
  if not PaintFrame(skin.info, "ui/" .. race .. "/infopanel", 0) then skin.info:SetColorTexture(0.16, 0.12, 0.08, 1) end
  I.frameIdx = 0
  skin.info:ClearAllPoints(); skin.info:SetPoint("TOPLEFT", main, "TOPLEFT", 0, -160); skin.info:SetSize(176, 176)
  Paint(skin.buttons, "ui/" .. race .. "/buttonpanel")
  Paint(skin.top, "ui/" .. race .. "/resource")
  Paint(skin.bottom, "ui/" .. race .. "/statusline")
  Paint(skin.right, "ui/" .. race .. "/filler-right")
  for i = 1, 4 do
    local t = i <= 3 and res.icons[i] or nil
    for _, ic in ipairs({t, status.icons[i]}) do
      if ic and not PaintFrame(ic, "ui/gold,wood,oil,mana", i - 1) then
        local c = ({{1, 0.85, 0}, {0.3, 0.6, 0.2}, {0.15, 0.15, 0.15}, {0.2, 0.4, 1}})[i]
        ic:SetColorTexture(c[1], c[2], c[3], 1)
      end
    end
  end
  if main.menuBtn then main.menuBtn:Skin() end
end
ns.ApplySkin = ApplySkin

-- no zoom: one game pixel is always a whole number of screen pixels
local function SetZoom()
  zoom = 1
  vw, vh = viewW, viewH
  world:SetScale(1)
  if G and G.w then
    ClampCam()
    lastCamX, tileKey = nil, nil
    PlaceWorld()
    DrawTiles(true)
  end
end

local function Relayout()
  if not main then return end
  winW, winH = floor(main:GetWidth() + 0.5), floor(main:GetHeight() + 0.5)
  viewW, viewH = winW - LEFT - RIGHTB, winH - TOPB - BOTB
  view:SetSize(viewW, viewH)
  skin.buttons:ClearAllPoints(); skin.buttons:SetPoint("TOPLEFT", main, "TOPLEFT", 0, -336); skin.buttons:SetSize(176, winH - 336)
  skin.top:ClearAllPoints(); skin.top:SetPoint("TOPLEFT", main, "TOPLEFT", LEFT, 0); skin.top:SetSize(winW - LEFT - RIGHTB, TOPB)
  skin.bottom:ClearAllPoints(); skin.bottom:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", LEFT, 0); skin.bottom:SetSize(winW - LEFT - RIGHTB, BOTB)
  skin.right:ClearAllPoints(); skin.right:SetPoint("TOPRIGHT", main, "TOPRIGHT", 0, 0); skin.right:SetSize(RIGHTB, winH)
  if not DB().fullscreen then DB().win2W, DB().win2H = winW, winH end
  SetZoom()
  if ns.LayoutBezel then ns.LayoutBezel() end
  if ns.UpdateScanlines then ns.UpdateScanlines() end
end
ns.Relayout = Relayout

-- game menu (F10) and objectives, on the game's own panels
local function BuildGameMenu()
  gameMenu = Dialog(main, 1)
  gameMenu:SetPoint("CENTER", view, "CENTER")
  gameMenu:SetFrameLevel(view:GetFrameLevel() + 40)
  gameMenu.title = Label(gameMenu, "large", 128, 11, "Game Menu", "CENTER")
  local function close() gameMenu:Hide(); if G and not G.over then G.paused = gameMenu.wasPaused end end
  local items = {
    {"Scenario ~!Objectives", "O", function() gameMenu:Hide(); ns.ShowObjectives() end},
    {"~!Options", "P", function() close(); ns.ShowScreen("options", true) end},
    {"~!Restart Scenario", "R", function()
      close()
      if G and G.mapIndex then ns.StartGame(G.mapIndex, true) end
    end},
    {"~!End Scenario", "E", function() close(); DB().save = nil; G = nil; ns.ShowMenu() end},
    {"~!Close Window", "C", function() close(); main:Hide() end},
  }
  gameMenu.buttons = {}
  local sv = WButton(gameMenu, "small", "~!Save", function() gameMenu:Hide(); ns.OpenSaveDialog("save", true) end, "S")
  sv:SetPoint("TOPLEFT", gameMenu, "TOPLEFT", 16, -40)
  local ld = WButton(gameMenu, "small", "~!Load", function() gameMenu:Hide(); ns.OpenSaveDialog("load", true) end, "L")
  ld:SetPoint("TOPLEFT", gameMenu, "TOPLEFT", 134, -40)
  gameMenu.buttons[1], gameMenu.buttons[2] = sv, ld
  for i, it in ipairs(items) do
    local b = WButton(gameMenu, "large", it[1], it[3], it[2])
    b:SetPoint("TOPLEFT", gameMenu, "TOPLEFT", 16, -(76 + 34 * (i - 1)))
    gameMenu.buttons[#gameMenu.buttons + 1] = b
  end
  local back = WButton(gameMenu, "large", "Return to Game (~<Esc~>)", close)
  back:SetPoint("TOPLEFT", gameMenu, "TOPLEFT", 16, -248)
  gameMenu.back = back

  objDialog = Dialog(main, 1)
  objDialog:SetPoint("CENTER", view, "CENTER")
  objDialog:SetFrameLevel(view:GetFrameLevel() + 41)
  objDialog.title = Label(objDialog, "large", 128, 11, "Objectives", "CENTER")
  objDialog.body = NewText(objDialog, "game")
  objDialog.body:SetWrap(220, "LEFT")
  objDialog.body:SetPoint("TOPLEFT", objDialog, "TOPLEFT", 18, -44)
  local ok = WButton(objDialog, "large", "~!OK", function() objDialog:Hide(); if G then G.paused = gameMenu.wasPaused end end, "O")
  ok:SetPoint("TOPLEFT", objDialog, "TOPLEFT", 16, -248)
end

---------------------------------------------------------------------------
-- Save Game / Load Game: named slots on the large panel, like Warcraft II's
---------------------------------------------------------------------------
do
local SAVE_SLOTS = 10
local function Saves() DB().saves = DB().saves or {}; return DB().saves end
local function SaveLabel(e)
  return ("%s  ~<%s~>"):format(e.name, date("%m/%d %H:%M", e.when or 0))
end
local function SlotNamed(name)
  for i, e in ipairs(Saves()) do if e.name:lower() == name:lower() then return i, e end end
end

function ns.SaveToSlot(name)
  name = (name or ""):gsub("[~|]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return false, "Type a name for the saved game." end
  local snap = Snapshot()
  if not snap then return false, "There's no game to save." end
  local list = Saves()
  local i = SlotNamed(name)
  if not i and #list >= SAVE_SLOTS then return false, "All " .. SAVE_SLOTS .. " slots are used: overwrite or delete one." end
  local e = {name = name, when = time(), map = G.map and G.map.name or G.mapName, level = G.level, time = G.time, s = snap}
  if i then table.remove(list, i) end
  table.insert(list, 1, e)            -- newest first
  return true
end

function ns.LoadFromSlot(name)
  local _, e = SlotNamed(name or "")
  if not e then return false end
  return ns.LoadSaved(e.s)
end

function ns.DeleteSlot(name)
  local i = SlotNamed(name or "")
  if i then table.remove(Saves(), i) end
end

function ns.BuildSaveDialog()
  local d = Dialog(main, 5)
  saveDialog = d
  local function pick(v)
    d.pick = v
    if d.mode == "save" then d.edit:SetText(v.name) end
    d.confirm = nil
    d:Refresh()
  end
  d.pickRow = pick
  d:SetPoint("CENTER", view, "CENTER")
  d.title = Label(d, "large", 176, 11, "Save Game", "CENTER")
  d.rows = ListRows(d, 20, 40, 312, SAVE_SLOTS, 20, "game", pick)
  d.fieldBg = d:CreateTexture(nil, "ARTWORK")
  d.fieldBg:SetColorTexture(0, 0, 0, 0.55)
  d.fieldBg:SetPoint("TOPLEFT", d, "TOPLEFT", 20, -250)
  d.fieldBg:SetSize(312, 20)
  d.field = NewText(d, "game", "OVERLAY")
  d.field:SetPoint("TOPLEFT", d, "TOPLEFT", 24, -254)
  -- WoW's edit box takes the typing; the game's own font draws it
  local eb = CreateFrame("EditBox", nil, d)
  d.edit = eb
  eb:SetPoint("TOPLEFT", d, "TOPLEFT", 20, -250)
  eb:SetSize(312, 20)
  eb:SetAutoFocus(false)
  eb:SetMaxLetters(24)
  eb:SetFontObject(ChatFontNormal)
  eb:SetTextColor(0, 0, 0, 0)
  eb:SetScript("OnTextChanged", function() d.confirm = nil; d:Refresh() end)
  eb:SetScript("OnEnterPressed", function() d.ok.fn() end)
  eb:SetScript("OnEscapePressed", function() d:Close() end)
  eb:SetScript("OnEditFocusGained", function() d:Refresh() end)
  eb:SetScript("OnEditFocusLost", function() d:Refresh() end)
  d.msg = NewText(d, "game")
  d.msg:SetPoint("TOPLEFT", d, "TOPLEFT", 20, -278)
  d.ok = WButton(d, "small", "~!Save", function()
    if d.mode == "save" then
      local name = d.edit:GetText() or ""
      local i = SlotNamed(name)
      if i and d.confirm ~= "over" then d.confirm = "over"; d:Refresh(); return end
      local ok, err = ns.SaveToSlot(name)
      if ok then
        d:Close()
        Print("Game saved as \"" .. name .. "\".")
      else d.err = err; d:Refresh() end
    elseif d.pick then
      local pick = d.pick
      d:Close(true)
      if not ns.LoadFromSlot(pick.name) then ns.ShowMenu() end
    end
  end, "S")
  d.ok:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -306)
  d.del = WButton(d, "small", "~!Delete", function()
    if not d.pick then return end
    if d.confirm ~= "del" then d.confirm = "del"; d:Refresh(); return end
    ns.DeleteSlot(d.pick.name); d.pick, d.confirm = nil, nil
    if d.mode == "save" then d.edit:SetText("") end
    d:Refresh()
  end, "D")
  d.del:SetPoint("TOPLEFT", d, "TOPLEFT", 123, -306)
  d.cancel = WButton(d, "small", "~!Cancel", function() d:Close() end, "C")
  d.cancel:SetPoint("TOPLEFT", d, "TOPLEFT", 230, -306)
  d.blink = 0
  d:SetScript("OnUpdate", function(self, dt)
    self.blink = (self.blink + dt) % 1
    if self.mode == "save" then
      local typed = self.edit:GetText() or ""
      local caret = self.edit:HasFocus() and self.blink < 0.5 and "_" or ""
      self.field:SetText(typed:gsub("~", "") .. caret)
    end
  end)

  function d:Refresh()
    self:Skin()
    self.title:SetText(self.mode == "save" and "Save Game" or "Load Game")
    local list = Saves()
    local still
    for _, e in ipairs(list) do if e == self.pick then still = true end end
    if not still then self.pick = nil end
    FillRows(self.rows, list, 0, self.pick, SaveLabel)
    local name = self.edit:GetText() or ""
    local msg
    if self.err then msg = self.err; self.err = nil
    elseif self.confirm == "del" then msg = "Press Delete again to erase \"" .. self.pick.name .. "\"."
    elseif self.confirm == "over" then msg = "Press Save again to replace \"" .. name .. "\"."
    elseif #list == 0 then msg = "No saved games."
    elseif self.pick then
      local mins = floor((self.pick.time or 0) / 60)
      msg = ("%s, %d:%02d played"):format(self.pick.map or "?", floor(mins / 60), mins % 60)
    end
    self.msg:SetText(msg or "")
    if self.mode == "save" then
      self.fieldBg:Show(); self.field:Show(); self.edit:Show()
      self.ok:SetLabel("~!Save")
      self.ok:SetDisabled(name:gsub("%s", "") == "")
    else
      self.fieldBg:Hide(); self.field:Hide(); self.edit:Hide()
      self.ok:SetLabel("~!Load")
      self.ok:SetDisabled(not self.pick)
    end
    self.del:SetDisabled(not self.pick)
    self.cancel:Skin()
  end

  function d:Close(loading)
    self.edit:ClearFocus()
    self:Hide()
    if loading then return end
    if self.fromMenu then return end
    if G and not G.over then G.paused = gameMenu.wasPaused end
  end
end

function ns.OpenSaveDialog(mode, fromGameMenu)
  local d = saveDialog
  if mode == "save" and not (G and not G.over and G.w) then return end
  d.mode, d.pick, d.confirm, d.err = mode, nil, nil, nil
  d.fromMenu = menu and menu:IsShown()
  if not d.fromMenu and not fromGameMenu and G and not G.over and not gameMenu:IsShown() and not objDialog:IsShown() then
    gameMenu.wasPaused = G.paused
  end
  if G and not G.over then G.paused = true end
  d:SetFrameLevel(max(view:GetFrameLevel() + 42, main:GetFrameLevel() + 60))
  d.edit:SetText("")
  if mode == "save" then
    local base = G.level and ((TidesAloftData.texts or {})[G.level] or {}).title or (G.map and G.map.name) or "Game"
    d.edit:SetText((base:gsub("~.", "")):sub(1, 24))
  end
  d:Show()
  d:Refresh()
  if mode == "save" then d.edit:SetFocus(); d.edit:HighlightText() end
end

function ns.SaveDialogKey(key)
  local d = saveDialog
  if not (d and d:IsShown()) then return false end
  if key == "ESCAPE" then d:Close()
  elseif key == "ENTER" then d.ok.fn()
  elseif key == "UP" or key == "DOWN" then
    local list, at = Saves(), 0
    for i, e in ipairs(list) do if e == d.pick then at = i end end
    at = math.min(#list, math.max(1, at + (key == "UP" and -1 or 1)))
    if list[at] then d.pickRow(list[at]) end
  else
    for _, b in ipairs({d.ok, d.del, d.cancel}) do
      if b.hotkey == key and not b.disabled then b.fn() end
    end
  end
  return true
end
end

function ns.OpenGameMenu()
  if not G or G.over then return end
  if gameMenu:IsShown() then return end
  gameMenu.wasPaused = G.paused
  G.paused = true
  gameMenu:Skin(); objDialog:Skin()
  for _, b in ipairs(gameMenu.buttons) do b:Skin() end
  gameMenu.back:Skin()
  gameMenu:Show()
end

local function ShowObjectives()
  if not G then return end
  local texts = TidesAloftData.texts or {}
  local tx = G.level and texts[G.level]
  objDialog.body:SetText(tx and tx.objectives and table.concat(tx.objectives, "\n")
    or (G.level and "Complete the mission." or "Destroy all your enemies."))
  objDialog:Skin()
  if not gameMenu:IsShown() then gameMenu.wasPaused = G.paused end
  G.paused = true
  objDialog:Show()
end
ns.ShowObjectives = ShowObjectives

local function UpdateCursor(dt)
  -- scroll arrows wherever the edge scroll is active, even past the window edge
  if edgeDir and G and G.w and not menu:IsShown() then SetCur(edgeDir, dt); return end
  if not main:IsMouseOver() then
    if curKind then SetCur(nil) end
    return
  end
  if menu:IsShown() or gameMenu:IsShown() or objDialog:IsShown() or not G then SetCur("point", dt); return end
  if view:IsMouseOver() then
    local px, py = CursorInView()
    local u = ns.UnitAt(ViewToMap(px, py))
    if u and (u.hidden or not ns.Visible(u)) then u = nil end
    if targeting then
      if u and ns.Enemies(G.human, u.owner) then SetCur("enemy", dt)
      elseif u then SetCur("friend", dt)
      else SetCur("target", dt) end
    elseif u and not placing then SetCur("glass", dt)
    else SetCur("point", dt) end
  else
    SetCur(targeting and "target" or "point", dt)
  end
end

---------------------------------------------------------------------------
-- the window: pixel-perfect scale, retro monitor bezel, power button + light
---------------------------------------------------------------------------
do
  local BZ = ns.BEZEL
  local P = "Interface\\AddOns\\TidesAloft\\Bezel\\"
  local pieces, tiles = {}, {}
  local bez = {}           -- led, button, scan, crt...
  local px1 = 1            -- WoW UI units of `main` per physical pixel (set by ApplyScale)
  local bscale = 1         -- bezel design units -> main units

  -- physical pixels per game pixel: the biggest whole number that fits, unless set
  local function ChooseScale(gw, gh)
    local pw, ph = GetPhysicalScreenSize()
    pw, ph = pw or 1920, ph or 1080
    local bz = BZ and (ph / 1080 * 1.1) or 0            -- bezel thickness in physical px per design unit
    local full = DB().fullscreen
    local bw = (BZ and not full) and (BZ.side * 2) * bz or 0
    local bh = (BZ and not full) and (BZ.top + BZ.chin) * bz or 0
    local mode = DB().pixelScale or "auto"
    local fit = full and min(pw / gw, ph / gh) or min((pw * 0.96 - bw) / gw, (ph * 0.94 - bh) / gh)
    local n
    if mode == "fill" then n = max(0.5, fit)
    elseif mode == "auto" then n = max(1, floor(fit))
    else n = tonumber(mode) or 1 end
    return n, bz, pw, ph
  end

  -- set main's scale so one game pixel is exactly n screen pixels, whatever
  -- WoW's UI scale and the monitor's resolution
  function ns.ApplyScale()
    if not main then return end
    local n, bz, pw, ph = ChooseScale(640, 480)
    ns.pixelN = n
    if ns.UpdateHires then ns.UpdateHires() end
    local perUnit = ph / 768                              -- physical px per UI unit at effective scale 1
    local eff = n / perUnit
    main:SetScale(eff / UIParent:GetEffectiveScale())
    px1 = 1 / n
    bscale = bz / n
    if DB().fullscreen then
      -- Warcraft II full screen: the game is the whole monitor, more map shown
      -- the bigger it is; leftover pixels (if any) split evenly as black edges
      -- size from WoW's own interface area (what's really on screen), not
      -- from the reported physical size, which can disagree with the window
      local us, ms = UIParent:GetEffectiveScale(), main:GetEffectiveScale()
      local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
      local W, H = floor(pw / n), floor(ph / n)
      if uw and uw > 0 and us and ms and ms > 0 then W, H = ceil(uw * us / ms - 0.01), ceil(uh * us / ms - 0.01) end
      if main.SetResizeBounds then main:SetResizeBounds(640, 480, max(640, W), max(480, H)) end
      main:SetFrameStrata("FULLSCREEN_DIALOG")
      -- no casing margins and no keep-on-screen nudging, or WoW pushes the
      -- frame away from the corner to make room for the (hidden) bezel
      main:SetClampedToScreen(false)
      main:SetHitRectInsets(0, 0, 0, 0)
      main:SetClampRectInsets(0, 0, 0, 0)
      main:ClearAllPoints()
      main:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
      main:SetSize(W, H)
      if ns.LayoutBezel then ns.LayoutBezel() end
      if ns.FitScreens then ns.FitScreens() end; if ns.FixLevels then ns.FixLevels() end
      return
    end
    main:SetFrameStrata("HIGH")
    main:SetClampedToScreen(true)
    -- how big the window may grow at this scale
    if main.SetResizeBounds then
      local maxW = floor((pw * 0.98 - (BZ and BZ.side * 2 * bz or 0)) / n)
      local maxH = floor((ph * 0.96 - (BZ and (BZ.top + BZ.chin) * bz or 0)) / n)
      main:SetResizeBounds(640, 480, max(640, maxW), max(480, maxH))
    end
    if ns.LayoutBezel then ns.LayoutBezel() end
      if ns.FitScreens then ns.FitScreens() end; if ns.FixLevels then ns.FixLevels() end
  end

  -- keep the window on whole screen pixels (crisp sprites, no shimmer)
  function ns.SnapWindow()
    if not main or DB().fullscreen then return end
    local l, t = main:GetLeft(), main:GetTop()
    if not l then return end
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", floor(l + 0.5), floor(t + 0.5))
    local w, h = main:GetWidth(), main:GetHeight()
    if w ~= floor(w) or h ~= floor(h) then main:SetSize(floor(w + 0.5), floor(h + 0.5)) end
  end

  local function Tex(layer, sub)
    local t = main:CreateTexture(nil, layer or "BACKGROUND", nil, sub or -6)
    return t
  end

  -- every edge on a whole screen pixel, so neighbouring pieces meet exactly
  local function q(v) return floor(v / px1 + 0.5) * px1 end
  local function Place(t, name, x, y, w, h, u)
    local pc = BZ.pieces[name]
    local col = DB().bezel or "beige"
    t:SetTexture(P .. col .. "_" .. name, nil, nil, "LINEAR")
    t:SetTexCoord(0, (u or 1) * pc.u, 0, pc.v)
    t:ClearAllPoints()
    local x0, y0 = q(x), q(y)
    t:SetPoint("TOPLEFT", main, "TOPLEFT", x0, -y0)
    t:SetSize(max(px1, q(x + w) - x0), max(px1, q(y + h) - y0))
    t:Show()
  end

  function ns.LayoutBezel()
    if not BZ or not main then return end
    local full = DB().fullscreen
    local on = DB().bezel ~= "off" and not full
    local W, H = main:GetWidth(), main:GetHeight()
    local b = bscale
    for _, t in pairs(pieces) do t:Hide() end
    for _, t in ipairs(tiles) do t:Hide() end
    if bez.button then bez.button:SetShown(on); bez.led:SetShown(on); bez.grip:SetShown(on) end
    if not on then
      main:SetHitRectInsets(0, 0, 0, 0)
      main:SetClampRectInsets(0, 0, 0, 0)
      bez.grip2:SetShown(not full)
      return
    end
    bez.grip2:Hide()
    local pc = BZ.pieces
    local function piece(name, x, y)
      pieces[name] = pieces[name] or Tex()
      Place(pieces[name], name, x, y, pc[name].w * b, pc[name].h * b)
    end
    local function rx(name) return W + (pc[name].x0 - BZ.refW) * b end   -- right-anchored
    local function by(name) return H + (pc[name].y0 - BZ.refH) * b end   -- bottom-anchored
    piece("tl", pc.tl.x0 * b, pc.tl.y0 * b)
    piece("tr", rx("tr"), pc.tr.y0 * b)
    piece("bl", pc.bl.x0 * b, by("bl"))
    piece("br", rx("br"), by("br"))
    -- tiling strips between the fixed pieces
    local n = 0
    local function strip(name, x0, y0, length, horiz)
      local step = q(BZ.tile * b)
      x0, y0, length = q(x0), q(y0), q(length)
      local pos = 0
      while pos < length - 0.01 do
        n = n + 1
        local t = tiles[n]
        if not t then t = Tex(); tiles[n] = t end
        local len = min(step, length - pos)
        local frac = len / step
        local p = pc[name]
        if horiz then
          Place(t, name, x0 + pos, y0, len, p.h * b)
          t:SetTexCoord(0, frac * p.u, 0, p.v)
        else
          Place(t, name, x0, y0 + pos, p.w * b, len)
          t:SetTexCoord(0, p.u, 0, frac * p.v)
        end
        pos = pos + len
      end
    end
    strip("top", BZ.corner * b, pc.top.y0 * b, W - 2 * BZ.corner * b, true)
    strip("left", pc.left.x0 * b, BZ.corner * b, H - 2 * BZ.corner * b, false)
    strip("right", rx("right"), BZ.corner * b, H - 2 * BZ.corner * b, false)
    local bx0 = (pc.bl.x0 + pc.bl.w) * b
    local bx1 = rx("br")
    strip("bottom", bx0, by("bottom"), bx1 - bx0, true)
    pieces.plate = pieces.plate or Tex(nil, -5)
    Place(pieces.plate, "plate", W / 2 - pc.plate.w * b / 2, by("plate"), pc.plate.w * b, pc.plate.h * b)
    -- power button, light, resize grip
    local bt = bez.button
    bt:ClearAllPoints()
    bt:SetSize(BZ.button.r * 2 * b, BZ.button.r * 2 * b)
    bt:SetPoint("CENTER", main, "BOTTOMLEFT", BZ.button.x * b, -BZ.button.y * b)
    bez.led:ClearAllPoints()
    bez.led:SetSize(32 * b, 32 * b)
    bez.led:SetPoint("CENTER", main, "BOTTOMLEFT", BZ.led.x * b, -BZ.led.y * b)
    bez.grip:ClearAllPoints()
    bez.grip:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", (BZ.side - 18) * b, -(BZ.chin - 18) * b)
    bez.grip:SetSize(16 * b, 16 * b)
    -- the bezel is part of the window: drag it, keep it on screen
    main:SetHitRectInsets(-BZ.side * b, -BZ.side * b, -BZ.top * b, -BZ.chin * b)
    main:SetClampRectInsets(-BZ.side * b, BZ.side * b, BZ.top * b, -BZ.chin * b)
    ns.UpdateLED()
  end

  function ns.UpdateLED()
    if not bez.led then return end
    local G2 = ns.state and ns.state()
    local paused = (menu and menu:IsShown()) or (G2 and G2.paused)
    if bez.crtT then bez.led:SetVertexColor(0.2, 0.2, 0.2, 0.4)
    elseif paused then bez.led:SetVertexColor(1, 0.65, 0.1, 1)
    else bez.led:SetVertexColor(0.3, 1, 0.35, 1) end
  end

  -- CRT switch-off: the picture collapses to a bright line, then a dot
  local function CRTFrame()
    local f = CreateFrame("Frame", nil, main)
    f:SetAllPoints(main)
    f:SetFrameLevel(main:GetFrameLevel() + 80)
    f.top = f:CreateTexture(nil, "OVERLAY", nil, 1); f.top:SetColorTexture(0, 0, 0, 1)
    f.bot = f:CreateTexture(nil, "OVERLAY", nil, 1); f.bot:SetColorTexture(0, 0, 0, 1)
    f.line = f:CreateTexture(nil, "OVERLAY", nil, 3); f.line:SetColorTexture(1, 1, 1, 1)
    f.glow = f:CreateTexture(nil, "OVERLAY", nil, 2); f.glow:SetTexture(P .. "led"); f.glow:SetBlendMode("ADD")
    f:Hide()
    return f
  end

  local function CRTDraw(f, p)   -- p: 0 = full picture ... 1 = black
    local W, H = main:GetWidth(), main:GetHeight()
    local open = H * max(0, 1 - p / 0.55)                -- picture height still visible
    local lineW = W * (p < 0.55 and 1 or max(0, 1 - (p - 0.55) / 0.35))
    f.top:ClearAllPoints(); f.top:SetPoint("TOPLEFT"); f.top:SetPoint("TOPRIGHT"); f.top:SetHeight(max(0.01, (H - open) / 2))
    f.bot:ClearAllPoints(); f.bot:SetPoint("BOTTOMLEFT"); f.bot:SetPoint("BOTTOMRIGHT"); f.bot:SetHeight(max(0.01, (H - open) / 2))
    f.line:ClearAllPoints(); f.line:SetPoint("CENTER"); f.line:SetSize(max(0.01, lineW), max(1 * px1, min(open, 3 * px1)))
    f.line:SetAlpha(p < 0.9 and 1 or max(0, (1 - p) * 10))
    f.glow:ClearAllPoints(); f.glow:SetPoint("CENTER"); f.glow:SetSize(max(1, lineW * 0.15 + 20), 40)
    f.glow:SetAlpha(p > 0.5 and p < 0.95 and 0.8 or 0)
    if p >= 1 then
      -- fully dark: cover everything
      f.top:SetHeight(H / 2); f.bot:SetHeight(H / 2)
    end
  end

  local function RunCRT(off, done)
    local f = bez.crt
    f:Show()
    bez.crtT = 0
    ns.UpdateLED()
    local dur = off and 0.45 or 0.35
    f:SetScript("OnUpdate", function(_, el)
      bez.crtT = bez.crtT + el
      local t = min(1, bez.crtT / dur)
      CRTDraw(f, off and t or (1 - t))
      if t >= 1 then
        f:SetScript("OnUpdate", nil)
        bez.crtT = nil
        if not off then f:Hide() end
        ns.UpdateLED()
        if done then done() end
      end
    end)
  end

  function ns.PowerOff()
    if bez.crtT then return end
    ns.StopAllSound()   -- (the sound goes when the button's pressed, not after the screen's animation)
    ns.PlayUI("click")
    RunCRT(true, function() main:Hide(); bez.crt:Hide() end)
  end
  function ns.PowerOn()
    if bez.crt and DB().crtAnim ~= false then RunCRT(false) end
  end

  -- optional scanlines over the map
  function ns.UpdateScanlines()
    if not bez.scan then return end
    if DB().scanlines then
      bez.scan:SetTexture(P .. "scanlines", "REPEAT", "REPEAT", "NEAREST")
      local w, h = view:GetWidth() or 640, view:GetHeight() or 480
      bez.scan:SetTexCoord(0, w / 8, 0, h / 8)
      bez.scan:Show()
    else
      bez.scan:Hide()
    end
  end

  function ns.BuildBezel()
    if not BZ then return end
    local bt = CreateFrame("Button", nil, main)
    bt:SetFrameLevel(main:GetFrameLevel() + 60)
    bt.hl = bt:CreateTexture(nil, "HIGHLIGHT")
    bt.hl:SetAllPoints(); bt.hl:SetTexture(P .. "led"); bt.hl:SetBlendMode("ADD"); bt.hl:SetVertexColor(1, 1, 1, 0.25)
    bt:SetScript("OnClick", function() ns.PowerOff() end)
    bt:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Power: switch off (your game is saved)"); GameTooltip:Show()
    end)
    bt:SetScript("OnLeave", function() GameTooltip:Hide() end)
    bez.button = bt
    local led = main:CreateTexture(nil, "ARTWORK", nil, 1)
    led:SetTexture(P .. "led"); led:SetBlendMode("ADD")
    bez.led = led
    local grip = CreateFrame("Button", nil, main)
    grip:SetFrameLevel(main:GetFrameLevel() + 60)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetAlpha(0.6)
    grip:SetScript("OnMouseDown", function() main:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function() main:StopMovingOrSizing(); ns.SnapWindow(); ns.Relayout() end)
    bez.grip = grip
    -- grip used when the bezel is switched off
    local g2 = CreateFrame("Button", nil, main)
    g2:SetSize(16, 16)
    g2:SetPoint("BOTTOMRIGHT", -1, 1)
    g2:SetFrameLevel(main:GetFrameLevel() + 60)
    g2:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    g2:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    g2:SetScript("OnMouseDown", function() main:StartSizing("BOTTOMRIGHT") end)
    g2:SetScript("OnMouseUp", function() main:StopMovingOrSizing(); ns.SnapWindow(); ns.Relayout() end)
    bez.grip2 = g2
    bez.scan = overlayLayer:CreateTexture(nil, "OVERLAY", nil, 7)
    bez.scan:SetAllPoints(view)
    bez.scan:Hide()
    bez.crt = CRTFrame()
  end

  -- how far past the screen's edge the mouse still edge-scrolls (main units):
  -- across the bezel and a little beyond the window
  function ns.EdgeOvershoot()
    if DB().fullscreen then return 1e5, 1e5, 1e5, 1e5 end
    local extra = 96
    if BZ and DB().bezel ~= "off" then
      local b = bscale
      return BZ.side * b + extra, BZ.top * b + extra, BZ.side * b + extra, BZ.chin * b + extra
    end
    return extra, extra, extra, extra
  end
  -- the mouse is on one of the game's buttons or the minimap (they come first)
  function ns.OverControl()
    local f
    if GetMouseFoci then f = GetMouseFoci(); f = f and f[1] elseif GetMouseFocus then f = GetMouseFocus() end
    if not f or f == main or f == view then return false end
    return f == minimap or (f.GetObjectType and f:GetObjectType() == "Button") or false
  end
  function ns.OverBezelControl()
    if not bez.button or DB().fullscreen or DB().bezel == "off" then return false end
    return bez.button:IsMouseOver() or bez.grip:IsMouseOver()
  end

  -- full screen (F11): the game fills the whole WoW screen like the original;
  -- windowed brings back the monitor where it was
  function ns.SetFullscreen(on)
    on = on and true or false
    if not main or on == (DB().fullscreen and true or false) then return end
    local us = UIParent:GetEffectiveScale()
    if on then
      local l, t = main:GetLeft(), main:GetTop()
      if l then local ms = main:GetEffectiveScale(); DB().winPos = {l * ms / us, t * ms / us} end
    end
    DB().fullscreen = on or nil
    ns.ApplyScale()
    if not on then
      main:SetSize(DB().win2W or 800, DB().win2H or 480)
      main:ClearAllPoints()
      local p = DB().winPos
      if p then
        local ms = main:GetEffectiveScale()
        main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1] * us / ms, p[2] * us / ms)
      else
        main:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
      end
      ns.SnapWindow()
    end
    ns.Relayout()
    if main:IsShown() then ns.ApplyVolumes() end      -- also locks/unlocks the cursor
  end
end


---------------------------------------------------------------------------
-- frames
---------------------------------------------------------------------------
local screens = {}
local BuildView, BuildSide, BuildBars, OnFrameUpdate, OnFrameUpdateBody

local function BuildFrames()
  main = CreateFrame("Frame", "TidesAloftFrame", UIParent)
  main:SetClampedToScreen(true)
  main:SetFrameStrata("HIGH")
  main:SetMovable(true)
  main:SetResizable(true)
  main:SetSize(DB().win2W or 800, DB().win2H or 480)
  main:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  zoom = 1
  main:EnableMouse(true)
  main:RegisterForDrag("LeftButton")
  main:SetScript("OnDragStart", function(self) if not DB().fullscreen then self:StartMoving() end end)
  main:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); ns.SnapWindow() end)
  main:EnableKeyboard(true)
  main:SetScript("OnKeyDown", OnKeyDown)
  main:SetScript("OnKeyUp", OnKeyUp)
  main:SetScript("OnShow", function()
    ns.ApplyVolumes()
    ns.ApplyScale()
    ns.SnapWindow()
    ns.PowerOn()
  end)
  main:SetScript("OnHide", function()
    if ns.StopMovie then ns.StopMovie(true) end
    wipe(keysHeld); ns.wasdTap = nil; pan = nil; drag = nil
    -- music, narration, the act fanfare, a movie's soundtrack: everything the addon started
    if ns.StopAllSound() then
      C_Timer.After(0.3, function() if not main:IsShown() then ns.RestoreVolumes() end end)
    else
      ns.RestoreVolumes()
    end
    SetCur(nil)
    -- a Survivors or Hold the Line run pauses and is saved; else a campaign game is
    if not (ns.PutAwayRuns and ns.PutAwayRuns()) and G and not G.over and G.w then DB().save = Snapshot(); DB().lastMode = "camp" end
  end)
  main:Hide()
  tinsert(UISpecialFrames, "TidesAloftFrame")
  local black = main:CreateTexture(nil, "BACKGROUND", nil, -8)
  black:SetAllPoints()
  black:SetColorTexture(0, 0, 0, 1)

  -- Warcraft II frame pieces
  for _, k in ipairs({"menu", "minimap", "info", "buttons", "top", "bottom", "right"}) do
    skin[k] = main:CreateTexture(nil, "BACKGROUND")
  end
  BuildView()
  BuildSide()
  BuildBars()
  BuildGameMenu()
  ns.BuildSaveDialog()
  ns.BuildMenu()
  ns.BuildCinema()
  ApplySkin()
  ns.ApplyScale()
  Relayout()
  main:SetScript("OnUpdate", OnFrameUpdate)
end

BuildView = function()
  view = CreateFrame("Frame", nil, main)
  view:SetPoint("TOPLEFT", LEFT, -TOPB)
  view:SetSize(viewW, viewH)
  view:SetClipsChildren(true)
  view:EnableMouse(true)
  view:SetScript("OnMouseDown", OnViewDown)
  view:SetScript("OnMouseUp", OnViewUp)
  view:EnableMouseWheel(true)
  -- mouse wheel scrolls the map: up/down, or left/right with Shift
  view:SetScript("OnMouseWheel", function(_, delta)
    if not G or not G.w then return end
    local step = 3 * TS * (DB().scrollSpeed or 900) / 900
    if IsShiftKeyDown() then camPX = camPX - delta * step else camPY = camPY - delta * step end
    ClampCam()
  end)
  local bg = view:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 1)
  world = CreateFrame("Frame", nil, view)
  world:SetSize(TS, TS)
  world:SetPoint("TOPLEFT")
  Pool("bld", world, "BORDER", 0)
  Pool("bldm", world, "BORDER", 1)
  Pool("units", world, "ARTWORK", 0)
  Pool("unitsm", world, "ARTWORK", 1)
  Pool("air", world, "OVERLAY", 2)
  Pool("airm", world, "OVERLAY", 3)
  Pool("fx", world, "OVERLAY", 5)
  fogFrame = CreateFrame("Frame", nil, world)
  fogFrame:SetAllPoints(world)
  fogFrame:SetFrameLevel(world:GetFrameLevel() + 2)
  overlayLayer = CreateFrame("Frame", nil, view)
  overlayLayer:SetAllPoints()
  overlayLayer:SetFrameLevel(world:GetFrameLevel() + 6)
  Pool("ov", overlayLayer, "OVERLAY")
  for i = 1, 4 do msgs[i] = Label(overlayLayer, "game", 4, 4 + (i - 1) * 16, "", "LEFT") end
end

BuildSide = function()
  -- menu button
  main.menuBtn = WButton(main, "thin-medium", "Menu (~<F10~>)", function() ns.OpenGameMenu() end)
  main.menuBtn:SetPoint("TOPLEFT", main, "TOPLEFT", 24, -2)

  -- minimap (24,26) 128x128
  minimap = CreateFrame("Frame", nil, main)
  minimap:SetSize(MM, MM)
  minimap:SetPoint("TOPLEFT", main, "TOPLEFT", 24, -26)
  minimap:EnableMouse(true)
  minimap:SetScript("OnMouseDown", function(_, btn)
    if not G or not G.w then return end
    if btn == "LeftButton" then
      if targeting then ApplyTarget(MinimapPoint()); return end
      minimap.dragging = true; CenterOn(MinimapPoint())
    elseif btn == "RightButton" then IssueSmart(MinimapPoint()) end
  end)
  minimap:SetScript("OnMouseUp", function() minimap.dragging = false end)
  local mmbg = minimap:CreateTexture(nil, "BACKGROUND", nil, -8)
  mmbg:SetAllPoints(); mmbg:SetColorTexture(0, 0, 0, 1)
  Pool("mm", minimap, "ARTWORK")

  BuildInfo(main)

  -- command card
  for i = 1, 9 do
    local b = IconSlot(main, CARD_POS[i][1], CARD_POS[i][2], true)
    b:SetScript("OnClick", function(self) if self.fn then self.fn(); ns.PlayUI("click"); UpdatePanel() end end)
    b:SetScript("OnEnter", function(self) hoverBtn = self; self.hl.Show() end)
    b:SetScript("OnLeave", function(self)
      if hoverBtn == self then hoverBtn = nil end
      self.pressed = nil; self.hl.Hide()
    end)
    buttons[i] = b
  end
end

BuildBars = function()
  -- resource bar (176,0): gold, lumber, oil, then food on the right
  res.icons, res.vals = {}, {}
  for i = 1, 3 do
    local t = main:CreateTexture(nil, "ARTWORK")
    t:SetSize(14, 14)
    t:SetPoint("TOPLEFT", main, "TOPLEFT", LEFT + (i - 1) * 75, 0)
    res.icons[i] = t
    res.vals[i] = Label(main, "game", LEFT + (i - 1) * 75 + 18, 1, "", "LEFT")
  end
  res.food = NewText(main, "game")
  res.food:SetPoint("TOPRIGHT", main, "TOPRIGHT", -RIGHTB - 8, -1)
  res.clock = NewText(main, "game")
  res.clock:SetPoint("TOPLEFT", main, "TOPLEFT", LEFT + 232, -1)

  -- status line (176, H-16)
  status.text = NewText(main, "game")
  status.text:SetPoint("TOPLEFT", main, "BOTTOMLEFT", LEFT + 2, 14)
  status.icons, status.vals = {}, {}
  for i = 1, 4 do
    local t = main:CreateTexture(nil, "ARTWORK")
    t:SetSize(14, 14)
    t:Hide()
    status.icons[i] = t
    status.vals[i] = NewText(main, "game")
  end

  main:SetScript("OnSizeChanged", function() Relayout() end)
  ns.BuildBezel()
end

local mmAcc, panelAcc = 0, 0
local perf = {t = 0, n = 0, ms = 0, worst = 0}
OnFrameUpdate = function(_, elapsed)
    local t0 = DB().perf and debugprofilestop and debugprofilestop()
    OnFrameUpdateBody(nil, elapsed)
    if t0 then
      local ms = debugprofilestop() - t0
      perf.ms, perf.n, perf.t = perf.ms + ms, perf.n + 1, perf.t + elapsed
      if ms > perf.worst then perf.worst = ms end
      if perf.t >= 1 then
        res.perf = res.perf or NewText(main, "small")
        res.perf:SetPoint("TOPLEFT", main, "TOPLEFT", LEFT + 300, -4)
        res.perf:SetText(("%d fps  addon %.2f ms/frame (worst %.1f)"):format(GetFramerate and floor(GetFramerate() + 0.5) or 0,
          perf.ms / perf.n, perf.worst))
        res.perf:Show()
        perf.t, perf.n, perf.ms, perf.worst = 0, 0, 0, 0
      end
    elseif res.perf then res.perf:Hide() end
end
OnFrameUpdateBody = function(_, elapsed)
    UpdateCursor(elapsed)
    if menu:IsShown() then ns.MenuTick(elapsed) end
    if not G or not G.w or menu:IsShown() then return end
    if not G.paused then ns.Tick(elapsed) end
    if minimap.dragging then
      if IsMouseButtonDown("LeftButton") then CenterOn(MinimapPoint()) else minimap.dragging = false end
    end
    Scroll(elapsed)
    PlaceWorld()
    DrawTiles(false)
    if clickFlash then clickFlash.dt = elapsed end
    DrawScene()
    ns.SoundTick(G, elapsed)
    UpdateStatus()
    mmAcc = mmAcc + elapsed
    if mmAcc > 0.35 then
      mmAcc = 0
      RecolorMinimap()
      DrawMinimapUnits()
    end
    panelAcc = panelAcc + elapsed
    if panelAcc > 0.2 then
      panelAcc = 0
      local pl = G.players[G.human]
      res.vals[1]:SetText(tostring(pl.gold))
      res.vals[2]:SetText(tostring(pl.wood))
      res.vals[3]:SetText(tostring(pl.oil))
      res.food:SetText(("Food: %s/%d"):format(pl.used > pl.supply and ("~<" .. pl.used .. "~>") or pl.used, pl.supply))
      res.clock:SetText(G.paused and "~<Paused~>" or "")
      ns.UpdateLED()
      UpdatePanel()
      -- (a long story line wraps inside the map view; each line starts below the one before)
      local mw, y = view:GetWidth() - 8, 4
      for i = 1, 4 do
        local m = G.msgs[#G.msgs - 4 + i]
        local t = msgs[i]
        if t.maxw ~= mw then t:SetWrap(mw, "LEFT") end
        t:SetText(m and m.text or "")
        t:SetPoint("TOPLEFT", overlayLayer, "TOPLEFT", 4, -y)
        if m then y = y + max(16, t:Height()) end
      end
      if G.over and not screens.results:IsShown() then ns.ShowResults() end
    end
end

---------------------------------------------------------------------------
-- out-of-game screens (main menu, campaigns, custom game, options,
-- briefing, results) - layouts follow Wargus' menus at 640x480
---------------------------------------------------------------------------
local function AllMaps() return TidesAloftData and TidesAloftData.maps or {} end
local function Texts() return TidesAloftData and TidesAloftData.texts or {} end
local function HideScreens()
  for _, s in pairs(screens) do s:Hide() end
  menu:Hide()
  view:Show()
  ns.UpdateLED()
end
do

local function MissionList(race, exp)
  local out = {}
  for i, m in ipairs(AllMaps()) do
    local lv = ns.LevelKey(m)
    if lv and lv:find("^level") then   -- (lore campaigns' cc_ missions have lists of their own)
      local isExp = lv:find("^levelx") ~= nil
      local r = lv:sub(-1) == "o" and 1 or 0
      if r == race and isExp == (exp and true or false) then out[#out + 1] = {i = i, level = lv} end
    end
  end
  table.sort(out, function(a, b) return a.level < b.level end)
  return out
end

-- a lore campaign's missions that have a map, in the campaign's order
function ns.CustomMissionList(key)
  local c = ns.CUSTOM and ns.CUSTOM.campaigns[key]
  local out, at = {}, {}
  for i, m in ipairs(AllMaps()) do local lv = ns.LevelKey(m); if lv then at[lv] = at[lv] or i end end
  for _, id in ipairs(c and c.missions or {}) do if at[id] then out[#out + 1] = {i = at[id], level = id} end end
  return out
end
function ns.LoreCampaigns()
  local out = {}
  for _, key in ipairs(ns.CUSTOM and ns.CUSTOM.order or {}) do if #ns.CustomMissionList(key) > 0 then out[#out + 1] = key end end
  return out
end

local function SkirmishList()
  local out = {}
  for i, m in ipairs(AllMaps()) do if not ns.LevelKey(m) then out[#out + 1] = i end end
  return out
end

ns.MissionList, ns.SkirmishList = MissionList, SkirmishList

local function HasData()
  return #AllMaps() > 0 and assets and assets.tilesets and next(assets.tilesets) ~= nil
end

-- menus sit above the map even after WoW re-levels the window, and the map
-- (with its fog) is hidden while a full-screen menu is up
function ns.FixLevels()
  if not menu then return end
  local L = main:GetFrameLevel()
  menu:SetFrameLevel(L + 50)
  for _, s in pairs(screens) do s:SetFrameLevel(L + 51) end
end

function ns.FitScreens()
  for _, s in pairs(screens) do if s:IsShown() then s:Fit() end end
end

function ns.ShowScreen(name, fromGame)
  for k, s in pairs(screens) do if k ~= name then s:Hide() end end
  local s = screens[name]
  ns.FixLevels()
  view:Hide()
  menu:Show()
  s.fromGame = fromGame
  if s.Refresh then s:Refresh() end
  s:Show()
  s:Fit()
  ns.UpdateLED()
end


function ns.MenuTick(dt)
  for _, s in pairs(screens) do if s:IsShown() and s.Tick then s:Tick(dt) end end
end

-- list rows in a given font, clickable, with a highlighted selection
local function BuildMainMenu()
  local s = Screen(menu, "ui/Menu_background_with_title")
  screens.main = s
  s.items = {}
  local defs = {
    {"~!Continue", "C", function() ns.ContinueOrResume() end, function() return (G and not G.over and G.w) or DB().save end},
    {"~!Human Campaign", "H", function() screens.campaign.race, screens.campaign.exp, screens.campaign.custom = 0, false, nil; ns.ShowScreen("campaign") end, HasData},
    {"~!Orc Campaign", "O", function() screens.campaign.race, screens.campaign.exp, screens.campaign.custom = 1, false, nil; ns.ShowScreen("campaign") end, HasData},
    {"Beyond the ~!Dark Portal", "D", function() screens.campaign.race, screens.campaign.exp, screens.campaign.custom = 0, true, nil; ns.ShowScreen("campaign") end,
      function() return #MissionList(0, true) + #MissionList(1, true) > 0 end},
    {"Lo~!re Campaigns", "R", function() ns.ShowScreen("lore") end, function() return HasData() and #ns.LoreCampaigns() > 0 end},
    {"~!Load Game", "L", function() ns.OpenSaveDialog("load") end, function() return HasData() and #(DB().saves or {}) > 0 end},
    {"Custom ~!Game", "G", function() ns.ShowScreen("custom") end, HasData},
    {"~!Survivors", "S", function() if ns.ShowTown then ns.ShowTown() else ns.ShowScreen("survPick") end end, function() return HasData() and ns.SURV ~= nil end},
    {"Hold ~!the Line", "T", function() ns.ShowScreen("tdSetup") end, function() return HasData() and ns.TD ~= nil and ns.Debug.td ~= nil end},
    {"O~!ptions", "P", function() ns.ShowScreen("options") end},
    {"Close ~!Window", "W", function() main:Hide() end},
  }
  for i, d in ipairs(defs) do
    local b = WButton(s.stage, "large", d[1], d[3], d[2])
    b.visible = d[4]
    s.items[i] = b
  end
  s.note = NewText(s.stage, "game")
  s.note:SetWrap(440, "CENTER")
  s.note:SetPoint("TOP", s.stage, "TOPLEFT", 320, -400)
  Label(s.stage, "small", 320, 466, "Tides Aloft " .. (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "") .. "  -  Warcraft II (c) Blizzard Entertainment", "CENTER")
  function s:Refresh()
    self:SetBackground("ui/Menu_background_with_title")
    -- Warcraft II's column: x 208, from y 212 (under the logo), 36 apart;
    -- moved up only as far as needed when there are more buttons
    local count = 0
    for _, b in ipairs(self.items) do if not b.visible or b.visible() then count = count + 1 end end
    local y0 = min(212, 448 - 36 * count)
    local pitch = 36
    if y0 < 200 then y0, pitch = 200, min(36, floor((452 - 200) / count)) end   -- keep clear of the logo
    local n = 0
    for _, b in ipairs(self.items) do
      b:Skin()
      if not b.visible or b.visible() then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self.stage, "TOPLEFT", 208, -(y0 + pitch * n))
        b:Show()
        n = n + 1
      else
        b:Hide()
      end
    end
    self.items[1]:SetLabel((G and not G.over and G.w) and "~!Continue Game" or "~!Continue Saved Game")
    self.note:SetText(HasData() and "" or "~<No Warcraft II data found.~>\nOn the PC with Warcraft II, run tools\\Convert Warcraft II.bat.\nFor a PC without it, use tools\\Copy to Another PC.bat there\nand unzip the result into AddOns here. Then /reload.")
  end
  return s
end

-- Warcraft II campaigns are played in order: you start at mission 1 and each
-- victory leads to the next. This screen only continues the campaign at the
-- first mission you haven't won yet, or starts it over from the beginning.
local function BuildCampaign()
  local function NextMission(list)
    local done = DB().done or {}
    for n, it in ipairs(list) do if not done[it.level] then return it, n end end
  end
  local s = Screen(menu, "ui/Menu_background_without_title")
  screens.campaign = s
  s.race, s.exp = 0, false
  s.title = Label(s.stage, "large", 320, 28, "", "CENTER")
  s.status = Label(s.stage, "large", 320, 150, "", "CENTER")
  s.mission = Label(s.stage, "large", 320, 180, "", "CENTER")
  s.go = WButton(s.stage, "large", "~!Continue Campaign", function()
    local it = NextMission(s:List())
    if it then HideScreens(); ns.StartGame(it.i) end
  end, "C")
  s.go:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 208, -248)
  s.restart = WButton(s.stage, "large", "~!New Campaign", function()
    if not s.confirm then
      s.confirm = true
      s.restart:SetLabel("Restart from Mission 1?")
      return
    end
    s.confirm = nil
    local list = s:List()
    local done = DB().done or {}
    for _, it in ipairs(list) do done[it.level] = nil end
    DB().done = done
    if list[1] then HideScreens(); ns.StartGame(list[1].i) end
  end, "N")
  s.restart:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 208, -284)
  s.back = WButton(s.stage, "small", "~!Back", function() ns.ShowScreen(s.custom and "lore" or "main") end, "B")
  s.back:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 16, -440)
  function s:List() return self.custom and ns.CustomMissionList(self.custom) or MissionList(self.race, self.exp) end
  s.swap = WButton(s.stage, "medium", "", function() s.race = 1 - s.race; s.confirm = nil; s:Refresh() end, "R")
  s.swap:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 160, -440)
  function s:Refresh()
    self:SetBackground("ui/Menu_background_without_title")
    local list = self:List()
    local c = self.custom and ns.CUSTOM.campaigns[self.custom]
    local name = c and (c.title .. (c.side and (" - " .. c.side) or ""))
      or self.exp and ("Beyond the Dark Portal - " .. (self.race == 1 and "Orc" or "Human"))
      or ((self.race == 1 and "Orc" or "Human") .. " Campaign")
    self.title:SetText(name)
    self.swap:SetLabel(self.race == 1 and "~!Human Missions" or "O~!rc Missions")
    if self.exp and not c then self.swap:Show() else self.swap:Hide() end
    local it, n = NextMission(list)
    local done = DB().done or {}
    local any = false
    for _, m in ipairs(list) do if done[m.level] then any = true end end
    if #list == 0 then
      self.status:SetText("No missions found.")
      self.mission:SetText("")
    elseif it then
      local tx = Texts()[it.level]
      self.status:SetText(("Mission %d of %d"):format(n, #list))
      self.mission:SetText(tx and tx.title or it.level)
    else
      self.status:SetText("Campaign complete!")
      self.mission:SetText("")
    end
    self.go:SetLabel(any and "~!Continue Campaign" or "~!Start Campaign")
    if it then self.go:Show() else self.go:Hide() end
    if any or not it then self.restart:Show() else self.restart:Hide() end
    if not self.confirm then self.restart:SetLabel(it and "~!New Campaign" or "~!Play Again") end
    for _, b in ipairs({self.go, self.restart, self.back, self.swap}) do b:Skin() end
  end
  s:SetScript("OnHide", function() s.confirm = nil end)
  return s
end

-- the lore campaigns: one button per campaign that has missions
function ns.BuildLore()
  local s = Screen(menu, "ui/Menu_background_without_title")
  screens.lore = s
  s.title = Label(s.stage, "large", 320, 28, "Lore Campaigns", "CENTER")
  s.items = {}
  for i = 1, 8 do
    local b = WButton(s.stage, "large", "", function()
      if not s.keys[i] then return end
      screens.campaign.custom, screens.campaign.confirm = s.keys[i], nil
      ns.ShowScreen("campaign")
    end, tostring(i))
    b:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 208, -(96 + 40 * (i - 1)))
    s.items[i] = b
  end
  s.back = WButton(s.stage, "small", "~!Back", function() ns.ShowScreen("main") end, "B")
  s.back:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 16, -440)
  function s:Refresh()
    self:SetBackground("ui/Menu_background_without_title")
    self.keys = ns.LoreCampaigns()
    for i, b in ipairs(self.items) do
      local c = self.keys[i] and ns.CUSTOM.campaigns[self.keys[i]]
      if c then b:SetLabel(c.title .. (c.side and (" - " .. c.side) or "")); b:Show() else b:Hide() end
      b:Skin()
    end
    self.back:Skin()
  end
  return s
end

local OPTS = {
  {"Your Race:", function()
    local r = DB().race or -1
    return r == -1 and "Map Default" or (r == 0 and "Human" or "Orc")
  end, function() DB().race = ((DB().race or -1) + 2) % 3 - 1 end},
  {"Resources:", function() return ({low = "Low", medium = "Medium", high = "High"})[DB().resources or ""] or "Map Default" end,
    function() local n = {[""] = "low", low = "medium", medium = "high", high = ""}; DB().resources = n[DB().resources or ""]; if DB().resources == "" then DB().resources = nil end end},
  {"Units:", function() return DB().units == "one" and "One Peasant" or "Map Default" end,
    function() DB().units = (DB().units ~= "one") and "one" or nil end},
  {"Opponents:", function() return tostring(DB().opponents or 1) end,
    function() DB().opponents = (DB().opponents or 1) % 7 + 1 end},
  {"Game Type:", function() return ({ffa = "Free for All", tvb = "Top vs Bottom", lvr = "Left vs Right"})[DB().gametype or ""] or "Map Default" end,
    function() local n = {[""] = "ffa", ffa = "tvb", tvb = "lvr", lvr = ""}; DB().gametype = n[DB().gametype or ""]; if DB().gametype == "" then DB().gametype = nil end end},
  {"Game Speed:", function() return ("%.1fx"):format(DB().speed or 1) end,
    function() local v = DB().speed or 1; DB().speed = v >= 3 and 0.5 or v + 0.5 end},
  {"Fog of War:", function() return DB().noFog and "Off" or "On" end, function() DB().noFog = not DB().noFog end},
}

local function BuildCustom()
  local s = Screen(menu, "ui/Menu_background_without_title")
  screens.custom = s
  s.page = 0
  s.title = Label(s.stage, "large", 320, 28, "Custom Game", "CENTER")
  s.rows = ListRows(s.stage, 24, 64, 330, 16, 20, "game", function(v) s.pick = v; DB().lastMap = v; s:Refresh() end)
  s.up = WButton(s.stage, "thin-small", "Previous", function() s.page = max(0, s.page - 1); s:Refresh() end)
  s.up:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 24, -392)
  s.down = WButton(s.stage, "thin-small", "Next", function()
    if (s.page + 1) * 16 < #SkirmishList() then s.page = s.page + 1 end
    s:Refresh()
  end)
  s.down:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 112, -392)
  s.pageText = Label(s.stage, "game", 200, 395, "", "LEFT")
  s.opts = {}
  for i, o in ipairs(OPTS) do
    local y = 64 + (i - 1) * 30
    local l = Label(s.stage, "game", 476, y + 3, o[1], "RIGHT")
    local b = WButton(s.stage, "thin-medium", "", function() o[3](); s:Refresh() end)
    b:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 484, -y)
    s.opts[i] = {label = l, button = b, get = o[2]}
  end
  s.desc = NewText(s.stage, "game")
  s.desc:SetWrap(250, "LEFT")
  s.desc:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 370, -(64 + #OPTS * 30 + 6))
  s.start = WButton(s.stage, "large", "~!Start Game", function()
    if s.pick then HideScreens(); ns.StartGame(s.pick) end
  end, "S")
  s.start:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 400, -440)
  s.back = WButton(s.stage, "small", "~!Back", function() ns.ShowScreen("main") end, "B")
  s.back:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 16, -440)
  function s:Refresh()
    self:SetBackground("ui/Menu_background_without_title")
    local list = SkirmishList()
    if not self.pick or ns.LevelKey(AllMaps()[self.pick] or {}) or not AllMaps()[self.pick] then
      self.pick = (DB().lastMap and AllMaps()[DB().lastMap] and not ns.LevelKey(AllMaps()[DB().lastMap])) and DB().lastMap or list[1]
      for i, v in ipairs(list) do if v == self.pick then self.page = floor((i - 1) / 16) end end
    end
    FillRows(self.rows, list, self.page, self.pick, function(i)
      local m = AllMaps()[i]
      return ("%s  ~<%dx%d~>"):format(m.name, m.w, m.h)
    end)
    self.pageText:SetText(("Page %d of %d"):format(self.page + 1, max(1, ceil(#list / 16))))
    for _, o in ipairs(self.opts) do o.button:SetLabel(o.get()); o.button:Skin() end
    local m = AllMaps()[self.pick or 0]
    self.desc:SetText(m and ("~<" .. m.name .. "~>\n" .. ((m.desc and m.desc ~= "") and m.desc or "") ..
      ("\n\nSize: %dx%d\nTerrain: %s"):format(m.w, m.h, m.tileset:gsub("^%l", string.upper))) or "")
    for _, b in ipairs({self.start, self.back, self.up, self.down}) do b:Skin() end
    self.start:SetDisabled(not self.pick)
  end
  return s
end

local BuildOptions
do
local SCALES = {"auto", "1", "2", "3", "4", "fill"}
local MONITORS = {"beige", "charcoal", "black", "off"}
local function cycle(list, v)
  for i, x in ipairs(list) do if x == v then return list[i % #list + 1] end end
  return list[1]
end
local function onoff(v) return v and "On" or "Off" end
-- {label, get, set, column}; sliders span the full width at the top
local OPTIONS = {
  {"Effects Volume:", slider = {get = function() return ns.EffectsVolume() end, set = function(v)
    DB().sfxVol = v; DB().mute = v == 0
    if main:IsShown() then ns.ApplyVolumes() end
  end}},
  {"Music Volume:", slider = {get = function() return ns.MusicVolume() end, set = function(v)
    DB().musVol = v; DB().noMusic = v == 0
    if main:IsShown() then ns.ApplyVolumes() end
    ns.MusicSetting()
  end}},
  {"Movie Volume:", slider = {get = function() return ns.MovieVolume() end, set = function(v)
    DB().movieVol = v
    if main:IsShown() then ns.ApplyVolumes() end
  end}},
  {"Edge Scrolling:", function() return onoff(DB().edgeScroll ~= false) end,
    function() DB().edgeScroll = (DB().edgeScroll == false) end, 1},
  {"WASD Scrolling:", function() return onoff(DB().wasd) end, function() DB().wasd = not DB().wasd end, 1},
  {"Right-Drag Pan:", function() return onoff(DB().rdrag) end, function() DB().rdrag = not DB().rdrag end, 1},
  {"Scroll Speed:", function() return tostring(floor((DB().scrollSpeed or 900) / 100)) end,
    function() local v = DB().scrollSpeed or 900; DB().scrollSpeed = v >= 1500 and 300 or v + 200 end, 1},
  {"Health Bars:", function() return onoff(DB().unitBars) end, function() DB().unitBars = not DB().unitBars end, 1},
  {"Target Cursors:", function() return onoff(DB().wc2cursor ~= false) end,
    function() DB().wc2cursor = DB().wc2cursor == false; curKind = nil end, 1},
  {"Pixel Scale:", function()
      local v = DB().pixelScale or "auto"
      if v == "auto" then return "Auto (" .. (ns.pixelN or 1) .. "x)" elseif v == "fill" then return "Fill window" end
      return v .. "x"
    end,
    function() DB().pixelScale = cycle(SCALES, DB().pixelScale or "auto"); ns.ApplyScale(); ns.SnapWindow() end, 2},
  {"Monitor:", function() local v = DB().bezel or "beige"; return v:sub(1, 1):upper() .. v:sub(2) end,
    function() DB().bezel = cycle(MONITORS, DB().bezel or "beige"); ns.ApplyScale() end, 2},
  {"Scanlines:", function() return onoff(DB().scanlines) end,
    function() DB().scanlines = not DB().scanlines; ns.UpdateScanlines() end, 2},
  {"Sharp Detail:", function() return onoff(DB().hires ~= false) end,
    function() DB().hires = DB().hires == false and true or false; ns.UpdateHires(true) end, 2},
  -- Classic: hard rounded edges, out-of-sight ground evenly darkened.
  -- Smooth: soft, wavy edges like Remastered. Dithered: the DOS game's
  -- checkerboard of black pixels over out-of-sight ground.
  {"Fog Style:", function()
      local f = DB().fogStyle
      return f == "smooth" and "Smooth" or f == "dither" and "Dithered" or "Classic"
    end,
    function()
      local f = DB().fogStyle
      DB().fogStyle = (f == nil and "smooth") or (f == "smooth" and "dither") or nil
      if ns.RedrawFog then ns.RedrawFog() end
    end, 2},
  {"Power Effect:", function() return onoff(DB().crtAnim ~= false) end,
    function() DB().crtAnim = DB().crtAnim == false end, 2},
  {"Display:", function() return DB().fullscreen and "Full Screen" or "Window" end,
    function() ns.SetFullscreen(not DB().fullscreen) end, 2},
  {"Open on Flights:", function() return onoff(DB().auto) end, function() DB().auto = not DB().auto end, 2},
  {"Menu Style:", function() return DB().menuRace == 1 and "Orc" or "Human" end,
    function() DB().menuRace = DB().menuRace == 1 and 0 or 1 end, 2},
}

-- Warcraft II's horizontal slider (bar + knob from the converted widgets)
local function Slider(parent, x, y, get, set)
  local W = 172
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(W, 19)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  f.bar = f:CreateTexture(nil, "BACKGROUND")
  f.bar:SetAllPoints()
  f.knob = f:CreateTexture(nil, "ARTWORK")
  f.knob:SetSize(17, 17)
  f.val = Label(f, "game", W + 10, 3, "", "LEFT")
  f:EnableMouse(true)
  local function fromCursor()
    local cx = GetCursorPosition()
    local sc = f:GetEffectiveScale()
    local v = (cx / sc - (f:GetLeft() or 0) - 9) / (W - 18)
    v = max(0, min(1, floor(v * 10 + 0.5) / 10))
    if v ~= get() then set(v); ns.PlayUI("click") end
    f:Refresh()
  end
  f:SetScript("OnMouseDown", function() f.dragging = true; fromCursor() end)
  f:SetScript("OnMouseUp", function() f.dragging = nil end)
  f:SetScript("OnUpdate", function()
    if f.dragging then if IsMouseButtonDown("LeftButton") then fromCursor() else f.dragging = nil end end
  end)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, d) set(max(0, min(1, floor((get() + d * 0.1) * 10 + 0.5) / 10))); f:Refresh() end)
  function f:Refresh()
    if not PaintWidget(self.bar, "hslider-bar-normal") then self.bar:SetColorTexture(0.08, 0.06, 0.04, 1) end
    if not PaintWidget(self.knob, "slider-knob") then self.knob:SetColorTexture(0.85, 0.7, 0.25, 1) end
    local v = get()
    self.knob:ClearAllPoints()
    self.knob:SetPoint("LEFT", self, "LEFT", 1 + v * (W - 19), 0)
    self.val:SetText(v == 0 and "Off" or (floor(v * 100 + 0.5) .. "%"))
  end
  f:Refresh()
  return f
end
ns.Slider = Slider
ns.VolumeOptions = function() return OPTIONS[1], OPTIONS[2] end

BuildOptions = function()
  local s = Screen(menu, "ui/Menu_background_without_title")
  screens.options = s
  s.title = Label(s.stage, "large", 320, 28, "Options", "CENTER")
  s.items = {}
  local rows = {0, 0}
  local top = 70
  for i, o in ipairs(OPTIONS) do
    if o.slider then
      local y = top
      top = top + 32
      local l = Label(s.stage, "game", 250, y + 3, o[1], "RIGHT")
      s.items[i] = {label = l, slider = Slider(s.stage, 260, y, o.slider.get, o.slider.set)}
    else
      local col = o[4] or 1
      local y = top + rows[col] * 30
      rows[col] = rows[col] + 1
      local lx, bx = col == 1 and 178 or 486, col == 1 and 186 or 494
      local l = Label(s.stage, "game", lx, y + 3, o[1], "RIGHT")
      local b = WButton(s.stage, "thin-medium", "", function() o[3](); s:Refresh(); if ns.ApplySkin then ApplySkin() end end)
      b:SetPoint("TOPLEFT", s.stage, "TOPLEFT", bx, -y)
      s.items[i] = {label = l, button = b, get = o[2]}
    end
  end
  s.ok = WButton(s.stage, "large", "~!OK", function()
    if s.fromGame and G and G.w and not G.over then HideScreens(); G.paused = false else ns.ShowScreen("main") end
  end, "O")
  s.ok:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 208, -440)
  function s:Refresh()
    self:SetBackground("ui/Menu_background_without_title")
    for _, it in ipairs(self.items) do
      if it.slider then it.slider:Refresh() else it.button:SetLabel(it.get()); it.button:Skin() end
    end
    self.ok:Skin()
  end
  return s
end

-- mission briefing: background of the act, scrolling story, objectives
end

local function BuildBriefing()
  local s = Screen(menu, nil)
  screens.briefing = s
  s.title = Label(s.stage, "large", 205, 28, "", "CENTER")
  s.clip = CreateFrame("ScrollFrame", nil, s.stage)
  s.clip:SetSize(288, 170)
  s.clip:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 70, -80)
  s.child = CreateFrame("Frame", nil, s.clip)
  s.child:SetSize(288, 170)
  s.clip:SetScrollChild(s.child)
  s.story = NewText(s.child, "large")
  s.story:SetWrap(286, "LEFT")
  s.story:SetPoint("TOPLEFT", s.child, "TOPLEFT", 0, 0)
  s.clip:EnableMouseWheel(true)
  s.clip:SetScript("OnMouseWheel", function(_, d) s.pos = max(0, s.pos - d * 30) end)
  -- inside the dark panel painted into every briefing picture (368-626 x 302-441)
  s.objLabel = Label(s.stage, "large", 372, 306, "Objectives:", "LEFT")
  s.objs = NewText(s.stage, "large")
  s.objs:SetWrap(250, "LEFT")
  s.objs:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 372, -336)
  s.go = WButton(s.stage, "small", "~!Continue", function()
    if s.endDone then
      local cb = s.endDone
      s.endDone = nil
      ns.StopBriefing()
      cb()
    else ns.EndBriefing() end
  end, "C")
  s.go:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 455, -440)
  s.pos = 0
  function s:SetupEnding(bg, text, done)
    self.endDone = done
    self:SetBackground(bg)
    self.title:SetText("")
    self.objLabel:Hide(); self.objs:Hide()
    self.story:SetText(("\n"):rep(10) .. text .. ("\n"):rep(12))
    self.child:SetHeight(max(170, self.story:Height()))
    self.pos = 0
    self.go:Skin()
  end
  function s:Setup(level)
    self.endDone = nil
    self.objLabel:Show(); self.objs:Show()
    local tx = Texts()[level]
    local race = level:sub(-1) == "o" and "orc" or "human"
    local act = ns.BriefingAct(level)
    self:SetBackground("campaigns/" .. race .. "/interface/introscreen" .. act)
    self.title:SetText(tx and tx.title or level)
    local body = tx and tx.briefing or ""
    self.story:SetText(("\n"):rep(10) .. body .. ("\n"):rep(12))
    self.child:SetHeight(max(170, self.story:Height()))
    self.objs:SetText(tx and tx.objectives and table.concat(tx.objectives, "\n") or "")
    self.pos = 0
    self.go:Skin()
  end
  function s:Tick(dt)
    local maxPos = max(0, self.story:Height() - 170)
    self.pos = min(maxPos, self.pos + dt * 8.4)
    self.clip:SetVerticalScroll(self.pos)
  end
  return s
end

local ACTS = {}
do
  local h = {1, 1, 1, 1, 2, 2, 3, 3, 3, 3, 4, 4, 5, 5}
  local o = {1, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 5, 5}
  for i = 1, 14 do ACTS[("level%02dh"):format(i)] = h[i]; ACTS[("level%02do"):format(i)] = o[i] end
  for i = 1, 12 do ACTS[("levelx%02dh"):format(i)] = 1; ACTS[("levelx%02do"):format(i)] = 5 end
end
function ns.BriefingAct(level) return ACTS[level] or 1 end

-- results: Warcraft II's victory / defeat screen with animated statistics
local BuildResults
do
local RANKS = {
  [0] = {0, "Servant", 2000, "Peasant", 5000, "Squire", 8000, "Footman", 18000, "Corporal", 28000, "Sergeant",
         40000, "Lieutenant", 55000, "Captain", 70000, "Major", 85000, "Knight", 105000, "General", 125000, "Admiral",
         145000, "Marshall", 165000, "Lord", 185000, "Grand Admiral", 205000, "Highlord", 230000, "Thundergod",
         255000, "God", 280000, "Designer"},
  [1] = {0, "Slave", 2000, "Peon", 5000, "Rogue", 8000, "Grunt", 18000, "Slasher", 28000, "Marauder", 40000, "Commander",
         55000, "Captain", 70000, "Major", 85000, "Knight", 105000, "General", 125000, "Master", 145000, "Marshall",
         165000, "Chieftain", 185000, "Overlord", 205000, "War Chief", 230000, "Demigod", 255000, "God", 280000, "Designer"},
}
local STAT_COLS = {{"Units", "unitsMade", 42}, {"Buildings", "buildingsMade", 120}, {"Gold", "got_gold", 202},
                   {"Lumber", "got_wood", 281}, {"Oil", "got_oil", 361}, {"Kills", "kills", 442},
                   {"Razings", "razings", 520}, {"Score", "score", 600}}
local PCOLOR = {[0] = {166, 0, 0}, {0, 36, 150}, {20, 134, 93}, {130, 16, 77}, {189, 89, 16}, {93, 93, 93}, {182, 182, 182}, {195, 195, 0}}

BuildResults = function()
  local s = Screen(menu, nil)
  screens.results = s
  Label(s.stage, "game", 114, 20, "Outcome", "CENTER")
  s.outcome = Label(s.stage, "large_episode_titles", 114, 41, "", "CENTER")
  Label(s.stage, "game", 330, 20, "Rank", "CENTER")
  s.rank = Label(s.stage, "game", 330, 41, "", "CENTER")
  s.rankBar = Bar(s.stage, 280, 59, 100, 10, 0, 0, 215 / 255, true)
  s.rankBar2 = Bar(s.stage, 280, 70, 100, 10, 215 / 255, 0, 0, true)
  Label(s.stage, "game", 546, 20, "Score", "CENTER")
  s.score = Label(s.stage, "small_episode_titles", 546, 41, "", "CENTER")
  s.caps = {}
  for i, c in ipairs(STAT_COLS) do s.caps[i] = Label(s.stage, "game", c[3], 84, c[1] .. ":", "CENTER") end
  s.cells, s.names = {}, {}
  for j = 1, 8 do
    s.names[j] = Label(s.stage, "game", 320, 82 + j * 42, "", "CENTER")
    s.cells[j] = {}
    for i = 1, #STAT_COLS do
      local b = Bar(s.stage, 8 + 80 * (i - 1), 60 + 42 * j, 70, 20, 1, 1, 1, true)
      b.num = Label(b, "game", 35, 3, "", "CENTER")
      s.cells[j][i] = b
    end
  end
  s.go = WButton(s.stage, "large", "~!Continue", function() ns.ResultsContinue() end, "C")
  s.go:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 400, -440)
  s.retry = WButton(s.stage, "large", "~!Replay Mission", function()
    if s.mapIndex then HideScreens(); ns.StartGame(s.mapIndex) end
  end, "R")
  s.retry:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 16, -440)
  function s:Setup()
    local pl = G.players[G.human]
    local win = G.over == "victory"
    if win then pl.score = (pl.score or 0) + 500 end
    local race = pl.race == 1 and 1 or 0
    local rn = race == 1 and "orc" or "human"
    self:SetBackground("ui/" .. rn .. "/" .. (win and "victory" or "defeat"))
    self.outcome:SetText(win and "Victory!" or "Defeat!")
    local sc = pl.score or 0
    local rk, lo, hi = RANKS[race][2], 0, 2000
    for i = 1, #RANKS[race], 2 do
      if sc >= RANKS[race][i] then rk, lo, hi = RANKS[race][i + 1], RANKS[race][i], RANKS[race][i + 2] or RANKS[race][i] + 1 end
    end
    self.rank:SetText(rk)
    self.rankBar:Set((sc - lo) / max(1, hi - lo)); self.rankBar:Show()
    self.rankBar2:Set(0); self.rankBar2:Show()
    self.score:SetText(tostring(sc))
    -- players that took part
    local who = {}
    for p = 0, 7 do
      local q = G.players[p]
      if q and q.active and not q.neutral and not q.rescue then who[#who + 1] = p end
    end
    self.rows = who
    local maxv = {}
    for i, c in ipairs(STAT_COLS) do
      maxv[i] = 1
      for _, p in ipairs(who) do maxv[i] = max(maxv[i], G.players[p][c[2]] or 0) end
    end
    self.maxv = maxv
    for j = 1, 8 do
      local p = who[j]
      if p then
        local tag = p == G.human and " - You" or (ns.Enemies(G.human, p) and " - Enemy" or " - Ally")
        self.names[j]:SetText((p == G.human and "You" or ("Player " .. (p + 1))) .. tag)
        self.names[j]:Show()
        local col = PCOLOR[p] or {150, 150, 150}
        for i in ipairs(STAT_COLS) do
          local b = self.cells[j][i]
          b:Set(0, col[1] / 255, col[2] / 255, col[3] / 255)
          b.num:SetText("0")
          b:Show()
        end
      else
        self.names[j]:Hide()
        for i in ipairs(STAT_COLS) do self.cells[j][i]:Hide() end
      end
    end
    self.t = 0
    self.mapIndex = G.level and not win and G.mapIndex or nil
    if self.mapIndex then self.retry:Show() else self.retry:Hide() end
    self.go:Skin(); self.retry:Skin()
    self.rankBar2:Set(#RANKS[race] > 0 and (function()
      local n = 0
      for i = 1, #RANKS[race], 2 do if sc >= RANKS[race][i] then n = n + 1 end end
      return n / (#RANKS[race] / 2)
    end)() or 0)
  end
  function s:Tick(dt)
    if not self.rows or not G then return end
    self.t = min(1.5, (self.t or 0) + dt)
    local f = self.t / 1.5
    for j, p in ipairs(self.rows) do
      for i, c in ipairs(STAT_COLS) do
        local v = G.players[p][c[2]] or 0
        local b = self.cells[j][i]
        b:Set(v * f / self.maxv[i])
        b.num:SetText(tostring(floor(v * f + 0.5)))
      end
    end
  end
  return s
end

end

function ns.BuildMenu()
  menu = CreateFrame("Frame", nil, main)
  menu:SetAllPoints(main)
  menu:SetFrameLevel(main:GetFrameLevel() + 50)
  menu:EnableMouse(true)
  menu:Hide()
  BuildMainMenu()
  BuildCampaign()
  ns.BuildLore()
  BuildCustom()
  BuildOptions()
  BuildBriefing()
  BuildResults()
  if ns.BuildSurvivors then ns.BuildSurvivors() end
end

function ns.ShowMenu()
  if not ns.closingWindow then main:Show() end
  if not G and ns.MaybeIntro and ns.MaybeIntro(ns.ShowMenu) then return end
  ns.ShowScreen("main")
  if not ns.closingWindow then ns.StartMusic(G or {players = {}}, "Menu") end
end

function ns.ShowResults()
  screens.results:Setup()
  ns.ShowScreen("results")
  ns.PlayUI(G.over)
  ns.StartMusic(G, G.over == "victory" and "Victory" or "Defeat")
  if G.over == "victory" and G.level then
    DB().done = DB().done or {}
    DB().done[G.level] = true
  end
  DB().save = nil
  if G.over == "victory" then DB().wins = (DB().wins or 0) + 1 else DB().losses = (DB().losses or 0) + 1 end
end

function ns.ResultsContinue()
  if G and G.over == "victory" and G.level and ns.IsCampaignFinale(G.level) then
    ns.CampaignEnding(G.level, function() G = nil; ns.ShowMenu() end)
    return
  end
  local nextIdx = G and G.over == "victory" and G.level and ns.NextLevelIndex(G.level)
  if nextIdx then HideScreens(); ns.StartGame(nextIdx)
  else
    G = nil
    ns.ShowMenu()
  end
end

function ns.NextLevelIndex(level)
  local key, at
  if ns.CustomCampaignOf then key, at = ns.CustomCampaignOf(level) end
  if key then
    local nx = ns.CUSTOM.campaigns[key].missions[at + 1]
    for _, it in ipairs(nx and ns.CustomMissionList(key) or {}) do if it.level == nx then return it.i end end
    return nil
  end
  local n, race = level:match("^level(%d+)([ho])$")
  local nx
  if n then nx = ("level%02d%s"):format(tonumber(n) + 1, race)
  else
    n, race = level:match("^levelx(%d+)([ho])$")
    if n then nx = ("levelx%02d%s"):format(tonumber(n) + 1, race) end
  end
  if not nx then return nil end
  for i, m in ipairs(AllMaps()) do
    if ns.LevelKey(m) == nx then return i end
  end
end

end

---------------------------------------------------------------------------
-- starting / continuing games
---------------------------------------------------------------------------
local function AfterStart()
  for e in pairs(rendered) do DropTexture(e) end
  wipe(rendered)
  if not assets.tilesets[G.tileset] then G.tileset = "summer" end
  ns.special = assets.tilesets[G.tileset].special
  wipe(sel); wipe(groups)
  placing, targeting, cardLevel = nil, nil, 0
  world:SetSize(G.w * TS, G.h * TS)
  vw, vh = viewW / zoom, viewH / zoom
  CenterOn(G.camX, G.camY)
  lastCamX, tileKey, fogKey = nil, nil, nil
  PlaceWorld()
  BuildMinimap()
  DrawTiles(true)
  gameMenu:Hide(); objDialog:Hide()
  ApplySkin()
  for _, b in ipairs(buttons) do b:Hide() end
end

function ns.StartGame(i, restart)
  local map = AllMaps()[i]
  if not map then return end
  DB().lastMap = i
  local race = DB().race or -1
  G = ns.NewGame(map, {opponents = DB().opponents or 1, speed = DB().speed or 1, race = race >= 0 and race or nil,
                       fog = not DB().noFog, resources = DB().resources, units = DB().units, gametype = DB().gametype})
  G.mapIndex = i
  main:Show()
  AfterStart()
  DB().save = nil
  if G.level then
    G.paused = true
    local game = G
    local function brief()
      if G ~= game then return end
      screens.briefing:Setup(G.level)
      ns.ShowScreen("briefing")
      local race2 = G.level:sub(-1) == "o" and "orc" or "human"
      if G.level:find("^levelx") then race2 = race2 .. "-exp" end
      if ns.closingWindow then return end
      ns.StartMusic(G, "Briefing")
      ns.PlayBriefing(G.level, race2)
    end
    if restart then brief() else ns.BeforeMission(G.level, brief) end
  else
    HideScreens()
    ns.StartMusic(G)
  end
end

function ns.EndBriefing()
  ns.StopBriefing()
  HideScreens()
  if G then G.paused = false; ns.StartMusic(G) end
end

function ns.ContinueSaved()
  local s = DB().save
  if not s then return end
  if not ns.LoadSaved(s) then DB().save = nil; ns.ShowMenu() end
end

function ns.LoadSaved(s)
  local g, err = ns.LoadGame(s, AllMaps())
  if not g then Print(err or "Couldn't load the saved game."); return false end
  if gameMenu then gameMenu:Hide(); objDialog:Hide() end
  ns.StopBriefing()
  G = g
  for idx, m in ipairs(AllMaps()) do if m.name == (G.map and G.map.name) then G.mapIndex = idx end end
  main:Show()
  AfterStart()
  HideScreens()
  CenterOn(G.camX or 0, G.camY or 0)
  ns.StartMusic(G)
  return true
end

function ns.ContinueOrResume()
  if G and not G.over and G.w then HideScreens(); G.paused = false; ns.MusicSetting(); ns.StartMusic(G)
  else ns.ContinueSaved() end
end

-- headless test hooks (harmless in game)
ns.Debug = {
  cam = function() return camPX, camPY end,
  center = function(x, y) CenterOn(x, y) end,
  sel = function() return sel end,
  view = function() return view end,
  buttons = function() return buttons end,
  menu = function() return menu end,
  screens = function() return screens end,
  main = function() return main end,
  state = function() return G end,
  placing = function() return placing end,
  targeting = function() return targeting end,
  keydown = function(k) OnKeyDown(main, k) end,
  keyup = function(k) OnKeyUp(main, k) end,
  viewsize = function() return viewW, viewH end,
  zoom = function() return zoom end,
  panel = function() UpdatePanel() end,
  status = function() UpdateStatus(); return status.text.text end,
  hover = function(b) hoverBtn = b end,
  briefing = function() return screens.briefing end,
  endScreen = function() return screens.results end,
  gameMenu = function() return gameMenu end,
  objDialog = function() return objDialog end,
  saveDialog = function() return saveDialog end,
  info = function() return I end,
  res = function() return res end,
  cursor = function() return curKind end,
  updateCursor = function(dt) UpdateCursor(dt or 0.016) end,
  redraw = function() DrawScene() end,
  spriteFor = function(e) return SpriteFor(e) end,
  messages = function() return msgs end,
  missions = function(race, exp) return ns.MissionList(race, exp) end,
  skirmish = function() return ns.SkirmishList() end,
  minimapClick = function(btn, x, y)
    mmPoint = {x + 0.5, y + 0.5}
    minimap:GetScript("OnMouseDown")(minimap, btn); minimap:GetScript("OnMouseUp")(minimap, btn)
    mmPoint = nil
  end,
  issueSmart = function(x, y) IssueSmart(x + 0.5, y + 0.5) end,
}

---------------------------------------------------------------------------
-- flight path hook + slash command
---------------------------------------------------------------------------
local onTaxi, openedByTaxi = false, false
local function ShowGame()
  -- a Survivors or Hold the Line run that was put away comes back first, paused
  if (DB().lastMode == "surv" or DB().lastMode == "td") and ns.CanResumeRun and ns.CanResumeRun() then
    main:Show()
    if ns.ResumeRun() then return end
  end
  if G and not G.over and G.w then main:Show(); HideScreens(); ns.MusicSetting(); ns.StartMusic(G)
  elseif DB().save then main:Show(); ns.ContinueSaved()
  else ns.ShowMenu() end
end
local function CheckTaxi()
  local now = UnitOnTaxi("player") and true or false
  if now == onTaxi then return end
  onTaxi = now
  if now and DB().auto then
    if not main:IsShown() then
      openedByTaxi = true
      ShowGame()
      Print("Flight detected. Game on! (paused automatically when you land)")
    end
  elseif not now and openedByTaxi then
    openedByTaxi = false
    if main:IsShown() then
      main:Hide()
      Print("Landed. Your game is saved and paused; it resumes on your next flight, or type /tides.")
    end
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_CONTROL_LOST")
ev:RegisterEvent("PLAYER_CONTROL_GAINED")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    TidesAloftDB = TidesAloftDB or {}
    if TidesAloftDB.auto == nil then TidesAloftDB.auto = true end
    ns.RestoreVolumes()   -- in case WoW closed while the window was open
    if ns.StopMusic then ns.StopMusic() end   -- (a Warcraft II song still going from before a /reload)
    assets = TidesAloftData and TidesAloftData.assets or {tilesets = {}, sprites = {}, icons = {}}
    UIA = assets.ui or {}
    ns.UpdateHires(true)
    BuildFrames()
    ns.BuildMinimapButton()
    C_Timer.NewTicker(1, CheckTaxi)
  elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
    if main then ns.ApplyScale(); ns.SnapWindow() end
  elseif event == "PLAYER_LOGOUT" then
    if not (ns.PutAwayRuns and ns.PutAwayRuns()) and G and not G.over and G.w then DB().save = Snapshot() end
    ns.RestoreVolumes()
  elseif event ~= "ADDON_LOADED" and main then
    C_Timer.After(0.5, CheckTaxi)
  end
end)

-- a found hero's voice line: one you set with /tides voice, else the codex's
function ns.SecretVoice(id)
  local mine = DB() and DB().voices and DB().voices[id]
  if mine then return mine end
  local C = ns.SURV and ns.SURV.Codex and ns.SURV.Codex() or {}
  local v = C[id] and tonumber(type(C[id].voice) == "table" and C[id].voice[1] or C[id].voice)
  return v and v > 0 and v or nil
end
-- everything to try, in order: your kept ID, the codex's, then a file of your own in the Voices folder
function ns.SecretVoices(id)
  local out = {}
  local v = ns.SecretVoice(id)
  if v then out[#out + 1] = v end
  out[#out + 1] = "Interface\\AddOns\\TidesAloft\\Voices\\" .. id .. ".ogg"
  out[#out + 1] = "Interface\\AddOns\\TidesAloft\\Voices\\" .. id .. ".mp3"
  return out
end
local function VoiceCommand(msg)
  local id, arg = msg:match("^voice%s+(x%d%d)%s*(%S*)$")
  if not id then
    local list = {}
    for k, v in pairs(DB().voices or {}) do list[#list + 1] = k .. " " .. v end
    table.sort(list)
    Print("Voice lines: /tides voice x01 123456 plays sound file 123456 and keeps it for hero x01; /tides voice x01 plays it again; /tides voice x01 clear forgets it.")
    if #list > 0 then Print("Kept: " .. table.concat(list, ", ")) end
    return
  end
  if not (ns.SURV and ns.SURV.HEROES and ns.SURV.HEROES[id]) then Print("There's no hero " .. id .. ".") return end
  DB().voices = DB().voices or {}
  if arg == "clear" then DB().voices[id] = nil; Print(id .. ": back to the default.") return end
  local n = tonumber(arg)
  if arg ~= "" and not n then Print("That should be a number: the sound's file ID.") return end
  n = n or ns.SecretVoice(id)
  if not n then
    for _, f in ipairs(ns.SecretVoices(id)) do
      local fine, will = pcall(PlaySoundFile, f, "Dialog")
      if fine and will ~= false then Print("Playing your file " .. f:match("[^\\]+$") .. ".") return end
    end
    Print(id .. " has no voice line yet: give it a sound file ID, or put " .. id .. ".ogg in the addon's Voices folder.")
    return
  end
  local fine, will = pcall(PlaySoundFile, n, "Dialog")
  if not fine or will == false then
    Print(("Sound file %d didn't play: this game client may not have it. Try another ID."):format(n))
    return
  end
  if arg ~= "" then DB().voices[id] = n; Print(("Playing %d. Kept for %s; /tides voice %s clear if it's the wrong line."):format(n, id, id))
  else Print(("Playing %d."):format(n)) end
end

SLASH_TIDESALOFT1 = "/tides"
SlashCmdList.TIDESALOFT = function(msg)
  msg = (msg or ""):lower()
  if msg:match("^voice") then
    VoiceCommand(msg)
  elseif msg == "survreset" then
    Print("Survivors: this starts the profile you're using over (a backup is kept). Type /tides survreset confirm to do it.")
  elseif msg == "survreset confirm" then
    if ns.SURV and ns.SURV.ResetProfile and ns.SURV.ResetProfile() then
      Print("Survivors: profile " .. ns.SURV.ProfileSlot() .. " starts over.")
    else
      Print("Survivors: finish or abandon your run first.")
    end
  elseif msg:match("^survprofile %d$") then
    local n = tonumber(msg:match("(%d)$"))
    if ns.SURV and ns.SURV.SwitchProfile and ns.SURV.SwitchProfile(n) then
      Print("Survivors: now using profile " .. n .. ".")
    else
      Print("Survivors: profiles are 1 to 3, and not during a run.")
    end
  elseif msg == "survrestore" then
    -- the Survivors profile from before the fresh start, back in place for an older version
    if ns.SURV and ns.SURV.RestoreArchive and ns.SURV.RestoreArchive() then
      Print("Survivors: your old profile is back. Roll the addon back to version 1.1.43 in GitHub Desktop, then /reload.")
    else
      Print("Survivors: there's no old profile to restore.")
    end
  elseif msg == "auto" then
    DB().auto = not DB().auto
    Print("Open on flights: " .. (DB().auto and "ON" or "OFF"))
  elseif msg == "reset" then
    DB().win2W, DB().win2H, DB().pixelScale = nil, nil, nil
    Print("Window size reset. Type /reload to apply.")
  elseif msg == "hires" or msg == "sharp" then
    DB().hires = DB().hires == false and true or false
    ns.UpdateHires(true)
    local H = TidesAloftData and TidesAloftData.hires
    Print("Sharp detail: " .. (DB().hires == false and "OFF" or "ON") .. (H and "" or " (run tools\\hires.py once to make it)") ..
      ("  - now %dx art, %s"):format(ns.hiK or 1, ns.TEXF == "LINEAR" and "smoothed to fit" or "pixel-sharp"))
  elseif msg == "cursor" then
    DB().wc2cursor = DB().wc2cursor == false
    curKind = nil
    Print("Targeting cursors: " .. (DB().wc2cursor == false and "OFF" or "ON"))
  elseif msg:match("^zoom") then
    Print("Zoom was replaced by pixel-perfect scaling: /tides scale auto|1|2|3|4|fill. Resize the window to see more map.")
  elseif msg == "full" or msg == "fullscreen" or msg == "window" then
    ns.SetFullscreen(msg ~= "window" and not DB().fullscreen)
    Print("Display: " .. (DB().fullscreen and "full screen (F11 or /tides window to go back)" or "window"))
  elseif msg == "display" then
    local pw, ph = GetPhysicalScreenSize()
    Print(("Physical size reported: %sx%s | Interface: %.1fx%.1f at scale %.4f | Window: %.1fx%.1f (scale %.4f, %sx) | Screen in pixels by interface: %.0fx%.0f"):format(
      tostring(pw), tostring(ph), UIParent:GetWidth(), UIParent:GetHeight(), UIParent:GetEffectiveScale(),
      main:GetWidth(), main:GetHeight(), main:GetEffectiveScale(), tostring(ns.pixelN),
      UIParent:GetWidth() * UIParent:GetEffectiveScale() * (ph or 768) / 768, UIParent:GetHeight() * UIParent:GetEffectiveScale() * (ph or 768) / 768))
    Print("Display mode: " .. tostring(GetCVar("gxMaximize")) .. " maximize, windowed " .. tostring(GetCVar("gxWindow")) ..
      ", resolution " .. tostring(GetCVar("gxWindowedResolution") or GetCVar("gxFullscreenResolution")))
  elseif msg == "sounds" then
    -- what the addon itself thinks is still playing (for tracking down a sound that won't stop)
    Print(("Music: %s. Sounds started since the last stop: %d. Window: %s."):format(
      ns.MusicPlaying() and "playing" or "stopped", ns.LiveSounds(), main:IsShown() and "open" or "closed"))
    ns.StopAllSound(); Print("Stopped everything the addon started.")
  elseif msg == "proof" then
    -- the lore campaigns' hidden test mission
    for i, m in ipairs(AllMaps()) do
      if ns.LevelKey(m) == "cc_proof_01" then main:Show(); HideScreens(); ns.StartGame(i); return end
    end
    Print("The proof mission's map isn't installed.")
  elseif msg == "intro" then
    main:Show()
    if ns.HasMovie("gameintro") then ns.PlayMovie("gameintro", function() if not (G and G.w and not G.over) then ns.ShowMenu() end end)
    else Print("No movies converted yet: run the converter again (tools\\Convert Warcraft II.bat).") end
  elseif msg == "enemies" or msg == "left" then
    -- what still stands between you and victory (a mission "destroy all"
    -- isn't won while any enemy unit is left, even one inside a mine or a
    -- transport out at sea)
    local g = ns.state and ns.state()
    if not (g and g.w) then Print("No game running."); return end
    local n, by = 0, {}
    for _, e in pairs(g.units) do
      if not e.dead and not e.rubble and e.owner ~= g.human and e.owner ~= 15 and ns.Enemies(g.human, e.owner) then
        n = n + 1
        local key = e.k.name or e.kind
        local t = by[key] or {c = 0}
        by[key] = t
        t.c = t.c + 1
        if t.c <= 3 then t[#t + 1] = ("%d,%d%s"):format(floor(e.x), floor(e.y), e.hidden and " (inside something)" or "") end
      end
    end
    if n == 0 then Print("No enemy units left.") return end
    Print(n .. " enemy unit" .. (n == 1 and "" or "s") .. " left:")
    for name, t in pairs(by) do Print(("  %d %s at %s%s"):format(t.c, name, table.concat(t, "; "), t.c > 3 and " ..." or "")) end
  elseif msg == "minimap" then
    DB().hideMinimap = not DB().hideMinimap
    ns.UpdateMinimapButton()
    Print("Minimap button: " .. (DB().hideMinimap and "hidden" or "shown"))
  elseif msg == "perf" then
    DB().perf = not DB().perf
    Print("Performance readout: " .. (DB().perf and "ON" or "OFF"))
  elseif msg:match("^scale") then
    local v = msg:match("scale%s+(%w+)")
    if v == "auto" or v == "fill" or tonumber(v) then DB().pixelScale = v; ns.ApplyScale(); ns.SnapWindow() end
    Print(("Pixel scale: %s (%sx)  (/tides scale auto|1|2|3|4|fill)"):format(DB().pixelScale or "auto", tostring(ns.pixelN)))
  elseif main:IsShown() then
    openedByTaxi = false
    main:Hide()
  else
    ShowGame()
  end
end

---------------------------------------------------------------------------
-- cinema: the movies (flip-books made by the converter), the act title
-- cards and the campaign endings, in Warcraft II's / Wargus' order
---------------------------------------------------------------------------
; (function()   -- own function: the main chunk is near Lua's 200-local limit

local function Movies() return TidesAloftData and TidesAloftData.movies or {} end
function ns.HasMovie(key) return Movies()[key] ~= nil end

-- the campaigns' acts (Wargus scripts/<race>/campaign1/2.lua)
local CAMPAIGN = {
  human = {acts = {
      {1, "Act I", "The Shores of Lordaeron", "Act_I_-_Shores_of_Lordareon"},
      {5, "Act II", "Khaz Modan", "Act_II_-_Khaz_Modan", "human-1"},
      {8, "Act III", "The Northlands", "Act_III_-_The_Northlands", "human-2"},
      {12, "Act IV", "Return to Azeroth", "Act_IV_-_Return_to_Azeroth", "human-3"}},
    last = 14, finale = "human-4", ending = "ui/human/The_End", speech = {"campaigns/human/victory"}},
  orc = {acts = {
      {1, "Act I", "Seas of Blood", "Act_I_-_Seas_of_Blood"},
      {5, "Act II", "Khaz Modan", "Act_II_-_Khaz_Modan", "orc-1"},
      {8, "Act III", "Quel'Thalas", "Act_III_-_Quel'Thalas", "orc-2"},
      {12, "Act IV", "Tides of Darkness", "Act_IV_-_Tides_of_Darkness", "orc-3"}},
    last = 14, finale = "orc-4", ending = "ui/orc/Smashing_of_Lordaeron_scroll", speech = {"campaigns/orc/victory"}},
  ["human-exp"] = {intro = "exp-1", acts = {
      {1, "Act I", "A Time for Heroes", "Act_I_-_A_Time_for_Heroes"},
      {4, "Act II", "Draenor, the Red World", "Act_II_-_Draenor,_the_Red_World"},
      {7, "Act III", "War in the Shadows", "Act_III_-_War_in_the_Shadows"},
      {10, "Act IV", "The Measure of Valor", "Act_IV_-_The_Measure_of_Valor"}},
    last = 12, finale = "human-exp-2", ending = "ui/human/The_End",
    speech = {"campaigns/human-exp/victory-1", "campaigns/human-exp/victory-2"}},
  ["orc-exp"] = {intro = "exp-1", acts = {
      {1, "Act I", "Draenor, the Red World", "Act_I_-_Draenor,_the_Red_World"},
      {4, "Act II", "The Burning of Azeroth", "Act_II_-_The_Burning_of_Azeroth"},
      {7, "Act III", "The Great Sea", "Act_III_-_The_Great_Sea"},
      {10, "Act IV", "Prelude to New Worlds", "Act_IV_-_Prelude_to_New_Worlds"}},
    last = 12, finale = "orc-exp-2", ending = "ui/orc/Smashing_of_Lordaeron_scroll",
    speech = {"campaigns/orc-exp/victory-1", "campaigns/orc-exp/victory-2", "campaigns/orc-exp/victory-3"}},
}
ns.CAMPAIGN_ACTS = CAMPAIGN

-- "level05h" -> "human", 5 ; "levelx04o" -> "orc-exp", 4
local function Where(level)
  local x, n, r = (level or ""):match("^level(x?)(%d+)([ho])$")
  if not n then return nil end
  return (r == "h" and "human" or "orc") .. (x == "x" and "-exp" or ""), tonumber(n)
end

---------------------------------------------------------------------------
-- the movie player
---------------------------------------------------------------------------
local mp, onDone
local function Finish(closing)
  if not mp or not mp.playing then return end
  mp.playing = false
  ns.StopMovieSound()
  mp:Hide()
  local cb = onDone
  onDone = nil
  -- the window is closing: move the story on, but don't open the window again
  ns.closingWindow = closing and true or nil
  if cb then cb() end
  ns.closingWindow = nil
end
ns.StopMovie = Finish

local function Fit()
  local w, h = main:GetWidth() or 640, main:GetHeight() or 480
  local k = min(w / 640, h / 480)
  mp.pic:SetSize(640 * k, 480 * k)
end

local function Atlas(m, i) return m.path .. ("%03d"):format(i) end

local function BuildPlayer()
  mp = CreateFrame("Frame", nil, main)
  mp:SetAllPoints(main)
  mp:EnableMouse(true)
  mp:Hide()
  mp.black = mp:CreateTexture(nil, "BACKGROUND", nil, -7)
  mp.black:SetAllPoints()
  mp.black:SetColorTexture(0, 0, 0, 1)
  -- the next pictures load behind the black, so a page turn never waits on the disk
  mp.pre = {}
  for i = 1, 2 do
    local t = mp:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetSize(2, 2)
    t:SetPoint("CENTER")
    mp.pre[i] = t
  end
  mp.pic = mp:CreateTexture(nil, "ARTWORK")
  mp.pic:SetPoint("CENTER")
  -- a click anywhere on the monitor skips; on release, so the click can't land on
  -- whatever shows next (a menu button) once the movie is gone
  mp:SetScript("OnMouseUp", function() Finish() end)
  mp:EnableMouseWheel(true)
  mp:SetScript("OnMouseWheel", function(_, d) ns.NudgeMovieVolume(d > 0 and 0.1 or -0.1) end)
  mp.vol = NewText(mp, "large")
  mp.vol:SetPoint("BOTTOM", mp, "BOTTOM", 0, 24)
  mp.vol:Hide()
  mp:SetScript("OnHide", function() if mp.playing then Finish(not main:IsShown()) end end)
  mp:SetScript("OnSizeChanged", Fit)
  mp:SetScript("OnUpdate", function(self)
    local m = self.movie
    if not m then return end
    local now = GetTime()
    if self.prime then
      -- give the first pictures a moment to load, then start sound and clock together
      if now < self.prime then return end
      self.prime = nil
      local muted = ns.MovieVolume() <= 0
      if not m.audio then
        if not self.told then
          self.told = true
          Print("This movie has no soundtrack: the converter didn't find one. Send tools\\converter_log.txt (the Movies lines) to get it matched.")
        end
      elseif not ns.PlayMovieSound(m.audio) and not muted then
        Print("WoW couldn't play the movie's sound (" .. m.audio .. "). If you just converted, quit and restart WoW completely.")
      end
      self.t0 = GetTime()
      now = self.t0
    end
    if self.volT and now > self.volT then self.volT = nil; self.vol:Hide() end
    local f = floor((now - self.t0) * m.fps)
    if f >= m.frames then Finish(); return end
    local per = m.cols * m.rows
    local a = floor(f / per)
    if a ~= self.atlas then
      self.atlas = a
      self.pic:SetTexture(Atlas(m, a))
      for i, t in ipairs(self.pre) do
        if a + i < m.atlases then t:SetTexture(Atlas(m, a + i)) end
      end
    end
    if f ~= self.frame then
      self.frame = f
      local c = f % per
      local col, row = c % m.cols, floor(c / m.cols)
      local u, v, e = m.fw / m.tex, m.fh / m.tex, 1 / m.tex
      self.pic:SetTexCoord(col * u + e, (col + 1) * u - e, row * v + e, (row + 1) * v - e)
    end
  end)
end

-- play a movie over the whole window, then call done (at once if there's no such movie)
function ns.PlayMovie(key, done)
  local m = Movies()[key]
  if not m or not mp or (m.frames or 0) < 1 then if done then done() end return end
  if mp.playing then Finish() end
  onDone = done
  mp.movie, mp.atlas, mp.frame, mp.playing = m, nil, nil, true
  ns.StopMusic(); ns.StopBriefing()
  if view then view:Hide() end
  mp:SetFrameLevel(main:GetFrameLevel() + 90)
  Fit()
  mp.pic:SetTexture(Atlas(m, 0))
  mp.pic:SetTexCoord(1 / m.tex, (m.fw - 1) / m.tex, 1 / m.tex, (m.fh - 1) / m.tex)
  -- cover the whole monitor, casing included, so every click there comes to the movie
  mp:SetHitRectInsets(main:GetHitRectInsets())
  for i, t in ipairs(mp.pre) do if i < m.atlases then t:SetTexture(Atlas(m, i)) end end
  mp.atlas, mp.frame = 0, 0
  mp.prime = GetTime() + 0.3
  mp:Show()
end

-- the movie's volume, while it plays (arrow keys, + and -, or the mouse wheel)
function ns.NudgeMovieVolume(d)
  local db = TidesAloftDB
  if not db then return end
  local v = max(0, min(1, floor((ns.MovieVolume() + d) * 10 + 0.5) / 10))
  db.movieVol = v
  ns.ApplyVolumes()
  if mp and mp.playing then
    mp.vol:SetText(("Movie volume %d%%"):format(v * 100))
    mp.vol:Show()
    mp.volT = GetTime() + 1.5
  end
end

-- Esc, Space or Enter skips. Print Screen and the modifier keys go on to WoW.
local PASS = {PRINTSCREEN = true, LALT = true, RALT = true, LCTRL = true, RCTRL = true, LSHIFT = true, RSHIFT = true,
              LMETA = true, RMETA = true}
function ns.CinemaKey(key)
  if not (mp and mp.playing) then return false end
  if PASS[key] then return false end
  if key == "ESCAPE" or key == "SPACE" or key == "ENTER" then Finish()
  elseif key == "UP" or key == "=" or key == "+" or key == "NUMPADPLUS" then ns.NudgeMovieVolume(0.1)
  elseif key == "DOWN" or key == "-" or key == "NUMPADMINUS" then ns.NudgeMovieVolume(-0.1) end
  return true
end

---------------------------------------------------------------------------
-- act title card: black with the title in red, the picture fades in, the
-- title turns white, and it moves on by itself (Wargus CreatePictureStep)
---------------------------------------------------------------------------
local function BuildActCard()
  local s = Screen(menu, nil)
  screens.act = s
  s.shade = s.stage:CreateTexture(nil, "ARTWORK")
  s.shade:SetAllPoints(s.stage)
  s.shade:SetColorTexture(0, 0, 0, 1)
  s.small = Label(s.stage, "small_episode_titles", 320, 240 - 67, "", "CENTER")
  s.large = Label(s.stage, "large_episode_titles", 320, 240 - 25, "", "CENTER")
  s.go = WButton(s.stage, "small", "~!Continue", function() s:Done() end, "C")
  s.go:SetPoint("TOPLEFT", s.stage, "TOPLEFT", 455, -440)
  local RED = {0.85, 0.08, 0.04}
  function s:Setup(act, camp, done)
    local race = camp:match("^%a+")
    self:SetBackground("campaigns/" .. camp .. "/interface/" .. act[4])
    self.small:SetText(act[2]); self.large:SetText(act[3])
    self.small:SetColors(RED); self.large:SetColors(RED)
    self.shade:SetAlpha(1)
    self.t, self.done, self.white = 0, done, false
    self.go:Skin()
    local snd = ns.SoundFile(race .. "/act")
    ns.StopMusic()
    if snd and not ns.closingWindow then ns.PlayMovieSound(snd) end
  end
  function s:Tick(dt)
    if not self.done then return end
    self.t = self.t + dt
    if self.t > 1 then self.shade:SetAlpha(max(0, 1 - (self.t - 1) / 0.43)) end
    if self.t > 3 and not self.white then
      self.white = true
      self.small:SetColors({1, 1, 1}); self.large:SetColors({1, 1, 1})
    end
    if self.t > 6.67 then self:Done() end
  end
  function s:Done()
    local cb = self.done
    self.done = nil
    if cb then cb() end
  end
end

function ns.ShowActCard(act, camp, done)
  screens.act:Setup(act, camp, done)
  ns.ShowScreen("act")
end

-- before a campaign mission: the expansion's opening movie, the act card and
-- the act's movie, when this mission opens an act
function ns.BeforeMission(level, done)
  local camp, n = Where(level)
  local c = camp and CAMPAIGN[camp]
  local act
  for _, a in ipairs(c and c.acts or {}) do if a[1] == n then act = a end end
  if not act then done(); return end
  local function movie() ns.PlayMovie(act[5], done) end
  local function card()
    if UIA.images and UIA.images["campaigns/" .. camp .. "/interface/" .. act[4]] then
      ns.ShowActCard(act, camp, movie)
    else movie() end
  end
  if n == 1 and c.intro then ns.PlayMovie(c.intro, card) else card() end
end

-- after the campaign's last victory: its closing movie, then the ending
-- picture with the victory text scrolling and the victory speech
function ns.IsCampaignFinale(level)
  local camp, n = Where(level)
  return camp and CAMPAIGN[camp] and CAMPAIGN[camp].last == n or false
end

function ns.CampaignEnding(level, done)
  local camp = Where(level)
  local c = CAMPAIGN[camp]
  ns.PlayMovie(c.finale, function()
    local text = TidesAloftData and TidesAloftData.victoryTexts and TidesAloftData.victoryTexts[camp]
    if not text and not (UIA.images and UIA.images[c.ending]) then done(); return end
    screens.briefing:SetupEnding(c.ending, text or "", done)
    ns.ShowScreen("briefing")
    ns.StopMusic()
    if not ns.closingWindow then ns.PlaySpeech(c.speech) end
  end)
end

-- the Warcraft II intro: the first time the window opens with movies converted
function ns.MaybeIntro(done)
  local db = TidesAloftDB
  if db and not db.introSeen and ns.HasMovie("gameintro") then
    db.introSeen = true
    ns.PlayMovie("gameintro", done)
    return true
  end
  return false
end

function ns.BuildCinema()
  BuildPlayer()
  BuildActCard()
end

end)()

---------------------------------------------------------------------------
-- minimap button (left-click open/close, right-click menu, drag to move)
-- and the addon compartment entry next to the minimap
---------------------------------------------------------------------------
; (function()   -- its own function: the main chunk is near Lua's 200-local limit
  local mmb
  local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_Map_01"

  local function Running() return G and G.w and not G.over end

  local function Status()
    if Running() then
      local t = floor(G.time or 0)
      return ("%s  (%d:%02d)%s"):format(G.mapName or G.name or "Game in progress", floor(t / 60), t % 60,
        G.paused and "  |cffff8040paused|r" or "")
    elseif DB().save then
      return "A saved game is waiting"
    end
    return "No game in progress"
  end

  local function Toggle()
    if main:IsShown() then openedByTaxi = false; main:Hide() else ShowGame() end
  end

  local function Muted() return ns.EffectsVolume() == 0 and ns.MusicVolume() == 0 end
  local function SetMuted(on)
    local db = DB()
    if on then
      db.preMute = {ns.EffectsVolume(), ns.MusicVolume()}
      db.sfxVol, db.musVol, db.mute, db.noMusic = 0, 0, true, true
    else
      local p = db.preMute or {0.8, 0.5}
      db.sfxVol, db.musVol = p[1] > 0 and p[1] or 0.8, p[2] > 0 and p[2] or 0.5
      db.mute, db.noMusic, db.preMute = false, false, nil
    end
    if main:IsShown() then ns.ApplyVolumes() end
    ns.MusicSetting()
  end

  local function OpenOptions()
    main:Show()
    ns.ShowScreen("options", Running() and true or nil)
  end

  -- the right-click menu entries, shared by WoW's menu and the fallback list
  local function Entries()
    local e = {}
    local function add(t) e[#e + 1] = t end
    add({title = "Tides Aloft"})
    if main:IsShown() then add({text = "Close Game", fn = Toggle})
    elseif Running() or DB().save then add({text = "Continue Game", fn = Toggle})
    else add({text = "Open Game", fn = Toggle}) end
    add({text = "Main Menu", fn = function() ns.ShowMenu() end})
    add({text = "Options", fn = OpenOptions})
    if ns.HasMovie and ns.HasMovie("gameintro") then add({text = "Watch Intro", fn = function() SlashCmdList.TIDESALOFT("intro") end}) end
    if Running() then
      add({check = true, text = "Paused", get = function() return G.paused end,
           fn = function() G.paused = not G.paused; ns.UpdateLED() end})
    end
    add({divider = true})
    add({check = true, text = "Open on Flights", get = function() return DB().auto end,
         fn = function() DB().auto = not DB().auto end})
    add({check = true, text = "Full Screen", get = function() return DB().fullscreen end,
         fn = function() ns.SetFullscreen(not DB().fullscreen) end})
    add({check = true, text = "Mute Sound", get = Muted, fn = function() SetMuted(not Muted()) end})
    add({divider = true})
    add({text = "Hide Minimap Button", fn = function()
      DB().hideMinimap = true; ns.UpdateMinimapButton()
      Print("Minimap button hidden. Type /tides minimap to bring it back.")
    end})
    return e
  end

  -- fallback list for clients without WoW's modern menu
  local plain
  local function PlainMenu(owner)
    if not plain then
      plain = CreateFrame("Frame", "TidesAloftMinimapMenu", UIParent)
      plain:SetFrameStrata("TOOLTIP")
      plain:EnableMouse(true)
      plain.bg = plain:CreateTexture(nil, "BACKGROUND")
      plain.bg:SetAllPoints(); plain.bg:SetColorTexture(0.05, 0.05, 0.08, 0.95)
      plain.rows = {}
      tinsert(UISpecialFrames, "TidesAloftMinimapMenu")
      plain:Hide()   -- new frames start shown
    end
    if plain:IsShown() then plain:Hide(); return end
    local list = Entries()
    local y = -6
    for i, en in ipairs(list) do
      local r = plain.rows[i]
      if not r then
        r = CreateFrame("Button", nil, plain)
        r:SetSize(170, 16)
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", 8, 0)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        plain.rows[i] = r
      end
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", plain, "TOPLEFT", 4, y)
      local label = en.title and ("|cffffd100" .. en.title .. "|r") or en.divider and " " or
        (en.check and ((en.get() and "|cff40ff40[x]|r " or "[  ] ") .. en.text) or en.text)
      r.text:SetText(label)
      r:SetScript("OnClick", en.fn and function() plain:Hide(); en.fn() end or nil)
      r:Show()
      y = y - (en.divider and 8 or 16)
    end
    for i = #list + 1, #plain.rows do plain.rows[i]:Hide() end
    plain:SetSize(178, -y + 6)
    plain:ClearAllPoints()
    plain:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 0, 0)
    plain:Show()
  end

  local function OpenMenu(owner)
    if MenuUtil and MenuUtil.CreateContextMenu then
      MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, en in ipairs(Entries()) do
          if en.title then root:CreateTitle(en.title)
          elseif en.divider then root:CreateDivider()
          elseif en.check then root:CreateCheckbox(en.text, function() return en.get() and true or false end, en.fn)
          else root:CreateButton(en.text, en.fn) end
        end
      end)
    else
      PlainMenu(owner)
    end
  end

  local function Tooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:AddLine("Tides Aloft")
    GameTooltip:AddLine(Status(), 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cffffd100Left-click:|r open or close the game", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffd100Right-click:|r menu", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffd100Drag:|r move this button", 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end

  local function Place()
    if not mmb then return end
    local a = math.rad(DB().mmAngle or 200)
    local r = (Minimap:GetWidth() or 140) / 2 + 10
    mmb:ClearAllPoints()
    mmb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
  end

  -- the Warcraft II footman (or grunt) icon, cropped square for the round button
  local function SetButtonIcon(t)
    local idx = R and R.icons and R.icons[DB().menuRace == 1 and "icon-grunt" or "icon-footman"]
    if idx and assets and assets.icons and assets.icons.summer then
      SetIconTex(t, idx)
      local ulx, uly, _, lly, urx = t:GetTexCoord()
      if ulx and urx then
        local cut = (urx - ulx) * 4 / 46
        t:SetTexCoord(ulx + cut, urx - cut, uly, lly)
      end
    else
      t:SetTexture(FALLBACK_ICON)
      t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end
  end

  function ns.UpdateMinimapButton()
    if not mmb then return end
    if DB().hideMinimap then mmb:Hide() else mmb:Show(); Place() end
  end

  function ns.BuildMinimapButton()
    if mmb or not Minimap then return end
    mmb = CreateFrame("Button", "TidesAloftMinimapButton", Minimap)
    mmb:SetSize(31, 31)
    mmb:SetFrameStrata("MEDIUM")
    mmb:SetFrameLevel(8)
    mmb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mmb:RegisterForDrag("LeftButton")
    mmb:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = mmb:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(24, 24); bg:SetPoint("CENTER", 0, 0)
    local icon = mmb:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20); icon:SetPoint("CENTER", 0, 1)
    SetButtonIcon(icon)
    mmb.icon = icon
    local border = mmb:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53); border:SetPoint("TOPLEFT", 0, 0)
    mmb:SetScript("OnClick", function(self, button)
      GameTooltip:Hide()
      if button == "RightButton" then OpenMenu(self) else Toggle() end
    end)
    mmb:SetScript("OnEnter", Tooltip)
    mmb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    mmb:SetScript("OnDragStart", function(self)
      GameTooltip:Hide()
      self:SetScript("OnUpdate", function()
        local x, y = GetCursorPosition()
        local s = Minimap:GetEffectiveScale()
        local cx, cy = Minimap:GetCenter()
        if not cx then return end
        DB().mmAngle = math.deg(math.atan2(y / s - cy, x / s - cx))
        Place()
      end)
    end)
    mmb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    ns.UpdateMinimapButton()
  end

  -- WoW's addon compartment (the addon list by the minimap), named in the .toc
  function TidesAloft_OnCompartmentClick(_, button)
    if button == "RightButton" then OpenMenu(AddonCompartmentFrame or Minimap) else Toggle() end
  end
  function TidesAloft_OnCompartmentEnter(_, owner) Tooltip(owner or AddonCompartmentFrame or UIParent) end
  function TidesAloft_OnCompartmentLeave() GameTooltip:Hide() end
end)()

-- What the Survivors and Hold the Line screens (UI_Survivors.lua, UI_SurvivorsTown.lua,
-- UI_HoldTheLine.lua) use from this file. assets and menu are set later, so they're read live.
ns.UIKit = {
  Label = Label, NewText = NewText, WButton = WButton, IconSlot = IconSlot, IconSprite = IconSprite, Img = Img, PaintFrame = PaintFrame, SetFrame = SetFrame, Sprite = Sprite, Screen = Screen, DB = DB, R = R, screens = screens,
  assets = function() return assets end, menu = function() return menu end,
}
