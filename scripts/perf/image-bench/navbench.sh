#!/bin/bash
# navbench.sh <port> <tag> : open view.html in a new tab, sample process CPU for 6 s, print the page's frame-gap report.
PORT=$1; TAG=$2
top -l 24 -s 0.25 -stats pid,cpu,command -n 14 -o cpu 2>/dev/null | grep -E "$3" | awk '{k=$1" "$3; c[k]+=$2; if($2>m[k])m[k]=$2; n[k]++} END{for(k in c) printf "    avg=%5.1f max=%5.1f  %s\n", c[k]/n[k], m[k], k}' | sort -t= -k3 -rn | head -6 > "/tmp/sinan-bench/results/ps-$TAG.txt" &
python3 tools/cdp.py open "$PORT" "http://127.0.0.1:8765/view.html?tag=$TAG" >/dev/null
sleep 6.5; python3 tools/cdp.py closetag "$PORT" "tag=$TAG" >/dev/null
python3 - "$TAG" <<'PY'
import glob, json, os, sys
tag = sys.argv[1]
fs = sorted(glob.glob('/tmp/sinan-bench/results/r-%s-*.json' % tag), key=os.path.getmtime)
R = json.load(open(fs[-1]))
print('  %s: imgLoadAt=%sms nav=%s frames=%d gaps>24ms(at,ms)=%s longTasks(at,ms)=%s' % (R['tag'], R['imgLoadAt'], R['nav'], R['frames'], R['gaps'][:14], R['longs'][:10]))
PY
cat "/tmp/sinan-bench/results/ps-$TAG.txt"
