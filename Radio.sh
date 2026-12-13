#!/bin/bash
# Radio v1.1 - internet radio player for H700 handhelds (EmuELEC / Anbernic ports)
# ASCII only.
#
# This file was rewritten after an editing accident spliced a function into
# another one. Keep it whole, do not patch it with regexes.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
APP="$SHDIR/radio"
VERSION="1.1"
LOG="$APP/radio.log"
CONF="$APP/radio.conf"
STATIONS="$APP/stations.txt"
QUEUE="$APP/keys.queue"

mkdir -p "$APP" 2>/dev/null
export PATH="$APP/bin:$PATH"

# ---- single instance: kill leftover copies from earlier runs ----
# several instances share the same keys.queue, so one press would advance
# the station once per instance (this is what made the index jump by 1..4).
# kill only processes whose command line is a shell running this very script
# (a plain "pgrep -f Radio.sh" also matched the frontend's parent shell)
for d in /proc/[0-9]*; do
  pid=${d#/proc/}
  [ "$pid" = "$$" ] && continue
  cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
  case "$cmd" in
    /bin/sh\ "$SHDIR/Radio.sh"*|/bin/bash\ "$SHDIR/Radio.sh"*|sh\ "$SHDIR/Radio.sh"*|bash\ "$SHDIR/Radio.sh"*)
      echo "killing stale instance pid=$pid cmd=$cmd"
      kill -9 "$pid" 2>/dev/null
      ;;
  esac
done

LOCK="$APP/radio.pid"
if [ -f "$LOCK" ]; then
  OLD=$(cat "$LOCK" 2>/dev/null)
  case "$OLD" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$OLD" != "$$" ] && kill -0 "$OLD" 2>/dev/null; then
        echo "killing previous instance pid=$OLD"
        kill -9 "$OLD" 2>/dev/null
        sleep 0.5
      fi
      ;;
  esac
fi
echo $$ > "$LOCK" 2>/dev/null
: > "$LOG"
exec >> "$LOG" 2>&1

say() { echo "[$(date '+%H:%M:%S')] $*"; echo "$*" > /dev/tty0 2>/dev/null; }
clear_screen() { printf '\033c' > /dev/tty0 2>/dev/null; }

export HOME="${HOME:-/root}"

ALSA_DEV=""
START=0
START_VOL=60
MAX_MIN=0
[ -f "$CONF" ] && . "$CONF"
AOPT=()
[ -n "$ALSA_DEV" ] && AOPT=(-D "$ALSA_DEV")

# ---------------- engine ----------------
ENGINE="none"
detect_engine() {
  if command -v mpv >/dev/null 2>&1; then ENGINE="mpv"; return; fi
  if command -v ffplay >/dev/null 2>&1; then ENGINE="ffplay"; return; fi
  if command -v ffmpeg >/dev/null 2>&1 && command -v aplay >/dev/null 2>&1; then ENGINE="ffmpeg_aplay"; return; fi
  ENGINE="none"
}

# ---------------- volume (the system does not handle the keys while a port runs) ----------------
VOLCTL=""
detect_volume() {
  if ! command -v amixer >/dev/null 2>&1; then
    echo "amixer: MISSING, volume keys will not work"
    return
  fi
  echo "--- amixer scontrols ---"
  amixer scontrols 2>&1 | head -30
  echo "--- card list ---"
  aplay -l 2>&1 | head -10
  for c in "lineout volume" "digital volume" SPK LINEOUT Master Playback PCM DAC Speaker SoftMaster; do
    if amixer scontrols 2>/dev/null | grep -q "'$c'"; then
      VOLCTL="$c"
      break
    fi
  done
  echo "volume control: [$VOLCTL]"
  [ -n "$VOLCTL" ] && amixer sget "$VOLCTL" 2>/dev/null | tail -2
}

vol_step() {
  local dir="$1"
  [ -n "$VOLCTL" ] || return 1
  amixer -q sset "$VOLCTL" "10%$dir" >/dev/null 2>&1
  say "VOL $dir"
}

vol_mute() {
  [ -n "$VOLCTL" ] || return 1
  amixer -q sset "$VOLCTL" toggle >/dev/null 2>&1
  say "VOL mute"
}

