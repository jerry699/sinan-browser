#!/bin/bash
# pdl.sh <github-release-asset-id> <expected-bytes> <out-file> [segments]
# Downloads one GitHub release asset as N parallel byte ranges (single connections crawl on this network).
set -uo pipefail
ID="$1"; WANT="$2"; OUT="$3"; N="${4:-16}"
URL="https://api.github.com/repos/VictorKildahl/cra/releases/assets/$ID"
PART="$(mktemp -d "${OUT}.parts.XXXX")"
chunk=$(( (WANT + N - 1) / N ))
seg() { # index start end
  local i="$1" s="$2" e="$3" want=$(( $3 - $2 + 1 )) f="$PART/$(printf '%03d' "$i")" try link
  for try in 1 2 3 4 5 6 7 8 9 10 11 12; do
    [ -f "$f" ] && [ "$(stat -f%z "$f")" -eq "$want" ] && return 0
    link="$(curl -s -o /dev/null -m 40 -w '%{redirect_url}' -H 'Accept: application/octet-stream' "$URL")"
    [ -n "$link" ] || { sleep 5; continue; }
    curl -s -m 900 -r "$s-$e" -o "$f" "$link" || true
  done
  [ -f "$f" ] && [ "$(stat -f%z "$f")" -eq "$want" ]
}
for i in $(seq 0 $((N - 1))); do
  s=$(( i * chunk )); e=$(( s + chunk - 1 )); [ "$e" -ge "$WANT" ] && e=$(( WANT - 1 ))
  seg "$i" "$s" "$e" &
done
wait
: > "$OUT.tmp"
for i in $(seq 0 $((N - 1))); do cat "$PART/$(printf '%03d' "$i")" >> "$OUT.tmp" 2>/dev/null; done
got="$(stat -f%z "$OUT.tmp")"
if [ "$got" -eq "$WANT" ] && tar -tJf "$OUT.tmp" >/dev/null 2>&1; then mv "$OUT.tmp" "$OUT"; rm -rf "$PART"; echo "OK $OUT ($got bytes)"; else echo "BAD $OUT got=$got want=$WANT (parts kept at $PART)"; exit 1; fi
