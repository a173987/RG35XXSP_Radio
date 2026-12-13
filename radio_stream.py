#!/usr/bin/env python3
# radio_stream.py <app_dir> <idx> <total> <name> <freq>
# Streams the radio card to stdout as raw bgr24 frames so ffplay keeps one
# window open. Long station names scroll from right to left (marquee).
import sys, os, struct, time

APP, idx, total, name, freq = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5]
W, H = 640, 480

BG = (0, 0, 0)
FG = (236, 236, 236)
ACC = (248, 180, 138)
BAROFF = (70, 52, 40)
HINT = (150, 128, 106)

FONT = {
 '0': ["###","# #","# #","# #","###"], '1': [" # ","## "," # "," # ","###"],
 '2': ["###","  #","###","#  ","###"], '3': ["###","  #","###","  #","###"],
 '4': ["# #","# #","###","  #","  #"], '5': ["###","#  ","###","  #","###"],
 '6': ["###","#  ","###","# #","###"], '7': ["###","  #","  #","  #","  #"],
 '8': ["###","# #","###","# #","###"], '9': ["###","# #","###","  #","###"],
 'F': ["###","#  ","## ","#  ","#  "], 'M': ["# #","###","###","# #","# #"],
 '.': ["   ","   ","   ","   "," # "], '/': ["  #","  #"," # ","#  ","#  "],
 '-': ["   ","   ","###","   ","   "], ' ': ["   ","   ","   ","   ","   "],
}

TARGET = bytearray(bytes(BG) * (W * H))

def put(x, y, color):
    if 0 <= x < W and 0 <= y < H:
        o = (y * W + x) * 3
        TARGET[o:o+3] = bytes(color)

def text_w(s, scale):
    return len(s) * 4 * scale - scale

def draw_text(s, x, y, scale, color):
    cx = x
    for ch in s:
        g = FONT.get(ch)
        if g:
            for ry, row in enumerate(g):
                for rx, c in enumerate(row):
                    if c == '#':
                        for dy in range(scale):
                            for dx in range(scale):
                                put(cx + rx*scale + dx, y + ry*scale + dy, color)
        cx += 4 * scale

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
ap = os.path.join(APP, 'font_atlas.bmp')
cp = os.path.join(APP, 'font_chars.txt')
try:
    atlas = load_atlas(ap)
    chars = open(cp, encoding='utf-8').read().split('\n')
    if chars and chars[-1] == '':
        chars.pop()
except Exception:
    atlas = None

IDS = {c: i for i, c in enumerate(chars)}
CELL, COLS = 48, 12

def _cw(ch, scale):
    return int((CELL / 2.0 if ord(ch) < 128 else CELL) * scale)

def draw_atlas(s, y, color, scale=1.0, x=None):
    if atlas is None:
        return False
    d, off, aw, ah, stride, bottomup = atlas
    step = 2 if scale < 0.75 else 1
    cx = x if x is not None else (W - sum(_cw(c, scale) for c in s)) // 2
    for ch in s:
        i = IDS.get(ch)
        if i is not None:
            sx = (i % COLS) * CELL
            sy = (i // COLS) * CELL
            xs = 2 if ord(ch) < 128 else 1
            for dy in range(0, CELL, step):
                ay = sy + dy
                row = (ah - 1 - ay) * stride if bottomup else ay * stride
                if row < 0 or row + stride > len(d):
                    continue
                for dx in range(0, CELL, step * xs):
                    o = off + row + (sx + dx) * 3
                    b, g, r = d[o], d[o+1], d[o+2]
                    if b + g + r > 90:
                        put(cx + dx // (step * xs), y + dy // step, color)
        cx += _cw(ch, scale)
    return True

# static parts are drawn once into base
base = bytearray(bytes(BG) * (W * H))
TARGET = base

s2 = "%d/%d" % (idx + 1, total)
draw_text(s2, (W - text_w(s2, 4)) // 2, 56, 4, ACC)

draw_text(freq.upper(), (W - text_w(freq.upper(), 6)) // 2, 250, 6, ACC)

blk, gap = 6, 2
n = min(total, 74)
x0 = (W - (n * (blk + gap))) // 2
y0 = 348
for i in range(n):
    x = x0 + i * (blk + gap)
    col = ACC if i <= idx else BAROFF
    for y in range(y0, y0 + 30):
        o = (y * W + x) * 3
        TARGET[o:o+blk*3] = bytes(col) * blk

groups = ["L1 \u4e0a\u4e00\u4e2a", "R1 \u4e0b\u4e00\u4e2a", "SELECT \u6682\u505c", "START \u9000\u51fa"]
MARGIN = 18
ws = [sum(_cw(c, 0.5) for c in g) for g in groups]
gap2 = (W - 2 * MARGIN - sum(ws)) / float(len(groups) - 1)
gx = MARGIN
for g, gw in zip(groups, ws):
    draw_atlas(g, 432, HINT, 0.5, int(gx))
    gx += gw + gap2



title_w = sum(_cw(c, 1.0) for c in name)
MARQ_MAX = W - 40
GAP = 64

out = sys.stdout.buffer
offset = 0
while True:
    frame = bytearray(base)
    TARGET = frame          # the title is drawn straight into the frame
    if atlas is not None:
        if title_w <= MARQ_MAX:
            # fits: keep it centred
            draw_atlas(name, 132, FG, 1.0)
        else:
            # marquee: draw the title twice so it wraps seamlessly
            span = title_w + GAP
            off = offset % span
            draw_atlas(name, 132, FG, 1.0, -off)
            draw_atlas(name, 132, FG, 1.0, -off + span)
            offset += 3
    try:
        out.write(frame)
        out.flush()
    except Exception:
        break
    time.sleep(0.12)
