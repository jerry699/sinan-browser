import Foundation

/// W5 收藏夹智能整理的模型协议（docs/W5-DESIGN-2026-11-25-收藏夹智能整理.md §3-4）。
/// 书签 = 标签页、文件夹 = 分组：逐项指派协议与 TidyTabs 同构（"组名+成员列表"实测最多
/// 73% 错组，逐条按序指派零错组），归档先例即 P5 记忆，用户的接受/否决/纠正即训练对。
public enum BookmarkOrganize {
    /// A bookmark the model sorts: its row title and host (the host hints the topic).
    public struct Item: Sendable {
        public let id: UUID
        public let title: String
        public let host: String
        public init(id: UUID, title: String, host: String) {
            self.id = id
            self.title = title
            self.host = host
        }
    }

    /// An archived precedent (归档先例): a bookmark the user filed before, with its folder.
    public struct Prior: Codable, Sendable {
        public var title: String
        public var folder: String
        public init(title: String, folder: String) {
            self.title = title
            self.folder = folder
        }
    }

    /// The model's question, byte-fitted: the instructions, the user's precedents, the existing
    /// folder names to reuse and as many items as fit (the rest wait for the next round).
    public struct Request: Sendable {
        public let items: [Item]
        public let priors: [Prior]
        public let folderNames: [String]
        public let prompt: String
    }

    public static let maximumTabs = 40
    /// An assignment's folder name keeps its shape, so titles stay short even with long paths.
    public static let maximumNameLength = 80

    /// The per-item assignment question. `folderNames` are Today's existing folders: the model
    /// must reuse one verbatim (精确匹配才归入) or coin a new one ending in "/".
    public static func request(items: [Item], priors: [Prior], folderNames: [String],
                               maximumBytes: Int = 24_000) -> Request? {
        var header = "把以下书签逐条归类。已有文件夹先复用其名（精确匹配才归入）：\n"
        if !folderNames.isEmpty {
            header += "已有文件夹：\(folderNames.prefix(24).joined(separator: "、"))\n"
        }
        if !priors.isEmpty {
            header += "你的归档先例：\n"
            for p in priors.prefix(12) {
                header += "\(Self.priorsLine(p))\n"
            }
        }
        let footer = #"只输出 JSON：{"items":[{"i":0,"folder":"影评/"}]}，每条一条，不许遗漏。"#
            + "文件夹名保持「已有文件夹」里的原样（精确匹配才归入），没有合适的就起一个新名，以 / 结尾。"
        var prompt = header + "书签：\n"
        var fitted: [Item] = []
        for (i, item) in items.prefix(maximumTabs).enumerated() {
            let title = BookmarkTags.bounded(item.title, bytes: 160)
            let line = "\(i): \(title.isEmpty ? item.host : title)\n"
            let next = prompt + line
            guard next.utf8.count + footer.utf8.count <= maximumBytes else { break }
            prompt = next
            fitted.append(item)
        }
        guard !fitted.isEmpty else { return nil }
        return Request(items: fitted, priors: priors, folderNames: folderNames, prompt: prompt + footer)
    }

    /// "0: 「AI 笔记」→ AI整理/" — one precedent line, as the design doc's few-shot shows.
    private static func priorsLine(_ p: Prior) -> String {
        "「\(BookmarkTags.bounded(p.title, bytes: 120))」→ \(BookmarkTags.bounded(p.folder, bytes: 120))"
    }

