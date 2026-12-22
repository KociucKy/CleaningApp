import Foundation

// MARK: - ScheduleSettings

@MainActor
struct ScheduleSettings: Equatable {
    let dailyLimit: Int
    let freshStartDate: Date?

    init(dailyLimit: Int, freshStartDate: Date? = nil) {
        self.dailyLimit = dailyLimit
        self.freshStartDate = freshStartDate
    }
}
