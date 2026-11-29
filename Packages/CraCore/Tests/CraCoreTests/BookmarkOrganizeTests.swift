import CraCore
import Foundation
import Testing

/// W5 收藏夹智能整理的协议层（docs/W5-DESIGN-2026-11-25-收藏夹智能整理.md §3-4）：
/// 逐项指派（书签=标签页、文件夹=分组，实测零错组的协议）、打标签、P5 同构的记忆层、
/// 训练信号（接受/否决/纠正）的 JSONL 形状。
struct BookmarkOrganizeTests {
    // MARK: - 逐项指派请求

    @Test func promptCarriesPriorsItemsAndAnswerContract() {
        let items = [
            BookmarkOrganize.Item(id: UUID(), title: "刺猬索尼克3 观后感", host: "movie.douban.com"),
            BookmarkOrganize.Item(id: UUID(), title: "东京五日行程表", host: "travel.example"),
        ]
        let priors = [BookmarkOrganize.Prior(title: "AI 笔记", folder: "AI整理/")]
        let r = BookmarkOrganize.request(items: items, priors: priors, folderNames: ["影评/", "旅行/"])!
        #expect(r.prompt.contains("把以下书签逐条归类"))
        #expect(r.prompt.contains("已有文件夹先复用其名"))
        #expect(r.prompt.contains("「AI 笔记」→ AI整理/"))
        #expect(r.prompt.contains("0: 刺猬索尼克3 观后感"))
        #expect(r.prompt.contains("1: 东京五日行程表"))
        #expect(r.prompt.contains(#"只输出 JSON：{"items""#))
        #expect(r.prompt.contains("影评/")) // 已有文件夹清单，精确复用
    }

    @Test func requestFitsBytesAndReturnsNilWhenNothingFits() {
        let long = String(repeating: "长", count: 400)
        let items = (0..<8).map { BookmarkOrganize.Item(id: UUID(), title: long + "\($0)", host: "h") }
        // 每条标题先被 160 B 裁剪，再计字节：600 B 上限装下约 3 条。
        let r = BookmarkOrganize.request(items: items, priors: [], folderNames: [], maximumBytes: 600)!
        #expect(r.items.count < 8 && !r.items.isEmpty, "装不下的条目留在请求外（下一轮再问）")
        let tiny = BookmarkOrganize.request(items: [BookmarkOrganize.Item(id: UUID(), title: long, host: "h")],
                                            priors: [], folderNames: [], maximumBytes: 100)
        #expect(tiny == nil, "连一条都放不下：本轮没有请求")
    }

    // MARK: - 回答解析（逐条、宽容但有序）

    @Test func assignmentsParseIdsFoldToUUIDsAndDeduplicate() {
        let a = UUID(), b = UUID(), c = UUID()
        let ids = [a, b, c]
        let answer = #"{"items":[{"i":2,"folder":" 工具/ "},{"i":0,"folder":"影评/"},{"i":2,"folder":"重复/"},{"i":9,"folder":"越界/"}]}"#
        let out = BookmarkOrganize.assignments(answer, ids: ids)
        #expect(out.count == 2, "越界的 i 丢弃、重复的 i 首个胜出")
        #expect(out[0].id == c && out[0].folder == "工具/")
        #expect(out[1].id == a && out[1].folder == "影评/")
    }

    @Test func assignmentsTolerateMarkdownFenceAndGarbage() {
        let ids = [UUID()]
        let fenced = "```json\n{\"items\":[{\"i\":0,\"folder\":\"影评/\"}]}\n```"
        #expect(BookmarkOrganize.assignments(fenced, ids: ids).count == 1)
        #expect(BookmarkOrganize.assignments("不是 JSON", ids: ids).isEmpty)
        #expect(BookmarkOrganize.assignments("{\"items\":[]}", ids: ids).isEmpty)
    }

    // MARK: - 计划：精确匹配归入已有文件夹，其余为新文件夹

