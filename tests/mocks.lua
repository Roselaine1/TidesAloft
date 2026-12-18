-- A fake WoW client for addon tests (Lua 5.1, like the game).
-- Frames, textures and font strings accept any method call; the ones that report something
-- (sizes, shown, text) keep what was set so the addon reads back sensible values.

local now = 1000
function GetTime() return now end
function AdvanceTime(dt) now = now + dt end
function debugprofilestop() return now * 1000 end
function GetFramerate() return 60 end
time = os.time
date = os.date
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove = table.insert, table.remove
strsplit = function(sep, s)
  local out = {}
  for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
  return unpack(out)
end
geterrorhandler = function() return function(e) error(e, 2) end end

PRINTED = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) PRINTED[#PRINTED + 1] = msg end }
print = function(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end PRINTED[#PRINTED + 1] = table.concat(t, " ") end

local Widget = {}
local function widget(kind, parent)
  local w = { _kind = kind, _shown = true, _w = 100, _h = 100, _parent = parent, _scripts = {}, _children = {} }
  return setmetatable(w, Widget)
end
local methods = {
  IsShown = function(s) return s._shown end,
  IsVisible = function(s) return s._shown and (not s._parent or s._parent:IsVisible()) end,
  Show = function(s) s._shown = true end,
  Hide = function(s) s._shown = false end,
  SetShown = function(s, v) s._shown = v and true or false end,
  SetSize = function(s, w, h) s._w, s._h = w, h end,
  SetWidth = function(s, w) s._w = w end,
  SetHeight = function(s, h) s._h = h end,
  GetWidth = function(s) return s._w end,
  GetHeight = function(s) return s._h end,
  GetSize = function(s) return s._w, s._h end,
  GetScale = function() return 1 end,
  GetEffectiveScale = function() return 1 end,
  GetCenter = function(s) return s._w / 2, s._h / 2 end,
  GetLeft = function() return 0 end, GetBottom = function() return 0 end,
  GetRight = function(s) return s._w end, GetTop = function(s) return s._h end,
  GetParent = function(s) return s._parent end,
  GetAlpha = function(s) return s._alpha or 1 end,
  SetAlpha = function(s, a) s._alpha = a end,
  GetFrameLevel = function(s) return s._level or 1 end,
  SetFrameLevel = function(s, l) s._level = l end,
  GetFrameStrata = function() return "MEDIUM" end,
  SetText = function(s, t) s._text = t end,
  GetText = function(s) return s._text end,
  GetStringWidth = function(s) return #(tostring(s._text or "")) * 7 end,
  GetStringHeight = function() return 12 end,
  GetNumLines = function() return 1 end,
  GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end,
  SetFont = function() return true end,
  SetScript = function(s, ev, fn) s._scripts[ev] = fn end,
  HookScript = function(s, ev, fn) s._scripts[ev] = s._scripts[ev] or fn end,
  GetScript = function(s, ev) return s._scripts[ev] end,
  CreateTexture = function(s) return widget("Texture", s) end,
  CreateMaskTexture = function(s) return widget("Texture", s) end,
  CreateFontString = function(s) return widget("FontString", s) end,
  CreateLine = function(s) return widget("Line", s) end,
  CreateAnimationGroup = function(s) return widget("AnimationGroup", s) end,
  CreateAnimation = function(s) return widget("Animation", s) end,
  GetChildren = function(s) return unpack(s._children) end,
  GetRegions = function() return end,
  GetName = function(s) return s._name end,
  GetObjectType = function(s) return s._kind end,
  IsObjectType = function(s, t) return s._kind == t end,
  IsMouseOver = function() return false end,
  IsEnabled = function(s) return s._enabled ~= false end,
  Enable = function(s) s._enabled = true end,
  Disable = function(s) s._enabled = false end,
  GetChecked = function(s) return s._checked end,
  SetChecked = function(s, v) s._checked = v end,
  GetValue = function(s) return s._value or 0 end,
  SetValue = function(s, v) s._value = v end,
  GetMinMaxValues = function() return 0, 1 end,
  GetTexture = function(s) return s._texture end,
  SetTexture = function(s, t) s._texture = t; return true end,
  GetNumPoints = function() return 1 end,
  GetPoint = function() return "CENTER", UIParent, "CENTER", 0, 0 end,
  GetCursorPosition = function() return 0 end,
  HasFocus = function() return false end,
  GetVerticalScroll = function() return 0 end,
  GetHorizontalScroll = function() return 0 end,
  GetVerticalScrollRange = function() return 0 end,
  GetNumChildren = function(s) return #s._children end,
  IsPlaying = function() return false end,
  IsForbidden = function() return false end,
  RegisterEvent = function(s, ev) local e = rawget(s, "_events") or {}; s._events = e; e[ev] = true end,
  UnregisterEvent = function(s, ev) local e = rawget(s, "_events"); if e then e[ev] = nil end end,
  IsProtected = function() return false end,
  GetDebugName = function(s) return s._name or "?" end,
}
-- any other method is accepted and does nothing; fields (the mock's own "_" ones and whatever the
-- addon stores on its frames) read as nil until set
WidgetMethods = methods   -- (tests can add methods)
Widget.__index = function(_, k)
  if methods[k] then return methods[k] end
  if type(k) == "string" and k:match("^[A-Z]") then return function() end end
  return nil
end

FRAMES = {}
function CreateFrame(kind, name, parent)
  local f = widget(kind or "Frame", parent)
  FRAMES[#FRAMES + 1] = f
  f._name = name
  if name then _G[name] = f end
  if parent and parent._children then parent._children[#parent._children + 1] = f end
  return f
end
UIParent = widget("Frame"); UIParent._w, UIParent._h = 1920, 1080
WorldFrame = UIParent
Minimap = CreateFrame("Minimap", "Minimap", UIParent)
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
ChatFontNormal = widget("Font")
AddonCompartmentFrame = { RegisterAddon = function() end }
UISpecialFrames = {}
SlashCmdList = {}
MenuUtil = { CreateContextMenu = function() end }

TIMERS = {}
C_Timer = {
  After = function(_, fn) TIMERS[#TIMERS + 1] = fn end,
  NewTicker = function(_, fn) local t = { Cancel = function(self) self.cancelled = true end }; return t end,
  NewTimer = function(_, fn) TIMERS[#TIMERS + 1] = fn; return { Cancel = function() end } end,
}
function RunTimers() local list = TIMERS; TIMERS = {}; for _, fn in ipairs(list) do fn() end end
C_AddOns = { GetAddOnMetadata = function() return "test" end, IsAddOnLoaded = function() return true end }

local cvars = {}
GetCVar = function(k) return cvars[k] end
SetCVar = function(k, v) cvars[k] = v end
SOUNDS = {}
PlaySoundFile = function(file) SOUNDS[#SOUNDS + 1] = file; return true, #SOUNDS end
PlayMusic = function() return true end
StopMusic = function() end
StopSound = function() end
GetCursorPosition = function() return 0, 0 end
GetPhysicalScreenSize = function() return 3840, 2160 end
GetMouseFocus = function() return nil end
GetMouseFoci = function() return {} end
IsShiftKeyDown = function() return false end
IsControlKeyDown = function() return false end
IsAltKeyDown = function() return false end
IsMouseButtonDown = function() return false end
InCombatLockdown = function() return false end
UnitOnTaxi = function() return false end
SetCursor = function() end

-- send a game event to every frame that registered it
function Fire(event, ...)
  for _, f in ipairs(FRAMES) do
    local e = rawget(f, "_events")
    if e and e[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

-- every shown frame's OnUpdate, for dt seconds in steps (the game's frame loop)
function RunFrames(seconds, step)
  step = step or 1 / 30
  for _ = 1, math.floor(seconds / step) do
    AdvanceTime(step)
    for _, f in ipairs(FRAMES) do
      local fn = f._scripts.OnUpdate
      if fn and f:IsShown() then fn(f, step) end
    end
    RunTimers()
  end
end
