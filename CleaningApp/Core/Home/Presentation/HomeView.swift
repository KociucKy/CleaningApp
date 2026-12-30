// swiftformat:disable sortImports
import SwiftUI
import FulhamKit
import NavigationKit

// swiftformat:enable sortImports

// MARK: - HomeView

@MainActor
struct HomeView: View {
    // MARK: - Properties

    @State private var presenter: HomeViewPresenter
    @State private var scrollViewport: CGRect = .zero
    @State private var entranceStartedAt: Date?
    @State private var isEntranceActive = false
    @Environment(\.homeCompletionConfettiTrigger) private var homeCompletionConfettiTrigger
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tabBarSelection) private var selectedTab

    // MARK: - Init

    init(presenter: HomeViewPresenter) {
        _presenter = State(initialValue: presenter)
    }

    // MARK: - Body

    var body: some View {
        // Because of the animation I'll be moving on from List here to my custom solution that'll be implemented in FulhamKit
        List {
            if presenter.scheduleLoadError == nil, presenter.todayScheduledTaskRows.isNotEmpty {
                Section("home.progress.title") {
                    VStack(alignment: .leading, spacing: 12) {
                        progressSummary(total: presenter.todayScheduledTaskRows.count)
                        if presenter.remainingMinutes > 0 {
                            Text(String(localized: .init(
                                "home.progress.remaining_time", defaultValue: "Time left: ~\(presenter.remainingMinutes) min"
                            )))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .modifier(HomeListEntranceModifier(index: 0, startedAt: entranceStartedAt))
                }
            }

            Section {
                if let message = presenter.scheduleLoadError {
                    ContentUnavailableView {
                        Label("schedule.error.load_title", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("schedule.action.try_again", systemImage: "arrow.clockwise") {
                            presenter.refreshToday()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    taskContent
                    if presenter.todayScheduledTaskRows.isNotEmpty {
                        Button {
                            presenter.onViewScheduleTapped()
                        } label: {
                            HStack {
                                Label("home.next_task.view_schedule", systemImage: "calendar")
                                Spacer()
                                if presenter.otherRemainingTaskCount > 0 {
                                    Text(String.localizedStringWithFormat(
                                        String(localized: "home.next_task.more_count"),
                                        Int64(presenter.otherRemainingTaskCount)
                                    ))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            if presenter.scheduleLoadError == nil {
                Section("home.activity.title") {
                    if let stats = presenter.gamificationStats {
                        HomeActivityHeatmapView(activityData: stats.activityData)
                            .padding(.vertical, 6)
                            .modifier(HomeListEntranceModifier(
                                index: 2,
                                startedAt: entranceStartedAt,
                                scrollViewport: scrollViewport
                            ))
                    } else if presenter.isActivityUnavailable {
                        Text("home.activity.unavailable")
                            .foregroundStyle(.secondary)
                        Button("schedule.action.try_again", systemImage: "arrow.clockwise") {
                            presenter.refreshToday()
                        }
                    } else {
                        ProgressView()
                    }
                }

                if let stats = presenter.gamificationStats {
                    Section("home.activity.summary_title") {
                        HomeActivityView(stats: stats)
                            .modifier(HomeListEntranceModifier(
                                index: 3,
                                startedAt: entranceStartedAt,
                                scrollViewport: scrollViewport
                            ))
                            .padding(2)
                            .removeListRowFormatting()
                    }

                    HomeActivityChartsView(
                        thisWeek: stats.thisWeekCompletions,
                        lastWeek: stats.lastWeekCompletions,
                        entranceIndex: 4,
                        entranceStartedAt: entranceStartedAt,
                        scrollViewport: scrollViewport
                    )
                }
            }
        }
        .sensoryFeedback(.success, trigger: presenter.completionCelebrationTrigger)
        .onChange(of: presenter.completionCelebrationTrigger) {
            homeCompletionConfettiTrigger?.wrappedValue += 1
        }
        .onGeometryChange(for: CGRect.self) { geometry in
            geometry.frame(in: .global)
        } action: { viewport in
            scrollViewport = viewport
        }
        .navigationTitle(Text(presenter.today, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()))
        .toolbarTitleDisplayMode(.inlineLarge)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onAppear {
            if isSelectedTab {
                startEntrance()
            }
            presenter.refreshToday()
        }
        .onDisappear {
            isEntranceActive = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isSelectedTab {
                presenter.refreshToday()
            }
        }
        .onChange(of: presenter.scheduleRevision) { _, _ in
            if scenePhase == .active, isSelectedTab {
                presenter.refreshIfScheduleChanged()
            }
        }
        .onChange(of: selectedTab) { _, _ in
            if isSelectedTab {
                startEntrance()
                if scenePhase == .active {
                    presenter.refreshIfScheduleChanged()
                }
            } else {
                isEntranceActive = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            if scenePhase == .active, isSelectedTab {
                presenter.refreshToday()
            }
        }
        .onChange(of: presenter.onboardingCompletionToken) { _, _ in
            presenter.refreshToday()
        }
        .toolbar {
            #if DEV || MOCK
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        presenter.showDevSettings()
                    } label: {
                        Image(systemName: "hammer.fill")
                    }
                }
            #endif
        }
    }

    // MARK: - Views

    @ViewBuilder
    private var taskContent: some View {
        if let task = presenter.nextTask {
            HomeNextTaskView(task: task) {
                presenter.onCompletionToggled(task)
            }
            .contextMenu {
                Button("Move to tomorrow", systemImage: "calendar.badge.clock") {
                    presenter.onMoveToTomorrowTapped(task)
                }
                Button("schedule.action.skip", systemImage: "arrowshape.turn.up.right") {
                    presenter.onSkipTaskTapped(task)
                }
            }
            .accessibilityAction(named: Text("Move to tomorrow")) {
                presenter.onMoveToTomorrowTapped(task)
            }
            .accessibilityAction(named: Text("schedule.action.skip")) {
                presenter.onSkipTaskTapped(task)
            }
            .disabled(!presenter.areTaskActionsEnabled)
            .padding(.horizontal, 16)
            .modifier(HomeListEntranceModifier(index: 1, startedAt: entranceStartedAt))
            .removeListRowFormatting()
        } else if let emptyState = presenter.emptyState {
            emptyStateView(emptyState)
                .modifier(HomeListEntranceModifier(index: 0, startedAt: entranceStartedAt))
        } else if presenter.todayScheduledTaskRows.isNotEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("home.completed.title", systemImage: "checkmark.seal.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.green)
                Text("home.completed.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .modifier(HomeListEntranceModifier(index: 1, startedAt: entranceStartedAt))
        }
    }

    @ViewBuilder
    private func emptyStateView(_ state: HomeViewPresenter.EmptyState) -> some View {
        switch state {
        case .needsSetup:
            ContentUnavailableView {
                Label("Set up your cleaning plan", systemImage: "house")
            } description: {
                Text("Add rooms and cleaning tasks to get started.")
            } actions: {
                Button("Open Rooms") {
                    presenter.onOpenRoomsTapped()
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

    private func progressSummary(total: Int) -> some View {
        let completed = presenter.completedTaskCount
        return VStack(alignment: .leading, spacing: 8) {
            ScheduleProgressView(
                completedTaskCount: completed,
                total: total,
                height: 12,
                fillColor: completed == total ? .green : .accentColor
            )
            HStack(alignment: .firstTextBaseline) {
                Text("\(completed) of \(total) completed")
                Spacer(minLength: 8)
                Text(Double(completed) / Double(total), format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
        }
    }

    private var isSelectedTab: Bool {
        selectedTab.map { $0 == String(localized: "tab.home") } ?? true
    }

    private func startEntrance() {
        guard !isEntranceActive else { return }
        isEntranceActive = true
        entranceStartedAt = .now
    }
}

// MARK: - Preview

#Preview {
    let container = DevPreview.shared.container
    let builder = CoreBuilder(interactor: CoreInteractor(container: container))

    return RouterView { router in
        builder.homeView(router: router)
    }
    .modifier(HomeCompletionCelebrationModifier())
}

#Preview("Setup needed") {
    let preview = DevPreview(
        roomRepository: MockRoomRepository(items: []),
        taskRepository: MockRoomTaskRepository(items: [])
    )
    let builder = CoreBuilder(interactor: CoreInteractor(container: preview.container))
    return builder.tabBarView()
}

#Preview("In progress") {
    homeDashboardPreview(completedCount: 1)
}

#Preview("All completed") {
    homeDashboardPreview(completedCount: 3)
}

@MainActor
private func homeDashboardPreview(completedCount: Int) -> some View {
    let room = RoomEntity(name: "Kitchen", icon: "Kitchen", isCustom: false)
    let tasks = ["Wipe the counters", "Clean the sink", "Sweep the floor"].map { name in
        RoomTaskEntity(name: name, room: room, frequencyEncoded: FrequencyEncoder().encode(.daily), estimatedDuration: 10)
    }
    let preview = DevPreview(
        roomRepository: MockRoomRepository(items: [room]),
        taskRepository: MockRoomTaskRepository(items: tasks)
    )
    let today = Calendar.current.startOfDay(for: .now)
    for (index, task) in tasks.enumerated() {
        let occurrence = ScheduledTask(
            taskId: task.id, scheduledDate: today, status: index < completedCount ? .completed : .planned
        )
        try? preview.scheduledTaskManager.save(occurrence)
        if index < completedCount {
            try? preview.completedTaskManager.save(CompletedTask(
                taskId: task.id, roomId: room.id, roomName: room.name, taskName: task.name,
                scheduledTaskId: occurrence.id, completedAt: today
            ))
        }
    }
    let builder = CoreBuilder(interactor: CoreInteractor(container: preview.container))
    return RouterView { router in
        builder.homeView(router: router)
    }
    .modifier(HomeCompletionCelebrationModifier())
}
