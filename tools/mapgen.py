"""mapgen.py - turn a text layout into a real Warcraft II map.

Each layout in CustomMaps/src/<id>.txt becomes CustomMaps/<id>.pud (a map Warcraft II's own
editor can open) and an entry in CustomMaps.lua, which the addon loads after your converted data,
so new missions arrive with an ordinary GitHub Desktop pull. The tile graphics still come from your
own copy of Warcraft II: the files here only say which tile goes where.

Run (from the addon folder): py tools/mapgen.py            every layout
                             py tools/mapgen.py <layout.txt> just that one (CustomMaps.lua still lists all)
The layout format is in CustomMaps/src/README.md. Standard library only; nothing is downloaded.
"""
import glob
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import war2convert as W  # noqa: E402  (TABLES, TILESETS, SMS_UNIT_NAMES, parse_pud, encode_map, lua)

# terrain kinds by Warcraft II's solid tile slot (the same slots in all four tilesets; summer's names)
SLOT = {"light-water": 1, "dark-water": 2, "light-coast": 3, "dark-coast": 4,
        "light-grass": 5, "dark-grass": 6, "forest": 7, "rocks": 8}
CHAR = {"~": "dark-water", "-": "light-water", ",": "light-coast", "=": "dark-coast",
        ".": "light-grass", ":": "dark-grass", "T": "forest", "^": "rocks"}
# the transitions Warcraft II has tiles for: mixed slot -> (first, second) terrain
MIXED = [("dark-water", "light-water"), ("light-water", "light-coast"), ("dark-coast", "light-coast"),
         ("rocks", "light-coast"), ("light-coast", "light-grass"), ("dark-grass", "light-grass"),
         ("forest", "light-grass")]
PAIR = {frozenset(p): (i, p[0]) for i, p in enumerate(MIXED)}
NEXT = {}   # terrain -> its neighbours in the transition tree
for a, b in MIXED:
    NEXT.setdefault(a, []).append(b)
    NEXT.setdefault(b, []).append(a)
# a mixed tile's pattern: which of its corners hold the slot's FIRST terrain (top-left 1, top-right 2,
# bottom-left 4, bottom-right 8), minus one. Read off Warcraft II's own maps: for every mixed tile in
# the converted summer and winter maps, the solid tiles diagonally beside it agree with this, every time.
QUAD = {p: p + 1 for p in range(14)}
# where tiles disagree about a corner, the one drawn with more weight keeps it
WEIGHT = {"forest": 7, "rocks": 7, "dark-water": 6, "dark-grass": 5, "dark-coast": 5,
          "light-water": 4, "light-grass": 3, "light-coast": 2}
OWNER = {"person": 5, "computer": 4, "neutral": 2, "nobody": 3, "rescue": 6}   # (rescue: waits to join you)


def read_layout(path):
    """CustomMaps/src/<id>.txt -> {id, name, tileset, w, h, players, units, terrain}"""
    lay = {"players": [], "units": [], "terrain": []}
    rows = None
    for raw in open(path, encoding="utf-8"):
        line = raw.rstrip("\n")
        if rows is not None:
            if line.strip():
                rows.append(line.rstrip())
            continue
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, _, val = line.partition(":")
        key, val = key.strip(), val.strip()
        if key == "terrain":
            rows = lay["terrain"]
        elif key in ("id", "name", "tileset"):
            lay[key] = val
        elif key == "size":
            lay["w"], lay["h"] = (int(v) for v in val.split())
        elif key == "player":
            parts = val.split()
            pl = {"n": int(parts[0]), "race": parts[1], "type": parts[2], "gold": 0, "wood": 0, "oil": 0,
                  "start": None, "ai": None}
            for kv in parts[3:]:
                k, _, v = kv.partition("=")
                if k == "start":
                    x, y = v.split(",")
                    pl["start"] = (int(x), int(y))
                elif k == "ai":
                    pl["ai"] = v
                else:
                    pl[k] = int(v)
            lay["players"].append(pl)
        elif key == "unit":
            parts = val.split()
            kind, owner, x, y = parts[0], int(parts[1]), int(parts[2]), int(parts[3])
            lay["units"].append((kind, owner, x, y, int(parts[4]) if len(parts) > 4 else 0))
        else:
            raise ValueError("%s: unknown line %r" % (path, line))
    if len(lay["terrain"]) != lay["h"] or any(len(r) != lay["w"] for r in lay["terrain"]):
        raise ValueError("%s: terrain must be %d rows of %d" % (path, lay["h"], lay["w"]))
    bad = {c for r in lay["terrain"] for c in r} - set(CHAR)
    if bad:
        raise ValueError("%s: unknown terrain characters %s" % (path, "".join(sorted(bad))))
    if lay.get("tileset") not in W.TILESETS:
        raise ValueError("%s: tileset must be one of %s" % (path, ", ".join(W.TILESETS)))
    return lay


