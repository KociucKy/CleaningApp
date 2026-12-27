import Foundation

// MARK: - SchedulingCandidateAllocator

@MainActor
final class SchedulingCandidateAllocator {
    // MARK: - Methods

    func allocate(
        candidates: [SchedulingCandidate],
        tasks: [RoomTask],
        horizon: SchedulingHorizon,
        preservedOccurrences: [ScheduledTask],
        completedTasks: [CompletedTask] = [],
        deferredOccurrences: [ScheduledTask] = [],
        dailyLimit: Int,
        calendar: Calendar,
        excludingDay: Date? = nil
    ) -> SchedulingAllocationResult {
        let days = horizon.days.filter { $0 != excludingDay }
        var dayStates = makeDayStates(
            days: days,
            preservedOccurrences: preservedOccurrences,
            completedTasks: completedTasks,
            deferredOccurrences: deferredOccurrences,
            tasks: tasks,
            dailyLimit: dailyLimit,
            calendar: calendar
        )
        let sortedCandidates = candidates.map { candidate in
            (candidate: candidate, eligibleDays: days.filter {
                isEligible(candidate, for: $0, dailyLimit: dailyLimit, dayStates: dayStates, calendar: calendar)
            }.count)
        }.sorted {
            isOrderedBefore(
                $0.candidate,
                than: $1.candidate,
                firstEligibleDayCount: $0.eligibleDays,
                secondEligibleDayCount: $1.eligibleDays
            )
        }.map(\.candidate)
        var allocations: [ScheduledCandidateAllocation] = []
        var unplacedCandidates: [SchedulingCandidate] = []
        var lastIntervalAssignment: [UUID: Date] = [:]

        for candidate in sortedCandidates {
            let lastAssignment = lastIntervalAssignment[candidate.task.id]
            let intervalAnchor = [lastAssignment, candidate.intervalAnchorDate].compactMap { $0 }.max()
            guard let date = preferredDate(
                for: candidate,
                days: days,
                dailyLimit: dailyLimit,
                dayStates: dayStates,
                calendar: calendar,
                after: candidate.preferredIntervalDays == nil ? nil : intervalAnchor
            ), let index = dayStates.firstIndex(where: { $0.date == date })
            else {
                unplacedCandidates.append(candidate)
                continue
            }

            dayStates[index].add(
                taskID: candidate.task.id,
                duration: candidate.effectiveDuration,
                dailyLimit: dailyLimit
            )
            if candidate.preferredIntervalDays != nil {
                lastIntervalAssignment[candidate.task.id] = date
            }
            allocations.append(
                ScheduledCandidateAllocation(
                    candidate: candidate,
                    scheduledDate: date
                )
            )
        }

        return SchedulingAllocationResult(
            allocations: allocations,
            unplacedCandidates: unplacedCandidates
        )
    }

    // MARK: - Private

    private func makeDayStates(
        days: [Date],
        preservedOccurrences: [ScheduledTask],
        completedTasks: [CompletedTask],
        deferredOccurrences: [ScheduledTask],
        tasks: [RoomTask],
        dailyLimit: Int,
        calendar: Calendar
    ) -> [DayState] {
        let durationsByTaskID = Dictionary(
            uniqueKeysWithValues: tasks.map {
                ($0.id, $0.learnedDuration ?? $0.estimatedDuration.rawValue)
            }
        )
        let dayKeys = Set(days.map { calendar.startOfDay(for: $0) })
        var occurrencesByDay: [Date: [ScheduledTask]] = [:]
        var completedByDay: [Date: Set<UUID>] = [:]
        var deferredByDay: [Date: Set<UUID>] = [:]
        for occurrence in preservedOccurrences where occurrence.status == .planned {
            let day = calendar.startOfDay(for: occurrence.scheduledDate)
            if dayKeys.contains(day) { occurrencesByDay[day, default: []].append(occurrence) }
        }
        for completion in completedTasks {
            let day = calendar.startOfDay(for: completion.completedAt)
            if dayKeys.contains(day) { completedByDay[day, default: []].insert(completion.taskId) }
        }
        for occurrence in deferredOccurrences {
            let day = calendar.startOfDay(for: occurrence.scheduledDate)
            if dayKeys.contains(day) { deferredByDay[day, default: []].insert(occurrence.taskId) }
        }

        return days.map { day in
            let key = calendar.startOfDay(for: day)
            let occurrences = occurrencesByDay[key] ?? []
            let load = occurrences.reduce(into: 0) { result, occurrence in
                result += durationsByTaskID[occurrence.taskId] ?? 0
            }
            return DayState(
                date: day,
                load: load,
                taskIDs: Set(occurrences.map(\.taskId)).union(completedByDay[key] ?? [])
                    .union(deferredByDay[key] ?? []),
                isExclusive: occurrences.contains {
                    (durationsByTaskID[$0.taskId] ?? 0) > dailyLimit
                }
            )
        }
    }

