import CatKit
import simd
import SwiftUI

/// The look that all pages of the window share.
enum Style {
    static let window = CGSize(width: 1120, height: 780), smallestWindow = CGSize(width: 960, height: 640)
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.07), amber = Color(red: 0.898, green: 0.706, blue: 0.227)
    static let paper = Color(red: 0.965, green: 0.965, blue: 0.957), wall = Color(red: 0.914, green: 0.914, blue: 0.910)
}

extension View {
    /// A sheet of paper that belongs together.
    func card() -> some View { background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Style.paper)) }
}

/// A round-ended button that lights up while something is on.
struct Pill: View {
    let title: String, isOn: Bool, action: () -> Void
    var height: CGFloat = 32

    init(_ title: String, isOn: Bool = false, height: CGFloat = 32, action: @escaping () -> Void) { self.title = title; self.isOn = isOn; self.height = height; self.action = action }

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: isOn ? .semibold : .medium)).padding(.horizontal, 14).frame(height: height)
                .background(Capsule().fill(isOn ? Style.amber : Style.paper))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A few choices next to each other, of which one is on.
struct Choice<Value: Hashable>: View {
    let options: [(value: Value, title: String)], chosen: Value, choose: (Value) -> Void
    var height: CGFloat = 28

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == chosen
                Button { choose(option.value) } label: {
                    Text(option.title).font(.system(size: 13, weight: isOn ? .semibold : .medium)).padding(.horizontal, 14).frame(height: height)
                        .background(Capsule().fill(isOn ? Style.amber : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Style.paper))
    }
}

extension Vec3 {
    init(hex: Int) { self = Vec3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255 }

    var color: CGColor { CGColor(srgbRed: CGFloat(x), green: CGFloat(y), blue: CGFloat(z), alpha: 1) }

    init?(_ color: CGColor) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let c = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return nil }
        self = Vec3(Float(c[0]), Float(c[1]), Float(c[2])).clamped(lowerBound: .zero, upperBound: .one)
    }

    /// Whether two colors look the same. A color panel hands them back slightly rounded.
    func isClose(to other: Vec3) -> Bool { simd_reduce_max(simd_abs(self - other)) < 0.004 }
}
