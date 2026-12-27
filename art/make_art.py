# Makes the shared window textures in EasyPvP/Media. Needs pillow, numpy and cairosvg.
# Shapes are drawn here; the small glyphs are Lucide icons (ISC).
# The logo and icons are EasyPvP's own and are not made here (see make_logo.py).
import io, os, sys
import cairosvg, numpy as np
from PIL import Image, ImageDraw
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1]
SS = 8

def save(alpha, name):                       # white picture, tinted in game
    im = Image.new('RGBA', alpha.size, (255, 255, 255, 0)); im.putalpha(alpha)
    im.save(f'{OUT}/{name}.tga')

def draw(w, h, fn):
    m = Image.new('L', (w * SS, h * SS), 0); fn(ImageDraw.Draw(m), SS)
    return m.resize((w, h), Image.LANCZOS)

# two texels are one unit on screen; corners are cut at 16 texels
R = 12
save(draw(64, 64, lambda d, s: d.rounded_rectangle((0, 0, 64*s-1, 64*s-1), R*s, fill=255)), 'round')
save(draw(64, 64, lambda d, s: (d.rounded_rectangle((0, 0, 64*s-1, 64*s-1), R*s, fill=255),
     d.rounded_rectangle((2*s, 2*s, 62*s-1, 62*s-1), (R-2)*s, fill=0))), 'edge')
save(draw(64, 32, lambda d, s: d.rounded_rectangle((0, 0, 64*s-1, 32*s-1), 16*s, fill=255)), 'pill')
save(draw(32, 32, lambda d, s: d.ellipse((0, 0, 32*s-1, 32*s-1), fill=255)), 'circle')

y, x = np.mgrid[0:64, 0:64].astype(float)     # soft shadow, nine pieces
dx = np.maximum(np.abs(x - 31.5) - 2, 0) / 29.5; dy = np.maximum(np.abs(y - 31.5) - 2, 0) / 29.5
k = np.clip(1 - np.hypot(dx, dy), 0, 1)
save(Image.fromarray((255 * k * k * (3 - 2 * k)).astype('uint8')), 'shadow')
y, x = np.mgrid[0:64, 0:256].astype(float)    # light that lies on the header line
k = np.clip(1 - np.hypot((x - 127.5) / 127.5, (y - 63) / 63), 0, 1)
save(Image.fromarray((255 * k ** 2).astype('uint8')), 'glow')

rng = np.random.default_rng(7)                # brushed metal, tiles both ways
n = rng.normal(0, 1, (256, 256)); f = np.fft.fft2(n)
fy, fx = np.meshgrid(np.fft.fftfreq(256), np.fft.fftfreq(256), indexing='ij')
g = np.real(np.fft.ifft2(f * np.exp(-(fx / .02) ** 2 - (fy / .16) ** 2))); g /= g.std()
c = np.real(np.fft.ifft2(f * np.exp(-(fx / .012) ** 2 - (fy / .012) ** 2))); c /= c.std()
save(Image.fromarray(np.clip(80 + 30 * g + 12 * c, 0, 255).astype('uint8')), 'grain')

def corner(d, s):                             # stepped corner with a rivet, top left
    L = 60
    d.rectangle((0, 0, L*s, 3*s-1), fill=255); d.rectangle((0, 0, 3*s-1, L*s), fill=255)
    d.line([(8*s, 40*s), (8*s, 20*s), (20*s, 8*s), (40*s, 8*s)], fill=170, width=2*s)
    p = 10; d.polygon([(p*s, (p-5)*s), ((p+5)*s, p*s), (p*s, (p+5)*s), ((p-5)*s, p*s)], fill=255)
a = np.asarray(draw(64, 64, corner)).astype(float); y, x = np.mgrid[0:64, 0:64]
save(Image.fromarray((a * np.clip(1.25 - np.maximum(x, y) / 50, 0, 1)).astype('uint8')), 'corner')

def glyph(name, px, width=2):
    svg = open(f'{HERE}/svg/{name}.svg').read().replace('currentColor', '#fff').replace('stroke-width="2"', f'stroke-width="{width}"')
    return Image.open(io.BytesIO(cairosvg.svg2png(svg.encode(), output_width=px * 4, output_height=px * 4))).split()[3].resize((px, px), Image.LANCZOS)

ICONS = ['swords', 'skull', 'trophy', 'info', 'crosshair', 'settings', 'x', 'check',
         'chevrons-up-down', 'flame', 'users', 'list', 'eye', 'scale', 'shield-alert', 'palette',
         'lock', 'lock-open', 'search', 'scroll-text', 'history', 'chart-column', 'plus', 'chevron-down',
         'chevron-up', 'inbox', 'clock', 'map-pin']
sheet = Image.new('L', (256, 256), 0)
for i, n in enumerate(ICONS): sheet.paste(glyph(n, 28), (i % 8 * 32 + 2, i // 8 * 32 + 2))
save(sheet, 'icons')
