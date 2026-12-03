import CraCore
import SwiftUI

/// W5 预览卡（docs/W5-DESIGN-2026-11-25 §二②）：一行一个散书签，AI 的建议夹 + 逐行
/// 「不整理 / 归入某夹」。用户的每次选择在 Apply 时变成移动 + 训练信号（✓/✕/纠正）。
struct W5OrganizeView: View {
    struct Row: Identifiable {
        let id: UUID
        let title: String
        let suggestion: String?
    }
    /// 重复收藏组（每组保留第一个，其余可清除——W5 设计稿 §一）。
    struct DuplicateGroup: Identifiable {
        let id: UUID
        let title: String
        let count: Int
    }
    /// 管理模式的一行（2026-12-03）：没有散书签时列出已有文件夹供解散——解散 = 子书签
    /// 回顶层直接访问。之前无散书签只弹一句 toast，用户感知就是"整理功能没了"。
    struct ManagedFolder: Identifiable {
        let id: UUID
        let name: String
        let count: Int
    }

    let rows: [Row]
    let folderNames: [String]
    /// 加载态：点击入口的瞬间就弹面板（模型分析数秒），结果到了原面板刷新。
    var isLoading = false
    var duplicates: [DuplicateGroup] = []
    var onRemoveDuplicates: ((UUID) -> Void)? = nil
    /// 每行的结论：nil = ✕ 不整理；字符串 = 归入该夹（与建议相同 = ✓，不同 = 纠正）。
    @State var choices: [UUID: String?]
    /// 行内自定义文件夹名编辑（"新建文件夹…"触发行）。
    @State private var editingRow: UUID?
    @State private var customName: String = ""
    var manageFolders: [ManagedFolder] = []
    var onDissolve: ((UUID) -> Void)? = nil
    var onDissolveAll: (() -> Void)? = nil
    let onApply: ([UUID: String?]) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("Organize Favorites")).font(.system(size: 14, weight: .semibold))
            if isLoading {
                Spacer()
                HStack(spacing: 10) {
                    ProgressView().controlSize(.regular)
                    Text(L10n.tr("Analyzing your favorites…")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Spacer()
            } else {
            // 统一面板（2026-12-03 用户定稿）：整理行与「解散」一节同屏——不再分模式，
            // 「整理」入口永远在，「解散」就在面板里，看得见。
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !rows.isEmpty {
                        Text(L10n.tr("AI only suggests — confirm row by row, then apply once. ⌘Z undoes."))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        ForEach(rows) { row in
                            rowView(row)
                        }
                        Text(L10n.tr("Folders the model invents end in / and are created on apply."))
                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                    if !manageFolders.isEmpty {
                        HStack {
                            Text("文件夹").font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text("解散 = 书签回顶层、恢复直接访问")
                                .font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                        ForEach(manageFolders) { f in
                            HStack(spacing: 8) {
                                Image(systemName: "folder").font(.system(size: 10)).foregroundStyle(.secondary)
                                    .frame(width: 14)
                                Text(f.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                                Text("\(f.count) 个").font(.system(size: 10)).foregroundStyle(.tertiary)
                                Spacer(minLength: 8)
                                Button("解散") { onDissolve?(f.id) }
                                    .controlSize(.small)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    duplicatesSection
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                if !manageFolders.isEmpty {
                    Button("解散全部") { onDissolveAll?() }
                        .controlSize(.small)
                }
                Spacer()
                if rows.isEmpty {
                    Button("完成") { onCancel() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(L10n.tr("Cancel")) { onCancel() }
                        .keyboardShortcut(.cancelAction)
                    Button(L10n.tr("Apply")) { onApply(choices) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(decisions.values.allSatisfy { $0 == nil })
                }
            }
            }
        }
        .padding(16)
        .frame(width: 430, height: 480)
    }

    @ViewBuilder private var duplicatesSection: some View {
        if !duplicates.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr("Duplicate favorites")).font(.system(size: 12, weight: .semibold))
                ForEach(duplicates) { group in
                    HStack {
                        Image(systemName: "square.on.square").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(String(format: L10n.tr("%@ ×%d — remove extras, keep the first"), group.title, group.count))
                            .font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if let onRemove = onRemoveDuplicates {
                            Button(L10n.tr("Remove extras")) { onRemove(group.id) }
                                .controlSize(.small)
                        }
                    }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
        }
    }

    /// 每行的最终决策：nil 选择 = ✕；与建议一致 = ✓；不同 = 纠正（用户的词进记忆）。
    private var decisions: [UUID: W5FavoritesService.W5Decision] {
        var out: [UUID: W5FavoritesService.W5Decision] = [:]
        for row in rows {
            guard let chosen = choices[row.id] ?? nil, !chosen.isEmpty else { out[row.id] = .reject; continue }
            out[row.id] = chosen == row.suggestion ? .accept : .correct(chosen)
        }
        return out
    }

    @ViewBuilder private func rowView(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: "bookmark").font(.system(size: 10)).foregroundStyle(.secondary)
                    .frame(width: 14)
                Text(row.title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if row.suggestion != nil {
                    Text(L10n.tr("AI suggests")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                choiceMenu(row).frame(width: 150)
            }
            .padding(.vertical, 2)
            if editingRow == row.id {
                HStack(spacing: 6) {
                    TextField(L10n.tr("New folder name"), text: $customName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .frame(width: 180)
                        .onSubmit { commitCustom(row) }
                    Button(L10n.tr("OK")) { commitCustom(row) }
                        .controlSize(.small)
                    Button(L10n.tr("Cancel")) { editingRow = nil }
                        .controlSize(.small)
                }
                .padding(.leading, 22)
            }
        }
    }

    private func commitCustom(_ row: Row) {
        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { editingRow = nil; return }
        choices[row.id] = name
        editingRow = nil
    }

    /// 每行的选择器：不整理 / 建议夹 / 任何已有夹。选择与建议一致 = ✓，不同 = 纠正。
    @ViewBuilder private func choiceMenu(_ row: Row) -> some View {
        let chosen = choices[row.id] ?? nil
        Menu {
            Button(L10n.tr("Don't organize")) { choices[row.id] = nil }
            if let suggestion = row.suggestion {
                Button("\(L10n.tr("AI suggests")) \(suggestion)") { choices[row.id] = suggestion }
            }
            ForEach(folderNames, id: \.self) { name in
                if name != row.suggestion {
                    Button(name) { choices[row.id] = name }
                }
            }
            Divider()
            Button("新建文件夹…") {
                editingRow = row.id
                customName = ""
            }
        } label: {
            Text(chosen ?? L10n.tr("Don't organize"))
                .font(.system(size: 11))
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(chosen == nil ? Color.secondary : Color.primary)
        }
        .menuStyle(.borderedButton).fixedSize()
    }
}

extension W5OrganizeView {
    static var loading: W5OrganizeView {
        .init(rows: [], folderNames: [], isLoading: true, choices: [:], onApply: { _ in }, onCancel: {})
    }
}

/// The sheet: an AppKit panel hosting the SwiftUI preview card, as the space editor does.
@MainActor
enum W5OrganizeSheet {
    static func present(rows: [W5OrganizeView.Row], folderNames: [String], in window: NSWindow,
                        duplicates: [W5OrganizeView.DuplicateGroup] = [],
                        onRemoveExtras: ((UUID) -> Void)? = nil,
                        onApply: @escaping ([UUID: String?]) -> Void, onCancel: @escaping () -> Void) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 500),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = L10n.tr("Organize Favorites")
        // 默认不归档：预览卡每行从「不整理」出发（2026-12-03 用户定稿）。
        var choices: [UUID: String?] = [:]
        for r in rows { choices[r.id] = nil }
        let view = W5OrganizeView(rows: rows, folderNames: folderNames,
                                  onRemoveDuplicates: onRemoveExtras, choices: choices,
                                  onApply: { window.endSheet(panel); onApply($0) },
                                  onCancel: { window.endSheet(panel); onCancel() })
        panel.contentView = NSHostingView(rootView: view)
        window.beginSheet(panel)
        return panel
    }
}
