# Original melee-swing art for Survivors, white so the game can tint it. 1024x128, eight 128-px cells.
# Every cell is drawn pointing right (angle 0) with the hero at the cell's centre, so the game
# sizes a cell to twice the reach and rotates it toward the swing.
#   0  crescent sweep, +-70 degrees (sword, levels 1-3)
#   1  crescent sweep, +-90 degrees (sword 4-7, club)
#   2  crescent sweep, +-100 degrees (cleave)
#   3  full circle sweep (sword 8, whirling)
#   4  lance thrust: a spear-shaped streak from the centre to the right edge
#   5  shockwave ring (slams)
from PIL import Image
import math, sys
out = sys.argv[1] if len(sys.argv) > 1 else '../Media/Survivors/swing.tga'
S = 128
sheet = Image.new('RGBA', (S * 8, S), (0, 0, 0, 0))
c = S / 2 - 0.5

def crescent(cell, half):
    for y in range(S):
        for x in range(S):
            dx, dy = x - c, y - c
            r = math.hypot(dx, dy) / (S / 2)
            if r > 1 or r < 0.35:
                continue
            ang = abs(math.degrees(math.atan2(dy, dx)))
            if ang > half:
                continue
            # brightest along the outer edge (the blade's path), fading toward the hero and the arc's ends
            band = max(0.0, 1 - abs(r - 0.86) / 0.5)
            edge = 1.0 if r <= 0.97 else max(0.0, (1 - r) / 0.03)
            ends = min(1.0, (half - ang) / 18) if half < 180 else 1.0
            a = int(255 * band * edge * (0.35 + 0.65 * ends))
            sheet.putpixel((cell * S + x, y), (255, 255, 255, a))

for cell, half in ((0, 70), (1, 90), (2, 100), (3, 180)):
    crescent(cell, half)

# lance: a streak from the hero to the tip, thin at the hero, widening, then a spear point
for y in range(S):
    for x in range(S // 2, S):
        t = (x - S / 2) / (S / 2)             # 0 at the hero, 1 at the tip
        width = (0.02 + 0.10 * t / 0.8) if t < 0.8 else 0.12 * (1 - t) / 0.2
        d = abs(y - c) / S
        if d > width or width <= 0:
            continue
        core = 1 - d / width
        a = int(255 * min(1, 0.3 + core) * min(1, 0.25 + t))
        sheet.putpixel((4 * S + x, y), (255, 255, 255, a))

# shockwave: a thick bright ring with a soft inside
for y in range(S):
    for x in range(S):
        r = math.hypot(x - c, y - c) / (S / 2)
        if 0.78 <= r <= 0.98:
            a = int(255 * (1 - abs(r - 0.9) / 0.1))
        elif 0.4 <= r < 0.78:
            a = int(60 * (r - 0.4) / 0.38)
        else:
            continue
        sheet.putpixel((5 * S + x, y), (255, 255, 255, max(0, a)))
sheet.save(out)
# one file per cell as well: a rotated texture must be a whole file on some clients
import os
for k in range(6):
    sheet.crop((k * S, 0, (k + 1) * S, S)).save(os.path.join(os.path.dirname(out) or '.', 'swing%d.tga' % k))
