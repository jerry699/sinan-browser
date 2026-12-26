import AppKit
import SwiftUI

struct PrivacyPane: View {
    @Environment(SidebarStore.self) private var store
    let actions: SettingsActions
    @Bindable var blockLists: BlockListsSheetState
    private let uBlockOrigin = UBlockOriginInstall.shared

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsHeader(L10n.tr("Content blocking"))
            SettingsFeatureCard {
                // Not in Arc: Cra's own lists, or uBlock Origin (AdBlocker). Never both on a page.
                SettingsPlainRow("Ad blocker",
                                   detail: store.settings.adBlocker == .cra
                                       ? L10n.tr("Cra’s own lists, on every page.")
                                       : L10n.tr("Cra’s lists still block on pages in Safari’s engine, where uBlock Origin can’t run."),
                                   trailing: {
                    Picker(L10n.tr("Ad blocker"), selection: $store.settings.adBlocker) {
                        Text(verbatim: "Cra").tag(AdBlocker.cra)
                        Text(verbatim: "uBlock Origin").tag(AdBlocker.uBlockOrigin)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                })
                SettingsCardDivider()
                if store.settings.adBlocker == .uBlockOrigin {
                    // One row for whatever is installed: Install fetches its package and hands it to Chrome's installer
                    // (UBlockOriginInstall), and the Web Store's old copy is offered the one that updates.
                    SettingsPlainRow("uBlock Origin", detail: uBlockOriginDetail, trailing: {
                        switch uBlockOrigin.copies {
                        case .none:
                            installButton(L10n.tr("Install…")) { uBlockOrigin.install(using: actions.installCrx) }
                        case .old:
                            dashboardButton(UBlockOrigin.webStoreID)
                            installButton(L10n.tr("Replace…")) { uBlockOrigin.replaceOldCopy(using: actions.installCrx) }
                        case .both:
                            dashboardButton(UBlockOrigin.webStoreID)
                            Button(L10n.tr("Remove Old Copy")) { uBlockOrigin.removeOldCopy(from: uBlockOrigin.profilesWithBoth) }
                        case .current:
                            dashboardButton(UBlockOrigin.extensionID)
                        }
                    })
                } else {
                    SettingsToggleRow("Block ads and trackers",
                                      detail: "Blocks known ad and tracker domains. Turn it off per site.",
                                      isOn: $store.settings.blocksAdsAndTrackers)
                    if store.settings.blocksAdsAndTrackers {
                        SettingsCardDivider()
                        SettingsPlainRow("Blocking",
                                           detail: store.settings.adBlockingLevel == .strict
                                               ? L10n.tr("Adds EasyList and EasyPrivacy. Catches more, breaks a page now and then.")
                                               : L10n.tr("Well-known ad servers and YouTube ads. Rarely breaks a page."),
                                           trailing: {
                            Picker(L10n.tr("Blocking"), selection: $store.settings.adBlockingLevel) {
                                Text(L10n.tr("Standard")).tag(AdBlockingLevel.standard)
                                Text(L10n.tr("Strict")).tag(AdBlockingLevel.strict)
                            }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                        })
                    }
                }
                SettingsCardDivider()
                // Arc: Settings ▸ General "Block Cookie Banners", off by default.
                SettingsToggleRow(L10n.tr("Block cookie banners"),
                                  detail: L10n.tr("Hides cookie banners from common consent tools."),
                                  isOn: $store.settings.blockCookieBanners)
                SettingsCardDivider()
                // Not in Arc: Cra's Chromium (fingerprinting-protection.patch).
                SettingsToggleRow(L10n.tr("Fingerprinting protection"),
                                  detail: L10n.tr("Adds faint noise to what fingerprinting sites read."),
                                  isOn: $store.settings.fingerprintingProtection)
                if SettingsGate.blockLists.isOpen(SettingsGate.State(settings: store.settings)) {
                    SettingsCardDivider()
                    SettingsPlainRow("Block lists",
                                       detail: L10n.tr("Pick lists one by one, add a list by its address or write your own filters.")
                                           + (BlockLists.shared.inUse.map { " " + BlockListCount.inUse(rules: $0.rules, lists: $0.lists) } ?? ""),
                                       trailing: { Button(L10n.tr("Advanced…")) { blockLists.isShown = true } })
                }
            }

            SettingsHeader(L10n.tr("Connection security")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow(L10n.tr("Always use secure connections"),
                                  detail: L10n.tr("Load pages over HTTPS, with a warning when a site can’t."),
                                  isOn: $store.settings.httpsOnly)
                SettingsCardDivider()
                SecureDNSRows(error: $dnsError, footnote: dnsFootnote)
            }
            if let dnsError { SettingsFootnote(dnsError).foregroundStyle(.red) }

            // 司南（fork）：上游 12-08 加的「Passkeys」一行不显示（评估单 C#3）——它要苹果批给上游 bundle id 的
            // 专项权限，源码构建的司南拿不到，未签名时这一行只会说明“这份不能用”。PasskeyAccessService 留着，自然降级。

            // GitHub #1311: Google Translate instead of Apple's on-device translation, Victor's yes (7 Dec 2026).
            SettingsHeader(L10n.tr("Translation")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow(L10n.tr("Translate with Google"),
                                  detail: L10n.tr("Faster, but sends the page’s text to Google."),
                                  isOn: $store.settings.translateWithGoogle)
            }

            SettingsHeader(L10n.tr("Data")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsPlainRow(L10n.tr("Clear browsing data"),
                                   detail: L10n.tr("Delete history, cookies and cache for this space’s profile."),
                                   trailing: { Button(L10n.tr("Clear…")) { actions.openURL(BrowsingDataClear.pageURL) } })
                // 司南（fork）不向上游上报：上游的「发送匿名数据 / 分享匿名使用统计 / 崩溃报告」三行不显示
                // （SharingService.mayReport 仅在 CRA_SHARING_ENDPOINT 指向本地测试服务器时为真，12-05 C#2、12-11 C#2）。
            }
        }
        .sheet(isPresented: $blockLists.isShown, onDismiss: { blockLists.draft = nil }) {
            BlockListsSheet(state: blockLists).environment(store)
        }
        // Another tab, or Settings closed: the sheet goes with the pane and stays away when it is back.
        .onDisappear { blockLists.isShown = false }
    }

    /// What is installed and what its button does, or why the last press didn't work.
    private var uBlockOriginDetail: String {
        if case .failed(let why) = uBlockOrigin.phase { return why }
        return switch uBlockOrigin.copies {
        case .none: L10n.tr("Not installed yet, so most pages have no ad blocking. Chrome asks before adding it.")
        case .old: L10n.tr("The Web Store’s copy no longer updates. Replacing it resets its settings: back them up first.")
        case .both: L10n.tr("The Web Store’s old copy is still here. Removing it deletes its settings: back them up first.")
        case .current: L10n.tr("Version \(uBlockOrigin.installed?.version ?? ""). Chrome updates it from uBlock Origin’s releases.")
        }
    }

    /// uBlock Origin's own settings page, which also backs them up.
    private func dashboardButton(_ id: String) -> some View {
        Button(L10n.tr("Settings…")) { actions.openURL("chrome-extension://\(id)/dashboard.html") }
    }

    @ViewBuilder
    private func installButton(_ title: String, action: @escaping () -> Void) -> some View {
        if uBlockOrigin.phase == .fetching { ProgressView().controlSize(.small) } else { Button(title, action: action) }
    }

    @State private var dnsError: String?
    @State private var showsBlockLists = false

    private var dnsFootnote: String? {
        let dns = SecureDNSSetting.shared
        guard let summary = dns.inEffect?.summary, !summary.isEmpty else { return nil }
        return dns.isManaged ? L10n.tr("Set by your organization. \(summary)") : summary
    }
}