    /// The model's answer parsed: each {"i","folder"} folds to its tab id, in the answer's
    /// order. Out-of-range ids drop; a repeated id keeps its first folder; a folder that is
    /// empty after trimming stays empty (the plan drops it: that item is not assigned).
    public static func assignments(_ answer: String, ids: [UUID]) -> [Assignment] {
        // A fenced answer (```json … ```) is the model's habit: take the outermost braces.
        guard let start = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), start < end else { return [] }
        let data = String(answer[start...end]).data(using: .utf8) ?? Data()
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }
        var seen = Set<Int>()
        var out: [Assignment] = []
        for item in items {
            guard let i = item["i"] as? Int, ids.indices.contains(i), !seen.contains(i) else { continue }
            let folder = (item["folder"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            seen.insert(i)
            out.append(Assignment(id: ids[i], folder: folder))
        }
        return out
    }

    /// One model-assigned bookmark: which tab and which folder (verbatim; the plan decides
    /// whether the name matches an existing folder).
    public struct Assignment: Sendable {
        public let id: UUID
        public let folder: String
        public init(id: UUID, folder: String) {
            self.id = id
            self.folder = folder
        }
    }

    /// The accepted plan: joins into existing folders (id → tab ids, Today order) and the new
    /// folders to create (name verbatim, its tab ids). 精确匹配才归入：a folder matches when
    /// the names fold equal ignoring case and trailing slashes; anything else is new.
    public struct Plan: Sendable {
        public struct NewFolder: Sendable {
            public let name: String
            public let ids: [UUID]
        }
        public let joins: [UUID: [UUID]]
        public let newFolders: [NewFolder]
        public var isEmpty: Bool { joins.isEmpty && newFolders.isEmpty }
    }

    /// Folder-name folding for 精确匹配: case/diacritic/width insensitive, trailing slashes
    /// and spaces off ("影评", "影评/", " 影评" and "影评//" are one folder).
    static func folderKey(_ name: String) -> String {
        var k = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        k = k.trimmingCharacters(in: .whitespaces)
        while k.hasSuffix("/") { k.removeLast() }
        return k.trimmingCharacters(in: .whitespaces)
    }

    public static func plan(assignments: [Assignment],
                            existingFolders: [(id: UUID, name: String)]) -> Plan {
        var joins: [UUID: [UUID]] = [:]
        var newOrder: [String] = []              // folded key → first verbatim name
        var newNames: [String: String] = [:]
        var newIds: [String: [UUID]] = [:]
        for a in assignments where !a.folder.isEmpty {
            let key = folderKey(a.folder)
            guard !key.isEmpty else { continue }
            if let f = existingFolders.first(where: { folderKey($0.name) == key }) {
                joins[f.id, default: []].append(a.id)
            } else {
                if newIds[key] == nil { newOrder.append(key); newNames[key] = a.folder }
                newIds[key, default: []].append(a.id)
            }
        }
        return Plan(joins: joins,
                    newFolders: newOrder.map { Plan.NewFolder(name: newNames[$0] ?? $0, ids: newIds[$0] ?? []) })
    }

    // MARK: - 训练信号（W5-c）：每个建议的去向都记下来，喂 bookmark-organize 任务卡

    /// accepted = the model was right (a positive pair); rejected = it was wrong (a hard
    /// example, kept out of the pairs); corrected = the user changed the folder then accepted
    /// (the strongest pair — the model learns the user's word, not its own).
    public struct Signal: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case accepted, rejected, corrected }
        public let kind: Kind
        public let title: String
        public let folder: String
        public let from: String?
        public var jsonl: String {
            (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? ""
        }
        public init?(jsonl: String) {
            guard let s = try? JSONDecoder().decode(Signal.self, from: Data(jsonl.utf8)) else { return nil }
            self = s
        }
        init(kind: Kind, title: String, folder: String, from: String? = nil) {
            self.kind = kind
            self.title = title
            self.folder = folder
            self.from = from
        }
        public static func accepted(title: String, folder: String) -> Signal {
            Signal(kind: .accepted, title: title, folder: folder)
        }
        public static func rejected(title: String, folder: String) -> Signal {
            Signal(kind: .rejected, title: title, folder: folder)
        }
        public static func corrected(title: String, folder: String, from: String) -> Signal {
            Signal(kind: .corrected, title: title, folder: folder, from: from)
        }
    }
}

/// W5-a 打标签：title → 2-4 个中文标签。标签库优先（用户用过的词保持一致），相近先例
/// 作提示线索（borrow_tags_from_similar 的移植），回答固定 {"tags": […]}。
public enum BookmarkTags {
    public struct Request: Sendable {
        public let prompt: String
    }

