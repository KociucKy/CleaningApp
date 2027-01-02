import SwiftUI

// MARK: - HomeActivityCardColors

@MainActor
struct HomeActivityCardColors {
    // MARK: - Properties

    let colorScheme: ColorScheme
    let contrast: ColorSchemeContrast

    var secondaryInk: Color {
        guard colorScheme == .light else { return Color(uiColor: .secondaryLabel) }
        return .primary.opacity(contrast == .increased ? 0.94 : 0.64)
    }

    var primaryInk: Color {
        guard colorScheme == .light, contrast != .increased else { return .primary }
        return .primary.opacity(0.78)
    }

    // MARK: - Methods

    func surface(_ color: Color) -> some View {
        let base = Color(uiColor: .secondarySystemGroupedBackground)
        let surface = colorScheme == .light ? base.mix(with: Color(uiColor: .systemGray5), by: 0.55) : base
        return surface
            .overlay(color.opacity(colorScheme == .light ? 0.13 : 0.10))
            .allowsHitTesting(false)
    }

    func accentInk(_ color: Color) -> Color {
        guard colorScheme == .light else { return color }
        return color.mix(with: .gray, by: 0.20).mix(with: .black, by: 0.28)
    }
}
