#!/bin/bash
# Radio Screen - lets ffplay open its own SDL window with a solid blue frame.
# This bypasses /dev/fb0 entirely: the ports on this device draw through SDL's
# mali framebuffer driver, not through fb0.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SHDIR/Radio.sh" --screentest
