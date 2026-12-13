import SwiftUI

/// Settings ▸ Max ▸ Notify Me's list of watched pages: each with what it looks for, how often, and how the last check
/// went (PageWatchStatus), and Check Now, Edit and Remove. Editing happens in the row, since a popover has no page
/// to hang from here.
struct NotifyMeWatchList: View {
    private var service: PageWatchService { PageWatchService.shared }
    @State private var editing: UUID?
    @State private var draftLookFor = ""
    @State private var draftInterval: PageWatchInterval = .daily

    var body: some View {
        let watches = service.watches.watches
        if !watches.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SettingsHeader(L10n.tr("Watched Pages"))
                SettingsCard {
                    // The minute only keeps "2 minutes ago" from going stale; the checks themselves don't depend on it.
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        VStack(spacing: 0) {
                            ForEach(Array(watches.enumerated()), id: \.element.id) { index, watch in
                                if index > 0 { SettingsCardDivider() }
                                if editing == watch.id { editor(watch) } else { row(watch, now: context.date) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ watch: PageWatch, now: Date) -> some View {
        let checking = service.checkingID == watch.id
        return SettingsCardRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(PageWatchStatus.name(watch)).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                Text("\(L10n.tr(PageWatchStatus.lookFor(watch))) · \(L10n.tr(watch.interval.title))")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                if checking {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 12, height: 12)
                        Text(L10n.tr("Checking…")).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                } else {
                    Text(WatchLine.text(watch, now: now))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .accessibilityElement(children: .combine)
        } trailing: {
            HStack(spacing: 6) {
                Button(L10n.tr("Check Now")) { service.checkNow(id: watch.id) }.disabled(checking)
                Button(L10n.tr("Edit")) {
                    draftLookFor = watch.lookFor
                    draftInterval = watch.interval
                    editing = watch.id
                }
                Button(L10n.tr("Remove")) { service.remove(id: watch.id) }
            }
            .controlSize(.small)
        }
    }

    private func editor(_ watch: PageWatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(PageWatchStatus.name(watch)).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
            TextField(L10n.tr("What should Cra look for?"), text: $draftLookFor)
                .textFieldStyle(.roundedBorder)
                .onChange(of: draftLookFor) { _, text in
                    if text.count > PageWatch.maximumLookForLength { draftLookFor = String(text.prefix(PageWatch.maximumLookForLength)) }
                }
                .onSubmit { save(watch) }
            Text(L10n.tr("Leave empty to be told about any change.")).font(.system(size: 11)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Picker(L10n.tr("Frequency"), selection: $draftInterval) {
                    ForEach(PageWatchInterval.allCases, id: \.self) { Text(L10n.tr($0.title)).tag($0) }
                }
                .labelsHidden().fixedSize()
                Spacer(minLength: 8)
                Button(L10n.tr("Cancel")) { editing = nil }
                Button(L10n.tr("Done")) { save(watch) }.keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, SettingsMetrics.cardRowInset)
        .padding(.vertical, 10)
    }

    private func save(_ watch: PageWatch) {
        service.edit(id: watch.id, lookFor: draftLookFor, interval: draftInterval)
        editing = nil
    }
}

/// 司南（fork）：列表里那一行状态。上游 PageWatchStatus.line 在 CraCore 里用英文拼（时间也是 "2 hours ago"），
/// 中文界面在这里按同样的事实另拼一遍；英文界面照旧用上游的。
private enum WatchLine {
    static func text(_ watch: PageWatch, now: Date) -> String {
        guard L10n.language != "en" else { return PageWatchStatus.line(for: watch, now: now) }
        guard let checked = watch.lastCheckedAt else { return L10n.tr("Not checked yet") }
        let when = age(checked, now: now)
        guard let event = watch.lastEvent else { return L10n.tr("Checked %@: now watching", when) }
        let at = age(event.checkedAt, now: now)
        switch event.outcome {
        case .unchanged:
            return L10n.tr("Checked %@: no change", at)
        case .matched:
            // PageWatch.oneLine is CraCore's own: the summary on one line.
            let summary = event.summary.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") } ?? ""
            return summary.isEmpty ? L10n.tr("Matched %@", at) : L10n.tr("Matched %@: %@", at, summary)
        case .changed:
            return watch.watchesAnyChange ? L10n.tr("Changed %@, only in small details", at) : L10n.tr("Changed %@, not what you asked for", at)
        case .failed:
            return failure(event.reason) + " " + at
        }
    }

    private static func failure(_ reason: PageWatchFailure?) -> String {
        switch reason {
        case .load, nil: return L10n.tr("Couldn't load the page")
        case .signIn: return L10n.tr("The page asked to sign in")
        case .errorStatus: return L10n.tr("The page answered with an error")
        case .notAllowed: return L10n.tr("The page led somewhere Cra doesn't watch")
        case .model: return L10n.tr("Couldn't judge a change")
        case .timeout: return L10n.tr("The check took too long")
        }
    }

    /// “刚刚”“昨天”“3 小时前”：按界面的语言说。
    static func age(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return L10n.tr("just now") }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .full
        f.dateTimeStyle = .named
        return f.localizedString(for: date, relativeTo: now)
    }
}
