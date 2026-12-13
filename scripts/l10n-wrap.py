#!/usr/bin/env python3
"""l10n-wrap.py [--base <rev>] [--all] [--apply]

Finds plain English string literals in user-visible positions of the Swift files changed since <rev>
(Sources/Cra/UI only; <rev> defaults to HEAD, the uncommitted work — after a merge pass the commit
before it; --all: every interface file, whatever changed), and wraps them in L10n.tr("…") — the fork's localization call (English text is the key).
Menu rows are left alone: MenuItems.add already translates titles.
Writes every key under Sources/Cra that still lacks a translation in
resources/zh-Hans.lproj/Localizable.strings to build/l10n-missing.txt.
"""
import os, re, subprocess, sys

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

CALL = re.compile(r'(?<![\w.])(Text|Button|Toggle|Label|Section|Picker|TextField|SecureField|Checkbox|Menu|GroupBox|NavigationLink|Link|SettingsHeader|SettingsPlainRow|SettingsToggleRow|SettingsFootnote|SettingsFeatureRow|LabeledContent|showToast|toast|SettingsSwitchRow|SettingsBlurb|SettingsCardRow|SettingsInlinePicker|StepHeader|PrimaryButton|SecondaryButton|RowTitle|SharePreview|DialogButton)\(\s*"')
DOT = re.compile(r'\.(help|navigationTitle|accessibilityLabel|accessibilityHelp|confirmationDialog|alert)\(\s*"')
ASSIGNED = re.compile(r'\b(messageText|stringValue|title|prompt|message|tooltip)\s*=\s*(?<![\w.])"')
KEY = re.compile(r'(?<![\w.])(detail|title|prompt|placeholder|subtitle|caption|help|label)\s*:\s*(?<![\w.])"')
MSG = re.compile(r'(?<![\w.])message\s*:\s*(?<![\w.])"')
SKIP = ('Debug', 'Diagnostics', 'DevTools')
apply = '--apply' in sys.argv
CJK = re.compile(r'[\u3400-\u9fff]')
WORD = re.compile(r'[A-Za-z]{2,}')
NOISE = re.compile(r'MenuItems\.add\(|CalendarPreview\.Event\(|RecentPagesPreview\.Page\(|setDemo\(|size: [0-5](?:\.|\b)')
HINT = re.compile(r'^[a-z0-9:/.\-…]+$')
WRAPPED = re.compile(r'L10n\.tr\(\s*"((?:[^"\\]|\\.)*)"')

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
            cands = [m for m in (CALL.search(line, pos), DOT.search(line, pos), KEY.search(line, pos), ASSIGNED.search(line, pos),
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

def main():
    base = sys.argv[sys.argv.index('--base') + 1] if '--base' in sys.argv else 'HEAD'
    if '--all' in sys.argv:   # every interface file, merge-changed or not
        files = [os.path.join(r, n) for r, _, ns in os.walk('Sources/Cra/UI') for n in ns if n.endswith('.swift')]
    else:
        files = [f for f in subprocess.run(['git', 'diff', base, '--name-only', '--', 'Sources/Cra'], capture_output=True, text=True).stdout.split('\n')]
    files = [f for f in files if f.startswith('Sources/Cra/UI/') and not any(k in f for k in SKIP)]
    strings = open('resources/zh-Hans.lproj/Localizable.strings', encoding='utf-8').read()
    have = set(re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=', strings, re.M))
    total, missing, per = 0, {}, []
    # What each file would hold after the wraps, for the keys that lack a translation.
    texts = {}
    for f in sorted(set(files)):
        if not f.endswith('.swift') or not os.path.isfile(f): continue
        text = open(f, encoding='utf-8').read()
        new, conflict, n = process(text)
        texts[f] = new if not conflict else text
        if conflict or n == 0: continue
        per.append((n, f))
        if apply:
            open(f, 'w', encoding='utf-8').write(new)
            subprocess.run(['git', 'add', f])
    for root, _, names in os.walk('Sources/Cra'):
        for name in names:
            if name.endswith('.swift'):
                f = os.path.join(root, name)
                texts.setdefault(f, None)
    for f in sorted(texts):
        text = texts[f] if texts[f] is not None else open(f, encoding='utf-8').read()
        for k in WRAPPED.findall(text):
            if k not in have: missing.setdefault(k, f)
    print('%s: %d literals in %d files' % ('wrapped' if apply else 'would wrap', sum(n for n, _ in per), len(per)))
    for n, f in sorted(per, reverse=True)[:25]:
        print('  %3d  %s' % (n, f.replace('Sources/Cra/', '')))
    print('keys without a translation (whole Sources/Cra): %d' % len(missing))
    os.makedirs('build', exist_ok=True)
    # A key goes in as the Swift source spells it: .strings reads \n, \t, \" and \\ the same way. \u{…} is
    # Swift's own spelling and needs a hand-written entry.
    for k in sorted(missing):
        if '\\' in k: print('  check by hand (escapes): %s   (%s)' % (k, missing[k].replace('Sources/Cra/', '')))
    out = 'build/l10n-missing.txt'
    open(out, 'w', encoding='utf-8').write('\n'.join('"%s" = "";' % k for k in sorted(missing)))
    print('missing list written to', out)

if __name__ == '__main__':
    main()
