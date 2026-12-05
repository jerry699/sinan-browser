import AppKit
import CraCore
import Foundation

/// W5 收藏夹智能整理的生命周期（真 store、桩生成器）：采集 → 预览 → 应用（移动/建夹/
/// 记忆/信号）→ ⌘Z。设计稿 §二 的预览确认 UX 的数据层，训练信号（W5-c）一并验证。
@main struct W5FavoritesTests {
    static var checks = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { FileHandle.standardError.write("FAIL: \(message)\n".data(using: .utf8)!); exit(1) }
        checks += 1
    }

    @MainActor static func main() async {
        // 书签收藏夹的整理吃本地 GGUF 或用户自己的服务商（中国版管线），测试桩保持确定性。
        TidyTabsService.setAutoTidyEnabled(false)
        let store = SidebarStore()
        let sid = store.createSpace(title: "书签整理", emoji: "🗂").id
        let fav = store.spaces[sid]!.favoritesContainerID
        store.settings.newTabsAtTop = false // 收藏夹按加入顺序读，别让默认置顶打乱断言
        for n in 0..<3 {
            store.createTab(url: "https://example.org/\(n)", title: "Page \(n)", in: sid, select: false, parent: fav)
        }
        store.createTab(url: "https://movie.example/sonic", title: "刺猬索尼克3 观后感", in: sid, select: false, parent: fav)
        let folder = store.createFolder(named: "影评/", in: fav)
        expect(store.children(of: fav).count == 5, "4 个散书签 + 1 个已有文件夹")

        let service = W5FavoritesService(generate: { _ in
            // 罐头回答按请求顺序指派：0→影评、1→影评、2→工具、3→影评
            #"{"items":[{"i":0,"folder":"影评/"},{"i":1,"folder":"影评/"},{"i":2,"folder":"工具/"},{"i":3,"folder":"影评/"}]}"#
        })

        // 重复收藏检测：同一归一化 URL（尾部斜杠差异）的两条成组；清除保留第一条，
        // ⌘Z 走 undoDuplicateRemoval（addToFavorites 回根）。在 apply 之前测，互不覆盖 undo。
        let dupA = store.createTab(url: "https://dup.example/read", title: "Dup A", in: sid, select: false, parent: fav)
        let dupB = store.createTab(url: "https://dup.example/read/", title: "Dup B", in: sid, select: false, parent: fav)
        let groups = service.detectDuplicates(store: store, spaceID: sid)
        expect(groups.contains { $0.count == 2 }, "重复组被检测（归一化后 URL 相同）")
        let before = store.children(of: fav).count
        service.removeDuplicates(store: store, spaceID: sid, groups: groups.filter { $0.count == 2 })
        expect(store.children(of: fav).count == before - 1, "清除多余的重复条目")
        service.undoDuplicateRemoval(store: store, spaceID: sid)
        expect(store.children(of: fav).count == before, "⌘Z 重复清除可恢复（重建条目）")

        let preview = await service.preview(store: store, spaceID: sid)
        expect(preview != nil && preview!.rows.count == 6, "预览卡一行一个散书签（含 dup 两条）")
        let rows = preview!.rows
        let byTitle = Dictionary(uniqueKeysWithValues: rows.map { ($0.title, $0) })
        FileHandle.standardError.write("PREVIEW rows=\(rows.map { "\($0.title)|\($0.suggestion ?? "nil")" })\n".data(using: .utf8)!)

        // 决策：✓（建议原样）、✕（否决）、纠正（改名）、✓ —— 设计稿 §二③ 的三类去向。
        let urlOf = { (id: UUID) in store.items[id]?.tab?.url ?? "" }
        var decisions: [UUID: W5FavoritesService.W5Decision] = [:]
        for r in rows {
            switch urlOf(r.id) {
            case "https://example.org/0", "https://movie.example/sonic": decisions[r.id] = .accept
            case "https://example.org/1": decisions[r.id] = .reject
            case "https://example.org/2": decisions[r.id] = .correct("工具/剪辑/")
            case "https://dup.example/read", "https://dup.example/read/":
                decisions[r.id] = .reject
            default: decisions[r.id] = .accept
            }
        }
        try? service.apply(store: store, spaceID: sid, decisions: decisions)

        let after = store.children(of: fav)
        // 单书签文件夹拦截（2026-12-03）：落单的书签不建夹、留顶层。Page 2 被纠正到
        // "工具/剪辑/" 但只有它一本 → 不建夹；Page 1 + sonic 两个进影评夹（≥2 ✓）。
        expect(after.filter(\.isTab).count == 4, "Page 1、Page 2 与两条 dup 留在收藏夹根（Page 2 落单不建夹）")
        expect(after.filter(\.isFolder).count == 1, "只保留已有影评夹，不建单书签新夹")
        let movieKids = store.children(of: folder.id).compactMap { $0.tab?.url }
        expect(movieKids.contains("https://example.org/0") && movieKids.contains("https://movie.example/sonic"),
               "两个 ✓ 的书签进了影评夹")

        // 记忆：✓ 与纠正都记（用户认可的映射），✕ 不记（错的映射不能留）。
        let memory = BookmarkMemory.load(directory: W5FavoritesService.preferencesDirectory)
        expect(memory.entries.contains { $0.title == "刺猬索尼克3 观后感" && $0.folder == "影评/" }, "接受的正例进记忆")
        expect(memory.entries.contains { $0.title == "Page 2" && $0.folder == "工具/剪辑/" }, "纠正的最强例进记忆")
        expect(!memory.entries.contains { $0.title == "Page 1" }, "否决的不进记忆")

        // 信号：三类各一条，JSONL 落盘（v6 训练管线从这里取数）。
        let signals = (try? String(contentsOf: W5FavoritesService.signalsFile, encoding: .utf8)) ?? ""
        expect(signals.contains("\"kind\":\"accepted\"") && signals.contains("\"kind\":\"corrected\"")
               && signals.contains("\"kind\":\"rejected\""), "三类训练信号各落一条")

        // ⌘Z：书签回收藏夹根、新建夹收走、这轮写的记忆收回。
        service.undo(store: store)
        expect(store.children(of: fav).filter(\.isTab).count == 6, "撤销后所有书签回到收藏夹根（4 原始 + 2 dup）")
        expect(store.children(of: fav).filter(\.isFolder).count == 1, "撤销后仍只有影评夹（本轮未建新夹）")
        let afterUndo = BookmarkMemory.load(directory: W5FavoritesService.preferencesDirectory)
        expect(!afterUndo.entries.contains { $0.title == "刺猬索尼克3 观后感" || $0.title == "Page 2" },
               "这轮写进记忆的条目随撤销收回")
        expect(!service.canUndo, "撤销只能一次")

        // 管理模式（2026-12-03）：解散文件夹——子书签回收藏夹根（直接访问恢复）、
        // 夹删除、可撤销（逆序重建）。全收进夹后整理入口的闭环补全。
        let f2 = store.createFolder(named: "工具/", in: fav)
        let b1 = store.createTab(url: "https://tool.example/a", title: "Tool A", in: sid, select: false, parent: f2.id)
        let b2 = store.createTab(url: "https://tool.example/b", title: "Tool B", in: sid, select: false, parent: f2.id)
        let beforeDissolve = store.children(of: fav).count
        service.dissolveFolders(store: store, spaceID: sid, folderIDs: [f2.id])
        expect(store.items[f2.id] == nil, "解散后文件夹删除")
        expect(store.children(of: fav).contains { $0.id == b1.id } && store.children(of: fav).contains { $0.id == b2.id },
               "子书签回到收藏夹顶层")
        expect(store.children(of: fav).count == beforeDissolve + 1, "根上净 +1（两子书签进根，夹壳删除）")
        expect(service.hasDissolveUndo, "解散可撤销")
        service.undoDissolve(store: store, spaceID: sid)
        let restored = store.children(of: fav).first { $0.isFolder && $0.title == "工具/" }
        expect(restored != nil && store.children(of: restored!.id).filter(\.isTab).count == 2,
               "撤销重建文件夹（新 id），子书签回夹内")
        expect(!service.hasDissolveUndo, "解散撤销只能一次")

        // 类别字形（2026-12-03 用户建议）：夹名关键词 → 子书签域名兜底 → folder 回退。
        expect(FolderGlyph.symbol(forTitle: "AI 服务") == "cpu", "AI 类命中芯片字形")
        expect(FolderGlyph.symbol(forTitle: "谷歌邮件服务") == "envelope", "邮件类命中信封")
        expect(FolderGlyph.symbol(forTitle: "Twitter") == "bubble.left.and.bubble.right", "社交命中对话泡")
        expect(FolderGlyph.symbol(forTitle: "mail list") != "cpu", "词界匹配：mail 里的 ai 不命中 AI 类")
        expect(FolderGlyph.symbol(forTitle: "团长资源", childURLs: ["https://github.com/a/b"]) == "chevron.left.forwardslash.chevron.right",
               "夹名无信号时子书签域名兜底（开发类）")
        expect(FolderGlyph.symbol(forTitle: "乱起的名字") == "folder", "无任何信号回退通用 folder 字形")

        // 记忆硬执行的另一半（2026-12-03 用户数据实锤：手动教学被 auto-tidy 噪音滚出）。
        var prefs = TidyPreferences()
        prefs.recordMove(url: "https://console.aliyun.com/order", title: "订单管理", group: "阿里云", confirmed: true)
        expect(prefs.entries.first { $0.title == "订单管理" }?.pinned == true, "手动教学打 pin")
        for n in 0..<45 { prefs.record([(title: "噪音\(n)", group: "杂\(n)")]) }
        expect(prefs.entries.contains { $0.title == "订单管理" }, "40 条上限滚出时手动教学保留")
        // 顶层作用域里 line 40 已有 before——这里换名（CI invalid redeclaration, 2026-12-05）。
        let ruleBefore = prefs.domainRules.first { $0.domain == "console.aliyun.com" }
        expect(ruleBefore?.group == "阿里云" && (ruleBefore?.count ?? 0) >= 2, "手动教学一次即确认域规则")
        prefs.recordMove(url: "https://console.aliyun.com/x", title: "订单管理", group: "工单管理")
        expect(prefs.domainRules.first { $0.domain == "console.aliyun.com" }?.group == "阿里云",
               "自动整理不得改写用户确认的域规则")
        expect(prefs.entries.filter { $0.pinned == true }.count == 1, "pinned 无上限语义：钉住条目恰一条且永在")

        print("W5 favorites lifecycle: \(checks) checks passed")
    }
}
