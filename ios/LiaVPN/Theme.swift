import SwiftUI

/// Same palette as the web client (`vpn/index.html`) and the Android app.
enum Theme {
    static let bg = Color(red: 0.024, green: 0.043, blue: 0.086)
    static let card = Color(red: 0.055, green: 0.102, blue: 0.188)
    static let card2 = Color(red: 0.035, green: 0.067, blue: 0.129)
    static let accent = Color(red: 0.000, green: 0.898, blue: 1.000)
    static let accent2 = Color(red: 0.231, green: 0.510, blue: 0.965)
    static let ok = Color(red: 0.063, green: 0.725, blue: 0.506)
    static let warn = Color(red: 0.961, green: 0.620, blue: 0.043)
    static let danger = Color(red: 0.937, green: 0.267, blue: 0.267)
    static let text = Color(red: 0.886, green: 0.945, blue: 1.000)
    static let muted = Color(red: 0.580, green: 0.639, blue: 0.722)
    static let border = Color(red: 0.160, green: 0.290, blue: 0.420)
}

private struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Theme.border.opacity(0.55), lineWidth: 1)
            )
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }

    func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        font(.system(size: size, weight: weight, design: .monospaced))
    }
}
