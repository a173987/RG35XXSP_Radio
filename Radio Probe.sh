#!/bin/bash
# Radio Probe - press buttons for 30 seconds, result goes to radio/probe.log
# It is just Radio.sh --probe, wrapped so it shows up in the ports list.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SHDIR/Radio.sh" --probe
