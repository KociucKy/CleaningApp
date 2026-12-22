import SwiftUI

// MARK: - ScheduleFreshStartView

@MainActor
struct ScheduleFreshStartView: View {
    // MARK: - Properties

    @State private var presenter: ScheduleFreshStartSheetPresenter

    // MARK: - Init

    init(presenter: ScheduleFreshStartSheetPresenter) {
        _presenter = State(initialValue: presenter)
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("schedule.fresh_start.title")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                Text("schedule.fresh_start.message")
                    .foregroundStyle(.secondary)

                if presenter.showsError {
                    Text("schedule.fresh_start.error")
                        .foregroundStyle(.red)
                }

                Button {
                    presenter.onStartFreshPressed()
                } label: {
                    Text("schedule.fresh_start.confirm")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    presenter.onKeepSchedulePressed()
                } label: {
                    Text("schedule.fresh_start.keep")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
    }
}

// MARK: - Preview

#Preview("Fresh start sheet") {
    @Previewable @State var isPresented = true

    Button("Show fresh-start sheet") {
        isPresented = true
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .sheet(isPresented: $isPresented) {
        let builder = CoreBuilder(interactor: CoreInteractor(container: DevPreview().container))
        builder.scheduleFreshStartSheetView { _ in isPresented = false }
    }
}
