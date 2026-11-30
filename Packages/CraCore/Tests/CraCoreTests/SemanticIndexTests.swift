import CraCore
import Testing


/// W5 性能修复（2026-11-29，打字卡顿）：versionsByURL 预建字典替代每条历史的线性扫。
@Suite struct SemanticIndexVersionsTests {
    @Test func versionsByURLReflectsUpsertAndRemove() {
        var idx = SemanticIndex(modelID: "m")
        idx.upsert(SemanticDocument(url: "https://a", title: "A", vector: [1, 0], textVersion: 1))
        idx.upsert(SemanticDocument(url: "https://b", title: "B", vector: [0, 1]))
        #expect(idx.versionsByURL["https://a"] ?? nil == 1)
        #expect(idx.versionsByURL["https://b"] ?? nil == nil, "没版本的文档版本是 nil（待重建）")
        idx.upsert(SemanticDocument(url: "https://a", title: "A2", vector: [1, 1], textVersion: 2))
        #expect(idx.versionsByURL["https://a"] ?? nil == 2)
        idx.remove(urls: ["https://b"])
        #expect(idx.versionsByURL["https://b"] == nil)
        #expect(idx.versionsByURL.count == 1)
    }
}
