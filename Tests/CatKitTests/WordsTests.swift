import CatKit
import Foundation
import Testing

/// Every word that the app shows needs a Chinese one. The app itself isn't loaded here, only its source is read.
@Suite struct Words {
    private static let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/Purrsor")

    private static func chinese() throws -> [String: String] {
        let data = try Data(contentsOf: app.appending(path: "Resources/zh-Hans.lproj/Localizable.strings"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    private static func source() throws -> String {
        let files = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    private static func matches(_ pattern: String, in text: String) throws -> [String] {
        let all = NSRange(text.startIndex..., in: text)
        return try NSRegularExpression(pattern: pattern).matches(in: text, range: all).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    @Test func everyWordIsTranslated() throws {
        let table = try Self.chinese(), source = try Self.source(), text = #""((?:[^"\\]|\\.)*)""#
        var words = try Self.matches(#"\b(?:tr|strings)\("# + text, in: source)
        words += try Self.matches(#"\b(?:item|toggle|link)\("# + text, in: source)
        words += try Self.matches(#"\b(?:item|toggle)\("(?:[^"\\]|\\.)*", "# + text, in: source)
        words += try Self.matches(#"\bTile\(id: "# + text, in: source)
        #expect(words.count > 150)
        words = words.filter { !$0.contains(#"\("#) }.map { $0.replacingOccurrences(of: #"\n"#, with: "\n") }
        words += Pet.all.map(\.name)
        words += Voice.Kind.allCases.map(\.title)
        words += Voice.Purr.allCases.map(\.title)
        let missing = Set(words).filter { table[$0] == nil }.sorted()
        #expect(missing.isEmpty)
    }

    @Test func placeholdersMatch() throws {
        for (english, chinese) in try Self.chinese() {
            let wanted = try Self.matches("(%[0-9.]*[a-z@])", in: english)
            let found = try Self.matches("(%[0-9.]*[a-z@])", in: chinese)
            #expect(wanted == found, "\(english)")
            #expect(!chinese.isEmpty)
        }
    }
}
