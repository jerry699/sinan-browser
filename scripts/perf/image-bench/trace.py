#!/usr/bin/env python3
"""trace.py <port> <url-needle> <seconds>

Records, inside one already-open page of a running browser (DevTools port), what happens from a click to the
picture or video showing: the click, every <img>/<video> the page adds and when it loads or shows its first
frame, the image/video network requests (start, first byte, end) and the main thread's long tasks.
Reads the record after <seconds> and prints a timeline counted from the last click.

    司南 must run with --remote-debugging-port=<port> (quit it and start it again from a terminal with that
    argument); then, with the slow page open:  python3 scripts/perf/image-bench/trace.py 9336 weibo.com 40
    and click the thumbnail once. Nothing is changed in the page besides a passive recorder.
"""
import json
import sys
import time
import urllib.parse

src = open(__file__.replace("trace.py", "cdp.py")).read().split("\ncmd = sys.argv[1]")[0]
ns = {}
exec(src, ns)

RECORDER = r"""
(() => {
  if (window.__sinanTrace) return 'already';
  const now = () => Math.round(performance.now());
  const T = window.__sinanTrace = { clicks: [], res: new Map(), longs: [], media: [] };
  const where = e => (e.target.tagName || '') + (e.target.className && typeof e.target.className === 'string' ? '.' + e.target.className.slice(0, 40) : '');
  addEventListener('pointerdown', e => T.clicks.push({ t: now(), kind: 'down', x: e.clientX, y: e.clientY, at: where(e) }), true);
  addEventListener('click', e => T.clicks.push({ t: now(), kind: 'click', x: e.clientX, y: e.clientY, at: where(e) }), true);
  new PerformanceObserver(l => {
    for (const e of l.getEntries()) {
      if (e.entryType === 'resource') T.res.set(e.name + '@' + Math.round(e.startTime), { url: e.name, start: Math.round(e.startTime), ttfb: Math.round(e.responseStart - e.requestStart), end: Math.round(e.responseEnd), bytes: e.transferSize, type: e.initiatorType });
      else T.longs.push([Math.round(e.startTime), Math.round(e.duration)]);
    }
  }).observe({ entryTypes: ['resource', 'longtask'] });
  const watch = el => {
    if (el.__sinanWatched) return;
    el.__sinanWatched = true;
    if (el.tagName === 'IMG') {
      const r = { kind: 'img', src: el.currentSrc || el.src, added: now(), events: [] };
      const note = n => () => { r.events.push([n, now()]); if (n === 'load') r.loadAt = now(); };
      for (const n of ['loadstart', 'load', 'error']) el.addEventListener(n, note(n), true);
      if (el.complete && el.naturalWidth) r.loadAt = now();
      T.media.push(r);
    } else if (el.tagName === 'VIDEO') {
      const r = { kind: 'video', added: now(), events: [] };
      const note = n => () => r.events.push([n, now()]);
      for (const n of ['loadstart', 'loadedmetadata', 'canplay', 'playing', 'waiting', 'stalled', 'suspend', 'error', 'pause']) el.addEventListener(n, note(n), true);
      if (el.requestVideoFrameCallback) { const f = () => { if (!r.firstFrame) r.firstFrame = now(); r.frames = (r.frames || 0) + 1; if (el.isConnected) el.requestVideoFrameCallback(f); }; el.requestVideoFrameCallback(f); }
      T.media.push(r);
    }
  };
  new MutationObserver(ms => { for (const m of ms) for (const n of m.addedNodes) { if (n.nodeType !== 1) continue; watch(n); if (n.querySelectorAll) n.querySelectorAll('img,video').forEach(watch); } }).observe(document.documentElement, { childList: true, subtree: true });
  document.querySelectorAll('img,video').forEach(watch);
  return 'ok ' + T.media.length;
})()
"""

port, needle, seconds = int(sys.argv[1]), sys.argv[2], int(sys.argv[3])
pages = [t for t in ns["targets"](port) if t["type"] == "page" and needle in t.get("url", "")]
if not pages:
    sys.exit("no open page whose address contains %r" % needle)
page = pages[-1]
c = ns["Conn"](page["webSocketDebuggerUrl"])
print("recording in: %s\n… click the thumbnail now (waiting %d s)" % (page["url"][:90], seconds))
print("recorder:", c.eval(RECORDER))
time.sleep(seconds)
read = """(() => { const T = window.__sinanTrace; if (!T) return null;
  const keep = /sinaimg|weibocdn|\\.gif|\\.webp|\\.mp4|\\.jpg|\\.jpeg|\\.png|large|orj/i;
  const res = [...T.res.values()].filter(r => keep.test(r.url)).slice(-40).map(r => ({ ...r, url: r.url.replace(/^https?:\\/\\//, '').slice(0, 80) }));
  return JSON.stringify({ now: Math.round(performance.now()), clicks: T.clicks.slice(-6), longs: T.longs.slice(-40), media: T.media.slice(-12).map(m => ({ ...m, src: (m.src || '').replace(/^https?:\\/\\//, '').slice(0, 80) })), res }); })()"""
r = c.eval(read)
c.ws.close()
if not r:
    sys.exit("the page has no recorder (it navigated away?)")
R = json.loads(r)
clicks = [x for x in R["clicks"] if x["kind"] == "down"]
t0 = clicks[-1]["t"] if clicks else 0
ms = lambda t: "%+7d ms" % (t - t0)
print("\nclick at %d ms on %s (x=%s, y=%s)" % (t0, clicks[-1]["at"] if clicks else "?", clicks[-1]["x"] if clicks else "?", clicks[-1]["y"] if clicks else "?"))
rows = []
for m in R["media"]:
    for name, t in m.get("events", []):
        rows.append((t, "%s %s  %s" % (m["kind"], name, m.get("src", "")[:60])))
    if m.get("firstFrame"):
        rows.append((m["firstFrame"], "video FIRST FRAME  %s" % m.get("src", "")[:50]))
for r in R["res"]:
    rows.append((r["start"], "request %s %s" % (r["type"], r["url"])))
    rows.append((r["end"], "   done %s  (first byte %d ms, %d KB)" % (r["url"][:40], r["ttfb"], (r["bytes"] or 0) // 1024)))
for start, dur in R["longs"]:
    rows.append((start, "MAIN THREAD BUSY %d ms" % dur))
for t, line in sorted(rows):
    if t >= t0 - 50:
        print(ms(t), line)
json.dump(R, open("/tmp/sinan-bench/results/trace-%d.json" % int(time.time()), "w"))
