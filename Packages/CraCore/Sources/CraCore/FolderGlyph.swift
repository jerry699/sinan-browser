import Foundation

/// 收藏夹文件夹的类别字形（2026-12-03 用户建议：用代表类型的小图标统一显示文件夹的
/// 类型，替代千篇一律的文件夹字形）。纯关键词 + 域名匹配——零模型调用、零网络、
/// 确定性（流畅度铁律：显示路径不碰任何重资源）。
///
/// 判定链：夹名关键词（越具体越靠前）→ 子书签域名兜底（"团长资源"这类看不出类别
/// 的名字靠内容救）→ 回退通用 folder 字形。拉丁关键词走词界匹配："mail" 里的
/// "ai" 不得命中 AI 类；CJK 直接 contains。
public enum FolderGlyph {
    /// 夹名（+ 子书签 URL 兜底）→ SF Symbol 名。
    public static func symbol(forTitle title: String, childURLs: [String] = []) -> String {
        let text = title.lowercased()
        for rule in rules where rule.keywords.contains(where: { hit(text, $0) }) {
            return rule.symbol
        }
        let hosts = childURLs.compactMap { URL(string: $0)?.host()?.lowercased() }.joined(separator: " ")
        if !hosts.isEmpty {
            for rule in domainRules where rule.keywords.contains(where: { hit(hosts, $0) }) {
                return rule.symbol
            }
        }
        return "folder"
    }

    struct Rule {
        let keywords: [String]
        let symbol: String
    }

    /// 夹名规则，按序命中即返回。
    static let rules: [Rule] = [
        Rule(keywords: ["ai", "gpt", "llm", "claude", "anthropic", "deepseek", "gemini", "copilot",
                        "模型", "提示词", "prompt", "人工智能", "机器学习", "大模型"],
             symbol: "cpu"),
        Rule(keywords: ["搜索", "search", "秘塔", "引擎"], symbol: "magnifyingglass"),
        Rule(keywords: ["邮件", "邮箱", "mail", "gmail", "outlook", "inbox", "smtp"], symbol: "envelope"),
        Rule(keywords: ["账号", "帐号", "account", "登录", "注册", "sign"], symbol: "person.crop.circle"),
        Rule(keywords: ["twitter", "tweet", "微博", "微信", "weibo", "社交", "social", "reddit",
                        "mastodon", "动态"], symbol: "bubble.left.and.bubble.right"),
        Rule(keywords: ["视频", "video", "电影", "movie", "影视", "youtube", "bilibili", "b站",
                        "netflix", "追剧"], symbol: "film"),
        Rule(keywords: ["音乐", "music", "spotify", "网易云", "播客", "podcast"], symbol: "music.note"),
        Rule(keywords: ["code", "github", "gitlab", "开发", "编程", "console", "sdk", "终端",
                        "terminal", "编译", "部署", "运维"], symbol: "chevron.left.forwardslash.chevron.right"),
        Rule(keywords: ["文档", "doc", "笔记", "note", "notion", "wiki", "学习", "教程", "手册",
                        "指南", "book"], symbol: "book"),
        Rule(keywords: ["新闻", "news", "资讯", "日报", "周刊", "头条"], symbol: "newspaper"),
        Rule(keywords: ["购物", "shop", "淘宝", "京东", "amazon", "商城", "比价"], symbol: "cart"),
        Rule(keywords: ["云", "cloud", "网盘", "drive", "dropbox", "同步"], symbol: "cloud"),
        Rule(keywords: ["银行", "金融", "支付", "理财", "财", "账单", "pay", "bank"], symbol: "banknote"),
        Rule(keywords: ["日历", "calendar", "会议", "meeting", "日程"], symbol: "calendar"),
        Rule(keywords: ["地图", "map", "旅行", "travel", "航班", "酒店"], symbol: "map"),
        Rule(keywords: ["游戏", "game", "steam"], symbol: "gamecontroller"),
        Rule(keywords: ["菜谱", "recipe", "外卖", "食谱", "food"], symbol: "fork.knife"),
        Rule(keywords: ["健康", "health", "医疗", "医", "健身"], symbol: "heart"),
    ]

    /// 子书签域名兜底：夹名没有信号时看内容。
    static let domainRules: [Rule] = [
        Rule(keywords: ["github", "gitlab", "stackoverflow", "npmjs", "developer"], symbol: "chevron.left.forwardslash.chevron.right"),
        Rule(keywords: ["mail.google", "gmail", "outlook", "mail."], symbol: "envelope"),
        Rule(keywords: ["twitter", "weibo", "reddit", "mastodon"], symbol: "bubble.left.and.bubble.right"),
        Rule(keywords: ["youtube", "bilibili", "netflix", "vimeo"], symbol: "film"),
        Rule(keywords: ["taobao", "jd.com", "amazon", "tmall"], symbol: "cart"),
        Rule(keywords: ["notion", "yuque", "feishu", "docs.google", "confluence"], symbol: "book"),
        Rule(keywords: ["openai", "anthropic", "deepseek", "huggingface", "modelscope"], symbol: "cpu"),
    ]

    /// 拉丁词要求词界（前后都不是 ASCII 字母）；其余（CJK/混合）直接 contains。
    static func hit(_ text: String, _ keyword: String) -> Bool {
        let k = keyword.lowercased()
        let asciiWord = !k.isEmpty && k.unicodeScalars.allSatisfy { $0.value >= 97 && $0.value <= 122 }
        guard asciiWord else { return text.contains(k) }
        var start = text.startIndex
        while let r = text.range(of: k, range: start..<text.endIndex) {
            let beforeOK = r.lowerBound == text.startIndex || !isAsciiLetter(text[text.index(before: r.lowerBound)])
            let afterOK = r.upperBound == text.endIndex || !isAsciiLetter(text[r.upperBound])
            if beforeOK && afterOK { return true }
            start = r.upperBound
        }
        return false
    }

    private static func isAsciiLetter(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
    }
}
