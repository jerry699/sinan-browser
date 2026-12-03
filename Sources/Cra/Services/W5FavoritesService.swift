import CraCore
import Foundation
import Observation

/// W5 收藏夹智能整理（docs/W5-DESIGN-2026-11-25-收藏夹智能整理.md）：书签 = 标签页、
/// 文件夹 = 分组。预览确认 UX（书签是多年沉淀，AI 只建议、用户拍板），用户的每个去向
/// （接受/否决/纠正）都落盘为 bookmark-organize 的训练对，⌘Z 全量撤销。
@MainActor
@Observable
final class W5FavoritesService {
    typealias Generate = @MainActor (BookmarkOrganize.Request) async throws -> String

    @ObservationIgnored private let generate: Generate
    @ObservationIgnored private(set) var working = false
    /// ⌘Z 快照：这一轮每个被移动书签的原父节点与其新家。
    private struct Undo {
        var spaceID: UUID
        var originals: [UUID: UUID]        // bookmark id → 原 parent
        var newFolders: [UUID]             // 这轮新建的文件夹（撤销时连夹带书签一起收走）
        var learnedTitles: Set<String>     // 这轮写进记忆的标题（撤销时收回）
    }
    private var undo: Undo?
    /// 预览中的建议（⌘Z 只收记忆，不回滚 AI 的原话；Signals 落盘不撤销——训练数据是真值）。
    private(set) var lastPreview: Preview?

    /// The pipeline: the local GGUF first, then the user's own provider (中国版管线；Apple 的
    /// 通用问答通道属于 Ask on Page，收藏整理吃的是微调过的书签模型）。
    static func ask(_ request: BookmarkOrganize.Request) async throws -> String {
        if MaxLocal.isReady, let a = await MaxLocal.ask(instructions: "", prompt: request.prompt, grammar: nil,
                                                        maxTokens: 768, timeout: 180) {
            return a
        }
        if MaxRemote.isConfigured, let a = await MaxRemote.ask(instructions: "", prompt: request.prompt, json: true) {
            return a
        }
        throw W5Failure.unavailable
    }

    enum W5Failure: Error { case unavailable, nothingToFold }

    init(generate: Generate? = nil) {
        self.generate = generate ?? Self.ask
    }

    static var preferencesDirectory: URL { AppPaths.supportDir }
    static var signalsFile: URL {
        preferencesDirectory.appendingPathComponent("bookmark-signals.jsonl")
    }

    /// 一次整理的预览卡（逐行 ✓/✕/改）：suggestion 是 AI 的建议，nil 是"它没敢指派"。
    struct Preview {
        struct Row: Identifiable {
            let id: UUID
            let title: String
            let suggestion: String?      // nil = 未指派；✕ 行也是它
        }
        let rows: [Row]
        let folders: [(id: UUID, name: String)]
    }

    /// 收藏夹里的散书签与已有文件夹（只看一层的散书签；已在文件夹里的不动——用户的手工
    /// 归档是先例，不是待整理对象）。
    func collect(store: SidebarStore, spaceID: UUID) -> (items: [BookmarkOrganize.Item], folders: [(id: UUID, name: String)]) {
        guard let space = store.space(spaceID) else { return ([], []) }
        var items: [BookmarkOrganize.Item] = []
        var folders: [(id: UUID, name: String)] = []
        for it in store.children(of: space.favoritesContainerID) {
            if it.isTab, let url = it.tab?.url, !url.isEmpty {
                // displayTitle 的兜底链（标题 → savedTitle → host）才是侧栏真实显示的名字。
                items.append(BookmarkOrganize.Item(id: it.id, title: it.displayTitle,
                                                   host: URL(string: url)?.host() ?? ""))
            } else if it.isFolder, !it.isLiveFolder {
                folders.append((it.id, it.title ?? ""))
            }
        }
        return (items, folders)
    }

    /// 重复收藏检测（W5 设计稿 §一：收藏是多年沉淀，重复与死链是整理的另一半）。
    /// 归一化 URL 相同的分组；每组保留第一个（最早加入），其余为可清除候选。
    /// 纯确定性，不动模型。
    func detectDuplicates(store: SidebarStore, spaceID: UUID) -> [[UUID]] {
        let (items, _) = collect(store: store, spaceID: spaceID)
        let pairs = items.map { (id: $0.id, url: $0.title == "" ? "" : $0.host + "|" + $0.title) }
        // 用真实 url 归一化：collect 只给了 host/title，重新取 url
        let full = items.compactMap { row -> (id: UUID, url: String)? in
            guard let it = store.children(of: store.spaces[spaceID]?.favoritesContainerID ?? spaceID)
                .first(where: { $0.id == row.id }), let url = it.tab?.url else { return nil }
            return (row.id, url)
        }
        let normalized = full.map { (id: $0.id, url: W5Organizer.normalizedURL($0.url) ?? $0.url) }
        return W5Organizer.duplicates(in: normalized)
    }

