-- Tides Aloft: the Survivors arena screens (moved out of UI.lua; what it uses from there comes in ns.UIKit).
local _, ns = ...
local K = ns.UIKit
local DB, IconSlot, IconSprite, Img, Label, NewText, PaintFrame, R, Screen, SetFrame, Sprite, WButton, screens = K.DB, K.IconSlot, K.IconSprite, K.Img, K.Label, K.NewText, K.PaintFrame, K.R, K.Screen, K.SetFrame, K.Sprite, K.WButton, K.screens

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
  Line(hud.top, 8, 8, 470, 12, 0.06, 0.06, 0.06, "ARTWORK")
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
  Label(hud.bottom, "small", 558, 4, "Space")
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
  scr = Screen(K.menu(), nil)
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
  pick = Screen(K.menu(), "ui/Menu_background_without_title")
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
  if not K.assets().tilesets[G[1]] then G = GROUND.summer end
  local ts = K.assets().tilesets[G[1]]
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
