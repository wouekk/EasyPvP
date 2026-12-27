# Makes Media/emblem.tga, the logo inside EasyPvP's windows: EasyPvP's own logo
# (Logo_2048.png), cut like Icon.tga and round like Minimap.tga, at 128 pixels.
# Icon.tga and Minimap.tga are the original files; nothing here redraws them.
# Usage: make_logo.py path/to/Logo_2048.png path/to/EasyPvP/Media
import sys
from PIL import Image, ImageDraw
im = Image.open(sys.argv[1]).convert('RGBA').crop((432, 450, 1616, 1634)).resize((512, 512), Image.LANCZOS)
mask = Image.new('L', (512, 512), 0)
ImageDraw.Draw(mask).ellipse((2, 2, 509, 509), fill=255)
im.putalpha(mask)
im.resize((128, 128), Image.LANCZOS).save(f'{sys.argv[2]}/emblem.tga')
