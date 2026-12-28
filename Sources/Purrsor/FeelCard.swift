import CatKit
import SwiftUI

/// Three sliders for the way the cat moves. The settings have them, and the playground, where a change can be tried at once.
struct FeelCard: View {
    @ObservedObject var preferences: Preferences
    /// Next to each other instead of below each other.
    let isWide: Bool

    var body: some View {
        let tr = preferences.strings
        VStack(alignment: .leading, spacing: isWide ? 8 : 10) {
            HStack {
                Text(tr("How it moves")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { preferences.feel = Feel() } label: { Text(tr("Reset")).font(.system(size: 12)).underline() }
                    .buttonStyle(.plain).opacity(preferences.feel == Feel() ? 0 : 0.6).disabled(preferences.feel == Feel())
            }
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 8))
            layout {
                slider(tr("Chase"), tr("How far a fast pointer gets away from it"), tr("close"), tr("far"), \.chase, Feel.chases) { "\(Int(($0 * 100).rounded()))%" }
                slider(tr("Stretch"), tr("How long it gets when it drags something"), tr("short"), tr("long"), \.stretch, Feel.stretches) { "\(Int(($0 * 100).rounded()))%" }
                slider(tr("Turn"), tr("How soon it shows its face after you stop"), tr("soon"), tr("late"), \.turn, Feel.turns) { tr("%.1f s", Double($0)) }
            }
        }
        .padding(16).card()
    }

    private func slider(_ title: String, _ help: String, _ low: String, _ high: String, _ part: WritableKeyPath<Feel, Float>, _ range: ClosedRange<Float>, _ value: (Float) -> String) -> some View {
        VStack(spacing: 1) {
            HStack {
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(value(preferences.feel[keyPath: part])).font(.system(size: 12)).monospacedDigit().opacity(0.55)
            }
            Slider(value: $preferences.feel[dynamicMember: part], in: range) { Text(title) } minimumValueLabel: { end(low) } maximumValueLabel: { end(high) }
                .labelsHidden().tint(Style.amber).controlSize(.small)
        }
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private func end(_ text: String) -> some View { Text(text).font(.system(size: 11)).opacity(0.55) }
}
