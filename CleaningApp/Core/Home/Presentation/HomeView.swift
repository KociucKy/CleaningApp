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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                        Text("Estimated time: ~\(presenter.todayEstimatedMinutes) min")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .modifier(HomeListEntranceModifier(index: 0, startedAt: entranceStartedAt))
                }
            }

            Section("home.tasks.title") {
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
                    taskRows
                }
            }

            if presenter.scheduleLoadError == nil {
                Section("home.activity.title") {
                    if let stats = presenter.gamificationStats {
                        HomeActivityHeatmapView(activityData: stats.activityData)
                            .padding(.vertical, 6)
                            .visualEffect { [scrollViewport, reduceMotion] content, geometry in
                                let scale = Self.scrollScale(frame: geometry.frame(in: .global), viewport: scrollViewport)
                                return content.scaleEffect(reduceMotion ? 1 : scale)
                            }
                            .modifier(HomeListEntranceModifier(index: presenter.todayScheduledTaskRows.count + 1, startedAt: entranceStartedAt))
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
                            .visualEffect { [scrollViewport, reduceMotion] content, geometry in
                                let scale = Self.scrollScale(frame: geometry.frame(in: .global), viewport: scrollViewport)
                                return content.scaleEffect(reduceMotion ? 1 : scale)
                            }
                            .modifier(HomeListEntranceModifier(index: presenter.todayScheduledTaskRows.count + 2, startedAt: entranceStartedAt))
                            .padding(2)
                            .removeListRowFormatting()
                    }

                    HomeActivityChartsView(rooms: stats.weeklyRoomCompletions, days: stats.dailyCompletionsThisWeek)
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
    private var taskRows: some View {
        if let emptyState = presenter.emptyState {
            emptyStateView(emptyState)
                .modifier(HomeListEntranceModifier(index: 0, startedAt: entranceStartedAt))
        }
        ForEach(Array(presenter.todayScheduledTaskRows.enumerated()), id: \.element.id) { index, row in
            scheduledTaskCard(row)
                .modifier(HomeListEntranceModifier(index: index + 1, startedAt: entranceStartedAt))
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !row.isCompleted, presenter.areTaskActionsEnabled {
                        Button("Move to tomorrow", systemImage: "calendar.badge.clock") {
                            presenter.onMoveToTomorrowTapped(row)
                        }
                        .tint(.accentColor)
                        Button("schedule.action.skip", systemImage: "arrowshape.turn.up.right") {
                            presenter.onSkipTaskTapped(row)
                        }
                        .tint(.orange)
                    }
                }
        }
        .disabled(!presenter.areTaskActionsEnabled)
    }

    private func scheduledTaskCard(_ task: ScheduleTaskRow) -> some View {
        Button {
            presenter.onCompletionToggled(task)
        } label: {
            ScheduleTaskCardView(task: task)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(task.accessibilityLabel)
        .accessibilityValue(task.statusDescription)
        .accessibilityHint(task.isCompleted ? Text("Undo completion") : Text("Mark as completed"))
    }

    private nonisolated static func scrollScale(frame: CGRect, viewport: CGRect) -> CGFloat {
        guard viewport.height > 0, frame.height > 0 else { return 1 }
        let visibleHeight = max(0, min(frame.maxY, viewport.maxY) - max(frame.minY, viewport.minY))
        let visibility = min(1, visibleHeight / min(frame.height, 160))
        return 0.88 + 0.12 * visibility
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
