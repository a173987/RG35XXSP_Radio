import sys, struct, os

out, idx, total, freq, name, app = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5], sys.argv[6]
W, H = 640, 480
BG = (0, 0, 0)             # pure black
FG = (236, 236, 236)       # soft white for the station name
ACC = (248, 180, 138)      # #8AB4F8 soft blue  (BGR order)
DIM = (130, 110, 90)       # #5A6E82 muted slate (BGR order)
BAROFF = (70, 52, 40)      # #283446 very dark blue for empty blocks
HINT = (150, 128, 106)     # #6A8096 for the hint line

FONT = {
 '0': ["###","# #","# #","# #","###"], '1': [" # ","## "," # "," # ","###"],
 '2': ["###","  #","###","#  ","###"], '3': ["###","  #","###","  #","###"],
 '4': ["# #","# #","###","  #","  #"], '5': ["###","#  ","###","  #","###"],
 '6': ["###","#  ","###","# #","###"], '7': ["###","  #","  #","  #","  #"],
 '8': ["###","# #","###","# #","###"], '9': ["###","# #","###","  #","###"],
 'F': ["###","#  ","## ","#  ","#  "], 'M': ["# #","###","###","# #","# #"],
 'L': ["#  ","#  ","#  ","#  ","###"], 'P': ["## ","# #","## ","#  ","#  "],
 'R': ["## ","# #","## ","# #","# #"], 'E': ["###","#  ","## ","#  ","###"],
 'V': ["# #","# #","# #","# #"," # "], 'X': ["# #","# #"," # ","# #","# #"],
 'T': ["###"," # "," # "," # "," # "], 'N': ["# #","###","###","# #","# #"],
 '.': ["   ","   ","   ","   "," # "], '/': ["  #","  #"," # ","#  ","#  "],
 '-': ["   ","   ","###","   ","   "], ' ': ["   ","   ","   ","   ","   "],
}

buf = bytearray(bytes(BG) * (W * H))

def put(px, py, color):
    if 0 <= px < W and 0 <= py < H:
        o = (py * W + px) * 3
        buf[o:o+3] = bytes(color)

def text_w(s, scale):
    return len(s) * 4 * scale - scale

def draw_text(s, x, y, scale, color):
    cx = x
    for ch in s:
        g = FONT.get(ch)
        if g:
            for ry, rowbits in enumerate(g):
                for rx, c in enumerate(rowbits):
                    if c == '#':
                        for dy in range(scale):
                            for dx in range(scale):
                                put(cx + rx*scale + dx, y + ry*scale + dy, color)
        cx += 4 * scale

# ---- atlas (pre-rendered CJK glyphs) ----
def load_atlas(path):
    d = open(path, 'rb').read()
    off = struct.unpack_from('<I', d, 10)[0]
    w, h = struct.unpack_from('<ii', d, 18)
    bpp = struct.unpack_from('<H', d, 28)[0]
    if bpp != 24:
        return None
    stride = ((w * 3 + 3) // 4) * 4
    return d, off, w, abs(h), stride, (h > 0)

atlas = None
chars = []
ap = os.path.join(app, 'font_atlas.bmp')
cp = os.path.join(app, 'font_chars.txt')
if os.path.exists(ap) and os.path.exists(cp):
    try:
        atlas = load_atlas(ap)
        chars = [c for c in open(cp, encoding='utf-8').read().split('\n')]
        if chars and chars[-1] == '':
            chars.pop()
    except Exception:
        atlas = None

IDS = {c: i for i, c in enumerate(chars)}
CELL, COLS = 48, 12

def draw_atlas(s, y, color):
    if atlas is None:
        return False
    d, off, aw, ah, stride, bottomup = atlas
    cw = len(s) * CELL
    x0 = (W - cw) // 2
    for k, ch in enumerate(s):
        i = IDS.get(ch)
        if i is None:
            continue
        sx = (i % COLS) * CELL
        sy = (i // COLS) * CELL
        for dy in range(CELL):
            ay = sy + dy
            if bottomup:
                row = (ah - 1 - ay) * stride
            else:
                row = ay * stride
            if row < 0 or row + stride > len(d):
                continue
            for dx in range(CELL):
                ax = sx + dx
                o = off + row + ax * 3
                b, g, r = d[o], d[o+1], d[o+2]
                if b + g + r > 90:
                    put(x0 + k*CELL + dx, y + dy, color)
    return True

# ---- compose ----
s2 = "%d/%d" % (idx + 1, total)
draw_text(s2, (W - text_w(s2, 4)) // 2, 50, 4, ACC)

shown = draw_atlas(name, 130, FG)
if not shown:
    draw_text(freq.upper(), (W - text_w(freq.upper(), 6)) // 2, 150, 6, FG)
else:
    draw_text(freq.upper(), (W - text_w(freq.upper(), 6)) // 2, 250, 6, ACC)

blk, gap = 6, 2
n = min(total, 74)
x0 = (W - (n * (blk + gap))) // 2
y0 = 350
for i in range(n):
    x = x0 + i * (blk + gap)
    col = ACC if i <= idx else BAROFF
    for y in range(y0, y0 + 30):
        o = (y * W + x) * 3
        buf[o:o+blk*3] = bytes(col) * blk

s3 = "L1 PREV   R1 NEXT"
draw_text(s3, (W - text_w(s3, 2)) // 2, 430, 2, HINT)

pad = b'\x00' * ((4 - (W * 3) % 4) % 4)
rows = bytearray()
for y in range(H):
    rows += buf[y*W*3:(y+1)*W*3] + pad
hdr = struct.pack('<2sIHHI', b'BM', 14+40+len(rows), 0, 0, 54)
info = struct.pack('<IiiHHIIiiII', 40, W, -H, 1, 24, 0, len(rows), 2835, 2835, 0, 0)
with open(out, 'wb') as f:
    f.write(hdr + info + rows)
