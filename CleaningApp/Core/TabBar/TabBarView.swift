import SwiftUI

// MARK: - Tab Bar Selection

extension EnvironmentValues {
    @Entry var tabBarSelection: String?
    @Entry var tabBarSelectionBinding: Binding<String?>?
}

// MARK: - TabBarScreen

struct TabBarScreen: Identifiable {
    // MARK: - Properties

    var id: String {
        title
    }

    let title: String
    let systemImage: String
    let role: TabRole?
    let minimizeBehavior: TabBarMinimizeBehavior
    @ViewBuilder var screen: () -> AnyView

    // MARK: - Init

    init(
        title: String,
        systemImage: String,
        role: TabRole? = nil,
        minimizeBehavior: TabBarMinimizeBehavior = .automatic,
        screen: @escaping () -> AnyView
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.minimizeBehavior = minimizeBehavior
        self.screen = screen
    }
}

// MARK: - TabBarView

struct TabBarView: View {
    // MARK: - Properties

    var tabs: [TabBarScreen]
    @State private var selectedTabID: String?

    // MARK: - Body

    var body: some View {
        TabView(selection: $selectedTabID) {
            ForEach(tabs) { tab in
                if let role = tab.role {
                    Tab(value: tab.id, role: role) {
                        tabView(tab)
                    }
                } else {
                    Tab(tab.title, systemImage: tab.systemImage, value: tab.id) {
                        tab.screen()
                    }
                }
            }
        }
        .tabBarMinimizeBehavior(
            tabs.first(where: { $0.id == selectedTabID })?.minimizeBehavior ?? tabs.first?.minimizeBehavior ?? .automatic
        )
        .environment(\.tabBarSelection, selectedTabID)
        .environment(\.tabBarSelectionBinding, $selectedTabID)
    }

    // MARK: - Views

    private func tabView(_ tab: TabBarScreen) -> some View {
        tab.screen()
            .tabItem {
                Label(tab.title, systemImage: tab.systemImage)
            }
    }
}