    private func priority(for kind: SchedulingCandidateKind) -> Int {
        switch kind {
        case .backlog:
            return 0
        case .overdue:
            return 1
        case .regular:
            return 2
        }
    }

    private func preferredDate(
        for candidate: SchedulingCandidate,
        days: [Date],
        dailyLimit: Int,
        dayStates: [DayState],
        calendar: Calendar,
        after previousAssignment: Date?
    ) -> Date? {
        let eligibleDays = days.filter { day in
            (previousAssignment.map { day > $0 } ?? true) && isEligible(
                candidate,
                for: day,
                dailyLimit: dailyLimit,
                dayStates: dayStates,
                calendar: calendar
            )
        }

        guard candidate.kind == .regular else {
            return eligibleDays.first
        }

        guard let firstEligibleDay = eligibleDays.first else {
            return nil
        }

        if candidate.preferredDate != nil, candidate.preferredIntervalDays != nil {
            return eligibleDays.dropFirst().reduce(firstEligibleDay) { preferredDay, day in
                isPreferredIntervalDay(
                    day, over: preferredDay, for: candidate, dayStates: dayStates, calendar: calendar
                )
                    ? day : preferredDay
            }
        }

        if let preferredDate = candidate.preferredDate {
            return eligibleDays.first(where: { $0 >= preferredDate }) ?? eligibleDays.last
        }

        return eligibleDays.dropFirst().reduce(firstEligibleDay) { preferredDay, day in
            isPreferredRegularDay(
                day,
                over: preferredDay,
                for: candidate,
                dayStates: dayStates,
                calendar: calendar
            ) ? day : preferredDay
        }
    }

    private func isPreferredIntervalDay(
        _ first: Date,
        over second: Date,
        for candidate: SchedulingCandidate,
        dayStates: [DayState],
        calendar: Calendar
    ) -> Bool {
        guard let preferredDate = candidate.preferredDate, let interval = candidate.preferredIntervalDays else {
            return first < second
        }
        let firstGap = intervalShortfall(for: candidate, on: first, interval: interval,
                                         dayStates: dayStates, calendar: calendar)
        let secondGap = intervalShortfall(for: candidate, on: second, interval: interval,
                                          dayStates: dayStates, calendar: calendar)
        if firstGap != secondGap { return firstGap < secondGap }

        let firstDistance = abs(calendar.dateComponents([.day], from: preferredDate, to: first).day ?? 0)
        let secondDistance = abs(calendar.dateComponents([.day], from: preferredDate, to: second).day ?? 0)
        if firstDistance != secondDistance { return firstDistance < secondDistance }
        if (first >= preferredDate) != (second >= preferredDate) { return first >= preferredDate }
        return isPreferredRegularDay(first, over: second, for: candidate, dayStates: dayStates, calendar: calendar)
    }

    private func intervalShortfall(
        for candidate: SchedulingCandidate,
        on date: Date,
        interval: Int,
        dayStates: [DayState],
        calendar: Calendar
    ) -> Int {
        let referenceDistance = candidate.spacingReferenceDates.compactMap {
            calendar.dateComponents([.day], from: $0, to: date).day.map(abs)
        }.min() ?? .max
        let plannedDistance = nearestOccurrenceDistance(
            for: candidate.task.id, from: date, dayStates: dayStates, calendar: calendar
        )
        let nearest = min(referenceDistance, plannedDistance)
        return nearest >= interval ? 0 : interval - nearest
    }

