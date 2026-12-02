# Original warning-circle art for Survivors: cell 0 an outlined ring, cell 1 a soft filled disc.
# Both white so the game can tint them (red for danger). 128x64, two 64-px cells.
from PIL import Image
import math, sys
out = sys.argv[1] if len(sys.argv) > 1 else '../Media/Survivors/telegraph.tga'
S = 64
sheet = Image.new('RGBA', (128, 64), (0, 0, 0, 0))
c = S / 2 - 0.5
for y in range(S):
    for x in range(S):
        r = math.hypot(x - c, y - c) / (S / 2)
        # ring: a bright rim with a faint inner fade, and short notches every 30 degrees
        if 0.86 <= r <= 0.98:
            a = 255 if r <= 0.95 else int(255 * (0.98 - r) / 0.03)
            sheet.putpixel((x, y), (255, 255, 255, a))
        elif 0.6 <= r < 0.86:
            sheet.putpixel((x, y), (255, 255, 255, int(70 * (r - 0.6) / 0.26)))
        # disc: solid in the middle, soft edge
        if r < 1:
            a = 200 if r < 0.85 else int(200 * (1 - r) / 0.15)
            sheet.putpixel((64 + x, y), (255, 255, 255, a))
sheet.save(out)
