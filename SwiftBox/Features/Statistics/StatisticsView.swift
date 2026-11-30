import Charts
import HomeboxKit
import SwiftUI

struct StatisticsView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model = StatisticsModel()

    var body: some View {
        List {
            if let totals = model.totals {
                Section {
                    summary(totals)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                chartSection(String(localized: "Value by Location"), bars: model.byLocation,
                             empty: String(localized: "No purchase price recorded in a location yet."))
                chartSection(String(localized: "Value by Tag"), bars: model.byTag,
                             empty: String(localized: "No purchase price recorded on a tagged item yet."))
                Section {
                } footer: {
                    Text("Values are purchase prices. The total counts each unit; the charts count each item once, under the location it is directly in.")
                }
            }
        }
        .overlay {
            if model.totals == nil {
                if let message = model.errorMessage {
                    ContentUnavailableView {
                        Label("Cannot Load Statistics", systemImage: "wifi.exclamationmark")
                    } description: { Text(message) } actions: {
                        Button("Retry") { Task { await load() } }.buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle("Statistics")
        .task(id: store.revision) { await load() }
        .refreshable { await load() }
    }

    // MARK: Summary

    private func summary(_ totals: GroupStatistics) -> some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Total Value").font(.subheadline).foregroundStyle(.secondary)
                Text(Money.format(totals.totalItemPrice, currency: store.currencyCode))
                    .font(.largeTitle.bold())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.background, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .combine)

            HStack(spacing: 12) {
                tile("Items", value: totals.totalItems, systemImage: "shippingbox")
                tile("Locations", value: totals.totalLocations, systemImage: "mappin.and.ellipse")
                tile("Tags", value: totals.totalTags, systemImage: "tag")
            }
            if totals.totalWithWarranty > 0 {
                Label("\(totals.totalWithWarranty) item(s) under warranty", systemImage: "checkmark.shield")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func tile(_ title: LocalizedStringKey, value: Int, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage).foregroundStyle(.tint)
            Text(value, format: .number).font(.title2.bold()).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    // MARK: Charts

    @ViewBuilder
    private func chartSection(_ title: String, bars: [OrganizerTotal], empty: String) -> some View {
        Section(title) {
            if bars.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            } else {
                ValueBarChart(bars: bars, currency: store.currencyCode)
                    .padding(.vertical, 8)
            }
        }
    }

    private func load() async {
        if let message = await session.run({ try await model.load(api: $0) }) { model.errorMessage = message }
    }
}

/// Horizontal bars, largest first, with the amount at the end of each bar.
struct ValueBarChart: View {
    let bars: [OrganizerTotal]
    let currency: String

    var body: some View {
        Chart(bars) { bar in
            BarMark(
                x: .value("Value", bar.total),
                y: .value("Name", bar.name)
            )
            .foregroundStyle(bar.id == StatisticsModel.otherID ? AnyShapeStyle(.gray.opacity(0.5)) : AnyShapeStyle(Color.accentColor.gradient))
            .cornerRadius(6)
            .annotation(position: .trailing, alignment: .leading, spacing: 6) {
                Text(Money.format(bar.total, currency: currency))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(bar.name)
            .accessibilityValue(Money.format(bar.total, currency: currency))
        }
        .chartXAxis(.hidden)
        .chartXScale(domain: 0...(maxValue * 1.35))
        .chartYAxis {
            AxisMarks { _ in
                AxisValueLabel().font(.subheadline)
            }
        }
        .chartYScale(domain: bars.map(\.name))
        .frame(height: CGFloat(bars.count) * 38 + 8)
    }

    private var maxValue: Double { bars.map(\.total).max() ?? 1 }
}

#if DEBUG
#Preview {
    NavigationStack { StatisticsView() }.previewEnvironment()
}
#endif
