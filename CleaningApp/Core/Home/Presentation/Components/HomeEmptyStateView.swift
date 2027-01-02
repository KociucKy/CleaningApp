import SwiftUI

struct HomeEmptyStateView: View {
	var state: HomeEmptyState
	var onOpenRoomsTapped: () -> Void

	var body: some View {
		switch state {
		case .needsSetup:
			ContentUnavailableView {
				Label("Set up your cleaning plan", systemImage: "house")
			} description: {
				Text("Add rooms and cleaning tasks to get started.")
			} actions: {
				Button("Open Rooms") {
					onOpenRoomsTapped()
				}
				.buttonStyle(.borderedProminent)
			}
		case .restDay:
			ContentUnavailableView {
				Label("You have the day off!", systemImage: "sun.max")
			} description: {
				Text("Enjoy a well-earned rest.")
			}
		}
	}
}

#Preview("Needs setup") {
	HomeEmptyStateView(state: .needsSetup, onOpenRoomsTapped: {})
}

#Preview("Needs setup") {
	HomeEmptyStateView(state: .restDay, onOpenRoomsTapped: {})
}

#Preview("In a List") {
	List {
		Section {
			HomeEmptyStateView(state: .needsSetup, onOpenRoomsTapped: {})
		}
		HomeEmptyStateView(state: .restDay, onOpenRoomsTapped: {})
	}
}