# ---------------- stations ----------------
NAMES=()
URLS=()
FREQS=()
load_stations() {
  NAMES=()
  URLS=()
  FREQS=()
  [ -f "$STATIONS" ] || return
  local n=0 name url freq hz
  while IFS='|' read -r name url freq; do
    case "$name" in ''|\#*) continue ;; esac
    url="$(echo "$url" | tr -d '\r' | sed 's/^ *//;s/ *$//')"
    name="$(echo "$name" | sed 's/^ *//;s/ *$//')"
    freq="$(echo "$freq" | tr -d '\r' | sed 's/^ *//;s/ *$//')"
    [ -z "$url" ] && continue
    if [ -z "$freq" ]; then
      hz=$(awk "BEGIN{printf \"%.1f\", 87.6 + ($n % 40) * 0.5}" 2>/dev/null)
      freq="FM $hz"
    fi
    NAMES+=("$name")
    URLS+=("$url")
    FREQS+=("$freq")
    n=$((n + 1))
  done < "$STATIONS"
}

# ---------------- playback ----------------
stop_play() {
  pkill -9 ffmpeg 2>/dev/null
  pkill -9 ffplay 2>/dev/null
  pkill -9 mpv 2>/dev/null
  pkill -9 aplay 2>/dev/null
  sleep 0.3
}

