import Foundation

// MARK: - ScheduleChangeTracker

@Observable
@MainActor
final class ScheduleChangeTracker {
    private(set) var revision = 0

    func didChange() {
        revision &+= 1
    }
}
