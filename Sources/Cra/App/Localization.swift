import Foundation

/// Cra's own text in the Mac's language or the one chosen in Settings ▸ General ▸ Language (Discussion #240, #2539):
/// installs the catalog from Cra.app's `Resources/l10n` before any menu or window is made. The choice is CraCore's
/// (`L10nLaunch`, `L10nLanguage`).
enum CraLocalization {
    private static var folder: URL? { Bundle.main.resourceURL?.appendingPathComponent("l10n", isDirectory: true) }

    static func installAtLaunch() {
        guard let folder else { return }
        // The data folder's files are decoded after this, so the one value is read from settings.json here.
        let settings = try? Data(contentsOf: AppPaths.readOnlyFile("settings.json"))
        let language = language(chosen: L10nLaunch.chosen(settings: settings), in: folder)
        var catalog = L10nCatalog.load(language: language, from: folder)
        // 司南（fork，12-26）：英文界面也写司南——上游的英文原句就是键，句子里的 Cra 指的是这个应用。
        // l10n/en-brand.strings 列出这些键和改写后的英文；CRA_L10N_ENGLISH_AS_IS=1 装上游原样的英文（场景断言的是它）。
        if language == "en", ProcessInfo.processInfo.environment["CRA_L10N_ENGLISH_AS_IS"] == nil,
           let brand = NSDictionary(contentsOf: folder.appendingPathComponent("en-brand.strings")) as? [String: String], !brand.isEmpty {
            catalog = L10nCatalog(language: "en", strings: brand, englishPluralBundle: Bundle(url: folder.appendingPathComponent("en.lproj")))
        }
        L10n.install(catalog)
    }

    /// What Settings' Language menu offers under "Same as Mac".
    static var choices: [(code: String, name: String)] {
        L10nLanguage.choices(shipped: folder.map { L10nLaunch.shipped(in: $0, platform: "mac") } ?? [])
    }

    /// Whether Cra would start in another language than it runs in, with `chosen` in Settings.
    static func needsRestart(chosen: String?) -> Bool {
        folder.map { language(chosen: chosen, in: $0) != L10n.language } ?? false
    }

    private static func language(chosen: String?, in folder: URL) -> String {
        L10nLaunch.language(folder: folder, platform: "mac", preferred: Locale.preferredLanguages,
                            environment: ProcessInfo.processInfo.environment,
                            previewDefault: UserDefaults.standard.string(forKey: L10nLaunch.previewDefaultsKey), chosen: chosen)
    }
}
