//
//  ControlCharts.swift
//  SPC
//

import Charts
import SwiftUI

/// The main control chart: readings (or subgroup averages) against control limits
/// and, optionally, the drawing tolerance.
struct ControlChart: View {
    let analysis: SPCAnalysis
    let unit: LengthUnit
    var showsTolerance = true
    /// Off for the PDF: shows every point with no scrolling or selection.
    var isInteractive = true

    @State private var selectedSample: Int?

    private var visibleLength: Int {
        isInteractive ? min(max(analysis.points.count, 2), 30) : max(analysis.points.count, 2)
    }

    var body: some View {
        Chart {
            limitMarks
            ForEach(analysis.points) { point in
                LineMark(x: .value("Sample", point.id), y: .value("Size", point.value))
                    .foregroundStyle(Color.accentColor.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            ForEach(analysis.points) { point in
                PointMark(x: .value("Sample", point.id), y: .value("Size", point.value))
                    .foregroundStyle(color(for: point))
                    .symbol(isOutOfTolerance(point) ? .cross : .circle)
                    .symbolSize(point.isOutOfControl || isOutOfTolerance(point) ? 70 : 28)
            }
            if let selected = analysis.points.first(where: { $0.id == selectedSample }) {
                RuleMark(x: .value("Sample", selected.id))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        PointCallout(point: selected, unit: unit, isSubgroup: analysis.isUsingSubgroups)
                    }
            }
        }
        .chartYScale(domain: yDomain)
        .chartXScale(domain: 0.5 ... Double(max(analysis.points.count, 1)) + 0.5)
        .chartXAxisLabel(analysis.isUsingSubgroups ? "Sample" : "Part")
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let size = value.as(Double.self) {
                        Text(unit.format(size)).monospacedDigit()
                    }
                }
            }
        }
        .chartScrollableAxes(isInteractive && analysis.points.count > visibleLength ? .horizontal : [])
        .chartXVisibleDomain(length: Double(visibleLength))
        .chartScrollPosition(initialX: Double(max(analysis.points.count - visibleLength, 0)) + 0.5)
        .chartXSelection(value: $selectedSample)
        .sensoryFeedback(.selection, trigger: selectedSample)
        .accessibilityLabel("Control chart")
        .accessibilityValue(accessibilitySummary)
    }

    @ChartContentBuilder
    private var limitMarks: some ChartContent {
        if showsTolerance {
            RectangleMark(yStart: .value("LSL", analysis.spec.lsl), yEnd: .value("USL", analysis.spec.usl))
                .foregroundStyle(.green.opacity(0.07))
            limitLine("USL", analysis.spec.usl, color: .red, dash: [6, 3])
            limitLine("LSL", analysis.spec.lsl, color: .red, dash: [6, 3])
        }
        if let limits = analysis.limits {
            limitLine("UCL", limits.ucl, color: .orange, dash: [3, 3])
            limitLine(analysis.isUsingSubgroups ? "X̄̄" : "X̄", limits.center, color: .secondary, dash: [])
            limitLine("LCL", limits.lcl, color: .orange, dash: [3, 3])
        }
    }

    private func limitLine(_ label: String, _ y: Double, color: Color, dash: [CGFloat]) -> some ChartContent {
        RuleMark(y: .value(label, y))
            .foregroundStyle(color.opacity(0.8))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: dash))
            .annotation(position: .top, alignment: .trailing, spacing: 1) {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)
            }
    }

    private var yDomain: ClosedRange<Double> {
        var values = analysis.points.map(\.value)
        if let limits = analysis.limits { values += [limits.ucl, limits.lcl] }
        if showsTolerance || values.isEmpty { values += [analysis.spec.lsl, analysis.spec.usl] }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.12, 1e-6)
        return (low - pad) ... (high + pad)
    }

    private func isOutOfTolerance(_ point: SPCPoint) -> Bool {
        point.readings.contains { !analysis.isInTolerance($0) }
    }

    private func color(for point: SPCPoint) -> Color {
        if isOutOfTolerance(point) { return .red }
        if point.isOutOfControl { return .orange }
        return .accentColor
    }

    private var accessibilitySummary: String {
        guard let last = analysis.points.last else { return String(localized: "No readings") }
        let samples = String(localized: "\(analysis.points.count) samples", comment: "Number of points on a control chart. Needs plural forms")
        let alerts = String(localized: "\(analysis.violationCount) alerts", comment: "Number of control chart alerts. Needs plural forms")
        let latest = String(localized: "latest \(unit.format(last.value)) \(unit.symbol)", comment: "VoiceOver: the most recent value, e.g. ‘latest 12.004 mm’")
        return [samples, latest, alerts].formatted(.list(type: .and, width: .narrow))
    }
}

/// Moving range (I-MR) or subgroup range (X̄-R) chart.
struct RangeChart: View {
    let analysis: SPCAnalysis
    let unit: LengthUnit
    var isInteractive = true

    private var points: [SPCPoint] { analysis.points.filter { $0.range != nil } }

    private var visibleLength: Int {
        isInteractive ? min(max(analysis.points.count, 2), 30) : max(analysis.points.count, 2)
    }

