#!/bin/bash
# Radio UI Test - can we draw on the framebuffer at all?
# Fills the screen with white for 5 seconds and logs the fb parameters.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
APP="$SHDIR/radio"
LOG="$APP/ui-test.log"

mkdir -p "$APP" 2>/dev/null
: > "$LOG"
exec >> "$LOG" 2>&1

say() { echo "[$(date '+%H:%M:%S')] $*"; echo "$*" > /dev/tty0 2>/dev/null; }

echo "=== fb probe ==="
for f in /sys/class/graphics/fb0/virtual_size /sys/class/graphics/fb0/bits_per_pixel \
         /sys/class/graphics/fb0/stride /sys/class/graphics/fb0/rotate; do
  [ -e "$f" ] && echo "$f = $(cat "$f" 2>/dev/null)"
done
ls -l /dev/fb* 2>/dev/null
ls /dev/dri 2>/dev/null || echo "no /dev/dri"

if [ ! -e /dev/fb0 ]; then
  say "no /dev/fb0"
  sleep 5
  exit 1
fi

VS=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null)
W=${VS%,*}
H=${VS#*,}
BPP=$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null)
STRIDE=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)
[ -z "$STRIDE" ] && STRIDE=$(( W * BPP / 8 ))
echo "W=$W H=$H BPP=$BPP STRIDE=$STRIDE"

if [ -z "$W" ] || [ -z "$H" ] || [ -z "$BPP" ]; then
  say "cannot read fb geometry"
  sleep 5
  exit 1
fi

BYTES=$(( STRIDE * H ))
echo "filling $BYTES bytes with 0xFF"

say "screen should turn WHITE for 5 seconds"
head -c "$BYTES" /dev/zero | tr '\000' '\377' > /dev/fb0 2>>"$LOG"
echo "write rc=$?"
sync
sleep 5

say "ui test done (if you saw white, fb0 drawing works)"
sleep 1
exit 0
