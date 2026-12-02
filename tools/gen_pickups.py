# Original pickup art for Survivors (gold pile, experience orbs). Pixel art at 24x24, drawn by code.
from PIL import Image, ImageDraw
import math, random
random.seed(3)
S = 24

def coin(img, cx, cy, rx=3.6, ry=2.0):
    d = ImageDraw.Draw(img)
    # rim (dark) then face (gold) then highlight, top-left lit like WC2
    d.ellipse((cx - rx, cy - ry + 1, cx + rx, cy + ry + 1), fill=(92, 56, 8, 255))      # edge/thickness
    d.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=(212, 160, 32, 255), outline=(120, 76, 12, 255))
    d.ellipse((cx - rx + 1.2, cy - ry + 0.6, cx + rx - 1.6, cy + ry - 0.8), fill=(248, 208, 64, 255))
    d.point((cx - 1, cy - 1), fill=(255, 252, 200, 255))

def gold_pile():
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse((3, 15, 21, 21), fill=(0, 0, 0, 90))                     # soft ground shadow
    spots = [(7, 16), (12, 17), (17, 16), (9, 13.5), (15, 13.5), (12, 11), (6, 18.5), (18, 18.5), (12, 14.5)]
    for x, y in spots: coin(im, x, y)
    for x, y in [(11, 9), (16, 11)]:                                      # a couple of sparkles
        d.point((x, y), fill=(255, 255, 255, 255))
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): d.point((x + dx, y + dy), fill=(255, 240, 160, 200))
    return im

def orb(core, glow, size):
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    c = S / 2 - 0.5
    for y in range(S):
        for x in range(S):
            dx, dy = x - c, y - c
            r = math.hypot(dx, dy)
            if r < size:  # solid sphere, lit from top-left
                l = max(0, (-dx - dy) / (size * 1.6) + 0.55 - r / size * 0.35)
                col = tuple(int(min(255, glow[i] * 0.35 + core[i] * l + 40 * l * l)) for i in range(3))
                if r > size - 1: col = tuple(int(v * 0.55) for v in col)
                im.putpixel((x, y), col + (255,))
            elif r < size + 4:  # halo
                a = int(110 * (1 - (r - size) / 4) ** 2)
                im.putpixel((x, y), glow + (a,))
    hx, hy = int(c - size * 0.4), int(c - size * 0.45)
    im.putpixel((hx, hy), (255, 255, 255, 255)); im.putpixel((hx + 1, hy), (230, 240, 255, 230))
    return im

def magnet():
    # a red horseshoe magnet with silver tips, lit from the top-left, with a soft golden glow
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    c = S / 2 - 0.5
    for y in range(S):
        for x in range(S):
            r = math.hypot(x - c, y - c)
            if 9 < r < 12.5:
                im.putpixel((x, y), (255, 220, 90, int(70 * (1 - (r - 9) / 3.5))))
    cx, cy, R1, R2 = 11.5, 10.5, 7.5, 3.5
    for y in range(S):
        for x in range(S):
            dx, dy = x - cx, y - cy
            r = math.hypot(dx, dy)
            arm = (R2 <= abs(dx) <= R1) and cy <= y <= cy + 8   # the two legs
            bow = R2 <= r <= R1 and y <= cy                     # the curve on top
            if arm or bow:
                tip = arm and y >= cy + 5
                lit = 0.55 + 0.45 * max(0, (-dx - dy) / 12) if not tip else 0.8
                if tip:
                    col = (int(200 * lit), int(205 * lit), int(215 * lit))
                else:
                    col = (int(230 * lit), int(40 * lit), int(30 * lit))
                edge = (abs(r - R1) < 0.8 and bow) or (abs(r - R2) < 0.8 and bow) or (arm and (abs(abs(dx) - R1) < 0.8 or abs(abs(dx) - R2) < 0.8)) or y >= cy + 8
                if edge: col = tuple(v // 2 for v in col)
                im.putpixel((x, y), col + (255,))
    im.putpixel((7, 8), (255, 200, 190, 255)); im.putpixel((8, 7), (255, 200, 190, 255))
    return im

def chest():
    # a small wooden treasure chest with iron bands and a gold lock, lit from the top-left
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse((2, 17, 22, 23), fill=(0, 0, 0, 90))                                  # shadow
    d.rectangle((3, 10, 20, 20), fill=(110, 62, 24, 255), outline=(48, 26, 8, 255))  # body
    d.pieslice((3, 3, 20, 17), 180, 360, fill=(140, 82, 32, 255), outline=(48, 26, 8, 255))  # lid
    d.line((4, 7, 9, 5), fill=(190, 130, 70, 255))                                  # lid highlight
    for x in (6, 16):                                                                 # iron bands
        d.line((x, 4, x, 20), fill=(70, 70, 78, 255)); d.line((x + 1, 4, x + 1, 20), fill=(120, 120, 130, 255))
    d.line((3, 10, 20, 10), fill=(48, 26, 8, 255))
    d.rectangle((10, 9, 13, 13), fill=(240, 200, 60, 255), outline=(120, 80, 10, 255))  # lock
    d.point((11, 10), fill=(255, 250, 200, 255))
    for x, y in ((2, 2), (20, 4)):                                                   # glints
        d.point((x, y), fill=(255, 240, 160, 255))
    return im

pieces = [gold_pile(),
          orb((120, 190, 255), (60, 120, 255), 3.6),     # small XP: blue
          orb((140, 255, 150), (40, 200, 70), 4.4),      # medium: green
          orb((230, 150, 255), (170, 60, 255), 5.4),     # large: purple
          magnet(),                                     # the magnet (rare): pulls in everything
          chest()]                                      # an elite's chest: an item
sheet = Image.new('RGBA', (256, 32), (0, 0, 0, 0))     # power-of-two texture, 8 cells of 32 (5 used)
for i, p in enumerate(pieces): sheet.paste(p, (i * 32 + 4, 4), p)
sheet.save('../Media/Survivors/pickups.tga')

