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
  t.path, t.l, t.r, t.tp, t.b, t.sub, t.px, t.py, t.w, t.a, t.fl, t.vc = nil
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
local function SetIcon(t, idx, owner)
  local sp = IconSprite()
  if not sp then t:SetColorTexture(0.2, 0.2, 0.2); return end
  SetFrame(t, sp, idx or 0, false)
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
  local f, mirror = 0, false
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
ns.InfoFrame = function(i) I.frameIdx = nil; InfoFrame(i) end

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
ns.SetZoom = SetZoom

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
    local gw, gh = main:GetWidth(), main:GetHeight()
    if not gw or gw < 1 then gw, gh = DB().win2W or 800, DB().win2H or 480 end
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
  ns.BezelParts = function() return bez, pieces, tiles end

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
local ROWS = 14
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
  s.version = Label(s.stage, "small", 320, 466, "Tides Aloft " .. (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "") .. "  -  Warcraft II (c) Blizzard Entertainment", "CENTER")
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
  s.outcomeL = Label(s.stage, "game", 114, 20, "Outcome", "CENTER")
  s.outcome = Label(s.stage, "large_episode_titles", 114, 41, "", "CENTER")
  s.rankL = Label(s.stage, "game", 330, 20, "Rank", "CENTER")
  s.rank = Label(s.stage, "game", 330, 41, "", "CENTER")
  s.rankBar = Bar(s.stage, 280, 59, 100, 10, 0, 0, 215 / 255, true)
  s.rankBar2 = Bar(s.stage, 280, 70, 100, 10, 215 / 255, 0, 0, true)
  s.scoreL = Label(s.stage, "game", 546, 20, "Score", "CENTER")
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
ns.CampaignOf = Where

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

function ns.MoviePlaying() return mp and mp.playing end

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
  ns.MinimapMenuEntries = Entries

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
  ns.OpenMinimapMenu = OpenMenu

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
      local ulx, uly, llx, lly, urx, ury, lrx, lry = t:GetTexCoord()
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
  ns.MinimapButton = function() return mmb end

  -- WoW's addon compartment (the addon list by the minimap), named in the .toc
  function TidesAloft_OnCompartmentClick(_, button)
    if button == "RightButton" then OpenMenu(AddonCompartmentFrame or Minimap) else Toggle() end
  end
  function TidesAloft_OnCompartmentEnter(_, owner) Tooltip(owner or AddonCompartmentFrame or UIParent) end
  function TidesAloft_OnCompartmentLeave() GameTooltip:Hide() end
end)()


---------------------------------------------------------------------------
-- Survivors: the arena screen, hero pick, level-up cards, pause and end
-- screens. Dressed in Warcraft II's own UI art from the player's files;
-- pickups are original art (Media\Survivors\pickups).
---------------------------------------------------------------------------
; (function()
local S = ns.SURV
if not S then return end
local floor, min, max, sin = math.floor, math.min, math.max, math.sin
local PICKUPS = "Interface\\AddOns\\TidesAloft\\Media\\Survivors\\pickups"
local TELEGRAPH = "Interface\\AddOns\\TidesAloft\\Media\\Survivors\\telegraph"
local SWING = "Interface\\AddOns\\TidesAloft\\Media\\Survivors\\swing"   -- swing0..swing5.tga
local CRITTEX = "Interface\\AddOns\\TidesAloft\\Media\\Survivors\\crit"  -- a white starburst, tinted gold
local SW, SH = 640, 480
local RARE = {new = {0.25, 0.55, 1}, up = {1, 1, 1}, passive = {0.97, 0.89, 0.13}, other = {0.47, 1, 0.47}, evolve = {1, 0.5, 0}}
-- summer light grass: the four solid tiles, and now and then one with a stone or mushrooms
-- (most "grass" tiles in the sheet are halfway pieces between light and dark grass)
local GRASS = {356, 357, 358, 359}
local DEBRIS = {360, 362, 363}
-- each tileset's plain ground and a little scatter (the arenas' own ground)
local GROUND = {
  summer = {"summer", GRASS, DEBRIS},
  winter = {"winter", {349, 350, 351}, {352, 355, 363}},
  wasteland = {"wasteland", {346, 347, 348, 351}, {353, 365, 349}},
  swamp = {"swamp", {354, 355, 356}, {357, 359, 364}},
  dirt = {"summer", {345, 346, 347}, {338, 342, 349}},       -- (plains)
  snow = {"winter", {349, 350, 351}, {363, 364, 352}},       -- (plain snow, tinted: sand, paving)
}
ns.SURV_GROUND = GROUND

local scr, pick, field, ground, hud, lv, pause, ended, reveal, camp, charO
local held = {}
local texMade = 0

-- animation frame (same rules as Core's SeqFrame)
local CYCLE = 1 / 30
local function SeqFrame(seq, t, loop)
  local total = 0
  for _, f in ipairs(seq) do total = total + max(1, f[2] or 0) end
  local c = t / CYCLE
  if loop then c = c % max(1, total) end
  local acc = 0
  for _, f in ipairs(seq) do
    acc = acc + max(1, f[2] or 0)
    if c < acc then return f[1] end
  end
  return seq[#seq][1]
end

-- texture pools that keep their textures (and texcoords) between frames
local function NewPool(parent, layer, sub) return {parent = parent, layer = layer, sub = sub or 0, list = {}, n = 0} end
local function Use(p)
  p.n = p.n + 1
  local t = p.list[p.n]
  if not t then
    t = p.parent:CreateTexture(nil, p.layer, nil, p.sub)
    p.list[p.n] = t
    texMade = texMade + 1
  end
  if not t.on then t:Show(); t.on = true end
  return t
end
local function Finish(p)
  for i = p.n + 1, #p.list do local t = p.list[i]; if t.on then t:Hide(); t.on = false end end
  p.n = 0
end
local function Place(t, px, py, anchor)
  px, py = floor(px + 0.5), floor(py + 0.5)
  if t.px ~= px or t.py ~= py then
    t:ClearAllPoints(); t:SetPoint("CENTER", anchor or field, "TOPLEFT", px, -py)
    t.px, t.py = px, py
  end
end

---------------------------------------------------------------------------
-- Warcraft II stone panels, bevels, icons
---------------------------------------------------------------------------
local function Race() return (S.run and S.run.H.race) or ((DB().menuRace == 1) and "orc" or "human") end

local function Line(f, x, y, w, h, r, g, b, layer, sub)
  local t = f:CreateTexture(nil, layer or "BORDER", nil, sub or 0)
  t:SetColorTexture(r, g, b, 1)
  t:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
  t:SetSize(w, h)
  return t
end

-- a frame of tiled panel stone with the strategy UI's bevel; gold adds a thin inner trim
local function StonePanel(parent, x, y, w, h, gold, dim)
  local f = CreateFrame("Frame", nil, parent)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  f:SetSize(w, h)
  f.tiles = {}
  -- the stone part of panel_1, inset from its edges (its last rows are a carved border, its edge pixels dark)
  local O, iw, ih = 4, 248, 248
  local j, ty = 0, 0
  while ty < h do
    local i, tx = 0, 0
    local ph = min(ih, h - ty)
    while tx < w do
      local pw = min(iw, w - tx)
      local t = f:CreateTexture(nil, "BACKGROUND")
      t:SetPoint("TOPLEFT", f, "TOPLEFT", tx, -ty)
      t:SetSize(pw, ph)
      t.mx, t.my, t.pw, t.ph = i % 2 == 1, j % 2 == 1, pw, ph
      f.tiles[#f.tiles + 1] = t
      tx, i = tx + iw, i + 1
    end
    ty, j = ty + ih, j + 1
  end
  f.dim = dim or 1
  function f:Skin()
    local im = Img("ui/" .. Race() .. "/panel_1")
    for _, t in ipairs(self.tiles) do
      if im then
        t:SetTexture(im.path, nil, nil, ns.TEXF)
        local l, r = O / im.tw, (O + t.pw) / im.tw
        local tp, b = O / im.th, (O + t.ph) / im.th
        if t.mx then l, r = (O + iw) / im.tw, (O + iw - t.pw) / im.tw end
        if t.my then tp, b = (O + ih) / im.th, (O + ih - t.ph) / im.th end
        t:SetTexCoord(l, r, tp, b)
        t:SetVertexColor(self.dim, self.dim, self.dim, 1)
      else
        t:SetColorTexture(0.18 * self.dim, 0.17 * self.dim, 0.16 * self.dim, 1)
      end
    end
  end
  f:Skin()
  Line(f, -2, -2, w + 4, 1, 0, 0, 0); Line(f, -2, h + 1, w + 4, 1, 0, 0, 0)
  Line(f, -2, -2, 1, h + 4, 0, 0, 0); Line(f, w + 1, -2, 1, h + 4, 0, 0, 0)
  for k = 0, 1 do
    Line(f, k, k, w - 2 * k, 1, 0.99, 0.97, 0.94); Line(f, k, k, 1, h - 2 * k, 0.99, 0.97, 0.94)
    Line(f, k, h - 1 - k, w - 2 * k, 1, 0.31, 0.31, 0.31); Line(f, w - 1 - k, k, 1, h - 2 * k, 0.31, 0.31, 0.31)
  end
  if gold then
    f.trim = {}
    local function trim(o, r, g, b)
      f.trim[#f.trim + 1] = Line(f, o, o, w - 2 * o, 1, r, g, b); f.trim[#f.trim + 1] = Line(f, o, h - 1 - o, w - 2 * o, 1, r, g, b)
      f.trim[#f.trim + 1] = Line(f, o, o, 1, h - 2 * o, r, g, b); f.trim[#f.trim + 1] = Line(f, w - 1 - o, o, 1, h - 2 * o, r, g, b)
    end
    trim(4, 0.71, 0.55, 0.16); trim(5, 0.35, 0.26, 0.06)
    function f:Trim(on) for _, t in ipairs(self.trim) do if on then t:Show() else t:Hide() end end end
  end
  return f
end

local function IconIdx(name) return name and R.icons[name] end
local function SetSlot(slot, iconName)
  local idx = IconIdx(iconName)
  if idx then slot:SetIcon(idx)
  elseif slot.idx ~= false then
    -- forget the cached texture and coordinates, or the next icon wouldn't be set
    local t = slot.icon
    slot.idx, t.path, t.l, t.r, t.tp, t.b = false, nil, nil, nil, nil, nil
    t:SetColorTexture(0.08, 0.08, 0.08, 1)
  end
end
-- coloured border around an icon slot (rarity / kind)
local function SlotBorder(slot)
  slot.border = {}
  for _, e in ipairs({{-3, -3, 52, 2}, {-3, 39, 52, 2}, {-3, -3, 2, 44}, {47, -3, 2, 44}}) do
    local t = slot:CreateTexture(nil, "OVERLAY")
    t:SetPoint("TOPLEFT", slot, "TOPLEFT", e[1], -e[2]); t:SetSize(e[3], e[4])
    slot.border[#slot.border + 1] = t
  end
  function slot:SetBorder(c)
    for _, t in ipairs(self.border) do
      if c then t:SetColorTexture(c[1], c[2], c[3], 1); t:Show() else t:Hide() end
    end
  end
  slot:SetBorder(nil)
end

local function Clock(t)
  t = floor(t)
  return ("%02d:%02d"):format(floor(t / 60), t % 60)
end

---------------------------------------------------------------------------
-- choices: what a card says
---------------------------------------------------------------------------
local function ChoiceInfo(R, ch)
  if ch.type == "skill" then
    local sk = S.SKILLS[ch.id]
    local new = not R.skills[ch.id]
    local text = new and sk.desc or (sk.info and sk.info(ch.level) or sk.desc)
    return sk.icon, sk.name, new and "NEW" or ("Lv " .. (ch.level - 1) .. " > " .. ch.level), text, new and RARE.new or RARE.up, ch.level, sk.max
  elseif ch.type == "passive" then
    local p = S.PASSIVES[ch.id]
    local new = not R.passives[ch.id]
    return p.icon, p.name, new and "NEW" or ("Lv " .. (ch.level - 1) .. " > " .. ch.level), p.twist and (p.desc .. ". " .. p.twist) or p.desc, RARE.passive, ch.level, p.max
  elseif ch.type == "evolve" then
    local sk = S.SKILLS[ch.id]
    return sk.icon, sk.name, "EVOLVE", sk.desc .. " Replaces " .. S.SKILLS[ch.from].name .. ".", RARE.evolve, 1, 1
  elseif ch.type == "gold" then
    return "icon-gold-mine", "Gold", "", "Take ~<" .. ch.level .. " gold~>.", RARE.other, 0, 0
  else
    return "icon-heal", "Healing", "", "Restore ~<" .. ch.level .. " health~>.", RARE.other, 0, 0
  end
end

---------------------------------------------------------------------------
-- building the screens
---------------------------------------------------------------------------
-- a floating tooltip: what a skill, passive, ability or item does
local tip
local function BuildTip(stage)
  tip = CreateFrame("Frame", nil, stage)
  tip._overlay = true   -- (a floating tooltip: the layout checks let it cover other text)
  tip:SetFrameStrata("TOOLTIP")   -- always above the HUD and the result and level-up panels
  tip:SetFrameLevel(stage:GetFrameLevel() + 80)
  tip:SetSize(260, 60)
  tip.panels = {}   -- one stone panel per height (20 px steps), made the first time it's needed
  -- the text lives on its own frame above whichever panel is showing
  tip.fg = CreateFrame("Frame", nil, tip); tip.fg:SetAllPoints(); tip.fg:SetFrameLevel(tip:GetFrameLevel() + 10)
  tip.title = NewText(tip.fg, "game"); tip.title:SetWrap(240, "LEFT"); tip.title:SetPoint("TOPLEFT", tip, "TOPLEFT", 10, -9)
  tip.body = NewText(tip.fg, "game"); tip.body:SetWrap(240, "LEFT"); tip.body:SetPoint("TOPLEFT", tip, "TOPLEFT", 10, -28)
  tip.body:SetColors({1, 1, 1})
  tip:Hide()
end
local function ShowTip(owner, title, color, body, below)
  if not tip then return end
  tip.title:SetColors(color or {0.97, 0.89, 0.13}); tip.title:SetText(title); tip.body:SetText(body or "")
  -- the body sits under the title, however many lines the title takes; the box grows to fit both
  local top = 9 + math.max(15, tip.title:Height()) + 4
  tip.body:SetPoint("TOPLEFT", tip, "TOPLEFT", 10, -top)
  local need = top + ((body and body ~= "") and tip.body:Height() or 0) + 10
  local h = math.max(40, math.ceil(need / 20) * 20)
  for ph, pnl in pairs(tip.panels) do if ph ~= h then pnl:Hide() end end
  if not tip.panels[h] then tip.panels[h] = StonePanel(tip, 0, 0, 260, h, true) end
  tip.panels[h]:Show()
  tip:SetHeight(h)
  tip:ClearAllPoints()
  local right = owner.tipRight
  if below then tip:SetPoint(right and "TOPRIGHT" or "TOPLEFT", owner, right and "BOTTOMRIGHT" or "BOTTOMLEFT", 0, -4)
  else tip:SetPoint(right and "BOTTOMRIGHT" or "BOTTOMLEFT", owner, right and "TOPRIGHT" or "TOPLEFT", 0, 4) end
  tip:Show()
end
local function HideTip() if tip then tip:Hide() end end
local function Hover(f, fn)
  if f.EnableMouse then f:EnableMouse(true) end
  f:SetScript("OnEnter", function(self) local t, c, b, below = fn(self); if t then ShowTip(self, t, c, b, below) end end)
  f:SetScript("OnLeave", HideTip)
end
local function SkillTip(id, lv)
  local sk = S.SKILLS[id]
  if not sk then return end
  local body = "Now: " .. (sk.info and sk.info(lv) or sk.desc)
  body = body .. (lv < sk.max and ("\nNext: " .. (sk.info and sk.info(lv + 1) or "")) or "\nMaxed")
  return ("%s  %d/%d"):format(sk.name, lv, sk.max), nil, body
end
local function ItemTip(it)
  if not it then return end
  local name, lines, color = S.ITEMS.Describe(it, nil, S.run and S.run.skills)
  return name, color, table.concat(lines, "\n")
end

local function BuildHUD(stage)
  hud = CreateFrame("Frame", nil, stage)
  hud:SetAllPoints(stage)
  hud:SetFrameLevel(stage:GetFrameLevel() + 10)
  hud.top = StonePanel(hud, 0, 0, SW, 28)
  hud.xpbg = Line(hud.top, 8, 8, 470, 12, 0.06, 0.06, 0.06, "ARTWORK")
  hud.xp = Line(hud.top, 8, 8, 1, 12, 0.24, 0.47, 1, "ARTWORK", 1)
  hud.lvltext = NewText(hud.top, "game"); hud.lvltext:SetWrap(470, "CENTER"); hud.lvltext:SetPoint("TOPLEFT", hud.top, "TOPLEFT", 8, -8)
  hud.clock = Label(hud.top, "large", 500, 5, "00:00")
  hud.goldIcon = hud.top:CreateTexture(nil, "ARTWORK")
  hud.goldIcon:SetSize(14, 14); hud.goldIcon:SetPoint("TOPLEFT", hud.top, "TOPLEFT", 572, -7)
  hud.gold = Label(hud.top, "game", 590, 8, "0")
  hud.gold:SetColors({0.97, 0.89, 0.13})
  hud.bottom = StonePanel(hud, 0, SH - 52, SW, 52)
  -- build themes: one badge per school you hold, top left of the field ("Fire 2/3", gold when its set is on)
  hud.schools = {}
  for i = 1, 7 do
    local t = NewText(hud, "small"); t:SetWrap(120, "LEFT"); t:SetPoint("TOPLEFT", hud, "TOPLEFT", 8, -(34 + (i - 1) * 11))
    hud.schools[i] = t
  end
  hud.skills, hud.passives = {}, {}
  for i = 1, 6 do
    local b = IconSlot(hud.bottom, 10 + (i - 1) * 54, 7)
    b:Show()
    b.lvl = NewText(b, "game", "OVERLAY"); b.lvl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.lvl:SetColors({0.97, 0.89, 0.13})
    hud.skills[i] = b
    Hover(b, function(self) if self.skillId and S.run then return SkillTip(self.skillId, S.run.skills[self.skillId] or 1) end end)
  end
  for i = 1, 6 do
    local x = 338 + (i - 1) * 36
    local fr = CreateFrame("Frame", nil, hud.bottom)
    fr:SetPoint("TOPLEFT", hud.bottom, "TOPLEFT", x, -12); fr:SetSize(30, 25)
    Line(fr, -1, -1, 32, 27, 0, 0, 0, "BACKGROUND")
    fr.icon = fr:CreateTexture(nil, "ARTWORK"); fr.icon:SetAllPoints()
    fr.lvl = NewText(fr, "small", "OVERLAY"); fr.lvl:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", 0, 0)
    fr.lvl:SetColors({0.97, 0.89, 0.13})
    hud.passives[i] = fr
    Hover(fr, function(self)
      local pa = self.passiveId and S.PASSIVES[self.passiveId]
      if not pa or not S.run then return end
      local lv = S.run.passives[self.passiveId] or 0
      return ("%s  %d/%d"):format(pa.name, lv, pa.max), nil, pa.desc .. " per rank"
    end)
  end
  hud.kills = Label(hud.bottom, "game", 558, 32, "")
  hud.dash = Label(hud.bottom, "game", 558, 14, "")
  hud.spaceKey = Label(hud.bottom, "small", 558, 4, "Space")
  -- hover over the Space readout: the ability and the hero's passive
  hud.abilityHover = CreateFrame("Frame", nil, hud.bottom)
  hud.abilityHover:SetPoint("TOPLEFT", hud.bottom, "TOPLEFT", 554, 0); hud.abilityHover:SetSize(86, 30)
  hud.abilityHover.tipRight = true
  Hover(hud.abilityHover, function()
    local R = S.run
    if not R then return end
    local ab = S.ABILITIES and S.ABILITIES[R.H.ability]
    local pa = S.PASSIVE_INFO and S.PASSIVE_INFO[R.H.passive]
    local body = ab and ab.desc or ""
    if pa then body = body .. "\n~<" .. pa.name .. ":~> " .. (pa.desc:match("^[^;]+") or pa.desc) end
    return ab and ("%s  (Space, %d s)"):format(ab.name, ab.cd) or "Ability", nil, body
  end)
  -- a boss's health, at the top while one lives
  hud.bossbar = StonePanel(hud, 120, 30, 400, 26, true)
  hud.bossbar.bg = Line(hud.bossbar, 8, 8, 384, 10, 0.06, 0.06, 0.06, "ARTWORK")
  hud.bossbar.fill = Line(hud.bossbar, 8, 8, 384, 10, 0.75, 0.1, 0.05, "ARTWORK", 1)
  hud.bossbar.name = NewText(hud.bossbar, "small", "OVERLAY"); hud.bossbar.name:SetWrap(384, "CENTER")
  hud.bossbar.name:SetPoint("TOPLEFT", hud.bossbar, "TOPLEFT", 8, -8)
  hud.bossbar:Hide()
  hud.toast = NewText(hud, "large"); hud.toast:SetWrap(SW, "CENTER"); hud.toast:SetPoint("TOPLEFT", hud, "TOPLEFT", 0, -150)
  hud.toast:SetColors({0.97, 0.89, 0.13}); hud.toast:Hide()
end

---------------------------------------------------------------------------
-- crits and the damage meter (Survivors only)
---------------------------------------------------------------------------
local CRITGOLD = {1, 0.82, 0.2}
local METER_GOLD, METER_DIM, METER_WHITE = {0.97, 0.89, 0.13}, {0.6, 0.6, 0.6}, {1, 1, 1}
local function ShortNum(n)
  n = n or 0
  if n >= 1e6 then return ("%.1fm"):format(n / 1e6) end
  if n >= 1e4 then return ("%.0fk"):format(n / 1e3) end
  if n >= 1e3 then return ("%.1fk"):format(n / 1e3) end
  return tostring(floor(n + 0.5))
end

-- sections, in the order shown, and the colour of their bars
local METER_CATS = {
  {key = "weapon", name = "Weapons and skills", color = {0.75, 0.55, 0.3}},
  {key = "spell",  name = "Spells",             color = {0.35, 0.5, 0.95}},
  {key = "hero",   name = "Hero",               color = {0.85, 0.75, 0.35}},
  {key = "item",   name = "Legendary items",    color = {0.9, 0.5, 0.15}},
  {key = "tal",    name = "Talents",            color = {0.45, 0.8, 0.45}},
  {key = "set",    name = "School sets",        color = {0.8, 0.55, 1}},
  {key = "env",    name = "Enemy fire",         color = {0.6, 0.6, 0.6}},
}
local ITEM_ICON = {doomhammer = "icon-battle-axe2", flamecloak = "icon-flame-shield", gyro = "icon-gnomish-flying-machine",
                   charge = "icon-dwarves", guldan = "icon-skeleton"}
local PASSIVE_ICON = {commander = "icon-footman", unholy = "icon-skeleton"}
-- short names so every row fits on one line
local ITEM_SHORT = {gyro = "Battle Gyro", charge = "Demolition Charge", guldan = "Gul'dan's Skull", flamecloak = "Cloak of Flames"}

-- a source key (see Sim.lua) -> section, name, icon
local function MeterSource(R, src)
  local kind, id = src:match("^(%a+):(.+)$")
  if kind == "sk" then
    local sk = S.SKILLS[id]
    return (sk and sk.spell) and "spell" or "weapon", sk and sk.name or id, sk and sk.icon
  elseif kind == "ab" then
    local ab = S.ABILITIES and S.ABILITIES[id]
    return "hero", ab and ab.name or id, R.H.icon
  elseif kind == "hero" then
    local pa = S.PASSIVE_INFO and S.PASSIVE_INFO[id]
    return "hero", pa and pa.name or id, PASSIVE_ICON[id] or R.H.icon
  elseif kind == "item" then
    local u = S.ITEMS and S.ITEMS.UNIQUES[id]
    return "item", ITEM_SHORT[id] or (u and u.name) or id, ITEM_ICON[id]
  elseif kind == "tal" then
    local t = S.SPEC_NODE and S.SPEC_NODE[id]
    if t then return "tal", t.name, t.icon end
    return "tal", id, nil
  elseif kind == "spec" then
    local NAMES = {burn = "Burning", shatter = "Shatter", nova = "Nova", storm = "Storm", phoenix = "Phoenix", aura = "Aura",
                   martyr = "Martyrs", legion = "Guards", dash = "Dash"}
    local c = S.SPEC_CAP and S.SPEC_CAP[id]
    return "tal", NAMES[id] or id, (c and c.icon) or "icon-fireball"
  elseif kind == "set" then
    local sc = S.SCHOOLS and S.SCHOOLS[id]
    local pa = sc and S.PASSIVES[sc.passive]
    return "set", (sc and sc.name or id) .. " set", pa and pa.icon
  elseif kind == "env" then
    return "env", id == "catapult" and "Their catapults" or "Their blasts", "icon-catapult"
  end
  return "env", "Other", nil
end

local meter
local METER_W, METER_ROW, METER_ROWS = 212, 13, 16
local function MeterRow(parent, i)
  local r = CreateFrame("Frame", nil, parent)
  r:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -(22 + (i - 1) * METER_ROW))
  r:SetSize(METER_W - 12, METER_ROW)
  r.bar = r:CreateTexture(nil, "BACKGROUND", nil, 1)
  r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -1); r.bar:SetHeight(METER_ROW - 2)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 12); r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 1, 0)
  r.name = NewText(r, "small"); r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 20, -2)
  r.pct = NewText(r, "small"); r.pct:SetWrap(30, "RIGHT"); r.pct:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -2)
  r.val = NewText(r, "small"); r.val:SetWrap(40, "RIGHT"); r.val:SetPoint("TOPRIGHT", r, "TOPRIGHT", -30, -2)
  Hover(r, function(self)
    local R = S.run
    local m = self.src and R and R.meter and R.meter[self.src]
    if not m then return end
    local all = 0
    for _, o in pairs(R.meter) do all = all + o.total end
    local _, name = MeterSource(R, self.src)
    local body = ("Damage this run ~<%s~> (%d%% of all)\nThe last 10 s ~<%s a second~>\nHits ~<%d~>, crits ~<%d~> (%d%%)\nBiggest hit ~<%s~>"):format(
      ShortNum(m.total), all > 0 and floor(m.total / all * 100 + 0.5) or 0, ShortNum(S.MeterDPS(R, m)),
      m.hits, m.crits, m.hits > 0 and floor(m.crits / m.hits * 100 + 0.5) or 0, ShortNum(m.max))
    return name, nil, body
  end)
  r:Hide()
  return r
