#!/usr/bin/env python3
"""l10n-merge.py <Localizable.strings> <new-keys.txt>...: append keys not present yet (first file wins on duplicates)."""
import re, subprocess, sys, os, time

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
target, sources = sys.argv[1], sys.argv[2:]
line = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$')
def load(path):
    out = {}
    for raw in open(path, encoding='utf-8', errors='replace'):
        s = raw.strip()
        if not s or s.startswith('//'): continue
        m = line.match(s)
        if not m: print('  SKIP malformed in %s: %s' % (path.split('/')[-1], s[:70])); continue
        out.setdefault(m.group(1), m.group(2))
    return out
cur = load(target)
added, dup, seen = [], 0, set()
for src in sources:
    for k, v in load(src).items():
        if k in cur or k in seen: dup += 1; continue
        seen.add(k); added.append('"%s" = "%s";' % (k, v))
if added:
    body = open(target, encoding='utf-8').read()
    if not body.endswith('\n'): body += '\n'
    open(target, 'w', encoding='utf-8').write(body + '\n/* ' + (os.environ.get('L10N_NOTE') or time.strftime('%Y-%m-%d') + ' 上游合并新增') + ' */\n' + '\n'.join(added) + '\n')
print('added %d keys, %d already present/duplicate; total now %d' % (len(added), dup, len(cur) + len(added)))
raise SystemExit(subprocess.run(['plutil', '-lint', target]).returncode)
