#!/bin/bash
# Radio Volkeys - 30 seconds of volume-key capture.
# Every volume key press also runs amixer and records the resulting value,
# so the log shows both the key code and whether the mixer actually moved.
#
# Press: vol+ (0.3s) vol+ (5s) vol- (0.3s) vol-

SHDIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SHDIR/Radio.sh" --volkeys
