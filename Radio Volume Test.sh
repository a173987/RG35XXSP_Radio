#!/bin/bash
# Radio Volume Test - plays station 1 and steps the mixer 40/100/20/70%
# so you can hear whether volume control works on this device.

SHDIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SHDIR/Radio.sh" --voltest
