"""secretart.py - fit your own hero pictures to Tides Aloft's Warcraft II look.

With nothing of your own: each hero is its stand-in unit repainted in that hero's colours
(RECOLOR below), every frame, so it walks, attacks and falls like a real unit. Just run this.

Full sprites: each run also writes ArtSource/Secret/<folder>/template.png, the stand-in unit's
whole sprite sheet. Draw over it in tools/SpriteMaker.html (or any pixel editor, keeping the
size), save it as sheet.png in the same folder, and run this again: the hero then walks,
attacks and falls with your frames. A sheet.png wins over a stand.png.

A lore campaign unit can wear your sheet too: put a lore.txt in the hero's folder naming the
campaign unit (unit-cc-<name>, as in Campaigns/), and run this again.

One picture instead:
Put a stand.png (the whole figure, side-on, facing right) and a portrait.png
(head and shoulders) on a plain background in ArtSource/Secret/<folder>/, then
run this once (double-click, or: py tools/secretart.py). It writes the game's
files into Art/Secret/ and a marked block at the end of Data/Assets.lua, plus Art/Secret/preview.tga to
check them beside real Warcraft II units. Nothing is downloaded, nothing runs
on its own, and the files stay on this PC (they're in .gitignore).

Standard library only: run the Warcraft II converter first, since the colours
and sizes come from its files.
"""
import os
import re
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import war2convert as W  # noqa: E402  (write_tga, lua, pow2)

# each folder's stand-in: the Warcraft II unit whose size it takes
STAND_IN = {"x01": "orc/units/grunt", "x02": "human/units/mage", "x03": "human/units/elven_archer",
            "x04": "human/units/footman", "x05": "orc/units/death_knight",
            "x06": "orc/units/grunt", "x07": "orc/units/troll_axethrower", "x08": "human/units/elven_archer",
            "x09": "human/units/mage", "x10": "human/units/footman", "x11": "human/units/mage",
            "x12": "human/units/mage", "x13": "orc/units/ogre", "x14": "human/units/elven_archer",
            "x15": "human/units/dwarven_demolition_squad", "x16": "human/units/mage", "x17": "human/units/knight",
            "x18": "orc/units/death_knight", "x19": "orc/units/dragon", "x20": "human/units/mage"}
PALETTE_FROM = ["human/units/footman", "orc/units/grunt", "human/units/mage", "human/units/elven_archer",
                "orc/units/death_knight", "orc/units/ogre", "human/units/knight"]
TEX = "Interface\\AddOns\\TidesAloft\\Art\\Secret\\"
TRANSPARENT = 255