    /// 清除重复：每组保留 keep（第一个），其余用 removeFromFavorites 移出收藏夹
    /// （重复条目本体随行——它们就是多余的收藏）。⌘Z 用 addToFavorites 按原位恢复。
    /// 被清除的重复条目（⌘Z 恢复用：removeFavorite 会删条目本体，撤销时按原 URL/标题重建）。
    private var removedDuplicateRows: [(url: String, title: String)] = []

    func removeDuplicates(store: SidebarStore, spaceID: UUID, groups: [[UUID]]) {
        guard store.space(spaceID) != nil else { return }
        for group in groups {
            for id in group.dropFirst() {
                guard let it = store.items[id], let tab = it.tab else { continue }
                removedDuplicateRows.append((url: tab.url, title: it.displayTitle))
                store.removeFavorite(id)
            }
        }
        undo = Undo(spaceID: spaceID, originals: [:], newFolders: [], learnedTitles: [])
    }

    /// ⌘Z 重复清除：按原 URL/标题重建条目回收藏夹根（removeFavorite 删了条目本体）。
    func undoDuplicateRemoval(store: SidebarStore, spaceID: UUID) {
        guard let space = store.space(spaceID) else { return }
        for row in removedDuplicateRows.reversed() {
            store.createTab(url: row.url, title: row.title, in: spaceID, select: false,
                            parent: space.favoritesContainerID)
        }
        removedDuplicateRows = []
        undo = nil
    }

    /// 问模型、出预览。没有散书签、或一条请求都装不下时返回 nil（入口按钮灰着）。
    func preview(store: SidebarStore, spaceID: UUID) async -> Preview? {
        guard !working else { return nil }
        let (items, folders) = collect(store: store, spaceID: spaceID)
        guard !items.isEmpty else { return nil }
        let memory = BookmarkMemory.load(directory: Self.preferencesDirectory)
        guard let request = BookmarkOrganize.request(items: items, priors: memory.priors,
                                                     folderNames: folders.map(\.name)) else { return nil }
        working = true
        defer { working = false }
        let answer = try? await generate(request)
        guard let answer else { return nil }
        let assigned = BookmarkOrganize.assignments(answer, ids: request.items.map(\.id))
        let map = Dictionary(uniqueKeysWithValues: assigned.map { ($0.id, $0.folder) })
        let rows = request.items.map { Preview.Row(id: $0.id, title: $0.title, suggestion: map[$0.id]) }
        let p = Preview(rows: rows, folders: folders)
        lastPreview = p
        return p
    }

    /// 一行在预览卡上的去向：✓ 采纳建议、✕ 否决、改过 = 纠正（用户的词才是要学的）。
    /// 用枚举而不是 [UUID: String?]——字典里给可选值赋 nil 会把键整个删掉（本测试实测）。
    enum W5Decision: Sendable {
        case accept
        case reject
        case correct(String)
    }

    /// 应用预览卡的结论。移动、建夹、记记忆、落信号一次完成；⌘Z 快照在移动前拍。
    func apply(store: SidebarStore, spaceID: UUID, decisions: [UUID: W5Decision]) throws {
        guard let space = store.space(spaceID), let preview = lastPreview else { return }
        let fav = space.favoritesContainerID
        let titles = Dictionary(uniqueKeysWithValues: preview.rows.map { ($0.id, $0.title) })
        let suggestions = Dictionary(uniqueKeysWithValues: preview.rows.map { ($0.id, $0.suggestion) })
        // ✓ 落建议夹、纠正落用户的夹；✕ 不动（留在原处 = 不指派）。
        let assignments: [BookmarkOrganize.Assignment] = decisions.compactMap { id, decision in
            let folder: String?
            switch decision {
            case .accept: folder = suggestions[id] ?? nil
            case .correct(let f): folder = f
            case .reject: folder = nil
            }
            guard let f = folder, !f.isEmpty, titles[id] != nil else { return nil }
            return BookmarkOrganize.Assignment(id: id, folder: f)
        }
        let fullPlan = BookmarkOrganize.plan(assignments: assignments, existingFolders: preview.folders)
        guard !fullPlan.isEmpty else { return }
        // 单书签文件夹拦截（2026-12-03 用户数据实锤：上一轮 apply 建了 13 个"一夹一书签"
        // 的空壳夹，顶层直接访问全没了）。新建夹只收 ≥2 个书签；落单的不建夹、留在顶层。
        // 记忆照记——名字映射对将来的多书签归档依然有效。
        let newFolders = fullPlan.newFolders.filter { $0.ids.count >= 2 }
        guard !newFolders.isEmpty || !fullPlan.joins.isEmpty else { return }
        working = true
        defer { working = false }

        var originals: [UUID: UUID] = [:]
        var learned: Set<String> = []
        var memory = BookmarkMemory.load(directory: Self.preferencesDirectory)
        var signals: [BookmarkOrganize.Signal] = []

        // 建新文件夹（用户的措辞原样建；空名 plan 已丢弃）。
        var created: [UUID] = []
        for nf in newFolders {
            let f = store.createFolder(named: nf.name, in: fav)
            created.append(f.id)
            store.moveItems(nf.ids, to: f.id, index: nil)
            for id in nf.ids { originals[id] = fav }
        }
        // 归入已有文件夹。
        for (fid, ids) in fullPlan.joins {
            store.moveItems(ids, to: fid, index: nil)
            for id in ids { originals[id] = fav }
        }
        // 记忆与信号：✓ 记正例（建议即用户认可的），✕ 记负例（模型错了，不当训练对），
        // 纠正记最强例（用户改的文件夹名才是要学的）。否决的记忆不写——错的映射不能留。
        for (id, decision) in decisions {
            guard let title = titles[id] else { continue }
            let suggestion = suggestions[id] ?? nil
            switch decision {
            case .reject:
                // ✕：模型错了。负例只落信号，不当训练对——错的映射不能留。
                signals.append(.rejected(title: title, folder: suggestion ?? ""))
            case .accept:
                guard let folder = suggestion, !folder.isEmpty else { continue }
                memory.record(title: title, folder: folder)
                learned.insert(title)
                signals.append(.accepted(title: title, folder: folder))
            case .correct(let folder):
                guard !folder.isEmpty else { continue }
                // 纠正 = 最强例：用户改的文件夹名才是要学的。
                memory.record(title: title, folder: folder)
                learned.insert(title)
                signals.append(.corrected(title: title, folder: folder, from: suggestion ?? ""))
            }
        }
        memory.save(to: Self.preferencesDirectory)
        if ProcessInfo.processInfo.environment["CRA_DEBUG_W5"] == "1" {
            CraLog.note("DEBUG apply: decisions=\(decisions.count) planJoins=\(fullPlan.joins.count) newFolders=\(newFolders.count) signals=\(signals.count) titles=\(titles.count)")
        }
        append(signals: signals)
        undo = Undo(spaceID: spaceID, originals: originals, newFolders: created, learnedTitles: learned)
        lastPreview = nil
    }

