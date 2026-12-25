import SwiftUI

// MARK: - HomeActivityCardView

@MainActor
struct HomeActivityCardView<Details: View>: View {
    // MARK: - Properties

    let metric: HomeActivityMetric
    let summary: Text
    let isExpanded: Bool
    let colors: HomeActivityCardColors
    let onToggle: () -> Void
    @ViewBuilder let details: () -> Details

    // MARK: - Body

    var body: some View {
        let appearance = metric.appearance
        let shape = RoundedRectangle(cornerRadius: 14)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: appearance.icon)
                            .foregroundStyle(colors.accentInk(appearance.color))
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(colors.secondaryInk)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .accessibilityHidden(true)
                    Text(appearance.title)
                        .font(.subheadline)
                        .foregroundStyle(colors.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    summary
                        .font(metric == .mostCompleted ? .headline : .title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(colors.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isExpanded ? Text("home.activity.expanded") : Text("home.activity.collapsed"))

            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    details()
                }
                .font(.subheadline)
                .foregroundStyle(colors.primaryInk, colors.secondaryInk)
                .padding([.horizontal, .bottom], 12)
                .transition(.opacity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { colors.surface(appearance.color) }
        .clipShape(shape)
    }
}