end

-- the meter is a drop-down: a small "Damage" header (click it, or M) opens the breakdown under it
local ToggleMeter
local METER_SHUT_W = 118
local function MeterArrow(open)
  -- a small triangle: down when shut (it opens downward), up when open
  for k, t in ipairs(meter.arrow) do
    local w = open and (1 + 2 * (k - 1)) or (7 - 2 * (k - 1))
    t:SetSize(w, 1)
    t:ClearAllPoints(); t:SetPoint("TOP", meter.head, "TOPRIGHT", -9, -(8 + k))
  end
end
local function LayoutMeter()
  local open = meter.open
  meter.title:SetText(open and "Damage a second" or "Damage")
  for _, r in ipairs(meter.rows) do if not open then r:Hide() end end
  if open then meter.foot:Show() else meter.foot:Hide(); meter.empty:Hide() end
  local w = open and METER_W or METER_SHUT_W
  meter:SetWidth(w); meter.head:SetWidth(w)
  meter:ClearAllPoints(); meter:SetPoint("TOPLEFT", meter.stage, "TOPLEFT", SW - w - 4, -32)
  if not open then meter:SetHeight(20) end
  MeterArrow(open)
end

local function BuildMeter(stage)
  meter = CreateFrame("Frame", nil, stage)
  meter.stage = stage
  meter:SetSize(METER_SHUT_W, 20)
  meter:SetFrameLevel(stage:GetFrameLevel() + 11)
  meter.bg = meter:CreateTexture(nil, "BACKGROUND")
  meter.bg:SetAllPoints(); meter.bg:SetColorTexture(0, 0, 0, 0.6)
  meter.edge = meter:CreateTexture(nil, "BORDER")
  meter.edge:SetPoint("TOPLEFT", meter, "TOPLEFT", 0, 0); meter.edge:SetPoint("TOPRIGHT", meter, "TOPRIGHT", 0, 0)
  meter.edge:SetHeight(1); meter.edge:SetColorTexture(0.97, 0.89, 0.13, 0.6)
  meter.head = CreateFrame("Button", nil, meter)
  meter.head:SetPoint("TOPLEFT", meter, "TOPLEFT", 0, 0); meter.head:SetSize(METER_SHUT_W, 20)
  meter.head:SetScript("OnClick", function() ns.PlayUI("click"); ToggleMeter() end)
  meter.title = NewText(meter.head, "game"); meter.title:SetPoint("TOPLEFT", meter.head, "TOPLEFT", 6, -4)
  meter.title:SetColors(METER_GOLD)
  meter.total = NewText(meter.head, "game"); meter.total:SetWrap(60, "RIGHT"); meter.total:SetPoint("TOPRIGHT", meter.head, "TOPRIGHT", -18, -4)
  meter.total:SetColors(METER_WHITE)
  meter.arrow = {}
  for k = 1, 4 do
    local t = meter.head:CreateTexture(nil, "OVERLAY"); t:SetColorTexture(0.97, 0.89, 0.13, 1)
    meter.arrow[k] = t
  end
  Hover(meter.head, function()
    return "Damage meter (M)", nil, meter.open and "Click to close it." or "Click to see your damage a second by source: weapons, spells, your hero, items and talents."
  end)
  meter.rows = {}
  for i = 1, METER_ROWS do meter.rows[i] = MeterRow(meter, i) end
  meter.foot = NewText(meter, "small"); meter.foot:SetColors(METER_DIM)
  meter.empty = NewText(meter, "small"); meter.empty:SetColors(METER_DIM)
  meter.empty:SetPoint("TOPLEFT", meter, "TOPLEFT", 6, -24); meter.empty:SetText("No damage yet.")
  meter.open = DB().survMeterOpen and true or false
  LayoutMeter()
end

local meterAcc = 1
local function DrawMeter(R, dt, force)
  if not meter or not meter:IsShown() then return end
  meterAcc = meterAcc + (dt or 0)
  if meterAcc < 0.5 and not force then return end
  meterAcc = 0
  if not meter.open then
    -- shut: just the total
    local all = 0
    for _, m in pairs(R.meter or {}) do if m.total > 0 then all = all + S.MeterDPS(R, m) end end
    meter.total:SetText(ShortNum(all))
    return
  end
  local M = R.meter or {}
  -- group the sources by section, busiest first; the section line carries its own total
  local cats, all, allDps, crits, hits = {}, 0, 0, 0, 0
  for src, m in pairs(M) do
    if m.total > 0 then
      local cat, name, icon = MeterSource(R, src)
      local dps = S.MeterDPS(R, m)
      cats[cat] = cats[cat] or {total = 0, dps = 0, list = {}}
      local c = cats[cat]
      c.total, c.dps = c.total + m.total, c.dps + dps
      c.list[#c.list + 1] = {src = src, name = name, icon = icon, total = m.total, dps = dps}
      all, allDps, crits, hits = all + m.total, allDps + dps, crits + m.crits, hits + m.hits
    end
  end
  local lines = {}
  for _, def in ipairs(METER_CATS) do
    local c = cats[def.key]
    if c then
      table.sort(c.list, function(a, b) if a.dps ~= b.dps then return a.dps > b.dps end return a.total > b.total end)
      lines[#lines + 1] = {head = true, name = def.name, dps = c.dps, total = c.total, color = def.color}
      for _, e in ipairs(c.list) do e.color = def.color; lines[#lines + 1] = e end
    end
  end
  -- too many lines: the smallest sources go first (a section line stays while it has any)
  while #lines > METER_ROWS do
    local worst, wi
    for i, l in ipairs(lines) do if not l.head and (not worst or l.total < worst.total) then worst, wi = l, i end end
    if not wi then break end
    table.remove(lines, wi)
    for i = #lines, 1, -1 do
      if lines[i].head and (not lines[i + 1] or lines[i + 1].head) then table.remove(lines, i) end
    end
  end
  local top = 0
  for _, l in ipairs(lines) do if not l.head and l.dps > top then top = l.dps end end
  meter.total:SetText(ShortNum(allDps))
  local sp = IconSprite()
  for i = 1, METER_ROWS do
    local r, l = meter.rows[i], lines[i]
    if l then
      r.src = not l.head and l.src or nil
      r.name:SetColors(l.head and METER_GOLD or METER_WHITE)
      r.val:SetColors(l.head and METER_GOLD or METER_WHITE)
      r.pct:SetColors(l.head and METER_GOLD or METER_DIM)
      if l.head then
        r.icon:Hide()
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 1, -2)
        r.bar:SetWidth(1); r.bar:SetColorTexture(0, 0, 0, 0)
      else
        if sp and l.icon and IconIdx(l.icon) then SetFrame(r.icon, sp, IconIdx(l.icon), false); r.icon:Show() else r.icon:Hide() end
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 20, -2)
        local c = l.color
        r.bar:SetColorTexture(c[1], c[2], c[3], 0.45)
        r.bar:SetWidth(max(1, (METER_W - 12) * (top > 0 and l.dps / top or 0)))
      end
      r.name:SetWrap(l.head and 124 or 108)
      r.name:SetText(l.name)
      r.val:SetText(ShortNum(l.dps))
      r.pct:SetText(all > 0 and (floor(l.total / all * 100 + 0.5) .. "%") or "")
      r:Show()
    else
      r.src = nil
      r:Hide()
    end
  end
  local n = #lines
  if n == 0 then meter.empty:Show() else meter.empty:Hide() end
  meter.foot:Show()
  local h = 24 + max(1, n) * METER_ROW + 16
  meter.foot:SetPoint("TOPLEFT", meter, "TOPLEFT", 6, -(h - 13))
  meter.foot:SetText(n == 0 and "" or ("Total %s, crits %d%%"):format(ShortNum(all), hits > 0 and floor(crits / hits * 100 + 0.5) or 0))
  meter:SetHeight(h)
end

ToggleMeter = function()
  meter.open = not meter.open
  DB().survMeterOpen = meter.open or nil
  LayoutMeter()
  if S.run then DrawMeter(S.run, 0, true) end
end

local function BuildLevelUp(stage)
  lv = CreateFrame("Frame", nil, stage)
  lv:SetAllPoints(stage)
  lv:SetFrameLevel(stage:GetFrameLevel() + 30)
  lv:EnableMouse(true)
  local shade = lv:CreateTexture(nil, "BACKGROUND", nil, -8)
  shade:SetAllPoints(); shade:SetColorTexture(0, 0, 0, 0.45)
  lv.panel = StonePanel(lv, 40, 64, 560, 318, true)
  lv.title = NewText(lv.panel, "large"); lv.title:SetWrap(560, "CENTER"); lv.title:SetPoint("TOPLEFT", lv.panel, "TOPLEFT", 0, -12)
  lv.title:SetColors({0.97, 0.89, 0.13}); lv.title:SetText("Level Up!")
  lv.subtitle = NewText(lv.panel, "game"); lv.subtitle:SetWrap(560, "CENTER"); lv.subtitle:SetPoint("TOPLEFT", lv.panel, "TOPLEFT", 0, -32)
  lv.subtitle:SetColors({0.8, 0.8, 0.8}); lv.subtitle:SetText("Choose one")
  lv.cards = {}
  for i = 1, 3 do
    local c = CreateFrame("Button", nil, lv.panel)
    c:SetPoint("TOPLEFT", lv.panel, "TOPLEFT", 18 + (i - 1) * 178, -54)
    c:SetSize(164, 220)
    c.bg = StonePanel(c, 0, 0, 164, 220, true, 0.7)
    c.bg:Trim(false)
    c.slot = IconSlot(c.bg, 59, 14)
    c.slot:Show()
    SlotBorder(c.slot)
    c.name = NewText(c.bg, "large"); c.name:SetWrap(152, "CENTER"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -60)
    c.lvl = NewText(c.bg, "game"); c.lvl:SetWrap(152, "CENTER"); c.lvl:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -80)
    c.pips = {}
    for p = 1, 8 do
      local fr = Line(c.bg, 26 + (p - 1) * 14, 98, 10, 7, 0, 0, 0, "ARTWORK")
      local in_ = Line(c.bg, 27 + (p - 1) * 14, 99, 8, 5, 0.16, 0.16, 0.16, "ARTWORK", 1)
      c.pips[p] = {fr, in_}
    end
    c.desc = NewText(c.bg, "game"); c.desc:SetWrap(140, "LEFT"); c.desc:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 12, -116)
    -- build themes: the card's school (top right) and a note (the set it completes, or the gear that powers it)
    c.school = NewText(c.bg, "small"); c.school:SetWrap(152, "RIGHT"); c.school:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -6)
    c.note = NewText(c.bg, "small"); c.note:SetWrap(140, "LEFT"); c.note:SetColors({0.47, 1, 0.47})
    c.key = NewText(c.bg, "game"); c.key:SetWrap(152, "CENTER"); c.key:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -180)
    c.key:SetColors({0.97, 0.89, 0.13}); c.key:SetText("[" .. i .. "]")
    c:SetScript("OnEnter", function(self) self.bg:Trim(true) end)
    c:SetScript("OnLeave", function(self) self.bg:Trim(false) end)
    c:SetScript("OnClick", function() ns.SURV.Pick(i) end)
    c.fn = function() ns.SURV.Pick(i) end
    lv.cards[i] = c
  end
  -- talents: reroll the whole offer, or banish one choice for the rest of the run
  lv.reroll = WButton(lv.panel, "thin-small", "~!Reroll", function() if S.run and S.Reroll(S.run) then ns.PlayUI("click") end end, "R")
  lv.reroll:SetPoint("TOPLEFT", lv.panel, "TOPLEFT", 240, -288)
  lv.banish = {}
  for i = 1, 3 do
    local b = WButton(lv.cards[i].bg, "verythin", "Banish", function() if S.run and S.Banish(S.run, i) then ns.PlayUI("click") end end)
    b:SetPoint("TOPLEFT", lv.cards[i].bg, "TOPLEFT", 42, -198)
    lv.banish[i] = b
  end
  lv:Hide()
end

---------------------------------------------------------------------------
-- the camp between rounds: supplies, your finds, one boon, the next field
---------------------------------------------------------------------------
local function CampBox(parent, x, y, w, h, onClick)
  local c = CreateFrame("Button", nil, parent)
  c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  c:SetSize(w, h)
  c.bg = StonePanel(c, 0, 0, w, h, true, 0.7)
  c.bg:Trim(false)
  c.name = NewText(c.bg, "game"); c.name:SetWrap(w - 16, "LEFT"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -6)
  c.name:SetColors({0.97, 0.89, 0.13})
  c.desc = NewText(c.bg, "small"); c.desc:SetWrap(w - 16, "LEFT"); c.desc:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -24)
  c.mark = NewText(c.bg, "small"); c.mark:SetWrap(w - 16, "RIGHT"); c.mark:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -8)
  c.mark:SetColors({0.7, 0.8, 1})
  c:SetScript("OnEnter", function(self) self.bg:Trim(true) end)
  c:SetScript("OnLeave", function(self) self.bg:Trim(self.chosen or false) end)
  c:SetScript("OnClick", function() onClick() end)
  c.fn = onClick
  return c
end

local function BuildCamp(stage)
  camp = CreateFrame("Frame", nil, stage)
  camp:SetAllPoints(stage)
  camp:SetFrameLevel(stage:GetFrameLevel() + 35)
  camp:EnableMouse(true)
  local shade = camp:CreateTexture(nil, "BACKGROUND", nil, -8)
  shade:SetAllPoints(); shade:SetColorTexture(0, 0, 0, 0.55)
  camp.panel = StonePanel(camp, 10, 16, 620, 448, true)
  local P_ = camp.panel
  camp.title = NewText(P_, "large"); camp.title:SetWrap(620, "CENTER"); camp.title:SetPoint("TOPLEFT", P_, "TOPLEFT", 0, -12)
  camp.title:SetColors({0.97, 0.89, 0.13})
  camp.sub = NewText(P_, "game"); camp.sub:SetWrap(620, "CENTER"); camp.sub:SetPoint("TOPLEFT", P_, "TOPLEFT", 0, -34)
  -- left: supplies and finds
  local h1 = Label(P_, "game", 16, 58, "Supplies"); h1:SetColors({0.97, 0.89, 0.13})
  camp.shop = {}
  for i = 1, 3 do
    local y = 76 + (i - 1) * 50
    local row = {y = y}
    row.slot = IconSlot(P_, 16, y); row.slot:Show(); SlotBorder(row.slot)
    Hover(row.slot, function() return ItemTip(row.item) end)
    row.name = NewText(P_, "game"); row.name:SetWrap(150, "LEFT"); row.name:SetPoint("TOPLEFT", P_, "TOPLEFT", 68, -(y + 2))
    row.info = NewText(P_, "small"); row.info:SetWrap(150, "LEFT"); row.info:SetPoint("TOPLEFT", P_, "TOPLEFT", 68, -(y + 22))
    row.buy = WButton(P_, "verythin", "~!Buy", function() if S.run and S.CampBuy(S.run, i) then ns.PlayUI("click"); camp.dirty = true end end)
    row.buy:SetPoint("TOPLEFT", P_, "TOPLEFT", 222, -(y + 10))
    camp.shop[i] = row
  end
  camp.reroll = WButton(P_, "thin-medium", "Restock", function() if S.run and S.CampReroll(S.run) then ns.PlayUI("click"); camp.dirty = true end end)
  camp.reroll:SetPoint("TOPLEFT", P_, "TOPLEFT", 16, -230)
  local h2 = Label(P_, "game", 16, 262, "Your finds"); h2:SetColors({0.97, 0.89, 0.13})
  camp.finds = {}
  for i = 1, 3 do
    local y = 282 + (i - 1) * 46
    local row = {}
    row.slot = IconSlot(P_, 16, y); row.slot:Show(); SlotBorder(row.slot)
    Hover(row.slot, function() return ItemTip(row.item) end)
    row.name = NewText(P_, "game"); row.name:SetWrap(150, "LEFT"); row.name:SetPoint("TOPLEFT", P_, "TOPLEFT", 68, -(y + 4))
    row.equip = WButton(P_, "verythin", "~!Wear", function()
      if S.run and row.index and S.CampEquip(S.run, row.index) then ns.PlayUI("click"); camp.dirty = true end
    end)
    row.equip:SetPoint("TOPLEFT", P_, "TOPLEFT", 222, -(y + 12))
    camp.finds[i] = row
  end
  camp.findsNone = Label(P_, "small", 16, 284, "Nothing found yet. Elites drop chests.")
  -- right: the boon, the next field, march on
  local h3 = Label(P_, "game", 318, 58, "A boon (choose one)"); h3:SetColors({0.97, 0.89, 0.13})
  camp.boons = {}
  for i = 1, 3 do
    camp.boons[i] = CampBox(P_, 318, 76 + (i - 1) * 48, 286, 44, function()
      if S.run and S.CampBoon(S.run, i) then ns.PlayUI("click"); camp.dirty = true end
    end)
  end
  local h4 = Label(P_, "game", 318, 226, "The next field"); h4:SetColors({0.97, 0.89, 0.13})
  camp.arenas = {}
  for i = 1, 2 do
    camp.arenas[i] = CampBox(P_, 318, 244 + (i - 1) * 48, 286, 44, function() camp.arena = i; ns.PlayUI("click"); camp.dirty = true end)
  end
  camp.go = WButton(P_, "medium", "~!March On", function()
    if S.run and S.CampLeave(S.run, camp.arena or 1) then ns.PlayUI("click"); camp:Hide() end
  end, "M")
  camp.go:SetPoint("TOPLEFT", P_, "TOPLEFT", 380, -350)
  camp.hint = Label(P_, "small", 461, 384, "", "CENTER")
  camp:Hide()
end

