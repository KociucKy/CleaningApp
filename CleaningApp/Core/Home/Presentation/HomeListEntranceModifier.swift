import SwiftUI

// MARK: - HomeListEntranceModifier

@MainActor
struct HomeListEntranceModifier: ViewModifier {
    // MARK: - Properties

    let index: Int
    let startedAt: Date?

    @State private var entranceTrigger = 0
    @State private var lastStartedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: - Init

    init(index: Int, startedAt: Date?) {
        self.index = index
        self.startedAt = startedAt
    }

    // MARK: - Body

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: entranceTrigger) { [reduceMotion] content, progress in
                content
                    .opacity(reduceMotion ? 1 : progress)
                    .offset(y: reduceMotion ? 0 : 10 * (1 - progress))
            } keyframes: { _ in
                MoveKeyframe(0.0)
                LinearKeyframe(0.0, duration: max(0.001, Double(min(index, 6)) * 0.055))
                CubicKeyframe(1.0, duration: 0.4)
            }
            .onAppear { reveal(at: startedAt) }
            .onChange(of: startedAt) { _, date in
                reveal(at: date)
            }
    }

    // MARK: - Actions

    private func reveal(at date: Date?) {
        guard let date, date != lastStartedAt else { return }
        lastStartedAt = date
        guard !reduceMotion, Date.now.timeIntervalSince(date) < 0.8 else { return }
        entranceTrigger += 1
    }
}
