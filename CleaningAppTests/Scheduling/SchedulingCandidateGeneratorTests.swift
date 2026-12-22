import Foundation
import Testing
@testable import CleaningApp

// MARK: - SchedulingCandidateGeneratorTests

@Suite(.tags(.home))
@MainActor
struct SchedulingCandidateGeneratorTests {
    // MARK: - Properties

    private let generator = SchedulingCandidateGenerator()
    private let recurrenceCalculator = SchedulingRecurrenceCalculator()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    // MARK: - Urgent Candidates

    @Test func makeUrgentCandidates_prioritizesBacklogBeforeOverdueWork() throws {
        let horizon = try makeHorizon()
        let backlogTask = try makeTask(name: "Backlog")
        let overdueTask = try makeTask(name: "Overdue")
        let backlog = try makeOccurrence(task: backlogTask, day: 17, status: .postponed)
        let overdue = try makeOccurrence(task: overdueTask, day: 18)

        let candidates = generator.makeUrgentCandidates(
            tasks: [backlogTask, overdueTask],
            analysis: SchedulingOccurrenceAnalysis(
                preservedOccurrences: [],
                overdueOccurrences: [overdue],
                backlogOccurrences: [backlog]
            ),
            horizon: horizon
        )

        #expect(candidates.map(\.kind) == [.backlog, .overdue])
        #expect(candidates.map(\.task.id) == [backlogTask.id, overdueTask.id])
    }

    @Test func makeUrgentCandidates_suppressesOverdueDuplicateWhenBacklogExists() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Kitchen")
        let backlog = try makeOccurrence(task: task, day: 17, status: .postponed)
        let overdue = try makeOccurrence(task: task, day: 18)

        let candidates = generator.makeUrgentCandidates(
            tasks: [task],
            analysis: SchedulingOccurrenceAnalysis(
                preservedOccurrences: [],
                overdueOccurrences: [overdue],
                backlogOccurrences: [backlog]
            ),
            horizon: horizon
        )