# ---------------- on-screen card (ffplay + a generated bmp) ----------------
UI_FONT=""
find_font() {
  local f
  for f in /usr/share/fonts/truetype/*/*.ttf /usr/share/fonts/*/*.ttf /usr/share/fonts/*.ttf \
           /usr/local/share/fonts/*.ttf /usr/share/fonts/opentype/*/*.otf; do
    [ -f "$f" ] || continue
    case "$f" in
      *[Ww]en[Qq]uan*|*[Nn]oto*CJK*|*[Dd]roid*|*[Hh]an*|*[Ss]ans*CJK*)
        UI_FONT="$f"; return ;;
    esac
  done
  for f in /usr/share/fonts/truetype/*/*.ttf /usr/share/fonts/*/*.ttf /usr/share/fonts/*.ttf; do
    [ -f "$f" ] && { UI_FONT="$f"; return; }
  done
}

ui_card() {
  local idx="$1" total="$2" name="$3" freq="$4"
  local bmp="$APP/ui.bmp"
  echo "$idx" > "$APP/ui.idx" 2>/dev/null
  printf '%s' "$name" > "$APP/ui_title.txt"
  printf '%s' "$freq" > "$APP/ui_freq.txt"
  printf '%s' "L1  PREV        R1  NEXT" > "$APP/ui_hint.txt"
  rm -f "$bmp"
  # this ffmpeg is built without lavfi/drawtext, so the card is always drawn
  # by the python renderer below (atlas blitting, no font engine needed)
  if [ ! -s "$bmp" ] && command -v python3 >/dev/null 2>&1; then
    python3 - "$bmp" "$idx" "$total" "$freq" "$name" "$APP" <<'PYEOF'
import sys, struct, os

out, idx, total, freq, name, app = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5], sys.argv[6]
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

buf = bytearray(bytes(BG) * (W * H))

def put(x, y, color):
    if 0 <= x < W and 0 <= y < H:
        o = (y * W + x) * 3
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

# ---- compose ----
s2 = "%d/%d" % (idx + 1, total)
draw_text(s2, (W - text_w(s2, 4)) // 2, 56, 4, ACC)

shown = draw_atlas(name, 132, FG)
if not shown:
    draw_text(freq.upper(), (W - text_w(freq.upper(), 6)) // 2, 160, 6, FG)
else:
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
        buf[o:o+blk*3] = bytes(col) * blk

groups = ["L1 \u4e0a\u4e00\u4e2a", "R1 \u4e0b\u4e00\u4e2a", "SELECT \u6682\u505c", "START \u9000\u51fa"]
MARGIN = 18
ws = [sum(_cw(c, 0.5) for c in g) for g in groups]
gap2 = (W - 2 * MARGIN - sum(ws)) / float(len(groups) - 1)
gx = MARGIN
for g, gw in zip(groups, ws):
    draw_atlas(g, 432, HINT, 0.5, int(gx))
    gx += gw + gap2

pad = b'\x00' * ((4 - (W * 3) % 4) % 4)
rows = bytearray()
for y in range(H):
    rows += buf[y*W*3:(y+1)*W*3] + pad
hdr = struct.pack('<2sIHHI', b'BM', 14+40+len(rows), 0, 0, 54)
info = struct.pack('<IiiHHIIiiII', 40, W, -H, 1, 24, 0, len(rows), 2835, 2835, 0, 0)
with open(out, 'wb') as f:
    f.write(hdr + info + rows)
PYEOF
  fi
  if [ -s "$bmp" ] && command -v ffplay >/dev/null 2>&1; then
    pkill -9 -x ffplay 2>/dev/null
    ffplay -noborder -loop 0 -loglevel quiet "$bmp" </dev/null >/dev/null 2>&1 &
  fi
}

start_play() {
  local url="$1"
  local name="$2"
  stop_play
  case "$ENGINE" in
    mpv)
      MPVLOG="$APP/mpv.log"
      if command -v setsid >/dev/null 2>&1; then
        setsid mpv --no-video --no-terminal --ao=alsa --msg-level=all=warn "$url" </dev/null >>"$MPVLOG" 2>&1 &
      else
        mpv --no-video --no-terminal --ao=alsa --msg-level=all=warn "$url" </dev/null >>"$MPVLOG" 2>&1 &
      fi
      ;;
    ffplay)
      ffplay -nodisp -autoexit -loglevel error "$url" &
      ;;
    ffmpeg_aplay)
      ffmpeg -loglevel error -i "$url" -f s16le -ar 44100 -ac 2 - 2>/dev/null |
        aplay -q "${AOPT[@]}" -f S16_LE -r 44100 -c 2 &
      ;;
    *)
      say "no player engine"
      return 1
      ;;
  esac
  PLAYING=1
  echo "started: $name ($url)"
}

next_station() {
  CUR=$(( (CUR + 1) % ${#URLS[@]} ))
  start_play "${URLS[$CUR]}" "${NAMES[$CUR]}"
  ui_card "$CUR" "${#URLS[@]}" "${NAMES[$CUR]}" "${FREQS[$CUR]}"
  say "NEXT: ${NAMES[$CUR]} ${FREQS[$CUR]}"
}

prev_station() {
  CUR=$(( (CUR - 1 + ${#URLS[@]}) % ${#URLS[@]} ))
  start_play "${URLS[$CUR]}" "${NAMES[$CUR]}"
  ui_card "$CUR" "${#URLS[@]}" "${NAMES[$CUR]}" "${FREQS[$CUR]}"
  say "PREV: ${NAMES[$CUR]} ${FREQS[$CUR]}"
}

render() {
  clear_screen
  {
    echo ""
    echo "  ===== RADIO ====="
    echo ""
    i=1
    for n in "${NAMES[@]}"; do
      if [ $((i - 1)) -eq "$CUR" ]; then mark=">"; else mark=" "; fi
      echo "  $mark $i) $n   [${FREQS[$((i - 1))]}]"
      i=$((i + 1))
    done
    echo ""
    echo "  L1: prev   R1: next   SELECT: pause   START: quit"
    echo "  vol up/down/mute: hardware keys"
  } > /dev/tty0 2>/dev/null
}

# ---------------- input ----------------
start_readers() {
  QUEUE="$APP/keys.queue"
  : > "$QUEUE" 2>/dev/null || {
    QUEUE="/tmp/radio_keys.queue"
    : > "$QUEUE"
  }
  say "queue: $QUEUE"
  ND=0
  for d in /dev/input/event*; do
    [ -r "$d" ] || continue
    ND=$((ND + 1))
    echo "  reader: $d"
    # exact 24 byte framing: dd could short-read and then every following
    # event was misaligned, which produced phantom codes (a stray 311 once
    # quit the app on its own)
    python3 - "$d" "$QUEUE" <<'PYEOF' &
import sys, os, struct

dev, qpath = sys.argv[1], sys.argv[2]
try:
    fd = os.open(dev, os.O_RDONLY)
except Exception:
    sys.exit(0)
q = os.open(qpath, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o666)
buf = b''
while True:
    try:
        chunk = os.read(fd, 24)
    except Exception:
        break
    if not chunk:
        break
    buf += chunk
    while len(buf) >= 24:
        t, c, v = struct.unpack_from('<HHi', buf, 16)
        buf = buf[24:]
        if t == 1 and v == 1:
            os.write(q, ('%s KEY %d 0\n' % (dev, c)).encode())
        elif t == 3 and v != 0 and c in (16, 17):
            os.write(q, ('%s ABS %d %d\n' % (dev, c, v)).encode())
PYEOF
  done
  say "input readers: $ND devices"
}

handle_abs() {
  local c="$1" v="$2"
  echo "[$(date '+%H:%M:%S')] hat: axis=$c value=$v"
  local now
  now=$(cut -d' ' -f1 /proc/uptime 2>/dev/null | tr -d '.')
  case "$now" in ''|*[!0-9]*) now=0 ;; esac
  local tag="abs$c$v"
  if [ "$tag" = "$LASTA" ] && [ "$LASTAT" -gt 0 ] && [ $((now - LASTAT)) -lt 60 ]; then
    echo "  (repeat ignored)"
    return
  fi
  LASTA="$tag"; LASTAT="$now"
  case "$c:$v" in
    16:-1) prev_station ;;
    16:1)  next_station ;;
    17:-1) vol_step "+" ;;
    17:1)  vol_step "-" ;;
  esac
  render
}

handle_code() {
  local dev="$1"
  local c="$2"
  echo "[$(date '+%H:%M:%S')] key: dev=$dev code=$c"
  # one physical press arrives as several EV_KEY frames; debounce the
  # navigation keys so a single press moves exactly one station
  case "$c" in
    308|309|310)
      # centisecond clock: "1234.56" -> 123456, so we can tell a 50 ms repeat
      # from a real second press (date +%s was too coarse: 43.99 and 44.01
      # looked like different seconds and both went through)
      local now
      now=$(cut -d' ' -f1 /proc/uptime 2>/dev/null | tr -d '.')
      case "$now" in ''|*[!0-9]*) now=0 ;; esac
      if [ "$c" = "$LASTC" ] && [ "$LASTT" -gt 0 ] && [ $((now - LASTT)) -lt 120 ]; then
        echo "  (repeat $c after $((now - LASTT)) cs, ignored)"
        return
      fi
      LASTC="$c"
      LASTT="$now"
      ;;
  esac
  case "$c" in
    308) prev_station ;;                       # L1
    309) next_station ;;                       # R1
    311) stop_play; say "bye"; exit 0 ;;       # START: quit at once
    310) if [ "$PLAYING" = 1 ]; then
           stop_play
           PLAYING=0
           say "paused"
         else
           start_play "${URLS[$CUR]}" "${NAMES[$CUR]}"
           say "resumed"
         fi ;;                                  # SELECT
    113) vol_mute ;;                           # mute
    114) vol_step "-" ;;                       # volume down
    115) vol_step "+" ;;                       # volume up
    *) echo "  (unmapped button $c, ignored)" ;;
  esac
  echo "  -> now CUR=$CUR (${NAMES[$CUR]})"
  render
}

# volume-key capture: 30 seconds, every volume key press also runs amixer
if [ "$1" = "--volkeys" ]; then
  detect_volume
  : > "$APP/volkeys.log"
  say "volkeys: 30s, press vol+ vol+ vol- vol-"
  start_readers
  LAST=0
  END=$(( $(date +%s) + 30 ))
  while [ "$(date +%s)" -lt "$END" ]; do
    N=$(wc -l < "$QUEUE" 2>/dev/null | tr -d ' ')
    case "$N" in ''|*[!0-9]*) N=0 ;; esac
    if [ "$N" -gt "$LAST" ]; then
      NEW=$(sed -n "$((LAST + 1)),${N}p" "$QUEUE" 2>/dev/null)
      LAST=$N
      while IFS=' ' read -r dev kind a b; do
        [ -z "$dev" ] && continue
        code="$a"
        echo "[$(date '+%H:%M:%S')] $dev $kind $a $b" >> "$APP/volkeys.log"
        case "$kind:$code" in
          KEY:115)
            amixer -q sset "$VOLCTL" "10%+" 2>>"$APP/volkeys.log"
            echo "  vol+ -> $(amixer sget "$VOLCTL" 2>/dev/null | tail -1)" >> "$APP/volkeys.log"
            ;;
          KEY:114)
            amixer -q sset "$VOLCTL" "10%-" 2>>"$APP/volkeys.log"
            echo "  vol- -> $(amixer sget "$VOLCTL" 2>/dev/null | tail -1)" >> "$APP/volkeys.log"
            ;;
          KEY:113)
            amixer -q sset "$VOLCTL" toggle 2>>"$APP/volkeys.log"
            echo "  mute -> toggled" >> "$APP/volkeys.log"
            ;;
          *)
            echo "  (not a volume key)" >> "$APP/volkeys.log"
            ;;
        esac
      done <<< "$NEW"
    fi
    sleep 0.5
  done
  say "volkeys done"
  exit 0
fi
if [ "$1" = "--probe" ]; then
  : > "$APP/probe.log"
  say "probe: press each button twice, 60s total"
  start_readers
  LAST=0
  END=$(( $(date +%s) + 60 ))
  while [ "$(date +%s)" -lt "$END" ]; do
    N=$(wc -l < "$QUEUE" 2>/dev/null | tr -d ' ')
    case "$N" in ''|*[!0-9]*) N=0 ;; esac
    if [ "$N" -gt "$LAST" ]; then
      NEW=$(sed -n "$((LAST + 1)),${N}p" "$QUEUE" 2>/dev/null)
      LAST=$N
      while IFS=' ' read -r dev kind a b; do
        [ -n "$dev" ] && echo "[$(date '+%H:%M:%S')] $dev $kind $a $b" >> "$APP/probe.log"
      done <<< "$NEW"
    fi
    sleep 0.5
  done
  say "probe done"
  exit 0
fi

# ---------------- main ----------------
detect_engine
say "version: v$VERSION"
say "engine: $ENGINE"
say "paths: SHDIR=$SHDIR APP=$APP"
say "ui: atlas=$( [ -f "$APP/font_atlas.bmp" ] && echo yes || echo no ) chars=$( [ -f "$APP/font_chars.txt" ] && echo yes || echo no )"
detect_volume
if [ -n "$VOLCTL" ]; then
  case "${START_VOL:-0}" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$START_VOL" -gt 0 ] 2>/dev/null; then
        amixer -q sset "$VOLCTL" "${START_VOL}%" >/dev/null 2>&1
        echo "start volume ${START_VOL}% -> $(amixer sget "$VOLCTL" 2>/dev/null | tail -1)"
      fi
      ;;
  esac
fi
find_font
echo "ui font: [$UI_FONT]"
echo "ffplay: $(command -v ffplay 2>/dev/null || echo MISSING)"

if [ "$ENGINE" = "none" ]; then
  say "ERROR: no audio player"
  sleep 8
  exit 1
fi

load_stations
if [ ${#URLS[@]} -eq 0 ]; then
  say "ERROR: no stations"
  sleep 8
  exit 1
fi

IDX=${1:-$START}
case "$IDX" in ''|*[!0-9]*) IDX=0 ;; esac
[ "$IDX" -ge ${#URLS[@]} ] && IDX=0
CUR=$IDX

# diagnostic mode: one known-good MP3 then one CNR HLS stream, 12s each
if [ "$1" = "--diag" ]; then
  say "diag: mp3 test (12s), then cnr test (12s)"
  echo "--- test 1: somafm mp3 ---"
  timeout 12 mpv --no-video --ao=alsa --msg-level=all=warn "https://ice1.somafm.com/groovesalad-128-mp3" 2>&1
  echo "mp3 rc=$?"
  echo "--- test 2: cnr hls ---"
  timeout 12 mpv --no-video --ao=alsa --msg-level=all=warn "http://ngcdn001.cnr.cn/live/zgzs/index.m3u8" 2>&1
  echo "cnr rc=$?"
  say "diag done"
  exit 0
fi
# screen test 2: do not touch /dev/fb0, let ffplay open its own SDL window instead
if [ "$1" = "--screentest" ]; then
  say "screen test: ffplay should show a blue frame for 12s"
  echo "ffplay: $(command -v ffplay 2>/dev/null || echo MISSING)"
  echo "python3: $(command -v python3 2>/dev/null || echo MISSING)"
  echo "SDL_VIDEODRIVER=$SDL_VIDEODRIVER"
  BMP=/tmp/radio_blue.bmp
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$BMP" <<'PYEOF'
import sys, struct
W, H = 640, 480
row = bytes((255, 0, 0)) * W
pad = b'\x00' * ((4 - (W * 3) % 4) % 4)
data = (row + pad) * H
hdr = struct.pack('<2sIHHI', b'BM', 14 + 40 + len(data), 0, 0, 54)
info = struct.pack('<IiiHHIIiiII', 40, W, H, 1, 24, 0, len(data), 2835, 2835, 0, 0)
with open(sys.argv[1], 'wb') as f:
    f.write(hdr + info + data)
print("bmp written")
PYEOF
  fi
  if [ -s "$BMP" ] && command -v ffplay >/dev/null 2>&1; then
    timeout 12 ffplay -noborder -loop 0 -loglevel error "$BMP" &
    sleep 12
    pkill -9 -x ffplay 2>/dev/null
    say "screen test done"
  else
    say "no ffplay or no bmp, cannot run this test"
    sleep 6
  fi
  exit 0
fi
# blue screen test: draw a solid blue frame for 12 seconds, repainting every 0.3s
if [ "$1" = "--bluetest" ]; then
  say "blue test: screen should turn blue for 12s"
  VS=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null)
  W=${VS%,*}; H=${VS#*,}
  BPP=$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null)
  STRIDE=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)
  echo "fb: ${W}x${H} bpp=$BPP stride=$STRIDE"
  echo "python3: $(command -v python3 2>/dev/null || echo MISSING)"
  if command -v python3 >/dev/null 2>&1 && [ -n "$W" ] && [ -n "$H" ]; then
    python3 - "$W" "$H" "$BPP" "$STRIDE" <<'PYEOF'
import sys, time
W, H, BPP, STRIDE = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
bytes_pp = BPP // 8
# try BGRA (blue = B max) and ARGB; draw bands so any byte order is visible
row = bytearray()
for x in range(W):
    if x < W // 2:
        row += bytes((255, 0, 0, 255))   # BGRA blue / ARGB blue
    else:
        row += bytes((0, 0, 255, 255))   # the other order
row = bytes(row)
pad = b'\x00' * max(0, STRIDE - len(row))
line = row + pad
with open('/dev/fb0', 'r+b', buffering=0) as f:
    for _ in range(12):
        for y in range(H):
            f.write(line)
        time.sleep(1.0)
PYEOF
    echo "python3 draw rc=$?"
  else
    say "no python3, falling back to white fill"
    BYTES=$(( STRIDE * H ))
    for i in 1 2 3 4 5 6 7 8 9 10; do
      head -c "$BYTES" /dev/zero | tr '\000' '\377' > /dev/fb0
      sleep 0.5
    done
  fi
  say "blue test done"
  exit 0
fi
# volume test mode: play a station, then step the mixer so it is audible
if [ "$1" = "--voltest" ]; then
  if [ -z "$VOLCTL" ]; then
    say "no volume control found, cannot test"
    sleep 6
    exit 1
  fi
  echo "--- control dump before test ---"
  for c in "digital volume" "lineout volume" "SPK"; do
    echo "=== $c ==="
    amixer sget "$c" 2>&1 | tail -4
  done
  start_readers
  start_play "${URLS[0]}" "${NAMES[0]}"
  say "volume test on lineout volume, listen for changes"
  sleep 8
  for pct in 100 40 100 20; do
    amixer -q sset "lineout volume" "${pct}%" >/dev/null 2>&1
    say "lineout -> ${pct}%"
    echo "amixer sset lineout volume ${pct}% -> $(amixer sget "lineout volume" 2>/dev/null | tail -1)"
    sleep 5
  done
  amixer -q sset "lineout volume" "80%" >/dev/null 2>&1
  say "volume test done"
  stop_play
  exit 0
fi
trap 'stop_play; exit 0' TERM INT HUP

if [ "$MAX_MIN" -gt 0 ] 2>/dev/null; then
  ( sleep $(( MAX_MIN * 60 )); stop_play; kill $$ 2>/dev/null ) &
  WATCHDOG=$!
  echo "time limit: $MAX_MIN minutes"
else
  echo "no time limit"
fi

start_readers
start_play "${URLS[$CUR]}" "${NAMES[$CUR]}"
ui_card "$CUR" "${#URLS[@]}" "${NAMES[$CUR]}" "${FREQS[$CUR]}"
say "playing $((CUR + 1))/${#URLS[@]}: ${NAMES[$CUR]} ${FREQS[$CUR]}"
render

while :; do
  if [ -s "$QUEUE" ]; then
    # read then truncate in place: the python readers keep an open fd, so
    # renaming the file away would leave them writing to a deleted inode and
    # every key press after the first station change would be lost
    EVENTS=$(cat "$QUEUE" 2>/dev/null)
    : > "$QUEUE" 2>/dev/null
    if [ -n "$EVENTS" ]; then
      echo "[batch] $(printf '%s' "$EVENTS" | tr '\n' '|')"
      while IFS=' ' read -r dev kind a b; do
        [ -n "$dev" ] || continue
        case "$kind" in
          KEY) handle_code "$dev" "$a" ;;
          ABS) handle_abs "$a" "$b" ;;
        esac
      done <<< "$EVENTS"
    fi
  fi
  sleep 0.4
done
