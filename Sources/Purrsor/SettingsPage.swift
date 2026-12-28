import AppKit
import CatKit
import SwiftUI
import UniformTypeIdentifiers

/// Things that the page shows but that are not kept in the app's own preferences.
@MainActor final class SystemState: ObservableObject {
    /// Kept here rather than in view state, which needs Xcode to compile.
    @Published private(set) var opensAtLogin = LoginItem.isOn
    func check() { if opensAtLogin != LoginItem.isOn { opensAtLogin.toggle() } }
}

/// How it behaves.
struct SettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var system: SystemState
    let say: (Cat.Cue) -> Void

    private var tr: L10n { preferences.strings }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 16) {
                cards
                FeelCard(preferences: preferences, isWide: true)
            }
            HStack(spacing: 14) {
                Text("Purrsor \(Updates.version)").opacity(0.6)
                link("About") { About.show(tr) }
                link("Check for updates") { Task { await Updates.check(tr) } }
                link("Source code") { NSWorkspace.shared.open(About.repository) }
            }
            .font(.system(size: 12))
        }
        .padding(.horizontal, 32).padding(.vertical, 24).frame(maxWidth: 1040)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in system.check() }
    }

    private func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(tr(title)).underline() }.buttonStyle(.plain).opacity(0.6)
    }

    private var cards: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                item("Dot", "Marks the exact spot you click. “When away” shows it only while the cat isn’t next to it.") {
                    Picker(tr("Dot"), selection: $preferences.dot) {
                        Text(tr("Always")).tag(Preferences.Dot.always)
                        Text(tr("When away")).tag(Preferences.Dot.automatic)
                        Text(tr("Never")).tag(Preferences.Dot.never)
                    }
                    .labelsHidden().fixedSize()
                }
                line
                toggle("Dot on top", "You always see the spot you click. Without this, the paw lands on the dot and covers it.", $preferences.dotOnTop)
                line
                toggle("Hide while typing", "Makes room for your text. Move the mouse to bring both back.", $preferences.hidesWhileTyping)
                line
                toggle("Naps", "Sits down after three quiet seconds, then falls asleep.", $preferences.naps)
                line
                toggle("Sounds", "A meow when the volume changes, a purr when you pet the cat by rubbing back and forth.", $preferences.sounds)
                if preferences.sounds, preferences.pet.call == nil {
                    line
                    item("Voice", "Real cats. Choose one to hear it.") { sounds("Voice", .meow, Voice.Kind.allCases, $preferences.voice, \.title) }
                }
                if preferences.sounds, preferences.pet.purr == nil {
                    line
                    item("Purr", "Also real. The kitten is brighter.") { sounds("Purr", .purr, Voice.Purr.allCases, $preferences.purr, \.title) }
                }
            }
            .padding(.vertical, 6).card()

            VStack(spacing: 16) {
                VStack(spacing: 0) {
                    item("Language", "Follow macOS or choose a language for Purrsor.") {
                        Picker(tr("Language"), selection: $preferences.language) {
                            Text(tr("Follow System")).tag(AppLanguage.system)
                            Text(verbatim: "简体中文").tag(AppLanguage.chinese)
                            Text(verbatim: "English").tag(AppLanguage.english)
                        }
                        .pickerStyle(.menu).labelsHidden().fixedSize()
                    }
                    line
                    toggle("Open at login", "Starts quietly, without this window.", Binding(get: { system.opensAtLogin }, set: { LoginItem.set($0, strings: tr); system.check() }))
                    line
                    item("Shortcut", "Switches between the cat and your normal pointer, from anywhere.") { Text("⌃⌥⌘P").font(.system(size: 13, weight: .medium)) }
                    line
                    toggle("Ball of yarn", "Lies on your desktop, to be dragged and batted around.", $preferences.yarn)
                }
                .padding(.vertical, 6).card()
                apps
            }
        }
        .fixedSize(horizontal: false, vertical: true)  // both columns end at the same height
    }

    /// A few sounds to choose from, and a button that plays the present one again.
    @ViewBuilder private func sounds<Kind: Hashable>(_ name: String, _ cue: Cat.Cue, _ kinds: [Kind], _ chosen: Binding<Kind>, _ title: KeyPath<Kind, String>) -> some View {
        Button { say(cue) } label: { Image(systemName: "speaker.wave.2.fill").opacity(0.6) }.buttonStyle(.plain).help(tr("Hear it again"))
        Picker(tr(name), selection: chosen) { ForEach(kinds, id: \.self) { Text(tr($0[keyPath: title])).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    private var line: some View { Rectangle().fill(Style.ink.opacity(0.07)).frame(height: 1).padding(.leading, 16) }

    private func item(_ title: String, _ text: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(title)).font(.system(size: 13, weight: .semibold))
                Text(tr(text)).font(.system(size: 12)).opacity(0.6).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            control()
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private func toggle(_ title: String, _ text: String, _ isOn: Binding<Bool>) -> some View {
        item(title, text) { Toggle(tr(title), isOn: isOn).labelsHidden().toggleStyle(.switch).tint(Style.amber) }
    }

    // MARK: Apps with the normal pointer

    private var apps: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Normal pointer in")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(tr("Add App…")) { add() }.controlSize(.small)
            }
            if preferences.pausedApps.isEmpty {
                Text(tr("No apps yet. Add those where a cat would be in the way, such as games or drawing apps.")).font(.system(size: 12)).opacity(0.6).fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(preferences.pausedApps.sorted(), id: \.self) { id in
                            let app = InstalledApp(id)
                            HStack(spacing: 8) {
                                Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                                Text(app.name).font(.system(size: 13)).lineLimit(1)
                                Spacer()
                                Button { preferences.pausedApps.remove(id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Style.ink.opacity(0.35)) }
                                    .buttonStyle(.plain).help(tr("Bring the cat back in %@", app.name))
                            }
                            .frame(height: 24)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).card()
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Add")
        panel.message = tr("In which apps do you want your normal pointer?")
        guard panel.runModal() == .OK else { return }
        preferences.pausedApps.formUnion(panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier })
    }
}

/// What a person calls an app that is only known by its identifier.
@MainActor struct InstalledApp {
    let name: String, icon: NSImage

    init(_ id: String) {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
        icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
}
