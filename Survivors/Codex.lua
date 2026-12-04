-- TidesAloft Survivors: codex
local ADDON, ns = ...
local S = ns.SURV
local K1, K2 = "q7Lm2Vx9", "Rt4Zp1Kc"
local BLOB = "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"

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local IDX = {}
for i = 1, 64 do IDX[B64:byte(i)] = i - 1 end
local floor = math.floor
local function bxor(a, b)
  local r, p = 0, 1
  for _ = 1, 8 do
    local x, y = a % 2, b % 2
    if x ~= y then r = r + p end
    a, b, p = floor(a / 2), floor(b / 2), p * 2
  end
  return r
end
local function unpack64(s)
  local out, n = {}, 0
  for i = 1, #s - 3, 4 do
    local a, b, c, d = IDX[s:byte(i)], IDX[s:byte(i + 1)], IDX[s:byte(i + 2)], IDX[s:byte(i + 3)]
    local v = a * 262144 + b * 4096 + (c or 0) * 64 + (d or 0)
    n = n + 1; out[n] = floor(v / 65536)
    if c then n = n + 1; out[n] = floor(v / 256) % 256 end
    if d then n = n + 1; out[n] = v % 256 end
  end
  return out
end
local function Decode()
  local key = K1 .. K2
  local bytes, chars = unpack64(BLOB), {}
  for i = 1, #bytes do chars[i] = string.char(bxor(bytes[i], key:byte((i - 1) % #key + 1))) end
  return table.concat(chars)
end
-- "a.b.c = value" lines into nested tables: numbers stay numbers, "1,2" is a list
local function Parse(text)
  local root = {}
  for line in text:gmatch("[^\n]+") do
    local path, v = line:match("^([%w%._]+)%s*=%s*(.-)%s*$")
    if path then
      local t, last = root, nil
      for part in path:gmatch("[^%.]+") do
        if last then t[last] = t[last] or {}; t = t[last] end
        last = part
      end
      if v:find(",") and v:match("^[%d,]+$") then
        local list = {}
        for n in v:gmatch("%d+") do list[#list + 1] = tonumber(n) end
        t[last] = list
      elseif last == "voice" then
        t[last] = tonumber(v) ~= 0 and {tonumber(v)} or {}
      else
        t[last] = tonumber(v) or v
      end
    end
  end
  return root
end
local cache
function S.Codex()
  if not cache then cache = Parse(Decode()) end
  return cache
end
-- names and words onto the heroes and their weapons
do
  local C = S.Codex()
  for id, H in pairs(S.HEROES or {}) do
    local t = C[id]
    if H.secret and t then
      H.name, H.title = t.name, t.title
      local sk = S.SKILLS and S.SKILLS[H.skill]
      if sk and t.skill then sk.name, sk.desc = t.skill.name, t.skill.desc end
    end
  end
end
function S.CodexText(path)
  local t = S.Codex()
  for part in path:gmatch("[^%.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end
