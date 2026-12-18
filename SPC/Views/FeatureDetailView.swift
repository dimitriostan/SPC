//
//  FeatureDetailView.swift
//  SPC
//

import SwiftData
import SwiftUI

/// Status, control chart, capability and readings for one feature.
struct FeatureDetailView: View {
    let feature: Feature

    @Environment(\.modelContext) private var modelContext
    @AppStorage("showsTolerance") private var showsTolerance = true

    @State private var isMeasuring = false
    @State private var isEditing = false
    @State private var isImporting = false
    @State private var isConfirmingClear = false
    @State private var pdfURL: URL?

    var body: some View {
        let analysis = feature.analysis

        ScrollView {
            VStack(spacing: 16) {
                StatusCard(analysis: analysis, unit: feature.unit)

                if analysis.points.isEmpty {
                    if !analysis.pendingReadings.isEmpty {
                        pendingCard(analysis)
                    }
                    if feature.readings.isEmpty {
                        Button("Import Readings from File or Clipboard", systemImage: "square.and.arrow.down") {
                            isImporting = true
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                } else {
                    chartCard(analysis)
                    capabilityCard(analysis)
                    Card(title: "Normal Distribution", systemImage: "chart.bar.xaxis") {
                        NormalDistributionView(analysis: analysis, unit: feature.unit)
                    }
                    alertsCard(analysis)
                }

                if !feature.readings.isEmpty {
                    readingsCard
                }
            }
            .padding()
        }
        .navigationTitle(feature.name)
        .navigationSubtitle(feature.toleranceText)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                isMeasuring = true
            } label: {
                Label("Measure", systemImage: "ruler")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .toolbar {
            if let pdfURL {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: pdfURL, preview: SharePreview(String(localized: "\(feature.name) SPC Report", comment: "Title of the exported PDF. The variable is the feature name"), image: Image(systemName: "doc.richtext"))) {
                        Label("Export PDF", systemImage: "square.and.arrow.up")
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit Feature", systemImage: "pencil") { isEditing = true }
                    Button("Import Readings", systemImage: "square.and.arrow.down") { isImporting = true }
                    Toggle("Show Tolerance on Chart", systemImage: "ruler", isOn: $showsTolerance)
                    Divider()
                    Button("Delete All Readings", systemImage: "trash", role: .destructive) {
                        isConfirmingClear = true
                    }
                    .disabled(feature.readings.isEmpty)
                }
            }
        }
        .sheet(isPresented: $isMeasuring) {
            MeasureSheet(feature: feature)
        }
        .sheet(isPresented: $isEditing) {
            FeatureEditorView(feature: feature)
        }
        .sheet(isPresented: $isImporting) {
            ImportReadingsView(feature: feature)
        }
        .confirmationDialog("Delete all \(feature.readings.count) readings?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
            Button("Delete All Readings", role: .destructive) {
                withAnimation {
                    for reading in feature.readings { modelContext.delete(reading) }
                    feature.readings.removeAll()
                }
            }
        } message: {
            Text("The feature and its tolerance are kept. This can’t be undone.")
        }
        // Rebuild the PDF whenever the data changes, so Share is always current.
        .task(id: PDFKey(count: feature.readings.count, spec: feature.spec, name: feature.name)) {
            pdfURL = feature.readings.isEmpty ? nil : ReportPDF.render(feature)
        }
    }

    private struct PDFKey: Hashable {
        let count: Int
        let spec: FeatureSpec
        let name: String
    }

    // MARK: - Cards

    private func chartCard(_ analysis: SPCAnalysis) -> some View {
        Card(title: analysis.isUsingSubgroups ? "Averages (X̄ Chart)" : "Individuals Chart", systemImage: "chart.xyaxis.line") {
            ControlChart(analysis: analysis, unit: feature.unit, showsTolerance: showsTolerance)
                .frame(height: 240)

            Text(analysis.isUsingSubgroups ? "Range (R Chart)" : "Moving Range (MR Chart)")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)
            RangeChart(analysis: analysis, unit: feature.unit)
                .frame(height: 110)

            if analysis.hasProvisionalLimits {
                Label {
                    Text(analysis.isUsingSubgroups
                        ? LocalizedStringResource("Limits are provisional until you have \(SPCAnalysis.recommendedSamples) samples (\(analysis.points.count) so far).",
                                                  comment: "First variable: recommended number of samples. Second: samples collected so far")
                        : LocalizedStringResource("Limits are provisional until you have \(SPCAnalysis.recommendedSamples) readings (\(analysis.points.count) so far).",
                                                  comment: "First variable: recommended number of readings. Second: readings collected so far"))
                } icon: {
                    Image(systemName: "info.circle")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let limits = analysis.limits {
                HStack {
                    StatTile(title: "LCL", value: feature.unit.format(limits.lcl), color: .orange)
                    StatTile(title: "Centre", value: feature.unit.format(limits.center))
                    StatTile(title: "UCL", value: feature.unit.format(limits.ucl), color: .orange)
                }
            }
        }
    }

    private func capabilityCard(_ analysis: SPCAnalysis) -> some View {
        Card(title: "Capability", systemImage: "gauge.with.dots.needle.67percent") {
            HistogramChart(analysis: analysis, unit: feature.unit)
                .frame(height: 170)

            if let capability = analysis.capability {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        indexTile("Cp", capability.cp)
                        indexTile("Cpk", capability.cpk)
                        indexTile("Pp", capability.pp)
                        indexTile("Ppk", capability.ppk)
                    }
                }
                HStack {
                    StatTile(title: "Mean", value: feature.unit.format(capability.mean))
                    StatTile(title: "σ within", value: feature.unit.format(capability.withinSigma))
                    StatTile(title: "Out of tol", value: "\(analysis.outOfToleranceCount)",
                             color: analysis.outOfToleranceCount > 0 ? .red : .primary)
                }
                Text("Cpk of 1.33 or more means the process comfortably fits the tolerance. Below 1.0, expect scrap. Cp vs Cpk: if Cp is much higher, re-centring the offset would help.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Capability appears after a few more readings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func indexTile(_ title: LocalizedStringResource, _ value: Double?) -> some View {
        StatTile(title: title, value: value.indexText, color: value.map { CapabilityGrade($0).color } ?? .secondary)
    }

    @ViewBuilder
    private func alertsCard(_ analysis: SPCAnalysis) -> some View {
        let flagged = analysis.points.filter(\.isOutOfControl).reversed().prefix(6)
        if !flagged.isEmpty {
            Card(title: "Alerts", systemImage: "exclamationmark.triangle") {
                ForEach(Array(flagged)) { point in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Group {
                                if analysis.isUsingSubgroups {
                                    Text("Sample \(point.id)", comment: "Control chart point label. The variable is the sample number")
                                } else {
                                    Text("Part \(point.id)", comment: "Control chart point label. The variable is the part number")
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(point.date, format: .dateTime.day().month().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(point.violations.sorted { $0.rawValue < $1.rawValue }) { rule in
                            Label(rule.title, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    if point.id != flagged.last?.id { Divider() }
                }
            }
        }
    }

    private func pendingCard(_ analysis: SPCAnalysis) -> some View {
        Card(title: "First Sample", systemImage: "square.stack.3d.up") {
            Text("\(analysis.pendingReadings.count) of \(feature.subgroupSize) parts measured. The chart starts when the first sample is complete.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var readingsCard: some View {
        let recent = feature.orderedReadings.reversed().prefix(8)
        return Card(title: "Latest Readings", systemImage: "list.number") {
            ForEach(Array(recent)) { reading in
                ReadingRow(reading: reading, feature: feature)
                if reading.id != recent.last?.id { Divider() }
            }
            NavigationLink {
                ReadingsListView(feature: feature)
            } label: {
                Text("All \(feature.readings.count) Readings")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .padding(.top, 4)
        }
    }
}

/// Big status banner at the top of the screen.
private struct StatusCard: View {
    let analysis: SPCAnalysis
    let unit: LengthUnit

    var body: some View {
        let status = analysis.status

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: status.systemImage)
                    .font(.system(size: 34))
                    .foregroundStyle(status.color)
                    .symbolEffect(.bounce, value: analysis.readings.count)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title)
                        .font(.title2.bold())
                    Text(status.message(unit: unit))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let last = analysis.readings.last {
                HStack {
                    StatTile(title: "Last", value: unit.format(last.value),
                             color: analysis.isInTolerance(last.value) ? .primary : .red)
                    StatTile(title: "From nominal", value: unit.format(last.value - analysis.spec.nominal, signed: true))
                    StatTile(title: "Cpk", value: analysis.capability?.cpk.indexText ?? "—",
                             color: analysis.capability?.cpk.map { CapabilityGrade($0).color } ?? .secondary)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(status.color.opacity(0.12), in: .rect(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24).strokeBorder(status.color.opacity(0.3))
        }
        .animation(.smooth, value: analysis.readings.count)
    }
}

/// One reading: value, deviation and time.
struct ReadingRow: View {
    let reading: Reading
    let feature: Feature

    var body: some View {
        let inTolerance = reading.value >= feature.lsl - 1e-9 && reading.value <= feature.usl + 1e-9

        HStack {
            Image(systemName: inTolerance ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(inTolerance ? .green : .red)
            Text(feature.unit.format(reading.value))
                .font(.body.weight(.semibold))
                .monospacedDigit()
            Text(feature.unit.format(reading.value - feature.nominal, signed: true))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer()
            Text(reading.timestamp, format: .dateTime.day().month().hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every reading, newest first, with swipe to delete.
struct ReadingsListView: View {
    let feature: Feature

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        List {
            ForEach(feature.orderedReadings.reversed()) { reading in
                ReadingRow(reading: reading, feature: feature)
            }
            .onDelete { offsets in
                let readings = Array(feature.orderedReadings.reversed())
                withAnimation {
                    for index in offsets {
                        let reading = readings[index]
                        // Remove from the relationship too, so the chart updates straight away.
                        feature.readings.removeAll { $0.persistentModelID == reading.persistentModelID }
                        modelContext.delete(reading)
                    }
                }
            }
        }
        .navigationTitle("Readings")
        .overlay {
            if feature.readings.isEmpty {
                ContentUnavailableView("No Readings", systemImage: "ruler")
            }
        }
    }
}
