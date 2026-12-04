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
      H.main = t.main or H.main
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