# ---------------------------------------------------------------------------
# PNG in
# ---------------------------------------------------------------------------
def read_png(path):
    """(w, h, rows): rows top first, each a list of (r, g, b, a)."""
    d = open(path, "rb").read()
    if d[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG file")
    i, idat, hdr = 8, bytearray(), None
    while i < len(d):
        n = struct.unpack(">I", d[i:i + 4])[0]
        t = d[i + 4:i + 8]
        body = d[i + 8:i + 8 + n]
        if t == b"IHDR":
            hdr = struct.unpack(">IIBBBBB", body)
        elif t == b"IDAT":
            idat += body
        elif t == b"IEND":
            break
        i += 12 + n
    w, h, depth, ctype, _, _, inter = hdr
    if depth != 8 or ctype not in (2, 6) or inter != 0:
        raise ValueError("needs an 8-bit RGB or RGBA PNG (no 16-bit, no palette, not interlaced); "
                         "re-save it as 8-bit RGBA")
    bpp = 4 if ctype == 6 else 3
    raw = zlib.decompress(bytes(idat))
    stride = w * bpp
    prev = bytearray(stride)
    rows, p = [], 0
    for _ in range(h):
        f = raw[p]
        line = bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        rows.append([tuple(line[x:x + bpp]) + ((255,) if bpp == 3 else ()) for x in range(0, stride, bpp)])
        prev = line
    return w, h, rows


# ---------------------------------------------------------------------------
# the converted files: sprite sizes, their pixels, the palette
# ---------------------------------------------------------------------------
def read_tga(path):
    """(w, h, rows) of a 32bpp TGA as war2convert writes it; rows top first, (r, g, b, a)."""
    d = open(path, "rb").read()
    rle = d[2] == 10
    w, h = struct.unpack("<HH", d[12:16])
    px, i = [], 18 + d[0]
    while len(px) < w * h:
        if rle:
            c = d[i]; i += 1
            n = (c & 0x7f) + 1
            if c & 0x80:
                v = d[i:i + 4]; i += 4
                px += [v] * n
            else:
                for _ in range(n):
                    px.append(d[i:i + 4]); i += 4
        else:
            px.append(d[i:i + 4]); i += 4
    rows = [[(p[2], p[1], p[0], p[3]) for p in px[r * w:(r + 1) * w]] for r in range(h)]
    if not (d[17] & 0x20):
        rows.reverse()
    return w, h, rows


def sprite_info(assets, key):
    m = re.search(r'\["%s"\]=\{' % re.escape(key), assets)
    if not m:
        return None
    body = assets[m.end():m.end() + 600]
    fw = int(re.search(r"fw=(\d+)", body).group(1))
    fh = int(re.search(r"fh=(\d+)", body).group(1))
    path = re.search(r'path="([^"]+)"', body).group(1)
    name = path.replace("\\\\", "\\").split("\\")[-1]
    return {"fw": fw, "fh": fh, "file": name}


def sprite_sheet(assets, key):
    """A converted unit's whole sheet: frame size, columns, frame count and pages."""
    m = re.search(r'\["%s"\]=\{' % re.escape(key), assets)
    if not m:
        return None
    depth, i = 1, m.end()
    while depth and i < len(assets):
        depth += {"{": 1, "}": -1}.get(assets[i], 0)
        i += 1
    body = assets[m.end():i]
    num = lambda k: int(re.search(r"\b%s=(\d+)" % k, body).group(1))
    pages = []
    for pm in re.finditer(r"\{([^{}]*path=[^{}]*)\}", body):
        pb = pm.group(1)
        path = re.search(r'path="([^"]+)"', pb).group(1)
        mk = re.search(r'mask="([^"]+)"', pb)
        pages.append({"file": path.replace("\\\\", "\\").split("\\")[-1],
                      "mask": mk.group(1).replace("\\\\", "\\").split("\\")[-1] if mk else None,
                      "row0": int(re.search(r"row0=(\d+)", pb).group(1)), "rows": int(re.search(r"\brows=(\d+)", pb).group(1))})
    return {"fw": num("fw"), "fh": num("fh"), "cols": num("cols"), "count": num("count"), "pages": pages}


def unit_anims(rules, sheet_key):
    """The animations (frame, wait[, strike]) of the unit drawn with this sheet, from Rules.lua."""
    anim = None
    starts = [m.start() for m in re.finditer(r'\["unit-[^"]+"\]=\{', rules)]
    for k, a0 in enumerate(starts):
        seg = rules[a0:starts[k + 1] if k + 1 < len(starts) else len(rules)]
        if 'file="%s"' % sheet_key in seg:
            m = re.search(r'anim="([^"]+)"', seg)
            if m:
                anim = m.group(1)
                break
    if not anim:
        return {}
    a = re.search(r'\["%s"\]=\{' % re.escape(anim), rules)
    if not a:
        return {}
    depth, i = 1, a.end()
    while depth:
        depth += {"{": 1, "}": -1}.get(rules[i], 0)
        i += 1
    body = rules[a.end() - 1:i]
    body = re.sub(r"([A-Za-z_]\w*)=", r'"\1":', body)
    body = re.sub(r"\{(?=\s*-?\d|\s*\{)", "[", body)
    out, stack = [], []
    for ch in body:
        if ch in "[{":
            stack.append(ch); out.append(ch)
        elif ch == "}":
            out.append("]" if stack.pop() == "[" else "}")
        else:
            out.append(ch)
    import json
    return json.loads("".join(out))


def sheet_frames(art, sh, which="file"):
    """Every frame of a converted sheet, rows top first, (r, g, b, a); which="mask" for the team colour."""
    frames = [None] * sh["count"]
    fw, fh, cols = sh["fw"], sh["fh"], sh["cols"]
    for pg in sh["pages"]:
        if not pg.get(which):
            continue
        _, _, rows = read_tga(os.path.join(art, pg[which] + ".tga"))
        for r in range(pg["rows"]):
            for c in range(cols):
                f = (pg["row0"] + r) * cols + c
                if f < len(frames):
                    frames[f] = [line[c * fw:(c + 1) * fw] for line in rows[r * fh:(r + 1) * fh]]
    blank = [[(0, 0, 0, 0)] * fw for _ in range(fh)]
    return [f or blank for f in frames]


def write_png(path, rows, text=None):
    """An 8-bit RGBA PNG; text: {key: value} as tEXt chunks."""
    h, w = len(rows), len(rows[0])
    raw = bytearray()
    for r in rows:
        raw.append(0)
        for p in r:
            raw += bytes(p)

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    out = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    for k, v in (text or {}).items():
        out += chunk(b"tEXt", k.encode("latin-1") + b"\0" + v.encode("latin-1"))
    out += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(out)


# Each hero's colours when there's no art of its own: its stand-in repainted. Keys: the team-colour
# parts (cloaks, tabards), skin, metal, leather, gold (yellow hair, trim) and blue (cloth, gems);
# missing or None keeps the unit's own. shave: the beard below the face becomes robe
# (cut: it goes from the outline where it sticks out); long_hair: hair falls that many pixels over the robe.
RECOLOR = {
    "x01": {"team": (40, 70, 160), "skin": None, "metal": (70, 75, 85), "leather": (110, 80, 50)},
    "x02": {"team": (205, 225, 245), "skin": None, "metal": (180, 190, 210), "leather": (215, 185, 95), "shave": True},
    "x03": {"team": (70, 40, 95), "skin": (150, 160, 190), "metal": (55, 55, 65), "leather": (45, 38, 50), "gold": (95, 85, 115), "blue": (60, 40, 80)},
    "x04": {"team": (40, 60, 165), "skin": None, "metal": (185, 185, 195), "leather": (150, 115, 40)},
    "x05": {"team": (90, 150, 205), "skin": (175, 190, 210), "metal": (110, 130, 150), "leather": (40, 50, 70)},
    "x06": {"team": (150, 30, 30), "skin": (120, 120, 70), "metal": (60, 60, 60), "leather": (90, 60, 40)},
    "x07": {"team": (40, 125, 125), "skin": (70, 110, 150), "metal": (90, 90, 90), "leather": (100, 70, 40)},
    "x08": {"team": (115, 95, 175), "skin": (140, 110, 185), "metal": (175, 175, 205), "leather": (80, 60, 110), "gold": (60, 110, 175), "blue": (150, 150, 205)},
    "x09": {"team": (50, 125, 60), "skin": (120, 95, 155), "metal": (110, 140, 90), "leather": (100, 70, 40), "gold": (70, 125, 60), "blue": (70, 125, 60)},
    "x10": {"team": (85, 85, 95), "skin": None, "metal": (120, 120, 130), "leather": (70, 50, 40)},
    "x11": {"team": (70, 95, 185), "skin": None, "metal": (215, 190, 110), "leather": (205, 175, 95), "shave": True},
    "x12": {"team": (150, 120, 205), "skin": (130, 150, 205), "metal": (175, 175, 215), "leather": (110, 110, 175), "blue": (230, 220, 160)},
    "x13": {"team": (135, 60, 40), "skin": (135, 100, 70), "metal": (110, 100, 90), "leather": (90, 70, 50)},
    "x14": {"team": (175, 40, 30), "skin": None, "metal": (205, 170, 80), "leather": (120, 40, 30), "blue": (175, 40, 30)},
    "x15": {"team": (40, 70, 155), "skin": None, "metal": (155, 155, 165), "leather": (110, 80, 40)},
    "x16": {"team": (175, 40, 30), "skin": None, "metal": (215, 175, 60), "leather": (220, 180, 80), "blue": (80, 190, 60), "shave": True},
    "x17": {"team": (60, 80, 155), "skin": None, "metal": (195, 195, 205), "leather": (80, 60, 40)},
    "x18": {"team": (80, 185, 60), "skin": (110, 80, 135), "metal": (50, 60, 50), "leather": (40, 40, 40), "blue": (80, 185, 60)},
    "x19": {"team": (195, 50, 40), "skin": (190, 70, 50), "metal": (150, 60, 50), "leather": (170, 80, 40)},
    "x20": {"team": (95, 60, 145), "skin": None, "metal": (110, 100, 140), "leather": (80, 60, 50), "blue": (150, 110, 220)},
}


def classify(rgb):
    """What a unit's pixel is made of, by its colour: metal, skin, leather, or None (outlines, the rest)."""
    r, g, b = [v / 255.0 for v in rgb[:3]]
    mx, mn = max(r, g, b), min(r, g, b)
    if mx < 0.16:
        return None
    sat = (mx - mn) / mx if mx else 0
    if sat < 0.18:
        return "metal"
    if mx == r:
        hue = (60 * ((g - b) / (mx - mn))) % 360
    elif mx == g:
        hue = 60 * ((b - r) / (mx - mn)) + 120
    else:
        hue = 60 * ((r - g) / (mx - mn)) + 240
    if 70 <= hue <= 150 and sat >= 0.2:
        return "skin"                                    # an orc's green
    if 10 <= hue <= 45:
        return "skin" if mx >= 0.62 and sat < 0.66 else "leather"
    if 45 < hue < 70 and sat >= 0.35:
        return "gold"                                    # yellow hair, gilt trim
    if 190 <= hue <= 260 and sat >= 0.3:
        return "blue"                                    # blue cloth and gems that aren't team colour
    return None


def repaint(rgb, target, shade=None):
    """target, at the brightness of the old pixel (or of the team-colour shade)."""
    if shade is None:
        k = max(rgb[:3]) / 255.0 / 0.62
    else:
        k = shade * 1.1
    k = max(0.3, min(1.6, k))
    return tuple(max(0, min(255, int(c * k))) for c in target)


def shave(orig, frame, robe, cut=False):
    """Take the beard off a frame: the brown just below the face (its topmost patch of skin) becomes
    robe. orig gives what each pixel was; frame is what's drawn (maybe already repainted)."""
    h, w = len(orig), len(orig[0])
    skin = {(x, y) for y in range(h) for x in range(w) if orig[y][x][3] and classify(orig[y][x]) == "skin"}
    if not skin:
        return frame
    # the face: the patch of skin nearest the top (hands are lower down)
    top = min(skin, key=lambda p: (p[1], p[0]))
    face, todo = set(), [top]
    while todo:
        p = todo.pop()
        if p in face or p not in skin:
            continue
        face.add(p)
        todo += [(p[0] + dx, p[1] + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)]
    if len(face) < 3:
        return frame
    fx0, fx1 = min(p[0] for p in face), max(p[0] for p in face)
    fy0, fy1 = min(p[1] for p in face), max(p[1] for p in face)

    def brown(x, y):
        p = orig[y][x]
        return p[3] and (classify(p) == "leather" or (classify(p) is None and max(p[:3]) >= 30 and p[0] > p[2] + 15))
    beard, todo = set(), [(x, y) for (x, y) in face]
    while todo:
        x, y = todo.pop()
        for dx in (-1, 0, 1):
            for dy in (0, 1):
                q = (x + dx, y + dy)
                if q in beard or q in face:
                    continue
                if not (fx0 - 5 <= q[0] <= fx1 + 5 and fy0 + 2 <= q[1] <= fy1 + 9 and 0 <= q[0] < w and q[1] < h):
                    continue
                if brown(*q):
                    beard.add(q)
                    todo.append(q)
    # on the chest (body above and below it, or both sides) it becomes robe; sticking out, it goes
    def body(x, y):
        return 0 <= x < w and 0 <= y < h and orig[y][x][3] and (x, y) not in beard

    out = [list(r) for r in frame]
    for (x, y) in beard:
        inside = (any(body(x, yy) for yy in range(y - 1, -1, -1)) and any(body(x, yy) for yy in range(y + 1, h))) or \
                 (any(body(xx, y) for xx in range(x - 1, -1, -1)) and any(body(xx, y) for xx in range(x + 1, w)))
        out[y][x] = repaint(orig[y][x], robe, 0.62 + 0.3 * (max(orig[y][x][:3]) / 255.0)) + (255,) if inside or not cut else (0, 0, 0, 0)
    return out


def long_hair(orig, mask, frame, length):
    """Hair from the head falls `length` pixels further, over the robe (never past the face)."""
    h, w = len(orig), len(orig[0])
    hair = {(x, y) for y in range(h) for x in range(w) if orig[y][x][3] and classify(orig[y][x]) == "leather"}
    # the head: the biggest patch of hair at least four pixels wide (a staff is thinner)
    seen, head = set(), set()
    for p in sorted(hair, key=lambda q: q[1]):
        if p in seen:
            continue
        comp, todo = set(), [p]
        while todo:
            q = todo.pop()
            if q in comp or q not in hair:
                continue
            comp.add(q)
            todo += [(q[0] + dx, q[1] + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)]
        seen |= comp
        xs = [q[0] for q in comp]
        if max(xs) - min(xs) >= 3 and len(comp) > len(head) and min(q[1] for q in comp) < h * 0.6:
            head = comp
    if not head:
        return frame
    skin = {(x, y) for y in range(h) for x in range(w) if orig[y][x][3] and classify(orig[y][x]) == "skin"}
    face_cols = {x for (x, y) in skin if y <= max(q[1] for q in head) + 2 and y >= min(q[1] for q in head) - 2}
    out = [list(r) for r in frame]
    for x in {q[0] for q in head}:
        if x in face_cols:
            continue
        yb = max(q[1] for q in head if q[0] == x)
        for dy in range(1, length + 1):
            y = yb + dy
            if y >= h or not (mask and mask[y][x][3]):
                break
            out[y][x] = frame[yb][x] if dy < length else tuple(max(0, int(c * 0.7)) for c in frame[yb][x][:3]) + (255,)
    return out


def recolour(frames, masks, recipe):
    out = []
    for f, fr in enumerate(frames):
        mk = masks[f] if masks else None
        rows = []
        for y, line in enumerate(fr):
            row = []
            for x, p in enumerate(line):
                if not p[3]:
                    row.append(p)
                    continue
                m = mk[y][x] if mk else (0, 0, 0, 0)
                if m[3] and recipe.get("team"):
                    row.append(repaint(p, recipe["team"], m[0] / 255.0) + (255,))
                    continue
                kind = classify(p)
                t = recipe.get(kind) if kind else None
                row.append(repaint(p, t) + (255,) if t else p)
            rows.append(row)
        if recipe.get("shave"):
            rows = shave(fr, rows, recipe.get("team") or (200, 200, 200), recipe.get("cut"))
        if recipe.get("long_hair"):
            rows = long_hair(fr, mk, rows, recipe["long_hair"])
        out.append(rows)
    return out


def icon_size(assets):
    m = re.search(r"icons=\{summer=\{", assets)
    if m:
        body = assets[m.end():m.end() + 400]
        fw, fh = re.search(r"fw=(\d+)", body), re.search(r"fh=(\d+)", body)
        if fw and fh:
            return int(fw.group(1)), int(fh.group(1))
    return 46, 38


def first_frame(art, info):
    w, h, rows = read_tga(os.path.join(art, info["file"] + ".tga"))
    return [r[:info["fw"]] for r in rows[:info["fh"]]]


def opaque_box(rows):
    ys = [y for y, r in enumerate(rows) if any(p[3] for p in r)]
    xs = [x for r in rows for x, p in enumerate(r) if p[3]]
    if not ys:
        return None
    return min(xs), ys[0], max(xs), ys[-1]


def build_palette(art, assets):
    count = {}
    for key in PALETTE_FROM:
        info = sprite_info(assets, key)
        if not info or not os.path.exists(os.path.join(art, info["file"] + ".tga")):
            continue
        _, _, rows = read_tga(os.path.join(art, info["file"] + ".tga"))
        for r in rows:
            for p in r:
                if p[3]:
                    c = p[:3]
                    count[c] = count.get(c, 0) + 1
    if not count:
        raise SystemExit("No converted Warcraft II units found: run the Warcraft II converter first.")
    return [c for c, _ in sorted(count.items(), key=lambda kv: -kv[1])][:255]


# ---------------------------------------------------------------------------
# shaping a picture
# ---------------------------------------------------------------------------
def cut_background(rows):
    """Take away the background. A picture already cut out (clear corners) keeps its own
    transparency; otherwise the background is what joins the edges in the corners' colour,
    following a soft gradient, so a light patch inside the figure is kept."""
    h, w = len(rows), len(rows[0])
    corners = [rows[0][0], rows[0][w - 1], rows[h - 1][0], rows[h - 1][w - 1]]
    if any(c[3] < 128 for c in corners):
        return [[(0, 0, 0, 0) if p[3] < 128 else p for p in r] for r in rows]
    bg = tuple(sum(c[k] for c in corners) // 4 for k in range(3))

    def near(a, b, tol):
        return all(abs(a[k] - b[k]) <= tol for k in range(3))
    gone = [[False] * w for _ in range(h)]
    stack = []
    for x in range(w):
        stack += [(x, 0, None), (x, h - 1, None)]
    for y in range(h):
        stack += [(0, y, None), (w - 1, y, None)]
    while stack:
        x, y, came = stack.pop()
        if gone[y][x]:
            continue
        p = rows[y][x]
        if not (p[3] < 128 or near(p, bg, 24) or (came is not None and near(p, came, 6) and near(p, bg, 64))):
            continue
        gone[y][x] = True
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and not gone[ny][nx]:
                stack.append((nx, ny, p))
    return [[(0, 0, 0, 0) if gone[y][x] else rows[y][x] for x in range(w)] for y in range(h)]


def crop(rows):
    box = opaque_box(rows)
    if not box:
        raise ValueError("the picture is empty once its background is taken away")
    x0, y0, x1, y1 = box
    return [r[x0:x1 + 1] for r in rows[y0:y1 + 1]]


def scale(rows, w, h):
    sh, sw = len(rows), len(rows[0])
    return [[rows[min(sh - 1, y * sh // h)][min(sw - 1, x * sw // w)] for x in range(w)] for y in range(h)]


def nearest(pal, cache):
    def find(c):
        if c in cache:
            return cache[c]
        best = min(range(len(pal)), key=lambda i: 2 * (pal[i][0] - c[0]) ** 2 + 4 * (pal[i][1] - c[1]) ** 2 + 3 * (pal[i][2] - c[2]) ** 2)
        cache[c] = best
        return best
    return find


def to_indices(rows, find):
    return [[TRANSPARENT if not p[3] else find(p[:3]) for p in r] for r in rows]


def outline(idx, dark):
    h, w = len(idx), len(idx[0])
    out = [r[:] for r in idx]
    for y in range(h):
        for x in range(w):
            if idx[y][x] == TRANSPARENT:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and idx[ny][nx] != TRANSPARENT:
                        out[y][x] = dark
                        break
    return out


def place(idx, fw, fh, cx, bottom):
    canvas = [[TRANSPARENT] * fw for _ in range(fh)]
    h, w = len(idx), len(idx[0])
    x0, y0 = cx - w // 2, bottom - h + 1
    for y in range(h):
        for x in range(w):
            if idx[y][x] != TRANSPARENT and 0 <= x0 + x < fw and 0 <= y0 + y < fh:
                canvas[y0 + y][x0 + x] = idx[y][x]
    return canvas


def write(path, idx, pal):
    w = len(idx[0])
    rows = [bytes(r) for r in idx]
    full = list(pal) + [(0, 0, 0)] * (256 - len(pal))
    return W.write_tga(path, rows, w, full, transparent=TRANSPARENT)


def sprite_entry(name, fw, fh, tw, th):
    return {"fw": fw, "fh": fh, "cols": 1, "count": 1,
            "pages": [{"path": TEX + name, "tw": tw, "th": th, "row0": 0, "rows": 1}]}


def write_sheet(out_dir, hid, idx, sh, pal):
    """A whole sheet (palette indices) into the game's files, in pages; its sprite entry."""
    nrows = -(-sh["count"] // sh["cols"])
    per = max(1, 2048 // sh["fh"])
    pages = []
    for n, r0 in enumerate(range(0, nrows, per)):
        name = hid + "_sheet" + ("" if n == 0 else str(n + 1))
        part = idx[r0 * sh["fh"]:min(nrows, r0 + per) * sh["fh"]]
        tw, th = write(os.path.join(out_dir, name + ".tga"), part, pal)
        pages.append({"path": TEX + name, "tw": tw, "th": th, "row0": r0, "rows": min(per, nrows - r0)})
    return {"fw": sh["fw"], "fh": sh["fh"], "cols": sh["cols"], "count": sh["count"], "pages": pages}


def preview_of(idx, sh, art):
    """The east-facing standing frame of a sheet, and the stand-in's, for preview.tga."""
    east = min(2, sh["cols"] - 1)
    return [r[east * sh["fw"]:(east + 1) * sh["fw"]] for r in idx[:sh["fh"]]], sheet_frames(art, sh)[east]


# ---------------------------------------------------------------------------
def convert(addon):
    src_root = os.path.join(addon, "ArtSource", "Secret")
    art, data = os.path.join(addon, "Art"), os.path.join(addon, "Data")
    out_dir = os.path.join(art, "Secret")
    assets_path = os.path.join(data, "Assets.lua")
    if not os.path.exists(assets_path):
        raise SystemExit("Data/Assets.lua is missing: run the Warcraft II converter first.")
    assets = open(assets_path).read()
    pal = build_palette(art, assets)
    find = nearest(pal, {})
    dark = min(range(len(pal)), key=lambda i: sum(pal[i]))
    light = max(range(len(pal)), key=lambda i: sum(pal[i]))
    os.makedirs(out_dir, exist_ok=True)
    result, previews = {}, []
    iw, ih = icon_size(assets)
    rules_path = os.path.join(addon, "Rules.lua")
    rules = open(rules_path).read() if os.path.exists(rules_path) else ""
    for hid in sorted(STAND_IN):
        folder = os.path.join(src_root, hid)
        sh = sprite_sheet(assets, STAND_IN[hid])
        if sh and not all(os.path.exists(os.path.join(art, pg["file"] + ".tga")) for pg in sh["pages"]):
            sh = None
        # a template to draw over: the stand-in's own frames, with its layout written inside
        if sh:
            try:
                frames = sheet_frames(art, sh)
                cols, nrows = sh["cols"], -(-sh["count"] // sh["cols"])
                blank = (0, 0, 0, 0)
                rows = []
                for r in range(nrows):
                    for y in range(sh["fh"]):
                        line = []
                        for c in range(cols):
                            f = r * cols + c
                            line += frames[f][y] if f < len(frames) else [blank] * sh["fw"]
                        rows.append(line)
                meta = {"hero": hid, "fw": sh["fw"], "fh": sh["fh"], "cols": cols, "rows": nrows, "count": sh["count"],
                        "anims": unit_anims(rules, STAND_IN[hid])}
                os.makedirs(folder, exist_ok=True)
                import json
                write_png(os.path.join(folder, "template.png"), rows, {"TidesAloft": json.dumps(meta)})
            except (ValueError, OSError) as ex:
                print("%s: no template (%s)" % (hid, ex))
        if not os.path.isdir(folder):
            continue
        entry, frame, pframe, ref = {}, None, None, None
        sheet = os.path.join(folder, "sheet.png")
        if os.path.exists(sheet) and sh:
            try:
                w, h, px = read_png(sheet)
                nrows = -(-sh["count"] // sh["cols"])
                want = (sh["cols"] * sh["fw"], nrows * sh["fh"])
                if (w, h) != want:
                    raise ValueError("sheet.png should be %d x %d (the template's size), not %d x %d" % (want + (w, h)))
                idx = [[TRANSPARENT if p[3] < 128 else find(p[:3]) for p in r] for r in px]
                entry["sheet"], frame, ref = write_sheet(out_dir, hid, idx, sh, pal), *preview_of(idx, sh, art)
                print("%s: sheet done" % hid)
            except (ValueError, OSError) as ex:
                print("%s: %s" % (hid, ex))
        lore = read_lore(folder)
        if lore:
            entry["lore"] = lore
        stand = os.path.join(folder, "stand.png")
        # no art of your own: the stand-in, repainted in the hero's colours
        if "sheet" not in entry and not os.path.exists(stand) and sh and hid in RECOLOR:
            try:
                frames = recolour(sheet_frames(art, sh), sheet_frames(art, sh, "mask") if any(pg.get("mask") for pg in sh["pages"]) else None, RECOLOR[hid])
                cols, nrows = sh["cols"], -(-sh["count"] // sh["cols"])
                idx = []
                for r in range(nrows):
                    for y in range(sh["fh"]):
                        line = []
                        for c in range(cols):
                            f = r * cols + c
                            line += [TRANSPARENT if not p[3] else find(p[:3]) for p in frames[f][y]] if f < len(frames) else [TRANSPARENT] * sh["fw"]
                        idx.append(line)
                entry["sheet"], frame, ref = write_sheet(out_dir, hid, idx, sh, pal), *preview_of(idx, sh, art)
                print("%s: recoloured" % hid)
            except (ValueError, OSError) as ex:
                print("%s: %s" % (hid, ex))
        if not os.path.exists(stand) and "sheet" not in entry:
            if set(os.listdir(folder)) - {"template.png"}:
                print("%s: no sheet.png or stand.png, skipped" % hid)
            continue
        try:
            if os.path.exists(stand):
                info = sprite_info(assets, STAND_IN[hid])
                ref = first_frame(art, info)
                box = opaque_box(ref) or (0, 0, info["fw"] - 1, int(info["fh"] * 0.6))
                target_h = box[3] - box[1] + 1
                fig = crop(cut_background(read_png(stand)[2]))
                fw_ = max(1, min(info["fw"] - 4, round(len(fig[0]) * target_h / len(fig))))
                idx = outline([[TRANSPARENT] * (fw_ + 2)] + [[TRANSPARENT] + r + [TRANSPARENT] for r in
                              to_indices(scale(fig, fw_, target_h), find)] + [[TRANSPARENT] * (fw_ + 2)], dark)
                frame = place(idx, info["fw"], info["fh"], info["fw"] // 2, box[3] + 1)
                tw, th = write(os.path.join(out_dir, hid + "_stand.tga"), frame, pal)
                entry["stand"] = sprite_entry(hid + "_stand", info["fw"], info["fh"], tw, th)
            portrait = os.path.join(folder, "portrait.png")
            if os.path.exists(portrait):
                face = crop(cut_background(read_png(portrait)[2]))
                k = min((iw - 4) / len(face[0]), (ih - 4) / len(face))
                pw, ph = max(1, int(len(face[0]) * k)), max(1, int(len(face) * k))
                fidx = to_indices(scale(face, pw, ph), find)
                pframe = [[dark] * iw for _ in range(ih)]
                for y in range(ph):
                    for x in range(pw):
                        v = fidx[y][x]
                        pframe[(ih - ph) // 2 + y][(iw - pw) // 2 + x] = dark if v == TRANSPARENT else v
                for x in range(iw):
                    for t in (0, 1):
                        pframe[t][x] = light
                        pframe[ih - 1 - t][x] = dark
                for y in range(ih):
                    for t in (0, 1):
                        pframe[y][t] = light
                        pframe[y][iw - 1 - t] = dark
                tw, th = write(os.path.join(out_dir, hid + "_portrait.tga"), pframe, pal)
                entry["portrait"] = sprite_entry(hid + "_portrait", iw, ih, tw, th)
            result[hid] = entry
            if frame:
                previews.append((hid, frame, pframe, ref))
            print("%s: done" % hid)
        except (ValueError, OSError, AttributeError) as ex:
            print("%s: %s" % (hid, ex))
    if previews:
        # each hero beside its stand-in, then the other units for scale, portrait last
        others = []
        for key in PALETTE_FROM:
            info = sprite_info(assets, key)
            if info and os.path.exists(os.path.join(art, info["file"] + ".tga")):
                others.append(first_frame(art, info))
        cell = max(len(f[0]) for _, f, _, _ in previews)
        cellh = max(len(f) for _, f, _, _ in previews)
        width = cell * (2 + len(others)) + iw + 8
        sheet = []
        for _, frame, pframe, ref in previews:
            band = [[TRANSPARENT] * width for _ in range(cellh)]
            for col, f in enumerate([to_indices(ref, find)] + [frame] + [to_indices(o, find) for o in others]):
                for y in range(min(cellh, len(f))):
                    for x in range(min(cell, len(f[y]))):
                        if f[y][x] != TRANSPARENT:
                            band[y][col * cell + x] = f[y][x]
            if pframe:
                for y in range(min(cellh, len(pframe))):
                    for x in range(iw):
                        band[y][width - iw - 4 + x] = pframe[y][x]
            sheet += band
        write(os.path.join(out_dir, "preview.tga"), sheet, pal)
    # (the block rides at the end of Assets.lua, a file the game always loads; the converter keeps it)
    block = BLOCK_START + "\nTidesAloftData.secretArt = %s\n" % W.lua(result) + BLOCK_END + "\n"
    path = os.path.join(data, "Assets.lua")
    text = strip_block(open(path).read())
    with open(path, "w") as f:
        f.write(text + block)
    print("Wrote %d hero(es). Check Art/Secret/preview.tga, then /reload in game." % len(result))
    write_shared(addon, out_dir, result)
    # their sharper copies too (tools/hires.py; it skips what hasn't changed)
    try:
        import importlib.util
        spec = importlib.util.spec_from_file_location("hires", os.path.join(HERE, "hires.py"))
        hires = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(hires)
        hires.make(addon, quiet=True)
    except Exception as ex:  # noqa - the game works without it
        print("(sharper copies skipped: %s)" % ex)


SHARED_DIR = "SecretArt"
SHARED_TEX = "Interface\\AddOns\\TidesAloft\\SecretArt\\"


def write_shared(addon, out_dir, result):
    """The copy that goes in the repo, so a clone (a playtester's) gets your heroes too: SecretArt/ holds each
    hero's sheet, and SecretArt.lua adds them for any hero this PC hasn't built itself. A hero whose folder
    has a private.txt stays off it. Commit the changes with GitHub Desktop."""
    import shutil
    dest = os.path.join(addon, SHARED_DIR)
    os.makedirs(dest, exist_ok=True)
    src_root = os.path.join(addon, "ArtSource", "Secret")
    shared = {}
    for hid in sorted(result):
        sheet = result[hid].get("sheet")
        if not sheet or os.path.exists(os.path.join(src_root, hid, "private.txt")):
            continue
        entry = dict(sheet, pages=[])
        for pg in sheet["pages"]:
            name = pg["path"].split("\\")[-1]
            shutil.copyfile(os.path.join(out_dir, name + ".tga"), os.path.join(dest, name + ".tga"))
            entry["pages"].append(dict(pg, path=SHARED_TEX + name))
        shared[hid] = {"sheet": entry}
    for f in os.listdir(dest):   # (a hero taken off, or a page no longer made)
        if f.endswith(".tga") and f.split("_")[0] not in shared:
            os.remove(os.path.join(dest, f))
    with open(os.path.join(addon, "SecretArt.lua"), "w", newline="\n") as f:
        f.write(SHARED_LUA % W.lua(shared))
    print("Shared %d hero(es) in SecretArt/ for the repo." % len(shared))


SHARED_LUA = """-- made by tools/secretart.py: the secret heroes' own sheets, shared through the repo so every clone has them.
-- A hero this PC built itself (Data/Assets.lua) keeps its own copy.
TidesAloftData = TidesAloftData or {}
local mine = TidesAloftData.secretArt or {}
for id, art in pairs(%s) do
  if not mine[id] then mine[id] = art end
end
TidesAloftData.secretArt = mine
"""


def read_lore(folder):
    """The lore campaign units this hero's sheet also draws: lore.txt in the folder, one unit per line
    (unit-cc-...). It stays on this PC like the rest of ArtSource/."""
    path = os.path.join(folder, "lore.txt")
    if not os.path.exists(path):
        return []
    return [w for w in open(path, encoding="utf-8").read().split() if re.match(r"^unit-cc-[a-z0-9-]+$", w)]


BLOCK_START = "-- secretart.py: your own pictures (begin)"
BLOCK_END = "-- secretart.py: your own pictures (end)"


def strip_block(text):
    """Assets.lua without an earlier secretart block."""
    a = text.find(BLOCK_START)
    if a < 0:
        return text
    b = text.find(BLOCK_END, a)
    b = len(text) if b < 0 else b + len(BLOCK_END) + 1
    return text[:a] + text[b:]


def main():
    args = sys.argv[1:]
    addon = os.path.dirname(HERE)
    if "--addon" in args:
        addon = args[args.index("--addon") + 1]
    try:
        convert(addon)
    finally:
        # (double-clicked on Windows: keep the window open to read what happened)
        if os.name == "nt" and not args:
            input("\nPress Enter to close.")


if __name__ == "__main__":
    main()
