// MARK: - ScheduleSettingsMapper

@MainActor
struct ScheduleSettingsMapper {
    func toDomain(_ entity: ScheduleSettingsEntity) -> ScheduleSettings {
        ScheduleSettings(dailyLimit: entity.dailyLimit)
    }

    func toEntity(_ domain: ScheduleSettings) -> ScheduleSettingsEntity {
        ScheduleSettingsEntity(dailyLimit: domain.dailyLimit)
    }
}
