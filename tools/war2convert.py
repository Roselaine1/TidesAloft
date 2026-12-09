#!/usr/bin/env python3
"""
war2convert.py - turn YOUR copy of Warcraft II into data the TidesAloft
WoW addon can load.

  python war2convert.py  "C:\\path\\to\\Warcraft II"            everything
  python war2convert.py  "C:\\path\\to\\Warcraft II" --sounds   only sounds/music
  python war2convert.py  "C:\\path\\to\\Warcraft II" --movies   only the movies and campaign endings

Sound and music need FFmpeg: either have ffmpeg on your PATH, or run
  py -m pip install imageio-ffmpeg

It looks for the main data archive in that folder (any of):
  DATA\\MAINDAT.WAR            (original DOS CD / install)
  SUPPORT\\TOMES\\TOME.1       (Battle.net Edition / GOG)
and also picks up any loose *.PUD maps (and Wargus *.sms maps) it finds.

Output goes into ../Art and ../Data next to this script (i.e. inside the
TidesAloft addon folder). Nothing from Warcraft II is bundled with the addon;
everything is generated from the files you own.

Format knowledge is ported from Wargus' wartool (GPL-2), (c) the Stratagus
Project. Standard library only - no pip installs needed.
"""
import gzip
import io
import wave
import itertools
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
import json
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)  # so the bundled mpq.py is always importable
ADDON = os.path.dirname(HERE)
ART_DIR = os.path.join(ADDON, "Art")
DATA_DIR = os.path.join(ADDON, "Data")
ADDON_TEX = "Interface\\AddOns\\TidesAloft\\Art\\"
MAX_TEX = 2048

TABLES = json.load(open(os.path.join(HERE, "wc2tables.json")))

# Player colour ramps (palette indices 208-211), from Wargus stratagus.lua
PLAYER_COLORS = {
    "blue": [(12, 72, 204), (4, 40, 160), (0, 20, 116), (0, 4, 76)],
    "red": [(164, 0, 0), (124, 0, 0), (92, 4, 0), (68, 4, 0)],
}

TILESETS = ["summer", "winter", "wasteland", "swamp"]   # PUD ERA order
TILESET_PAL = {"summer": 2, "winter": 18, "wasteland": 10}
TILESET_ENTRIES = {  # pal, mega, mini, map
    "summer": (2, 3, 4, 5), "winter": (18, 19, 20, 21), "wasteland": (10, 11, 12, 13)}
# Beyond the Dark Portal / Battle.net Edition / Remastered archives also carry swamp
SWAMP_ENTRIES = (438, 439, 440, 441)


def enable_swamp(arc):
    try:
        if arc.count > 441 and len(arc.entry(439)) >= 32 * 16 and len(arc.entry(438)) >= 768:
            TILESET_ENTRIES["swamp"] = SWAMP_ENTRIES
            TILESET_PAL["swamp"] = 438
            return True
    except Exception:  # noqa
        pass
    return False



LOG_FILE = None


def log(*a):
    print(*a)
    sys.stdout.flush()
    if LOG_FILE:
        try:
            LOG_FILE.write(" ".join(str(x) for x in a) + "\n")
            LOG_FILE.flush()
        except Exception:  # noqa - the log is only a help
            pass


# --------------------------------------------------------------------------
# WAR archive (port of wartool OpenArchive / ExtractEntry)
# --------------------------------------------------------------------------
class WarArchive:
    def __init__(self, path):
        self.buf = open(path, "rb").read()
        magic, self.count, self.type_id = struct.unpack_from("<IHH", self.buf, 0)
        if magic != 0x19:
            raise SystemExit("%s: wrong magic %08x (expected 0x19). Is this a DOS/BNE "
                             "Warcraft II data file?" % (path, magic))
        self.offsets = list(struct.unpack_from("<%dI" % self.count, self.buf, 8))
        self.cache = {}

    def entry(self, idx):
        if idx in self.cache:
            return self.cache[idx]
        off = self.offsets[idx]
        head = struct.unpack_from("<I", self.buf, off)[0]
        flags, length = head >> 24, head & 0xFFFFFF
        src = off + 4
        if flags == 0x00:
            out = self.buf[src:src + length]
        elif flags == 0x20:
            out = _decompress(self.buf, src, length)
        else:
            raise ValueError("entry %d: unknown flags %x" % (idx, flags))
        self.cache[idx] = out
        return out


def _decompress(buf, cp, length):
    ring = bytearray(4096)
    out = bytearray()
    bi = 0
    while len(out) < length:
        bflags = buf[cp]
        cp += 1
        for _ in range(8):
            if bflags & 1:
                b = buf[cp]
                cp += 1
                out.append(b)
                ring[bi & 0xFFF] = b
                bi += 1
            else:
                o = buf[cp] | (buf[cp + 1] << 8)
                cp += 2
                n = (o >> 12) + 3
                o &= 0xFFF
                while n:
                    b = ring[o & 0xFFF]
                    o += 1
                    ring[bi & 0xFFF] = b
                    bi += 1
                    out.append(b)
                    n -= 1
                    if len(out) >= length:
                        break
            if len(out) >= length:
                break
            bflags >>= 1
    return bytes(out)


def palette(arc, idx, color=None):
    raw = arc.entry(idx)
    pal = [(min(255, raw[i * 3] << 2), min(255, raw[i * 3 + 1] << 2), min(255, raw[i * 3 + 2] << 2))
           for i in range(256)]
    if color:
        for k, rgb in enumerate(PLAYER_COLORS[color]):
            pal[208 + k] = rgb
    return pal


# --------------------------------------------------------------------------
# Images
# --------------------------------------------------------------------------
def pow2(n):
    p = 16
    while p < n:
        p <<= 1
    return p


def write_tga(path, idx_rows, width, pal, transparent=255, bgra=None):
    """idx_rows: list of bytes rows (palette indices), top row first.
    Writes 32bpp RLE TGA, bottom-left origin, padded to power of two."""
    tw, th = pow2(width), pow2(len(idx_rows))
    if bgra is None:
        bgra = [bytes((b, g, r, 255)) for (r, g, b) in pal]
        if transparent is not None:
            bgra[transparent] = b"\0\0\0\0"
    blank = bytes([transparent if transparent is not None else 0]) * tw
    rows = [r + blank[:tw - len(r)] for r in idx_rows] + [blank] * (th - len(idx_rows))
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 10, 0, 0, 0, 0, 0, tw, th, 32, 8))
    for row in reversed(rows):
        raw = bytearray()

        def flush_raw():
            for i in range(0, len(raw), 128):
                chunk = raw[i:i + 128]
                out.append(len(chunk) - 1)
                for v in chunk:
                    out.extend(bgra[v])
            raw.clear()
        for v, grp in itertools.groupby(row):
            n = len(list(grp))
            if n == 1:
                raw.append(v)
                continue
            flush_raw()
            while n:
                k = min(n, 128)
                out.append(0x80 | (k - 1))
                out.extend(bgra[v])
                n -= k
        flush_raw()
    with open(path, "wb") as f:
        f.write(out)
    return tw, th


