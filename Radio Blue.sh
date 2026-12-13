#!/bin/bash
# Radio Blue - draws a solid blue frame on /dev/fb0 for 12 seconds.
# Purpose: find out whether the framebuffer actually drives the panel.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SHDIR/Radio.sh" --bluetest
