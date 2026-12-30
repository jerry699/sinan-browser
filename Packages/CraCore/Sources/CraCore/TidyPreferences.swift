import Foundation

/// What past tidy runs taught the model, so the next one keeps the user's pattern: accepted
/// assignments (tab title → group name), newest first, capped. ⌘Z of a tidy clears that run's
/// lesson; the user retraining the model is the point (the fork's addition).
public struct TidyPreferences: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var title: String
        public var group: String
        /// 用户亲手移动的教学（2026-12-03）：永不因 40 条上限被自动整理的噪音滚出。
        /// 可选——旧文件无此键，解码为 nil。
        public var pinned: Bool?
        public init(title: String, group: String, pinned: Bool? = nil) {
            self.title = title
            self.group = group
            self.pinned = pinned
        }
    }

    public var entries: [Entry] = []
    /// P5-L2 域级规则: a host moved into the same group twice becomes a rule
    /// ("aliyun.com → 云计算") — the tidy pre-assigns matching tabs deterministically and
    /// the model only sees the unknown rest. Optional: older files lack the key.
    public var domains: [DomainRule]?

    /// 自动整理软证据的容量（2026-12-03 起不再约束用户手动教学——pinned 无上限）。
    public static let cap = 40
    public static let domainCap = 20

    public init(entries: [Entry] = []) { self.entries = entries }

    public var domainRules: [DomainRule] { domains ?? [] }

    /// The L1 exact-title lesson (existing behavior). confirmed（用户亲手移动）的教学
    /// 打 pin：**pinned 无上限、永不滚出**（2026-12-03 用户定纲：个性化选择是人人的
    /// 常态，手动记忆=个人数据，不该有任何清除机制——数据治理只治模型的噪音）。
    /// cap 只约束自动整理的软证据段（循环淘汰）。
    public mutating func record(_ assignments: [(title: String, group: String)], confirmed: Bool = false) {
        for a in assignments where !a.title.isEmpty && !a.group.isEmpty {
            // 用户亲手教的条目（pinned）不被自动整理的同名记录覆盖或降级——与"确认过的域规则
            // 不得改写"同一条硬执行原则，条目级同样适用（2026-12-05 CI 抓到：模型给"订单管理"
            // 的分组把用户 pin 的"订单管理 → 阿里云"静默顶掉）。用户再次亲手移动（confirmed）
            // 才是重新教学。
            if !confirmed, let i = entries.firstIndex(where: { $0.title == a.title }), entries[i].pinned == true {
                continue
            }
            entries.removeAll { $0.title == a.title }
            entries.insert(Entry(title: String(a.title.prefix(80)), group: String(a.group.prefix(32)), pinned: confirmed ? true : nil), at: 0)
        }
        if entries.count > Self.cap {
            let pinned = entries.filter { $0.pinned == true }
            let rest = entries.filter { $0.pinned != true }
            entries = pinned + Array(rest.prefix(Self.cap))
        }
    }

    /// The P5 learning step behind every move into a group: the L1 exact-title lesson
    /// (existing) plus the L2 domain induction — the second move of one host into the same
    /// group turns into a rule, and a later correction to another group rewrites it.
    /// - Parameter confirmed: 手动移动（用户亲手教）记满阈值——一次即域级规则生效。
    ///   2026-12-03 用户实例：手动教过"订单管理 → 阿里云"一次，域规则却要两次才生效，
    ///   第二次之前模型自由发挥，用户看到的就是"记忆时灵时不灵"。
    public mutating func recordMove(url: String, title: String, group: String, confirmed: Bool = false) {
        record([(title: title, group: group)], confirmed: confirmed)
        guard !group.isEmpty, let host = URL(string: url)?.host, !host.isEmpty else { return }
        var rules = domains ?? []
        let weight = confirmed ? Self.domainThreshold : 1
        if let i = rules.firstIndex(where: { $0.domain == host && $0.group == group }) {
            rules[i].count += weight
        } else if let i = rules.firstIndex(where: { $0.domain == host }) {
            // 用户确认过的域规则（count≥阈值），自动整理不得改写——模型的分组只配
            // 记 count 1 的软证据，不能推翻用户亲手教的归属（2026-12-03 第二真凶）。
            if rules[i].count >= Self.domainThreshold && !confirmed { return }
            rules[i].group = group  // the latest correction wins for this domain
            rules[i].count = weight
        } else {
            rules.append(DomainRule(domain: host, group: group, count: weight))
            if rules.count > Self.domainCap { rules.removeFirst(rules.count - Self.domainCap) }
        }
        domains = rules
    }

    /// The domain's group when the rule has been confirmed by at least two moves.
    public func rule(forHost host: String) -> String? {
        let confirmed = domainRules.filter { $0.count >= Self.domainThreshold }
        return confirmed.first(where: { host == $0.domain || host.hasSuffix("." + $0.domain) })?.group
    }

    public struct DomainRule: Codable, Equatable, Identifiable, Sendable {
        public var domain: String
        public var group: String
        public var count: Int
        public var id: String { domain }
        public init(domain: String, group: String, count: Int) {
            self.domain = domain
            self.group = group
            self.count = count
        }
    }
    public static let domainThreshold = 2

    public mutating func clear(groups: Set<String>) {
        entries.removeAll { groups.contains($0.group) }
    }

    /// ⌘Z of a tidy retracts exactly the lessons that run recorded — everything else
    /// (the model's whole learned history) stays.
    public mutating func retract(titles: [String]) {
        entries.removeAll { titles.contains($0.title) }
    }

    /// The user renamed a tab group: every lesson pointing at the old name follows the
    /// new one (the rename re-teaches the model, it doesn't fight it).
    /// 司南（fork，0.3.14）：域规则同样跟随——否则改名后 pre-assign 仍按旧名把标签塞回旧组
    /// （12-30 实录：remapGroup 在应用层从未被调用，改名把记忆留在了旧名上）。
    public mutating func remapGroup(old: String, new: String) {
        for i in entries.indices where entries[i].group == old { entries[i].group = new }
        if var rules = domains, rules.contains(where: { $0.group == old }) {
            for i in rules.indices where rules[i].group == old { rules[i].group = new }
            domains = rules
        }
    }

    /// 司南（fork，0.3.14 整理记忆归并）：一条归并建议——学习过的组名 `from` 与规范名 `to`
    /// 是同一主题的近似名（共享 ≥2 表意字符开头，或词互相包含），`entries`/`pinned` 是随之
    /// 迁移的教学条数。
    public struct Consolidation: Equatable, Sendable {
        public var from: String
        public var to: String
        public var entries: Int
        public var pinned: Int
        public init(from: String, to: String, entries: Int, pinned: Int) {
            self.from = from
            self.to = to
            self.entries = entries
            self.pinned = pinned
        }
    }

    /// 归并建议：学习过的组名按"共享 ≥2 表意字符开头，或词互相包含"聚类（每对 O(n²)，组名
    /// 数以十计）；一簇里 pinned 最多的名字是规范名，其次条目最多的，再按字典序。只有一簇
    /// ≥2 个名字才出建议；数据不动——侧栏的落地在 store（consolidateTidyGroups），记忆的
    /// 落地在 remapGroup。
    public func consolidationSuggestions() -> [Consolidation] {
        var stats: [String: (entries: Int, pinned: Int)] = [:]
        for e in entries {
            var s = stats[e.group, default: (0, 0)]
            s.entries += 1
            s.pinned += (e.pinned == true ? 1 : 0)
            stats[e.group] = s
        }
        let names = stats.keys.sorted()
        func sameWordForm(_ a: String, _ b: String) -> Bool {
            TidyTabs.sharesCJKHead(a, b)
                || (!TidyTabs.words(a).isEmpty && (TidyTabs.words(a).isSubset(of: TidyTabs.words(b))
                    || TidyTabs.words(b).isSubset(of: TidyTabs.words(a))))
        }
        // 贪心聚类：按字典序扫，每个未归簇的名字开一簇，收编所有与簇内任一名字同词形的。
        var clusters: [[String]] = []
        for name in names {
            if let i = clusters.firstIndex(where: { cluster in cluster.contains { sameWordForm(name, $0) } }) {
                clusters[i].append(name)
            } else {
                clusters.append([name])
            }
        }
        var out: [Consolidation] = []
        for cluster in clusters where cluster.count >= 2 {
            let canonical = cluster.max { a, b in
                let sa = stats[a]!, sb = stats[b]!
                if sa.pinned != sb.pinned { return sa.pinned < sb.pinned }
                if sa.entries != sb.entries { return sa.entries < sb.entries }
                return a > b
            }!
            for name in cluster where name != canonical {
                let s = stats[name]!
                out.append(Consolidation(from: name, to: canonical, entries: s.entries, pinned: s.pinned))
            }
        }
        return out.sorted { ($0.to, $0.from) < ($1.to, $1.from) }
    }

    /// Settings ▸ Max "clear": drops every learned rule (P5 记忆治理 — viewable and
    /// clearable, never silently accumulating).
    public mutating func clearAll() {
        entries = []
        domains = nil
    }

    /// Deletes one domain rule (per-rule management in Settings ▸ Max).
    public mutating func deleteDomainRule(domain: String, group: String) {
        domains?.removeAll { $0.domain == domain && $0.group == group }
    }

    public static func load(directory: URL, spaceID: UUID) -> TidyPreferences {
        let url = directory.appendingPathComponent("tidy-prefs-\(spaceID.uuidString).json")
        guard let data = try? Data(contentsOf: url),
              let prefs = try? JSONDecoder().decode(TidyPreferences.self, from: data) else { return TidyPreferences() }
        return prefs
    }

    public func save(to directory: URL, spaceID: UUID) {
        let url = directory.appendingPathComponent("tidy-prefs-\(spaceID.uuidString).json")
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: url, options: .atomic) }
    }

    public func remove(directory: URL, spaceID: UUID) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("tidy-prefs-\(spaceID.uuidString).json"))
    }
}
