import Foundation

import Darwin

/// 老机分档（流畅度铁律 §9 的硬件维度，2026-12-01）。
///
/// 司南的一等公民包括老 Intel Mac（用户原则："流畅度是浏览的第一位"）。同一套功能在
/// 不同档位用不同的**资源预算**，而不是砍功能——分级的是预算，不是能力：
/// - 高档（≥8 核且 ≥16GB）：全量预算，响应最灵敏
/// - 中档（6 核 16GB，用户的 2018 i7 一档）：去抖加大一档、嵌入 2 线程
/// - 低档（≤8GB 或 ≤4 核）：去抖再大、嵌入 1 线程、查询行数减半——保交互，
///   智能结果晚一点到
///
/// 上游的每键 Chromium 历史查库（#730）在现代 Apple Silicon 上无感，在 Intel 老机
/// 上是持续的资源占用——这正是本分档要解决的第一个场景。
@MainActor
enum HardwareTier {
    enum Tier: String, Sendable { case high, mid, low }

    static let tier: Tier = {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let memGB = Int(ProcessInfo.processInfo.physicalMemory / (1 << 30))
        if memGB <= 8 || cores <= 4 { return .low }
        if cores >= 8 && memGB >= 16 { return .high }
        return .mid
    }()

    /// 命令栏 Chromium 历史查库去抖（毫秒）。
    static var historyDebounceMs: Int {
        switch tier { case .high: return 300; case .mid: return 450; case .low: return 650 }
    }

    /// 语义查询去抖（毫秒）。
    static var semanticDebounceMs: Int {
        switch tier { case .high: return 400; case .mid: return 500; case .low: return 700 }
    }

    /// 查询嵌入线程数：高档 2（低延迟优先），中低档 1（把核留给 UI 与渲染）。
    static var embedThreads: Int32 {
        switch tier { case .high: return 2; case .mid: return 1; case .low: return 1 }
    }

    /// Chromium 历史单次查询行数上限。
    static var historyMaxResults: Int {
        switch tier { case .high: return 30; case .mid: return 24; case .low: return 16 }
    }

    /// L1（内存历史，1241 条预计算干草）足够时的 L2 查库免触发阈值：命令栏里
    /// 历史/归档行已见这么多就不动库（两级历史召回，docs/HARDWARE-TIERS.md）。
    static var l1SufficientRows: Int { 4 }
}
