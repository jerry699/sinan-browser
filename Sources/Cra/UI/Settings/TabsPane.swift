import SwiftUI

/// Settings ▸ Tabs. Dia draws this pane as a two-column form of checkboxes, whose titles didn't
/// say what each one did. Cra gives every setting a line saying what it changes, and the ones
/// that change how Cra looks a picture of it, the way Arc's Max pane draws a feature. The address
/// bar picks between onboarding's two layout pictures. Links have a pane of their own, as in Arc.
struct TabsPane: View {
    @Environment(SidebarStore.self) private var store
    @State private var showsKeepActiveSites = false

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            // #305: onboarding's "Choose where the address bar goes". Arc keeps it in View ▸ Show Toolbar.
            SettingsHeader(L10n.tr("Address bar"))
            SettingsFeatureCard {
                HStack(spacing: 12) {
                    ForEach(AddressBarPlacement.allCases, id: \.self) { placement in
                        AddressBarTile(placement: placement, selection: $store.settings.addressBarPlacement)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
            }
            SettingsFootnote(L10n.tr("%@ in any window, or the View menu’s Show Toolbar, switches it too.", KeyBindingRegistry.shared.action("toggleToolbar")?.primary?.display ?? "⇧⌘D"))
            SettingsFeatureCard {
                // GitHub #344, not in Arc: Arc's address opens its address panel on a click (#663).
                // It applies to the toolbar's address as well (Discord #help, 25 Nov).
                SettingsToggleRow(L10n.tr("Edit the address in place"),
                                  detail: L10n.tr("Clicking the address, at the top of the sidebar or in the toolbar, lets you edit it right there instead of opening the command bar. %@ still opens the command bar.", KeyBindingRegistry.shared.action("editURL")?.primary?.display ?? "⌘L"),
                                  isOn: $store.settings.editAddressInPlace)
            }
            .padding(.top, 12)

            // Settings that change how Cra looks carry a picture of the change.
            SettingsHeader(L10n.tr("Sidebar")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsSwitchRow(L10n.tr("New tabs at the top"),
                                  detail: L10n.tr("A new tab goes above your other tabs instead of below them."),
                                  isOn: $store.settings.newTabsAtTop) { SettingsArt.newTabsAtTop }
                SettingsCardDivider()
                SettingsSwitchRow(L10n.tr("New Tab button above tabs"),
                                  detail: L10n.tr("The + New Tab row sits at the top of the tab list, where you can always reach it."),
                                  isOn: $store.settings.newTabButtonAtTop) { SettingsArt.newTabButtonAtTop }
                SettingsCardDivider()
                // Discussions #637 and SherpaScott on Discord, not in Arc: the sidebar's rows and their titles (TabSize).
                SettingsFeatureRow(L10n.tr("Tab height"),
                                   detail: L10n.tr("How tall tabs and folders are in the sidebar, from 28 pt to 44 pt. Arc’s is 40 pt. Lower fits more of them before the sidebar scrolls."),
                                   picture: { SettingsArt.tabSize(store.settings.tabSize) },
                                   trailing: { SettingsPointsSlider(L10n.tr("Tab height"), value: $store.settings.tabHeight,
                                                                    range: TabSize.heightRange, clamp: TabSize.clampedHeight) })
                SettingsCardDivider()
                SettingsFeatureRow(L10n.tr("Text size"),
                                   detail: L10n.tr("How large the names of tabs and folders are in the sidebar, from 11 pt to 16 pt. Arc’s is 14 pt."),
                                   picture: { SettingsArt.tabSize(store.settings.tabSize) },
                                   trailing: { SettingsPointsSlider(L10n.tr("Text size"), value: $store.settings.tabTextSize,
                                                                    range: TabSize.textRange, clamp: TabSize.clampedText) })
                SettingsCardDivider()
                // Discussions #988 (tronic1983), not in Arc: denser favorites, pinned extensions and space dock (TabSize.narrow).
                SettingsSwitchRow(L10n.tr("Fit more in a narrow sidebar"),
                                  detail: L10n.tr("Favorites stay four to a row as small squares, pinned extensions sit closer together, and the spaces at the bottom of the sidebar show their icons, smaller, instead of turning into dots. Made for a sidebar under 200 pt wide."),
                                  isOn: $store.settings.narrowSidebar) { SettingsArt.narrowSidebar }
                SettingsCardDivider()
                // GitHub #971, not in Arc (Dia has it): open folders on cards (SidebarFolderCards).
                SettingsSwitchRow(L10n.tr("Open folders on cards"),
                                  detail: L10n.tr("An open folder and its tabs sit on a rounded card, as in Dia, so you can see where the folder ends. A folder open inside it gets a card of its own. A Tidy Tabs group sits on a card too, and opens and closes as a folder does. A folder’s or group’s name has a chevron after it, and a closed one is a plain row."),
                                  isOn: $store.settings.folderCards) { SettingsArt.folderCards }
                SettingsCardDivider()
                SettingsSwitchRow(L10n.tr("Colorful favorite outline"),
                                  detail: L10n.tr("The open favorite’s rim follows every color in its logo, around the tile, instead of its main color."),
                                  isOn: $store.settings.favoriteLogoOutline) { SettingsArt.favoriteLogoOutline }
                SettingsCardDivider()
                // Not in Arc (SherpaScott on Discord): no space header at the top of the tabs (SpaceHeaderVisibility).
                SettingsSwitchRow(L10n.tr("Space header"),
                                  detail: L10n.tr("Show the space’s name above your tabs. Off, your tabs start right under your favorites; switch spaces with the icons at the bottom of the sidebar."),
                                  isOn: $store.settings.showSpaceHeader) { SettingsArt.spaceHeaderAnySpaces }
                SettingsCardDivider()
                // Arc's single-space mode ("Hide Space Header" on the space's menu), for people who
                // don't use spaces.
                SettingsSwitchRow(L10n.tr("Space header with one space"),
                                  detail: L10n.tr("Show the space’s name at the top and its icon at the bottom of the sidebar, even while you have only one space."),
                                  isOn: $store.settings.showSpaceHeaderOnSingleSpace) { SettingsArt.spaceHeader }
                SettingsCardDivider()
                // GitHub #464, not in Arc: the window's layout in a mirror (SidebarSide).
                SettingsSwitchRow(L10n.tr("Sidebar on the right"),
                                  detail: L10n.tr("The sidebar, with the window’s close, minimize and zoom buttons, sits on the right of the window. Hidden, it slides in from the right edge."),
                                  isOn: Binding(get: { store.settings.sidebarSide == .right },
                                                set: { store.settings.sidebarSide = $0 ? .right : .left })) { SettingsArt.sidebarOnRight }
                SettingsCardDivider()
                // Ideas #366, not in Arc: the space's colours thin over a glass (SidebarGlass).
                SettingsSwitchRow(L10n.tr("Translucent sidebar"),
                                  detail: L10n.tr("The sidebar and the window around your pages turn to glass, so what’s behind the window shows through, darkened on a dark theme. The floating sidebar lets the page under it show through, and the now-playing player turns to glass with it."),
                                  isOn: $store.settings.translucentSidebar) { SettingsArt.translucentSidebar }
                SettingsCardDivider()
                // Ideas #366, not in Arc: the now-playing cards in the sidebar's colour (NowPlayingTint).
                SettingsSwitchRow(L10n.tr("Player in the space’s colour"),
                                  detail: L10n.tr("The now-playing player at the bottom of the sidebar takes your space’s colour, like a selected tab, instead of Arc’s white or black. With a translucent sidebar it is glass either way."),
                                  isOn: Binding(get: { store.settings.nowPlayingTint == .theme },
                                                set: { store.settings.nowPlayingTint = $0 ? .theme : .arc })) { SettingsArt.nowPlayingTint }
                SettingsCardDivider()
                // Discussion #761, not in Arc: the island player (NowPlayingStyle), after Yab's.
                SettingsSwitchRow(L10n.tr("Player with artwork"),
                                  detail: L10n.tr("The now-playing player becomes a slim bar with the artwork, title and artist of what’s playing. Hover it for a progress bar and 15-second skips."),
                                  isOn: Binding(get: { store.settings.nowPlayingStyle == .island },
                                                set: { store.settings.nowPlayingStyle = $0 ? .island : .arc })) { SettingsArt.nowPlayingIsland }
                SettingsCardDivider()
                // Not in Arc: Arc 1.176.0 ignores a click on the page beside the open Library (LibraryClickBeside).
                SettingsToggleRow(L10n.tr("Click beside the Library closes it"),
                                  detail: L10n.tr("With the Library open, a click on the page beside it closes the Library, as its back arrow does, and you can type in the page. The click goes no further, so a link under it doesn’t open."),
                                  isOn: $store.settings.libraryClickBesideCloses)
                    .settingsTextColumn()
            }

            SettingsHeader(L10n.tr("Pages")).padding(.top, 20)
            SettingsFeatureCard {
                // Ideas #366, not in Arc: the room round the pages (PageMargin); Edge to edge is its zero.
                SettingsFeatureRow(L10n.tr("Margin"),
                                   detail: L10n.tr("How much room is left around your pages, from 1 pt to Arc’s 10 pt. Edge to edge takes it away."),
                                   picture: { SettingsArt.pageMargin(store.settings.pageMargin) },
                                   trailing: { SettingsMarginSlider(margin: $store.settings.pageMargin, enabled: !store.settings.edgeToEdgeContent) })
                SettingsCardDivider()
                SettingsSwitchRow(L10n.tr("Edge to edge"),
                                  detail: L10n.tr("Pages fill the window, with no margin around them and square corners, unless Rounded corners is on."),
                                  isOn: $store.settings.edgeToEdgeContent) { SettingsArt.edgeToEdge }
                SettingsCardDivider()
                // Ideas #582, not in Arc: edge to edge keeps the round (CardFill.cornerRadius).
                SettingsSwitchRow(L10n.tr("Rounded corners"),
                                  detail: L10n.tr("Edge to edge, pages keep rounded corners, still with no margin or shadow around them. In a split every page is rounded."),
                                  isOn: $store.settings.edgeToEdgeRoundedCorners,
                                  enabled: store.settings.edgeToEdgeContent) { SettingsArt.edgeToEdgeRounded }
                SettingsCardDivider()
                // Not in Arc (#404): the toolbar floats over the page (ToolbarAutoHide).
                SettingsSwitchRow(L10n.tr("Hide the toolbar until you need it"),
                                  detail: L10n.tr("The page takes the toolbar’s room. Move the pointer to the top of the page and the toolbar slides in over it."),
                                  isOn: $store.settings.autoHideToolbar,
                                  enabled: store.settings.addressBarPlacement == .toolbar) { SettingsArt.autoHideToolbar }
            }

            SettingsHeader(L10n.tr("Tabs and Favorites")).padding(.top, 20)
            SettingsFeatureCard {
                // #154: Arc's favorites, one set per profile.
                SettingsToggleRow(L10n.tr("Share Favorites across Spaces"),
                                  detail: L10n.tr("Spaces on the same profile show the same Favorites, as in Arc. Turning it on combines their Favorites; turning it off gives each Space its own copy."),
                                  isOn: Binding(get: { store.settings.sharedFavorites }, set: { store.setFavoritesShared($0) }))
                SettingsCardDivider()
                // GitHub #601, not in Arc: Arc's ⇧⌘T switches to the space of the tab closed last.
                SettingsToggleRow(L10n.tr("Reopen tabs from this Space only"),
                                  detail: L10n.tr("Restore Last Closed Tab (⇧⌘T) brings back the tab you closed last in the Space you’re in, instead of switching to another Space."),
                                  isOn: $store.settings.reopenClosedTabCurrentSpaceOnly)
                SettingsCardDivider()
                // Not in Arc: Arc's ⇧⌘T and ⌘Z select whatever they bring back (ReopenClosedTab.Decision.selects).
                SettingsToggleRow(L10n.tr("Reopen tabs without switching to them"),
                                  detail: L10n.tr("Restore Last Closed Tab (⇧⌘T) and ⌘Z put a tab you closed while on another tab back in its place, and you stay where you are. A tab you closed while on it opens again. Off, as in Arc, every tab they bring back opens."),
                                  isOn: $store.settings.reopenClosedTabKeepsSelection)
                SettingsCardDivider()
                // GitHub #1015, not in Arc: Arc's first click from behind another app only brings it forward (PageFirstClick).
                SettingsToggleRow(L10n.tr("Switch tabs from behind other apps"),
                                  detail: L10n.tr("While another app is in front, one click on a tab in the sidebar brings 司南 forward and opens that tab. Off, as in Arc, that click only brings 司南 forward and the next one opens the tab."),
                                  isOn: $store.settings.switchTabsFromBehind)
                SettingsCardDivider()
                // Not in Arc (asked on X, Victor 2 Dec 2026): Arc draws every pinned tab alike (UnloadedTabFade).
                SettingsToggleRow(L10n.tr("Fade pinned tabs that aren’t loaded"),
                                  detail: L10n.tr("A pinned tab whose page isn’t open, because it hasn’t loaded since you opened 司南 or was put to sleep to free memory, shows its icon and name faded. It loads when you open it. Off, as in Arc, every pinned tab looks the same."),
                                  isOn: $store.settings.fadeUnloadedPinnedTabs)
            }

            SettingsHeader(L10n.tr("Memory")).padding(.top, 20)
            SettingsFeatureCard {
                // Tab sleeping (GitHub #153): Arc's 4 hours and nothing more unless you ask.
                SettingsToggleRow(L10n.tr("Free memory from unused tabs"),
                                  detail: L10n.tr("A tab you haven’t used for a while is forced out of memory and reloads when you open it."),
                                  isOn: $store.settings.tabSleepTimerEnabled) {
                    SettingsInlinePicker(label: L10n.tr("After"), selection: $store.settings.tabSleepAfter, enabled: store.settings.tabSleepTimerEnabled) {
                        ForEach(TabSleepThreshold.allCases) { Text(L10n.tr($0.label)).tag($0) }
                    }
                }
                SettingsCardDivider()
                SettingsToggleRow(L10n.tr("Free memory when the Mac runs short"),
                                  detail: L10n.tr("While macOS is short of memory, the tabs hidden longest are forced out of it, a few at a time."),
                                  isOn: $store.settings.tabSleepOnMemoryPressure)
                SettingsCardDivider()
                // #458: Arc's (and Chrome's) list at arc://settings/performance.
                SettingsPlainRow(L10n.tr("Always keep these sites active"), detail: keepActiveDetail) {
                    Button(L10n.tr("Sites…")) { showsKeepActiveSites = true }
                }
            }
            SettingsFootnote(tabSleepNote)
        }
        .sheet(isPresented: $showsKeepActiveSites) {
            KeepActiveSitesView().environment(store)
        }
    }