def decode_gfx(data, data2=None, start2=0):
    """Port of ConvertGraphic(gfx=1). Returns (count, fw, fh, cols, rows_of_bytes)."""
    count, fw, fh = struct.unpack_from("<HHH", data, 0)
    ipr = 5 if count >= 5 else 1
    nrows = (count + ipr - 1) // ipr
    W = fw * ipr
    img = bytearray([255]) * (W * fh * nrows)
    for i in range(count):
        src = data2 if (data2 is not None and i >= start2) else data
        xoff, yoff, w, h, off = struct.unpack_from("<BBBBI", src, 6 + i * 8)
        ox = (i % ipr) * fw + xoff
        oy = (i // ipr) * fh + yoff
        for y in range(h):
            sp = off + struct.unpack_from("<H", src, off + y * 2)[0]
            base = (oy + y) * W + ox
            x = 0
            while x < w:
                c = src[sp]
                sp += 1
                if c & 0x80:
                    x += c & 0x7F
                elif c & 0x40:
                    n = c & 0x3F
                    img[base + x:base + x + n] = bytes([src[sp]]) * n
                    sp += 1
                    x += n
                else:
                    n = c & 0x3F
                    img[base + x:base + x + n] = src[sp:sp + n]
                    sp += n
                    x += n
    rows = [bytes(img[r * W:(r + 1) * W]) for r in range(fh * nrows)]
    return count, fw, fh, ipr, rows


# team colour pixels (palette 208-211) go to a grey mask the addon tints per player
TEAM = {208: 255, 209: 194, 210: 143, 211: 102}
MASK_BGRA = [b"\0\0\0\0"] * 256
for _i, _v in TEAM.items():
    MASK_BGRA[_i] = bytes((_v, _v, _v, 255))
_KEEP_TEAM = bytes(i if i in TEAM else 255 for i in range(256))


def safe_name(path):
    return re.sub(r"[^A-Za-z0-9]+", "_", path).strip("_").lower()


def save_sprite(name, decoded, pal, mask=False):
    count, fw, fh, cols, rows = decoded
    frame_rows = (count + cols - 1) // cols
    per_page = max(1, MAX_TEX // fh)
    pages = []
    for p, r0 in enumerate(range(0, frame_rows, per_page)):
        nr = min(per_page, frame_rows - r0)
        fname = "%s_%d" % (name, p) if frame_rows > per_page else name
        part = rows[r0 * fh:(r0 + nr) * fh]
        tw, th = write_tga(os.path.join(ART_DIR, fname + ".tga"), part, fw * cols, pal)
        page = {"path": ADDON_TEX + fname, "tw": tw, "th": th, "row0": r0, "rows": nr}
        if mask:
            mrows = [r.translate(_KEEP_TEAM) for r in part]
            if any(any(b != 255 for b in r) for r in mrows):
                write_tga(os.path.join(ART_DIR, fname + "_m.tga"), mrows, fw * cols, pal, bgra=MASK_BGRA)
                page["mask"] = ADDON_TEX + fname + "_m"
        pages.append(page)
    return {"fw": fw, "fh": fh, "cols": cols, "count": count, "pages": pages}


def convert_tileset(arc, name):
    pale, mege, mine, _ = TILESET_ENTRIES[name]
    mega, mini = arc.entry(mege), arc.entry(mine)
    n = len(mega) // 32
    W = 16 * 32
    nrows = (n + 15) // 16
    img = bytearray(W * nrows * 32)
    flip = [7, 6, 5, 4, 3, 2, 1, 0]
    for i in range(n):
        tx, ty = (i % 16) * 32, (i // 16) * 32
        if i < 16:  # fog tiles are stored raw
            for y in range(32):
                o = i * 1024 + y * 32
                img[(ty + y) * W + tx:(ty + y) * W + tx + 32] = mini[o:o + 32]
            continue
        for my in range(4):
            for mx in range(4):
                v = struct.unpack_from("<H", mega, i * 32 + (mx + my * 4) * 2)[0]
                base = (v & 0xFFFC) * 16
                fx, fy = v & 2, v & 1
                for y in range(8):
                    sy = flip[y] if fy else y
                    row = mini[base + sy * 8: base + sy * 8 + 8]
                    if fx:
                        row = row[::-1]
                    d = (ty + my * 8 + y) * W + tx + mx * 8
                    img[d:d + 8] = row
    rows = [bytes(img[r * W:(r + 1) * W]) for r in range(nrows * 32)]
    if len(rows) > MAX_TEX:
        raise SystemExit("tileset %s too tall (%d)" % (name, len(rows)))
    tw, th = write_tga(os.path.join(ART_DIR, "tiles_" + name + ".tga"), rows, W,
                       palette(arc, pale), transparent=None)
    return {"path": ADDON_TEX + "tiles_" + name, "tw": tw, "th": th, "count": n}


# --------------------------------------------------------------------------
# Maps
# --------------------------------------------------------------------------
B64 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"


def tile_info(ts, v):
    """PUD tile number -> (graphic index, terrain code)."""
    t = TABLES["tilesets"][ts]
    try:
        if v < 0x100:
            slot = t["solid"][v >> 4]
            lst = slot["lists"][0] if slot["lists"] else []
        else:
            slot = t["mixed"][(v >> 8) - 1]
            lst = slot["lists"][(v >> 4) & 0xF]
    except IndexError:
        return 0, "L"
    g = lst[v & 0xF] if (v & 0xF) < len(lst) else 0
    if not g:
        g = next((x for x in lst if x), 0)
    f = slot["flags"]
    if "wall" in f:
        code = "X"
    elif "forest" in f:
        code = "F"
    elif "rock" in f:
        code = "R"
    elif "water" in f or "coast" in f:
        code = "W"
    elif "no-building" in f:
        code = "C"
    else:
        code = "L"
    return g, code


# each player's computer behaviour in the map (AIPL): wartool's AiTypeNames,
# e.g. "wc2-passive", "hum-04" (that mission's own AI script)
AI_TYPE_NAMES = [
    "wc2-land-attack",
    "wc2-passive",
    "orc-03",
    "hum-04",
    "orc-04",
    "hum-05",
    "orc-05",
    "hum-06",
    "orc-06",
    "hum-07",
    "orc-07",
    "hum-08",
    "orc-08",
    "hum-09",
    "orc-09",
    "hum-10",
    "orc-10",
    "hum-11",
    "orc-11",
    "hum-12",
    "orc-12",
    "hum-13",
    "orc-13",
    "hum-14-orange",
    "orc-14-blue",
    "wc2-sea-attack",
    "wc2-air-attack",
    "hum-14-red",
    "hum-14-white",
    "hum-14-black",
    "orc-14-green",
    "orc-14-white",
    "orc-exp-4",
    "orc-exp-5",
    "orc-exp-7a",
    "orc-exp-9",
    "orc-exp-10",
    "orc-exp-12",
    "orc-exp-6a",
    "orc-exp-6b",
    "orc-exp-11a",
    "orc-exp-11b",
    "hum-exp-2a",
    "hum-exp-2b",
    "hum-exp-2c",
    "hum-exp-3a",
    "hum-exp-3b",
    "hum-exp-3c",
    "hum-exp-4a",
    "hum-exp-4b",
    "hum-exp-4c",
    "hum-exp-5a",
    "hum-exp-5b",
    "hum-exp-5c",
    "hum-exp-5d",
    "hum-exp-6a",
    "hum-exp-6b",
    "hum-exp-6c",
    "hum-exp-6d",
    "hum-exp-8a",
    "hum-exp-8b",
    "hum-exp-8c",
    "hum-exp-9a",
    "hum-exp-9b",
    "hum-exp-9c",
    "hum-exp-9d",
    "hum-exp-10a",
    "hum-exp-10b",
    "hum-exp-10c",
    "hum-exp-11a",
    "hum-exp-11b",
    "hum-exp-12a",
    "orc-exp-5b",
    "hum-exp-7a",
    "hum-exp-7b",
    "hum-exp-7c",
    "orc-exp-12a",
    "orc-exp-12b",
    "orc-exp-12c",
    "orc-exp-12d",
    "orc-exp-2",
    "orc-exp-7b",
    "orc-exp-3",
]


def ai_kind(v):
    return AI_TYPE_NAMES[v] if v < len(AI_TYPE_NAMES) else "wc2-land-attack"


def ai_kind_name(name):
    return name


def parse_pud(data):
    def sec(p):
        return data[p:p + 4].decode("latin1"), struct.unpack_from("<I", data, p + 4)[0]
    if data[:4] != b"TYPE" or data[8:16] != b"WAR2 MAP":
        raise ValueError("not a PUD")
    m = {"players": [None] * 16, "races": [0] * 16, "gold": [0] * 16, "wood": [0] * 16,
         "units": [], "tileset": 0, "desc": "", "start": {}}
    p = 0
    while p + 8 <= len(data):
        name, ln = sec(p)
        c = p + 8
        if name == "DESC":
            m["desc"] = data[c:c + 32].split(b"\0")[0].decode("latin1")
        elif name == "OWNR":
            m["players"] = list(data[c:c + 16])
        elif name in ("ERA ", "ERAX"):
            m["tileset"] = data[c]
        elif name == "DIM ":
            m["w"], m["h"] = struct.unpack_from("<HH", data, c)
        elif name == "SIDE":
            m["races"] = list(data[c:c + 16])
        elif name == "AIPL":
            # each player's computer behaviour (wartool pud.cpp AiTypeNames)
            m["ai"] = [ai_kind(v) for v in data[c:c + 16]]
        elif name == "SGLD":
            m["gold"] = list(struct.unpack_from("<16H", data, c))
        elif name == "SLBR":
            m["wood"] = list(struct.unpack_from("<16H", data, c))
        elif name == "MTXM":
            m["tiles"] = list(struct.unpack_from("<%dH" % (ln // 2), data, c))
        elif name == "UNIT":
            for i in range(ln // 8):
                x, y, t, pl, d = struct.unpack_from("<HHBBH", data, c + i * 8)
                if t in (94, 95):  # start locations
                    m["start"][pl] = (x, y)
                else:
                    m["units"].append([t, pl, x, y, d])
        p = c + ln
    return m


SMS_UNIT_IDS = None


def parse_sms(text, smp_text=""):
    """Wargus .sms map script, parsed as TEXT (never executed)."""
    global SMS_UNIT_IDS
    if SMS_UNIT_IDS is None:
        SMS_UNIT_IDS = {n: i for i, n in enumerate(SMS_UNIT_NAMES) if n}
    m = {"players": [3] * 16, "races": [0] * 16, "gold": [2000] * 16, "wood": [1000] * 16,
         "units": [], "tileset": 0, "desc": "", "start": {}}
    mm = re.search(r'LoadTileModels\("scripts/tilesets/(\w+)\.lua"\)', text)
    if mm and mm.group(1) in TILESETS:
        m["tileset"] = TILESETS.index(mm.group(1))
    tiles = {}
    for v, x, y in re.findall(r"SetTile\((\d+),\s*(\d+),\s*(\d+)", text):
        tiles[(int(x), int(y))] = int(v)
    w = max(x for x, _ in tiles) + 1
    h = max(y for _, y in tiles) + 1
    pm = re.search(r'PresentMap\("([^"]*)",\s*\d+,\s*(\d+),\s*(\d+)', smp_text)
    if pm:
        m["desc"], w, h = pm.group(1), int(pm.group(2)), int(pm.group(3))
    m["w"], m["h"] = w, h
    m["tiles"] = [tiles.get((x, y), 0x50) for y in range(h) for x in range(w)]
    for pl, x, y in re.findall(r"SetStartView\((\d+),\s*(\d+),\s*(\d+)\)", text):
        m["start"][int(pl)] = (int(x), int(y))
    for pl, res, val in re.findall(r'SetPlayerData\((\d+),\s*"Resources",\s*"(\w+)",\s*(\d+)\)', text):
        if res in ("gold", "wood") and int(pl) < 16:
            m[res][int(pl)] = int(val)
    for pl, name in re.findall(r'SetAiType\((\d+),\s*"([\w-]+)"\)', text) + \
            re.findall(r'SetPlayerData\((\d+),\s*"AiName",\s*"([\w-]+)"\)', text):
        if int(pl) < 16:
            m.setdefault("ai", [None] * 16)[int(pl)] = ai_kind_name(name)
    for pl, race in re.findall(r'SetPlayerData\((\d+),\s*"RaceName",\s*"(\w+)"\)', text):
        if int(pl) < 16:
            m["races"][int(pl)] = 1 if race == "orc" else 0
    units = re.findall(r'CreateUnit\("([\w-]+)",\s*(\d+),\s*\{(\d+),\s*(\d+)\}\)', text)
    owners = set()
    for name, pl, x, y in units:
        if name in SMS_UNIT_IDS:
            m["units"].append([SMS_UNIT_IDS[name], int(pl), int(x), int(y), 10])
            owners.add(int(pl))
    types = re.search(r"DefinePlayerTypes\(([^)]*)\)", smp_text)
    if types:
        for i, t in enumerate(re.findall(r'"(\w+)"', types.group(1))[:16]):
            m["players"][i] = {"person": 5, "computer": 4, "neutral": 2}.get(t, 3)
    else:
        for o in owners:
            if o < 15:
                m["players"][o] = 4
    if 15 in owners:
        m["players"][15] = 2
    return m


# Order matches PUD unit type ids (Wargus pud.cpp UnitScriptNames)
SMS_UNIT_NAMES = [
    "unit-footman", "unit-grunt", "unit-peasant", "unit-peon", "unit-ballista", "unit-catapult",
    "unit-knight", "unit-ogre", "unit-archer", "unit-axethrower", "unit-mage", "unit-death-knight",
    "unit-paladin", "unit-ogre-mage", "unit-dwarves", "unit-goblin-sappers", "unit-attack-peasant",
    "unit-attack-peon", "unit-ranger", "unit-berserker", "unit-female-hero", "unit-evil-knight",
    "unit-flying-angel", "unit-fad-man", "unit-white-mage", "unit-beast-cry",
    "unit-human-oil-tanker", "unit-orc-oil-tanker", "unit-human-transport", "unit-orc-transport",
    "unit-human-destroyer", "unit-orc-destroyer", "unit-battleship", "unit-ogre-juggernaught", "",
    "unit-fire-breeze", "", "", "unit-human-submarine", "unit-orc-submarine", "unit-balloon",
    "unit-zeppelin", "unit-gryphon-rider", "unit-dragon", "unit-knight-rider", "unit-eye-of-vision",
    "unit-arthor-literios", "unit-quick-blade", "", "unit-double-head", "unit-wise-man",
    "unit-ice-bringer", "unit-man-of-light", "unit-sharp-axe", "", "unit-skeleton", "unit-daemon",
    "unit-critter", "unit-farm", "unit-pig-farm", "unit-human-barracks", "unit-orc-barracks",
    "unit-church", "unit-altar-of-storms", "unit-human-watch-tower", "unit-orc-watch-tower",
    "unit-stables", "unit-ogre-mound", "unit-inventor", "unit-alchemist", "unit-gryphon-aviary",
    "unit-dragon-roost", "unit-human-shipyard", "unit-orc-shipyard", "unit-town-hall",
    "unit-great-hall", "unit-elven-lumber-mill", "unit-troll-lumber-mill", "unit-human-foundry",
    "unit-orc-foundry", "unit-mage-tower", "unit-temple-of-the-damned", "unit-human-blacksmith",
    "unit-orc-blacksmith", "unit-human-refinery", "unit-orc-refinery", "unit-human-oil-platform",
    "unit-orc-oil-platform", "unit-keep", "unit-stronghold", "unit-castle", "unit-fortress",
    "unit-gold-mine", "unit-oil-patch", "unit-human-start-location", "unit-orc-start-location",
    "unit-human-guard-tower", "unit-orc-guard-tower", "unit-human-cannon-tower",
    "unit-orc-cannon-tower", "unit-circle-of-power", "unit-dark-portal", "unit-runestone",
    "unit-human-wall", "unit-orc-wall"]


SWAMP_WARNED = False


def encode_map(name, m, need_art=True):
    ts = TILESETS[m["tileset"]] if m["tileset"] < 4 else "summer"
    # (need_art=False: tools/mapgen.py, which runs without your Warcraft II files)
    if need_art and ts not in TILESET_PAL:
        global SWAMP_WARNED
        if not SWAMP_WARNED:
            log("   (your data has no swamp art; swamp maps will be skipped)")
            SWAMP_WARNED = True
        return None
    gfx, terr = [], []
    for v in m["tiles"]:
        g, c = tile_info(TILESETS[m["tileset"]] if m["tileset"] < 4 else "summer", v)
        gfx.append(B64[g >> 6] + B64[g & 63])
        terr.append(c)
    players = []
    for i in range(16):
        players.append({"type": m["players"][i] if m["players"][i] is not None else 3,
                        "race": m["races"][i], "gold": m["gold"][i], "wood": m["wood"][i],
                        "start": list(m["start"].get(i, (-1, -1)))})
        if m.get("ai") and m["ai"][i]:
            players[-1]["ai"] = m["ai"][i]
    return {"name": name, "desc": m["desc"], "w": m["w"], "h": m["h"], "tileset": ts,
            "gfx": "".join(gfx), "terr": "".join(terr), "players": players, "units": m["units"]}


# --------------------------------------------------------------------------
# Lua output
# --------------------------------------------------------------------------
def lua(v, ind=""):
    if isinstance(v, dict):
        items = []
        for k in sorted(v, key=str):
            key = k if re.fullmatch(r"[A-Za-z_]\w*", str(k)) else "[%s]" % lua(k)
            items.append("%s=%s" % (key, lua(v[k], ind)))
        return "{" + ",".join(items) + "}"
    if isinstance(v, (list, tuple)):
        return "{" + ",".join(lua(x, ind) for x in v) + "}"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    s = str(v).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    return '"%s"' % s


def find_file(root, *cands):
    want = [c.lower().replace("\\", "/") for c in cands]
    for dp, _, fs in os.walk(root):
        for f in fs:
            rel = os.path.relpath(os.path.join(dp, f), root).lower().replace("\\", "/")
            for w in want:
                if rel == w or rel.endswith("/" + w):
                    return os.path.join(dp, f)
    return None


def sniff_war(root):
    """Fallback for installs that rename/move the archive (e.g. Battle.net
    launcher builds): pick the biggest file whose header is a WAR archive
    with enough entries to be the main data file."""
    best = None
    for dp, _, fs in os.walk(root):
        for f in fs:
            full = os.path.join(dp, f)
            try:
                if os.path.getsize(full) < 1_000_000:
                    continue
                with open(full, "rb") as fh:
                    magic, count = struct.unpack("<IH", fh.read(6))
            except (OSError, struct.error):
                continue
            if magic == 0x19 and count >= 360:
                size = os.path.getsize(full)
                if not best or size > best[0]:
                    best = (size, full)
    return best[1] if best else None


# --------------------------------------------------------------------------
# Sounds & music (WAV -> OGG via FFmpeg, since WoW only plays .ogg / .mp3)
# --------------------------------------------------------------------------
SOUND_DIR = os.path.join(ADDON, "Sounds")
ADDON_SND = "Interface\\AddOns\\TidesAloft\\Sounds\\"


def find_ffmpeg():
    exe = shutil.which("ffmpeg")
    if exe:
        return exe
    try:
        import imageio_ffmpeg  # pip install imageio-ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:  # noqa
        return None


def encode(ffmpeg, src, dst, music=False):
    args = [ffmpeg, "-y", "-loglevel", "error", "-i", src, "-ar", "44100",
            "-ac", "2" if music else "1", "-c:a", "libvorbis", "-q:a", "4" if music else "3", dst]
    r = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                       creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    return r.returncode == 0 and os.path.exists(dst)


def index_files(root):
    """lower-case relative path (forward slashes) -> real path, for every file"""
    idx = {}
    for dp, _, fs in os.walk(root):
        for f in fs:
            full = os.path.join(dp, f)
            rel = os.path.relpath(full, root).replace("\\", "/").lower()
            idx[rel] = full
    return idx


def lookup(idx, inner):
    """find e.g. 'gamesfx/human/hdead.wav' anywhere under the install"""
    inner = inner.lower()
    for rel, full in idx.items():
        if rel == inner or rel.endswith("/" + inner):
            return full
    return None


def convert_sounds(root, arc):
    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        log("")
        log("Sounds: skipped - FFmpeg not found. To add sound and music, run:")
        log("    py -m pip install imageio-ffmpeg")
        log("then run this converter again with --sounds to do just the audio.")
        return False
    os.makedirs(SOUND_DIR, exist_ok=True)
    jobs = []      # (src_path_or_bytes, out_name, game_name, is_music)
    idx = index_files(root if os.path.isdir(root) else os.path.dirname(root))
    have = set()
    # 1. Battle.net Edition / Remastered: loose WAVs named as in War2Dat.mpq
    mpqs = {}
    if os.path.isdir(root):
        for arcname, cands in (("war2dat.mpq", ("data/files/war2dat.mpq", "files/war2dat.mpq", "war2dat.mpq")),
                               ("install.exe", ("install.exe",))):
            pth = find_file(root, *cands)
            if pth:
                try:
                    import mpq
                    mpqs[arcname] = mpq.MPQ(pth)
                except Exception:  # noqa
                    pass
    speech = [[d, i] for d, i, _ in TABLES.get("bne_speech", [])]
    for dest, inner in TABLES["bne_sounds"] + speech:
        name = dest[:-4]
        is_music = name.startswith("music/")
        src = lookup(idx, inner)
        if not src and is_music:
            stem = inner[:-4]
            src = lookup(idx, stem + "_r.wav") or lookup(idx, stem + "_opl.wav")
        if not src and name not in have:
            arcname = TABLES.get("bne_archive", {}).get(name, "War2Dat.mpq").lower()
            m = mpqs.get(arcname)
            if m is not None:
                try:
                    if m.has(inner):
                        src = m.read(inner)
                except Exception:  # noqa
                    src = None
        if src and name not in have:
            have.add(name)
            jobs.append((src, name, is_music))
    # 2. DOS CD: SFXDAT.SUD archive
    sud = find_file(root, "data/sfxdat.sud", "sfxdat.sud") if os.path.isdir(root) else None
    if sud and len(have) < 50:
        try:
            sarc = WarArchive(sud)
            for name, i in TABLES["dos_sounds"]:
                if name not in have and i < sarc.count:
                    have.add(name)
                    jobs.append((sarc.entry(i), name, False))
        except SystemExit as ex:
            log("  could not read", sud, ex)
    snd = find_file(root, "data/snddat.war", "snddat.war") if os.path.isdir(root) else None
    if snd:
        try:
            sa = WarArchive(snd)
            for name, i, ver in TABLES.get("dos_speech", []):
                if name not in have and i < sa.count:
                    d = sa.entry(i)
                    if d[:4] == b"RIFF":
                        have.add(name)
                        jobs.append((d, name, False))
        except SystemExit:
            pass
    # 3. interface clicks stored inside the main archive
    for name, i in TABLES["main_sounds"]:
        if name not in have and i < arc.count:
            try:
                data = arc.entry(i)
                if data[:4] == b"RIFF":
                    have.add(name)
                    jobs.append((data, name, False))
            except Exception:  # noqa
                pass
    if not jobs:
        log("Sounds: no Warcraft II sound files found under", root)
        return False
    log("Encoding %d sounds and music tracks with FFmpeg (this can take a few minutes)..." % len(jobs))
    tmp = tempfile.mkdtemp(prefix="tides_")

    def duration(src):
        try:
            f = wave.open(io.BytesIO(src) if isinstance(src, bytes) else src)
            return round(f.getnframes() / float(f.getframerate()), 2)
        except Exception:  # noqa - some clips aren't plain PCM; the addon guesses
            return None

    def ogg_length(path):
        # length of an Ogg Vorbis file: the last page's granule position over the sample rate
        try:
            with open(path, "rb") as f:
                data = f.read()
            i = data.find(b"\x01vorbis")
            rate = struct.unpack("<I", data[i + 12:i + 16])[0]
            j = data.rfind(b"OggS")
            granule = struct.unpack("<q", data[j + 6:j + 14])[0]
            return round(granule / float(rate), 2) if rate and granule > 0 else None
        except Exception:  # noqa - the addon falls back to a fixed length
            return None

    def work(job):
        src, name, music = job
        dur = None if music else duration(src)
        fname = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_") + ".ogg"
        if isinstance(src, bytes):
            p = os.path.join(tmp, fname + ".wav")
            with open(p, "wb") as f:
                f.write(src)
            src = p
        out = os.path.join(SOUND_DIR, fname)
        ok = encode(ffmpeg, src, out, music)
        if ok and music:
            dur = ogg_length(out)   # music needs its length so songs can follow one another
        return name, fname, ok, music, dur

    sounds, music, durations, music_len = {}, {"human": [], "orc": []}, {}, {}
    done = 0
    with ThreadPoolExecutor(max_workers=max(2, (os.cpu_count() or 4))) as pool:
        for name, fname, ok, is_music, dur in pool.map(work, jobs):
            done += 1
            if done % 50 == 0:
                log("  %d / %d" % (done, len(jobs)))
            if not ok:
                continue
            path = ADDON_SND + fname
            if is_music:
                m = re.match(r"music/(Human|Orc) Battle", name)
                if m:
                    music[m.group(1).lower()].append(path)
                sounds[name] = path
                if dur:
                    music_len[path] = dur
            else:
                key = name.replace("sounds/", "", 1)
                sounds[key] = path
                if dur:
                    durations[key] = dur
    shutil.rmtree(tmp, ignore_errors=True)
    with open(os.path.join(DATA_DIR, "Sounds.lua"), "w") as f:
        f.write("-- generated by war2convert.py from your Warcraft II data\n")
        f.write("TidesAloftData = TidesAloftData or {}\n")
        f.write("TidesAloftData.sounds = %s\n" % lua(sounds))
        f.write("TidesAloftData.music = %s\n" % lua({k: v for k, v in music.items() if v}))
        f.write("TidesAloftData.durations = %s\n" % lua(durations))
        f.write("TidesAloftData.musicLength = %s\n" % lua(music_len))
    log("Sounds: %d converted (%d battle music tracks)" % (len(sounds), len(music["human"]) + len(music["orc"])))
    return True


# --------------------------------------------------------------------------
# Movies: the cinematics, as flip-book textures WoW can show (it can't play
# video). FFmpeg decodes them (Smacker .smk, or Remastered's own files) to
# 15 frames a second at 320x240, twelve frames to a 1024x1024 256-colour BLP,
# with the soundtrack as an .ogg the addon times the pictures against.
# --------------------------------------------------------------------------
MOVIE_DIR = os.path.join(ADDON, "Movies")
ADDON_MOV = "Interface\\AddOns\\TidesAloft\\Movies\\"
MOVIE_FPS, MOVIE_W, MOVIE_H, MOVIE_COLS, MOVIE_ROWS, MOVIE_TEX = 15, 320, 240, 3, 4, 1024
AUDIO_EXT = (".ogg", ".wav", ".mp3", ".flac", ".opus", ".m4a", ".wma")
VIDEO_EXT = (".smk", ".webm", ".mp4", ".mkv", ".ogv", ".avi", ".mov", ".wmv", ".bik", ".m4v")
# (key, file inside the Battle.net installer, DOS MUDDAT.CUD entry, file names it goes by)
MOVIES = [
    ("gameintro", "Smk/Intro_M.smk", 6, ("intro_m", "intro", "gameintro", "war2intro")),
    ("human-1", "Smk/Smoke_M.smk", 11, ("smoke_m", "smoke", "human1", "human-1", "human_act_2")),
    ("human-2", "Smk/Zepp_M.smk", 14, ("zepp_m", "zepp", "zeppelin", "human2", "human-2", "human_act_3")),
    ("human-3", "Smk/Ships_M.smk", 10, ("ships_m", "ships", "human3", "human-3", "human_act_4")),
    ("human-4", "Smk/HVict_M.smk", 4, ("hvict_m", "hvict", "humanvictory", "human4", "human-4", "human_finale")),
    ("orc-1", "Smk/Burn_M.smk", 0, ("burn_m", "burn", "orc1", "orc-1", "orc_act_2")),
    ("orc-2", "Smk/Turtle_M.smk", 12, ("turtle_m", "turtle", "orc2", "orc-2", "orc_act_3")),
    ("orc-3", "Smk/Demn_M.smk", 2, ("demn_m", "demn", "demon", "orc3", "orc-3", "orc_act_4")),
    ("orc-4", "Smk/OVict_M.smk", 9, ("ovict_m", "ovict", "orcvictory", "orc4", "orc-4", "orc_finale")),
    ("exp-1", "Smk/IntroX_M.smk", 16, ("introx_m", "introx", "exp1", "exp-1", "expintro", "xintro")),
    ("human-exp-2", "Smk/HVicX_M.smk", 17, ("hvicx_m", "hvicx", "humanexp2", "human-exp-2", "xhuman_finale")),
    ("orc-exp-2", "Smk/OrcX_M.smk", 18, ("orcx_m", "orcx", "orcexp2", "orc-exp-2", "xorc_finale")),
]


def _run(args, **kw):
    return subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0), **kw)


def video_info(ffmpeg, src):
    """(duration seconds, has audio) from FFmpeg's own report"""
    r = _run([ffmpeg, "-hide_banner", "-i", src])
    err = r.stderr.decode("utf-8", "replace")
    m = re.search(r"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)", err)
    dur = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3)) if m else 0
    return dur, ("Audio:" in err), ("Video:" in err)


def interlaced(ffmpeg, src, dur):
    """Some Smacker files are stored with every other line black: keep the picture lines only"""
    r = _run([ffmpeg, "-loglevel", "error", "-ss", "%.2f" % min(dur * 0.4, 20), "-i", src, "-frames:v", "1",
              "-vf", "format=gray", "-f", "rawvideo", "-"])
    raw = r.stdout
    r2 = _run([ffmpeg, "-hide_banner", "-i", src])
    m = re.search(r"Video:.*?(\d{2,5})x(\d{2,5})", r2.stderr.decode("utf-8", "replace"))
    if not raw or not m:
        return False
    w, h = int(m.group(1)), int(m.group(2))
    if len(raw) < w * h or h < 8:
        return False
    even = odd = 0
    for y in range(0, h - 1, 2):
        even += sum(raw[y * w:(y + 1) * w:8])
        odd += sum(raw[(y + 1) * w:(y + 2) * w:8])
    return even > 2000 and odd * 12 < even or odd > 2000 and even * 12 < odd


def bmp8_to_blp(bmp, out):
    """an 8-bit BMP from FFmpeg -> BLP2, 256-colour palette, no alpha, one mip level"""
    off, = struct.unpack_from("<I", bmp, 10)
    hsize, = struct.unpack_from("<I", bmp, 14)
    w, h = struct.unpack_from("<ii", bmp, 18)
    bpp, = struct.unpack_from("<H", bmp, 28)
    used, = struct.unpack_from("<I", bmp, 46)
    if bpp != 8:
        raise ValueError("not an 8-bit picture")
    used = used or 256
    pal = bytearray(1024)
    praw = bmp[14 + hsize:14 + hsize + used * 4]
    for i in range(used):
        pal[i * 4:i * 4 + 3] = praw[i * 4:i * 4 + 3]          # BMP and BLP are both B, G, R
        pal[i * 4 + 3] = 255
    stride = (w + 3) & ~3
    flip = h > 0
    h = abs(h)
    rows = [bmp[off + y * stride:off + y * stride + w] for y in range(h)]
    if flip:
        rows.reverse()
    pix = b"".join(rows)
    head = b"BLP2" + struct.pack("<I", 1) + bytes([1, 0, 0, 0]) + struct.pack("<II", w, h)
    first = len(head) + 64 + 64 + 1024
    head += struct.pack("<16I", first, *([0] * 15)) + struct.pack("<16I", len(pix), *([0] * 15))
    with open(out, "wb") as f:
        f.write(head + bytes(pal) + pix)


MOVIE_FORMAT = "tga"   # the same 24-bit TGA as all the other art; --movie-blp makes smaller BLPs


def bmp8_to_tga(bmp, out):
    """the picture in exactly the TGA form all the other art uses (32-bit, run-length
    type, bottom-left origin), built a byte channel at a time so it's quick"""
    off, = struct.unpack_from("<I", bmp, 10)
    hsize, = struct.unpack_from("<I", bmp, 14)
    w, h = struct.unpack_from("<ii", bmp, 18)
    used, = struct.unpack_from("<I", bmp, 46)
    used = used or 256
    praw = bmp[14 + hsize:14 + hsize + used * 4]
    tb, tg, tr = bytearray(256), bytearray(256), bytearray(256)
    for i in range(used):
        tb[i], tg[i], tr[i] = praw[i * 4], praw[i * 4 + 1], praw[i * 4 + 2]
    tb, tg, tr = bytes(tb), bytes(tg), bytes(tr)
    stride = (w + 3) & ~3
    top = h < 0
    h = abs(h)
    order = range(h - 1, -1, -1) if top else range(h)     # bottom row first
    idx = b"".join(bmp[off + y * stride:off + y * stride + w] for y in order)
    body = bytearray(len(idx) * 4)
    body[0::4] = idx.translate(tb)
    body[1::4] = idx.translate(tg)
    body[2::4] = idx.translate(tr)
    body[3::4] = b"\xff" * len(idx)
    # raw packets of up to 128 pixels, never crossing a row
    per = 128 if w % 128 == 0 else 1
    while w % per:
        per -= 1
    hdr = bytes([per - 1])
    n = per * 4
    packets = b"".join(hdr + bytes(body[k:k + n]) for k in range(0, len(body), n))
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 10, 0, 0, 0, 0, 0, w, h, 32, 8)
    with open(out, "wb") as f:
        f.write(head + packets)


MOVIE_AUDIO = {}   # movie key -> a separate soundtrack file found in the install


def audio_streams(ffmpeg, path):
    r = _run([ffmpeg, "-hide_banner", "-i", path])
    return len(re.findall(r"Stream #\d+:\d+[^:]*: Audio:", r.stderr.decode("utf-8", "replace")))


def loudness(ffmpeg, path, n):
    """loudest moment of audio track n in the first minute, in dB (-91 = silence)"""
    r = _run([ffmpeg, "-hide_banner", "-i", path, "-map", "0:a:%d" % n, "-t", "60", "-af", "volumedetect", "-f", "null", "-"])
    m = re.search(r"max_volume:\s*(-?[\d.]+|-inf) dB", r.stderr.decode("utf-8", "replace"))
    if not m or m.group(1) == "-inf":
        return -200.0
    return float(m.group(1))


def pick_soundtrack(ffmpeg, key, paths):
    """first (file, track) that isn't silent, from the movie's own file, then its other copies"""
    best = None
    for path in paths:
        for n in range(audio_streams(ffmpeg, path)):
            db = loudness(ffmpeg, path, n)
            if db > -45:
                return path, n, db
            if best is None or db > best[2]:
                best = (path, n, db)
    return best


def encode_track(ffmpeg, src, n, dst):
    r = _run([ffmpeg, "-y", "-loglevel", "error", "-i", src, "-map", "0:a:%d" % n, "-vn", "-ar", "44100", "-ac", "2",
              "-c:a", "libvorbis", "-q:a", "4", dst])
    return r.returncode == 0 and os.path.exists(dst)


def movie_sources(root, idx):
    """key -> [candidate source: path or bytes], best first"""
    found = {k: [] for k, *_ in MOVIES}
    stems = {}
    for key, _, _, names in MOVIES:
        for n in names:
            stems[re.sub(r"[^a-z0-9]", "", n)] = key
    loose, unknown = [], []
    audio = {}
    for rel, full in idx.items():
        if rel.endswith(AUDIO_EXT):
            stem = re.sub(r"[^a-z0-9]", "", os.path.splitext(os.path.basename(rel))[0].lower())
            key = stems.get(stem) or stems.get(re.sub(r"(hd|sd|m|en|enus|audio|sound|music|vo)$", "", stem))
            if key and key not in audio:
                audio[key] = full
        if rel.endswith(VIDEO_EXT):
            stem = re.sub(r"[^a-z0-9]", "", os.path.splitext(os.path.basename(rel))[0].lower())
            key = stems.get(stem) or stems.get(re.sub(r"(hd|sd|m|en|enus)$", "", stem))
            if key:
                # Smacker first (the original look), then the rest
                found[key].append((0 if rel.endswith(".smk") else 1, full))
            else:
                unknown.append(rel)
    for k in found:
        found[k] = [p for _, p in sorted(found[k], key=lambda t: t[0])]
    MOVIE_AUDIO.clear()
    MOVIE_AUDIO.update(audio)
    if os.path.isdir(root):
        inst = find_file(root, "install.exe")
        if inst:
            try:
                import mpq
                m = mpq.MPQ(inst)
                for key, inner, _, _ in MOVIES:
                    for nm in (inner, inner.replace("/", "\\")):
                        if m.has(nm):
                            found[key].append(m.read(nm))
                            break
            except Exception as ex:  # noqa
                log("  (installer archive unreadable for movies: %s)" % ex)
        cud = find_file(root, "data/muddat.cud", "muddat.cud")
        if cud:
            try:
                ca = WarArchive(cud)
                for key, _, ent, _ in MOVIES:
                    if ent < ca.count:
                        found[key].append(ca.entry(ent))
            except SystemExit:
                pass
    return found, unknown


def convert_movie(ffmpeg, key, src, tmp, others=()):
    """-> movie info dict, or None if FFmpeg couldn't read it"""
    def on_disk(x, tag):
        if isinstance(x, (bytes, bytearray)):
            path = os.path.join(tmp, "%s_%s.smk" % (key, tag))
            with open(path, "wb") as f:
                f.write(x)
            return path
        return x
    src = on_disk(src, "v")
    dur, has_audio, has_video = video_info(ffmpeg, src)
    if not has_video or dur <= 0.2:
        return None
    work = os.path.join(tmp, key)
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)
    per = MOVIE_COLS * MOVIE_ROWS
    pre = "field=type=top," if interlaced(ffmpeg, src, dur) else ""
    vf = ("%sfps=%d,scale=%d:%d:flags=bicubic,setsar=1,tpad=stop=%d:stop_mode=clone,tile=%dx%d,"
          "pad=%d:%d:0:0:black,split[a][b];[a]palettegen=max_colors=256:stats_mode=single[p];"
          "[b][p]paletteuse=new=1:dither=bayer:bayer_scale=4" %
          (pre, MOVIE_FPS, MOVIE_W, MOVIE_H, per - 1, MOVIE_COLS, MOVIE_ROWS, MOVIE_TEX, MOVIE_TEX))
    r = _run([ffmpeg, "-y", "-loglevel", "error", "-i", src, "-an", "-filter_complex", vf,
              "-pix_fmt", "pal8", "-start_number", "0", os.path.join(work, "a_%04d.bmp")])
    pics = sorted(f for f in os.listdir(work) if f.endswith(".bmp"))
    if r.returncode != 0 or not pics:
        log("  %s: FFmpeg couldn't read it (%s)" % (key, r.stderr.decode("utf-8", "replace").strip()[:200]))
        return None
    for i, f in enumerate(pics):
        with open(os.path.join(work, f), "rb") as fh:
            if MOVIE_FORMAT == "tga":
                bmp8_to_tga(fh.read(), os.path.join(MOVIE_DIR, "%s_%03d.tga" % (key, i)))
            else:
                bmp8_to_blp(fh.read(), os.path.join(MOVIE_DIR, "%s_%03d.blp" % (key, i)))
    frames = min(int(dur * MOVIE_FPS), len(pics) * per)
    info = {"path": ADDON_MOV + key + "_", "atlases": len(pics), "frames": frames, "fps": MOVIE_FPS,
            "fw": MOVIE_W, "fh": MOVIE_H, "cols": MOVIE_COLS, "rows": MOVIE_ROWS, "tex": MOVIE_TEX,
            "dur": round(dur, 2)}
    paths = [src]
    base = os.path.splitext(src)[0]
    paths += [base + ext for ext in AUDIO_EXT if os.path.exists(base + ext)]
    paths += [on_disk(o, "a%d" % i) for i, o in enumerate(others) if o is not src]
    if MOVIE_AUDIO.get(key):
        paths.append(MOVIE_AUDIO[key])
    pick = pick_soundtrack(ffmpeg, key, paths)
    if pick and pick[2] > -60 and encode_track(ffmpeg, pick[0], pick[1], os.path.join(MOVIE_DIR, key + ".ogg")):
        info["audio"] = ADDON_MOV + key + ".ogg"
        info["soundFrom"] = "%s track %d, loudest %.0f dB" % (os.path.basename(pick[0]), pick[1] + 1, pick[2])
    elif pick:
        info["soundFrom"] = None
        log("  %s: every soundtrack it has is silent (loudest %.0f dB)" % (key, pick[2]))
    shutil.rmtree(work, ignore_errors=True)
    return info


def convert_movies(root):
    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        log("Movies: skipped - FFmpeg not found (py -m pip install imageio-ffmpeg, then run with --movies)")
        return False
    base = root if os.path.isdir(root) else os.path.dirname(root)
    idx = index_files(base)
    found, unknown = movie_sources(root, idx)
    if os.path.isdir(MOVIE_DIR):
        for f in os.listdir(MOVIE_DIR):
            if f.endswith((".blp", ".tga", ".ogg")):
                os.remove(os.path.join(MOVIE_DIR, f))
    os.makedirs(MOVIE_DIR, exist_ok=True)
    tmp = os.path.join(MOVIE_DIR, "_work")
    os.makedirs(tmp, exist_ok=True)
    todo = [(k, found[k]) for k, *_ in MOVIES if found[k]]
    log("Movies: %d of %d found; making flip-books (this takes a while)..." % (len(todo), len(MOVIES)))

    def work(job):
        key, cands = job
        for src in cands:
            try:
                info = convert_movie(ffmpeg, key, src, tmp, [c for c in cands if c is not src])
            except Exception as ex:  # noqa - try the next copy
                log("  %s: %s" % (key, ex))
                info = None
            if info:
                return key, info
        return key, None

    movies = {}
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=max(1, min(4, (os.cpu_count() or 2) // 2))) as pool:
        for key, info in pool.map(work, todo):
            if info:
                movies[key] = info
                log("  %-12s %5.1f s, %d pictures, %s" % (key, info["dur"], info["atlases"],
                    ("sound from " + info.pop("soundFrom")) if info.get("audio") else (info.pop("soundFrom", None) or "NO SOUND FOUND")))
    shutil.rmtree(tmp, ignore_errors=True)
    missing = [k for k, *_ in MOVIES if k not in movies]
    if missing:
        log("  not found: %s" % ", ".join(missing))
    if any(not m.get("audio") for m in movies.values()):
        snd = [r for r in idx if r.endswith(AUDIO_EXT) and ("movie" in r or "video" in r or "cine" in r or "smk" in r)]
        if snd:
            log("  audio files near the movies (tell us if one of these is a missing soundtrack):")
            for r in snd[:30]:
                log("    " + r)
    if unknown:
        log("  other video files in your install (tell us if one of these is a missing movie):")
        for u in unknown[:30]:
            log("    " + u)
    with open(os.path.join(DATA_DIR, "Movies.lua"), "w") as f:
        f.write("-- generated by war2convert.py from your Warcraft II data\n")
        f.write("TidesAloftData = TidesAloftData or {}\nTidesAloftData.movies = %s\n" % lua(movies))
    total = sum(os.path.getsize(os.path.join(MOVIE_DIR, f)) for f in os.listdir(MOVIE_DIR))
    log("Movies: %d converted (%.0f MB)" % (len(movies), total / 1048576))
    return True


def cp_text(raw, enc):
    return raw.split(b"\0")[0].decode(enc, errors="replace").replace("\r", "")


def parse_objectives(blob, ofs, expansion, enc):
    """port of wartool CampaignsLoadData: objectives then level titles"""
    levels = 52 if expansion else 28
    parts = blob[ofs:].split(b"\0")
    objs = [p.decode(enc, errors="replace").replace("\r", "") for p in parts[:levels]]
    rest = parts[levels:]
    k = 0
    # same rule as wartool: titles start at the first string beginning "I" or "?."
    while k < len(rest) and rest[k][:1] and rest[k][:1] != b"I" and rest[k][1:2] != b".":
        k += 1
    titles = [p.decode(enc, errors="replace") for p in rest[k:k + levels]]
    out = {}
    for i in range(levels):
        race = "human" if i % 2 == 0 else "orc"
        lvl = i // 2 + 1
        key = "level%02d%s" % (lvl, race[0]) if lvl <= 14 else "levelx%02d%s" % (lvl - 14, race[0])
        out[key] = {"objectives": [o for o in objs[i].split("\n") if o.strip()] if i < len(objs) else [],
                    "title": titles[i] if i < len(titles) else key}
    return out


def convert_texts(root, arc_path):
    """mission titles, objectives and briefing text -> Data/Texts.lua"""
    texts = {}
    victory = {}
    war2dat = find_file(root, "data/files/war2dat.mpq", "files/war2dat.mpq", "war2dat.mpq") if os.path.isdir(root) else None
    try:
        if war2dat:
            import mpq
            m = mpq.MPQ(war2dat)
            for dest, kind, ofs, arch, inner in TABLES["bne_texts"]:
                if arch.lower() != "war2dat.mpq" or not m.has(inner):
                    continue
                data = m.read(inner)
                if kind == "L":
                    for lvl, v in parse_objectives(data, ofs, True, "cp1252").items():
                        texts.setdefault(lvl, {}).update(v)
                elif kind == "X" and re.search(r"level\w+\.txt$", dest):
                    lvl = dest.split("/")[-1][:-4]
                    texts.setdefault(lvl, {})["briefing"] = cp_text(data[ofs:], "cp1252")
                elif kind == "?":
                    # wartool's finale.tbl: the four campaign victory texts in a row
                    parts = data[ofs:].split(b"\0")
                    for i, camp in enumerate(("human", "orc", "human-exp", "orc-exp")):
                        if i < len(parts) and parts[i].strip():
                            victory[camp] = parts[i].decode("cp1252", errors="replace").replace("\r", "")
        else:
            strdat = find_file(root, "data/strdat.war", "strdat.war")
            if strdat:
                s = WarArchive(strdat)
                exp = s.count > 70
                for name, ent, ofs, ver in TABLES["dos_texts"]:
                    if ent < s.count and "level" in name:
                        texts.setdefault(name.split("/")[-1], {})["briefing"] = cp_text(s.entry(ent)[ofs:], "cp437")
                    elif ent < s.count and name.endswith("/victory") and ver & (2 if exp else 1):
                        # wartool version bits: 1 original CD, 2 expansion CD (later entries win)
                        victory[name.split("/")[0]] = cp_text(s.entry(ent)[ofs:], "cp437")
                obj = s.entry(54)
                for lvl, v in parse_objectives(obj, 236 if exp else 140, exp, "cp437").items():
                    texts.setdefault(lvl, {}).update(v)
    except Exception as ex:  # noqa
        log("  campaign texts unavailable:", ex)
    with open(os.path.join(DATA_DIR, "Texts.lua"), "w", encoding="utf-8") as f:
        f.write("-- generated by war2convert.py from your Warcraft II data\n")
        f.write("TidesAloftData = TidesAloftData or {}\nTidesAloftData.texts = %s\n" % lua(texts))
        f.write("TidesAloftData.victoryTexts = %s\n" % lua(victory))
    log("Campaign texts: %d missions, %d campaign endings" % (len(texts), len(victory)))



# --------------------------------------------------------------------------
# Interface art: panels, buttons, cursors, fonts, briefing/victory screens
# (ports of wartool's ConvertImage / ConvertGfu / ConvertGroupedGfu /
#  ConvertCursor / ConvertFnt)
# --------------------------------------------------------------------------
WIDGETS = [  # (x, y, w, h, name) - group 0 of wartool's GroupedGraphicsList
    (0, 3 * 144, 128, 20, "button-thin-medium-grayed"), (0, 4 * 144, 128, 20, "button-thin-medium-normal"),
    (0, 5 * 144, 128, 20, "button-thin-medium-pressed"), (0, 6 * 144, 80, 20, "button-thin-small-grayed"),
    (0, 7 * 144, 80, 20, "button-thin-small-normal"), (0, 8 * 144, 80, 20, "button-thin-small-pressed"),
    (0, 9 * 144, 106, 28, "button-small-grayed"), (0, 10 * 144, 106, 28, "button-small-normal"),
    (0, 11 * 144, 106, 28, "button-small-pressed"), (0, 12 * 144, 164, 28, "button-medium-grayed"),
    (0, 13 * 144, 164, 28, "button-medium-normal"), (0, 14 * 144, 164, 28, "button-medium-pressed"),
    (0, 15 * 144, 224, 28, "button-large-grayed"), (0, 16 * 144, 224, 28, "button-large-normal"),
    (0, 17 * 144, 224, 28, "button-large-pressed"), (0, 18 * 144, 19, 19, "radio-grayed"),
    (0, 19 * 144, 19, 19, "radio-normal-unselected"), (0, 20 * 144, 19, 19, "radio-pressed-unselected"),
    (0, 21 * 144, 19, 19, "radio-normal-selected"), (0, 22 * 144, 19, 19, "radio-pressed-selected"),
    (0, 23 * 144, 17, 17, "checkbox-grayed"), (0, 24 * 144, 17, 17, "checkbox-normal-unselected"),
    (0, 25 * 144, 17, 17, "checkbox-pressed-unselected"), (0, 26 * 144, 17, 20, "checkbox-normal-selected"),
    (0, 27 * 144, 17, 20, "checkbox-pressed-selected"), (0, 28 * 144, 19, 20, "up-arrow-grayed"),
    (0, 29 * 144, 19, 20, "up-arrow-normal"), (0, 30 * 144, 19, 20, "up-arrow-pressed"),
    (0, 31 * 144, 19, 20, "down-arrow-grayed"), (0, 32 * 144, 19, 20, "down-arrow-normal"),
    (0, 33 * 144, 19, 20, "down-arrow-pressed"), (0, 34 * 144, 20, 19, "left-arrow-grayed"),
    (0, 35 * 144, 20, 19, "left-arrow-normal"), (0, 36 * 144, 20, 19, "left-arrow-pressed"),
    (0, 37 * 144, 20, 19, "right-arrow-grayed"), (0, 38 * 144, 20, 19, "right-arrow-normal"),
    (0, 39 * 144, 20, 19, "right-arrow-pressed"), (0, 40 * 144, 17, 17, "slider-knob"),
    (0, 41 * 144 + 20, 19, 124, "vslider-bar-normal"), (20, 44 * 144, 172, 19, "hslider-bar-normal"),
    (0, 46 * 144, 300, 18, "pulldown-bar-normal"),
    (0, 47 * 144, 80, 15, "button-verythin-grayed"), (0, 48 * 144, 80, 15, "button-verythin-normal"),
    (0, 49 * 144, 80, 15, "button-verythin-pressed"),
]


def find_rezdat(root, maindat):
    """rezdat.war (DOS) / SUPPORT/TOMES/TOME.2 (Battle.net Edition, Remastered)."""
    if os.path.isfile(root):
        root = os.path.dirname(root)
    hit = find_file(root, "data/rezdat.war", "rezdat.war", "support/tomes/tome.2")
    if hit:
        return hit
    # renamed installs: a WAR archive whose entries 14 and 27 are palettes
    for dp, _, fs in os.walk(root):
        for f in fs:
            full = os.path.join(dp, f)
            if os.path.abspath(full) == os.path.abspath(maindat):
                continue
            try:
                if os.path.getsize(full) < 200_000:
                    continue
                with open(full, "rb") as fh:
                    magic, count = struct.unpack("<IH", fh.read(6))
                if magic != 0x19 or count < 32 or count >= 360:
                    continue
                a = WarArchive(full)
                if len(a.entry(14)) == 768 and len(a.entry(27)) == 768:
                    return full
            except Exception:  # noqa - not an archive we understand
                continue
    return None


def decode_img(data):
    w, h = struct.unpack_from("<HH", data, 0)
    return w, h, [bytes(data[4 + y * w:4 + (y + 1) * w]) for y in range(h)]


def decode_gfu(data):
    """Uncompressed multi-frame graphic; frames are stacked vertically."""
    count, _, _ = struct.unpack_from("<HHH", data, 0)
    ents = []
    bw = bh = 0
    for i in range(count):
        xoff, yoff, w, h, off = struct.unpack_from("<BBBBI", data, 6 + i * 8)
        if off & 0x80000000:
            off &= 0x7FFFFFFF
            w += 256
        ents.append((xoff, yoff, w, h, off))
        bw, bh = max(bw, xoff + w), max(bh, yoff + h)
    img = bytearray([255]) * (bw * bh * count)
    for i, (xoff, yoff, w, h, off) in enumerate(ents):
        for y in range(h):
            dst = (i * bh + yoff + y) * bw + xoff
            img[dst:dst + w] = data[off + y * w:off + (y + 1) * w]
    rows = [bytes(img[r * bw:(r + 1) * bw]) for r in range(bh * count)]
    return count, bw, bh, rows


def decode_cursor(data):
    hx, hy, w, h = struct.unpack_from("<HHHH", data, 0)
    px = bytes(b if b else 255 for b in data[8:8 + w * h])
    return hx, hy, w, h, [px[y * w:(y + 1) * w] for y in range(h)]


def decode_font(data):
    count = data[5] - 32
    mw, mh = data[6], data[7]
    offs = struct.unpack_from("<%dI" % count, data, 8)
    ipr = 15
    W = mw * ipr
    H = (count + ipr - 1) // ipr * mh
    img = bytearray([255]) * (W * H)
    adv = []
    for i, off in enumerate(offs):
        if not off:
            adv.append(max(2, mw // 2))
            continue
        w, h, xoff, yoff = data[off], data[off + 1], data[off + 2], data[off + 3]
        adv.append(xoff + w)
        bp = off + 4
        base = (i % ipr) * mw + (i // ipr) * W * mh + xoff + yoff * W
        x = y = 0
        done = w == 0 or h == 0
        while not done:
            ctrl = data[bp]
            bp += 1
            x += (ctrl >> 3) & 0x1F
            while x >= w:
                x -= w
                y += 1
                if y >= h:
                    done = True
                    break
            if done:
                break
            img[base + y * W + x] = ctrl & 7
            x += 1
            if x >= w:
                x -= w
                y += 1
                if y >= h:
                    break
    rows = [bytes(img[r * W:(r + 1) * W]) for r in range(H)]
    if adv:
        adv[0] = mw // 2   # space: half a cell, as Stratagus does
    return mw, mh, W, rows, adv


# fonts become a neutral white/grey sheet the addon tints (white, yellow...)
FONT_PAL = [(0, 0, 0)] * 256
FONT_PAL[1] = FONT_PAL[2] = FONT_PAL[3] = (252, 248, 240)
FONT_PAL[4] = (108, 108, 108)


def ui_name(path):
    return "ui_" + safe_name(path.replace("../", ""))


def convert_ui(main_arc, rez_arc):
    ui = {"images": {}, "frames": {}, "cursors": {}, "fonts": {}, "widgets": {}}
    arcs = {"maindat": main_arc, "rezdat": rez_arc}
    for typ, which, path, pal_i, ent in TABLES["ui"]:
        arc = arcs.get(which)
        if arc is None or ent >= arc.count or pal_i >= arc.count:
            continue
        key = path.replace("../", "")
        fname = ui_name(path)
        try:
            data = arc.entry(ent)
            if typ == "I":
                w, h, rows = decode_img(data)
                if not w or not h:
                    continue
                tw, th = write_tga(os.path.join(ART_DIR, fname + ".tga"), rows, w, palette(arc, pal_i), transparent=None)
                ui["images"][key] = {"path": ADDON_TEX + fname, "w": w, "h": h, "tw": tw, "th": th}
            elif typ == "U":
                count, fw, fh, rows = decode_gfu(data)
                if not count or fh * count > MAX_TEX * 2:
                    continue
                tw, th = write_tga(os.path.join(ART_DIR, fname + ".tga"), rows, fw, palette(arc, pal_i))
                ui["frames"][key] = {"path": ADDON_TEX + fname, "fw": fw, "fh": fh, "count": count, "tw": tw, "th": th}
            elif typ == "D":
                race = "human" if "human" in path else "orc"
                count, fw, fh, rows = decode_gfu(data)
                pal = palette(arc, 14)   # wartool: palette 27 only for the unused grayscale set
                out = {}
                for x, y, w, h, name in WIDGETS:
                    if y + h > len(rows) or x + w > fw:
                        continue
                    part = [r[x:x + w] for r in rows[y:y + h]]
                    wn = "%s_%s" % (fname, safe_name(name))
                    tw, th = write_tga(os.path.join(ART_DIR, wn + ".tga"), part, w, pal)
                    out[name] = {"path": ADDON_TEX + wn, "w": w, "h": h, "tw": tw, "th": th}
                ui["widgets"][race] = out
            elif typ == "C":
                hx, hy, w, h, rows = decode_cursor(data)
                centred = hx >= w // 3 and hy >= h // 3
                # WoW cursors are 32x32: put the hotspot at the top-left corner,
                # or at the centre for crosshair-style cursors (".crosshair" suffix)
                ox, oy = (16 - hx, 16 - hy) if centred else (-hx, -hy)
                canvas = []
                for y in range(32):
                    sy = y - oy
                    row = bytearray([255]) * 32
                    if 0 <= sy < h:
                        for x in range(32):
                            sx = x - ox
                            if 0 <= sx < w:
                                row[x] = rows[sy][sx]
                    canvas.append(bytes(row))
                write_tga(os.path.join(ART_DIR, fname + ".tga"), canvas, 32, palette(arc, pal_i))
                ui["cursors"][key] = {"path": ADDON_TEX + fname, "centred": centred}
            elif typ == "N":
                mw, mh, W, rows, adv = decode_font(data)
                tw, th = write_tga(os.path.join(ART_DIR, fname + ".tga"), rows, W, FONT_PAL)
                ui["fonts"][key.split("/")[-1]] = {"path": ADDON_TEX + fname, "cw": mw, "ch": mh,
                                                   "tw": tw, "th": th, "adv": adv}
        except Exception as ex:  # noqa - one odd entry shouldn't stop the rest
            log("  skipped", path, ex)
    return ui

def main():
    flags = [a for a in sys.argv[1:] if a.startswith("--")]
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        raise SystemExit(__doc__)
    root = args[0]
    war = root if os.path.isfile(root) else find_file(root, "data/maindat.war", "maindat.war",
                                                      "support/tomes/tome.1")
    if not war:
        war = sniff_war(root)
    if not war:
        raise SystemExit("Couldn't find Warcraft II's main data archive under %s.\n"
                         "Looked for DATA/MAINDAT.WAR, SUPPORT/TOMES/TOME.1, and any file with a "
                         "WAR archive header. If you have Warcraft II: Remastered, try the folder "
                         "of the classic / Battle.net Edition install instead." % root)
    log("Reading", war)
    arc = WarArchive(war)
    os.makedirs(DATA_DIR, exist_ok=True)
    if "--sounds" in flags:
        convert_sounds(root, arc)
        log("Done. /reload in WoW to hear it.")
        return
    global MOVIE_FORMAT
    if "--movie-blp" in flags:
        MOVIE_FORMAT = "blp"
    if "--movies" in flags:
        convert_texts(root, war)
        convert_movies(root)
        log("Done. /reload in WoW (the movies need a full restart of WoW the first time).")
        return
    if enable_swamp(arc):
        log("Expansion data found: swamp tileset enabled")
    os.makedirs(ART_DIR, exist_ok=True)
    os.makedirs(DATA_DIR, exist_ok=True)
    gfx = {e[2]: e for e in TABLES["gfx"]}

    assets = {"tilesets": {}, "sprites": {}, "icons": {}}
    for ts in TILESET_PAL:
        log("Tileset", ts)
        assets["tilesets"][ts] = convert_tileset(arc, ts)
        assets["tilesets"][ts]["special"] = TABLES["tilesets"][ts]["special"]

    log("Converting all unit, building, missile and icon graphics...")
    done = 0
    for e in TABLES["gfx"]:
        _, ver, path, pal, ent, ent2, start2 = e
        if ent >= arc.count or (ent2 and ent2 >= arc.count):
            continue
        try:
            data = arc.entry(ent)
            if len(data) < 14:
                continue
            dec = decode_gfx(data, arc.entry(ent2) if ent2 else None, start2)
            if dec[0] == 0 or dec[1] == 0 or dec[2] == 0:
                continue
            team = not path.startswith("missiles/")
            assets["sprites"][path] = save_sprite(safe_name(path), dec, palette(arc, pal), mask=team)
        except Exception as ex:  # noqa - a bad entry shouldn't stop the whole conversion
            log("  skipped", path, ex)
            continue
        done += 1
        if done % 40 == 0:
            log("  %d graphics..." % done)
    for ts in TILESET_PAL:
        icons = "tilesets/%s/icons" % ts
        if icons in assets["sprites"]:
            assets["icons"][ts] = assets["sprites"][icons]
    log("Graphics: %d" % done)

    rez_path = find_rezdat(root, war)
    rez = None
    if rez_path:
        try:
            rez = WarArchive(rez_path)
            log("Reading", rez_path, "(menus and buttons)")
        except SystemExit:
            rez = None
    if not rez:
        log("  (no rezdat / TOME.2 found: the menus will use WoW-style buttons)")
    assets["ui"] = convert_ui(arc, rez)
    u = assets["ui"]
    log("Interface: %d images, %d fonts, %d cursors, %s button sets" % (
        len(u["images"]) + len(u["frames"]), len(u["fonts"]), len(u["cursors"]), len(u["widgets"]) or "no"))

    maps = []
    for ver, path, idx in TABLES["puds"]:
        if ver != 0 and idx >= arc.count:
            continue
        try:
            m = parse_pud(arc.entry(idx))
        except Exception:  # noqa - expansion-only slots are empty on the original CD
            continue
        nice = path.split("/")[-1]
        maps.append(encode_map(("Campaign: " if "campaign" in path else "") + nice, m))
    def norm(n):
        return re.sub(r"[^a-z0-9]", "", n.lower().split(":")[-1])
    seen = {norm(m["name"]) for m in maps}
    for dp, _, fs in os.walk(root if os.path.isdir(root) else os.path.dirname(root)):
        for f in fs:
            full = os.path.join(dp, f)
            if norm(os.path.splitext(f.replace(".gz", ""))[0]) in seen:
                continue  # e.g. Remastered ships loose copies of the built-in maps
            seen.add(norm(os.path.splitext(f.replace(".gz", ""))[0]))
            try:
                if f.lower().endswith(".pud"):
                    maps.append(encode_map(os.path.splitext(f)[0], parse_pud(open(full, "rb").read())))
                elif f.lower().endswith((".sms", ".sms.gz")):
                    rd = gzip.open if f.endswith(".gz") else open
                    txt = rd(full, "rt", errors="replace").read()
                    smp = full.replace(".sms", ".smp")
                    smp_txt = rd(smp, "rt", errors="replace").read() if os.path.exists(smp) else ""
                    maps.append(encode_map(os.path.splitext(f.replace(".gz", ""))[0],
                                           parse_sms(txt, smp_txt)))
            except Exception as ex:  # noqa
                log("  skip", f, ex)
    maps = [m for m in maps if m]
    log("Maps:", len(maps))

    # keep the pictures secretart.py added to the end of the old Assets.lua
    kept = ""
    old_path = os.path.join(DATA_DIR, "Assets.lua")
    if os.path.isfile(old_path):
        old = open(old_path).read()
        a = old.find("-- secretart.py: your own pictures (begin)")
        if a >= 0:
            kept = old[a:]
    with open(old_path, "w") as f:
        f.write("-- generated by war2convert.py from your Warcraft II data\n")
        f.write("TidesAloftData = TidesAloftData or {}\nTidesAloftData.assets = %s\n" % lua(assets))
        f.write(kept)
    with open(os.path.join(DATA_DIR, "Maps.lua"), "w") as f:
        f.write("-- generated by war2convert.py from your Warcraft II data\n")
        f.write("TidesAloftData = TidesAloftData or {}\nTidesAloftData.maps = {\n")
        for mp in maps:
            f.write(lua(mp) + ",\n")
        f.write("}\n")
    convert_texts(root, war)
    # sharper 2x and 3x copies for big screens (tools/hires.py)
    try:
        import importlib.util
        spec = importlib.util.spec_from_file_location("hires", os.path.join(os.path.dirname(os.path.abspath(__file__)), "hires.py"))
        hires = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(hires)
        log("Making the sharper art (a few minutes the first time)...")
        hires.make(ADDON, quiet=True)
    except Exception as ex:  # noqa - the game works without it
        log("  sharper art skipped:", ex)
    log("Done. Wrote %d sprites, %d maps into %s" % (len(assets["sprites"]), len(maps), ADDON))
    if "--no-sounds" not in flags:
        convert_sounds(root, arc)
    if "--no-movies" not in flags:
        convert_movies(root)
    log("Restart WoW (or /reload) and type /tides")


COMMON_INSTALLS = [
    r"C:\Program Files (x86)\Warcraft II Remastered",
    r"C:\Program Files\Warcraft II Remastered",
    r"C:\Program Files (x86)\Warcraft II Battle.net Edition",
    r"C:\Program Files (x86)\Battle.net\Warcraft II Remastered",
    r"C:\GOG Games\Warcraft II",
]


def _not_packed(name):
    """Files the portable copy leaves out: half-written ones, Python's cache, the converter's log."""
    return name.endswith((".part", ".pyc")) or name == "converter_log.txt"


def converted_state():
    """What this addon folder already holds: (has data, art files, sound files)."""
    def count(d):
        n = 0
        for _, _, files in os.walk(d):
            n += sum(1 for f in files if not _not_packed(f))
        return n
    data = all(os.path.isfile(os.path.join(DATA_DIR, f)) for f in ("Assets.lua", "Maps.lua"))
    return data, count(ART_DIR), count(os.path.join(ADDON, "Sounds"))


def pack_portable(dest_dir=None):
    """Zip the whole addon, converted files included, for a PC without Warcraft II."""
    import zipfile
    data, n_art, n_snd = converted_state()
    if not data or n_art == 0:
        raise SystemExit("There's nothing converted to copy yet. Run the converter on the PC that has "
                         "Warcraft II first, then make the copy.")
    if not dest_dir:
        home = os.path.expanduser("~")
        for d in (os.path.join(home, "Desktop"), os.path.join(home, "OneDrive", "Desktop"), home):
            if os.path.isdir(d):
                dest_dir = d
                break
    out = os.path.join(dest_dir, "TidesAloft-portable.zip")
    tmp = out + ".part"
    root = os.path.basename(ADDON) or "TidesAloft"
    print("Packing %s (%d art files, %d sound files)..." % (ADDON, n_art, n_snd))
    total = 0
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, allowZip64=True) as z:
        for d, _, files in os.walk(ADDON):
            for f in files:
                full = os.path.join(d, f)
                if _not_packed(f):
                    continue
                rel = os.path.relpath(full, ADDON).replace(os.sep, "/")
                z.write(full, root + "/" + rel)
                total += 1
    # check the zip before calling it done
    with zipfile.ZipFile(tmp) as z:
        names = z.namelist()
        bad = z.testzip()
    need = [root + "/TidesAloft.toc", root + "/Data/Assets.lua", root + "/Data/Maps.lua"]
    missing = [n for n in need if n not in names]
    art_in = sum(1 for n in names if n.startswith(root + "/Art/"))
    if bad or missing or art_in != n_art or len(names) != total:
        raise SystemExit("The copy didn't check out (%s). Nothing was saved; try again." %
                         (bad or ", ".join(missing) or "file count mismatch"))
    if os.path.exists(out):
        os.remove(out)
    os.replace(tmp, out)
    size = os.path.getsize(out) / (1024 * 1024)
    print()
    print("Done: %s  (%d files, %.0f MB, checked)" % (out, total, size))
    print()
    print("On the other PC (Warcraft II not needed there):")
    print("  1. Close WoW.")
    print("  2. Unzip it into  World of Warcraft\\_forever_\\Interface\\AddOns\\")
    print("     so you get  ...\\AddOns\\TidesAloft\\TidesAloft.toc  (not TidesAloft\\TidesAloft\\...)")
    print("  3. Start WoW. Don't run the converter there.")
    return out


def interactive():
    """Started by double-click: ask for the folder instead of closing at once."""
    print(__doc__.split("\n\n")[0].strip())
    print()
    data, n_art, n_snd = converted_state()
    found = [p for p in COMMON_INSTALLS if os.path.isdir(p)]
    if data and n_art:
        print("This Tides Aloft folder already has your converted Warcraft II files")
        print("(%d art files, %d sound files), so it plays without Warcraft II installed." % (n_art, n_snd))
        print()
        print("  1  Make a copy for another PC (a zip on your Desktop)")
        print("  2  Convert again from Warcraft II" + ("" if found else " (Warcraft II isn't on this PC)"))
        print("  3  Redo just the movies (needs Warcraft II)")
        print("  Enter  Close")
        ans = input("> ").strip()
        if ans == "1":
            return "--pack"
        if ans == "3":
            sys.argv.append("--movies")
        elif ans != "2":
            return None
    found = [p for p in COMMON_INSTALLS if os.path.isdir(p)]
    if found:
        print("Found Warcraft II at:", found[0])
        ans = input("Press Enter to use it, or paste a different folder: ").strip().strip('"')
        return ans or found[0]
    print("Paste the folder where Warcraft II is installed")
    print("(Battle.net app > Warcraft II > gear icon > Show in Explorer, then copy the address bar):")
    return input("> ").strip().strip('"')


def run():
    global LOG_FILE
    log_path = os.path.join(HERE, "converter_log.txt")
    double_clicked = len([a for a in sys.argv[1:] if not a.startswith("--")]) == 0
    try:
        LOG_FILE = open(log_path, "w", encoding="utf-8")
    except Exception:  # noqa
        LOG_FILE = None
    try:
        if "--pack" in sys.argv[1:]:
            pack_portable()
        elif double_clicked:
            folder = interactive()
            if folder == "--pack":
                pack_portable()
            elif folder is None:
                pass
            elif not folder:
                raise SystemExit("No folder given.")
            else:
                sys.argv = [sys.argv[0], folder] + [a for a in sys.argv[1:] if a.startswith("--")]
                main()
        else:
            main()
        ok = True
    except SystemExit as ex:
        ok = ex.code in (None, 0)
        if not ok:
            print()
            print(ex.code if isinstance(ex.code, str) else "Stopped.")
            log(str(ex.code))
    except Exception:
        import traceback
        ok = False
        tb = traceback.format_exc()
        print()
        print("Something went wrong. The details are saved in:")
        print("  " + log_path)
        print()
        print(tb)
        if LOG_FILE:
            LOG_FILE.write("argv: %r\npython: %s\n\n%s" % (sys.argv, sys.version, tb))
            LOG_FILE.flush()
    if LOG_FILE:
        LOG_FILE.close()
        print("\n(This report is also saved as %s)" % log_path)
    if double_clicked or not ok:
        try:
            input("\nPress Enter to close this window...")
        except EOFError:
            pass


if __name__ == "__main__":
    run()