def _toward(a, b):
    """the step from terrain a toward terrain b in the transition tree"""
    seen, todo = {a: None}, [a]
    while todo:
        cur = todo.pop(0)
        if cur == b:
            break
        for n in NEXT[cur]:
            if n not in seen:
                seen[n] = cur
                todo.append(n)
    step = b
    while seen[step] != a:
        step = seen[step]
    return step


def build_corners(lay):
    """(h+1) rows of (w+1) corner terrains, made legal: each tile's four corners hold one terrain,
    or two that Warcraft II has transition tiles for"""
    w, h, rows = lay["w"], lay["h"], lay["terrain"]
    C = [[None] * (w + 1) for _ in range(h + 1)]
    for cy in range(h + 1):
        for cx in range(w + 1):
            cands = [CHAR[rows[y][x]] for y in (cy - 1, cy) for x in (cx - 1, cx) if 0 <= x < w and 0 <= y < h]
            C[cy][cx] = max(cands, key=lambda t: (WEIGHT[t], cands.count(t)))
    # Make every tile legal with changes that only ever move toward the bridging kinds (shallow water,
    # coast, grass), along a chain with no loops: deep water -> shallow; rock, dark coast -> coast;
    # dark grass, forest -> grass -> coast. So it always settles, and every tile ends up holding one
    # kind or a pair Warcraft II has tiles for.
    WATER = ("dark-water", "light-water")
    OK = {"dark-water": {"dark-water", "light-water"},
          "rocks": {"rocks", "light-coast"}, "dark-coast": {"dark-coast", "light-coast"},
          "dark-grass": {"dark-grass", "light-grass"}, "forest": {"forest", "light-grass"}}
    for _ in range(1000):
        changed = False
        for y in range(h):
            for x in range(w):
                cs = [(y, x), (y, x + 1), (y + 1, x), (y + 1, x + 1)]
                kinds = {C[a][b] for a, b in cs}
                if len(kinds) == 1:
                    continue
                wet = any(k in WATER for k in kinds)
                for a, b in cs:
                    t = C[a][b]
                    new = t
                    if t == "dark-water" and "light-coast" in kinds:
                        new = "light-water"
                    elif t not in WATER and t != "light-coast" and wet:
                        new = "light-coast"
                    elif t in OK and t != "dark-water" and not kinds <= OK[t]:
                        new = "light-coast" if t in ("rocks", "dark-coast") else "light-grass"
                    elif t == "light-grass" and kinds & {"rocks", "dark-coast"}:
                        continue   # (the rock or dark coast gives way, not the grass)
                    if new != t:
                        C[a][b] = new
                        changed = True
        if not changed:
            return C
    raise ValueError("%s: terrain didn't settle" % lay["id"])


def _variant(lst, x, y):
    good = [i for i, g in enumerate(lst) if g]
    return good[(x * 7 + y * 13 + (x * y) % 5) % len(good)] if good else 0


def build_tiles(lay):
    """PUD tile numbers, row by row"""
    C = build_corners(lay)
    tset = W.TABLES["tilesets"][lay["tileset"]]
    out = []
    for y in range(lay["h"]):
        for x in range(lay["w"]):
            tl, tr, bl, br = C[y][x], C[y][x + 1], C[y + 1][x], C[y + 1][x + 1]
            s = {tl, tr, bl, br}
            if len(s) == 1:
                slot = SLOT[tl]
                out.append(slot << 4 | _variant(tset["solid"][slot]["lists"][0], x, y))
                continue
            i, first = PAIR[frozenset(s)]
            mask = (tl == first) * 1 + (tr == first) * 2 + (bl == first) * 4 + (br == first) * 8
            p = mask - 1
            out.append((i + 1) << 8 | p << 4 | _variant(tset["mixed"][i]["lists"][p], x, y))
    return out


def _terrain_of(lay, tiles):
    return [W.tile_info(lay["tileset"], v)[1] for v in tiles]


