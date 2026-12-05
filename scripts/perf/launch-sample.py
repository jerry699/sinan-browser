#!/usr/bin/env python3
"""launch-sample.py <sample.txt> [min-ms]

Reads the main thread of a `sample` call graph and prints where its time goes, leaving out the idle wait
for events. Each line is `samples  symbol  (image)  source`.
"""
import re
import sys

path = sys.argv[1]
minimum = int(sys.argv[2]) if len(sys.argv) > 2 else 60
lines = open(path, errors="replace").read().split("\n")
start = next(i for i, l in enumerate(lines) if l.startswith("Call graph:"))
end = next(i for i in range(start, len(lines)) if lines[i].startswith("Total number in stack"))
FRAME = re.compile(r"^\s*([+!:| ]*)\s*(\d+) (.*)$")
IDLE = ("_BlockUntilNextEventMatchingListInModeWithFilter", "ReceiveNextEventCommon", "mach_msg", "__CFRunLoopServiceMachPort",
        "__psynch_cvwait", "semaphore_wait_trap", "__workq_kernreturn", "kevent", "__select", "_dispatch_event_loop_wait",
        "_SDLSemWait", "__ulock_wait", "_dispatch_semaphore_wait_slow", "_dispatch_group_wait_slow")
rows, skip_depth, total = [], None, 0
for raw in lines[start + 1:end]:
    m = FRAME.match(raw)
    if not m:
        continue
    depth, count, rest = len(m.group(1)) // 2, int(m.group(2)), m.group(3)
    if skip_depth is not None and depth > skip_depth:
        continue
    skip_depth = None
    if depth == 0:
        if rows:
            break  # the next thread's section: only the main thread (the first) is read
        total = count
        rows.append((depth, count, rest, "", ""))
        continue
    if count < minimum:
        skip_depth = depth
        continue
    symbol = re.split(r"\s{2}\(in ", rest, 1)[0].strip()
    image = re.search(r"\(in ([^)]+)\)", rest)
    source = re.search(r"(\S+\.(?:swift|m|mm|cc|cpp|h)):(\d+)\)?\s*$", rest)
    if symbol.startswith(IDLE):
        skip_depth = depth
        symbol += "  (idle wait)"
    rows.append((depth, count, symbol[:96], (image.group(1) if image else "")[:22], source.group(0) if source else ""))
print("main thread: %d samples in the window" % total)
shown = 0
for depth, count, symbol, image, source in rows[1:]:
    if shown >= 110:
        print("   …")
        break
    print("%5d %s%s%s%s" % (count, "  " * min(depth, 26), symbol, ("  (%s)" % image) if image else "",
                            ("  " + source) if source else ""))
    shown += 1