    var body: some View {
        Chart {
            if let limits = analysis.limits {
                RuleMark(y: .value("UCL", limits.rangeUCL))
                    .foregroundStyle(.orange.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .trailing, spacing: 1) {
                        Text("UCL").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    }
                RuleMark(y: .value("Average", limits.rangeCenter))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(points) { point in
                if let range = point.range {
                    LineMark(x: .value("Sample", point.id), y: .value("Range", range))
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                    PointMark(x: .value("Sample", point.id), y: .value("Range", range))
                        .foregroundStyle(range > (analysis.limits?.rangeUCL ?? .infinity) ? Color.orange : Color.accentColor)
                        .symbolSize(18)
                }
            }
        }
        .chartXScale(domain: 0.5 ... Double(max(analysis.points.count, 1)) + 0.5)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let size = value.as(Double.self) {
                        Text(unit.format(size)).monospacedDigit()
                    }
                }
            }
        }
        .chartScrollableAxes(isInteractive && analysis.points.count > visibleLength ? .horizontal : [])
        .chartXVisibleDomain(length: Double(visibleLength))
        .chartScrollPosition(initialX: Double(max(analysis.points.count - visibleLength, 0)) + 0.5)
        .accessibilityLabel(analysis.isUsingSubgroups ? "Range chart" : "Moving range chart")
    }
}

/// Details for the tapped sample.
private struct PointCallout: View {
    let point: SPCPoint
    let unit: LengthUnit
    let isSubgroup: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Group {
                if isSubgroup {
                    Text("Sample \(point.id)", comment: "Control chart point label. The variable is the sample number")
                } else {
                    Text("Part \(point.id)", comment: "Control chart point label. The variable is the part number")
                }
            }
            .font(.caption.weight(.semibold))
            Text("\(unit.format(point.value)) \(unit.symbol)")
                .font(.callout.weight(.bold))
                .monospacedDigit()
            if isSubgroup {
                Text(point.readings.map { unit.format($0) }.joined(separator: "  "))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(point.date, format: .dateTime.hour().minute())
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(point.violations.sorted { $0.rawValue < $1.rawValue }) { rule in
                Label(rule.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(8)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
    }
}

/// Spread of the readings compared to the tolerance, with a fitted bell curve.
struct HistogramChart: View {
    let analysis: SPCAnalysis
    let unit: LengthUnit

    private struct Bin: Identifiable {
        let id: Int
        let start: Double
        let end: Double
        let count: Int
    }

    private var values: [Double] { analysis.readings.map(\.value) }

    private var bins: [Bin] {
        guard let low = values.min(), let high = values.max() else { return [] }
        let lower = min(low, analysis.spec.lsl), upper = max(high, analysis.spec.usl)
        let count = min(max(Int(Double(values.count).squareRoot()), 6), 16)
        let width = max((upper - lower) / Double(count), 1e-9)
        var counts = Array(repeating: 0, count: count)
        for value in values {
            let index = min(max(Int((value - lower) / width), 0), count - 1)
            counts[index] += 1
        }
        return counts.enumerated().map { index, n in
            Bin(id: index, start: lower + Double(index) * width, end: lower + Double(index + 1) * width, count: n)
        }
    }

    /// Normal curve scaled to the histogram's counts.
    private var curve: [(x: Double, y: Double)] {
        guard let capability = analysis.capability, capability.overallSigma > 0,
              let first = bins.first, let last = bins.last else { return [] }
        let sigma = capability.overallSigma, mu = capability.mean
        let width = first.end - first.start
        let scale = Double(values.count) * width / (sigma * (2 * Double.pi).squareRoot())
        return stride(from: 0, through: 60, by: 1).map { step in
            let x = first.start + (last.end - first.start) * Double(step) / 60
            let z = (x - mu) / sigma
            return (x, scale * exp(-0.5 * z * z))
        }
    }

    var body: some View {
        Chart {
            ForEach(bins) { bin in
                BarMark(
                    xStart: .value("From", bin.start),
                    xEnd: .value("To", bin.end),
                    y: .value("Parts", bin.count)
                )
                .foregroundStyle(Color.accentColor.gradient)
                .clipShape(.rect(cornerRadius: 3))
            }
            ForEach(curve, id: \.x) { point in
                LineMark(x: .value("Size", point.x), y: .value("Parts", point.y))
                    .foregroundStyle(.primary.opacity(0.6))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            specLine("LSL", analysis.spec.lsl)
            specLine("USL", analysis.spec.usl)
            RuleMark(x: .value("Nominal", analysis.spec.nominal))
                .foregroundStyle(.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
        }
        .chartXAxis {
            AxisMarks(values: [analysis.spec.lsl, analysis.spec.nominal, analysis.spec.usl]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let size = value.as(Double.self) {
                        Text(unit.format(size)).monospacedDigit()
                    }
                }
            }
        }
        .chartYAxisLabel("Parts")
        .accessibilityLabel("Histogram of readings against the tolerance")
    }

    private func specLine(_ label: String, _ x: Double) -> some ChartContent {
        RuleMark(x: .value(label, x))
            .foregroundStyle(.red)
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 3]))
            .annotation(position: .top, spacing: 2) {
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.red)
            }
    }
}