/// Chromium's secure DNS setting (chrome://settings/security) as a menu, under "Always use
/// secure connections": the lookup before the page (#133). Custom adds a row for the template.
private struct SecureDNSRows: View {
    @Binding var error: String?
    /// What the current setting does, or that the organization sets it.
    let footnote: String?
    private let dns = SecureDNSSetting.shared
    @State private var editingCustom = false
    @State private var customText = ""

    var body: some View {
        SettingsPlainRow("DNS over HTTPS",
                         detail: footnote ?? L10n.tr("Encrypted lookups of site addresses."),
                         trailing: { EmptyView() }) {
            DNSProviderMenu(choice: choice)            .fixedSize()
            .disabled(dns.prefs == nil || dns.isManaged)
            .onAppear { dns.refresh() }
            .onChange(of: liveCustom, initial: true) { if let liveCustom { customText = liveCustom } }
        }
        if showsCustom {
            SettingsCardDivider()
            SettingsCardRow {
                TextField(L10n.tr("Custom provider"), text: $customText, prompt: Text("https://dns.example/dns-query{?dns}"))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit(saveCustom)
                    .disabled(dns.isManaged)
            } trailing: {
                Button(L10n.tr("Use"), action: saveCustom)
                    .disabled(dns.isManaged || customText.trimmingCharacters(in: .whitespacesAndNewlines) == liveCustom)
            }
        }
    }

    private var current: SecureDNSChoice { dns.prefs?.choice ?? .automatic }
    private var liveCustom: String? { current == .custom ? dns.prefs?.templates : nil }
    private var showsCustom: Bool { editingCustom || current == .custom }

    private var choice: Binding<SecureDNSChoice> {
        Binding(get: { editingCustom ? .custom : current }, set: { new in
            error = nil
            if new == .custom {
                if !showsCustom { customText = "" }
                editingCustom = true
                return
            }
            editingCustom = false
            if let prefs = SecureDNSPrefs(new), !dns.apply(prefs) { error = L10n.tr("Cra couldn’t change secure DNS.") }
        })
    }

    private func saveCustom() {
        guard let prefs = SecureDNSPrefs(.custom, custom: customText) else {
            error = L10n.tr("Enter one or more https:// templates, like https://dns.example/dns-query{?dns}.")
            return
        }
        error = nil
        if dns.apply(prefs) {
            editingCustom = false
            customText = prefs.templates
        } else {
            error = L10n.tr("Cra couldn’t change secure DNS.")
        }
    }
}
