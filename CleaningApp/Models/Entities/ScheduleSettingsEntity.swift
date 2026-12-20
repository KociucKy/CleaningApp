import Foundation
import SwiftData

// MARK: - ScheduleSettingsEntity

@Model
final class ScheduleSettingsEntity {
    // MARK: - Properties

    var dailyLimit: Int

    // MARK: - Init

    init(dailyLimit: Int) {
        self.dailyLimit = dailyLimit
    }
}
