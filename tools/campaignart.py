"""campaignart.py - the lore campaigns' sprite sheets into the game's textures.

Each sheet lives in CampaignArt/src/<name>/: sheet.png (frames in a grid, like Warcraft II's own
sheets: one column per facing) and sheet.json {"fw": frame width, "fh": frame height,
"cols": columns, "count": frames}. Run (from the addon folder): py tools/campaignart.py
It writes CampaignArt/<name>.tga (more pages for tall sheets) and CampaignArt.lua, which registers
each as the sprite "campaign/<name>". These files are tracked in the repo and ship with the addon.
A unit uses one with file = "campaign/<name>", and standin = a Warcraft II sprite for when it's missing.
Standard library only; nothing is downloaded.
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import war2convert as W  # noqa: E402  (pow2, lua)
from secretart import read_png  # noqa: E402

TEX = "Interface\\AddOns\\TidesAloft\\CampaignArt\\"
MAX_PAGE = 2048


def write_tga32(path, rows, width):
    """rows: lists of (r, g, b, a), top first. Uncompressed 32-bit, power-of-two, stored bottom row
    first like the converter's own textures (which WoW is known to read)."""
    tw, th = W.pow2(width), W.pow2(len(rows))
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, tw, th, 32, 0x08))
    blank = b"\0\0\0\0"
    for y in range(th - 1, -1, -1):
        row = rows[y] if y < len(rows) else []
        for x in range(tw):
            if x < len(row):
                r, g, b, a = row[x]
                out += bytes((b, g, r, a)) if a else blank
            else:
                out += blank
    with open(path, "wb") as f:
        f.write(out)
    return tw, th


def build_sheet(src_dir, out_dir, name):
    meta = json.load(open(os.path.join(src_dir, "sheet.json")))
    w, h, rows = read_png(os.path.join(src_dir, "sheet.png"))
    fw, fh, cols, count = meta["fw"], meta["fh"], meta["cols"], meta["count"]
    nrows = -(-count // cols)
    if w < fw * cols or h < fh * nrows:
        raise ValueError("%s: sheet.png is %dx%d, too small for %d frames of %dx%d in %d columns" % (name, w, h, count, fw, fh, cols))
    per = max(1, MAX_PAGE // fh)
    pages = []
    for n, r0 in enumerate(range(0, nrows, per)):
        page = name + ("" if n == 0 else "_" + str(n + 1))
        part = [rows[y][:fw * cols] for y in range(r0 * fh, min(nrows, r0 + per) * fh)]
        tw, th = write_tga32(os.path.join(out_dir, page + ".tga"), part, fw * cols)
        pages.append({"path": TEX + page, "tw": tw, "th": th, "row0": r0, "rows": min(per, nrows - r0)})
    return {"fw": fw, "fh": fh, "cols": cols, "count": count, "pages": pages}


def build_all(art_dir=None, lua_path=None):
    """every sheet in <art_dir>/src -> textures in art_dir and the registry at lua_path; returns the entries"""
    art_dir = art_dir or os.path.join(ADDON, "CampaignArt")
    lua_path = lua_path or os.path.join(ADDON, "CampaignArt.lua")
    src = os.path.join(art_dir, "src")
    entries = {}
    for name in sorted(os.listdir(src)) if os.path.isdir(src) else []:
        d = os.path.join(src, name)
        if os.path.exists(os.path.join(d, "sheet.png")) and os.path.exists(os.path.join(d, "sheet.json")):
            entries["campaign/" + name] = build_sheet(d, art_dir, name)
    with open(lua_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- The lore campaigns' own sprites, made by tools/campaignart.py from CampaignArt/src (don't edit by hand).\n"
                "TidesAloftData = TidesAloftData or {}\n"
                "TidesAloftData.assets = TidesAloftData.assets or {tilesets = {}, sprites = {}, icons = {}}\n"
                "TidesAloftData.assets.sprites = TidesAloftData.assets.sprites or {}\n"
                "for k, v in pairs(" + W.lua(entries) + ") do TidesAloftData.assets.sprites[k] = v end\n")
    return entries


if __name__ == "__main__":
    done = build_all()
    print("Campaign sprites: %s" % (", ".join(sorted(done)) or "none yet"))