        #expect(candidates.count == 1)
        #expect(candidates.first?.kind == .backlog)
        #expect(candidates.first?.sourceOccurrenceId == backlog.id)
    }

    @Test func makeUrgentCandidates_usesLearnedDurationWhenAvailable() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Bathroom", learnedDuration: 22)
        let overdue = try makeOccurrence(task: task, day: 18)

        let candidates = generator.makeUrgentCandidates(
            tasks: [task],
            analysis: SchedulingOccurrenceAnalysis(
                preservedOccurrences: [],
                overdueOccurrences: [overdue],
                backlogOccurrences: []
            ),
            horizon: horizon
        )

        #expect(candidates.first?.effectiveDuration == 22)
    }

    @Test func makeUrgentCandidates_ignoresOccurrencesForDeletedTasks() throws {
        let horizon = try makeHorizon()
        let deletedTask = try makeTask(name: "Deleted")
        let overdue = try makeOccurrence(task: deletedTask, day: 18)

        let candidates = generator.makeUrgentCandidates(
            tasks: [],
            analysis: SchedulingOccurrenceAnalysis(
                preservedOccurrences: [],
                overdueOccurrences: [overdue],
                backlogOccurrences: []
            ),
            horizon: horizon
        )

        #expect(candidates.isEmpty)
    }

    @Test func lateEligibleBacklogDoesNotHideEarlierEligibleWorkForTheSameTask() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Task")
        let late = try (0 ..< 7).map { _ in
            ScheduledTask(taskId: task.id, scheduledDate: try makeDate(day: 25),
                          originalScheduledDate: try makeDate(day: 1), status: .postponed)
        }
        let ready = ScheduledTask(taskId: task.id, scheduledDate: try makeDate(day: 19),
                                  originalScheduledDate: try makeDate(day: 2), status: .postponed)
        let analysis = SchedulingOccurrenceAnalysis(preservedOccurrences: [], overdueOccurrences: [],
                                                    backlogOccurrences: late + [ready])

        let candidates = generator.makeUrgentCandidates(tasks: [task], analysis: analysis,
                                                        horizon: horizon, calendar: calendar)

        #expect(candidates.contains { $0.sourceOccurrenceId == ready.id })
        #expect(candidates.filter { candidate in late.contains { $0.id == candidate.sourceOccurrenceId } }.count == 1)
    }

    // MARK: - Regular Candidates

    @Test func makeRegularCandidates_dailyTaskCreatesOneCandidatePerActiveDay() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Daily", frequency: .daily)

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 7)
        #expect(candidates.allSatisfy { $0.kind == .regular })
    }

    @Test func makeRegularCandidates_proRatesNewWeeklyTaskForRemainingDays() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "Weekly",
            frequency: .timesPerWeek(3),
            createdDay: 21
        )
        let expectedEarliestDate = try makeDate(day: 21)

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 2)
        #expect(candidates.allSatisfy { $0.earliestDate == expectedEarliestDate })
    }

    @Test func makeRegularCandidates_generatesRollingEveryThreeDaysOccurrences() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "Every Three Days",
            frequency: .everyXDays(3),
            createdDay: 21
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 2)
    }

    @Test func makeRegularCandidates_subtractsCompletionForIntervalTask() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Every Other Day", frequency: .everyOtherDay)
        let completion = CompletedTask(
            taskId: task.id,
            completedAt: try makeDate(day: 19)
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task], completedTasks: [completion]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 3)
    }

    @Test func makeRegularCandidates_usesCumulativeMonthlyQuota() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "Monthly",
            frequency: .monthly,
            createdDay: 1
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 1)
    }

    @Test func makeRegularCandidates_countsMonthlyCompletionFromEarlierWeek() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "Monthly",
            frequency: .monthly,
            createdDay: 1
        )
        let completion = CompletedTask(
            taskId: task.id,
            completedAt: try makeDate(day: 3)
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task], completedTasks: [completion]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.isEmpty)
    }

    @Test func makeRegularCandidates_proRatesNewMonthlyTaskForActiveMonth() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "New Monthly",
            frequency: .monthly,
            createdDay: 22
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.isEmpty)
    }

    @Test func makeRegularCandidates_generatesOneDueWeeklyIntervalOccurrence() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "Every Other Week",
            frequency: .everyOtherWeek,
            createdDay: 1
        )
        let completion = CompletedTask(
            taskId: task.id,
            completedAt: try makeDate(day: 1)
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task], completedTasks: [completion]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 1)
    }

    @Test func makeRegularCandidates_doesNotGenerateMonthlyIntervalBeforeDueDate() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(
            name: "Quarterly",
            frequency: .quarterly,
            createdDay: 1
        )
        let completion = CompletedTask(
            taskId: task.id,
            completedAt: try makeDate(day: 1, month: 8)
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task], completedTasks: [completion]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.isEmpty)
    }

    @Test func makeRegularCandidates_generatesNewLongIntervalTaskWithoutActivity() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Yearly", frequency: .yearly)

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task]),
            horizon: horizon,
            analysis: emptyAnalysis,
            urgentCandidates: [],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 1)
    }

    @Test func makeRegularCandidates_subtractsCompletedReservedAndUrgentWork() throws {
        let horizon = try makeHorizon()
        let task = try makeTask(name: "Daily", frequency: .daily)
        let reservedOccurrence = try makeOccurrence(task: task, day: 20)
        let completion = CompletedTask(
            taskId: task.id,
            completedAt: try makeDate(day: 19)
        )
        let urgentCandidate = SchedulingCandidate(
            task: task,
            kind: .overdue,
            earliestDate: try makeDate(day: 19)
        )

        let candidates = generator.makeRegularCandidates(
            input: try makeInput(tasks: [task], completedTasks: [completion]),
            horizon: horizon,
            analysis: SchedulingOccurrenceAnalysis(
                preservedOccurrences: [reservedOccurrence],
                overdueOccurrences: [],
                backlogOccurrences: []
            ),
            urgentCandidates: [urgentCandidate],
            recurrenceCalculator: recurrenceCalculator
        )

        #expect(candidates.count == 4)
    }

    // MARK: - Private

    private func makeHorizon() throws -> SchedulingHorizon {
        let startDate = try makeDate(day: 19)
        let endDate = try makeDate(day: 25)
        let days = try (19 ... 25).map { try makeDate(day: $0) }

        return SchedulingHorizon(
            startDate: startDate,
            endDate: endDate,
            days: days
        )
    }

    private func makeTask(
        name: String,
        frequency: Frequency = .timesPerWeek(1),
        learnedDuration: Int? = nil,
        createdDay: Int = 19,
        createdMonth: Int = 10
    ) throws -> RoomTask {
        RoomTask(
            name: name,
            roomId: UUID(),
            frequency: frequency,
            estimatedDuration: .fifteenMinutes,
            learnedDuration: learnedDuration,
            createdAt: try makeDate(day: createdDay, month: createdMonth)
        )
    }

    private func makeOccurrence(
        task: RoomTask,
        day: Int,
        status: ScheduledTaskStatus = .planned
    ) throws -> ScheduledTask {
        ScheduledTask(
            taskId: task.id,
            scheduledDate: try makeDate(day: day),
            status: status
        )
    }

    private func makeDate(day: Int, month: Int = 10) throws -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: TimeZone(secondsFromGMT: 0),
            year: 2026,
            month: month,
            day: day
        )
        return try #require(calendar.date(from: components))
    }

    private var emptyAnalysis: SchedulingOccurrenceAnalysis {
        SchedulingOccurrenceAnalysis(
            preservedOccurrences: [],
            overdueOccurrences: [],
            backlogOccurrences: []
        )
    }

    private func makeInput(
        tasks: [RoomTask],
        completedTasks: [CompletedTask] = []
    ) throws -> SchedulingInput {
        SchedulingInput(
            tasks: tasks,
            scheduledTasks: [],
            completedTasks: completedTasks,
            skippedTasks: [],
            today: try makeDate(day: 19),
            dailyLimit: 30,
            calendar: calendar
        )
    }
}