local function FillCamp(R)
  local C = R.camp
  if not C then return end
  local I = S.ITEMS
  camp.title:SetText(("Camp  ·  Round %d of %d cleared"):format(R.round, S.ROUNDS))
  camp.sub:SetText(("Gold  ~<%d~>"):format(R.gold or 0))
  for i, row in ipairs(camp.shop) do
    local it = C.shop[i]
    row.item = it
    if it then
      local name, _, color = I.Describe(it)
      SetSlot(row.slot, I.BASES[it.k].icon); row.slot:SetBorder(it.r > 1 and color or nil)
      row.name:SetColors(color); row.name:SetText(name)
      row.info:SetPoint("TOPLEFT", camp.panel, "TOPLEFT", 68, -(row.y + 4 + row.name:Height()))
      local price = S.CampPrice(it)
      row.info:SetText(("Item level %d,  %d gold"):format(it.il or 10, price))
      row.buy:Show(); row.buy:SetDisabled((R.gold or 0) < price)
      row.slot:Show(); row.name:Show(); row.info:Show()
    else
      row.slot:Hide(); row.name:Hide(); row.info:Hide(); row.buy:Hide()
    end
  end
  camp.reroll:SetLabel(("Restock (%d)"):format(C.rerollCost))
  camp.reroll:SetDisabled((R.gold or 0) < C.rerollCost)
  -- the newest finds first
  local list = {}
  for i = #R.found, 1, -1 do list[#list + 1] = i end
  for k, row in ipairs(camp.finds) do
    local idx = list[k]
    local it = idx and R.found[idx]
    row.item, row.index = it, idx
    if it then
      local name, _, color = I.Describe(it)
      SetSlot(row.slot, I.BASES[it.k].icon); row.slot:SetBorder(it.r > 1 and color or nil)
      row.name:SetColors(color); row.name:SetText(name)
      local worn = S.CampWorn(R, it)
      row.equip:SetLabel(worn and "Worn" or "~!Wear"); row.equip:SetDisabled(worn)
      row.slot:Show(); row.name:Show(); row.equip:Show()
    else
      row.slot:Hide(); row.name:Hide(); row.equip:Hide()
    end
  end
  if #R.found == 0 then camp.findsNone:Show() else camp.findsNone:Hide() end
  local taken = R.campBoon == R.round
  for i, c in ipairs(camp.boons) do
    local B = S.BOONS[C.boons[i]]
    if B then
      c.name:SetText(B.name); c.desc:SetText(B.desc); c:Show()
      c.chosen = taken and R.boons and R.boons[#R.boons] == C.boons[i]
      c.bg:Trim(c.chosen or false)
      c:SetAlpha((taken and not c.chosen) and 0.5 or 1)
    else c:Hide() end
  end
  camp.arena = camp.arena or 1
  for i, c in ipairs(camp.arenas) do
    local A = S.ARENAS[C.arenas[i]]
    if A then
      -- (a secret waits there)
      c.name:SetText(A.name); c.desc:SetText(A.desc); c:Show()
      if c.mark then c.mark:SetText(C.secret == i and "Something stirs here..." or "") end
      c.chosen = camp.arena == i
      c.bg:Trim(c.chosen)
    else c:Hide() end
  end
  camp.go:SetDisabled(not taken)
  camp.hint:SetText(taken and "" or "Choose a boon first")
end

local function Overlay(stage, w, h, levelUp)
  local o = CreateFrame("Frame", nil, stage)
  o:SetAllPoints(stage)
  o:SetFrameLevel(stage:GetFrameLevel() + 40)
  o:EnableMouse(true)
  local shade = o:CreateTexture(nil, "BACKGROUND", nil, -8)
  shade:SetAllPoints(); shade:SetColorTexture(0, 0, 0, 0.5)
  o.panel = StonePanel(o, floor((SW - w) / 2), floor((SH - h) / 2), w, h, true)
  o.title = NewText(o.panel, "large"); o.title:SetWrap(w, "CENTER"); o.title:SetPoint("TOPLEFT", o.panel, "TOPLEFT", 0, -14)
  o.title:SetColors({0.97, 0.89, 0.13})
  o:Hide()
  return o
end

local function BuildScreens()
  -- the arena
  scr = Screen(menu, nil)
  screens.surv = scr
  scr:SetBackground(nil)
  field = CreateFrame("Frame", nil, scr.stage)
  field:SetAllPoints(scr.stage)
  field:SetClipsChildren(true)
  ground = CreateFrame("Frame", nil, field)
  ground:SetSize(SW + 64, SH + 64)
  ground:SetPoint("TOPLEFT", field, "TOPLEFT", 0, 0)
  ground.tiles = {}
  for j = 0, 15 do
    for i = 0, 20 do
      local t = ground:CreateTexture(nil, "BACKGROUND")
      t:SetSize(32, 32); t:SetPoint("TOPLEFT", ground, "TOPLEFT", i * 32, -j * 32)
      ground.tiles[#ground.tiles + 1] = t
    end
  end
  -- actors sit on their own frame above the ground (a child frame's textures cover its parent's)
  ground:SetFrameLevel(field:GetFrameLevel() + 1)
  local actors = CreateFrame("Frame", nil, field)
  actors:SetAllPoints(field)
  actors:SetFrameLevel(field:GetFrameLevel() + 2)
  field.actors = actors
  field.warn = NewPool(actors, "BORDER", -4)
  field.pick = NewPool(actors, "BORDER")
  field.ghost = NewPool(actors, "ARTWORK", 5)
  field.units = NewPool(actors, "ARTWORK")
  field.masks = NewPool(actors, "ARTWORK")
  field.fx = NewPool(actors, "OVERLAY")
  field.swing = NewPool(actors, "OVERLAY", -3)   -- melee sweeps and shockwaves, under the missiles
  field.bars = NewPool(actors, "OVERLAY", 2)     -- bar backings
  field.barsFg = NewPool(actors, "OVERLAY", 4)   -- bar fills, always above their backing
  field.crit = NewPool(actors, "OVERLAY", 6)     -- crit bursts, over everything else on the field
  -- crit numbers sit on their own frame, above the units and the bursts
  local numLayer = CreateFrame("Frame", nil, field)
  numLayer:SetAllPoints(field)
  numLayer:SetFrameLevel(field:GetFrameLevel() + 3)
  field.nums = {}
  for i = 1, 12 do
    local t = NewText(numLayer, "game", "OVERLAY")
    t:SetColors(CRITGOLD)
    t:Hide()
    field.nums[i] = t
  end
  BuildHUD(scr.stage)
  BuildMeter(scr.stage)
  BuildLevelUp(scr.stage)
  BuildTip(scr.stage)
  pause = Overlay(scr.stage, 340, 330)
  pause.title:SetText("Paused")
  -- the hero's stats as they stand
  pause.stats = {}
  for i = 1, 10 do
    local col, row = (i - 1) % 2, floor((i - 1) / 2)
    pause.stats[i] = {Label(pause.panel, "small", 18 + col * 160, 196 + row * 16, ""), Label(pause.panel, "small", 86 + col * 160, 196 + row * 16, "")}
    pause.stats[i][2]:SetColors({0.97, 0.89, 0.13})
  end
  pause.sliders = {}
  local fx, mus = ns.VolumeOptions()
  for i, o in ipairs({fx, mus}) do
    Label(pause.panel, "game", 20, 50 + (i - 1) * 28, i == 1 and "Effects" or "Music")
    pause.sliders[i] = ns.Slider(pause.panel, 96, 48 + (i - 1) * 28, o.slider.get, o.slider.set)
  end
  pause.resume = WButton(pause.panel, "medium", "~!Resume", function() ns.SURV.TogglePause(false) end, "R")
  pause.resume:SetPoint("TOPLEFT", pause.panel, "TOPLEFT", 88, -112)
  pause.char = WButton(pause.panel, "medium", "~!Character", function() ns.SURV.ShowCharacter(true, true) end, "C")
  pause.char:SetPoint("TOPLEFT", pause.panel, "TOPLEFT", 88, -152)
  pause.abandon = WButton(pause.panel, "medium", "~!Abandon Run", function() ns.SURV.Abandon() end, "A")
  pause.abandon:SetPoint("TOPLEFT", pause.panel, "TOPLEFT", 88, -288)
  -- the Character screen: stats, equipped items, and the school sets (what counts, what each tier does)
  charO = Overlay(scr.stage, 620, 440)
  charO.title:SetText("Character")
  local CP = charO.panel
  local h = Label(CP, "game", 18, 46, "Stats"); h:SetColors({0.97, 0.89, 0.13})
  charO.stats = {}
  for i = 1, 20 do
    charO.stats[i] = {Label(CP, "small", 18, 64 + (i - 1) * 15, ""), Label(CP, "small", 112, 64 + (i - 1) * 15, "")}
    charO.stats[i][2]:SetColors({0.97, 0.89, 0.13})
  end
  h = Label(CP, "game", 218, 46, "Equipped"); h:SetColors({0.97, 0.89, 0.13})
  charO.items = {}
  for i = 1, 6 do
    local b = IconSlot(CP, 218 + ((i - 1) % 2) * 54, 64 + floor((i - 1) / 2) * 50)
    SlotBorder(b)
    Hover(b, function() return b.item and ItemTip(b.item) end)
    charO.items[i] = b
  end
  h = Label(CP, "game", 340, 46, "School sets"); h:SetColors({0.97, 0.89, 0.13})
  charO.hint = NewText(CP, "small"); charO.hint:SetWrap(264, "LEFT"); charO.hint:SetPoint("TOPLEFT", CP, "TOPLEFT", 340, -62)
  charO.hint:SetText("Hold 2 of a school (skills or its passive) for its first bonus, 3 for its second.")
  charO.none = NewText(CP, "small"); charO.none:SetWrap(264, "LEFT")
  charO.none:SetText("No set bonus yet. Hold 2 of one school (its skills or its passive) to start one.")
  charO.sets = {}
  for i = 1, 7 do
    local b = {}
    b.head = NewText(CP, "game"); b.head:SetWrap(264, "LEFT")
    b.from = NewText(CP, "small"); b.from:SetWrap(264, "LEFT")
    b.t1 = NewText(CP, "small"); b.t1:SetWrap(264, "LEFT")
    b.t2 = NewText(CP, "small"); b.t2:SetWrap(264, "LEFT")
    charO.sets[i] = b
  end
  charO.back = WButton(CP, "medium", "~!Back", function() ns.SURV.ShowCharacter(false) end, "B")
  charO.back:SetPoint("TOPLEFT", CP, "TOPLEFT", 236, -396)
  BuildCamp(scr.stage)
  -- an entrance: the screen darkens, someone walks in, speaks, and their name stamps in
  reveal = CreateFrame("Frame", nil, scr.stage)
  reveal:SetAllPoints(scr.stage)
  reveal:SetFrameLevel(scr.stage:GetFrameLevel() + 50)
  reveal:EnableMouse(true)
  reveal.shade = reveal:CreateTexture(nil, "BACKGROUND", nil, -8)
  reveal.shade:SetAllPoints(); reveal.shade:SetColorTexture(0, 0, 0, 0)
  reveal.unit = reveal:CreateTexture(nil, "ARTWORK", nil, 1)
  reveal.mask = reveal:CreateTexture(nil, "ARTWORK", nil, 2)
  reveal.portrait = reveal:CreateTexture(nil, "ARTWORK", nil, 1)
  reveal.name = NewText(reveal, "large"); reveal.name:SetWrap(SW, "CENTER"); reveal.name:SetPoint("TOPLEFT", reveal, "TOPLEFT", 0, -floor(SH * 0.58))
  reveal.name:SetColors({0.97, 0.89, 0.13})
  reveal.title = NewText(reveal, "game"); reveal.title:SetWrap(SW, "CENTER"); reveal.title:SetPoint("TOPLEFT", reveal, "TOPLEFT", 0, -floor(SH * 0.58) - 30)
  reveal.joined = NewText(reveal, "game"); reveal.joined:SetWrap(SW, "CENTER"); reveal.joined:SetPoint("TOPLEFT", reveal, "TOPLEFT", 0, -floor(SH * 0.58) - 64)
  reveal.joined:SetColors({0.47, 1, 0.47})
  reveal:SetScript("OnMouseDown", function() if reveal.finish then reveal.finish() end end)
  reveal:Hide()
  -- the results: a row of three numbers, one line for tier and gold, one for news, the items, the unlocks
  ended = Overlay(scr.stage, 440, 340)
  ended.stats = {}
  for i = 1, 3 do
    local x = 74 + (i - 1) * 146
    local v = Label(ended.panel, "large", x, 48, "", "CENTER"); v:SetColors({0.97, 0.89, 0.13})
    local c = Label(ended.panel, "small", x, 72, "", "CENTER")
    ended.stats[i] = {v, c}
  end
  ended.tierLine = NewText(ended.panel, "game"); ended.tierLine:SetWrap(420, "CENTER")
  ended.tierLine:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 10, -98)
  ended.news = NewText(ended.panel, "game"); ended.news:SetWrap(420, "CENTER")
  ended.news:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 10, -118)
  ended.news:SetColors({0.47, 1, 0.47})
  ended.itemsHead = NewText(ended.panel, "small"); ended.itemsHead:SetWrap(420, "CENTER")
  ended.itemsHead:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 10, -146)
  ended.body = ended.tierLine
  ended.found = {}
  for i = 1, 8 do
    local b = IconSlot(ended.panel, 32 + (i - 1) * 48 + 2, 162)
    SlotBorder(b)
    b.cross = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.cross:SetAllPoints(); b.cross:SetColorTexture(0, 0, 0, 0.6)
    Hover(b, function(self) return ItemTip(self.item) end)
    ended.found[i] = b
  end
  ended.more = Label(ended.panel, "small", 220, 204, "", "CENTER")
  ended.unlocks = NewText(ended.panel, "game"); ended.unlocks:SetWrap(420, "CENTER")
  ended.unlocks:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 10, -226)
  ended.unlocks:SetColors({0.97, 0.89, 0.13})
  ended.again = WButton(ended.panel, "medium", "~!Play Again", function() ns.SURV.Start(S.run and S.run.heroKind or "footman") end, "P")
  ended.again:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 46, -290)
  ended.town = WButton(ended.panel, "medium", "Back to ~!Town", function() ns.SURV.Leave() end, "T")
  ended.town:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", 230, -290)
  ended.menu = ended.town
  -- click to move; hold the button and the hero follows the cursor
  field:EnableMouse(true)
  field:SetScript("OnMouseDown", function(_, button)
    held.mouse = button or "LeftButton"
    ns.SURV.MouseMove(true)
  end)
  field:SetScript("OnMouseUp", function() held.mouse = nil end)
  scr:SetScript("OnHide", function()
    wipe(held)
    if not (screens.town and screens.town:IsShown()) then ns.uiRaceOverride = nil end
  end)
  function scr:Tick(dt) ns.SURV.Frame(dt) end

  -- hero pick
  pick = Screen(menu, "ui/Menu_background_without_title")
  screens.survPick = pick
  pick.title = Label(pick.stage, "large", 320, 34, "Survivors", "CENTER")
  pick.subtitle = NewText(pick.stage, "game"); pick.subtitle:SetWrap(520, "CENTER")
  pick.subtitle:SetPoint("TOPLEFT", pick.stage, "TOPLEFT", 60, -58)
  pick.subtitle:SetText("Survive fifteen minutes of ever larger waves. Click (or hold) to move, or use\nWASD or the arrow keys. Space dashes. Watch for red circles. Esc pauses.")
  pick.choice = "footman"
  pick.cards = {}
  for i, id in ipairs({"footman", "grunt"}) do
    local H = S.HEROES[id]
    local c = CreateFrame("Button", nil, pick.stage)
    c:SetPoint("TOPLEFT", pick.stage, "TOPLEFT", 110 + (i - 1) * 230, -92)
    c:SetSize(190, 250)
    c.bg = StonePanel(c, 0, 0, 190, 250, true, 0.75)
    c.unit = c.bg:CreateTexture(nil, "ARTWORK")
    c.mask = c.bg:CreateTexture(nil, "ARTWORK", nil, 1)
    for _, t in ipairs({c.unit, c.mask}) do t:SetSize(144, 144); t:SetPoint("TOP", c.bg, "TOPLEFT", 95, -10) end
    c.name = NewText(c.bg, "large"); c.name:SetWrap(190, "CENTER"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 0, -160)
    c.name:SetColors({0.97, 0.89, 0.13}); c.name:SetText(H.name)
    c.skill = NewText(c.bg, "game"); c.skill:SetWrap(170, "CENTER"); c.skill:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 10, -184)
    c.skill:SetText("Starts with ~<" .. S.SKILLS[H.skill].name .. "~>\n" .. (H.race == "human" and "Fights the Horde" or "Fights the Alliance"))
    c:SetScript("OnClick", function() pick.choice = id; pick:Refresh() end)
    c.fn = function() pick.choice = id; pick:Refresh() end
    c.id = id
    pick.cards[id] = c
  end
  pick.footman, pick.grunt = pick.cards.footman, pick.cards.grunt
  pick.go = WButton(pick.stage, "large", "~!Start", function() ns.SURV.Start(pick.choice) end, "S")
  pick.go:SetPoint("TOPLEFT", pick.stage, "TOPLEFT", 208, -362)
  pick.back = WButton(pick.stage, "large", "~!Back", function() ns.ShowScreen("main") end, "B")
  pick.back:SetPoint("TOPLEFT", pick.stage, "TOPLEFT", 208, -398)
  function pick:Refresh()
    self:SetBackground("ui/Menu_background_without_title")
    for id, c in pairs(self.cards) do
      c.bg:Trim(id == self.choice)
      c.bg.dim = id == self.choice and 1 or 0.6
      c.bg:Skin()
      local H = S.HEROES[id]
      local sp = Sprite(R.units[H.unit].file)
      if sp then
        SetFrame(c.unit, sp, 4, false, c.mask)
        local col = ns.COLORS[H.race == "human" and 1 or 0]
        c.mask:SetVertexColor(col[1], col[2], col[3])
      else
        c.unit:SetColorTexture(0.3, 0.3, 0.3, 1); c.mask:Hide()
      end
    end
  end
end

