import sys, os
from PIL import Image, ImageDraw, ImageFont
stations, outdir, fontpath = sys.argv[1], sys.argv[2], sys.argv[3]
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
# extra characters needed by the on-screen hints
chars.update('暂停继续退出音量加减静音切台上下左右选择开始返回←→一个下一个上一个')
chars = sorted(c for c in chars if c.strip() or c == ' ')
CELL, COLS = 48, 12
ROWS = (len(chars) + COLS - 1) // COLS
img = Image.new('RGB', (COLS*CELL, ROWS*CELL), (0,0,0))
d = ImageDraw.Draw(img)
font = ImageFont.truetype(fontpath, 36)
for i, ch in enumerate(chars):
    cx, cy = (i % COLS) * CELL, (i // COLS) * CELL
    bb = d.textbbox((0,0), ch, font=font)
    w, h = bb[2]-bb[0], bb[3]-bb[1]
    d.text((cx + (CELL-w)//2 - bb[0], cy + (CELL-h)//2 - bb[1]), ch, font=font, fill=(255,255,255))
img.save(os.path.join(outdir, 'font_atlas.bmp'))
open(os.path.join(outdir, 'font_chars.txt'), 'w', encoding='utf-8').write('\n'.join(chars))
print('chars', len(chars), 'grid', COLS, 'x', ROWS, 'size', img.size)