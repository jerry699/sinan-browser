import Foundation

/// Semantic history search: embeds history titles with a pinned embedding GGUF
/// (Qwen3-Embedding-0.6B, 1024-dim — conceptual Chinese matching the 25MB bge couldn't do) in
/// its own CraInferenceHelper process, and answers queries for the command bar.
///
/// Separate process from the generation model on purpose: bge is a BERT — it embeds and cannot
/// generate, so sharing one helper would thrash modes between Tidy bursts and index builds.
/// The index lives in the data folder as semantic-index.json; vectors from a different model
/// id force a rebuild (vectors never mix).
@MainActor
final class EmbeddingService {
    static let shared = EmbeddingService()

    static let modelID = "qwen3-embedding-0.6b-q8_0"
    static let modelFileName = "Qwen3-Embedding-0.6B-Q8_0.gguf"
    /// bge (bert) pools MEAN; Qwen3-Embedding pools LAST. The GGUF metadata for the latter is
    /// absent, so the helper needs the value explicitly.
    static var poolingType: Int32 { modelID.contains("bge") ? 1 : 3 }

    private let inference = LocalInference()
    private let indexFile = JSONStore<SemanticIndex>("semantic-index.json")
    private var index = SemanticIndex(modelID: "qwen3-embedding-0.6b-q8_0")
    private var indexLoaded = false
    private var building = false

    static var modelURL: URL? {
        // Same Models folder the other catalog models live in (MaxLocal.modelsDirectory).
        MaxLocal.modelsDirectory?.appendingPathComponent(Self.modelFileName)
    }

    static var helperURL: URL? { MaxLocal.helperURL }

    private static var indexURL: URL {
        // AppPaths.supportDir：司南的数据目录（改名迁移后仍写 "Cra" 是漏网点，索引会
        // 在旧目录越积越大且每 tick 全量扫的是旧文件）。
        AppPaths.supportDir.appendingPathComponent("semantic-index.json")
    }

    private init() {
        // 7MB JSON 的主线程解码是启动窗口 1.2s 阻塞的实锤（perf 探针 2026-12-03
        // 13:47:11.659，紧随其后就是 indexing 日志）——后台解码、回来原子接管；
        // 接管前各入口按 indexLoaded 短路，tick 到这里就是一次布尔判断。
        let url = Self.indexURL
        let modelID = Self.modelID
        Task.detached(priority: .userInitiated) { [weak self] in
            var stored: SemanticIndex?
            if let data = try? Data(contentsOf: url) { stored = try? JSONDecoder().decode(SemanticIndex.self, from: data) }
            let valid = stored?.modelID == modelID ? stored : nil
            await MainActor.run { self?.adopt(valid) }
        }
    }

    /// 后台加载完成：原子接管（含"无索引/版本不符"——置就绪让空索引走正常重建）。
    private func adopt(_ stored: SemanticIndex?) {
        if let stored {
            index = stored
            CraLog.note(String(format: "Embeddings: index loaded (%d pages)", stored.documents.count))
        } else {
            CraLog.note("Embeddings: index absent or model changed — will rebuild")
        }
        indexLoaded = true
    }

