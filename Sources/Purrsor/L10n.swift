import Foundation

/// The saved choice is independent of the language macOS currently prefers.
enum AppLanguage: String {
    case system
    case chinese = "zh-Hans"
    case english = "en"
}

struct L10n: Equatable {
    let language: AppLanguage
    let isChinese: Bool

    init(_ language: AppLanguage = .system, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.language = language
        switch language {
        case .chinese: isChinese = true
        case .english: isChinese = false
        case .system:
            let codes = preferredLanguages.lazy.compactMap { Locale.Language(identifier: $0).languageCode?.identifier }
            isChinese = codes.first { $0 == "zh" || $0 == "en" } == "zh"
        }
    }

    // The packaged app contains its own .lproj. SwiftPM puts it in a resource bundle for swift run.
    private static let chinese: Bundle? = {
        let resources = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        return resources.url(forResource: "zh-Hans", withExtension: "lproj").flatMap(Bundle.init(url:))
    }()

    /// English keys are also the fallback for untranslated content.
    func callAsFunction(_ key: String, _ arguments: CVarArg...) -> String {
        let text = isChinese ? Self.chinese?.localizedString(forKey: key, value: key, table: nil) ?? key : key
        return arguments.isEmpty ? text : String(format: text, arguments: arguments)
    }
}