    /// ⌘Z：书签回原位、新建文件夹收走、这轮写的记忆收回。信号文件不回滚——模型的对错
    /// 已经发生，那才是训练数据的真值。
    func undo(store: SidebarStore) {
        guard let u = undo else { return }
        for (id, parent) in u.originals where store.items[id] != nil {
            store.moveItems([id], to: parent, index: nil)
        }
        for f in u.newFolders { store.deleteFolder(f) }
        var memory = BookmarkMemory.load(directory: Self.preferencesDirectory)
        memory.retract(titles: u.learnedTitles)
        memory.save(to: Self.preferencesDirectory)
        undo = nil
        lastPreview = nil
    }

    var canUndo: Bool { undo != nil }

    // ── 解散文件夹（2026-12-03 用户反馈）──
    // 整理把散书签全收进夹后，顶层直接访问没了，✨ 整理也"消失"（collect 只找散书签，
    // 一句 toast 就结束）。解散 = 子书签回到收藏夹顶层（直接点击访问恢复）、空夹删除；
    // 撤销按解散逆序重建夹、子书签归位。这是整理闭环的另一半：用户随时能把 AI 的
    // 归档退回扁平。
    private struct Dissolved { let name: String; let childIDs: [UUID] }
    private var dissolved: [Dissolved] = []

    /// 解散指定文件夹（非实时夹）。子书签回收藏夹根，文件夹删除。
    func dissolveFolders(store: SidebarStore, spaceID: UUID, folderIDs: [UUID]) {
        guard let space = store.space(spaceID) else { return }
        let fav = space.favoritesContainerID
        for fid in folderIDs {
            guard let f = store.items[fid], f.isFolder, !f.isLiveFolder else { continue }
            let kids = store.children(of: fid).filter(\.isTab).map(\.id)
            store.moveItems(kids, to: fav, index: nil)
            store.deleteFolder(fid)
            dissolved.append(Dissolved(name: f.title ?? "", childIDs: kids))
        }
    }

    var hasDissolveUndo: Bool { !dissolved.isEmpty }

    /// ⌘Z 解散：按逆序重建文件夹，子书签回夹内。
    func undoDissolve(store: SidebarStore, spaceID: UUID) {
        guard let space = store.space(spaceID) else { return }
        let fav = space.favoritesContainerID
        for d in dissolved.reversed() {
            let f = store.createFolder(named: d.name, in: fav)
            store.moveItems(d.childIDs.filter { store.items[$0] != nil }, to: f.id, index: nil)
        }
        dissolved = []
    }

    /// 训练信号 JSONL：一行一个事件，追加写（崩溃安全的次序——先 memory 后 signals）。
    private func append(signals: [BookmarkOrganize.Signal]) {
        guard !signals.isEmpty else { return }
        let text = signals.map(\.jsonl).joined(separator: "\n") + "\n"
        if let data = text.data(using: .utf8) {
            if let handle = try? FileHandle(forWritingTo: Self.signalsFile) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: Self.signalsFile, options: .atomic)
            }
        }
    }
}
