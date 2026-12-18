# Runs Tides Aloft's tests against the fake game in tests/mocks.lua, in Lua 5.1 like the game.
#   pip install lupa        (once)
#   python3 tests/run.py    every test file (tests/test_*.lua)
# The converted Warcraft II files (Data/*.lua) stay on your PC and aren't needed: the tests use the
# lore campaign maps in the repo (CustomMaps.lua) and the rules (Rules.lua).
# Prints one line per check; exits 1 if any failed.
import glob, os, sys
from lupa.lua51 import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

toc = open(os.path.join(ROOT, "TidesAloft.toc"), encoding="utf-8").read()
files = [l.strip().replace("\\", "/") for l in toc.splitlines() if l.strip().endswith(".lua")]


def fresh():
    """A new game client with the addon loaded; returns (lua, ns)."""
    lua = LuaRuntime(unpack_returned_tuples=True)
    load = lua.eval("function(src, name) local f, e = loadstring(src, '@' .. name); if not f then error(e, 0) end; return f end")
    load(open(os.path.join(HERE, "mocks.lua"), encoding="utf-8").read(), "tests/mocks.lua")()
    ns = lua.table()
    for f in files:
        path = os.path.join(ROOT, f)
        if f.startswith("Data/") and not os.path.exists(path):
            continue  # made on Rose's PC from her Warcraft II
        load(open(path, encoding="utf-8").read(), f)("TidesAloft", ns)
    return lua, load, ns


failed = 0
for path in sorted(glob.glob(os.path.join(HERE, "test_*.lua"))):
    name = os.path.basename(path)
    try:
        lua, load, ns = fresh()
        suite = load(open(path, encoding="utf-8").read(), "tests/" + name)()
        names = sorted(k for k in suite.keys())
    except Exception as e:  # the addon or the test file didn't load
        print("FAILED %s: %s" % (name, e)); failed += 1; continue
    for t in names:
        try:
            lua, load, ns = fresh()  # every test starts from a newly loaded addon
            load(open(path, encoding="utf-8").read(), "tests/" + name)()[t](ns)
            print("ok  %s: %s" % (name[5:-4], t.replace("_", " ")))
        except Exception as e:
            print("FAILED %s: %s: %s" % (name[5:-4], t.replace("_", " "), e)); failed += 1
print("ALL PASSED" if not failed else "%d FAILED" % failed)
sys.exit(1 if failed else 0)
