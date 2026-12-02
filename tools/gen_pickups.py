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

pieces = [gold_pile(),
          orb((120, 190, 255), (60, 120, 255), 3.6),     # small XP: blue
          orb((140, 255, 150), (40, 200, 70), 4.4),      # medium: green
          orb((230, 150, 255), (170, 60, 255), 5.4)]     # large: purple
sheet = Image.new('RGBA', (128, 32), (0, 0, 0, 0))     # power-of-two texture, 4 cells of 32
for i, p in enumerate(pieces): sheet.paste(p, (i * 32 + 4, 4), p)
sheet.save('../Media/Survivors/pickups.tga')

