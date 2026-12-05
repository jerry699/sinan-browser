#!/usr/bin/env python3
"""cdp.py — minimal Chrome DevTools driver for the animated-image benchmark.

  cdp.py navtiming <port> <url> <n> <label>     open <url> as a top-level document n times, record navigation timing
  cdp.py bench <port> <page-url> <seconds>      open the benchmark page, wait for its result, print it
  cdp.py call <port> <method> <json-params>     one browser-level CDP call
"""
import json
import sys
import time
import urllib.parse
import urllib.request

import base64
import hashlib  # noqa: F401  (kept for ad-hoc probes)
import os
import socket
import struct


class WS:
    """Minimal RFC 6455 client (text frames), stdlib only — websocket-client is not installed here."""

    def __init__(self, url, timeout=30):
        u = urllib.parse.urlparse(url)
        self.s = socket.create_connection((u.hostname, u.port), timeout=timeout)
        key = base64.b64encode(os.urandom(16)).decode()
        path = u.path + ("?" + u.query if u.query else "")
        self.s.sendall(("GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                        "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (path, u.hostname, u.port, key)).encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.s.recv(4096)
            if not chunk:
                raise RuntimeError("ws handshake closed")
            buf += chunk
        head, _, self.buf = buf.partition(b"\r\n\r\n")
        if b" 101 " not in head.split(b"\r\n")[0]:
            raise RuntimeError(head[:200])

    def _read(self, n):
        while len(self.buf) < n:
            chunk = self.s.recv(max(65536, n - len(self.buf)))
            if not chunk:
                raise RuntimeError("ws closed")
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def _frame(self, op, data):
        mask = os.urandom(4)
        n = len(data)
        hdr = bytes([0x80 | op])
        if n < 126:
            hdr += bytes([0x80 | n])
        elif n < 65536:
            hdr += bytes([0x80 | 126]) + struct.pack(">H", n)
        else:
            hdr += bytes([0x80 | 127]) + struct.pack(">Q", n)
        self.s.sendall(hdr + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def send(self, text):
        self._frame(0x1, text.encode())

    def recv(self):
        msg = b""
        while True:
            b1, b2 = self._read(2)
            fin, op, n = b1 & 0x80, b1 & 0x0F, b2 & 0x7F
            if n == 126:
                n = struct.unpack(">H", self._read(2))[0]
            elif n == 127:
                n = struct.unpack(">Q", self._read(8))[0]
            mask = self._read(4) if b2 & 0x80 else None
            payload = self._read(n)
            if mask:
                payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            if op == 0x9:
                self._frame(0xA, payload)
                continue
            if op == 0x8:
                raise RuntimeError("ws close")
            msg += payload
            if fin:
                return msg.decode()

    def close(self):
        try:
            self.s.close()
        except Exception:
            pass


def http(url, method="GET"):
    return json.load(urllib.request.urlopen(urllib.request.Request(url, method=method), timeout=20))


def targets(port):
    return http("http://127.0.0.1:%d/json" % port)


def open_tab(port, url):
    return http("http://127.0.0.1:%d/json/new?%s" % (port, urllib.parse.quote(url, safe="")), "PUT")


def close_tab(port, tid):
    try:
        urllib.request.urlopen("http://127.0.0.1:%d/json/close/%s" % (port, tid), timeout=20).read()
    except Exception:
        pass


def browser_ws(port):
    return http("http://127.0.0.1:%d/json/version" % port)["webSocketDebuggerUrl"]


class Conn:
    def __init__(self, wsurl):
        self.ws = WS(wsurl)
        self.i = 0

    def call(self, method, **params):
        self.i += 1
        self.ws.send(json.dumps({"id": self.i, "method": method, "params": params}))
        while True:
            m = json.loads(self.ws.recv())
            if m.get("id") == self.i:
                if "error" in m:
                    raise RuntimeError(m["error"])
                return m.get("result", {})

    def wait_event(self, name, seconds):
        end = time.time() + seconds
        while time.time() < end:
            m = json.loads(self.ws.recv())
            if m.get("method") == name:
                return m
        return None

    def eval(self, expr):
        r = self.call("Runtime.evaluate", expression=expr, returnByValue=True, awaitPromise=True)
        return r.get("result", {}).get("value")


def eval_in(port, tid, expr):
    t = [x for x in targets(port) if x["id"] == tid][0]
    c = Conn(t["webSocketDebuggerUrl"])
    try:
        return c.eval(expr)
    finally:
        c.ws.close()


def wait_expr(port, tid, expr, seconds):
    end = time.time() + seconds
    while time.time() < end:
        try:
            v = eval_in(port, tid, expr)
            if v:
                return v
        except Exception:
            pass
        time.sleep(0.25)
    return None


def place_window(port, tid, left, top, w, h):
    """Keep the tab un-occluded: a small window parked in the screen's top-left corner."""
    try:
        t = [x for x in targets(port) if x["id"] == tid][0]
        c = Conn(t["webSocketDebuggerUrl"])
        wid = c.call("Browser.getWindowForTarget", targetId=tid).get("windowId")
        c.call("Browser.setWindowBounds", windowId=wid, bounds={"windowState": "normal"})
        c.call("Browser.setWindowBounds", windowId=wid, bounds={"left": left, "top": top, "width": w, "height": h})
        c.ws.close()
    except Exception as e:
        print("  (window placement skipped: %s)" % e)


cmd = sys.argv[1]
if cmd == "navtiming":
    port, url, n, label = int(sys.argv[2]), sys.argv[3], int(sys.argv[4]), sys.argv[5]
    keys = ["domainLookupStart", "domainLookupEnd", "connectStart", "secureConnectionStart", "connectEnd", "requestStart",
            "responseStart", "responseEnd", "domContentLoadedEventEnd", "loadEventEnd"]
    rows = []
    for i in range(n):
        u = url + ("&" if "?" in url else "?") + "_=%d" % int(time.time() * 1000)
        t = open_tab(port, u)
        v = wait_expr(port, t["id"], "(()=>{const e=performance.getEntriesByType('navigation')[0];if(!e||!e.loadEventEnd)return null;"
                                     "const o={};for(const k of %s)o[k]=Math.round(e[k]);o.type=document.contentType;"
                                     "o.size=(document.images&&document.images[0]&&(document.images[0].naturalWidth+'x'+document.images[0].naturalHeight))||'';return JSON.stringify(o)})()" % json.dumps(keys), 40)
        close_tab(port, t["id"])
        if not v:
            rows.append(None)
            continue
        o = json.loads(v)
        o["dns"] = o["domainLookupEnd"] - o["domainLookupStart"]
        o["connect"] = o["connectEnd"] - o["connectStart"]
        o["ttfb"] = o["responseStart"] - o["requestStart"]
        o["download"] = o["responseEnd"] - o["responseStart"]
        o["total"] = o["responseEnd"]
        rows.append(o)
        time.sleep(0.6)
    ok = [r for r in rows if r]
    print("%s: %d/%d ok" % (label, len(ok), n))
    for r in ok:
        print("  dns=%d connect=%d ttfb=%d download=%d total=%d ms  type=%s %s" % (r["dns"], r["connect"], r["ttfb"], r["download"], r["total"], r["type"], r["size"]))
    json.dump(rows, open("/tmp/sinan-bench/results/navtiming-%s.json" % label, "w"))
elif cmd == "open":
    print(open_tab(int(sys.argv[2]), sys.argv[3])["id"])
elif cmd == "closetag":
    port, needle = int(sys.argv[2]), sys.argv[3]
    for t in targets(port):
        if t["type"] == "page" and needle in t.get("url", ""):
            close_tab(port, t["id"])
            print("closed", t["url"][-40:])
elif cmd == "navtiming2":
    # Top-level navigation with a forced Referer (the image host answers 403 without it), cache off, N rounds in one tab.
    port, url, n, label = int(sys.argv[2]), sys.argv[3], int(sys.argv[4]), sys.argv[5]
    referer = sys.argv[6] if len(sys.argv) > 6 else "https://weibo.com/"
    keys = ["domainLookupStart", "domainLookupEnd", "connectStart", "secureConnectionStart", "connectEnd", "workerStart",
            "requestStart", "responseStart", "responseEnd", "loadEventEnd"]
    t = open_tab(port, "about:blank")
    c = Conn([x for x in targets(port) if x["id"] == t["id"]][0]["webSocketDebuggerUrl"])
    c.call("Page.enable")
    c.call("Network.enable")
    c.call("Network.setCacheDisabled", cacheDisabled=True)
    c.call("Network.setExtraHTTPHeaders", headers={"Referer": referer})
    rows = []
    for i in range(n):
        u = url + ("&" if "?" in url else "?") + "_=%d" % int(time.time() * 1000)
        c.call("Page.navigate", url=u)
        c.wait_event("Page.loadEventFired", 40)
        v = c.eval("(()=>{const e=performance.getEntriesByType('navigation')[0];if(!e||!e.loadEventEnd)return null;"
                   "const o={};for(const k of %s)o[k]=Math.round(e[k]);o.type=document.contentType;"
                   "o.size=(document.images&&document.images[0]&&(document.images[0].naturalWidth+'x'+document.images[0].naturalHeight))||'';return JSON.stringify(o)})()" % json.dumps(keys))
        if not v:
            rows.append(None)
            continue
        o = json.loads(v)
        o["dns"] = o["domainLookupEnd"] - o["domainLookupStart"]
        o["connect"] = o["connectEnd"] - o["connectStart"]
        o["ttfb"] = o["responseStart"] - o["requestStart"]
        o["download"] = o["responseEnd"] - o["responseStart"]
        o["total"] = o["responseEnd"]
        rows.append(o)
        time.sleep(0.8)
    close_tab(port, t["id"])
    c.ws.close()
    ok = [r for r in rows if r]
    print("%s: %d/%d ok" % (label, len(ok), n))
    for r in ok:
        print("  dns=%d connect=%d ttfb=%d download=%d total=%d ms  type=%s %s" % (r["dns"], r["connect"], r["ttfb"], r["download"], r["total"], r["type"], r["size"]))
    json.dump(rows, open("/tmp/sinan-bench/results/navtiming-%s.json" % label, "w"))
elif cmd == "bench":
    # Opens the page and reads its result from the results directory (the app can re-host a new tab under another
    # target id, so polling the tab it was opened as is unreliable).
    import glob
    port, url, seconds = int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
    tag = urllib.parse.parse_qs(urllib.parse.urlparse(url).query).get("tag", ["x"])[0]
    before = set(glob.glob("/tmp/sinan-bench/results/r-%s-*.json" % tag))
    open_tab(port, url)
    end = time.time() + seconds
    out = None
    while time.time() < end and not out:
        time.sleep(0.5)
        fresh = sorted(set(glob.glob("/tmp/sinan-bench/results/r-%s-*.json" % tag)) - before)
        if fresh:
            out = open(fresh[-1]).read()
    for t in targets(port):
        if t["type"] == "page" and "tag=" + tag in t.get("url", ""):
            close_tab(port, t["id"])
    print(out or "NO RESULT")
elif cmd == "open":
    print(open_tab(int(sys.argv[2]), sys.argv[3])["id"])
elif cmd == "closetag":
    port, needle = int(sys.argv[2]), sys.argv[3]
    for t in targets(port):
        if t["type"] == "page" and needle in t.get("url", ""):
            close_tab(port, t["id"])
            print("closed", t["url"][-40:])
elif cmd == "navtiming2":
    # Top-level navigation with a forced Referer (the image host answers 403 without it), cache off, N rounds in one tab.
    port, url, n, label = int(sys.argv[2]), sys.argv[3], int(sys.argv[4]), sys.argv[5]
    referer = sys.argv[6] if len(sys.argv) > 6 else "https://weibo.com/"
    keys = ["domainLookupStart", "domainLookupEnd", "connectStart", "secureConnectionStart", "connectEnd", "workerStart",
            "requestStart", "responseStart", "responseEnd", "loadEventEnd"]
    t = open_tab(port, "about:blank")
    c = Conn([x for x in targets(port) if x["id"] == t["id"]][0]["webSocketDebuggerUrl"])
    c.call("Page.enable")
    c.call("Network.enable")
    c.call("Network.setCacheDisabled", cacheDisabled=True)
    c.call("Network.setExtraHTTPHeaders", headers={"Referer": referer})
    rows = []
    for i in range(n):
        u = url + ("&" if "?" in url else "?") + "_=%d" % int(time.time() * 1000)
        c.call("Page.navigate", url=u)
        c.wait_event("Page.loadEventFired", 40)
        v = c.eval("(()=>{const e=performance.getEntriesByType('navigation')[0];if(!e||!e.loadEventEnd)return null;"
                   "const o={};for(const k of %s)o[k]=Math.round(e[k]);o.type=document.contentType;"
                   "o.size=(document.images&&document.images[0]&&(document.images[0].naturalWidth+'x'+document.images[0].naturalHeight))||'';return JSON.stringify(o)})()" % json.dumps(keys))
        if not v:
            rows.append(None)
            continue
        o = json.loads(v)
        o["dns"] = o["domainLookupEnd"] - o["domainLookupStart"]
        o["connect"] = o["connectEnd"] - o["connectStart"]
        o["ttfb"] = o["responseStart"] - o["requestStart"]
        o["download"] = o["responseEnd"] - o["responseStart"]
        o["total"] = o["responseEnd"]
        rows.append(o)
        time.sleep(0.8)
    close_tab(port, t["id"])
    c.ws.close()
    ok = [r for r in rows if r]
    print("%s: %d/%d ok" % (label, len(ok), n))
    for r in ok:
        print("  dns=%d connect=%d ttfb=%d download=%d total=%d ms  type=%s %s" % (r["dns"], r["connect"], r["ttfb"], r["download"], r["total"], r["type"], r["size"]))
    json.dump(rows, open("/tmp/sinan-bench/results/navtiming-%s.json" % label, "w"))
elif cmd == "bench":
    port, url, seconds = int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
    t = open_tab(port, url)
    place_window(port, t["id"], 0, 25, 1000, 760)
    v = wait_expr(port, t["id"], "(()=>{const s=document.getElementById('out');return document.title.indexOf('READY')>=0&&s?s.textContent:null})()", seconds)
    close_tab(port, t["id"])
    print(v or "NO RESULT")
elif cmd == "call":
    c = Conn(browser_ws(int(sys.argv[2])))
    print(json.dumps(c.call(sys.argv[3], **(json.loads(sys.argv[4]) if len(sys.argv) > 4 else {})))[:400])
    c.ws.close()
