#!/bin/bash
# Radio Diag - plays 12s of a known-good MP3, then 12s of the CNR HLS stream,
# and writes mpv's own messages to radio/radio.log.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SHDIR/Radio.sh" --diag
