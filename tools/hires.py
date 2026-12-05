"""hires.py - sharper Tides Aloft art for big screens.

Makes 2x and 3x copies of the converted Warcraft II art with a pixel-art filter (Scale2x and
Scale3x: it rounds off the staircase on diagonals and curves, and never blends colours, so edges
stay hard and crisp). The game picks the copy that matches how big it's drawing the pixels.

war2convert.py and secretart.py run this for you. To run it by hand: double-click it, or
    py tools\\hires.py
It only redoes pictures that changed, so later runs are quick. Everything stays on your PC.
"""
import array
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TEX = "Interface\\AddOns\\TidesAloft\\Art\\"
MAX_TEX = 2048                      # the biggest texture side the game uses
FACTORS = (2, 3)
BLOCK_START = "-- hires.py: sharper art (begin)"
BLOCK_END = "-- hires.py: sharper art (end)"


# ---------------------------------------------------------------------------
# reading the converter's Lua tables
# ---------------------------------------------------------------------------
def parse_lua(text, i=0):
    """The Lua value starting at text[i] (tables, strings, numbers, true/false); (value, next i)."""
    def ws(i):
        while i < len(text) and text[i] in " \t\r\n":
            i += 1
        return i
    i = ws(i)
    c = text[i]
    if c == "{":
        i += 1
        arr, obj = [], {}
        while True:
            i = ws(i)
            if text[i] == "}":
                return (obj if obj else arr) if not (obj and arr) else dict(obj, **{k + 1: v for k, v in enumerate(arr)}), i + 1
            key = None
            if text[i] == "[":
                key, i = parse_lua(text, i + 1)
                i = ws(i)
                i = ws(i + 1)                       # ]
                i = ws(i + 1)                       # =
            else:
                m = re.match(r"([A-Za-z_]\w*)\s*=", text[i:])
                if m:
                    key = m.group(1)
                    i += m.end()
            val, i = parse_lua(text, i)
            if key is None:
                arr.append(val)
            else:
                obj[key] = val
            i = ws(i)
            if text[i] == ",":
                i += 1
    if c == '"':
        j, out = i + 1, []
        while text[j] != '"':
            if text[j] == "\\":
                out.append(text[j + 1]); j += 2
            else:
                out.append(text[j]); j += 1
        return "".join(out), j + 1
    m = re.match(r"-?\d+(\.\d+)?", text[i:])
    if m:
        v = m.group(0)
        return (float(v) if "." in v else int(v)), i + m.end()
    for word, v in (("true", True), ("false", False), ("nil", None)):
        if text.startswith(word, i):
            return v, i + len(word)
    raise ValueError("can't read Lua at %d: %r" % (i, text[i:i + 30]))


def lua(v):
    if isinstance(v, dict):
        parts = []
        for k in sorted(v, key=lambda k: (isinstance(k, str), str(k))):
            key = k if isinstance(k, str) and re.match(r"^[A-Za-z_]\w*$", k) else "[%s]" % (
                '"%s"' % k.replace("\\", "\\\\") if isinstance(k, str) else k)
            parts.append("%s=%s" % (key, lua(v[k])))
        return "{" + ",".join(parts) + "}"
    if isinstance(v, (list, tuple)):
        return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return '"%s"' % v.replace("\\", "\\\\").replace('"', '\\"')
    if isinstance(v, float):
        return ("%.4f" % v).rstrip("0").rstrip(".")
    return str(v)


def table_after(text, name):
    a = text.find(name + " = ")
    if a < 0:
        return None
    return parse_lua(text, a + len(name) + 3)[0]


# ---------------------------------------------------------------------------
# pictures: 32bpp TGAs as packed ints (one per pixel)
# ---------------------------------------------------------------------------
def read_tga(path):
    with open(path, "rb") as fh:
        d = fh.read()
    w, h = struct.unpack("<HH", d[12:16])
    rle = d[2] == 10
    out = bytearray(w * h * 4)
    i, o = 18 + d[0], 0
    end = w * h * 4
    while o < end:
        if rle:
            c = d[i]; i += 1
            n = (c & 0x7f) + 1
            if c & 0x80:
                out[o:o + n * 4] = d[i:i + 4] * n; i += 4
            else:
                out[o:o + n * 4] = d[i:i + n * 4]; i += n * 4
            o += n * 4
        else:
            out[o:end] = d[i:i + end - o]; o = end
    px = array.array("I"); px.frombytes(bytes(out))
    if not (d[17] & 0x20):                          # bottom-left origin: flip to top first
        rows = [px[r * w:(r + 1) * w] for r in range(h)]
        rows.reverse()
        px = array.array("I")
        for r in rows:
            px.extend(r)
    return w, h, px


