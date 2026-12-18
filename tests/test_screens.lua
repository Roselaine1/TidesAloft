-- The screens, opened in the fake client: they build and draw without errors
-- (the pictures themselves come from the player's Warcraft II, which the tests don't have).
local T = {}

local function build(ns)
  Fire("ADDON_LOADED", "TidesAloft")   -- builds the window, as when the game loads the addon
  ns.ShowMenu()
end

function T.the_main_menu_opens(ns)
  build(ns)
  assert(ns.Debug.main(), "the window was made")
end

function T.survivors_starts_plays_and_leaves(ns)
  build(ns)
  local S = ns.SURV
  ns.BuildSurvivors()
  local hero = next(S.HEROES)
  S.Start(hero)
  assert(S.run, "a run started")
  for _ = 1, 120 do S.Frame(0.05) end
  S.ShowCharacter(true); S.ShowCharacter(false)
  S.TogglePause(true); S.TogglePause(false)
  S.Leave()
end

function T.the_survivors_town_opens(ns)
  build(ns)
  ns.BuildTown()
  ns.ShowTown()
end

function T.hold_the_line_starts_and_plays(ns)
  build(ns)
  local TD = ns.TD
  ns.BuildTD()
  TD.Start(next(TD.MAPS), 1)
  assert(TD.run, "a tower defence run started")
  TD.Go()
  for _ = 1, 120 do TD.Frame(0.05) end
  TD.PutAway()
end

return T
