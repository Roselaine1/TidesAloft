local T = {}
function T.every_file_loads(ns)
  assert(type(ns.NewGame) == "function", "the game rules loaded")
end
return T