def write_tga(path, w, h, px):
    """32bpp RLE, bottom-left origin, as the converter writes."""
    out = bytearray(struct.pack("<BBBHHBHHHHBB", 0, 0, 10, 0, 0, 0, 0, 0, w, h, 32, 8))
    for r in range(h - 1, -1, -1):
        row = px[r * w:(r + 1) * w]
        x = 0
        while x < w:
            v = row[x]
            n = 1
            while x + n < w and n < 128 and row[x + n] == v:
                n += 1
            if n > 1:
                out.append(0x80 | (n - 1)); out += struct.pack("<I", v); x += n
                continue
            j = x + 1
            while j < w and j - x < 128 and not (j + 1 < w and row[j] == row[j + 1]):
                j += 1
            out.append(j - x - 1)
            out += row[x:j].tobytes()
            x = j
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(out)


def pow2(n):
    p = 1
    while p < n:
        p *= 2
    return p


# ---------------------------------------------------------------------------
# Scale2x / Scale3x: for every output pixel, which source pixel it copies
# ---------------------------------------------------------------------------
def scale_map(px, w, h, k):
    """Indices into px for a k-times picture (k = 2 or 3), row by row."""
    W = w * k
    src = array.array("I", bytes(4 * W * h * k))
    for y in range(h):
        up, dn = max(0, y - 1), min(h - 1, y + 1)
        ro, ru, rd = y * w, up * w, dn * w
        for x in range(w):
            lf, rt = max(0, x - 1), min(w - 1, x + 1)
            e = ro + x
            E = px[e]
            B, H, D, F = px[ru + x], px[rd + x], px[ro + lf], px[ro + rt]
            o = (y * k) * W + x * k
            if B == H or D == F:
                for j in range(k):
                    for i in range(k):
                        src[o + j * W + i] = e
                continue
            b, hh, d, f = ru + x, rd + x, ro + lf, ro + rt
            if k == 2:
                src[o] = d if D == B else e
                src[o + 1] = f if B == F else e
                src[o + W] = d if D == H else e
                src[o + W + 1] = f if H == F else e
                continue
            A, C, G, I = px[ru + lf], px[ru + rt], px[rd + lf], px[rd + rt]
            src[o] = d if D == B else e
            src[o + 1] = b if (D == B and E != C) or (B == F and E != A) else e
            src[o + 2] = f if B == F else e
            src[o + W] = d if (D == B and E != G) or (D == H and E != A) else e
            src[o + W + 1] = e
            src[o + W + 2] = f if (B == F and E != I) or (H == F and E != C) else e
            src[o + 2 * W] = d if D == H else e
            src[o + 2 * W + 1] = hh if (D == H and E != I) or (H == F and E != G) else e
            src[o + 2 * W + 2] = f if H == F else e
    return src


def take(px, src):
    out = array.array("I", bytes(4 * len(src)))
    for i, s in enumerate(src):
        out[i] = px[s]
    return out


def crop(px, w, x0, y0, cw, ch):
    out = array.array("I")
    for y in range(y0, y0 + ch):
        out.extend(px[y * w + x0:y * w + x0 + cw])
    return out


def pad(px, w, h, tw, th):
    out = array.array("I", bytes(4 * tw * th))
    for y in range(h):
        out[y * tw:y * tw + w] = px[y * w:(y + 1) * w]
    return out