    private var keepActiveDetail: String {
        let lead = L10n.tr("Tabs on these sites stay in memory and keep running, however long they’re hidden.")
        switch store.settings.keepActiveSites.count {
        case 0: return lead
        case 1: return lead + " " + L10n.tr("1 site listed.")
        case let n: return lead + " " + L10n.tr("%d sites listed.", n)
        }
    }

    /// Says which tabs stay in memory, before the user finds out.
    private var tabSleepNote: String {
        let s = store.settings
        var note = L10n.tr("Tabs playing sound, recording or holding text you typed stay in memory.")
        if s.tabSleepTimerEnabled, TabSleepPolicy.timer(s.tabSleepAfter).keepsRecentTabs {
            note += " " + L10n.tr(s.tabSleepOnMemoryPressure ? "So do the 10 tabs you used last, unless the Mac is short of memory."
                                                             : "So do the 10 tabs you used last.")
        }
        // #458: Chrome's urgent discarding takes kept sites after every other tab; say so where it applies.
        if !s.keepActiveSites.isEmpty, s.tabSleepOnMemoryPressure {
            note += " " + L10n.tr("Sites you keep active are the last to go when the Mac is short of memory.")
        }
        return note
    }
}

/// One of the two address bar layouts: onboarding's picture (Dia's TabLayout artwork) with a
/// ring when picked, its name and where that puts the address bar underneath.
private struct AddressBarTile: View {
    let placement: AddressBarPlacement
    @Binding var selection: AddressBarPlacement
    @Environment(\.colorScheme) private var scheme

    private static let width: CGFloat = 150

    var body: some View {
        let selected = selection == placement
        let k = Self.width / 230
        VStack(spacing: 4) {
            LayoutArt(toolbar: placement == .toolbar, selected: selected, dark: scheme == .dark)
                .frame(width: 230, height: 180)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: 230 * k, height: 180 * k, alignment: .topLeading)
            Text(L10n.tr(placement.title)).font(.system(size: 13, weight: selected ? .semibold : .regular))
            Text(L10n.tr(placement.detail)).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { selection = placement } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr("%@: the address bar %@", L10n.tr(placement.title), L10n.tr(placement.detail).lowercased()))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = placement }
    }
}