private extension SchedulingCandidateGeneratorTests {
    @Test func unrelatedTaskHistoryDoesNotChangeRecurrenceCandidates() throws {
        let horizon = try makeHorizon()
        let tasks = try [Frequency.timesPerWeek(2), .everyXDays(3), .timesPerMonth(3), .yearly].enumerated().map {
            try makeTask(name: "Task \($0.offset)", frequency: $0.element, createdDay: 1)
        }
        let source = try makeOccurrence(task: tasks[2], day: 20, status: .postponed)
        let moved = ScheduledTask(taskId: tasks[2].id, scheduledDate: try makeDate(day: 26),
                                  sourceOccurrenceId: source.id)
        let backlog = try makeOccurrence(task: tasks[0], day: 18, status: .postponed)
        let reserved = try makeOccurrence(task: tasks[1], day: 23)
        let scheduled = [source, moved, backlog, reserved]
        let completions = try tasks.map { CompletedTask(taskId: $0.id, completedAt: try makeDate(day: 17)) }
        let analyzer = SchedulingOccurrenceAnalyzer()

        func candidates(for selectedTasks: [RoomTask], occurrences: [ScheduledTask], history: [CompletedTask])
            -> [SchedulingCandidate] {
            let input = SchedulingInput(tasks: selectedTasks, scheduledTasks: occurrences, completedTasks: history,
                                        skippedTasks: [], today: horizon.startDate, dailyLimit: 30, calendar: calendar)
            let analysis = analyzer.analyze(scheduledTasks: occurrences, horizon: horizon, calendar: calendar)
            let urgent = generator.makeUrgentCandidates(tasks: selectedTasks, analysis: analysis,
                                                        horizon: horizon, calendar: calendar)
            return generator.makeRegularCandidates(input: input, horizon: horizon, analysis: analysis,
                                                   urgentCandidates: urgent, recurrenceCalculator: recurrenceCalculator)
        }

        let combined = candidates(for: tasks, occurrences: scheduled, history: completions)
        for task in tasks {
            let actual = combined.filter { $0.task.id == task.id }
            let isolated = candidates(for: [task], occurrences: scheduled.filter { $0.taskId == task.id },
                                      history: completions.filter { $0.taskId == task.id })
            #expect(actual.map(\.earliestDate) == isolated.map(\.earliestDate))
            #expect(actual.map(\.latestDate) == isolated.map(\.latestDate))
            #expect(actual.map(\.preferredDate) == isolated.map(\.preferredDate))
            #expect(actual.map(\.spacingReferenceDates) == isolated.map(\.spacingReferenceDates))
            #expect(actual.map(\.backlogDate) == isolated.map(\.backlogDate))
        }
    }
}
