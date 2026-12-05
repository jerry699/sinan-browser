#!/usr/bin/env python3
import re, subprocess, sys, os

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
files = subprocess.run(['git', 'diff', 'HEAD', '--name-only'], capture_output=True, text=True).stdout.split('\n')
apply = False
pat = re.compile(r'L10n\.tr\(\s*"((?:[^"\\]|\\.)*)"')
lost, added, n = {}, 0, 0
for f in sorted(set(files)):
    if not f.endswith('.swift'): continue
    try: after = open(f, encoding='utf-8', errors='replace').read()
    except FileNotFoundError: continue
    before = subprocess.run(['git', 'show', 'HEAD:' + f], capture_output=True, text=True)
    if before.returncode: continue
    n += 1
    kb, ka = set(pat.findall(before.stdout)), set(pat.findall(after))
    if kb - ka: lost[f] = sorted(kb - ka)
    added += len(ka - kb)
print('swift files compared:', n, '| new L10n.tr keys in merged tree:', added, '| LOST keys:', sum(len(v) for v in lost.values()))
for f, ks in sorted(lost.items(), key=lambda x: -len(x[1]))[:30]:
    print('  %s (%d): %s' % (f.replace('Sources/Cra/', ''), len(ks), ' | '.join(k[:40] for k in ks[:6])))
