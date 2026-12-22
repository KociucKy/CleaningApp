import Foundation
import SwiftData

// MARK: - ScheduleSettingsEntity

@Model
final class ScheduleSettingsEntity {
    // MARK: - Properties

    var dailyLimit: Int
    var freshStartDate: Date?

    // MARK: - Init

    init(dailyLimit: Int, freshStartDate: Date? = nil) {
        self.dailyLimit = dailyLimit
        self.freshStartDate = freshStartDate
    }
}
