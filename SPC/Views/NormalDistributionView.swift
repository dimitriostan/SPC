//
//  NormalDistributionView.swift
//  SPC
//

import Charts
import SwiftUI

/// Bell curve of the process against the tolerance, with predicted scrap and a
/// "what if I move the offset" slider.
struct NormalDistributionView: View {
    let analysis: SPCAnalysis
    let unit: LengthUnit

    enum SigmaSource: String, CaseIterable, Identifiable {
        case within = "Short-term"
        case overall = "Overall"
        var id: String { rawValue }

        var name: LocalizedStringResource {
            switch self {
            case .within: LocalizedStringResource("Short-term", comment: "Which standard deviation to use: within-sample (short-term)")
            case .overall: LocalizedStringResource("Overall", comment: "Which standard deviation to use: of all readings (long-term)")
            }
        }
    }

    @State private var sigmaSource = SigmaSource.overall
    @State private var shift: Double = 0
    @State private var showsHistogram = true

    private var capability: Capability? { analysis.capability }
    private var sigma: Double {
        guard let capability else { return 0 }
        return sigmaSource == .within ? capability.withinSigma : capability.overallSigma
    }
    private var mean: Double { (capability?.mean ?? analysis.spec.nominal) + shift }
    private var spec: FeatureSpec { analysis.spec }

    private var prediction: NormalPrediction {
        NormalPrediction(mean: mean, sigma: sigma, lsl: spec.lsl, usl: spec.usl)
    }

