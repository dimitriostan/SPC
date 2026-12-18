//
//  FeatureListView.swift
//  SPC
//

import Charts
import SwiftData
import SwiftUI

/// SPC section: every monitored feature with its live status. Lives in the main
/// screen's NavigationStack so Back returns to the SPC / GD&T menu.
struct FeatureListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Feature.createdAt, order: .reverse) private var features: [Feature]

    @State private var isAddingFeature = false
    @State private var featurePendingDelete: Feature?

    var body: some View {
        List {
            ForEach(features) { feature in
                NavigationLink(value: feature) {
                    FeatureRow(feature: feature)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        featurePendingDelete = feature
                    }
                }
            }
        }
        .navigationTitle("SPC")
        .navigationDestination(for: Feature.self) { feature in
            FeatureDetailView(feature: feature)
        }
        .overlay {
            if features.isEmpty {
                emptyState
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Feature", systemImage: "plus") {
                    isAddingFeature = true
                }
            }
        }
        .sheet(isPresented: $isAddingFeature) {
            FeatureEditorView(feature: nil)
        }
        .confirmationDialog(
            Text(featurePendingDelete.map { String(localized: "Delete \($0.name)?", comment: "Confirmation title. The variable is a feature name") }
                 ?? String(localized: "Delete feature?")),
            isPresented: Binding(
                get: { featurePendingDelete != nil },
                set: { if !$0 { featurePendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Feature and Readings", role: .destructive) {
                if let featurePendingDelete {
                    withAnimation { modelContext.delete(featurePendingDelete) }
                }
            }
        } message: {
            Text("All of its readings will be deleted too. This can’t be undone.")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Features", systemImage: "chart.xyaxis.line")
        } description: {
            Text("Add a dimension from your drawing — like a bore or a length — and start charting your readings.")
        } actions: {
            Button("Add Feature", systemImage: "plus") {
                isAddingFeature = true
            }
            .buttonStyle(.glassProminent)

            Button("Try Sample Data") {
                withAnimation { SampleData.insert(into: modelContext) }
            }
            .buttonStyle(.glass)
        }
    }
}

/// Name, tolerance, a mini chart and the current status.
private struct FeatureRow: View {
    let feature: Feature

    var body: some View {
        let analysis = feature.analysis

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.name)
                        .font(.headline)
                    if !feature.partNumber.isEmpty {
                        Text(feature.partNumber)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                StatusPill(status: analysis.status)
            }

            Text(feature.toleranceText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)

            if analysis.points.count >= 2 {
                Sparkline(analysis: analysis)
                    .frame(height: 44)
            }

            HStack {
                Text("^[\(feature.readings.count) reading](inflect: true)")
                if analysis.isUsingSubgroups {
                    Text("· \(feature.subgroupSize) per sample")
                }
                Spacer()
                if let cpk = analysis.capability?.cpk {
                    Text("Cpk \(Optional(cpk).indexText)")
                        .foregroundStyle(CapabilityGrade(cpk).color)
                        .fontWeight(.semibold)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// The last 25 samples with control limits, without axes.
private struct Sparkline: View {
    let analysis: SPCAnalysis

    var body: some View {
        let points = Array(analysis.points.suffix(25))

        Chart {
            if let limits = analysis.limits {
                RuleMark(y: .value("UCL", limits.ucl))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.orange.opacity(0.6))
                RuleMark(y: .value("LCL", limits.lcl))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.orange.opacity(0.6))
            }
            ForEach(points) { point in
                LineMark(x: .value("Sample", point.id), y: .value("Value", point.value))
                    .foregroundStyle(Color.accentColor)
                    .interpolationMethod(.monotone)
            }
            if let last = points.last {
                PointMark(x: .value("Sample", last.id), y: .value("Value", last.value))
                    .foregroundStyle(analysis.status.color)
                    .symbolSize(40)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { FeatureListView() }
        .modelContainer(for: [Feature.self, Reading.self], inMemory: true)
}
