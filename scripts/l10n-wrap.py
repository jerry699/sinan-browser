#!/usr/bin/env python3
"""l10n-wrap.py <repo> [--apply]

Finds plain English string literals in user-visible positions of the Swift files this merge touched
(Sources/Cra/**), and wraps them in L10n.tr("…") — the fork's localization call (English text is the key).
Menu rows are left alone: MenuItems.add already translates titles. Prints the keys that still lack a
translation in resources/zh-Hans.lproj/Localizable.strings.
"""
import os, re, subprocess, sys

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

CALL = re.compile(r'(?<![\w.])(Text|Button|Toggle|Label|Section|Picker|TextField|SecureField|Checkbox|Menu|GroupBox|NavigationLink|Link|SettingsHeader|SettingsPlainRow|SettingsToggleRow|SettingsFootnote|SettingsFeatureRow|LabeledContent)\(\s*"')
DOT = re.compile(r'\.(help|navigationTitle|accessibilityLabel|accessibilityHelp|confirmationDialog|alert)\(\s*"')
KEY = re.compile(r'(?<![\w.])(detail|title|prompt|placeholder)\s*:\s*(?<![\w.])"')
MSG = re.compile(r'(?<![\w.])message\s*:\s*(?<![\w.])"')
SKIP = ('Debug', 'Diagnostics', 'DevTools')
apply = '--apply' in sys.argv
CJK = re.compile(r'[\u3400-\u9fff]')
WORD = re.compile(r'[A-Za-z]{2,}')
NOISE = re.compile(r'MenuItems\.add\(|CalendarPreview\.Event\(|RecentPagesPreview\.Page\(|setDemo\(|size: [0-5](?:\.|\b)')
HINT = re.compile(r'^[a-z0-9:/.\-…]+$')

def literal_end(s, i):
    j = i + 1
    while j < len(s):
        if s[j] == '\\': j += 2; continue
        if s[j] == '"': return j
        j += 1
    return -1

def process(text):
    keys, out, n = [], [], 0
    for raw in text.split('\n'):
        line, pos, changed = raw, 0, False
        stripped = line.lstrip()
        if stripped.startswith('//') or stripped.startswith('*') or stripped.startswith('/*'):
            out.append(raw); continue
        if '<<<<<<<' in line or '>>>>>>>' in line:
            return None, raw.count('\n'), 0
        while True:
            cands = [m for m in (CALL.search(line, pos), DOT.search(line, pos), KEY.search(line, pos),
                                MSG.search(line, pos) if 'AppDialog(' in line else None) if m]
            if not cands: break
            m = min(cands, key=lambda m: m.start())
            q = m.end() - 1
            e = literal_end(line, q)
            pos = m.end()
            if e < 0: break
            lit = line[q + 1:e]
            if '\\(' in lit or CJK.search(lit) or not WORD.search(lit) or line[max(0, m.start() - 9):m.start()].rstrip().endswith('L10n.tr('):
                continue
            # Menu rows translate inside MenuItems.add; demo data, tiny decorative type and hint-like placeholders are not UI copy.
            if NOISE.search(line) or HINT.match(lit):
                continue
            keys.append(lit)
            line = line[:q] + 'L10n.tr(' + line[q:e + 1] + ')' + line[e + 1:]
            pos = q + len(lit) + 12
            changed = True; n += 1
        out.append(line)
    return '\n'.join(out), None, n

files = [f for f in subprocess.run(['git', 'diff', 'HEAD', '--name-only', '--', 'Sources/Cra'], capture_output=True, text=True).stdout.split('\n')
         if f.startswith('Sources/Cra/UI/') and not any(k in f for k in SKIP)]
strings = open('resources/zh-Hans.lproj/Localizable.strings', encoding='utf-8').read()
have = set(re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=', strings, re.M))
total, missing, per = 0, {}, []
for f in sorted(set(files)):
    if not f.endswith('.swift') or not os.path.isfile(f): continue
    text = open(f, encoding='utf-8').read()
    new, conflict, n = process(text)
    if conflict or n == 0: continue
    per.append((n, f))
    if apply:
        open(f, 'w', encoding='utf-8').write(new)
        subprocess.run(['git', 'add', f])
    for k in re.findall(r'L10n\.tr\(\s*"((?:[^"\\]|\\.)*)"', new):
        if k not in have: missing[k] = f
print('%s: %d literals in %d files' % ('wrapped' if apply else 'would wrap', sum(n for n, _ in per), len(per)))
for n, f in sorted(per, reverse=True)[:25]:
    print('  %3d  %s' % (n, f.replace('Sources/Cra/', '')))
print('keys without a translation (whole Sources/Cra): %d' % len(missing))
json_out = '/tmp/sinan-bench/l10n-missing.txt'
open(json_out, 'w', encoding='utf-8').write('\n'.join('"%s" = "";' % k.replace('\\', '\\\\').replace('"', '\\"') for k in sorted(missing)))
print('missing list written to', json_out)
