#!/bin/bash
# pdl.sh <github-release-asset-id> <expected-bytes> <out-file> [segments]
# Downloads one GitHub release asset as N parallel byte ranges (single connections crawl on this network).
set -uo pipefail
ID="$1"; WANT="$2"; OUT="$3"; N="${4:-16}"
# 司南（fork）：引擎资产在上游仓库（已改名 crabrowser/cra）。资产 API 带 token 时一次 302 到签名地址；
# 不带 token 是 403，写旧仓库名则先 301 到新仓库——所以逐跳跟到不再跳为止。
URL="https://api.github.com/repos/crabrowser/cra/releases/assets/$ID"
TOKEN="${GITHUB_TOKEN:-$(gh auth token 2>/dev/null || true)}"
auth=()
[ -n "$TOKEN" ] && auth=(-H "Authorization: Bearer $TOKEN")
PART="$(mktemp -d "${OUT}.parts.XXXX")"
chunk=$(( (WANT + N - 1) / N ))
seg() { # index start end
  local i="$1" s="$2" e="$3" want=$(( $3 - $2 + 1 )) f="$PART/$(printf '%03d' "$i")" try link hop next
  for try in 1 2 3 4 5 6 7 8 9 10 11 12; do
    [ -f "$f" ] && [ "$(stat -f%z "$f")" -eq "$want" ] && return 0
    link="$URL"
    for hop in 1 2 3; do
      next="$(curl -s -o /dev/null -m 40 -w '%{redirect_url}' -H 'Accept: application/octet-stream' ${auth[@]+"${auth[@]}"} "$link")"
      [ -n "$next" ] || break
      link="$next"
    done
    [ "$link" != "$URL" ] || { sleep 5; continue; }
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
