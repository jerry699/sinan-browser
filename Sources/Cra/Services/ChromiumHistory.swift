import CraCEF
import Foundation

/// The command bar's search of the profile's whole Chromium history (#730, CraCore ChromiumHistorySearch):
/// one engine search per keystroke, its answer kept until the bar closes. While a query's answer loads,
/// the previous one stays, scored against the new text, so the rows don't empty and refill per letter.
@MainActor
final class ChromiumHistory {
    typealias Row = (entry: HistoryEntry, key: SuggestionEngine.Searchable)

    /// Answers by profile and query.
    private var answers: [String: [Row]] = [:]
    private var last: (profile: String, rows: [Row])?
    private var pending: String?

    /// The pages the engine found for `query` on `profile` that history.json doesn't suggest, or the last
    /// answer while this one loads.
    func rows(for query: String, profile: UUID?) -> [Row] {
        guard let q = ChromiumHistorySearch.query(for: query) else { return [] }
        let p = CommandBarProfileScope.key(profile)
        if let hit = answers["\(p)|\(q)"] { return hit }
        guard let last, last.profile == p, pending == "\(p)|\(q)" else { return [] }
        return last.rows
    }

    /// Asks the engine about `query`; `done` runs when its answer is in, to list again. `known`: the
    /// addresses the bar already suggests from history.json.
    /// Chromium 历史查询去抖（打字卡顿第六层，2026-12-01）：每次击键一个 DB 任务
    /// （GetTextMatchesWithAlgorithm 扫多年历史库，100-300ms/键，历史线程连续满载）
    /// ——是合并带来的每键成本（0.3.03 无此路径）。300ms 静默后的最终词才真正查库；
    /// 中间键靠 answers 缓存 + 关键字行即时返回，不受影响。
    private var fetchDebounce: DispatchWorkItem?

    func fetch(_ query: String, profile: UUID?, profilePath: String?, known: @escaping @MainActor () -> Set<String>,
               done: @escaping @MainActor () -> Void) {
        guard let q = ChromiumHistorySearch.query(for: query) else { return }
        let p = CommandBarProfileScope.key(profile)
        let key = "\(p)|\(q)"
        guard answers[key] == nil, pending != key else { return }
        fetchDebounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.pending == key else { return }
            CraCEFRuntime.searchHistory(q, profilePath: profilePath, maxCount: HardwareTier.historyMaxResults) { [weak self] found in
                MainActor.assumeIsolated {
                    // A search the bar no longer waits for (a newer letter, or the bar closed) is dropped.
                    guard let self, self.pending == key else { return }
                    self.pending = nil
                let pages = found.compactMap { ChromiumHistorySearch.Page(row: $0) }
                let entries = ChromiumHistorySearch.entries(pages, known: known(), profile: profile)
                let keys = SuggestionEngine.searchables(entries.map { ($0.title, $0.url) })
                let rows = Array(zip(entries, keys)).map { Row(entry: $0.0, key: $0.1) }
                    self.answers[key] = rows
                    self.last = (p, rows)
                    done()
                }
            }
        }
        // 主线程队列执行（work item 里的回调已包 MainActor）：按硬件档位的去抖后仍是要
        // 查的词才动库（老 Intel Mac 上这是每键一个全库扫描任务，分档详见 HardwareTier）。
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(HardwareTier.historyDebounceMs) / 1000,
                                      execute: item)
    }

    /// A page deleted from the bar (#779): it leaves the answers already in, so the rows don't bring it back
    /// before the next search. That search runs after the delete on the history thread, so it doesn't find it.
    func forget(_ url: String) {
        answers = answers.mapValues { $0.filter { $0.entry.url != url } }
        if let last { self.last = (last.profile, last.rows.filter { $0.entry.url != url }) }
    }

    /// The command bar opened or closed: history may have grown since.
    func reset() {
        answers = [:]
        last = nil
        pending = nil
    }
}
