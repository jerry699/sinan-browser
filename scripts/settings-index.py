#!/usr/bin/env python3
"""Settings search's index (Discussion #1089): every row, section, switch and button the Settings panes name,
with the tab it is on, read from the panes' Swift and written to CraCore's SettingsIndex+Entries.swift.

    scripts/settings-index.py           write the index
    scripts/settings-index.py --check   fail if the index is out of date (scripts/test.sh runs this)

A row's title and detail are the string literals a SettingsKit row is made with; `\\(…)` in them becomes "…".
Buttons, switches and pickers outside the kit rows count by their label, under the section they are in.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Packages/CraCore/Sources/CraCore/SettingsIndex+Entries.swift")

# The files each tab's rows are written in, in SettingsTab's order, and for a tab with pages each page's
# (SettingsPage's order, as "tab/page").
FILES = [
    ("sync", ["Sources/Cra/UI/Settings/MemberCardView.swift", "Sources/Cra/UI/Settings/SyncSection.swift"]),
    ("general", ["Sources/Cra/UI/Settings/GeneralPage.swift"]),
    ("profiles", ["Sources/Cra/UI/Settings/ProfilesPane.swift"]),
    ("design/addressBar", [("Sources/Cra/UI/Settings/DesignPages.swift", "", "struct DesignAddressBarPage")]),
    ("design/sidebar", [("Sources/Cra/UI/Settings/DesignPages.swift", "", "struct DesignSidebarPage")]),
    ("design/pages", [("Sources/Cra/UI/Settings/DesignPages.swift", "", "struct DesignPagesPage")]),
    ("design/appIcon", ["Sources/Cra/UI/Settings/AppIconPicker.swift"]),
    ("design/commandBar", [("Sources/Cra/UI/Settings/DesignPages.swift", "", "struct DesignCommandBarPage")]),
    ("tabs/previews", [("Sources/Cra/UI/Settings/TabsLinksPages.swift", "", "struct PreviewsPage")]),
    ("tabs/behavior", [("Sources/Cra/UI/Settings/TabsLinksPages.swift", "", "struct BehaviorPage"),
                       "Sources/Cra/UI/Settings/AirTrafficControlView.swift"]),
    ("tabs/newTabs", [("Sources/Cra/UI/Settings/TabsLinksPages.swift", "", "struct NewTabsPage")]),
    ("tabs/views", ["Sources/Cra/UI/Settings/LinksPane.swift"]),
    ("tabs/containers", ["Sources/Cra/UI/Settings/ContainersPage.swift"]),
    ("ai/max", ["Sources/Cra/UI/Settings/MaxPane.swift"]),
    ("ai/agents", ["Sources/Cra/UI/Settings/AgentsPane.swift", ("Sources/Cra/UI/Settings/AnsweredAgentRow.swift", "Agents that asked"), ("Sources/Cra/UI/Settings/MCPAgentTiles.swift", "Connect an agent"), ("Sources/Cra/UI/Settings/CommandLineRow.swift", "Command line")]),
    ("shortcuts", ["Sources/Cra/UI/Settings/ShortcutsPane.swift"]),
    ("system/about", [("Sources/Cra/UI/Settings/SystemPages.swift", "", "struct SystemAboutPage")]),
    ("system/environment", [("Sources/Cra/UI/Settings/SystemPages.swift", "", "struct SystemEnvironmentPage"), "Sources/Cra/UI/Settings/KeepActiveSitesView.swift"]),
    ("system/reports", ["Sources/Cra/Perf/PerformancePane.swift"]),
    ("privacy", ["Sources/Cra/UI/Settings/PrivacyPane.swift", "Sources/Cra/UI/Settings/DNSProviderMenu.swift",
                 "Sources/Cra/UI/Settings/FilterListGroupCard.swift"]),
    ("extensions", ["Sources/Cra/UI/Settings/ExtensionsPane.swift", "Sources/Cra/UI/Settings/PluginsPane.swift"]),
]

LIT = r'"((?:[^"\\\n]|\\.)*)"'
# 司南 (fork): the panes wrap their strings in L10n.tr("…") — the English text is the key, the Chinese is its
# translation in resources/zh-Hans.lproj/Localizable.strings. The index keeps the English (a row is found by it at
# run time) and carries the Chinese beside it (`local`), so a Chinese query finds the row too.
WRAP = r"(L10n\.tr\(\s*)?"
STRINGS = os.path.join(ROOT, "resources/zh-Hans.lproj/Localizable.strings")
# Rows that carry a title (and often a detail) and mark themselves for a search (SettingsSearchTarget).
ROW = re.compile(r"\bSettings(?:SwitchRow|ToggleRow|PlainRow|FeatureRow|SwitchLine|TileRow)\(\s*" + WRAP + LIT)
HEADER = re.compile(r"\bSettingsHeader\(\s*" + WRAP + LIT)
# A row with no title of its own to read (a line in a card) names itself for search: .settingsSearchTarget("…").
TARGET = re.compile(r"\.settingsSearchTarget\(\s*" + WRAP + LIT)
LABEL = re.compile(r"\b(?:Button|Toggle|Picker)\(\s*" + WRAP + LIT)
# 司南 (fork): the panes wrap a row's detail too (`detail: L10n.tr("…")`, 113 of them on 20 Dec 2026); without the
# optional wrapper here every wrapped detail read as "" and no row was found by its English or Chinese detail.
DETAIL = re.compile(r"\bdetail:\s*(?:Text\(\s*)?(" + WRAP + LIT + r"(?:\s*\+\s*" + WRAP + LIT + r"\s*\)?)*)")
PIECE = re.compile(WRAP + LIT)
# A wrapped piece on its own (司南): what a detail split around a glyph is read with.
WRAPPED = re.compile(r"L10n\.tr\(\s*" + LIT)
# Labels too plain to find anything by.
PLAIN = {"done", "remove", "remove…", "forget", "cancel", "ok", "add", "edit", "clear", "close", "delete", "reset"}


def text(literal: str) -> str:
    s = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "…", literal)
    s = s.replace('\\"', '"').replace("\\n", " ").replace("\\\\", "\\")
    return re.sub(r"\s+", " ", s).strip()


def joined(literals: str) -> str:
    return text("".join(re.findall(LIT, literals)))

# 司南（fork）：各行带出中文（local），中文查询按它命中——英文仍是键，中文只是附着。
def translations() -> dict:
    table = {}
    try:
        src = open(STRINGS, encoding="utf-8").read()
    except OSError:
        return table
    for m in re.finditer(r'^"((?:[^"\\\n]|\\.)*)"\s*=\s*"((?:[^"\\\n]|\\.)*)";', src, re.M):
        table[text(m.group(1))] = text(m.group(2))
    return table


ZH = translations()
TAB_TITLES = dict(re.findall(r'case \.([\w]+): return "([^"]+)"',
                             open(os.path.join(ROOT, "Packages/CraCore/Sources/CraCore/SettingsTab.swift"), encoding="utf-8").read()))


def zh(literal: str, wrapped: bool) -> str:
    """The Chinese a literal shows in the panes: its translation when it is wrapped, else itself when it is Chinese."""
    key = text(literal)
    if wrapped:
        return ZH.get(key, "")
    return key if re.search(r"[\u3400-\u9fff]", key) else ""


def zh_chain(literals: str) -> str:
    return "".join(zh(m.group(2), bool(m.group(1))) for m in PIECE.finditer(literals))




def entries():
    seen = set()
    out = []
    for tab, files in FILES:
        for item in files:
            if isinstance(item, tuple):
                path, section, *only = item
            else:
                path, section, only = item, "", []
            src = open(os.path.join(ROOT, path), encoding="utf-8").read()
            if only:
                # One view of a file with several: from its declaration to the next top-level declaration.
                start = src.index(only[0])
                nxt = re.search(r"\n(?:private |fileprivate )?(?:struct|enum|extension|final class|class) ", src[start + 1:])
                src = src[start:start + 1 + nxt.start()] if nxt else src[start:]
            # 司南（fork）：每个 mark 同时带出它的中文（title_zh），行再带 detail_zh
            marks = []
            for m in HEADER.finditer(src):
                marks.append((m.start(), "header", text(m.group(2)), m.end(), zh(m.group(2), bool(m.group(1)))))
            for m in ROW.finditer(src):
                marks.append((m.start(), "row", text(m.group(2)), m.end(), zh(m.group(2), bool(m.group(1)))))
            for m in TARGET.finditer(src):
                marks.append((m.start(), "row", text(m.group(2)), m.end(), zh(m.group(2), bool(m.group(1)))))
            for m in LABEL.finditer(src):
                marks.append((m.start(), "label", text(m.group(2)), m.end(), zh(m.group(2), bool(m.group(1)))))
            marks.sort()
            section_zh = ""
            for i, (start, kind, title, end, title_zh) in enumerate(marks):
                if not title or "…" == title:
                    continue
                if kind == "header":
                    section, section_zh = title, title_zh
                    key = (tab, title, "")
                    if key not in seen:
                        seen.add(key)
                        out.append((tab, "", title, "", True, title_zh))
                    continue
                if kind == "label" and title.lower() in PLAIN:
                    continue
                detail = ""
                detail_zh = ""
                if kind == "row":
                    stop = marks[i + 1][0] if i + 1 < len(marks) else len(src)
                    d = DETAIL.search(src, end, min(stop, end + 1200))
                    if d and d.group(1).startswith('"\\('):
                        # 司南（fork）: a detail split into wrapped pieces around a glyph opens with an interpolation
                        # (`Text("\(L10n.tr("Press the")) \(Image…) \(L10n.tr("icon …"))")`), so its first literal is only
                        # the interpolation's opening. The row reads as all the wrapped pieces in it, "…" where the glyph sits.
                        en, zh_parts, last = [], [], d.start()
                        for p in WRAPPED.finditer(src, d.start(), stop):
                            glyph = bool(en) and bool(re.search(r"[^\s)]", src[last:p.start()]))
                            if glyph:
                                en.append("…")
                            en.append(text(p.group(1)))
                            piece = zh(p.group(1), True)
                            if piece and piece not in zh_parts:
                                zh_parts.append(piece)
                            last = p.end()
                        detail, detail_zh = " ".join(en), " ".join(zh_parts)
                    elif d:
                        detail = joined(d.group(1))
                        detail_zh = text(zh_chain(d.group(1)))
                key = (tab, title, section)
                if key in seen:
                    continue
                seen.add(key)
                # A kit row marks itself; a plain button or switch is found through its section's header.
                # 司南（fork）：中文附着在行上（local），供中文查询命中
                local = " ".join(x for x in (title_zh, detail_zh, section_zh,
                                             ZH.get(TAB_TITLES.get(tab.partition("/")[0], ""), "")) if x)
                out.append((tab, section, title, detail, kind == "row", local))
    return out


def swift(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(rows) -> str:
    lines = [
        "// Generated by scripts/settings-index.py from the Settings panes (Discussion #1089). Don't edit by hand:",
        "// change the panes and run the script; scripts/test.sh fails when this is out of date.",
        "",
        "extension SettingsIndex {",
        "    public static let entries: [SettingsEntry] = [",
    ]
    for place, section, title, detail, marked, local in rows:
        tab, _, page = place.partition("/")
        where = f"tab: .{tab}, page: .{page}" if page else f"tab: .{tab}"
        # 司南（fork）：`local` is the initializer's last argument, as its declaration orders it.
        local_arg = f", local: {swift(local)}" if local else ""
        lines.append(f"        SettingsEntry({where}, section: {swift(section)}, title: {swift(title)}, "
                     f"detail: {swift(detail)}, marked: {'true' if marked else 'false'}{local_arg}),")
    lines += ["    ]", "}", ""]
    return "\n".join(lines)


def check_tabs():
    src = open(os.path.join(ROOT, "Packages/CraCore/Sources/CraCore/SettingsTab.swift"), encoding="utf-8").read()
    cases = re.search(r"\bcase (sync[^\n]*)", src).group(1)
    tabs = [c.strip() for c in cases.split(",")]
    page_enum = src[src.index("public enum SettingsPage"):]
    page_enum = page_enum[:page_enum.index("public var id")]
    pages = [c.strip() for line in re.findall(r"^\s*case ([^\n]*)", page_enum, re.M) for c in line.split(",")]
    tab_of = {}
    body = src[src.index("public var tab: SettingsTab {"):]
    for names, tab in re.findall(r"case ([.\w, ]+): return \.(\w+)", body[:body.index("public var title")]):
        for n in names.split(","):
            tab_of[n.strip().lstrip(".")] = tab
    want = []
    for t in tabs:
        mine = [p for p in pages if tab_of.get(p) == t]
        want += [f"{t}/{p}" for p in mine] if mine else [t]
    known = [t for t, _ in FILES]
    if want != known:
        print(f"settings-index: Settings' tabs and pages are {want}, the index knows {known}; add the new one's files to FILES")
        sys.exit(1)


def main():
    check_tabs()
    new = render(entries())
    if "--check" in sys.argv:
        old = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        if old != new:
            print("settings-index: Packages/CraCore/Sources/CraCore/SettingsIndex+Entries.swift is out of date; "
                  "run scripts/settings-index.py")
            sys.exit(1)
        print(f"settings-index: up to date ({new.count('SettingsEntry(')} entries)")
        return
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(new)
    print(f"settings-index: wrote {new.count('SettingsEntry(')} entries")


if __name__ == "__main__":
    main()
