import SwiftUI

// MARK: - HomeScheduledTaskRowView

@MainActor
struct HomeScheduledTaskRowView: View {
    // MARK: - Properties

    let row: HomeScheduledTaskRow

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.name)
            if let roomName = row.roomName {
                Text(roomName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("\(row.duration) min")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
