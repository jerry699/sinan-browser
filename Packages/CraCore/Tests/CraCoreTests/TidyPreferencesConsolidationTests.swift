import CraCore
import Foundation
import Testing

/// 司南（fork，0.3.14 整理记忆归并）：近似组名的归并建议 + 组改名跟随（含域规则）。
struct TidyPreferencesConsolidationTests {
    private func prefs(_ pairs: [(title: String, group: String, pinned: Bool?)]) -> TidyPreferences {
        var p = TidyPreferences()
        for pair in pairs {
            p.record([(title: pair.title, group: pair.group)])
            if pair.pinned == true, let i = p.entries.firstIndex(where: { $0.title == pair.title }) {
                p.entries[i].pinned = true
            }
        }
        return p
    }

    @Test func consolidationSuggestions() {
        let p = prefs([("B站 day8 骑行", "视频平台", true), ("B站 day9 骑行", "视频平台", nil),
                       ("网盘 01.mp4", "视频与娱乐", nil), ("网盘 day7 视频", "视频观看", nil),
                       ("域名控制台", "域名控制台", nil), ("域名账单页", "域名支付成功页", nil),
                       ("订单页", "个人应用", nil)])
        let got = p.consolidationSuggestions()
        // 视频簇：规范名 = 视频平台（唯一 pinned）；域名簇：同条目按字典序取 域名控制台。
        #expect(got.contains { $0.from == "视频与娱乐" && $0.to == "视频平台" && $0.entries == 1 })
        #expect(got.contains { $0.from == "视频观看" && $0.to == "视频平台" })
        #expect(got.contains { $0.from == "域名支付成功页" && $0.to == "域名控制台" })
        #expect(!got.contains { $0.to == "个人应用" }, "无近名的组不出建议")
        #expect(got.count == 3)
    }

    @Test func remapFollowsDomainsToo() {
        var p = TidyPreferences()
        p.recordMove(url: "https://pan.baidu.com/s/1", title: "网盘 01", group: "视频与娱乐", confirmed: true)
        p.recordMove(url: "https://pan.baidu.com/s/2", title: "网盘 02", group: "视频与娱乐", confirmed: true)
        #expect(p.rule(forHost: "pan.baidu.com") == "视频与娱乐")
        p.remapGroup(old: "视频与娱乐", new: "视频平台")
        #expect(p.rule(forHost: "pan.baidu.com") == "视频平台", "域规则跟随改名（12-30 发现 remapGroup 只重映射了标题条目）")
        #expect(p.entries.allSatisfy { $0.group == "视频平台" })
    }
}
