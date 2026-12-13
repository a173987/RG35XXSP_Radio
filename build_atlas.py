import sys, os
from PIL import Image, ImageDraw, ImageFont

stations = sys.argv[1]
outdir = sys.argv[2]
fontpath = sys.argv[3]

names = []
for line in open(stations, encoding='utf-8'):
    line = line.strip()
    if not line or line.startswith('#'):
        continue
    names.append(line.split('|')[0].strip())

chars = set()
for n in names:
    chars.update(n)
chars.update(chr(c) for c in range(32, 127))
chars = sorted(c for c in chars if c.strip() or c == ' ')

CELL = 48
COLS = 12
ROWS = (len(chars) + COLS - 1) // COLS
img = Image.new('RGB', (COLS*CELL, ROWS*CELL), (0,0,0))
d = ImageDraw.Draw(img)
font = ImageFont.truetype(fontpath, 36)

for i, ch in enumerate(chars):
    cx = (i % COLS) * CELL
    cy = (i // COLS) * CELL
    bbox = d.textbbox((0,0), ch, font=font)
    w = bbox[2]-bbox[0]; h = bbox[3]-bbox[1]
    d.text((cx + (CELL-w)//2 - bbox[0], cy + (CELL-h)//2 - bbox[1]), ch, font=font, fill=(255,255,255))

# save as top-down 24bpp BMP
bmp = os.path.join(outdir, 'font_atlas.bmp')
img.save(bmp)
with open(os.path.join(outdir, 'font_chars.txt'), 'w', encoding='utf-8') as f:
    for ch in chars:
        f.write(ch + '\n')
print('chars', len(chars), 'cells', COLS, 'x', ROWS, 'size', img.size, 'font', fontpath)