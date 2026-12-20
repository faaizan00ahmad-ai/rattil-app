# Draws the Rattil icon, adaptive-icon foreground and splash mark.
# python3 tool/make_icons.py assets/branding, then:
#   dart run flutter_launcher_icons && dart run flutter_native_splash:create
import sys
from PIL import Image, ImageDraw
out = sys.argv[1]
EMERALD, GOLD, CREAM = (14, 90, 71, 255), (212, 166, 42, 255), (250, 246, 236, 255)

def mark(size, scale=1.0):
    """Open book with a crescent above, centred, on a transparent canvas."""
    S = 4  # supersample
    W = size * S
    img = Image.new('RGBA', (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = W / 2
    cy0 = c + 6.5 * W * scale / 100  # optical centre
    u = W * scale / 100  # 1 unit = 1% of the drawn area
    # pages
    y_top, y_bot, spine_dip = cy0 - 8*u, cy0 + 24*u, 4*u
    left = [(c - 2*u, y_top + spine_dip), (c - 34*u, y_top - 4*u), (c - 34*u, y_bot - 6*u), (c - 2*u, y_bot)]
    right = [(c + 2*u, y_top + spine_dip), (c + 34*u, y_top - 4*u), (c + 34*u, y_bot - 6*u), (c + 2*u, y_bot)]
    d.polygon(left, fill=GOLD)
    d.polygon(right, fill=GOLD)
    # page lines
    for i in range(1, 4):
        t = i / 4.2
        for sgn in (-1, 1):
            x0, x1 = c + sgn*7*u, c + sgn*29*u
            y0 = y_top + spine_dip + t*(y_bot - y_top - spine_dip) - 1*u
            y1 = y_top - 4*u + t*(y_bot - 6*u - (y_top - 4*u)) + 1*u
            d.line([(x0, y0), (x1, y1)], fill=EMERALD if scale else CREAM, width=int(2.2*u))
    # crescent
    r = 11*u; cx, cy = c, cy0 - 26*u
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=GOLD)
    r2 = 9.5*u; ox = 5*u
    d.ellipse([cx - r2 + ox, cy - r2 - 2*u, cx + r2 + ox, cy + r2 - 2*u], fill=(0, 0, 0, 0))
    return img.resize((size, size), Image.LANCZOS)

def full_icon(size):
    bg = Image.new('RGBA', (size, size), EMERALD)
    bg.alpha_composite(mark(size, 0.85))
    return bg

full_icon(1024).save(f'{out}/icon.png')
mark(1024, 0.55).save(f'{out}/icon_foreground.png')   # adaptive icon: keep inside the safe zone
mark(768, 0.9).save(f'{out}/splash.png')
print('ok')
