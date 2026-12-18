local T = {}
function T.every_file_loads(ns)
  assert(type(ns.NewGame) == "function", "the game rules loaded")
end
-- every Warcraft II mission's victory and defeat checks build against the game's API
function T.every_mission_condition_builds(ns)
  local api = setmetatable({}, {__index = function() return function() return 0 end end})
  local n = 0
  for level, c in pairs(ns.CAMPAIGNS) do
    for i, cond in ipairs(c.triggers or {}) do
      if cond.build then
        local ok, fn = pcall(cond.build, api)
        assert(ok and type(fn) == "function", level .. " condition " .. i .. ": " .. tostring(fn))
        if not level:find("^cc_") then  -- (the lore campaigns' conditions read a running game)
          local ran, err = pcall(fn)
          assert(ran, level .. " condition " .. i .. " runs: " .. tostring(err))
        end
        n = n + 1
      end
    end
  end
  assert(n > 50, "the campaign conditions are there (" .. n .. ")")
end

return T