    private func persist() {
        // 7 MB JSON 的编码+写盘不占主线程（重建批每 40 条一次，主线程写它就是打字掉帧）。
        let snapshot = index
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: Self.indexURL, options: .atomic)
            }
        }
    }

    /// Settings ▸ Max "clear": drops the whole semantic index. It is a CACHE — the next
    /// rebuildIfNeeded re-embeds everything from history.json (~20 s for 400 pages). The
    /// history itself and the tidy preferences are the user's data and are never touched.
    private var indexDirty = true

    func clearIndex() {
        building = false
        index = SemanticIndex(modelID: Self.modelID)
        indexDirty = true
        persist()
        CraLog.note("Embeddings: index cleared (rebuilds from history on the next tick)")
    }

    /// The index file's size for the settings row.
    var indexFileSize: Int {
        (try? FileManager.default.attributesOfItem(atPath: Self.indexURL.path)[.size] as? Int) ?? 0
    }

    /// How many pages the index holds, for the settings row.
    var documentCount: Int { index.documents.count }

    /// Embeds history titles that are not in the index yet — plus entries whose text
    /// version has bumped (P3 索引增肥): the embed text grows from "title + host" to
    /// "+ meta description + body snippet", so recall works on what a page SAYS (content
    /// words like 董事长 never appear in a title). Called after launch and when the
    /// history grows; a run over a day's new entries takes seconds (0.01-0.05 s per title).
    /// 历史条数的水位标记：sync/rebuild 只在它变化时才做判定（每 3 秒的 tick 在索引与
    /// 历史都没动时零成本返回——打字卡顿修复的另一半）。
    private var lastHistoryCount = -1
    /// 重建去抖：textVersion 随每次浏览 bump（weibo 已被 bump 144 次），"追平"是无底洞
    /// ——实测 882 条/轮 × 4-6 分钟、CraInferenceHelper 116% CPU 连轴转（用户 2026-11-30
    /// 报告的持续卡顿）。两轮完整重建之间至少隔这个值；期间只攒版本，不跑模型。
    private static let rebuildCooldown: TimeInterval = 30 * 60
    private var lastRebuildAt: Date = .distantPast
    /// 每轮嵌入条数上限：历史最新的优先（await 间隙让主线程喘息；"跟上"而不是"追平"）。
    private static let batchLimit = 40

    // ── 批嵌入让路（流畅度铁律 §9：用户打字 > 一切后台批）──
    // 实测：40 条批连续 34 秒占满 helper（4 线程 3+ 核），用户的查询在串行 actor 里
    // 排队 +0.8s，WindowServer 被饿 → 字母逐个蹦（2026-12-01 探针+日志实锤）。
    // 打字即让路：批循环每条之间查打字信号，活跃就停，剩余的下一窗口续跑（不受
    // 30 分钟冷却限制——那道门只管"新开一轮"，不管"续跑被让路的半截"）。
    /// 最近一次用户打字时刻；命令栏每键调用 noteTyping()。
    private static var lastTypingAt = Date.distantPast
    public static func noteTyping() { lastTypingAt = Date() }
    private var lastBatchCompleted = true
    private var typingActive: Bool { Date().timeIntervalSince(Self.lastTypingAt) < 3 }

    func rebuildIfNeeded(history: [HistoryEntry]) {
        guard indexLoaded, !building, let modelURL = Self.modelURL, let helperURL = Self.helperURL else { return }
        // 索引无增删（sync 会改它）且历史条数没变 → 上次判定结果必然相同，直接返回。
        // 每键一次的 tick 到这里就是一次整数比较。
        guard history.count != lastHistoryCount || indexDirty else {
            lastHistoryCount = history.count
            return
        }
        lastHistoryCount = history.count
        // 冷却门只管"新开一轮"；被让路打断的半截批在下一个 tick 续跑（不受冷却）。
        guard Date().timeIntervalSince(lastRebuildAt) >= Self.rebuildCooldown || !lastBatchCompleted else { return }
        // W5 性能修复：预建字典 O(N) 判定，替代每条历史的 first(where:) 线性扫。
        let versions = index.versionsByURL
        let pending = history.filter { entry in
            guard !entry.title.isEmpty else { return false }
            guard let docVersion = versions[entry.url] ?? nil else { return true }
            return (entry.textVersion ?? 0) > docVersion
        }
        guard !pending.isEmpty else { return }
        // 最新优先 + 限量：一轮最多 40 条，剩下的下一冷却窗口跟上。
        let batch = Array(pending.prefix(Self.batchLimit))
        lastRebuildAt = Date()
        lastBatchCompleted = true
        building = true
        Task { @MainActor in
            defer { building = false }
            CraLog.note(String(format: "Embeddings: indexing %d of %d stale entries (batch)",
                               batch.count, pending.count))
            let started = Date()
            var embedded = 0
            var nilStreak = 0
            for entry in batch {
                if typingActive {
                    lastBatchCompleted = false
                    CraLog.note(String(format: "Embeddings: batch paused (user typing) at %d/%d — resumes next tick",
                                       embedded, batch.count))
                    return
                }
                if Task.isCancelled { return }
                let host = URL(string: entry.url)?.host() ?? ""
                var text = "\(entry.title) \(host)"
                if let description = entry.description, !description.isEmpty { text += " " + description }
                if let snippet = entry.contentSnippet, !snippet.isEmpty { text += " " + snippet }
                // The embed context is 2048 tokens; a Chinese char is ~1 token. Overflows
                // crash llama_decode and the helper dies — cap the text with margin.
                if text.count > 1500 { text = String(text.prefix(1500)) }
                let version = entry.textVersion
                guard let vector = await inference.embed(text: text, model: modelURL,
                                                         helper: helperURL, threads: 4, pooling: Self.poolingType) else {
                    nilStreak += 1
                    if nilStreak >= 2 {
                        CraLog.note("Embeddings: two failures in a row — backing off until the next tick")
                        return
                    }
                    continue
                }
                nilStreak = 0
                index.upsert(SemanticDocument(url: entry.url, title: entry.title, vector: vector,
                                              textVersion: version))
                embedded += 1
            }
            persist()
            CraLog.note(String(format: "Embeddings: indexed %d of %d in %.1f s (total %d)",
                               embedded, pending.count, Date().timeIntervalSince(started), index.documents.count))
        }
    }

    /// 任意文档进语义索引（W5-B：蒸馏笔记、后续 SPA 快照）。后台 actor 嵌入（2 线程，
    /// 打字零干扰），文本裁剪同 rebuild 的 1500 字符上限。url 可为 file: 路径。
    func indexDocument(url: String, title: String, text: String) {
        guard indexLoaded, let modelURL = Self.modelURL, let helperURL = Self.helperURL,
              !text.isEmpty else { return }
        let clipped = String(text.prefix(1500))
        Task { @MainActor in
            guard let vector = await inference.embed(text: clipped, model: modelURL,
                                                     helper: helperURL, threads: 2,
                                                     pooling: Self.poolingType) else { return }
            index.upsert(SemanticDocument(url: url, title: title, vector: vector, textVersion: 1))
            persist()
        }
    }

    /// Drops documents whose URLs left the history (archive pruning, cleared browsing data).
    func sync(with history: [HistoryEntry]) {
        // 后台加载落地前不动索引（否则空索引会误删全部文档，加载完又被覆盖——双重浪费）。
        guard indexLoaded else { return }
        let live = Set(history.map(\.url))
        let stale = Set(index.documents.map(\.url)).subtracting(live)
        guard !stale.isEmpty else { return }
        index.remove(urls: stale)
        indexDirty = true
        persist()
    }

    /// Top semantic matches for a query; the command bar merges them with its keyword rows.
    /// Two gates keep the "no true hit" noise out:
    /// - per-doc floor 0.35: a single weak match ("中年危机" vs a banking page ≈ 0.26).
    /// - weak-anchor gate 0.45: rare alphanumeric queries ("yu7") score EVERYTHING into a
    ///   flat 0.34-0.38 background band — measured, the TRUE page scored 0.380 while a
    ///   noise page scored 0.384, so no static floor can separate them. When even the best
    ///   match sits in that band, the query has no anchor in the index at all: withhold
    ///   every semantic row and let the keyword rows answer.
    static let minimumScore: Float = 0.35
    static let weakAnchorScore: Float = 0.45

    /// 命令栏打开时预热：把 helper 的 GGUF 冷加载（秒级）提到第一次按键之前。
    /// 闲置 60 秒 helper 自动退出是省内存设计（不动它），代价是每次打字会话首查询
    /// 撞上冷启动——预热把这笔成本移到开栏瞬间（用户还在组织要输入什么，无感）。
    func prewarm() {
        guard indexLoaded, !index.documents.isEmpty,
              let modelURL = Self.modelURL, let helperURL = Self.helperURL else { return }
        Task.detached(priority: .userInitiated) { [inference, modelURL, helperURL, pooling = Self.poolingType] in
            _ = await inference.embed(text: "预热", model: modelURL, helper: helperURL,
                                      threads: 4, pooling: pooling)
            CraLog.note("Embeddings: helper prewarmed")
        }
    }

    func search(_ query: String, limit: Int = 5) async -> [(url: String, title: String, score: Float)] {
        guard indexLoaded, !index.documents.isEmpty, query.count >= 2,
              let modelURL = Self.modelURL, let helperURL = Self.helperURL else { return [] }
        // 2 线程（非 4）：查询嵌入在用户可能正在打字的时刻跑，6 核机器上 4 线程 0.7s
        // 的突发会顶饿 WindowServer（字母逐个蹦）。2 线程单次 ~1.2s 但核有余量，
        // 语义行是补充、晚点没关系。
        // 线程数按硬件档位（老机上 1 线程：把核留给 UI，语义行是补充、晚到无妨）。
        guard let vector = await inference.embed(text: query, model: modelURL, helper: helperURL,
                                                 threads: HardwareTier.embedThreads, pooling: Self.poolingType) else {
            return []
        }
        let matches = index.search(query: vector, limit: limit)
            .filter { $0.score >= Self.minimumScore }
        guard let best = matches.first?.score, best >= Self.weakAnchorScore else {
            CraLog.note(String(format: "Semantic: weak anchor (best %.2f) — withheld", matches.first?.score ?? 0))
            return []
        }
        return matches.map { (url: $0.document.url, title: $0.document.title, score: $0.score) }
    }

    /// The entries the index knows, for the search integration to map back to history rows.
    func documentURLs() -> Set<String> { index.urls }
}
