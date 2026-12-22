import SwiftUI
import FulhamKit

// MARK: - ScheduleFreshStartView

@MainActor
struct ScheduleFreshStartView: View {
	// MARK: - Constants

	private enum Constants {
		static let mainPadding: CGFloat = 24
	}
	
	// MARK: - Properties
	
	@State private var presenter: ScheduleFreshStartSheetPresenter
	
	// MARK: - Init
	
	init(presenter: ScheduleFreshStartSheetPresenter) {
		_presenter = State(initialValue: presenter)
	}
	
	// MARK: - Body
	
	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: FKSpacing.large) {
				Text("schedule.fresh_start.title")
					.font(FKTypography.cardTitle)
					.accessibilityAddTraits(.isHeader)
				
				Text("schedule.fresh_start.message")
					.foregroundStyle(.secondary)
				
				if presenter.showsError {
					Text("schedule.fresh_start.error")
						.foregroundStyle(FKColor.Status.error)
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
			.padding(Constants.mainPadding)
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