    var body: some View {
        if capability == nil || sigma <= 0 {
            Text("The distribution appears once readings vary.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Sigma", selection: $sigmaSource) {
                ForEach(SigmaSource.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)

            chart
                .frame(height: 220)
                .animation(.smooth, value: shift)
                .animation(.smooth, value: sigmaSource)

            HStack {
                StatTile(title: "In tolerance", value: prediction.inTolerance.formatted(.percent.precision(.fractionLength(2))),
                         color: prediction.inTolerance > 0.9973 ? .green : (prediction.inTolerance > 0.99 ? .orange : .red))
                StatTile(title: "Scrap below", value: ppm(prediction.belowLSL), color: prediction.belowLSL > 0.00135 ? .red : .primary)
                StatTile(title: "Scrap above", value: ppm(prediction.aboveUSL), color: prediction.aboveUSL > 0.00135 ? .red : .primary)
            }
            HStack {
                StatTile(title: "Z to LSL", value: prediction.zLower.formatted(.number.precision(.fractionLength(2))))
                StatTile(title: "Z to USL", value: prediction.zUpper.formatted(.number.precision(.fractionLength(2))))
                StatTile(title: "σ", value: unit.format(sigma))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("What if I move the offset?")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(unit.format(shift, signed: true))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(shift == 0 ? Color.secondary : Color.accentColor)
                        .contentTransition(.numericText(value: shift))
                }
                // Rounded in the binding rather than with `step:`, which would draw a tick per 0.001.
                Slider(value: Binding(get: { shift }, set: { shift = roundToStep($0) }), in: shiftRange) {
                    Text("Offset shift")
                } minimumValueLabel: {
                    Image(systemName: "minus")
                } maximumValueLabel: {
                    Image(systemName: "plus")
                }
                .sensoryFeedback(.selection, trigger: shift)
                HStack {
                    Button("Centre on Nominal") {
                        withAnimation(.smooth) { shift = roundToStep(spec.nominal - (capability?.mean ?? spec.nominal)) }
                    }
                    Spacer()
                    if shift != 0 {
                        Button("Reset") { withAnimation(.smooth) { shift = 0 } }
                    }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
            }

            Toggle("Show histogram", isOn: $showsHistogram.animation())
                .font(.subheadline)

            Text("The shaded bands are ±1σ, ±2σ and ±3σ — 68%, 95% and 99.7% of parts. Red tails are the parts expected out of tolerance.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Chart

    private struct CurvePoint: Identifiable {
        let id: Int
        let x: Double
        let density: Double
        let region: String
    }

    private var range: ClosedRange<Double> {
        let low = min(mean - 4 * sigma, spec.lsl - (spec.usl - spec.lsl) * 0.1)
        let high = max(mean + 4 * sigma, spec.usl + (spec.usl - spec.lsl) * 0.1)
        return low ... high
    }

    /// Curve split into regions; boundary points are duplicated so areas meet.
    private var curve: [CurvePoint] {
        let steps = 160
        let r = range
        var xs = (0 ... steps).map { r.lowerBound + (r.upperBound - r.lowerBound) * Double($0) / Double(steps) }
        xs += [spec.lsl, spec.usl].filter { r.contains($0) }
        xs.sort()
        var points: [CurvePoint] = []
        var id = 0
        for x in xs {
            let d = NormalPrediction.pdf(x, mean: mean, sigma: sigma)
            func add(_ region: String) { points.append(CurvePoint(id: id, x: x, density: d, region: region)); id += 1 }
            if x < spec.lsl { add("Below") } else if x > spec.usl { add("Above") } else { add("In") }
            if x == spec.lsl { add("Below") }
            if x == spec.usl { add("Above") }
        }
        return points
    }

    private struct Bar: Identifiable {
        let id: Int
        let start: Double
        let end: Double
        let density: Double
    }

    /// Histogram scaled to density so it lines up with the curve.
    private var bars: [Bar] {
        let values = analysis.readings.map { $0.value + shift }
        guard values.count > 1, let low = values.min(), let high = values.max(), high > low else { return [] }
        let count = min(max(Int(Double(values.count).squareRoot()), 6), 16)
        let width = (high - low) / Double(count)
        var counts = Array(repeating: 0, count: count)
        for v in values { counts[min(Int((v - low) / width), count - 1)] += 1 }
        return counts.enumerated().map { i, n in
            Bar(id: i, start: low + Double(i) * width, end: low + Double(i + 1) * width,
                density: Double(n) / (Double(values.count) * width))
        }
    }

    private var chart: some View {
        Chart {
            // ±1σ, ±2σ, ±3σ bands.
            ForEach([3, 2, 1], id: \.self) { k in
                RectangleMark(xStart: .value("From", mean - Double(k) * sigma), xEnd: .value("To", mean + Double(k) * sigma))
                    .foregroundStyle(Color.accentColor.opacity(0.06))
            }
            if showsHistogram {
                ForEach(bars) { bar in
                    RectangleMark(xStart: .value("From", bar.start), xEnd: .value("To", bar.end),
                                  yStart: .value("Density", 0), yEnd: .value("Density", bar.density))
                        .foregroundStyle(.gray.opacity(0.25))
                }
            }
            ForEach(curve) { point in
                AreaMark(x: .value("Size", point.x), y: .value("Density", point.density), stacking: .unstacked)
                    .foregroundStyle(by: .value("Region", point.region))
                    .interpolationMethod(.monotone)
            }
            ForEach(curve) { point in
                LineMark(x: .value("Size", point.x), y: .value("Density", point.density), series: .value("Line", "Curve"))
                    .foregroundStyle(.primary.opacity(0.7))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            ForEach([-3, -2, -1, 1, 2, 3], id: \.self) { k in
                RuleMark(x: .value("Sigma", mean + Double(k) * sigma))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
                    .annotation(position: .bottom, spacing: 2) {
                        Text("\(k > 0 ? "+" : "−")\(abs(k))σ").font(.system(size: 8)).foregroundStyle(.secondary)
                    }
            }
            RuleMark(x: .value("Mean", mean))
                .foregroundStyle(Color.accentColor)
                .lineStyle(StrokeStyle(lineWidth: 2))
                .annotation(position: .top, spacing: 2) {
                    Text("x̄").font(.caption2.bold()).foregroundStyle(Color.accentColor)
                }
            specLine("LSL", spec.lsl)
            specLine("USL", spec.usl)
        }
        .chartForegroundStyleScale([
            "In": AnyShapeStyle(Color.accentColor.opacity(0.45).gradient),
            "Below": AnyShapeStyle(Color.red.opacity(0.7)),
            "Above": AnyShapeStyle(Color.red.opacity(0.7)),
        ])
        .chartLegend(.hidden)
        .chartXScale(domain: range)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: [spec.lsl, spec.nominal, spec.usl]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(unit.format(v)).monospacedDigit() }
                }
            }
        }
        .accessibilityLabel("Normal distribution")
        .accessibilityValue("\(prediction.inTolerance.formatted(.percent.precision(.fractionLength(2)))) predicted in tolerance")
    }

    private func specLine(_ label: String, _ x: Double) -> some ChartContent {
        RuleMark(x: .value(label, x))
            .foregroundStyle(.red)
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 3]))
            .annotation(position: .top, spacing: 2) {
                Text(label).font(.caption2.bold()).foregroundStyle(.red)
            }
    }

    // MARK: - Helpers

    private var shiftStep: Double { pow(10, -Double(unit.decimals)) }

    private var shiftRange: ClosedRange<Double> {
        let half = max((spec.usl - spec.lsl) / 2, shiftStep * 10)
        return -half ... half
    }

    private func roundToStep(_ value: Double) -> Double {
        let r = (value / shiftStep).rounded() * shiftStep
        return min(max(r, shiftRange.lowerBound), shiftRange.upperBound)
    }

    private func ppm(_ fraction: Double) -> String {
        let ppm = fraction * 1_000_000
        return ppm < 1 ? "<1 ppm" : "\(Int(ppm.rounded()).formatted()) ppm"
    }
}

/// Normal-distribution predictions for a process.
nonisolated struct NormalPrediction: Sendable {
    let mean: Double
    let sigma: Double
    let lsl: Double
    let usl: Double

    var zLower: Double { sigma > 0 ? (mean - lsl) / sigma : .infinity }
    var zUpper: Double { sigma > 0 ? (usl - mean) / sigma : .infinity }
    var belowLSL: Double { Self.cdf(-zLower) }
    var aboveUSL: Double { Self.cdf(-zUpper) }
    var inTolerance: Double { max(0, 1 - belowLSL - aboveUSL) }

    /// Standard normal cumulative probability.
    static func cdf(_ z: Double) -> Double { 0.5 * erfc(-z / 2.0.squareRoot()) }

    static func pdf(_ x: Double, mean: Double, sigma: Double) -> Double {
        let z = (x - mean) / sigma
        return exp(-0.5 * z * z) / (sigma * (2 * Double.pi).squareRoot())
    }
}
