import SwiftUI

extension EnvironmentValues {
    @Entry var homeCompletionConfettiTrigger: Binding<Int>?
}

// MARK: - HomeCompletionCelebrationModifier

@MainActor
struct HomeCompletionCelebrationModifier: ViewModifier {
    // MARK: - Properties

    @State private var trigger = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: - Body

    func body(content: Content) -> some View {
        content
            .environment(\.homeCompletionConfettiTrigger, $trigger)
            .overlay {
                if !reduceMotion {
                    HomeCompletionConfettiView(trigger: trigger)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}
