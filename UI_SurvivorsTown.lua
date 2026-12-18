-- Tides Aloft: the Survivors town between runs (moved out of UI.lua; what it uses from there comes in ns.UIKit).
local _, ns = ...
local K = ns.UIKit
local IconSlot, IconSprite, Label, NewText, PaintFrame, R, Screen, SetFrame, Sprite, WButton, screens = K.IconSlot, K.IconSprite, K.Label, K.NewText, K.PaintFrame, K.R, K.Screen, K.SetFrame, K.Sprite, K.WButton, K.screens

---------------------------------------------------------------------------
-- Survivors: the town between runs — hero choice, equipment (paperdoll,
-- stash, tooltip and compare), shop, Start Run. Warcraft II panels,
-- buttons and fonts; item icons from the tileset icon sheet.
---------------------------------------------------------------------------
; (function()
local S = ns.SURV
if not S then return end
local floor = math.floor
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
  local pages = math.ceil(#S.CHALLENGES / 10) -- luacheck: ignore 411 (the challenge pages)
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
  local sp = CreateFrame("Frame", nil, st); sp:SetAllPoints(st); sp:Hide() -- luacheck: ignore 411 (the next page)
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
  town = Screen(K.menu(), nil)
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
    local n = S.CountBelow(p, 4)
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