    private func isPreferredRegularDay(
        _ first: Date,
        over second: Date,
        for candidate: SchedulingCandidate,
        dayStates: [DayState],
        calendar: Calendar
    ) -> Bool {
        let firstSeparation = nearestOccurrenceDistance(
            for: candidate.task.id,
            from: first,
            dayStates: dayStates,
            calendar: calendar
        )
        let secondSeparation = nearestOccurrenceDistance(
            for: candidate.task.id,
            from: second,
            dayStates: dayStates,
            calendar: calendar
        )
        if firstSeparation != secondSeparation {
            return firstSeparation > secondSeparation
        }

        let firstVariance = projectedLoadVariance(
            placing: candidate,
            on: first,
            dayStates: dayStates
        )
        let secondVariance = projectedLoadVariance(
            placing: candidate,
            on: second,
            dayStates: dayStates
        )
        if firstVariance != secondVariance {
            return firstVariance < secondVariance
        }

        let firstResultingLoad = resultingLoad(
            placing: candidate,
            on: first,
            dayStates: dayStates
        )
        let secondResultingLoad = resultingLoad(
            placing: candidate,
            on: second,
            dayStates: dayStates
        )
        if firstResultingLoad != secondResultingLoad {
            return firstResultingLoad < secondResultingLoad
        }

        return first < second
    }

    private func nearestOccurrenceDistance(
        for taskID: UUID,
        from date: Date,
        dayStates: [DayState],
        calendar: Calendar
    ) -> Int {
        let occurrenceDates = dayStates
            .filter { $0.taskIDs.contains(taskID) }
            .map(\.date)
        guard !occurrenceDates.isEmpty else {
            return .max
        }

        return occurrenceDates.compactMap {
            calendar.dateComponents([.day], from: $0, to: date).day.map(abs)
        }.min() ?? 0
    }

    private func projectedLoadVariance(
        placing candidate: SchedulingCandidate,
        on date: Date,
        dayStates: [DayState]
    ) -> Double {
        let projectedLoads = dayStates.map { dayState in
            Double(dayState.load + (dayState.date == date ? candidate.effectiveDuration : 0))
        }
        guard !projectedLoads.isEmpty else {
            return 0
        }

        let average = projectedLoads.reduce(0, +) / Double(projectedLoads.count)
        return projectedLoads.reduce(0) { result, load in
            result + pow(load - average, 2)
        } / Double(projectedLoads.count)
    }

    private func resultingLoad(
        placing candidate: SchedulingCandidate,
        on date: Date,
        dayStates: [DayState]
    ) -> Int {
        guard let dayState = dayStates.first(where: { $0.date == date }) else {
            return .max
        }

        return dayState.load + candidate.effectiveDuration
    }

    private func isEligible(
        _ candidate: SchedulingCandidate,
        for day: Date,
        dailyLimit: Int,
        dayStates: [DayState],
        calendar: Calendar
    ) -> Bool {
        guard day >= calendar.startOfDay(for: candidate.earliestDate),
              candidate.latestDate.map({ day <= calendar.startOfDay(for: $0) }) ?? true,
              let dayState = dayStates.first(where: { $0.date == day }),
              !dayState.taskIDs.contains(candidate.task.id),
              !dayState.isExclusive
        else {
            return false
        }

        if candidate.effectiveDuration > dailyLimit {
            return dayState.load == 0
        }

        return dayState.load + candidate.effectiveDuration <= dailyLimit + 2
    }
}

// MARK: - DayState

private struct DayState {
    // MARK: - Properties

    let date: Date
    private(set) var load: Int
    private(set) var taskIDs: Set<UUID>
    private(set) var isExclusive: Bool

    // MARK: - Methods

    mutating func add(taskID: UUID, duration: Int, dailyLimit: Int) {
        load += duration
        taskIDs.insert(taskID)
        isExclusive = duration > dailyLimit
    }
}

private extension SchedulingCandidateAllocator {
    private func isOrderedBefore(
        _ first: SchedulingCandidate,
        than second: SchedulingCandidate,
        firstEligibleDayCount: Int,
        secondEligibleDayCount: Int
    ) -> Bool {
        if priority(for: first.kind) != priority(for: second.kind) {
            return priority(for: first.kind) < priority(for: second.kind)
        }
        if first.effectiveDuration != second.effectiveDuration {
            return first.effectiveDuration > second.effectiveDuration
        }
        if firstEligibleDayCount != secondEligibleDayCount {
            return firstEligibleDayCount < secondEligibleDayCount
        }
        if first.task.id != second.task.id {
            return first.task.id.uuidString < second.task.id.uuidString
        }
        if first.kind == .backlog, second.kind == .backlog,
           let firstDate = first.originalScheduledDate, let secondDate = second.originalScheduledDate,
           firstDate != secondDate {
            return firstDate < secondDate
        }
        if let firstDate = first.preferredDate, let secondDate = second.preferredDate, firstDate != secondDate {
            return firstDate < secondDate
        }
        return first.id.uuidString < second.id.uuidString
    }
}
