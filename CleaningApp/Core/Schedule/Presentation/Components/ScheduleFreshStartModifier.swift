import Foundation
import SwiftUI

// MARK: - ScheduleFreshStartModifier

@MainActor
struct ScheduleFreshStartModifier<Sheet: View>: ViewModifier {
    // MARK: - Properties

    @Environment(\.scenePhase) private var scenePhase
    @State private var presenter: ScheduleFreshStartPresenter
    private let showOnboarding: Bool
    private let makeSheet: (@escaping (Date) -> Void) -> Sheet

    // MARK: - Init

    init(
        presenter: ScheduleFreshStartPresenter,
        showOnboarding: Bool,
        makeSheet: @escaping (@escaping (Date) -> Void) -> Sheet
    ) {
        _presenter = State(initialValue: presenter)
        self.showOnboarding = showOnboarding
        self.makeSheet = makeSheet
    }

    // MARK: - Body

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $presenter.showsFreshStart) {
                makeSheet(presenter.finishFreshStart(at:))
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard !showOnboarding else { return }
                switch phase {
                case .active:
                    presenter.onAppBecameActive()
                case .background:
                    presenter.onAppEnteredBackground()
                default:
                    break
                }
            }
            .onChange(of: showOnboarding) { wasVisible, isVisible in
                if wasVisible, !isVisible {
                    presenter.onOnboardingCompleted()
                }
            }
            #if DEV || MOCK
            .onReceive(NotificationCenter.default.publisher(for: .devSettingsDidDismiss)) { _ in
                if scenePhase == .active, !showOnboarding {
                    presenter.onDevSettingsDismissed()
                }
            }
            #endif
    }
}