def write_pud(lay, tiles):
    """the map as a .pud, with every section Warcraft II's editor expects"""
    w, h = lay["w"], lay["h"]
    owners, races = [OWNER["nobody"]] * 16, [0] * 16
    gold, wood, oil, ai = [0] * 16, [0] * 16, [0] * 16, [0] * 16
    owners[15], races[15] = OWNER["neutral"], 2
    for pl in lay["players"]:
        n = pl["n"]
        owners[n], races[n] = OWNER[pl["type"]], 1 if pl["race"] == "orc" else 0
        gold[n], wood[n], oil[n] = pl["gold"], pl["wood"], pl["oil"]
        if pl["ai"] in W.AI_TYPE_NAMES:
            ai[n] = W.AI_TYPE_NAMES.index(pl["ai"])
    terr = _terrain_of(lay, tiles)
    # movement and action maps, as Warcraft II's editor fills them from the tiles
    SQM = {"W": 0x0040, "C": 0x0002, "L": 0x0001, "F": 0x0081, "R": 0x0082, "X": 0x008D}
    REG = {"W": 0x4000, "C": 0x0000, "L": 0x0000, "F": 0xFAFF, "R": 0xFEFF, "X": 0xFDFF}
    units = []
    for pl in lay["players"]:
        if pl["start"]:
            units.append(struct.pack("<HHBBH", pl["start"][0], pl["start"][1], 95 if pl["race"] == "orc" else 94, pl["n"], 0))
    for kind, owner, x, y, data in lay["units"]:
        units.append(struct.pack("<HHBBH", x, y, W.SMS_UNIT_NAMES.index(kind), owner, data))

    def sec(name, body):
        return name.encode("latin1") + struct.pack("<I", len(body)) + body
    udta = struct.pack("<H", 1) + b"\0" * 5948      # "use Warcraft II's own unit data"
    ugrd = struct.pack("<H", 1) + b"\0" * 780       # "use Warcraft II's own upgrades"
    return b"".join([
        sec("TYPE", b"WAR2 MAP\0\0"),
        sec("VER ", struct.pack("<H", 0x13)),
        sec("DESC", lay["name"].encode("latin1", "replace")[:31].ljust(32, b"\0")),
        sec("OWNR", bytes(owners)),
        sec("ERA ", struct.pack("<H", W.TILESETS.index(lay["tileset"]))),
        sec("DIM ", struct.pack("<HH", w, h)),
        sec("UDTA", udta),
        sec("UGRD", ugrd),
        sec("SIDE", bytes(races)),
        sec("SGLD", struct.pack("<16H", *gold)),
        sec("SLBR", struct.pack("<16H", *wood)),
        sec("SOIL", struct.pack("<16H", *oil)),
        sec("AIPL", bytes(ai)),
        sec("MTXM", struct.pack("<%dH" % len(tiles), *tiles)),
        sec("SQM ", struct.pack("<%dH" % len(tiles), *(SQM.get(t, 1) for t in terr))),
        sec("OILM", b"\0" * (w * h)),
        sec("REGM", struct.pack("<%dH" % len(tiles), *(REG.get(t, 0) for t in terr))),
        sec("UNIT", b"".join(units)),
    ])


def build_all(paths=None):
    """write CustomMaps/<id>.pud for the given layouts (default: all) and CustomMaps.lua for all of them;
    returns the ids written to CustomMaps.lua"""
    src = sorted(glob.glob(os.path.join(ADDON, "CustomMaps", "src", "*.txt")))
    want = set(os.path.abspath(p) for p in (paths or src))
    maps, ids = [], []
    for path in src:
        lay = read_layout(path)
        tiles = build_tiles(lay)
        data = write_pud(lay, tiles)
        if os.path.abspath(path) in want:
            with open(os.path.join(ADDON, "CustomMaps", lay["id"] + ".pud"), "wb") as f:
                f.write(data)
        m = W.parse_pud(data)
        enc = W.encode_map("Campaign: " + lay["id"], m, need_art=False)
        enc["desc"] = lay["name"]
        maps.append(enc)
        ids.append(lay["id"])
    body = ",\n".join(W.lua(m) for m in maps)
    with open(os.path.join(ADDON, "CustomMaps.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- The lore campaigns' maps, made by tools/mapgen.py from CustomMaps/src (don't edit by hand).\n"
                "-- Only which tile goes where: the pictures come from your own Warcraft II, through the converter.\n"
                "TidesAloftData = TidesAloftData or {}\n"
                "TidesAloftData.maps = TidesAloftData.maps or {}\n"
                "local have = {}\n"
                "for _, m in ipairs(TidesAloftData.maps) do have[m.name] = true end\n"
                "for _, m in ipairs({\n" + body + "\n}) do\n"
                "  if not have[m.name] then have[m.name] = true; table.insert(TidesAloftData.maps, m) end\n"
                "end\n")
    return ids


if __name__ == "__main__":
    done = build_all(sys.argv[1:] or None)
    print("Maps: %s" % (", ".join(done) or "none"))
