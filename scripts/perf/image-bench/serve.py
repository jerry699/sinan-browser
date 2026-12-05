#!/usr/bin/env python3
"""serve.py <port> <root> <results-dir>: static files (with byte ranges, which a <video> asks for) + POST /result
→ one JSON file per result."""
import json
import os
import re
import shutil
import sys
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

PORT, ROOT, RESULTS = int(sys.argv[1]), sys.argv[2], sys.argv[3]


class _RangeFile:
    """The bytes of one range, left open for the handler to read (it closes the file itself)."""

    def __init__(self, f, left):
        self.f, self.left = f, left

    def read(self, n=-1):
        want = self.left if not n or n < 0 else min(self.left, n)
        data = self.f.read(want)
        self.left -= len(data)
        return data

    def close(self):
        self.f.close()


class H(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def log_message(self, *a):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def send_head(self):
        rng = self.headers.get("Range")
        path = self.translate_path(self.path)
        if not rng or not os.path.isfile(path):
            return super().send_head()
        size = os.path.getsize(path)
        m = re.match(r"bytes=(\d*)-(\d*)$", rng.strip())
        if not m:
            return super().send_head()
        start = int(m.group(1) or 0)
        end = min(int(m.group(2)) if m.group(2) else size - 1, size - 1)
        f = open(path, "rb")
        f.seek(start)
        self.send_response(206)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        return _RangeFile(f, end - start + 1)

    def copyfile(self, source, outputfile):
        shutil.copyfileobj(source, outputfile)

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n)
        if self.path.startswith("/result"):
            name = "r-%s-%d.json" % (self.path.split("tag=", 1)[-1], int(time.time() * 1000))
            with open(os.path.join(RESULTS, name), "wb") as f:
                f.write(body)
        self.send_response(204)
        self.end_headers()


ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
