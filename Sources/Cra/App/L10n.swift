import AppKit

/// Cra's interface language ("en" / "zh-Hans"), picked in Settings and kept in
/// UserDefaults. English stays the source of truth in code: `tr()` looks the
/// English string up in the language's Localizable.strings and returns it as-is
/// when there is no entry, so an English user sees exactly what they saw before
/// and an incomplete translation degrades string by string instead of breaking.
///
/// The strings file is loaded by hand rather than through NSLocalizedString,
/// because the call sites keep plain English literals: the English text is the
/// key, so a missing entry is always safe and translators work on one
/// resources/zh-Hans.lproj/Localizable.strings file.
enum L10n {
    /// The pickable languages, in menu order. Names are written in their own
    /// language so the picker reads the same in every UI language.
    static let available: [(code: String, name: String)] = [("en", "English"), ("zh-Hans", "简体中文")]

    static let defaultsKey = "interfaceLanguage"

    /// The chosen language. Unset = follow the system (zh systems get zh-Hans, everyone
    /// else English); the user's pick in Settings overrides. Read on every call so a
    /// Settings change takes effect without a relaunch.
    static var language: String {
        if let picked = UserDefaults.standard.string(forKey: defaultsKey) { return picked }
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.hasPrefix("zh") ? "zh-Hans" : "en"
    }

    private static let lock = NSLock()
    private static var table: [String: String] = [:]
    private static var tableLanguage = ""

    /// The translation of `english`, or `english` itself when the active
    /// language is English or has no entry for it.
    static func tr(_ english: String) -> String {
        let language = language
        guard language != "en" else { return english }
        lock.lock()
        if tableLanguage != language {
            table = load(language)
            tableLanguage = language
        }
        let entry = table[english]
        lock.unlock()
        return entry ?? composed(english, table: table) ?? english
    }

    /// 司南（fork）：整句查不到时按格式再查一次。CraCore 和按键表在运行时拼出来的文案没有整句可查：
    /// 带数字的（“Go to Space 3”“Share 3 Items…”）。译文表里有对应的“%@”格式串才成立。
    private static let numbered = try! NSRegularExpression(pattern: "^(.+?\\s)(\\d+)(\\s.*)?$")

    private static func composed(_ english: String, table: [String: String]) -> String? {
        func groups(_ m: NSTextCheckingResult) -> [String?] {
            (1...m.numberOfRanges - 1).map { r in Range(m.range(at: r), in: english).map { String(english[$0]) } }
        }
        if let m = numbered.firstMatch(in: english, range: NSRange(english.startIndex..., in: english)) {
            let g = groups(m)
            let key = g[0]! + "%@" + (g[2] ?? "")
            if table[key] != nil { return tr(key, g[1]!) }
        }
        return nil
    }

    /// The translation of a format string ("Switch to %@"), formatted with
    /// `args`. The bundle locale stays out of it: Cra formats in the user's
    /// number/date habits already, and a placeholder swap needs no locale.
    static func tr(_ english: String, _ args: CVarArg...) -> String {
        String(format: tr(english), arguments: args)
    }

    /// 司南（fork）：一条提示（toast）在屏幕上的文案。整句在译文表里就直接取；CraCore 拼好的句子
    /// （“To exit full screen, press ⎋.”“Pinned Tab to Work”“Tab restored to X. Click to view.”）带着按键或名字，
    /// 再按译文表里带一个占位的格式串对一次。
    static func toast(_ english: String) -> String {
        let exact = tr(english)
        guard exact == english, language != "en" else { return exact }
        return byPattern(english) ?? english
    }

    /// 对得上的格式串：表里恰好一个占位的键，字面部分（去掉占位）至少两个词、十个字母——“Enable %@”“Search %@”
    /// 这类太宽的不参加，免得把没翻译的整句切一半翻译。字面部分最长的先试；占位里的那段自己再查一次译文
    /// （是名字、按键这类没有译文的东西时原样留着）。
    private static var patterns: [(regex: NSRegularExpression, key: String)] = []
    private static var patternsLanguage = ""
    private static let placeholder = try! NSRegularExpression(pattern: "%(?:@|d|ld|lu|u|\\d\\$@)")

    private static func byPattern(_ english: String) -> String? {
        lock.lock()
        if patternsLanguage != tableLanguage {
            patterns = table.compactMap { key, value -> (NSRegularExpression, String)? in
                let holes = placeholder.matches(in: key, range: NSRange(key.startIndex..., in: key))
                guard holes.count == 1, let hole = Range(holes[0].range, in: key), value.contains("%"),
                      let whole = Range(NSRange(location: 0, length: (key as NSString).length), in: key) else { return nil }
                let literal = key[whole].replacingCharacters(in: hole, with: "")
                guard literal.filter(\.isLetter).count >= 10, literal.split(whereSeparator: \.isWhitespace).count >= 2 else { return nil }
                let pattern = "^" + NSRegularExpression.escapedPattern(for: String(key[whole].substring(to: hole.lowerBound)))
                    + "(.+?)" + NSRegularExpression.escapedPattern(for: String(key[hole.upperBound...])) + "$"
                guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
                return (regex, key)
            }.sorted { $0.1.count > $1.1.count }
            patternsLanguage = tableLanguage
        }
        var hit: (format: String, piece: String)?
        for p in patterns {
            guard let m = p.regex.firstMatch(in: english, range: NSRange(english.startIndex..., in: english)),
                  let r = Range(m.range(at: 1), in: english), let value = table[p.key] else { continue }
            hit = (placeholder.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: "%@"),
                   String(english[r]))
            break
        }
        lock.unlock()
        // The piece goes through tr() outside the lock (tr() takes it itself).
        guard let hit else { return nil }
        return String(format: hit.format, tr(hit.piece))
    }

    /// Extra command-bar search phrases for a KeyAction id ("关闭 关标签"),
    /// split on spaces; empty in English. Keyed "trigger.<action id>".
    static func triggers(for id: String) -> [String] {
        let entry = tr("trigger.\(id)")
        guard entry != "trigger.\(id)" else { return [] }
        return entry.split(separator: " ").map(String.init)
    }

    /// The display name of a KeyAction. Entries keyed "name.<action id>" win:
    /// numbered commands ("Go to Space 3") are composed at runtime, so their
    /// names have no exact English key to translate. Everything else translates
    /// the English name; a missing entry falls back to it.
    static func actionName(id: String, fallback: String) -> String {
        let keyed = tr("name.\(id)")
        guard keyed != "name.\(id)" else { return tr(fallback) }
        return keyed
    }

    /// Whether a language with translations is active (menus ask, to decide
    /// whether to rebuild themselves after a Settings change).
    static var isLocalized: Bool { language != "en" }

    /// Picks a language: keeps it in UserDefaults and has the menu bar rebuilt.
    /// Views that build their strings once (tooltips, menu rows) pick the change
    /// up on their next rebuild; a few stay until the next launch.
    static func setLanguage(_ code: String) {
        UserDefaults.standard.set(code, forKey: defaultsKey)
        lock.lock()
        tableLanguage = ""  // the next tr() reloads the table
        lock.unlock()
        NotificationCenter.default.post(name: Notification.Name("craKeyBindingsChanged"), object: nil)
    }

    private static func load(_ language: String) -> [String: String] {
        guard
            let path = Bundle.main.path(forResource: "Localizable", ofType: "strings",
                                        inDirectory: nil, forLocalization: language),
            let dict = NSDictionary(contentsOfFile: path) as? [String: String]
        else { return [:] }
        return dict
    }
}