---------------------------------------------------------------------------
-- drawing a frame
---------------------------------------------------------------------------
local camX, camY, tileKey = 0, 0, nil
function ns.SurvRetile() tileKey = nil end
local function DrawGround()
  local bx, by = floor(camX / 32), floor(camY / 32)
  ground:ClearAllPoints()
  ground:SetPoint("TOPLEFT", field, "TOPLEFT", -(camX - bx * 32), (camY - by * 32))
  local R = S.run
  local A = R and R.arena and S.ARENAS and S.ARENAS[R.arena]
  local key = bx * 1000 + by + (A and A.key or 0)
  if key == tileKey then return end
  tileKey = key
  local tint = A and A.tint or {1, 1, 1}
  local G = GROUND[A and A.ground or "summer"] or GROUND.summer
  if not assets.tilesets[G[1]] then G = GROUND.summer end
  local ts = assets.tilesets[G[1]]
  local GR, DB = G[2], G[3]
  local n = 0
  for j = 0, 15 do
    for i = 0, 20 do
      n = n + 1
      local t = ground.tiles[n]
      local tx, ty = bx + i, by + j
      local h = (tx * 92821 + ty * 68917 + tx * ty * 31) % 1009
      local g = (h % 23 == 0) and DB[floor(h / 23) % #DB + 1] or GR[floor(h / 7) % #GR + 1]
      if ts then
        local tp, l, r, tt, b = ns.TileUV(ts, g)
        if t.path ~= tp then t:SetTexture(tp, nil, nil, ns.TEXF); t.path = tp end
        t:SetTexCoord(l, r, tt, b)
        t:SetVertexColor(tint[1], tint[2], tint[3])
      else
        t:SetColorTexture(0.12, 0.3 + (h % 3) * 0.02, 0.1, 1)
      end
    end
  end
end

-- the swing part of an attack animation: up to the frame that strikes (WC2 attacks end in a long
-- pause on the standing frame, which would freeze a walking hero)
local swingLen = {}
local function SwingLen(seq)
  local v = swingLen[seq]
  if v then return v end
  local t = 0
  for _, f in ipairs(seq) do
    t = t + max(1, f[2] or 0)
    if f[3] == 1 then break end
  end
  v = t * CYCLE
  swingLen[seq] = v
  return v
end

local drawn = 0
local alpha = 1   -- how far we are between the last two simulation steps (smooth movement at any frame rate)
local function IX(e) local o = e.ox or e.x; return o + (e.x - o) * alpha end
local function IY(e) local o = e.oy or e.y; return o + (e.y - o) * alpha end
-- a hero drawn from one converted pose: it bobs as it walks, faces left or right, lunges and
-- flashes on a swing, and sinks away when it falls - in whole-pixel steps, like the rest
local function DrawPose(e, art, px, py, top)
  local t, m = Use(field.units), Use(field.masks)
  drawn = drawn + 1
  local sp = art.stand
  local d = (e.atkT and e.atkDir) or e.dir or 4
  SetFrame(t, sp, 0, d > 4 and d < 8)
  if t.w ~= sp.fw then t:SetSize(sp.fw, sp.fh); t.w = sp.fw end
  m:Hide()
  local ox, oy, alpha = 0, 0, e.alpha or 1
  if e.dead then
    local k = math.min(1, (e.animT or 0) / 0.8)
    oy, alpha = floor(6 * k), alpha * (1 - k)
  else
    if e.moving then oy = (floor((e.animT or 0) / 0.25) % 2 == 0) and -2 or 0; ox = (d > 4 and d < 8) and -1 or 1 end
    if e.atkT and e.atkT < 0.15 then ox = ox + ((d > 4 and d < 8) and -3 or 3) end
  end
  Place(t, px + ox, py + oy); Place(m, px, py)
  local sub = top and 6 or max(-7, min(5, floor(py / SH * 13) - 7))
  if t.sub ~= sub then t:SetDrawLayer("ARTWORK", sub); t.sub = sub end
  local flash = (e.atkT and e.atkT < 0.1) or e.flash
  if flash then t:SetVertexColor(1.6, 1.6, 1.6) else t:SetVertexColor(1, 1, 1) end
  t.fl = nil
  t:SetAlpha(alpha)
end

local function DrawEnt(e, color, top)
  local px, py = IX(e) * 32 - camX, IY(e) * 32 - camY
  if px < -48 or py < -48 or px > SW + 48 or py > SH + 48 then return end
  local art = e.k and e.k.secret and TidesAloftData and TidesAloftData.secretArt and TidesAloftData.secretArt[e.kind]
  local sheet = art and art.sheet
  if art and art.stand and not sheet then return DrawPose(e, art, px, py, top) end
  local sp = sheet or Sprite(e.u.file)   -- (a sheet of your own frames, laid out like the stand-in's)
  local t, m = Use(field.units), Use(field.masks)
  drawn = drawn + 1
  if sp then
    local a = R.anims[e.u.anim or ""]
    local base = 0
    local d = e.dir or 4
    if e.dead then base = (a and a.Death) and SeqFrame(a.Death, e.animT, false) or 0
    elseif e.atkT and a and a.Attack and (not e.moving or e.atkT < SwingLen(a.Attack)) then
      -- every attack shows its swing, even mid-stride; a walker goes straight back to walking after it
      base = SeqFrame(a.Attack, e.atkT, false)
      if e.atkDir then d = e.atkDir end
    elseif e.moving and a and a.Move then base = SeqFrame(a.Move, e.animT, true) end
    e.shownFrame = base
    local mirror = false
    local col = d
    if d > 4 then col, mirror = 8 - d, true end
    SetFrame(t, sp, base + (sp.cols == 5 and col or 0), sp.cols == 5 and mirror, m)
    local scale = e.size or (e.elite and 1.3 or 1)   -- elites stand a head taller, bosses more
    local w = sp.fw * scale
    if t.w ~= w then t:SetSize(w, sp.fh * scale); m:SetSize(w, sp.fh * scale); t.w = w end
  else
    t:SetColorTexture(0.6, 0.6, 0.6, 1); t:SetSize(20, 20); t.w, t.path = nil, nil; m:Hide()
  end
  if sheet then m:Hide() end
  Place(t, px, py); Place(m, px, py)
  local sub = top and 6 or max(-7, min(5, floor(py / SH * 13) - 7))
  if t.sub ~= sub then t:SetDrawLayer("ARTWORK", sub); m:SetDrawLayer("ARTWORK", sub + 1); t.sub = sub end
  if m.vc ~= color then m:SetVertexColor(color[1], color[2], color[3]); m.vc = color end
  t:SetAlpha(e.alpha or 1)
  local fl = (e.critT and not e.dead) and "c" or (e.flash and "f" or (e.frozen and "i" or (e.marked and "m" or (e.elite and "e" or (e.k and e.k.tint and not sheet and "t" or (e.tint and "p" or ""))))))
  if t.fl ~= fl or fl == "p" then
    if fl == "i" then t:SetVertexColor(0.55, 0.85, 1)   -- frozen solid
    elseif fl == "m" then t:SetVertexColor(0.8, 0.6, 1)   -- marked
    elseif fl == "t" then t:SetVertexColor(e.k.tint[1], e.k.tint[2], e.k.tint[3])
    elseif fl == "p" then t:SetVertexColor(e.tint[1], e.tint[2], e.tint[3])
    elseif fl == "c" then t:SetVertexColor(1, 0.95, 0.35)   -- a crit lights the foe up gold
    elseif fl == "f" then t:SetVertexColor(1, 0.45, 0.45)
    elseif fl == "e" then t:SetVertexColor(1, 0.82, 0.3)   -- elites shine gold
    else t:SetVertexColor(1, 1, 1) end
    t.fl = fl
  end
end

local function DrawMissile(name, x, y, dx, dy, t)
  local def = R.missiles[name or ""]
  local sp = Sprite(def and def.file)
  local px, py = x * 32 - camX, y * 32 - camY
  if px < -40 or py < -40 or px > SW + 40 or py > SH + 40 then return end
  local tex = Use(field.fx)
  if not sp then tex:SetColorTexture(0.95, 0.8, 0.4, 1); tex:SetSize(6, 6); tex.w, tex.path = nil, nil; Place(tex, px, py); return end
  local frames = def.frames or sp.count
  local dirs = def.dirs or 1
  local steps = dirs > 1 and max(1, floor(frames / 5)) or frames
  local step = floor((t or 0) / ((def.sleep or 1) * 2 / 30))
  if def.cls == "missile-class-cycle-once" then step = step < steps and step or max(0, 2 * steps - 1 - step)
  else step = step % max(1, steps) end
  local f, mirror = step, false
  if dirs > 1 then
    local d = (floor(((math.atan2(dy, dx) + math.pi / 2) / (math.pi / 4)) + 0.5)) % 8
    local col = d
    if d > 4 then col, mirror = 8 - d, true end
    f = step * 5 + col
  end
  SetFrame(tex, sp, f, mirror)
  if tex.w ~= sp.fw then tex:SetSize(sp.fw, sp.fh); tex.w = sp.fw end
  Place(tex, px, py)
end

local function Bar(px, py, w, frac, r, g, b)
  local bg = Use(field.bars)
  bg:SetColorTexture(0, 0, 0, 0.8); bg:SetSize(w + 2, 5)
  bg:ClearAllPoints(); bg:SetPoint("TOPLEFT", field, "TOPLEFT", floor(px - w / 2 - 1), -floor(py)); bg.px = nil
  local fg = Use(field.barsFg)
  fg:SetColorTexture(r, g, b, 1); fg:SetSize(max(1, w * frac), 3)
  fg:ClearAllPoints(); fg:SetPoint("TOPLEFT", field, "TOPLEFT", floor(px - w / 2), -floor(py) - 1); fg.px = nil
end

-- what an event or a kit leaves on the ground: WC2 sprites, tinted, never labelled
local PIECE = {
  anvil = {unit = "unit-runestone", size = 0.6, tint = {0.55, 0.5, 0.45}},
  grave = {unit = "unit-runestone", size = 0.45, tint = {0.75, 0.75, 0.8}},
  cart  = {unit = "unit-pig-farm", size = 0.5, tint = {0.6, 0.75, 0.45}},
  shard = {missile = "missile-rune", tint = {1, 0.6, 0.3}},
  shield = {missile = "missile-rune", tint = {0.85, 0.85, 0.9}},
}
local TOTEM_TINT = {fire = {1, 0.55, 0.35}, frost = {0.6, 0.85, 1}, earth = {0.75, 0.6, 0.4}, air = {0.9, 0.95, 1}}
local props = {}
local function Prop(i, unit, x, y, size, tint, alpha)
  local p = props[i]
  if not p then p = {dir = 4, animT = 0}; props[i] = p end
  p.u, p.x, p.y, p.ox, p.oy, p.size, p.tint, p.alpha = R.units[unit], x, y, x, y, size, tint, alpha
  p.moving = nil
  return p
end
local function Pool(x, y, r, c, a)
  local px, py = x * 32 - camX, y * 32 - camY
  local size = r * 64
  if px < -size or py < -size or px > SW + size or py > SH + size then return end
  local pool = Use(field.warn)
  if pool.path ~= TELEGRAPH then pool:SetTexture(TELEGRAPH, nil, nil, "LINEAR"); pool.path = TELEGRAPH end
  pool:SetTexCoord(0.5, 1, 0, 1)
  pool:SetVertexColor(c[1], c[2], c[3]); pool:SetAlpha(a)
  pool:SetSize(size, size)
  Place(pool, px, py)
end
local function DrawProps(R, heroC)
  local n = 0
  for _, c in ipairs(R.ice or {}) do Pool(c.x + 0.5, c.y + 0.5, 0.6, {0.7, 0.9, 1}, 0.3) end
  local ev = R.event
  if ev and ev.pieces then
    local fade = ev.fade and math.max(0, ev.fade) or 1
    for _, pc in ipairs(ev.pieces) do
      local def = PIECE[pc.kind]
      if pc.kind == "anchor" then
        Pool(pc.x, pc.y, pc.r, {0.25, 0.45, 0.9}, 0.28 * fade)
        DrawMissile("missile-rune", pc.x, pc.y, 0, 1, R.t)
      elseif pc.kind == "echo" then
        n = n + 1
        local h = R.hero
        local p = Prop(n, R.H.unit, pc.x, pc.y, 1, {0.6, 0.65, 1}, 0.45 * fade)
        p.dir, p.moving, p.animT = (8 - (h.dir or 4)) % 8, h.moving, h.animT
        DrawEnt(p, heroC)
      elseif pc.kind == "moon" then
        Pool(pc.x, pc.y, 0.7, pc.done and {1, 1, 0.8} or {0.75, 0.8, 1}, (pc.done and 0.5 or 0.25) * fade)
      elseif def and def.unit then
        n = n + 1
        DrawEnt(Prop(n, def.unit, pc.x, pc.y, def.size, def.tint, fade), heroC)
      elseif def and def.missile and not pc.placed then
        DrawMissile(def.missile, pc.x, pc.y, 0, 1, R.t)
      end
    end
  end
  -- the Second War roster's pieces on the ground
  for _, tr in ipairs(R.traps or {}) do Pool(tr.x, tr.y, 0.4, {0.55, 0.5, 0.42}, 0.6); DrawMissile("missile-catapult-rock", tr.x, tr.y, 0, 1, 0) end
  if R.pit then Pool(R.pit.x, R.pit.y, R.pit.r, {0.08, 0.06, 0.04}, 0.75) end
  for _, k in ipairs(R.rocks or {}) do
    n = n + 1
    DrawEnt(Prop(n, "unit-runestone", k.x, k.y, 0.55, {0.55, 0.5, 0.45}, 1), heroC)
  end
  if R.ward then Pool(R.ward.x, R.ward.y, R.ward.r, {1, 0.85, 0.4}, 0.22) end
  if R.mshieldMax and (R.mshield or 0) > 0 then Pool(R.hero.x, R.hero.y, 0.8, {0.45, 0.6, 1}, 0.25 * R.mshield / R.mshieldMax) end
  for _, C in ipairs(R.chains or {}) do
    local prev = R.hero
    for _, e in ipairs(C.foes) do
      if not e.dead then
        local dx, dy = e.x - prev.x, e.y - prev.y
        local d = math.sqrt(dx * dx + dy * dy)
        for k = 1, math.floor(d) do DrawMissile("missile-touch-of-death", prev.x + dx * k / d, prev.y + dy * k / d, dx, dy, R.t + k) end
        prev = e
      end
    end
  end
  if R.shadesT then
    local h = R.hero
    for k = 0, 2 do
      local a = R.t * 0.8 + k * 2 * math.pi / 3
      n = n + 1
      local p = Prop(n, R.H.unit, h.x + math.cos(a) * 2, h.y + math.sin(a) * 2, 1, {0.55, 0.4, 0.9}, 0.5)
      p.dir, p.moving, p.animT = h.dir, h.moving, h.animT
      DrawEnt(p, heroC)
    end
  end
  if S.KitDecor then
    S.KitDecor(R, function(kind, a, b, c, d, e, f, g)
      if kind == "pool" then Pool(a, b, c, d, e)
      elseif kind == "unit" then
        n = n + 1
        DrawEnt(Prop(n, a, b, c, d, e, f), heroC)
      end
    end)
  end
  local T = R.totems
  if T and #T > 0 then
    local tint = TOTEM_TINT[R.element or "fire"]
    for i = 1, #T do
      for j = i + 1, #T do
        local a, b = T[i], T[j]
        local dx, dy = b.x - a.x, b.y - a.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d <= 8 then
          for k = 1, math.floor(d) do DrawMissile("missile-lightning", a.x + dx * k / d, a.y + dy * k / d, dx, dy, R.t + k) end
        end
      end
      n = n + 1
      DrawEnt(Prop(n, "unit-runestone", T[i].x, T[i].y, 0.4, tint, 1), heroC)
    end
  end
end

local function DrawWorld(R)
  local h = R.hero
  alpha = max(0, min(1, (R.acc or 0) / S.STEP))
  if R.paused or R.over then alpha = 1 end
  camX = max(0, min(S.ARENA * 32 - SW, IX(h) * 32 - SW / 2))
  camY = max(0, min(S.ARENA * 32 - SH, IY(h) * 32 - SH / 2 + 12))
  DrawGround()
  drawn = 0
  local heroC = ns.COLORS[R.H.race == "human" and 1 or 0]
  local foeC = ns.COLORS[R.H.race == "human" and 0 or 1]
  DrawProps(R, heroC)
  for i = 1, #R.corpses do DrawEnt(R.corpses[i], foeC) end
  for i = 1, #R.ents do DrawEnt(R.ents[i], foeC) end
  for i = 1, #(R.allies or {}) do DrawEnt(R.allies[i], heroC) end
  -- dash afterimages
  local sp = Sprite(h.u.file)
  for i = 1, #R.trail do
    local g = R.trail[i]
    local t = Use(field.ghost)
    if sp then
      local a = ns.R.anims[h.u.anim or ""]
      local base = (a and a.Move) and SeqFrame(a.Move, h.animT, true) or 0
      local col, mirror = g.dir, false
      if g.dir > 4 then col, mirror = 8 - g.dir, true end
      SetFrame(t, sp, base + col, mirror)
      if t.w ~= sp.fw then t:SetSize(sp.fw, sp.fh); t.w = sp.fw end
    end
    t:SetVertexColor(0.5, 0.75, 1)
    t:SetAlpha(max(0, 0.45 * (1 - g.age / 0.3)))
    Place(t, g.x * 32 - camX, g.y * 32 - camY)
  end
  Finish(field.ghost)
  h.alpha = R.veiled and 0.45 or nil
  DrawEnt(h, heroC, true)
  Finish(field.units); Finish(field.masks)
  -- cursed ground (Champion and up): a purple pool that fades in, then drains while stood in
  local Z = R.zones or {}
  for i = 1, #Z do
    local z = Z[i]
    local px, py = z.x * 32 - camX, z.y * 32 - camY
    local size = z.r * 64
    if px > -size and py > -size and px < SW + size and py < SH + size then
      local pool = Use(field.warn)
      if pool.path ~= TELEGRAPH then pool:SetTexture(TELEGRAPH, nil, nil, "LINEAR"); pool.path = TELEGRAPH end
      pool:SetTexCoord(0.5, 1, 0, 1)
      pool:SetVertexColor(0.55, 0.15, 0.75)
      local fade = min(1, z.t / 1.5) * min(1, (z.life - z.t) / 1)
      pool:SetAlpha(0.45 * fade)
      pool:SetSize(size, size)
      Place(pool, px, py)
    end
  end
  -- marked blasts: an outline at full size and a fill that grows until it goes off
  for i = 1, #R.dangers do
    local d = R.dangers[i]
    local px, py = d.x * 32 - camX, d.y * 32 - camY
    local size = d.r * 64
    if px > -size and py > -size and px < SW + size and py < SH + size then
      local f = d.t / d.delay
      local ring, fill = Use(field.warn), Use(field.warn)
      if ring.path ~= TELEGRAPH then ring:SetTexture(TELEGRAPH, nil, nil, "LINEAR"); ring.path = TELEGRAPH end
      if fill.path ~= TELEGRAPH then fill:SetTexture(TELEGRAPH, nil, nil, "LINEAR"); fill.path = TELEGRAPH end
      ring:SetTexCoord(0, 0.5, 0, 1); fill:SetTexCoord(0.5, 1, 0, 1)
      local pulse = f > 0.75 and (0.75 + 0.25 * sin(R.t * 40)) or 0.85
      if d.heroDmg > 0 then
        ring:SetVertexColor(1, 0.2, 0.1); fill:SetVertexColor(1, 0.25 + 0.3 * (1 - f), 0.05)
      else   -- yours (runes, demolition charges): blue, safe to stand in
        ring:SetVertexColor(0.3, 0.6, 1); fill:SetVertexColor(0.25, 0.5, 1)
      end
      ring:SetAlpha(pulse); fill:SetAlpha(0.25 + 0.3 * f)
      ring:SetSize(size, size); fill:SetSize(max(1, size * f), max(1, size * f))
      Place(ring, px, py); Place(fill, px, py)
    end
  end
  Finish(field.warn)
  -- pickups bob gently
  local P = R.pickups
  local now = R.t
  for i = 1, #P do
    local p = P[i]
    local px, py = p.x * 32 - camX, p.y * 32 - camY
    if px > -20 and py > -20 and px < SW + 20 and py < SH + 20 then
      local t = Use(field.pick)
      local cell = p.kind == "gold" and 0 or (p.kind == "magnet" and 4 or (p.kind == "chest" and 5 or (p.value >= 10 and 3 or (p.value >= 3 and 2 or 1))))
      if t.cell ~= cell then
        if t.path ~= PICKUPS then t:SetTexture(PICKUPS, nil, nil, ns.TEXF); t.path = PICKUPS end
        t:SetTexCoord(cell * 0.125, (cell + 1) * 0.125, 0, 1); t:SetSize(32, 32); t.cell = cell
      end
      local red = p.kind == "blood"   -- Kilrogg's blood: a red orb
      if t.red ~= red then t.red = red; if red then t:SetVertexColor(1, 0.25, 0.2) else t:SetVertexColor(1, 1, 1) end end
      Place(t, px, py + ((cell == 0 or cell == 5) and 0 or sin(now * 4 + i) * (cell == 4 and 3 or 2)))
    end
  end
  Finish(field.pick)
  for i = 1, #R.shots do
    local s = R.shots[i]
    DrawMissile(s.missile, IX(s), IY(s), s.vx, s.vy, s.age)
  end
  for i = 1, #R.fx do
    local f = R.fx[i]
    if f.kind == "boom" then DrawMissile(f.missile, f.x, f.y, 0, 1, f.t)
    elseif f.kind == "swing" or f.kind == "wave" or f.kind == "omen" then
      if f.kind == "omen" then f.r, f.color = 3, {0.85, 1, 0.85} end
      -- the shape of a melee hit: a crescent (or the lance) turned toward the swing, or a growing ring
      local k = min(1, f.t / f.life)
      local cell = (f.kind == "wave" or f.kind == "omen") and 5 or (f.cell or 1)
      local t = Use(field.swing)
      local path = SWING .. cell
      if t.path ~= path then t:SetTexture(path, nil, nil, "LINEAR"); t.path = path end
      local size, alpha
      if f.kind == "wave" or f.kind == "omen" then size, alpha = 64 * f.r * (0.35 + 0.65 * k), 1 - k
      else size, alpha = 64 * f.r * (0.92 + 0.08 * k), k < 0.3 and 1 or (1 - k) / 0.7 end
      t:SetSize(size, size)
      if t.SetRotation then t:SetRotation(-(f.ang or 0)) end
      local c = f.color or {1, 1, 1}
      t:SetVertexColor(c[1], c[2], c[3]); t:SetAlpha(0.85 * alpha)
      Place(t, f.x * 32 - camX, f.y * 32 - camY)
    elseif f.kind == "crit" and f.t < 0.3 then
      -- the crit's impact: a gold star snaps out over the foe and shrinks away, a ring spreads under it
      local q = f.t / 0.3
      local px, py = f.x * 32 - camX, f.y * 32 - camY + 13
      local b = Use(field.crit)
      if b.path ~= CRITTEX then b:SetTexture(CRITTEX, nil, nil, "LINEAR"); b.path = CRITTEX end
      local size = (f.big and 60 or 42) * (q < 0.2 and (0.5 + 2.5 * q) or (1 - 0.55 * (q - 0.2) / 0.8))
      b:SetSize(size, size)
      b:SetVertexColor(1, 0.86, 0.3); b:SetAlpha(1 - 0.6 * q)
      if b.SetRotation then b:SetRotation((f.n % 8) * 0.1) end
      Place(b, px, py)
      local r = Use(field.swing)
      local path = SWING .. 5
      if r.path ~= path then r:SetTexture(path, nil, nil, "LINEAR"); r.path = path end
      local rs = (f.big and 80 or 56) * (0.3 + 0.7 * q)
      r:SetSize(rs, rs)
      if r.SetRotation then r:SetRotation(0) end
      r:SetVertexColor(1, 0.8, 0.25); r:SetAlpha(0.9 * (1 - q))
      Place(r, px, py)
    end
  end
  Finish(field.swing)
  Finish(field.crit)
  -- crit numbers rise from the foe, gold; a blow that took half a foe's health or more gets a bigger "!"
  local ni, nums = 0, field.nums
  local placed, rects = {}, {}
  for i = 1, #R.fx do
    local f = R.fx[i]
    -- crits that land together on one spot (a sweep through a packed crowd) show one number, not a pile
    local crowded = false
    if f.kind == "crit" then
      for _, o in ipairs(placed) do
        if math.abs(o.t - f.t) < 0.06 and (o.x - f.x) ^ 2 + (o.y - f.y) ^ 2 < 0.8 then crowded = true; break end
      end
      if not crowded then placed[#placed + 1] = f end
    end
    if f.kind == "crit" and not crowded and not f.noNum and ni < #nums then
      local t = nums[ni + 1]
      if t.fx ~= f then
        t.fx = f
        local font = f.big and "large" or "game"
        if t:GetFont() ~= font then t:SetFont(font) end
        t:SetText(ShortNum(f.n) .. (f.big and "!" or ""))
        -- a sweep that crits a packed crowd: stagger the numbers so they don't print over each other
        t.jx, t.jy = (((ni + 1) * 7 + f.n) % 5 - 2) * 7, ((ni + 1) % 3) * 6
      end
      local k = f.t / f.life
      local rise = (k < 0.12 and k / 0.12 * 14 or 14 + 12 * (k - 0.12) / 0.88)
      local w, h = t:Width(), t:Height()
      local x, y = f.x * 32 - camX - w / 2 + (t.jx or 0), f.y * 32 - camY - rise - (t.jy or 0)
      -- a number that would print over one already up is left out (its burst still shows)
      local clash = false
      for _, q in ipairs(rects) do
        if x < q[3] + 2 and x + w + 2 > q[1] and y < q[4] + 1 and y + h + 1 > q[2] then clash = true; break end
      end
      if clash then
        f.noNum, t.fx = true, nil
      else
        ni = ni + 1
        rects[#rects + 1] = {x, y, x + w, y + h}
        if t.nx ~= floor(x) or t.ny ~= floor(y) then
          t.nx, t.ny = floor(x), floor(y)
          t:SetPoint("TOPLEFT", field, "TOPLEFT", t.nx, -t.ny)
        end
        t.f:SetAlpha(k > 0.6 and (1 - k) / 0.4 or 1)
        t:Show()
      end
    end
  end
  for i = ni + 1, #nums do if nums[i].fx then nums[i].fx = nil; nums[i]:Hide() end end
  if R.moveTarget and R.moveTarget.mark and (GetTime and GetTime() or 0) - R.moveTarget.mark < 0.6 then
    DrawMissile("missile-green-cross", R.moveTarget.x, R.moveTarget.y, 0, 1, (GetTime and GetTime() or 0) - R.moveTarget.mark)
  end
  Finish(field.fx)
  Bar(IX(h) * 32 - camX, IY(h) * 32 - camY + 18, 32, max(0, h.hp / h.maxhp), 0.16, 0.8, 0.16)
  Finish(field.bars); Finish(field.barsFg)
end

-- the map spot under the cursor
local function CursorSpot()
  local cx, cy = GetCursorPosition()
  local s = field:GetEffectiveScale()
  local px, py = cx / s - (field:GetLeft() or 0), (field:GetTop() or 0) - cy / s
  return (px + camX) / 32, (py + camY) / 32
end

function S.MouseMove(click)
  local R = S.run
  if not R or R.over or R.paused then return end
  local x, y = CursorSpot()
  x, y = max(0.5, min(S.ARENA - 0.5, x)), max(0.5, min(S.ARENA - 0.5, y))
  local old = R.moveTarget
  R.moveTarget = {x = x, y = y, mark = click and (GetTime and GetTime() or 0) or (old and old.mark)}
end

local hudAcc = 1
local function DrawHUD(R, dt)
  local need = S.XPNEED(R.level)
  hud.xp:SetWidth(max(1, 470 * min(1, R.xp / need)))
  hudAcc = hudAcc + dt
  if hudAcc < 0.2 then return end
  hudAcc = 0
  local lvl = "Level " .. R.level
  if R.round then lvl = lvl .. "  ·  Round " .. R.round .. "/" .. S.ROUNDS end
  if (R.tier or 1) > 1 then lvl = lvl .. "  ·  " .. R.T.name end
  hud.lvltext:SetText(lvl)
  local boss = R.boss and not R.boss.dead and R.boss or (R.finalBoss and not R.finalBoss.dead and R.finalBoss) or nil
  if not boss then for _, e in ipairs(R.ents) do if e.boss and not e.dead then boss = e; break end end end
  if boss then
    hud.bossbar.fill:SetWidth(max(1, 384 * max(0, boss.hp) / boss.maxhp))
    local name = boss.B and boss.B.name or ((boss.boss == "final" and "Doom Lord " or "Warlord ") .. (boss.u and boss.u.name or ""))
    if boss.enraged then name = name .. "  ·  ENRAGED" end
    hud.bossbar.name:SetText(name)
    if boss.enraged then hud.bossbar.fill:SetColorTexture(1, 0.2, 0.05, 1) else hud.bossbar.fill:SetColorTexture(0.75, 0.1, 0.05, 1) end
    hud.bossbar:Show()
  else
    hud.bossbar:Hide()
  end
  if R.round and R.phase == "horde" then hud.clock:SetText(Clock(max(0, S.ROUND_HORDE - R.tRound)))
  elseif R.round and R.phase == "boss" then hud.clock:SetText(R.breather and Clock(R.breather) or "BOSS")
  elseif R.round then hud.clock:SetText("CAMP")
  else hud.clock:SetText(Clock(R.t)) end
  hud.gold:SetText(tostring(R.gold))
  hud.kills:SetText("Kills  ~<" .. R.kills .. "~>")
  if not hud.goldSet then
    hud.goldSet = PaintFrame(hud.goldIcon, "ui/gold,wood,oil,mana", 0) or hud.goldIcon:SetColorTexture(1, 0.85, 0, 1) or true
  end
  local i = 0
  local owned = {}
  for _, id in ipairs(S.SKILL_ORDER) do owned[#owned + 1] = id end
  for _, ev in ipairs(S.EVOLUTIONS or {}) do owned[#owned + 1] = ev.to end
  for _, id in ipairs(owned) do
    if R.skills[id] then
      i = i + 1
      SetSlot(hud.skills[i], S.SKILLS[id].icon); hud.skills[i].lvl:SetText(tostring(R.skills[id])); hud.skills[i].skillId = id
    end
  end
  for k = i + 1, 6 do SetSlot(hud.skills[k], nil); hud.skills[k].lvl:SetText(""); hud.skills[k].skillId = nil end
  if hud.schools and S.SCHOOL_ORDER then
    local n = 0
    for _, k in ipairs(S.SCHOOL_ORDER) do
      local held = S.ThemeCount(R, k)
      if held > 0 and n < #hud.schools then
        n = n + 1
        local t = hud.schools[n]
        local tier = S.ThemeTier(R, k)
        t:SetColors(tier > 0 and {0.97, 0.89, 0.13} or {0.75, 0.75, 0.75})
        t:SetText(("%s %d/3"):format(S.SCHOOLS[k].name, math.min(3, held))); t:Show()
      end
    end
    for k = n + 1, #hud.schools do hud.schools[k]:SetText(""); hud.schools[k]:Hide() end
  end
  i = 0
  for _, id in ipairs(S.PASSIVE_ORDER) do
    if R.passives[id] then
      i = i + 1
      local fr = hud.passives[i]
      local sp = IconSprite()
      if sp then SetFrame(fr.icon, sp, IconIdx(S.PASSIVES[id].icon) or 0, false) end
      fr.lvl:SetText(tostring(R.passives[id])); fr.passiveId = id
      fr:Show()
    end
  end
  for k = i + 1, 6 do hud.passives[k]:Hide() end
end

local function TalentButtons(R)
  local rr, bb = R.rerollsMax or 0, R.banishesMax or 0
  if rr > 0 then
    lv.reroll:Show()
    local off = (R.rerolls or 0) <= 0
    if lv.reroll.disabled ~= (off or nil) then lv.reroll:SetDisabled(off) end
    lv.reroll:SetLabel(("~!Reroll (%d)"):format(R.rerolls or 0))
  else lv.reroll:Hide() end
  for i, b in ipairs(lv.banish) do
    local ch = R.pending[1] and R.pending[1][i]
    if bb > 0 and ch then
      b:Show()
      local off = (R.banishes or 0) <= 0 or (ch.type ~= "skill" and ch.type ~= "passive")
      if b.disabled ~= (off or nil) then b:SetDisabled(off) end
    else b:Hide() end
  end
end

local function FillCards(R)
  TalentButtons(R)
  local offer = R.pending[1]
  if lv.offer == offer then return end
  lv.offer = offer
  for i, c in ipairs(lv.cards) do
    local ch = offer[i]
    if ch then
      local icon, name, lvl, desc, color, level, maxl = ChoiceInfo(R, ch)
      SetSlot(c.slot, icon)
      c.slot:SetBorder(color ~= RARE.up and color or nil)
      c.name:SetColors(color); c.name:SetFont("large"); c.name:SetText(name)
      if c.name:Height() > 20 then c.name:SetFont("game") end   -- a long name in the smaller font
      -- level, pips and text stack under the name, however many lines it took
      local y = 60 + c.name:Height() + 2
      c.lvl:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 6, -y)
      y = y + 18
      for p = 1, 8 do
        c.pips[p][1]:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 26 + (p - 1) * 14, -y)
        c.pips[p][2]:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 27 + (p - 1) * 14, -(y + 1))
      end
      y = y + 18
      c.desc:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 12, -y)
      c.lvl:SetColors(lvl == "NEW" and {0.97, 0.89, 0.13} or {0.8, 0.8, 0.8}); c.lvl:SetText(lvl)
      for p = 1, 8 do
        local fr, in_ = c.pips[p][1], c.pips[p][2]
        if p <= maxl then
          fr:Show(); in_:Show()
          if p < level then in_:SetColorTexture(0.97, 0.89, 0.13, 1)
          elseif p == level then in_:SetColorTexture(0.47, 1, 0.47, 1)
          else in_:SetColorTexture(0.16, 0.16, 0.16, 1) end
        else fr:Hide(); in_:Hide() end
      end
      -- the school and the note
      local school = (ch.type == "skill" or ch.type == "evolve") and S.SkillSchool and S.SkillSchool(ch.id)
        or (ch.type == "passive" and S.PASSIVES[ch.id] and S.PASSIVES[ch.id].school)
      local sc = school and S.SCHOOLS and S.SCHOOLS[school]
      c.school:SetText(sc and sc.name or ""); if sc then c.school:SetColors(sc.color) end
      local note = S.OfferNote and S.OfferNote(R, ch) or ""
      c.note:SetText(note)
      c.desc:SetFont("game"); c.desc:SetText(desc)
      local nh = note ~= "" and (c.note:Height() + 2) or 0
      if y + c.desc:Height() + nh > 178 then c.desc:SetFont("small") end   -- clear of the [1] key and Banish
      c.note:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 12, -(y + c.desc:Height() + 2))
      c.bottom = y + c.desc:Height() + nh
      c:Show()
    else
      c:Hide()
    end
  end
end

local ShowEnd
-- the entrance of a hero found this run: dark, silence, a walk in from the edge, a voice, the name
local function ShowReveal(run, id, after)
  local H = S.HEROES[id]
  local C = S.Codex and S.Codex() or {}
  local t, spoke, done = 0, false, false
  local art = TidesAloftData and TidesAloftData.secretArt and TidesAloftData.secretArt[id]
  local sp = (art and (art.sheet or art.stand)) or Sprite(R.units[H.unit].file)
  local single = art and art.stand and not art.sheet
  reveal.name:SetText(""); reveal.title:SetText(""); reveal.joined:SetText("")
  reveal.unit:Hide(); reveal.mask:Hide(); reveal.portrait:Hide()
  if ns.StopMusic then ns.StopMusic() end
  local function finish()
    if done then return end
    done = true
    reveal.finish = nil
    reveal:SetScript("OnUpdate", nil)
    reveal:Hide()
    after()
  end
  reveal.finish = finish
  local cx, cy = floor(SW / 2), floor(SH * 0.42)
  reveal:SetScript("OnUpdate", function(_, dt)
    t = t + dt
    reveal.shade:SetColorTexture(0, 0, 0, math.min(0.8, t * 1.6))
    if t < 0.5 or not sp then
      if t >= 8 then finish() end
      return
    end
    -- the walk in, from the right edge to the middle in 1.6 s, in whole-pixel steps
    local k = math.min(1, (t - 0.5) / 1.6)
    local x = floor(SW + 40 - (SW + 40 - cx) * k)
    local scale = 2
    local f = 0
    if not single and k < 1 then
      local a = R.anims[R.units[H.unit].anim or ""]
      f = (a and a.Move) and SeqFrame(a.Move, t, true) or 0
      f = f + (sp.cols == 5 and 2 or 0)   -- facing left: the west column, mirrored
    end
    local own = art and art.sheet
    SetFrame(reveal.unit, sp, f, not single and sp.cols == 5, (not single and not own) and reveal.mask or nil)
    if own then reveal.mask:Hide() end
    reveal.unit:SetSize(sp.fw * scale, sp.fh * scale); reveal.mask:SetSize(sp.fw * scale, sp.fh * scale)
    local bob = (k < 1 and floor(t * 8) % 2 == 0) and 2 or 0
    reveal.unit:ClearAllPoints(); reveal.unit:SetPoint("CENTER", reveal, "TOPLEFT", x, -(cy - bob))
    reveal.mask:ClearAllPoints(); reveal.mask:SetPoint("CENTER", reveal, "TOPLEFT", x, -(cy - bob))
    if H.tint and not single and not own then reveal.unit:SetVertexColor(H.tint[1], H.tint[2], H.tint[3]) else reveal.unit:SetVertexColor(1, 1, 1) end
    local col = ns.COLORS[H.race == "human" and 1 or 0]
    reveal.mask:SetVertexColor(col[1], col[2], col[3])
    reveal.unit:Show()
    if k >= 1 and not spoke then
      spoke = true
      local ok = false
      for _, voice in ipairs(ns.SecretVoices and ns.SecretVoices(id) or {}) do
        if ok or not PlaySoundFile then break end
        local fine, will = pcall(PlaySoundFile, voice, "Dialog")
        ok = fine and will ~= false
      end
      if not ok and ns.PlaySoundGroup then
        ns.PlaySoundGroup(H.race == "human" and "basic human voices ready" or "basic orc voices ready", false, 0.5, nil, 2)
      end
      reveal.name:SetText(H.name or ""); reveal.title:SetText(H.title or "")
      reveal.joined:SetText(C.ui and C.ui.joined or "")
      if art and art.portrait then
        SetFrame(reveal.portrait, art.portrait, 0, false)
        reveal.portrait:SetSize(art.portrait.fw * 2, art.portrait.fh * 2)
        reveal.portrait:ClearAllPoints(); reveal.portrait:SetPoint("CENTER", reveal, "TOPLEFT", cx - 120, -cy)
        reveal.portrait:Show()
      end
      reveal.spokeT = t
    end
    if spoke and t - reveal.spokeT >= 6 then finish() end
  end)
  reveal:Show()
end

ShowEnd = function(R)
  if ended:IsShown() or reveal:IsShown() then return end
  -- a hero found this run: kept first, then their entrance, then the results
  if R.secretSolved and not R.revealDone and S.HEROES[R.secretSolved] then
    if S.GrantSecret and S.Profile then S.GrantSecret(S.Profile(), R.secretSolved) end
    R.revealDone = true
    lv:Hide(); pause:Hide(); if charO then charO:Hide() end
    ShowReveal(R, R.secretSolved, function() ShowEnd(R) end)
    return
  end
  DB().survSave = nil
  if DB().lastMode == "surv" then DB().lastMode = nil end
  lv:Hide(); pause:Hide(); if charO then charO:Hide() end
  local win = R.over == "victory"
  -- bring the run home: all of it on a win, a quarter of the gold on a loss
  local rep = S.Bank and S.Profile and S.Bank(S.Profile(), R) or {won = win, goldFound = R.gold, goldKept = 0, items = {}, autoSold = 0}
  S.lastReport = rep
  local done = S.RecordRun and S.RecordRun(S.Profile(), R) or {}
  local names = {}
  for _, id in ipairs(done) do
    local c = S.ChallengeById(id)
    local _, name = ns.SURVUI.RewardInfo(c.unlock)
    names[#names + 1] = name
  end
  -- unlocks: up to three names, then a count
  local ul = ""
  if #names > 0 then
    local shownN = {}
    for k = 1, math.min(3, #names) do shownN[k] = names[k] end
    ul = "Unlocked: " .. table.concat(shownN, ", ") .. (#names > 3 and (" and %d more (see Heroes and Challenges)"):format(#names - 3) or "")
  end
  ended.unlocks:SetText(ul)
  if #names > 0 and ns.PlaySoundGroup then ns.PlaySoundGroup("basic human voices research complete", false, 0.5) end
  ended.title:SetText(win and "Victory!" or "Defeat")
  local rows = {{Clock(R.t), "time survived"}, {tostring(R.level), "level"}, {tostring(R.kills), "kills"}}
  for k, r in ipairs(rows) do ended.stats[k][1]:SetText(r[1]); ended.stats[k][2]:SetText(r[2]) end
  local nItems = #(R.found or {})
  local T = R.T or S.TIERS[1]
  local mul = (("%.2f"):format(rep.tierMul or 1)):gsub("0+$", ""):gsub("%.$", "")
  ended.tierLine:SetText(("%s   brought home ~<%d~> gold%s"):format(T.name, rep.goldKept,
    mul ~= "1" and ("  (x" .. mul .. ")") or ""))
  local news = {}
  if rep.firstWin then news[#news + 1] = ("First %s win!"):format(T.name) end
  if rep.tierUnlocked then news[#news + 1] = ("%s unlocked!"):format(S.TIERS[rep.tierUnlocked].name) end
  if (rep.autoSold or 0) > 0 then news[#news + 1] = ("Stash full: sold %d for %d gold"):format(rep.autoSold, rep.autoSoldGold) end
  ended.news:SetText(table.concat(news, "   "))
  local head
  if win and nItems == 0 then head = "No items this time: elites drop chests"
  elseif win then head = ("%d item%s found, all kept.  Hover for details."):format(nItems, nItems == 1 and "" or "s")
  elseif nItems > 0 then head = ("%d item%s found, lost with the run"):format(nItems, nItems == 1 and "" or "s")
  else head = "Win a run to keep the items you find" end
  ended.itemsHead:SetText(head)
  local shown = math.min(nItems, #ended.found)
  local x0 = floor((440 - shown * 48) / 2)
  for k, b in ipairs(ended.found) do
    local it = R.found and R.found[k]
    b.item = it
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", ended.panel, "TOPLEFT", x0 + (k - 1) * 48 + 1, -162)
    if it then
      SetSlot(b, S.ITEMS.BASES[it.k].icon)
      b:SetBorder(S.ITEMS.RARITY[it.r].color)
      if win then b.cross:Hide() else b.cross:Show() end
      b:Show()
    else
      b:Hide()
    end
  end
  ended.more:SetText(nItems > #ended.found and ("and " .. (nItems - #ended.found) .. " more") or "")
  ended:Show()
  if ns.StartMusic then ns.StartMusic({players = {}}, win and "Victory" or "Defeat") end
end

---------------------------------------------------------------------------
-- public
---------------------------------------------------------------------------
function S.Active() return scr and scr:IsShown() and S.run ~= nil end
function S.DrawnCount() return drawn end
function S.TexturesMade() return texMade end

function S.Frame(dt)
  local R = S.run
  if not R then return end
  local mx = ((held.D or held.RIGHT) and 1 or 0) - ((held.A or held.LEFT) and 1 or 0)
  local my = ((held.S or held.DOWN) and 1 or 0) - ((held.W or held.UP) and 1 or 0)
  R.move.x, R.move.y = mx, my
  -- music stops when the window closes; pick the playlist back up when it reopens
  if not R.over and ns.MusicPlaying and not ns.MusicPlaying() and not DB().noMusic and ns.StartPlaylist then
    ns.StartPlaylist(R.H.race)
  end
  local ab = S.ABILITIES and S.ABILITIES[R.H.ability]
  local cd = R.abilityCD or 0
  local nm = ab and (ab.short or ab.name) or ""
  local label = ab and (cd <= 0 and nm or ("%s %.0f"):format(nm, math.ceil(cd))) or ""
  if hud.dashReady ~= label then
    hud.dashReady = label
    hud.dash:SetColors(cd <= 0 and {0.97, 0.89, 0.13} or {0.55, 0.55, 0.55})
    hud.dash:SetText(label)
  end
  if held.mouse then
    if IsMouseButtonDown(held.mouse) then S.MouseMove(false) else held.mouse = nil end
  end
  S.Tick(R, dt)
  if hud.toastT then
    hud.toastT = hud.toastT - dt
    if hud.toastT <= 0 then hud.toastT = nil; hud.toast:Hide() end
  end
  DrawWorld(R)
  DrawHUD(R, dt)
  DrawMeter(R, dt)
  ns.SecretArrow(R)
  if R.over then camp:Hide(); ShowEnd(R)
  elseif R.pending[1] then FillCards(R); if not lv:IsShown() then lv:Show() end; camp:Hide()
  else
    if lv:IsShown() then lv:Hide(); lv.offer = nil end
    if R.phase == "camp" and R.camp then
      if not camp:IsShown() then camp.arena = 1; camp:Show(); hud.toast:Hide(); hud.toastT = nil end
      FillCamp(R)
    elseif camp:IsShown() then camp:Hide() end
  end
end

-- an announced secret off the screen: an arrow on the edge points the way
function ns.SecretArrow(R)
  local a = hud.secret
  if not a then
    a = CreateFrame("Frame", nil, hud); a:SetSize(24, 24); hud.secret = a
    a.gem = a:CreateTexture(nil, "OVERLAY"); a.gem:SetSize(12, 12); a.gem:SetPoint("CENTER")
    a.gem:SetColorTexture(0.7, 0.8, 1, 0.95); a.gem:SetRotation(math.pi / 4)
    a.tip = a:CreateTexture(nil, "OVERLAY"); a.tip:SetSize(6, 6)
    a.tip:SetColorTexture(1, 1, 1, 0.95); a.tip:SetRotation(math.pi / 4)
  end
  local ev = R.event
  local pc = ev and ev.announced and ev.pieces and not ev.fade and ev.pieces[1]
  if not pc or R.phase == "camp" then a:Hide(); a.at = nil; return end
  local px, py = pc.x * 32 - camX, pc.y * 32 - camY
  local m = 18
  if px > m and py > m and px < SW - m and py < SH - m then a:Hide(); a.at = nil; return end
  local cx, cy = SW / 2, SH / 2
  local dx, dy = px - cx, py - cy
  local k = math.min((SW / 2 - m) / math.max(math.abs(dx), 1e-6), (SH / 2 - m) / math.max(math.abs(dy), 1e-6))
  local x, y = cx + dx * k, cy + dy * k
  a:ClearAllPoints(); a:SetPoint("CENTER", hud, "TOPLEFT", floor(x + 0.5), -floor(y + 0.5))
  local d = math.sqrt(dx * dx + dy * dy)
  a.tip:ClearAllPoints(); a.tip:SetPoint("CENTER", a, "CENTER", dx / d * 9, -dy / d * 9)
  a:SetAlpha(0.65 + 0.35 * math.abs(math.sin((R.t or 0) * 4)))
  a:Show(); a.at = {x = x, y = y}
end

local SetupRunScreen
function S.Start(heroKind)
  local P = S.Profile and S.Profile()
  heroKind = heroKind or (P and P.hero) or "footman"
  if P then P.hero = heroKind end
  S.NewRun(heroKind, floor((GetTime and GetTime() or 0) * 1000) % 2147483647, P and S.EquippedList(P) or nil, P, P and P.tier or 1)
  DB().survSave = nil
  SetupRunScreen()
end

-- the hooks and the screen for the run in S.run (a new one, or one brought back)
SetupRunScreen = function()
  S.Sfx = function(name, loud) if ns.PlaySoundGroup then ns.PlaySoundGroup(name, false, 0.1, nil, loud and 2 or 1) end end
  S.OnKill = function(_, e)
    if ns.PlaySoundGroup then
      local snd = e.kind == "skeleton" and "skeleton-dead" or (e.u.race == 1 and "basic orc voices dead" or "basic human voices dead")
      if e.u.file and e.u.file:find("^orc") then snd = e.kind == "skeleton" and "skeleton-dead" or "basic orc voices dead" end
      ns.PlaySoundGroup(snd, false, 0.25)
    end
  end
  S.OnBarrage = function()
    hud.toast:SetColors({0.97, 0.89, 0.13}); hud.toast:SetText("Catapults!"); hud.toast:Show(); hud.toastT = 1.2
  end
  S.OnChest = function(_, it)
    local name, _, color = S.ITEMS.Describe(it)
    hud.toast:SetColors(color); hud.toast:SetText("Chest: " .. name); hud.toast:Show(); hud.toastT = 2
  end
  S.OnBoss = function(_, e)
    if e.roundBoss or e.boss == "round" then return end   -- (the round's boss has its own toast)
    hud.toast:SetColors({1, 0.35, 0.2})
    hud.toast:SetText(e.boss == "final" and "The final boss!" or "A warlord approaches!"); hud.toast:Show(); hud.toastT = 2
    if ns.PlaySoundGroup then ns.PlaySoundGroup("explosion", false, 0.2, nil, 2) end
  end
  S.OnRoundEvent = function(name, R)
    local text, color = nil, {1, 0.35, 0.2}
    if name == "boss" and R.boss then text = (R.boss.B and R.boss.B.name or "The boss") .. "!"
    elseif name == "breather" then text, color = "Catch your breath...", {0.47, 1, 0.47}
    elseif name == "round" then
      local A = R.arena and S.ARENAS[R.arena]
      text, color = "Round " .. R.round .. (A and ("  ·  " .. A.name) or ""), {0.97, 0.89, 0.13}
    elseif name == "won" then text, color = "Victory!", {0.97, 0.89, 0.13} end
    if text then hud.toast:SetColors(color); hud.toast:SetText(text); hud.toast:Show(); hud.toastT = 2 end
    if name == "boss" and ns.PlaySoundGroup then ns.PlaySoundGroup("explosion", false, 0.2, nil, 2) end
  end
  S.OnSecret = function(R_, ev, A)
    ev.announced = true
    hud.toast:SetColors({0.7, 0.8, 1}); hud.toast:SetText("Something stirs in " .. (A and A.name or "the field") .. "..."); hud.toast:Show(); hud.toastT = 3
    if ns.PlaySoundGroup then ns.PlaySoundGroup("omen", false, 0.3, nil, 2) end
  end
  S.OnVacuum = function()
    hud.toast:SetColors({0.97, 0.89, 0.13}); hud.toast:SetText("Magnet!"); hud.toast:Show(); hud.toastT = 1.5
  end
  S.OnLevel = function(R)
    if ns.PlaySoundGroup then ns.PlaySoundGroup(R.H.race == "orc" and "basic orc voices research complete" or "basic human voices research complete", false, 0.5) end
  end
  ns.uiRaceOverride = S.run.H.race
  ended:Hide(); pause:Hide(); lv:Hide(); lv.offer = nil; camp:Hide(); charO:Hide()
  hudAcc, tileKey, hud.dashReady = 1, nil, nil
  hud.top:Skin(); hud.bottom:Skin(); lv.panel:Skin(); pause.panel:Skin(); ended.panel:Skin(); camp.panel:Skin(); charO.panel:Skin()
  for _, c in ipairs(lv.cards) do c.bg:Skin() end
  for _, c in ipairs(camp.boons) do c.bg:Skin() end
  for _, c in ipairs(camp.arenas) do c.bg:Skin() end
  for _, b in ipairs({pause.resume, pause.char, pause.abandon, charO.back, ended.again, ended.menu}) do b:Skin() end
  ns.SURVUI.TipTo(scr.stage)
  ns.ShowScreen("surv")
  if ns.StartPlaylist then ns.StartPlaylist(S.run.H.race) end   -- the hero's side's battle music, shuffled
end

-- the window closing (a flight landing, Esc, logging out): pause the run and save its progress.
-- True when there was a run to keep.
function S.PutAway()
  local R = S.run
  if not R or R.over then return false end
  if pause and not pause:IsShown() then
    S.SetMenuPause(R, true)
    pause:Show()
  end
  DB().survSave = S.SaveRun(R)
  DB().lastMode = "surv"
  return true
end
function S.CanResume()
  return (S.run and not S.run.over) or DB().survSave ~= nil
end
-- back to the run, paused: the one still in memory if there is one, else the saved one (field cleared)
function S.Resume()
  local R = S.run
  if not (R and not R.over) then
    R = S.LoadRun(DB().survSave, S.Profile and S.Profile())
    if not R then DB().survSave = nil; return false end
    S.run = R
    SetupRunScreen()
  else
    ns.uiRaceOverride = R.H.race
    ns.ShowScreen("surv")
    if ns.StartPlaylist then ns.StartPlaylist(R.H.race) end
  end
  S.SetMenuPause(R, true)
  for _, sl in ipairs(pause.sliders) do sl:Refresh() end
  pause:Show()
  return true
end

function S.Pick(i)
  local R = S.run
  if not R or not R.pending[1] or R.over then return end
  ns.PlayUI("click")
  S.Choose(R, i)
end

-- the Character screen (from the pause menu, or C in play): opened from the menu, Back returns to it
function ns.FillCharacter(R)
  local rows = S.CharSheet and S.CharSheet(R) or S.RunSheet(R)
  for i, row in ipairs(charO.stats) do
    local r = rows[i]
    row[1]:SetText(r and r[1] or ""); row[2]:SetText(r and r[2] or "")
  end
  local I = S.ITEMS
  for i, b in ipairs(charO.items) do
    local it = (R.gearItems or {})[i]
    b.item = it
    if it and I.BASES[it.k] then
      SetSlot(b, I.BASES[it.k].icon); b:SetBorder(it.r > 1 and I.RARITY[it.r].color or nil); b:Show()
    else SetSlot(b, nil); b:SetBorder(nil); b.item = nil end
  end
  -- (a crowded screen goes compact: what counts joins the header line, smaller gaps)
  local function Lay(compact)
    local y, n = 92, 0
    for _, k in ipairs(S.SCHOOL_ORDER or {}) do
      local held = S.ThemeCount(R, k)
      if held > 0 then
        n = n + 1
        local b, sc, tier = charO.sets[n], S.SCHOOLS[k], S.ThemeTier(R, k)
        local T, from = S.SET_TEXT[k], table.concat(S.ThemeSources(R, k), ", ")
        local gap = compact and 0 or 1
        b.head:SetColors(sc.color)
        b.head:SetText(("%s %d/3"):format(sc.name, math.min(3, held)))
        b.head:SetPoint("TOPLEFT", charO.panel, "TOPLEFT", 340, -y); b.head:Show()
        if compact then
          b.from:SetText(from); b.from:SetWrap(264 - b.head:Width() - 8, "LEFT")
          b.from:SetPoint("TOPLEFT", charO.panel, "TOPLEFT", 340 + b.head:Width() + 8, -(y + 2)); b.from:Show()
          y = y + math.max(b.head:Height(), b.from:Height() + 2) + gap
        else
          y = y + b.head:Height() + gap
          b.from:SetWrap(256, "LEFT"); b.from:SetText("From: " .. from)
          b.from:SetPoint("TOPLEFT", charO.panel, "TOPLEFT", 348, -y); b.from:Show(); y = y + b.from:Height() + gap
        end
        b.t1:SetText(tier >= 1 and ("~<2: " .. T[1] .. "~>") or ("2: " .. T[1]))
        b.t1:SetPoint("TOPLEFT", charO.panel, "TOPLEFT", 348, -y); b.t1:Show(); y = y + b.t1:Height() + gap
        b.t2:SetText(tier >= 2 and ("~<3: " .. T[2] .. "~>") or ("3: " .. T[2]))
        b.t2:SetPoint("TOPLEFT", charO.panel, "TOPLEFT", 348, -y); b.t2:Show(); y = y + b.t2:Height() + (compact and 3 or 6)
        b.bottom = y
      end
    end
    return y, n
  end
  local y, n = Lay(false)
  if y > 390 then y, n = Lay(true) end
  for i = n + 1, #charO.sets do
    local b = charO.sets[i]
    for _, t in ipairs({b.head, b.from, b.t1, b.t2}) do t:SetText(""); t:Hide() end
    b.bottom = nil
  end
  -- (no set at all: how to start one)
  local any = false
  for _, k in ipairs(S.SCHOOL_ORDER or {}) do if S.ThemeTier(R, k) > 0 then any = true end end
  if any then charO.none:Hide() else
    charO.none:SetPoint("TOPLEFT", charO.panel, "TOPLEFT", 340, -y); charO.none:Show()
  end
end
function S.ShowCharacter(on, fromMenu)
  local R = S.run
  if not R or R.over then return end
  if on then
    charO.fromMenu = fromMenu or pause:IsShown()
    pause:Hide()
    S.SetMenuPause(R, true)
    ns.FillCharacter(R)
    charO:Show()
  else
    charO:Hide()
    if charO.fromMenu then S.TogglePause(true) else S.SetMenuPause(R, false) end
  end
end
function S.CharacterShown() return charO and charO:IsShown() end

function S.TogglePause(on)
  local R = S.run
  if not R or R.over then return end
  if on == nil then on = not pause:IsShown() end
  S.SetMenuPause(R, on)
  if on then
    for _, sl in ipairs(pause.sliders) do sl:Refresh() end
    if S.RunSheet then
      for i, row in ipairs(S.RunSheet(R)) do
        if pause.stats[i] then pause.stats[i][1]:SetText(row[1]); pause.stats[i][2]:SetText(row[2]) end
      end
    end
    pause:Show()
  else pause:Hide() end
end

function S.Abandon()
  local R = S.run
  if not R then return end
  S.SetMenuPause(R, false)
  pause:Hide()
  R.hero.hp = 0
  S.Tick(R, 0)
  ShowEnd(R)
end

function S.Leave()
  ns.uiRaceOverride = nil
  S.run = nil
  DB().survSave = nil
  ended:Hide()
  if ns.ShowTown then ns.ShowTown() else ns.ShowMenu() end
end

-- keys while the arena or the hero pick is up; true when used
local MOVE = {W = true, A = true, S = true, D = true, UP = true, DOWN = true, LEFT = true, RIGHT = true}
function S.Key(key, down)
  if down and ns.TownKey and ns.TownKey(key) then return true end
  if pick and pick:IsShown() then
    if not down then return false end
    if key == "ESCAPE" then ns.ShowScreen("main"); return true end
    if key == "LEFT" or key == "RIGHT" then pick.choice = pick.choice == "footman" and "grunt" or "footman"; pick:Refresh(); return true end
    if key == "ENTER" then pick.go.fn(); return true end
    for _, b in ipairs({pick.go, pick.back}) do if b.hotkey == key then b.fn(); return true end end
    return false
  end
  if not S.Active() then return false end
  local R = S.run
  if MOVE[key] then held[key] = down or nil; return true end
  if not down then return false end
  if ended:IsShown() then
    for _, b in ipairs({ended.again, ended.menu}) do if b.hotkey == key then b.fn(); return true end end
    if key == "ESCAPE" or key == "ENTER" then ended.menu.fn(); return true end
    return true
  end
  if key == "M" then ToggleMeter(); return true end
  -- the Character screen: C opens it (paused); C, Escape or Back closes it
  if charO and charO:IsShown() then
    if key == "ESCAPE" or key == "C" then charO.fromMenu = false; S.ShowCharacter(false); return true end
    if key == charO.back.hotkey then charO.back.fn(); return true end
    return true
  end
  if key == "C" and not R.pending[1] then S.ShowCharacter(true, pause:IsShown()); return true end
  if key == "ESCAPE" then S.TogglePause(); return true end
  if key == "SPACE" and not pause:IsShown() and not R.pending[1] then
    -- the hero's own ability, aimed where you're walking with the keys, else at the cursor, else ahead
    local h = R.hero
    local dx = ((held.D or held.RIGHT) and 1 or 0) - ((held.A or held.LEFT) and 1 or 0)
    local dy = ((held.S or held.DOWN) and 1 or 0) - ((held.W or held.UP) and 1 or 0)
    local tx, ty
    if dx ~= 0 or dy ~= 0 then
      local d = math.sqrt(dx * dx + dy * dy); tx, ty = h.x + dx / d * 5, h.y + dy / d * 5
    elseif field:IsMouseOver() then
      tx, ty = CursorSpot()
    else
      local v = ({[0] = {0, -1}, {0.7, -0.7}, {1, 0}, {0.7, 0.7}, {0, 1}, {-0.7, 0.7}, {-1, 0}, {-0.7, -0.7}})[h.dir or 4]
      tx, ty = h.x + v[1] * 5, h.y + v[2] * 5
    end
    S.Ability(R, tx, ty)
    return true
  end
  if pause:IsShown() then
    for _, b in ipairs({pause.resume, pause.char, pause.abandon}) do if b.hotkey == key then b.fn(); return true end end
    return true
  end
  if R.pending[1] and (key == "1" or key == "2" or key == "3") then
    if IsShiftKeyDown and IsShiftKeyDown() then S.Banish(R, tonumber(key)) else S.Pick(tonumber(key)) end
    return true
  end
  if R.pending[1] and key == "R" then S.Reroll(R); return true end
  return key ~= "F11"
end

-- shared with the town screen (ui_town.lua)
ns.SURVUI = {StonePanel = StonePanel, SlotBorder = SlotBorder, SetSlot = SetSlot, IconIdx = IconIdx, Line = Line, Clock = Clock, RARE = RARE,
  NewPool = NewPool, Use = Use, Finish = Finish, SeqFrame = SeqFrame, SwingLen = SwingLen, Hover = Hover, ShowTip = ShowTip, HideTip = HideTip,
  Overlay = Overlay, TELEGRAPH = TELEGRAPH, SWING = SWING,
  -- the one tooltip moves to whichever screen is showing
  TipTo = function(stage)
    if tip and tip:GetParent() ~= stage then
      tip:SetParent(stage); tip:SetFrameStrata("TOOLTIP"); tip:SetFrameLevel(stage:GetFrameLevel() + 80)
    end
  end}

function ns.BuildSurvivors()
  BuildScreens()
  if ns.BuildTown then ns.BuildTown() end
  if ns.BuildTD then ns.BuildTD() end
  ns.Debug.surv = function()
    return {screen = scr, pick = pick, levelup = lv, pause = pause, ended = ended, reveal = reveal, hud = hud, field = field, tip = tip, meter = meter, camp = camp, ground = ground, char = charO}
  end
  ns.Debug.screens = function() return screens end
end
end)()


---------------------------------------------------------------------------
-- Survivors: the town between runs — hero choice, equipment (paperdoll,
-- stash, tooltip and compare), shop, Start Run. Warcraft II panels,
-- buttons and fonts; item icons from the tileset icon sheet.
---------------------------------------------------------------------------
; (function()
local S = ns.SURV
if not S then return end
local floor, min, max = math.floor, math.min, math.max
local YELLOW, WHITE, GREY = {0.97, 0.89, 0.13}, {1, 1, 1}, {0.6, 0.6, 0.6}
local GREEN, RED = {0.47, 1, 0.47}, {1, 0.4, 0.35}
local town, U, I
local sel   -- {kind = "stash", i = n} | {kind = "slot", key = "weapon"} | nil
local BuildPhase3, RefreshExtra   -- talents, heroes and challenges pages (defined below)

local function P() return S.Profile() end

-- a small stash cell: 30x25 icon with a rarity frame
local function Cell(parent, x, y, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(32, 27)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(); b.bg:SetColorTexture(0, 0, 0, 1)
  b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetPoint("TOPLEFT", 1, -1); b.icon:SetSize(30, 25)
  b.frame = {}
  for _, e in ipairs({{0, 0, 32, 1}, {0, 26, 32, 1}, {0, 0, 1, 27}, {31, 0, 1, 27}}) do
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetPoint("TOPLEFT", b, "TOPLEFT", e[1], -e[2]); t:SetSize(e[3], e[4])
    b.frame[#b.frame + 1] = t
  end
  b.selTex = {}
  for _, e in ipairs({{-2, -2, 36, 2}, {-2, 27, 36, 2}, {-2, -2, 2, 31}, {32, -2, 2, 31}}) do
    local t = b:CreateTexture(nil, "OVERLAY", nil, 2)
    t:SetPoint("TOPLEFT", b, "TOPLEFT", e[1], -e[2]); t:SetSize(e[3], e[4]); t:SetColorTexture(1, 1, 1, 1); t:Hide()
    b.selTex[#b.selTex + 1] = t
  end
  function b:SetItem(it)
    self.item = it
    if it then
      local sp = IconSprite()
      if sp then SetFrame(self.icon, sp, U.IconIdx(I.BASES[it.k].icon) or 0, false) end
      self.icon:Show()
      local c = I.RARITY[it.r].color
      for _, t in ipairs(self.frame) do t:SetColorTexture(c[1], c[2], c[3], it.r > 1 and 1 or 0.35) end
    else
      self.icon:Hide()
      for _, t in ipairs(self.frame) do t:SetColorTexture(0.25, 0.25, 0.25, 1) end
    end
  end
  function b:Select(on) for _, t in ipairs(self.selTex) do if on then t:Show() else t:Hide() end end end
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  b:SetScript("OnClick", function(_, button) onClick(button) end)
  b.fn = onClick
  b:SetItem(nil)
  return b
end

-- the stat lines an item changes compared with another (nil = nothing in the slot)
local ORDER = {"dmg", "armor", "hp", "speed", "cdr", "magnet", "regen", "area", "proj", "gold"}
local function Diff(new, old)
  local a, b = I.Stats(new and {new} or {}), I.Stats(old and {old} or {})
  local out = {}
  for _, k in ipairs(ORDER) do
    local d = (a[k] or 0) - (b[k] or 0)
    if math.abs(d) > 1e-6 then
      local txt = I.StatText(k, math.abs(d))
      if d < 0 then txt = txt:gsub("^%+", "-", 1) end
      out[#out + 1] = {txt, d > 0 and GREEN or RED, d}
    end
  end
  return out
end

-- a column of text lines; each sits under the real height of the one above, so a line that wraps
-- pushes the rest down instead of running into them
local function Lines(parent, x, y, n, w)
  local t = {parent = parent, x = x, y = y, w = w}
  for i = 1, n do t[i] = NewText(parent, "game"); t[i]:SetWrap(w, "LEFT") end
  return t
end
-- fill a column from y (its own start if nil). If the lines would run past `bottom`, lines switch to
-- the small font one at a time (the ones that wrap first, then from the end) until the column fits,
-- so nothing leaves the panel. Returns the y under the last line.
local function SetLines(lines, list, y, bottom)
  y = y or lines.y
  local small = {}
  local function place()
    local yy = y
    for i, v in ipairs(list) do
      local l = lines[i]
      if not l then l = NewText(lines.parent, "game"); l:SetWrap(lines.w, "LEFT"); lines[i] = l end
      l:SetFont(small[i] and "small" or "game"); l:SetColors(v[2] or WHITE); l:SetText(v[1])
      l:SetPoint("TOPLEFT", lines.parent, "TOPLEFT", lines.x, -yy); l:Show()
      yy = yy + l:Height() + (small[i] and 3 or 0)
    end
    return yy
  end
  local yy = place()
  if bottom and yy > bottom then
    local order = {}
    for i = 1, #list do order[i] = i end
    table.sort(order, function(a, b)
      local ha, hb = lines[a]:Height(), lines[b]:Height()
      if ha ~= hb then return ha > hb end
      return a > b
    end)
    for _, i in ipairs(order) do
      small[i] = true
      yy = place()
      if yy <= bottom then break end
    end
  end
  for i = #list + 1, #lines do lines[i]:SetText(""); lines[i]:Hide() end
  return yy
end
-- an item's name and rarity ("Epic trinket") beside its icon, when both fit there; otherwise the rarity
-- leads the stat lines. Returns the stat lines and the y they start at.
local function KindBesideIcon(panel, name, kind, lines, x)
  local nameH = math.max(15, name:Height())
  kind:SetText((lines[1]:gsub("  ·  ", "\n")))   -- beside the icon: the kind, then the item level under it
  local list = {}
  if 10 + nameH + kind:Height() <= 56 then
    kind:Show(); kind:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -(10 + nameH))
  else
    kind:Hide(); list[1] = {lines[1], GREY}
  end
  for i = 2, #lines do list[#list + 1] = {lines[i], WHITE} end
  return list, math.max(56, 10 + nameH + 4)
end
local TIP_H = 140   -- the item and comparison panels under the stash

---------------------------------------------------------------------------
-- refresh everything from the profile
---------------------------------------------------------------------------
local function HeroStats(p)
  local st = I.Stats(S.EquippedList(p))
  local u = R.units[S.HEROES[p.hero].unit]
  return {
    {"Damage", ("+%d%%"):format(floor((st.dmg or 0) * 100 + 0.5))},
    {"Armor", tostring((u.armor or 0) + floor(st.armor or 0))},
    {"Health", tostring(S.HERO_HP + floor(st.hp or 0))},
    {"Speed", ("+%d%%"):format(floor((st.speed or 0) * 100 + 0.5))},
    {"Cooldowns", ("-%d%%"):format(floor((st.cdr or 0) * 100 + 0.5))},
    {"Pickup", ("%.1f"):format(2 + (st.magnet or 0))},
    {"Regen", ("%.2f/s"):format(S.BASE_REGEN + (st.regen or 0))},
    {"Area", ("+%d%%"):format(floor((st.area or 0) * 100 + 0.5))},
    {"Gold find", ("+%d%%"):format(floor((st.gold or 0) * 100 + 0.5))},
  }
end

-- what the item panel shows: the item under the mouse, else the one clicked
local hov
local function Shown() return hov or sel end
local function SelectedItem(p)
  local s = Shown()
  if not s then return nil end
  if s.kind == "stash" then return p.stash[s.i] end
  if s.kind == "slot" then return p.equipped[s.key] end
end

local function Coins()
  if town.coinsOk then return end
  town.coinsOk = PaintFrame(town.goldIcon, "ui/gold,wood,oil,mana", 0) and true
  for _, c in ipairs(town.cards) do PaintFrame(c.coin, "ui/gold,wood,oil,mana", 0) end
  if not town.coinsOk then town.goldIcon:SetColorTexture(1, 0.85, 0, 1) end
end

local function RefreshSecrets(p)
  if not town.tabs or not town.tabs.secrets then return end
  local found = S.SecretsFound and S.SecretsFound(p) or {}
  if #found > 0 then town.tabs.secrets:Show() else town.tabs.secrets:Hide() end
  local has = {}
  for _, id in ipairs(found) do has[id] = true end
  local pages = math.max(1, math.ceil(#found / 8))
  town.secretPage = math.max(1, math.min(town.secretPage or 1, pages))
  local slot = {}
  for k, id in ipairs(found) do slot[id] = k end
  for id, c in pairs(town.secrets or {}) do
    local k = slot[id]
    local pg = k and math.ceil(k / 8)
    if k and pg == town.secretPage then
      local i = (k - 1) % 8
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", town.pages.secrets, "TOPLEFT", 12 + (i % 4) * 156, -(40 + math.floor(i / 4) * 178))
      c:Show()
    else c:Hide() end
    if c.bg.Trim then c.bg:Trim(p.hero == id) end
  end
  if town.secretPrev then
    town.secretPrev:SetDisabled(town.secretPage <= 1); town.secretNext:SetDisabled(town.secretPage >= pages)
    if pages > 1 then town.secretPrev:Show(); town.secretNext:Show() else town.secretPrev:Hide(); town.secretNext:Hide() end
  end
  if #found == 0 and town.tab == "secrets" then town.tab = "heroes" end
end

local function Refresh()
  local p = P()
  Coins()
  if sel and not SelectedItem(p) then sel = nil end
  town.gold:SetText(tostring(p.gold))
  local race = S.HEROES[p.hero].race
  if ns.uiRaceOverride ~= race then
    ns.uiRaceOverride = race
    for _, f in ipairs(town.panels) do f:Skin() end
    for _, b in ipairs(town.buttons) do b:Skin() end
  end
  -- hero (a saved hero that isn't unlocked falls back to the footman)
  if not S.Unlocked(p, "hero:" .. p.hero) then p.hero = "footman" end
  RefreshExtra(p)
  RefreshSecrets(p)
  local H = S.HEROES[p.hero]
  town.heroName:SetText(H.name)
  local sp = Sprite(R.units[H.unit].file)
  if sp then
    SetFrame(town.unit, sp, 4, false, town.mask)
    local c = ns.COLORS[H.race == "human" and 1 or 0]
    town.mask:SetVertexColor(c[1], c[2], c[3])
    if H.tint then town.unit:SetVertexColor(H.tint[1], H.tint[2], H.tint[3]) else town.unit:SetVertexColor(1, 1, 1) end
  end
  for i, row in ipairs(S.StatSheet(p, p.hero)) do
    if town.stats[i] then
      town.stats[i][1]:SetText(row[1])
      town.stats[i][2]:SetText(row[4] and (row[2] .. " (" .. row[4] .. ")") or row[2])
    end
  end
  -- slots
  for _, key in ipairs(S.SLOTS) do
    local b, it = town.slots[key], p.equipped[key]
    U.SetSlot(b, it and I.BASES[it.k].icon or nil)
    b:SetBorder(it and it.r > 1 and I.RARITY[it.r].color or nil)
    b.selected = sel and sel.kind == "slot" and sel.key == key
    b:Bevel(b.selected, b.hover)
  end
  -- stash
  town.stashTitle:SetText(("Stash  ~<%d~> / %d"):format(#p.stash, S.STASH_MAX))
  do
    local n, gold = S.CountBelow(p, 4)
    if town.junkAsk and GetTime() >= town.junkAsk then town.junkAsk = nil end
    town.sellJunk:SetLabel(town.junkAsk and ("Sell %d? %dg"):format(n, gold) or "Sell junk")
    town.sellJunk:SetDisabled(n == 0)
  end
  for i, c in ipairs(town.stash) do
    c:SetItem(p.stash[i])
    c:Select(sel and sel.kind == "stash" and sel.i == i)
  end
  -- tooltip and compare
  local it = SelectedItem(p)
  local cur = Shown()
  if it then
    local name, lines, color = I.Describe(it, S.MainOf(S.HEROES[p.hero]))
    U.SetSlot(town.tipIcon, I.BASES[it.k].icon); town.tipIcon:SetBorder(it.r > 1 and color or nil)
    town.tipName:SetColors(color); town.tipName:SetText(name)
    -- the rarity sits under the name beside the icon; the stats run below
    local list, y = KindBesideIcon(town.tip, town.tipName, town.tipKind, lines, 62)
    -- the sale price goes on the Sell button when the tooltip is full
    local sale = {(cur.kind == "stash" and "Sells for " or "Worth ") .. I.SellValue(it) .. " gold", YELLOW}
    list[#list + 1] = sale
    if SetLines(town.tipLines, list, y, TIP_H - 9) > TIP_H - 9 then
      list[#list] = nil
      SetLines(town.tipLines, list, y, TIP_H - 9)
    end
    town.sell:SetLabel(("Se~!ll  %d"):format(I.SellValue(it)))
    town.tip:Show()
    local cmp = {}
    if cur.kind == "stash" then
      local slot = S.SlotFor(p, it)
      local old = p.equipped[slot]
      if old then
        local oname, _, ocolor = I.Describe(old)
        cmp[#cmp + 1] = {"Instead of " .. oname .. ":", ocolor}
      else
        cmp[#cmp + 1] = {"In your empty " .. S.SLOT_NAMES[slot]:lower() .. " slot:", GREY}
      end
      local d = Diff(it, old)
      if #d == 0 then cmp[#cmp + 1] = {"no change", GREY} end
      for _, x in ipairs(d) do cmp[#cmp + 1] = {x[1], x[3] > 0 and GREEN or RED} end
      if hov then town.equip:Hide(); town.sell:Hide() else town.equip:Show(); town.sell:Show() end; town.unequip:Hide()
    else
      cmp[#cmp + 1] = {"Worn as your " .. S.SLOT_NAMES[cur.key]:lower(), GREY}
      cmp[#cmp + 1] = {"Unequip it to sell it", GREY}
      town.equip:Hide(); town.sell:Hide(); if hov then town.unequip:Hide() else town.unequip:Show() end
      town.unequip:SetDisabled(#p.stash >= S.STASH_MAX)
      town.unequip:SetLabel(#p.stash >= S.STASH_MAX and "Stash full" or "~!Unequip")
    end
    SetLines(town.cmpLines, cmp, nil, hov and TIP_H - 9 or TIP_H - 30)
  else
    town.tip:Hide()
    SetLines(town.cmpLines, {{"Click an item in your stash, or a slot on your hero.", GREY}, {"Right-click wears an item (or takes it off); shift-click sells it.", GREY}})
    town.equip:Hide(); town.sell:Hide(); town.unequip:Hide()
  end
  -- shop
  for i, card in ipairs(town.cards) do
    local s = p.shop[i]
    if s then
      local name, lines, color = I.Describe(s, S.MainOf(S.HEROES[p.hero]))
      U.SetSlot(card.slot, I.BASES[s.k].icon); card.slot:SetBorder(s.r > 1 and color or nil)
      card.name:SetColors(color); card.name:SetText(name)
      local list, y = KindBesideIcon(card.bg, card.name, card.kind, lines, 64)
      SetLines(card.lines, list, y, 130)
      card.price:SetText(tostring(I.Price(s)))
      local ok, why = S.CanBuy(p, i)
      card.buy:SetDisabled(not ok)
      card.buy:SetLabel(ok and "~!Buy" or (why == "gold" and "Not enough gold" or "Stash full"))
      card:Show()
    else
      card:Hide()
    end
  end
  town.shopNote:SetText(#p.shop == 0 and "Sold out. The shop restocks after your next run." or
    ("Your stash: ~<%d~> / %d.  The shop restocks after every run."):format(#p.stash, S.STASH_MAX))
  town.sig = p.gold .. ":" .. #p.stash .. ":" .. #p.shop .. ":" .. p.hero .. ":" .. S.PointsSpent(p, p.hero) .. ":" .. S.Spec(p, p.hero).id
end

local function ShowTab(name)
  town.tab = name
  for k, f in pairs(town.pages) do if k == name then f:Show() else f:Hide() end end
  for k, b in pairs(town.tabs) do b.state = k == name and "pressed" or "normal"; b:Skin() end
  Refresh()
end

---------------------------------------------------------------------------
-- talents, heroes, challenges
---------------------------------------------------------------------------
local GOLD_C = {0.71, 0.55, 0.16}
local function ClockText(t) t = math.floor(t); return ("%d:%02d"):format(math.floor(t / 60), t % 60) end
local function RewardInfo(id)
  local kind, key = id:match("^(%a+):(.+)$")
  if kind == "hero" then return S.HEROES[key].icon, S.HEROES[key].name
  elseif kind == "skill" then return S.SKILLS[key].icon, S.SKILLS[key].name
  else return I.BASES[key].icon, I.BASES[key].name end
end
ns.SURVUI.RewardInfo = RewardInfo

local function ChallengeFor(unlock)
  for _, c in ipairs(S.CHALLENGES) do if c.unlock == unlock then return c end end
end

local selTalent
local WHY = {points = "No points left.", max = "Maxed.", none = "",
             empty = "", needed = "Needed by a higher row: take points out of the higher rows first.",
             gold = ("Taking points back costs %d gold per visit."):format(50)}
local function TalentInfo(p, id)
  local hero = p.hero
  local x, sp = S.SpecNode(p, id, hero)
  if not x then return "", "", "" end
  local r = S.TalentRank(p, id, hero)
  local ok, why = S.CanAddTalent(p, id, hero)
  local status
  if ok then status = "~<Click to add a rank.~>"
  elseif why == "row" then
    status = ("Needs %d points in the rows above."):format(S.TALENT_ROW_GATE * (x.row - 1))
  elseif why == "pair" then
    local o = S.TalentPairTaken(p, id, hero)
    status = (o and S.NodeName(hero, sp, o) or "The other") .. " is taken (one or the other)."
  else status = WHY[why] or "" end
  if r > 0 then status = status .. "  Right-click to take a rank back" .. ((p.rebuildPaid and p.rebuildPaid[hero]) and " (paid this visit)." or (" (%d gold this visit)."):format(S.REBUILD_FEE)) end
  local name = S.NodeName(hero, sp, x) .. ("  %d/%d"):format(r, x.ranks)
  if x.kind == "fork" then name = name .. "  (either/or)" elseif x.kind == "cap" then name = name .. "  (capstone, either/or)" end
  return name, S.NodeDesc(x), status
end
RefreshExtra = function(p)
  if not town.talentNodes then return end
  -- talents: the chosen hero's spec tree, slot by slot
  local hero = p.hero
  local nodes, sp = S.SpecNodes(p, hero)
  for k in pairs(town.talentNodes) do town.talentNodes[k] = nil end
  for i, b in ipairs(town.talentSlots) do
    local x = nodes[i]
    b.node = x
    if x then
      town.talentNodes[x.id] = b
      U.SetSlot(b, S.NodeIcon(x))
      local r = S.TalentRank(p, x.id, hero)
      local ok, why = S.CanAddTalent(p, x.id, hero)
      b.disabled = not ok and r == 0
      local dim = r == 0 and (why == "row" or why == "pair") and 0.35 or 1
      b.icon:SetVertexColor(dim, dim, dim)
      b:SetBorder(r >= x.ranks and GOLD_C or (r > 0 and {0.47, 1, 0.47} or nil))
      b.rank:SetText(("%d/%d"):format(r, x.ranks))
      b.rank:SetColors(r > 0 and YELLOW or GREY)
    end
  end
  for i, c in ipairs(town.specBoxes) do
    local o = S.SpecsOf(hero)[i]
    c.spec = o
    c.name:SetText(S.SpecName(hero, o)); c.desc:SetText(S.SpecDesc(hero, o))
    c.chosen = o.id == sp.id
    c.bg:Trim(c.chosen)
  end
  local T = S.StatTotalsFor and S.StatTotalsFor(S.HEROES[hero], 1, {}, {}, S.TalentStats(p, hero)) or {mastery = 0}
  town.specMastery:SetText(S.MasteryText(sp, T.mastery or 0))
  if not selTalent or not S.SpecNode(p, selTalent, hero) then selTalent = nodes[1].id end
  local n1, n2, n3 = TalentInfo(p, selTalent)
  town.talentName:SetText(n1); town.talentDesc:SetText(n2)
  if town.talentMsg then n3 = town.talentMsg end
  town.talentInfo:SetText(n3)
  town.talentInfo:SetPoint("TOPLEFT", town.talentInfoPanel, "TOPLEFT", 12, -(28 + math.max(15, town.talentDesc:Height()) + 4))
  town.talentHero:SetText("Talents: " .. (S.HEROES[hero] and S.HEROES[hero].name or hero))
  town.talentPoints:SetText(("Points: ~<%d~> free of %d"):format(S.PointsFree(p, hero), S.TalentPoints(p)))
  local info = town.talentInfoPanel
  local y = 10 + math.max(15, town.talentHero:Height()) + 4
  town.talentPoints:SetPoint("TOPLEFT", info, "TOPLEFT", 400, -y)
  y = y + math.max(15, town.talentPoints:Height()) + 6
  town.talentNote:SetPoint("TOPLEFT", info, "TOPLEFT", 400, -y)
  -- heroes
  if not town.heroFaction then
    town.heroFaction = (S.HEROES[p.hero] and S.HEROES[p.hero].race) or "human"
    town.heroPage = town.heroes[p.hero] and town.heroes[p.hero].page or 1
  end
  for f, b in pairs(town.factionBtns or {}) do b:SetDisabled(f == town.heroFaction) end
  local pages = 1
  for _, c in pairs(town.heroes) do if c.faction == town.heroFaction then pages = math.max(pages, c.page) end end
  town.heroPage = math.max(1, math.min(town.heroPage or 1, pages))
  if town.heroPrev then town.heroPrev:SetDisabled(town.heroPage <= 1); town.heroNext:SetDisabled(town.heroPage >= pages) end
  for id, c in pairs(town.heroes) do
    if c.faction == town.heroFaction and c.page == town.heroPage then c:Show() else c:Hide() end
    local locked = not S.Unlocked(p, "hero:" .. id)
    c.locked = locked
    c.bg.dim = locked and 0.35 or (id == p.hero and 1 or 0.7); c.bg:Skin()
    c.bg:Trim(id == p.hero)
    c.lock:SetText(locked and "Locked" or (id == p.hero and "~<Chosen~>" or ""))
    c.slot.icon:SetVertexColor(locked and 0.4 or 1, locked and 0.4 or 1, locked and 0.4 or 1)
  end
  -- challenges
  local pages = math.ceil(#S.CHALLENGES / 10)
  town.chPage = math.max(1, math.min(town.chPage or 1, pages))
  if town.chPageText then town.chPageText:SetText(("Page %d of %d"):format(town.chPage, pages)) end
  if town.profileBtn then town.profileBtn:SetLabel("Profile " .. S.ProfileSlot()) end
  if town.chPrev then town.chPrev:SetDisabled(town.chPage <= 1); town.chNext:SetDisabled(town.chPage >= pages) end
  for i, row in ipairs(town.challengeRows) do
    local c = S.CHALLENGES[(town.chPage - 1) * 10 + i]
    if c then row:Show() else row:Hide() end
    if c then
    local cur, goal = S.ChallengeProgress(p, c)
    local done = S.ChallengeDone(p, c)
    row.name:SetColors(done and {0.47, 1, 0.47} or YELLOW); row.name:SetText(c.name)
    row.desc:SetText(c.desc)
    row.fill:SetWidth(math.max(1, 170 * math.min(1, cur / goal)))
    row.fill:SetColorTexture(done and 0.3 or 0.24, done and 0.8 or 0.47, done and 0.3 or 1, 1)
    row.count:SetText(done and "Done" or (c.time and (ClockText(cur) .. " / " .. ClockText(goal)) or (cur .. " / " .. goal)))
    local icon, name = RewardInfo(c.unlock)
    local sp = IconSprite()
    if sp then SetFrame(row.reward, sp, U.IconIdx(icon) or 0, false) end
    row.rewardName:SetColors(done and {0.47, 1, 0.47} or WHITE)
    row.rewardName:SetText((done and "Unlocked: " or "") .. name)
    end
  end
end

BuildPhase3 = function(st, Panel, Btn)
  -- talents page: the hero's spec tree (five rows) and the two specs; left-click adds a rank, right-click takes one back
  local tal = CreateFrame("Frame", nil, st); tal:SetAllPoints(st); tal:Hide()
  town.pages.talents = tal
  town.talentNodes, town.talentSlots = {}, {}
  local tp = Panel(tal, 12, 36, 404, 296, true, 0.75)
  local LAYOUT = {{1, 22}, {1, 112}, {1, 202}, {1, 292}, {2, 112}, {2, 202}, {3, 22}, {3, 112}, {3, 202}, {3, 292},
                  {4, 112}, {4, 202}, {5, 67}, {5, 157}, {5, 292}}
  for i, L in ipairs(LAYOUT) do
    local row, x = L[1], L[2] + 20
    local y = 10 + (row - 1) * 56
    local b = IconSlot(tp, x, y, true); U.SlotBorder(b); b:Show()
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b.rank = Label(tp, "small", x + 23, y + 40, "", "CENTER")
    local function click(_, button)
      local x2 = b.node
      if not x2 then return end
      selTalent = x2.id
      local p = P()
      local ok, why
      if button == "RightButton" then ok, why = S.RemoveTalent(p, x2.id, p.hero)
      else ok, why = S.AddTalent(p, x2.id, p.hero) end
      town.talentMsg = nil
      if ok then
        if ns.PlayUI then ns.PlayUI("place") end
      elseif button == "RightButton" and why ~= "empty" then
        town.talentMsg = WHY[why]
      end
      Refresh()
    end
    b:SetScript("OnClick", click); b.fn = function() click(nil, "LeftButton") end
    b:SetScript("OnEnter", function(self) self.hl.Show(); if b.node then selTalent = b.node.id end; town.talentMsg = nil; Refresh() end)
    town.talentSlots[i] = b
  end
  -- "or" between the sides of a fork, and the capstones
  for _, L in ipairs({{2, 112, 202}, {4, 112, 202}, {5, 67, 157}}) do
    local y = 10 + (L[1] - 1) * 56
    local orl = Label(tp, "small", (L[2] + 46 + L[3]) / 2 + 20, y + 14, "or", "CENTER"); orl:SetColors(YELLOW)
  end
  -- the two specs: click to switch (free); the Mastery under them
  local sp = Panel(tal, 424, 36, 204, 296, true, 0.75)
  local head = NewText(sp, "large"); head:SetWrap(204, "CENTER"); head:SetPoint("TOPLEFT", sp, "TOPLEFT", 0, -8)
  head:SetColors(YELLOW); head:SetText("Specs")
  town.specBoxes = {}
  for i = 1, 2 do
    local c = CreateFrame("Button", nil, sp)
    c:SetPoint("TOPLEFT", sp, "TOPLEFT", 8, -(34 + (i - 1) * 84))
    c:SetSize(188, 78)
    c.bg = Panel(c, 0, 0, 188, 78, true, 0.7)
    c.name = NewText(c.bg, "game"); c.name:SetWrap(172, "LEFT"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -6); c.name:SetColors(YELLOW)
    c.desc = NewText(c.bg, "small"); c.desc:SetWrap(172, "LEFT"); c.desc:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -24)
    local function pick()
      local p = P()
      if c.spec and S.SetSpec(p, c.spec.id, p.hero) then
        selTalent = nil
        if ns.PlayUI then ns.PlayUI("click") end
        Refresh()
      end
    end
    c:SetScript("OnClick", pick); c.fn = pick
    c:SetScript("OnEnter", function(self) self.bg:Trim(true) end)
    c:SetScript("OnLeave", function(self) self.bg:Trim(self.chosen or false) end)
    town.specBoxes[i] = c
  end
  town.specMastery = NewText(sp, "small"); town.specMastery:SetWrap(184, "LEFT"); town.specMastery:SetPoint("TOPLEFT", sp, "TOPLEFT", 10, -210)
  town.specMastery:SetColors({0.47, 1, 0.47})
  town.specNote = NewText(sp, "small"); town.specNote:SetWrap(184, "LEFT"); town.specNote:SetPoint("TOPLEFT", sp, "TOPLEFT", 10, -240)
  town.specNote:SetText("Switching specs is free; each keeps its own picks.")
  local info = Panel(tal, 12, 336, 616, 94, false, 0.75)
  town.talentName = NewText(info, "game"); town.talentName:SetPoint("TOPLEFT", info, "TOPLEFT", 12, -10); town.talentName:SetColors(YELLOW)
  town.talentDesc = NewText(info, "game"); town.talentDesc:SetWrap(380, "LEFT"); town.talentDesc:SetPoint("TOPLEFT", info, "TOPLEFT", 12, -28)
  town.talentInfo = NewText(info, "small"); town.talentInfo:SetWrap(380, "LEFT"); town.talentInfo:SetPoint("TOPLEFT", info, "TOPLEFT", 12, -50)
  -- the right column: hero, points, note; each line sits under the one above, however it wraps
  town.talentInfoPanel = info
  town.talentHero = NewText(info, "game"); town.talentHero:SetWrap(204, "RIGHT"); town.talentHero:SetPoint("TOPLEFT", info, "TOPLEFT", 400, -10)
  town.talentHero:SetColors(YELLOW)
  town.talentPoints = NewText(info, "game"); town.talentPoints:SetWrap(204, "RIGHT"); town.talentPoints:SetPoint("TOPLEFT", info, "TOPLEFT", 400, -30)
  town.talentNote = NewText(info, "small"); town.talentNote:SetWrap(204, "RIGHT"); town.talentNote:SetPoint("TOPLEFT", info, "TOPLEFT", 400, -52)
  town.talentNote:SetText("Win each tier with each hero, and finish challenges, for more points.")
  tal:SetScript("OnHide", function() town.talentMsg = nil; S.TalentVisitEnd(P()) end)

  -- heroes page: a card per hero (weapon, passive, Space ability); locked ones show their challenge
  local hp = CreateFrame("Frame", nil, st); hp:SetAllPoints(st); hp:Hide()
  town.pages.heroes = hp
  town.heroes = {}
  local nth = {human = 0, orc = 0}
  for _, id in ipairs(S.HERO_ORDER) do
    local H = S.HEROES[id]
    nth[H.race] = nth[H.race] + 1
    local i = nth[H.race]
    local col, row = (i - 1) % 4, math.floor(((i - 1) % 8) / 4)   -- eight to a page
    local c = CreateFrame("Button", nil, hp)
    c.page = math.floor((i - 1) / 8) + 1
    c:SetPoint("TOPLEFT", hp, "TOPLEFT", 12 + col * 156, -(40 + row * 178))
    c:SetSize(148, 172)
    c.bg = Panel(c, 0, 0, 148, 172, true, 0.7)
    c.slot = IconSlot(c.bg, 8, 8); c.slot:Show(); U.SetSlot(c.slot, H.icon)
    c.name = NewText(c.bg, "game"); c.name:SetWrap(88, "LEFT"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 57, -8)
    c.name:SetColors(YELLOW); c.name:SetText(H.name)
    local ny = 10 + math.max(15, c.name:Height())   -- under the name, which may take two lines
    c.faction = H.race
    c.style = NewText(c.bg, "small"); c.style:SetWrap(86, "LEFT"); c.style:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 57, -ny)
    c.style:SetText((H.title and (H.title .. ", ") or "") .. (H.style or ""):lower())
    ny = ny + math.max(9, c.style:Height())
    c.lock = NewText(c.bg, "small"); c.lock:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 57, -(ny + 2)); c.lock:SetColors(RED)
    local pinfo = S.PASSIVE_INFO[H.passive] or {name = "", desc = ""}
    local ab = S.ABILITIES[H.ability] or {name = "", desc = ""}
    local lines = {
      {"~<" .. S.SKILLS[H.skill].name .. "~>", S.SKILLS[H.skill].desc},
      {"~<" .. pinfo.name .. "~>", pinfo.desc},
      {"Space: ~<" .. ab.name .. "~>", ab.desc},
    }
    local y = math.max(54, ny + 16)
    for _, l in ipairs(lines) do
      local a = NewText(c.bg, "small"); a:SetWrap(134, "LEFT"); a:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -y); a:SetText(l[1])
      local ah = math.max(9, a:Height())   -- (a long name takes two lines)
      local b = NewText(c.bg, "small"); b:SetWrap(134, "LEFT"); b:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -(y + ah)); b:SetText(l[2])
      b:SetColors({0.8, 0.8, 0.8})
      y = y + ah + math.max(9, b:Height()) + 4
    end
    local function click()
      local p = P()
      if S.Unlocked(p, "hero:" .. id) then
        p.hero = id
        town.heroNote:SetText(H.name .. " chosen. " .. (H.style or ""))
      else
        local ch = ChallengeFor("hero:" .. id)
        local cur, goal = 0, 1
        if ch then cur, goal = S.ChallengeProgress(p, ch) end
        town.heroNote:SetText(ch and (("%s is locked. %s (%s / %s)."):format(H.name, ch.desc, ch.time and ClockText(cur) or cur, ch.time and ClockText(goal) or goal)) or "Locked")
      end
      Refresh()
    end
    c:SetScript("OnClick", click); c.fn = click
    town.heroes[id] = c
  end
  -- Alliance and Horde, eight heroes to a page
  town.factionBtns = {}
  for k, f in ipairs({{"human", "~!Alliance", "A"}, {"orc", "~!Horde", "O"}}) do
    local b = Btn(hp, "thin-small", f[2], function() town.heroFaction = f[1]; town.heroPage = 1; Refresh() end, f[3])
    b:SetPoint("TOPLEFT", hp, "TOPLEFT", 12 + (k - 1) * 88, -402)
    town.factionBtns[f[1]] = b
  end
  town.heroNote = NewText(hp, "game"); town.heroNote:SetWrap(270, "CENTER"); town.heroNote:SetPoint("TOPLEFT", hp, "TOPLEFT", 186, -398)
  town.heroPrev = Btn(hp, "thin-small", "~!< Prev", function() town.heroPage = math.max(1, (town.heroPage or 1) - 1); Refresh() end, "<")
  town.heroPrev:SetPoint("TOPLEFT", hp, "TOPLEFT", 464, -402)
  town.heroNext = Btn(hp, "thin-small", "Ne~!xt >", function() town.heroPage = (town.heroPage or 1) + 1; Refresh() end, ">")
  town.heroNext:SetPoint("TOPLEFT", hp, "TOPLEFT", 548, -402)
  town.heroNote:SetText("Pick a hero. Each plays differently.")

  -- found heroes: a card each, with how they were found
  local sp = CreateFrame("Frame", nil, st); sp:SetAllPoints(st); sp:Hide()
  town.pages.secrets = sp
  town.secrets = {}
  for i, id in ipairs(S.SECRET_ORDER or {}) do
    local H = S.HEROES[id]
    local c = CreateFrame("Button", nil, sp)
    c:SetSize(148, 172)
    c.bg = Panel(c, 0, 0, 148, 172, true, 0.7)
    c.slot = IconSlot(c.bg, 8, 8); c.slot:Show(); U.SetSlot(c.slot, H.icon)
    c.name = NewText(c.bg, "game"); c.name:SetWrap(88, "LEFT"); c.name:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 57, -8)
    c.name:SetColors(YELLOW); c.name:SetText(H.name or "")
    local ny = 10 + math.max(15, c.name:Height())
    c.title = NewText(c.bg, "small"); c.title:SetWrap(86, "LEFT"); c.title:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 57, -ny)
    c.title:SetText(H.title or "")
    local C = S.Codex and S.Codex()[id] or {}
    c.riddle = NewText(c.bg, "small"); c.riddle:SetWrap(134, "LEFT"); c.riddle:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -60)
    c.riddle:SetColors({0.75, 0.85, 1}); c.riddle:SetText(C.riddle or "")
    local pinfo = S.PASSIVE_INFO[H.passive] or {name = "", desc = ""}
    local ab = S.ABILITIES[H.ability] or {name = "", desc = ""}
    local y = 60 + math.max(9, c.riddle:Height()) + 8
    for _, l in ipairs({{S.SKILLS[H.skill].name or "", S.SKILLS[H.skill].desc or ""}, {pinfo.name, pinfo.desc}, {"Space: ~<" .. (ab.name or "") .. "~>", ab.desc or ""}}) do
      local a = NewText(c.bg, "small"); a:SetWrap(134, "LEFT"); a:SetPoint("TOPLEFT", c.bg, "TOPLEFT", 8, -y); a:SetText(l[1])
      y = y + 9 + 2
    end
    local function click()
      local p = P()
      if S.Unlocked(p, "hero:" .. id) then p.hero = id end
      Refresh()
    end
    c:SetScript("OnClick", click); c.fn = click
    c:Hide()
    town.secrets[id] = c
  end
  -- eight to a page
  town.secretPrev = Btn(sp, "thin-small", "~!< Prev", function() town.secretPage = math.max(1, (town.secretPage or 1) - 1); Refresh() end, "<")
  town.secretPrev:SetPoint("TOPLEFT", sp, "TOPLEFT", 464, -402)
  town.secretNext = Btn(sp, "thin-small", "Ne~!xt >", function() town.secretPage = (town.secretPage or 1) + 1; Refresh() end, ">")
  town.secretNext:SetPoint("TOPLEFT", sp, "TOPLEFT", 548, -402)

  -- challenges page
  local cp = CreateFrame("Frame", nil, st); cp:SetAllPoints(st); cp:Hide()
  town.pages.challenges = cp
  Panel(cp, 12, 40, 616, 360, false, 0.75)
  town.challengeRows = {}
  town.chPrev = Btn(cp, "thin-small", "~!< Prev", function() town.chPage = (town.chPage or 1) - 1; Refresh() end, "<")
  town.chPrev:SetPoint("TOPLEFT", cp, "TOPLEFT", 12, -404)
  town.chPageNote = nil
  town.chNext = Btn(cp, "thin-small", "Ne~!xt >", function() town.chPage = (town.chPage or 1) + 1; Refresh() end, ">")
  town.chNext:SetPoint("TOPLEFT", cp, "TOPLEFT", 96, -404)
  town.chPageText = Label(cp, "game", 220, 406, "", "CENTER")
  -- profiles: click to move to the next of the three; Wipe starts this one over (asks first; a backup is kept)
  town.profileBtn = Btn(cp, "thin-small", "Profile 1", function()
    local n = S.ProfileSlot() % S.PROFILE_SLOTS + 1
    if S.SwitchProfile(n) then
      sel, town.heroFaction, town.chPage = nil, nil, 1
      if ns.PlayUI then ns.PlayUI("click") end
    end
    Refresh()
  end)
  town.profileBtn:SetPoint("TOPLEFT", cp, "TOPLEFT", 268, -404)
  town.wipeBtn = Btn(cp, "thin-medium", "Wipe profile", function()
    if not town.wipeArmed then
      town.wipeArmed = true
      town.wipeBtn:SetLabel("Sure? Click again")
      return
    end
    town.wipeArmed = nil
    town.wipeBtn:SetLabel("Wipe profile")
    if S.ResetProfile() then sel, town.heroFaction, town.chPage = nil, nil, 1 end
    Refresh()
  end)
  town.wipeBtn:SetPoint("TOPLEFT", cp, "TOPLEFT", 352, -404)
  -- start the challenges over (asks first); gold, gear, talents and opened tiers stay
  town.resetUnlocks = Btn(cp, "thin-medium", "Reset unlocks", function()
    if not town.resetArmed then
      town.resetArmed = true
      town.resetUnlocks:SetLabel("Sure? Click again")
      return
    end
    town.resetArmed = nil
    town.resetUnlocks:SetLabel("Reset unlocks")
    S.ResetUnlocks(P())
    town.heroFaction = nil
    Refresh()
  end)
  town.resetUnlocks:SetPoint("TOPLEFT", cp, "TOPLEFT", 488, -404)
  cp:SetScript("OnHide", function()
    town.resetArmed = nil; town.resetUnlocks:SetLabel("Reset unlocks")
    town.wipeArmed = nil; town.wipeBtn:SetLabel("Wipe profile")
  end)
  for i = 1, 10 do
    local row = CreateFrame("Frame", nil, cp)
    row:SetPoint("TOPLEFT", cp, "TOPLEFT", 22, -(48 + (i - 1) * 35)); row:SetSize(596, 32)
    row.name = NewText(row, "game"); row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.desc = NewText(row, "small"); row.desc:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -15)
    local bg = row:CreateTexture(nil, "ARTWORK"); bg:SetPoint("TOPLEFT", row, "TOPLEFT", 230, -6); bg:SetSize(172, 12); bg:SetColorTexture(0, 0, 0, 1)
    row.fill = row:CreateTexture(nil, "ARTWORK", nil, 1); row.fill:SetPoint("TOPLEFT", row, "TOPLEFT", 231, -7); row.fill:SetSize(170, 10)
    row.count = NewText(row, "small"); row.count:SetPoint("TOPLEFT", row, "TOPLEFT", 232, -20)
    row.reward = row:CreateTexture(nil, "ARTWORK"); row.reward:SetPoint("TOPLEFT", row, "TOPLEFT", 414, -2); row.reward:SetSize(30, 25)
    row.rewardName = NewText(row, "small"); row.rewardName:SetWrap(140, "LEFT"); row.rewardName:SetPoint("TOPLEFT", row, "TOPLEFT", 450, -9)
    town.challengeRows[i] = row
  end
end

---------------------------------------------------------------------------
-- building it
---------------------------------------------------------------------------
function ns.BuildTown()
  U, I = ns.SURVUI, S.ITEMS
  if not U or not I then return end
  town = Screen(menu, nil)
  screens.town = town
  town:SetBackground(nil)
  local st = town.stage
  town.panels, town.buttons = {}, {}
  local function Panel(parent, x, y, w, h, gold, dim)
    local f = U.StonePanel(parent, x, y, w, h, gold, dim)
    town.panels[#town.panels + 1] = f
    return f
  end
  local function Btn(parent, kind, label, fn, key)
    local b = WButton(parent, kind, label, fn, key)
    town.buttons[#town.buttons + 1] = b
    return b
  end
  Panel(st, 0, 0, 640, 480, false, 0.8)
  town.tabs = {
    equipment = Btn(st, "thin-small", "~!Equipment", function() ShowTab("equipment") end, "E"),
    shop = Btn(st, "thin-small", "S~!hop", function() ShowTab("shop") end, "H"),
    talents = Btn(st, "thin-small", "~!Talents", function() ShowTab("talents") end, "T"),
    heroes = Btn(st, "thin-small", "Hero~!es", function() ShowTab("heroes") end, "R"),
    challenges = Btn(st, "thin-small", "~!Challenges", function() ShowTab("challenges") end, "C"),
    secrets = Btn(st, "thin-small", (S.Codex and S.Codex().ui and S.Codex().ui.secret) or "", function() ShowTab("secrets") end),
  }
  for i, k in ipairs({"equipment", "shop", "talents", "heroes", "challenges", "secrets"}) do
    town.tabs[k]:SetPoint("TOPLEFT", st, "TOPLEFT", 12 + (i - 1) * 86, -10)
  end
  local bar = CreateFrame("Frame", nil, st); bar:SetAllPoints(st)   -- above the background panel
  town.goldIcon = bar:CreateTexture(nil, "ARTWORK"); town.goldIcon:SetSize(14, 14)
  town.goldIcon:SetPoint("TOPLEFT", st, "TOPLEFT", 560, -13)
  town.gold = Label(st, "game", 578, 14, "0"); town.gold:SetColors(YELLOW)

  -- equipment tab
  local eq = CreateFrame("Frame", nil, st); eq:SetAllPoints(st); town.eq = eq
  local doll = Panel(eq, 12, 40, 250, 352, true)
  town.heroName = NewText(doll, "large"); town.heroName:SetWrap(250, "CENTER"); town.heroName:SetPoint("TOPLEFT", doll, "TOPLEFT", 0, -10)
  town.heroName:SetColors(YELLOW)
  town.unit = doll:CreateTexture(nil, "ARTWORK"); town.mask = doll:CreateTexture(nil, "ARTWORK", nil, 1)
  for _, t in ipairs({town.unit, town.mask}) do t:SetSize(144, 144); t:SetPoint("TOP", doll, "TOPLEFT", 125, -36) end
  town.slots = {}
  local SLOTPOS = {weapon = {14, 46}, helm = {190, 46}, armor = {14, 112}, relic = {190, 112}, trinket1 = {14, 178}, trinket2 = {190, 178}}
  for _, key in ipairs(S.SLOTS) do
    local pos = SLOTPOS[key]
    local b = IconSlot(doll, pos[1], pos[2], true)
    U.SlotBorder(b)
    b:Show()
    b.label = Label(doll, "small", pos[1] + 23, pos[2] + 42, S.SLOT_NAMES[key], "CENTER")
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b:SetScript("OnClick", function(_, button)
      if button == "RightButton" then   -- right-click: take it off
        local p = P()
        if p.equipped[key] and S.Unequip(p, key) then sel = {kind = "stash", i = #p.stash}; if ns.PlayUI then ns.PlayUI("place") end end
      else
        sel = {kind = "slot", key = key}
      end
      Refresh()
    end)
    b:SetScript("OnEnter", function() if P().equipped[key] then hov = {kind = "slot", key = key}; Refresh() end end)
    b:SetScript("OnLeave", function() if hov then hov = nil; Refresh() end end)
    b.fn = function() sel = {kind = "slot", key = key}; Refresh() end
    town.slots[key] = b
  end
  town.stats = {}
  for i = 1, 14 do
    local col, row = floor((i - 1) / 7), (i - 1) % 7   -- down the first column, then the second
    town.stats[i] = {Label(doll, "small", 10 + col * 128, 246 + row * 15, ""), Label(doll, "small", 78 + col * 126, 246 + row * 15, "")}
    town.stats[i][2]:SetColors(YELLOW)
  end
  local sp = Panel(eq, 272, 40, 356, 226)
  town.stashTitle = Label(sp, "game", 12, 6, "")
  -- sell everything below Epic: the first click asks, a second within 4 s sells
  town.sellJunk = Btn(sp, "thin-medium", "Sell junk", function()
    local p = P()
    local n, gold = S.CountBelow(p, 4)
    if n == 0 then return end
    if town.junkAsk and GetTime() < town.junkAsk then
      town.junkAsk = nil
      S.SellBelow(p, 4); sel = nil
      if ns.PlayUI then ns.PlayUI("place") end
    else
      town.junkAsk = GetTime() + 4
    end
    Refresh()
  end)
  town.sellJunk:SetPoint("TOPLEFT", sp, "TOPLEFT", 218, -3)
  town.stash = {}
  for i = 1, S.STASH_MAX do
    local col, row = (i - 1) % 10, floor((i - 1) / 10)
    town.stash[i] = Cell(sp, 12 + col * 34, 24 + row * 33, function(button)
      local p = P()
      hov = nil
      if not p.stash[i] then sel = nil; Refresh(); return end
      if button == "RightButton" then   -- right-click: wear it
        local ok, slot = S.Equip(p, i)
        if ok then sel = {kind = "slot", key = slot}; if ns.PlayUI then ns.PlayUI("place") end end
      elseif IsShiftKeyDown and IsShiftKeyDown() then   -- shift-click: sell it now
        S.Sell(p, i); sel = nil
        if ns.PlayUI then ns.PlayUI("place") end
      else
        sel = {kind = "stash", i = i}
      end
      Refresh()
    end)
    town.stash[i]:SetScript("OnEnter", function() if P().stash[i] then hov = {kind = "stash", i = i}; Refresh() end end)
    town.stash[i]:SetScript("OnLeave", function() if hov then hov = nil; Refresh() end end)
  end
  local tipP = Panel(eq, 272, 274, 176, TIP_H, true, 0.75)
  town.tip = CreateFrame("Frame", nil, tipP); town.tip:SetAllPoints(tipP)
  town.tipIcon = IconSlot(town.tip, 10, 10); U.SlotBorder(town.tipIcon); town.tipIcon:Show()
  town.tipName = NewText(town.tip, "game"); town.tipName:SetWrap(110, "LEFT"); town.tipName:SetPoint("TOPLEFT", town.tip, "TOPLEFT", 62, -10)
  town.tipKind = NewText(town.tip, "game"); town.tipKind:SetWrap(110, "LEFT"); town.tipKind:SetColors(GREY)
  town.tipLines = Lines(town.tip, 10, 56, 6, 160)
  local cmpP = Panel(eq, 454, 274, 174, TIP_H, false, 0.75)
  town.cmpLines = Lines(cmpP, 10, 8, 6, 158)
  town.equip = Btn(cmpP, "thin-small", "E~!quip", function()
    local p = P()
    if sel and sel.kind == "stash" then local ok, slot = S.Equip(p, sel.i); if ok then sel = {kind = "slot", key = slot} end end
    Refresh()
  end, "Q")
  town.equip:SetPoint("TOPLEFT", cmpP, "TOPLEFT", 6, -(TIP_H - 26))
  town.sell = Btn(cmpP, "thin-small", "Se~!ll", function()
    if sel and sel.kind == "stash" then S.Sell(P(), sel.i); sel = nil; if ns.PlayUI then ns.PlayUI("place") end end
    Refresh()
  end, "L")
  town.sell:SetPoint("TOPLEFT", cmpP, "TOPLEFT", 88, -(TIP_H - 26))
  town.unequip = Btn(cmpP, "thin-small", "~!Unequip", function()
    if sel and sel.kind == "slot" then if S.Unequip(P(), sel.key) then sel = {kind = "stash", i = #P().stash} end end
    Refresh()
  end, "U")
  town.unequip:SetPoint("TOPLEFT", cmpP, "TOPLEFT", 47, -(TIP_H - 26))

  -- shop tab
  local shop = CreateFrame("Frame", nil, st); shop:SetAllPoints(st); town.shop = shop
  town.cards = {}
  for i = 1, S.SHOP_SIZE do
    local col, row = (i - 1) % 3, floor((i - 1) / 3)
    local card = CreateFrame("Frame", nil, shop)
    card:SetPoint("TOPLEFT", shop, "TOPLEFT", 12 + col * 210, -(44 + row * 172))
    card:SetSize(196, 162)
    card.bg = Panel(card, 0, 0, 196, 162, true, 0.75)
    card.slot = IconSlot(card.bg, 10, 10); U.SlotBorder(card.slot); card.slot:Show()
    card.name = NewText(card.bg, "game"); card.name:SetWrap(124, "LEFT"); card.name:SetPoint("TOPLEFT", card.bg, "TOPLEFT", 64, -10)
    card.kind = NewText(card.bg, "game"); card.kind:SetWrap(124, "LEFT"); card.kind:SetColors(GREY)
    card.lines = Lines(card.bg, 10, 56, 5, 176)
    card.coin = card.bg:CreateTexture(nil, "ARTWORK"); card.coin:SetSize(14, 14); card.coin:SetPoint("TOPLEFT", card.bg, "TOPLEFT", 10, -134)
    card.price = Label(card.bg, "game", 28, 135, ""); card.price:SetColors(YELLOW)
    card.buy = Btn(card.bg, "thin-small", "~!Buy", function()
      local ok = S.Buy(P(), i)
      if ok and ns.PlayUI then ns.PlayUI("place") end
      Refresh()
    end)
    card.buy:SetPoint("TOPLEFT", card.bg, "TOPLEFT", 108, -132)
    town.cards[i] = card
  end
  town.shopNote = NewText(shop, "game"); town.shopNote:SetWrap(616, "CENTER"); town.shopNote:SetPoint("TOPLEFT", shop, "TOPLEFT", 12, -396)
  shop:Hide()
  town.pages = {equipment = eq, shop = shop}
  BuildPhase3(st, Panel, Btn)

  -- bottom row
  town.start = Btn(st, "large", "~!Start Run", function() S.Start(P().hero) end, "S")
  town.start:SetPoint("TOPLEFT", st, "TOPLEFT", 404, -438)
  town.back = Btn(st, "small", "~!Menu", function() ns.uiRaceOverride = nil; ns.ShowMenu() end, "M")
  town.back:SetPoint("TOPLEFT", st, "TOPLEFT", 12, -438)
  -- the difficulty ladder: step through the tiers you have opened
  local function StepTier(d)
    local p = P()
    local n = p.tier or 1
    for k = n + d, d > 0 and S.TIER_COUNT or 1, d do
      if S.TierUnlocked(p, k) then p.tier = k; break end
    end
    if ns.PlayUI then ns.PlayUI("click") end
    town:RefreshTier()
  end
  town.tierPrev = Btn(st, "thin-small", "~!< Easier", function() StepTier(-1) end, "<")
  town.tierPrev:SetPoint("TOPLEFT", st, "TOPLEFT", 124, -442)
  town.tierNext = Btn(st, "thin-small", "Harder ~!>", function() StepTier(1) end, ">")
  town.tierNext:SetPoint("TOPLEFT", st, "TOPLEFT", 320, -442)
  town.tierText = Label(st, "game", 262, 445, "", "CENTER")
  town.tierLock = Label(st, "small", 320, 422, "", "CENTER")
  function town:RefreshTier()
    local p = P()
    local n = p.tier or 1
    local T = S.TIERS[n]
    self.tierText:SetText(T.name)
    self.tierText:SetColors(n >= 5 and {1, 0.35, 0.2} or (n >= 3 and {1, 0.8, 0.2} or YELLOW))
    local line = T.desc
    if n < S.TIER_COUNT and not S.TierUnlocked(p, n + 1) then
      line = line .. "   Win " .. T.name .. " to unlock " .. S.TIERS[n + 1].name .. "."
    elseif n == 1 then
      line = line .. "   Win a run to keep what you find."
    end
    self.tierLock:SetText(line)
    local up, down = false, false
    for k = n + 1, S.TIER_COUNT do if S.TierUnlocked(p, k) then up = true end end
    for k = n - 1, 1, -1 do if S.TierUnlocked(p, k) then down = true end end
    self.tierPrev:SetDisabled(not down)
    self.tierNext:SetDisabled(not up)
  end
  town.hint = town.tierLock

  function town:Refresh() Refresh(); town:RefreshTier() end
  function town:Tick() local p = P(); if self.junkAsk and GetTime() >= self.junkAsk then Refresh() end; if self.sig ~= (p.gold .. ":" .. #p.stash .. ":" .. #p.shop .. ":" .. p.hero .. ":" .. S.PointsSpent(p, p.hero) .. ":" .. S.Spec(p, p.hero).id) then Refresh() end end
  town:SetScript("OnHide", function()
    sel, hov = nil, nil
    if not (screens.surv and screens.surv:IsShown()) then ns.uiRaceOverride = nil end   -- menus and games use your own race setting again
  end)

  ns.Debug.town = function()
    local buy = {}
    for i, c in ipairs(town.cards) do buy[i] = c.buy end
    return {screen = town, tabs = town.tabs, heroes = town.heroes, slots = town.slots, stash = town.stash, tip = town.tip,
            equip = town.equip, unequip = town.unequip, sell = town.sell, sellJunk = town.sellJunk, shop = town.cards, buy = buy, start = town.start,
            gold = town.gold, cmp = town.cmpLines, talentNodes = town.talentNodes, talentSlots = town.talentSlots, specBoxes = town.specBoxes, specMastery = town.specMastery, tipName = town.tipName,
            talentHero = town.talentHero, talentPoints = town.talentPoints, talentInfo = town.talentInfo,
            challengeRows = town.challengeRows, heroNote = town.heroNote, stats = town.stats, tipLines = town.tipLines, secrets = town.secrets, secretPrev = town.secretPrev, secretNext = town.secretNext, heroName = town.heroName,
            resetUnlocks = town.resetUnlocks, profileBtn = town.profileBtn, wipeBtn = town.wipeBtn, factionBtns = town.factionBtns, heroPrev = town.heroPrev, heroNext = town.heroNext, tierPrev = town.tierPrev, tierNext = town.tierNext, tierText = town.tierText, tierLock = town.tierLock}
  end
end

function ns.ShowTown()
  if not town then return ns.ShowMenu() end
  S.run = nil
  sel = nil
  ns.ShowScreen("town")
  ShowTab(town.tab or "equipment")
  town:RefreshTier()
  if ns.StartMusic then ns.StartMusic({players = {}}, "Menu") end
end

-- town keys: Esc back to the menu, Enter starts a run, hotkeys press buttons
function ns.TownKey(key)
  if not town or not town:IsShown() then return false end
  if key == "ESCAPE" then town.back.fn(); return true end
  if key == "ENTER" then town.start.fn(); return true end
  local list = {town.start, town.back, town.tierPrev, town.tierNext}
  for _, b in pairs(town.tabs) do list[#list + 1] = b end
  if town.eq:IsShown() then for _, b in ipairs({town.equip, town.sell, town.unequip}) do if b:IsShown() then list[#list + 1] = b end end end
  for _, b in ipairs(list) do if b.hotkey == key and not b.disabled then b.fn(); return true end end
  return false
end
end)()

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
local function TabOf(id)
  for i, t in ipairs(TABS) do for _, x in ipairs(t.ids) do if x == id then return i end end end
end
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
  local ts = assets.tilesets[tilesNow] or assets.tilesets.summer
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

---------------------------------------------------------------------------
-- tooltips and the bottom panel
---------------------------------------------------------------------------
local function TowerTip(id)
  local d = TD.TOWERS[id]
  local b = d.base
  local lines = {d.role}
  if b.kind ~= "none" and b.baseDmg then
    lines[#lines + 1] = ("Damage %d, %.2g a second, reach %.1f"):format(b.baseDmg, b.baseRate or 1, b.range or 0)
  end
  local R = Run()
  lines[#lines + 1] = "~<Cost " .. (R and TD.BuildCost(R, id) or d.cost) .. "~>"
  local names = {}
  for _, pa in ipairs(d.paths) do names[#names + 1] = pa.name end
  lines[#lines + 1] = "Paths: " .. table.concat(names, ", ")
  return d.name, nil, table.concat(lines, "\n")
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
  setup = Screen(menu, "ui/Menu_background_without_title")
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
  scr = Screen(menu, nil)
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
  hud.waveBg = U.Line(hud.top, 8, 21, 66, 2, 0.1, 0.1, 0.1, "ARTWORK")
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
  panel.Card = Card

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
