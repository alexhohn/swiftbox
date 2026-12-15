import Charts
import HomeboxKit
import SwiftUI

struct StatisticsView: View {
    @Environment(SessionModel.self) private var session
    @Environment(InventoryStore.self) private var store
    @State private var model = StatisticsModel()
    @State private var period: StatisticsModel.Period = .month
    @State private var billOfMaterialsURL: URL?
    @State private var isExportingBill = false
    @State private var exportError: String?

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
                historySection
                billOfMaterialsSection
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
        .onChange(of: period) { _, _ in Task { await loadHistory() } }
        .alert(
            "Error", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } }),
            presenting: exportError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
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

    private var historySection: some View {
        Section {
            Picker("Period", selection: $period) {
                ForEach(StatisticsModel.Period.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)
            if let history = model.history {
                if history.entries.isEmpty {
                    Text("No price history recorded yet.").foregroundStyle(.secondary)
                } else {
                    PurchasePriceChart(entries: history.entries, currency: store.currencyCode)
                }
            } else {
                ProgressView()
            }
        } header: {
            Text("Purchase Price Over Time")
        } footer: {
            Text("Shows how the total purchase price recorded in Homebox changed over the selected period.")
        }
    }

    private var billOfMaterialsSection: some View {
        Section {
            Button {
                Task { await exportBillOfMaterials() }
            } label: {
                HStack {
                    Label("Export Bill of Materials (CSV)", systemImage: "square.and.arrow.down")
                    Spacer()
                    if isExportingBill { ProgressView() }
                }
            }
            .disabled(isExportingBill)
            .disabledWhenOffline()
            if let url = billOfMaterialsURL {
                ShareLink(item: url) {
                    Label("Share Bill of Materials", systemImage: "square.and.arrow.up")
                }
            }
        } header: {
            Text("Nomenclature")
        } footer: {
            Text("A CSV list of every item, its quantity and its components, generated by the server.")
        }
    }

    private func load() async {
        if let message = await session.run({ try await model.load(api: $0) }) { model.errorMessage = message }
        await loadHistory()
    }

    private func loadHistory() async {
        let selected = period
        if let message = await session.run({ try await model.loadHistory(api: $0, period: selected) }) {
            exportError = message
        }
    }

    private func exportBillOfMaterials() async {
        isExportingBill = true
        var data: Data?
        let message = await session.run { data = try await $0.billOfMaterials() }
        isExportingBill = false
        guard let data else {
            exportError = message
            return
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "bill-of-materials.csv")
        do {
            try data.write(to: url, options: .atomic)
            billOfMaterialsURL = url
        } catch {
            exportError = error.localizedDescription
        }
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
                y: .value("Name", bar.name),
                height: .ratio(0.5)
            )
            .foregroundStyle(bar.id == StatisticsModel.otherID ? AnyShapeStyle(.gray.opacity(0.5)) : AnyShapeStyle(Color.accentColor.gradient))
            .cornerRadius(6)
            // The name sits right above its own bar: as a y-axis label it
            // could overlap the bar of the row above.
            .annotation(position: .top, alignment: .leading, spacing: 4) {
                Text(bar.name)
                    .font(.subheadline)
                    .lineLimit(1)
            }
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
        .chartYAxis(.hidden)
        .chartYScale(domain: bars.map(\.name))
        .frame(height: CGFloat(bars.count) * 58)
        // Each bar is centred in its row, so the last row leaves a quarter
        // of its height empty under the bar.
        .padding(.bottom, -12)
    }

    private var maxValue: Double { bars.map(\.total).max() ?? 1 }
}

struct PurchasePriceChart: View {
    let entries: [ValueOverTimeEntry]
    let currency: String

    private var sorted: [ValueOverTimeEntry] {
        entries.sorted { $0.date < $1.date }
    }

    /// At most four dates, always ending on the last one: Swift Charts
    /// truncates a label wider than the gap between two ticks.
    private var dateTicks: [Date] {
        let dates = sorted.map(\.date)
        guard !dates.isEmpty else { return [] }
        let step = max(1, Int((Double(dates.count) / 4).rounded(.up)))
        return stride(from: dates.count - 1, through: 0, by: -step).map { dates[$0] }.reversed()
    }

    /// Day and month, plus the year when the dates span about a year (the
    /// first and last labels would otherwise read the same).
    private var dateFormat: Date.FormatStyle {
        let dates = sorted.map(\.date)
        let span = (dates.last ?? .now).timeIntervalSince(dates.first ?? .now)
        let base = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return span > 330 * 86_400 ? base.year(.twoDigits) : base
    }

    var body: some View {
        Chart(sorted) { entry in
            LineMark(
                x: .value("Date", entry.date),
                y: .value("Value", entry.value)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(Color.accentColor)
            PointMark(
                x: .value("Date", entry.date),
                y: .value("Value", entry.value)
            )
            .foregroundStyle(Color.accentColor)
            .symbolSize(20)
        }
        // Room after the last point, or Swift Charts cuts its date label.
        .chartXScale(range: .plotDimension(endPadding: 24))
        .chartXAxis {
            AxisMarks(values: dateTicks) { value in
                // The last date ends on its tick, so it stays inside the chart.
                AxisValueLabel(format: dateFormat,
                               anchor: value.index == value.count - 1 ? .topTrailing : nil)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(Money.format(amount, currency: currency))
                    }
                }
            }
        }
        .frame(height: 190)
        .padding(.vertical, 8)
        .accessibilityLabel(String(localized: "Purchase price over time"))
    }
}

#if DEBUG
#Preview {
    NavigationStack { StatisticsView() }.previewEnvironment()
}
#endif