# ---------------------------------------------------------------------------
# what the game draws: sprite sheets (frames in pages), tilesets, single pictures
# ---------------------------------------------------------------------------
class Maker:
    def __init__(self, addon):
        self.addon = addon
        self.art = os.path.join(addon, "Art")
        self.out = os.path.join(self.art, "Hi")
        self.made = 0

    def disk(self, path):
        """the Art file behind a texture path"""
        rel = path.split("TidesAloft\\Art\\", 1)[-1].replace("\\", os.sep)
        return os.path.join(self.art, rel + ".tga")

    def fresh(self, out, srcs):
        return os.path.exists(out) and all(os.path.getmtime(out) >= os.path.getmtime(s) for s in srcs)

    def sheet(self, sp, k, name):
        """A sprite (fw, fh, cols, count, pages) k times bigger, in pages that fit; its pages
        in the game's units (each texture's size divided by k)."""
        fw, fh, cols, count = sp["fw"], sp["fh"], sp["cols"], sp["count"]
        nrows = -(-count // cols)
        per = max(1, MAX_TEX // (fh * k))
        if fw * cols * k > MAX_TEX:
            return None
        srcs = [self.disk(pg["path"]) for pg in sp["pages"]]
        if not all(os.path.exists(s) for s in srcs):
            return None
        pages, outs = [], []
        for n, r0 in enumerate(range(0, nrows, per)):
            rows = min(per, nrows - r0)
            fname = "%s_x%d%s" % (name, k, "" if n == 0 else "_%d" % (n + 1))
            tw, th = pow2(fw * cols * k), pow2(rows * fh * k)
            page = {"path": TEX + "Hi\\" + fname, "tw": tw, "th": th, "row0": r0, "rows": rows}
            if any(pg.get("mask") for pg in sp["pages"]):
                page["mask"] = TEX + "Hi\\" + fname + "_m"
            pages.append(page)
            outs.append((fname, r0, rows, tw, th))
        if all(self.fresh(os.path.join(self.out, f + ".tga"), srcs) for f, *_ in outs):
            return pages
        # the whole sheet, frame rows top first, from the original pages
        W = fw * cols
        base, mask = array.array("I"), array.array("I")
        has_mask = any(pg.get("mask") for pg in sp["pages"])
        for pg in sp["pages"]:
            w, h, px = read_tga(self.disk(pg["path"]))
            base.extend(crop(px, w, 0, 0, W, pg["rows"] * fh))
            if has_mask:
                if pg.get("mask") and os.path.exists(self.disk(pg["mask"])):
                    mw, mh, mp = read_tga(self.disk(pg["mask"]))
                    mask.extend(crop(mp, mw, 0, 0, W, pg["rows"] * fh))
                else:
                    mask.extend(array.array("I", bytes(4 * W * pg["rows"] * fh)))
        H = len(base) // W
        # frame by frame, so one frame's edge never reaches into the next
        big = array.array("I", bytes(4 * W * k * H * k))
        bigm = array.array("I", bytes(4 * W * k * H * k)) if has_mask else None
        for r in range(H // fh):
            for c in range(cols):
                fr = crop(base, W, c * fw, r * fh, fw, fh)
                src = scale_map(fr, fw, fh, k)
                a = take(fr, src)
                b = take(crop(mask, W, c * fw, r * fh, fw, fh), src) if has_mask else None
                for y in range(fh * k):
                    o = (r * fh * k + y) * W * k + c * fw * k
                    big[o:o + fw * k] = a[y * fw * k:(y + 1) * fw * k]
                    if has_mask:
                        bigm[o:o + fw * k] = b[y * fw * k:(y + 1) * fw * k]
        for fname, r0, rows, tw, th in outs:
            part = crop(big, W * k, 0, r0 * fh * k, W * k, rows * fh * k)
            write_tga(os.path.join(self.out, fname + ".tga"), tw, th, pad(part, W * k, rows * fh * k, tw, th))
            if has_mask:
                partm = crop(bigm, W * k, 0, r0 * fh * k, W * k, rows * fh * k)
                write_tga(os.path.join(self.out, fname + "_m.tga"), tw, th, pad(partm, W * k, rows * fh * k, tw, th))
            self.made += 1
        return pages

    def tiles(self, ts, k, name):
        """A tileset (16 tiles of 32 across) k times bigger, in pages of whole tile rows."""
        src = self.disk(ts["path"])
        if not os.path.exists(src):
            return None
        nrows = -(-ts["count"] // 16)
        per = max(1, MAX_TEX // (32 * k))
        pages, outs = [], []
        for n, r0 in enumerate(range(0, nrows, per)):
            rows = min(per, nrows - r0)
            fname = "tiles_%s_x%d%s" % (name, k, "" if n == 0 else "_%d" % (n + 1))
            tw, th = pow2(512 * k), pow2(rows * 32 * k)
            pages.append({"path": TEX + "Hi\\" + fname, "tw": tw, "th": th, "row0": r0, "rows": rows})
            outs.append((fname, r0, rows, tw, th))
        if all(self.fresh(os.path.join(self.out, f + ".tga"), [src]) for f, *_ in outs):
            return pages
        w, h, px = read_tga(src)
        for fname, r0, rows, tw, th in outs:
            big = array.array("I", bytes(4 * 512 * k * rows * 32 * k))
            for r in range(rows):
                for c in range(16):
                    t = crop(px, w, c * 32, (r0 + r) * 32, 32, 32)
                    a = take(t, scale_map(t, 32, 32, k))
                    for y in range(32 * k):
                        o = (r * 32 * k + y) * 512 * k + c * 32 * k
                        big[o:o + 32 * k] = a[y * 32 * k:(y + 1) * 32 * k]
            write_tga(os.path.join(self.out, fname + ".tga"), tw, th, pad(big, 512 * k, rows * 32 * k, tw, th))
            self.made += 1
        return pages

    def picture(self, ent, k, name, cell=None):
        """A single texture k times bigger (cell: (w, h) of the pieces it's cut into, scaled one by one)."""
        src = self.disk(ent["path"])
        if not os.path.exists(src):
            return None
        tw, th = pow2(int(ent["tw"]) * k), pow2(int(ent["th"]) * k)
        if tw > MAX_TEX or th > MAX_TEX:
            return None
        fname = "%s_x%d" % (name, k)
        out = os.path.join(self.out, fname + ".tga")
        if not self.fresh(out, [src]):
            w, h, px = read_tga(src)
            cw, ch = cell or (w, h)
            big = array.array("I", bytes(4 * w * k * h * k))
            for y0 in range(0, h - ch + 1, ch):
                for x0 in range(0, w - cw + 1, cw):
                    t = crop(px, w, x0, y0, cw, ch)
                    a = take(t, scale_map(t, cw, ch, k))
                    for y in range(ch * k):
                        o = ((y0 * k) + y) * w * k + x0 * k
                        big[o:o + cw * k] = a[y * cw * k:(y + 1) * cw * k]
            write_tga(out, tw, th, pad(big, w * k, h * k, tw, th))
            self.made += 1
        return {"path": TEX + "Hi\\" + fname, "tw": tw, "th": th}


def safe(path):
    return re.sub(r"[^A-Za-z0-9]+", "_", path.split("\\")[-1]).strip("_").lower()


def make(addon, quiet=False):
    data = os.path.join(addon, "Data", "Assets.lua")
    if not os.path.exists(data):
        print("No Data\\Assets.lua yet: convert Warcraft II first.")
        return False
    with open(data) as fh:
        text = fh.read()
    a = text.find(BLOCK_START)
    if a >= 0:
        b = text.find(BLOCK_END, a)
        text = text[:a] + text[b + len(BLOCK_END) + 1 if b >= 0 else len(text):]
    assets = table_after(text, "TidesAloftData.assets") or {}
    secret = table_after(text, "TidesAloftData.secretArt") or {}
    mk = Maker(addon)
    hi = {}
    say = (lambda *a: None) if quiet else print
    for k in FACTORS:
        say("Making the %dx art..." % k)
        H = {"sprites": {}, "icons": {}, "tilesets": {}, "tex": {}, "secret": {}}
        for key, sp in sorted((assets.get("sprites") or {}).items()):
            pages = mk.sheet(sp, k, safe(sp["pages"][0]["path"]))
            if pages:
                H["sprites"][key] = {"pages": pages}
        for ts, sp in (assets.get("icons") or {}).items():
            pages = mk.sheet(sp, k, safe(sp["pages"][0]["path"]))
            if pages:
                H["icons"][ts] = {"pages": pages}
        for name, ts in (assets.get("tilesets") or {}).items():
            pages = mk.tiles(ts, k, name)
            if pages:
                H["tilesets"][name] = {"pages": pages}
        ui = assets.get("ui") or {}
        for key, F in (ui.get("fonts") or {}).items():
            p = mk.picture(F, k, safe(F["path"]), (F["cw"], F["ch"]))
            if p:
                H["tex"][F["path"]] = p
        for key, fr in (ui.get("frames") or {}).items():
            p = mk.picture(fr, k, safe(fr["path"]), (fr["fw"], fr["fh"]))
            if p:
                H["tex"][fr["path"]] = p
        for race, set_ in (ui.get("widgets") or {}).items():
            for key, wd in set_.items():
                p = mk.picture(wd, k, safe(wd["path"]))
                if p:
                    H["tex"][wd["path"]] = p
        for hid, ent in sorted(secret.items()):
            for part in ("sheet", "stand", "portrait"):
                sp = ent.get(part)
                if isinstance(sp, dict) and sp.get("pages"):
                    pages = mk.sheet(sp, k, safe(sp["pages"][0]["path"]))
                    if pages:
                        H["secret"].setdefault(hid, {})[part] = {"pages": pages}
        hi[k] = H
    # page sizes are the real texture sizes; the game divides by the factor
    block = "%s\nTidesAloftData.hires = %s\n%s\n" % (BLOCK_START, lua(hi), BLOCK_END)
    with open(data, "w") as f:
        f.write(text.rstrip("\n") + "\n" + block)
    say("Sharper art ready (%d new pictures). /reload in game." % mk.made)
    return True


def main():
    args = sys.argv[1:]
    addon = os.path.dirname(HERE)
    if "--addon" in args:
        addon = args[args.index("--addon") + 1]
    try:
        make(addon)
    finally:
        if os.name == "nt" and not args:
            input("\nPress Enter to close.")


if __name__ == "__main__":
    main()
