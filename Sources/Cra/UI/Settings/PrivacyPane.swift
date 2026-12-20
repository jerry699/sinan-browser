import AppKit
import SwiftUI

struct PrivacyPane: View {
    @Environment(SidebarStore.self) private var store
    let actions: SettingsActions

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            SettingsHeader(L10n.tr("Content blocking"))
            SettingsFeatureCard {
                SettingsToggleRow(L10n.tr("Block ads and trackers"),
                                  detail: L10n.tr("Blocks known ad and tracker domains. Turn it off per site."),
                                  isOn: $store.settings.blocksAdsAndTrackers)
                if store.settings.blocksAdsAndTrackers {
                    SettingsCardDivider()
                    SettingsPlainRow(L10n.tr("Blocking"),
                                       detail: store.settings.adBlockingLevel == .strict
                                           ? "Adds EasyList and EasyPrivacy. Catches more, breaks a page now and then."
                                           : "Well-known ad servers and YouTube ads. Rarely breaks a page.",
                                       trailing: {
                        Picker(L10n.tr("Blocking"), selection: $store.settings.adBlockingLevel) {
                            Text(L10n.tr("Standard")).tag(AdBlockingLevel.standard)
                            Text(L10n.tr("Strict")).tag(AdBlockingLevel.strict)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    })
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
                SettingsCardDivider()
                SettingsPlainRow(L10n.tr("Block lists"),
                                   detail: L10n.tr("Pick lists one by one, add a list by its address or write your own filters.")
                                       + (BlockLists.shared.inUse.map { " " + BlockListCount.inUse(rules: $0.rules, lists: $0.lists) } ?? ""),
                                   trailing: { Button(L10n.tr("Advanced…")) { showsBlockLists = true } })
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
        .sheet(isPresented: $showsBlockLists) { BlockListsSheet().environment(store) }
    }

    @State private var dnsError: String?
    @State private var showsBlockLists = false

    private var dnsFootnote: String? {
        let dns = SecureDNSSetting.shared
        guard let setting = dns.inEffect, !setting.mode.isEmpty else { return nil }
        let summary = Self.dnsSummary(setting)
        return dns.isManaged ? L10n.tr("Your organization sets secure DNS. ") + summary : summary
    }

    /// 司南（fork）：SecureDNS.summary 拼了服务器名，CraCore 里查不了译文；这里按同样的事实用格式键再译，
    /// 英文界面仍得到上游的原句。
    private static func dnsSummary(_ setting: SecureDNS) -> String {
        let to = setting.servers.joined(separator: ", ")
        switch setting.mode {
        case "off": return L10n.tr("Lookups go in plain text to the network’s resolver.")
        case "secure":
            if setting.servers.isEmpty { return L10n.tr("No provider set, so pages can’t load. Choose one.") }
            return L10n.tr("Encrypted through %@. If it’s down, pages don’t load.", to)
        default:
            if setting.servers.isEmpty { return L10n.tr("System DNS uses the network’s own resolver, encrypted when it can.") }
            return L10n.tr("Encrypted through %@ when it answers, else the network’s resolver.", to)
        }
    }
}

/// Settings ▸ Privacy ▸ Block lists ▸ Advanced…: every list one by one (#507, #791), for people who know
/// them. The pane itself keeps one switch and Standard/Strict.
private struct BlockListsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.tr("Block lists")).font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 10)
            Divider()
            ScrollView { BlockListRows().padding(24) }
            Divider()
            HStack {
                Spacer()
                Button(L10n.tr("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 480)
    }
}

/// Catalog entries stay visible when switched off. A custom subscription stays until removed.
private struct BlockListRows: View {
    @Environment(SidebarStore.self) private var store
    private let lists = BlockLists.shared
    @State private var adding = false
    @State private var editingRules = false
    @State private var draft = ""
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(L10n.tr("Built-in lists"))
            SettingsFeatureCard {
                SettingsToggleRow(L10n.tr("AdAway"), detail: L10n.tr("Built in. Ad and tracker domains, in-app ads included."), isOn: $store.settings.adAwayEnabled) {
                    RuleCountLine(count: lists.builtInCounts["adaway"])
                }
                SettingsCardDivider()
                SettingsToggleRow(L10n.tr("Anudeep’s Blacklist"), detail: L10n.tr("Built in. Known advertising and tracking servers."), isOn: $store.settings.anudeepEnabled) {
                    RuleCountLine(count: lists.builtInCounts["anudeep"])
                }
            }
            SettingsHeader(L10n.tr("Filter lists")).padding(.top, 14)
            ForEach(DesktopFilterList.groups(selected: Set(store.settings.customBlocklists))) { group in
                FilterListGroupCard(title: group.category.title, selected: group.selectedCount, total: group.entries.count,
                                    isExpanded: [.ads, .tracking, .security].contains(group.category)) {
                    ForEach(group.entries) { list in
                        SettingsCardDivider()
                        listRow(list.address, name: list.name, detail: list.detail)
                    }
                }.padding(.bottom, 6)
            }
            SettingsFootnote(L10n.tr("Lists block third-party domains on the pages you visit."))
            HStack {
                SettingsHeader(L10n.tr("Manage lists"))
                Spacer()
                Button(L10n.tr("Update Enabled Lists")) { store.settings.customBlocklists.forEach { lists.fetch($0) } }
                    .disabled(store.settings.customBlocklists.isEmpty || !lists.fetching.isEmpty)
                Button(L10n.tr("Add List…")) { error = nil; text = ""; adding = true }.disabled(adding)
            }.padding(.top, 14)
            if !store.settings.customFilterAddresses.isEmpty || adding {
                SettingsHeader(L10n.tr("Your lists")).padding(.top, 14)
                SettingsFeatureCard {
                    ForEach(store.settings.customFilterAddresses, id: \.self) { address in
                        listRow(address, name: lists.cached[address]?.name ?? address, detail: address, removable: true)
                        if address != store.settings.customFilterAddresses.last || adding { SettingsCardDivider() }
                    }
                    if adding { addListRow }
                }
            }
            if let failure = lists.networkFailure { SettingsFootnote(failure).foregroundStyle(.red) }
            if let error { SettingsFootnote(error).foregroundStyle(.red) }
            SettingsFootnote(L10n.tr("Lists update by themselves from their hosts. Filtering stays on this Mac."))
            SettingsHeader(L10n.tr("Custom filters")).padding(.top, 14)
            SettingsFeatureCard {
                SettingsToggleRow(L10n.tr("Use my filters"), detail: L10n.tr("Apply your saved rules."), isOn: $store.settings.personalFiltersEnabled)
                SettingsCardDivider()
                SettingsPlainRow(L10n.tr("My filters"), detail: L10n.tr("One domain, network rule, exception or element filter per line."), trailing: {
                    Button(L10n.tr("Edit…")) { draft = store.settings.personalBlockFilters ?? ""; editingRules = true }
                        .disabled(editingRules)
                }) {
                    RuleCountLine(count: lists.personalCount(store.settings.personalBlockFilters))
                    if editingRules {
                        TextEditor(text: $draft)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 84)
                            .accessibilityLabel(L10n.tr("Custom filters"))
                        Text(L10n.tr("To allow network requests on a site, enter @@||example.org^$document."))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button(L10n.tr("Cancel")) { editingRules = false }
                            Button(L10n.tr("Save Changes")) {
                                store.settings.personalBlockFilters = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft
                                editingRules = false
                            }
                            .disabled(draft == (store.settings.personalBlockFilters ?? ""))
                        }
                    }
                }
            }
        }
    }

    private func listRow(_ address: String, name: String, detail: String, removable: Bool = false) -> some View {
        SettingsPlainRow(name, detail: name == detail ? "" : detail, trailing: {
            if lists.fetching.contains(address) { ProgressView().controlSize(.mini) }
            if removable {
                Button { store.settings.forgetFilterList(address) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).help(L10n.tr("Remove this list")).accessibilityLabel(L10n.tr("Remove ") + name)
            }
            Toggle(name, isOn: Binding(
                get: { store.settings.customBlocklists.contains(address) },
                set: { store.settings.setFilterList(address, enabled: $0) }
            ))
            .settingsSwitch().labelsHidden()
            .accessibilityLabel(Text(verbatim: name == detail ? name : name + ", " + detail))
            .help(address)
        }) {
            if let failure = lists.failures[address] { Text(failure).font(.caption).foregroundStyle(.red) }
            if store.settings.customBlocklists.contains(address) { RuleCountLine(count: lists.count(address)) }
        }
    }

    private var addListRow: some View {
        SettingsCardRow {
            TextField(L10n.tr("List address"), text: $text, prompt: Text("https://example.com/list.txt"))
                .textFieldStyle(.roundedBorder).onSubmit(addTyped)
        } trailing: {
            Button(L10n.tr("Choose File…"), action: chooseFile)
            Button(L10n.tr("Cancel")) { adding = false; error = nil }
            Button(L10n.tr("Add"), action: addTyped).keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func addTyped() {
        apply(CustomBlocklist.adding(text, to: store.settings.customBlocklists, httpsOnly: false))
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = L10n.tr("Choose a block list: a hosts file, a list of domains or an Adblock Plus list.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        apply(CustomBlocklist.adding(url, to: store.settings.customBlocklists))
    }

    private func apply(_ addition: CustomBlocklist.Addition) {
        switch addition {
        case .invalid:
            error = "Enter the list’s web address, like https://example.com/list.txt."
            return
        case .added(let next):
            if let address = next.last { store.settings.setFilterList(address, enabled: true) }
        case .alreadyAdded:
            break
        }
        error = nil
        adding = false
    }

}

/// A block list's rules under its row: "48,210 rules · 3,102 Cra can’t use" (BlockListCount).
private struct RuleCountLine: View {
    let count: BlockListCount?

    var body: some View {
        if let summary = count?.summary, !summary.isEmpty {
            Text(summary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .accessibilityIdentifier("ruleCount")
        }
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
        SettingsPlainRow(L10n.tr("DNS over HTTPS"),
                         detail: footnote ?? "Encrypted lookups of site addresses.",
                         trailing: { EmptyView() }) {
            DNSProviderMenu(choice: choice)            .fixedSize()
            .disabled(dns.prefs == nil || dns.isManaged)
            .onAppear { dns.refresh() }
            .onChange(of: liveCustom, initial: true) { if let liveCustom { customText = liveCustom } }
        }
        if showsCustom {
            SettingsCardDivider()
            SettingsCardRow {
                TextField(L10n.tr("Custom provider"), text: $customText, prompt: Text(L10n.tr("https://dns.example/dns-query{?dns}")))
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
