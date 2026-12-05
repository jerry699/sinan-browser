#!/bin/bash
# launch-sample.sh [app-bundle] [seconds]
# Cold-launches an isolated copy of the app (its own CRA_DATA_DIR, so the installed one's data is never touched)
# and samples the process while it starts, to see what the main thread does during the launch stall.
# Prints the launch probes from stderr, then the main thread's heaviest frames. The sample is kept for reading.
#
#   scripts/perf/launch-sample.sh                      the app in build/司南.app, 8 seconds
#   scripts/perf/launch-sample.sh /Applications/司南.app 12
set -u
cd "$(dirname "$0")/../.."
APP="${1:-build/司南.app}"
SECS="${2:-8}"
EXE="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"
OUT="$(mktemp -d /tmp/sinan-launch.XXXXXX)"
PROFILE="$OUT/profile"
mkdir -p "$PROFILE"
CRA_DATA_DIR="$PROFILE" "$EXE" --remote-debugging-port=9337 > "$OUT/stderr.log" 2>&1 &
PID=$!
sleep 0.7
sample "$PID" "$SECS" -mayDie -file "$OUT/sample.txt" > "$OUT/sample.log" 2>&1
sleep 0.5
kill "$PID" 2>/dev/null
sleep 1.5
pkill -f "CRA_DATA_DIR=$PROFILE" 2>/dev/null
pkill -P "$PID" 2>/dev/null
echo "== launch probes (stderr):"
grep -E 'boot:|starts, pid|launch:|perf: main thread blocked|Embeddings:|block lists' "$OUT/stderr.log" | sed -E 's/^([0-9-]+ )?([0-9:.]+) .*Cra: /\2  /' | cut -c1-170
echo "== main thread, heaviest frames (ms of the $SECS s sample):"
python3 -I scripts/perf/launch-sample.py "$OUT/sample.txt"
echo "kept: $OUT"