    @Test func planJoinsExactMatchesAndGroupsNewFolders() {
        let f1 = UUID(), f2 = UUID()
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let out = BookmarkOrganize.assignments(
            #"{"items":[{"i":0,"folder":"影评/"},{"i":1,"folder":" 影评/"},{"i":2,"folder":"旅行/"},{"i":3,"folder":"影评"}]}"#,
            ids: [a, b, c, d])
        let plan = BookmarkOrganize.plan(assignments: out, existingFolders: [(f1, "影评/"), (f2, "旅行/")])
        #expect(plan.joins[f1] == [a, b, d], "大小写与尾部斜杠都算精确匹配（归一化后）")
        #expect(plan.joins[f2] == [c])
        #expect(plan.newFolders.isEmpty)
    }

    @Test func planGroupsUnknownFoldersByNameAndDropsEmpty() {
        let a = UUID(), b = UUID()
        let out = BookmarkOrganize.assignments(
            #"{"items":[{"i":0,"folder":"工具/视频/"},{"i":1,"folder":""}]}"#, ids: [a, b])
        let plan = BookmarkOrganize.plan(assignments: out, existingFolders: [])
        #expect(plan.newFolders.count == 1 && plan.newFolders[0].name == "工具/视频/" && plan.newFolders[0].ids == [a])
        #expect(plan.joins.isEmpty, "空文件夹名丢弃（该条不指派）")
    }

    // MARK: - 打标签（W5-a）

    @Test func tagPromptPrefersLibraryAndPeers() {
        let r = BookmarkTags.request(title: "视频剪辑软件对比", library: ["工具", "剪辑"], peers: [("FCPX 实测", ["工具"])])!
        #expect(r.prompt.contains("已有标签库优先"))
        #expect(r.prompt.contains("工具"))
        #expect(r.prompt.contains("FCPX 实测"))
        #expect(r.prompt.contains(#"{"tags""#))
    }

    @Test func tagParseClampsToFourStripsHashAndDeduplicates() {
        let out = BookmarkTags.parse(##"{"tags":["#工具","#剪辑","剪辑","灵感","","  ","长"]}"##)
        #expect(out == ["工具", "剪辑", "灵感", "长"], "去 #、去重、去空、最多 4 个")
        #expect(BookmarkTags.parse("垃圾").isEmpty)
        #expect(BookmarkTags.parse(#"{"tags":[]}"#).isEmpty)
    }

    // MARK: - 记忆层（P5 同构：接受即记录、⌘Z 即收回）

    @Test func memoryRecordsNewestFirstWithCapAndRetract() {
        var m = BookmarkMemory()
        for n in 0..<50 { m.record(title: "书签\(n)", folder: "夹\(n % 7)") }
        #expect(m.entries.count == BookmarkMemory.cap)
        #expect(m.entries[0].title == "书签49", "最新在前")
        m.retract(titles: ["书签49", "书签48"])
        #expect(!m.entries.contains { $0.title == "书签49" || $0.title == "书签48" })
    }

    @Test func memoryPersistsRoundTrip() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bm-\(UUID().uuidString)")
        var m = BookmarkMemory()
        m.record(title: "AI 笔记", folder: "AI整理/")
        m.save(to: dir)
        let back = BookmarkMemory.load(directory: dir)
        #expect(back.entries == m.entries)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - 训练信号（W5-c：接受=正例、否决=负例、纠正=最强）

    @Test func signalJSONLRoundTrip() {
        let lines = [
            BookmarkOrganize.Signal.accepted(title: "刺猬索尼克3 观后感", folder: "影评/"),
            BookmarkOrganize.Signal.rejected(title: "东京五日行程表", folder: "影评/"),
            BookmarkOrganize.Signal.corrected(title: "视频剪辑对比", folder: "工具/", from: "影评/"),
        ]
        let jsonl = lines.map(\.jsonl).joined(separator: "\n")
        let back = jsonl.split(separator: "\n").compactMap { BookmarkOrganize.Signal(jsonl: String($0)) }
        #expect(back == lines)
        #expect(jsonl.contains("\"kind\":\"accepted\""))
    }
}