    public static func request(title: String, library: [String],
                               peers: [(title: String, tags: [String])]) -> Request? {
        let t = bounded(title, bytes: 160)
        guard !t.isEmpty else { return nil }
        var prompt = "你是中文书签标签员。已有标签库优先选标签，库里没有合适的再造新词（2-4 个，不加 #）。\n"
        if !library.isEmpty {
            prompt += "已有标签库：\(library.prefix(40).joined(separator: "、"))\n"
        }
        if let peer = peers.first(where: { !$0.tags.isEmpty }) {
            prompt += "标题相近的先例：「\(bounded(peer.title, bytes: 80))」用了：\(peer.tags.prefix(4).joined(separator: "、"))\n"
        }
        prompt += "本次书签：\(t)\n"
        prompt += #"只输出 JSON：{"tags":["…","…"]}，2-4 个。"#
        return Request(prompt: prompt)
    }

    /// {"tags": […]} → cleaned: no leading "#", trimmed, non-empty, first-wins dedupe, at
    /// most 4 (2-4 per the design; fewer is the model's own call and stays).
    public static func parse(_ answer: String) -> [String] {
        guard let start = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), start < end else { return [] }
        let data = String(answer[start...end]).data(using: .utf8) ?? Data()
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tags = root["tags"] as? [String] else { return [] }
        var out: [String] = []
        for raw in tags {
            var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while t.hasPrefix("#") { t.removeFirst() }
            t = t.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !out.contains(t) else { continue }
            out.append(t)
            if out.count == 4 { break }
        }
        return out
    }

    /// Unicode-safe clip, shared shape with TidyTabs.bounded: whole scalars, control → space.
    static func bounded(_ text: String, bytes limit: Int) -> String {
        var result = "", used = 0
        for scalar in text.unicodeScalars {
            let value = scalar.properties.generalCategory == .control ? " " : String(scalar)
            guard used + value.utf8.count <= limit else { break }
            result += value
            used += value.utf8.count
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// P5 同构的记忆层：用户的每次接受（或纠正后的接受）记一条 title → folder，⌘Z 收回。
/// 书签没有"域规则"的天然 host 语义（同一站点的书签主题各异），所以只有 L1 标题课；
/// 域名线索由相似先例（peers）承担。数据治理同 Tidy：上限 40，可查看、可清除。
public struct BookmarkMemory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var title: String
        public var folder: String
        public init(title: String, folder: String) {
            self.title = title
            self.folder = folder
        }
    }

    public var entries: [Entry] = []
    public static let cap = 40
    static let fileName = "bookmark-memory.json"

    public init() {}

    /// 接受（或纠正后的接受）：最新在前，同标题旧条让位。
    public mutating func record(title: String, folder: String) {
        let t = BookmarkTags.bounded(title, bytes: 120), f = BookmarkTags.bounded(folder, bytes: 120)
        guard !t.isEmpty, !f.isEmpty else { return }
        entries.removeAll { $0.title == t }
        entries.insert(Entry(title: t, folder: f), at: 0)
        if entries.count > Self.cap { entries.removeLast(entries.count - Self.cap) }
    }

    /// ⌘Z：这一轮接受过的条目整体收回。
    public mutating func retract(titles: Set<String>) {
        entries.removeAll { titles.contains($0.title) }
    }

    /// 记忆里的先例（给请求的归档先例 few-shot 用）。
    public var priors: [BookmarkOrganize.Prior] {
        entries.map { BookmarkOrganize.Prior(title: $0.title, folder: $0.folder) }
    }

    public static func load(directory: URL) -> BookmarkMemory {
        let url = directory.appendingPathComponent(Self.fileName)
        guard let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(BookmarkMemory.self, from: data) else { return BookmarkMemory() }
        return m
    }

    public func save(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(Self.fileName)
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: url, options: .atomic) }
    }

    public static func remove(directory: URL) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(Self.fileName))
    }
}
