//
//  SPCEngine.swift
//  SPC
//
//  Standard Shewhart control chart maths: individuals / moving range (I-MR)
//  for one part per sample, X̄-R for subgroups of 2–10 parts, Western Electric
//  run rules, process capability (Cp, Cpk, Pp, Ppk) and a simple drift forecast.
//

import Foundation

/// One measured value, independent of SwiftData so the maths can run anywhere.
nonisolated struct ReadingValue: Hashable, Sendable {
    let value: Double
    let date: Date
}

/// Everything the engine needs to know about a feature.
nonisolated struct FeatureSpec: Hashable, Sendable {
    var nominal: Double
    var lsl: Double
    var usl: Double
    /// 1 = individuals chart, 2…10 = X̄-R chart.
    var subgroupSize: Int
}

/// Western Electric rules (the classic "is something changing?" tests).
nonisolated enum SPCRule: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case beyondLimits = 1
    case twoOfThreeBeyond2Sigma
    case fourOfFiveBeyond1Sigma
    case eightOnOneSide
    case sixTrending

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .beyondLimits: String(localized: "Outside control limits")
        case .twoOfThreeBeyond2Sigma: String(localized: "2 of 3 near a limit")
        case .fourOfFiveBeyond1Sigma: String(localized: "4 of 5 off centre")
        case .eightOnOneSide: String(localized: "8 in a row on one side")
        case .sixTrending: String(localized: "6 in a row trending")
        }
    }

    /// What it usually means on a machine.
    var advice: String {
        switch self {
        case .beyondLimits: String(localized: "Something changed suddenly — check the tool, offsets, chips or the gauge.")
        case .twoOfThreeBeyond2Sigma: String(localized: "The process is moving towards a limit. Watch the next parts closely.")
        case .fourOfFiveBeyond1Sigma: String(localized: "A small shift has happened. Consider a small offset adjustment.")
        case .eightOnOneSide: String(localized: "The process has shifted off centre. Adjust the offset back to nominal.")
        case .sixTrending: String(localized: "Steady drift — typical of tool wear or warm-up. Plan an offset or tool change.")
        }
    }
}

/// A plotted point: a single reading (I-MR) or a subgroup average (X̄-R).
nonisolated struct SPCPoint: Identifiable, Hashable, Sendable {
    /// 1-based sample number.
    let id: Int
    let value: Double
    /// Moving range (I-MR) or subgroup range (X̄-R). Nil for the first I-MR point.
    let range: Double?
    let date: Date
    /// Individual readings in this sample (one for I-MR).
    let readings: [Double]
    var violations: Set<SPCRule> = []

    var isOutOfControl: Bool { !violations.isEmpty }
}

nonisolated struct ControlLimits: Hashable, Sendable {
    let center: Double
    let ucl: Double
    let lcl: Double
    let rangeCenter: Double
    let rangeUCL: Double
    let rangeLCL: Double
    /// Short-term (within) standard deviation of individual parts, from R̄/d2 or MR̄/d2.
    let withinSigma: Double

    /// One "zone" width on the main chart (a third of the distance to a limit).
    var zone: Double { (ucl - center) / 3 }
}

nonisolated struct Capability: Hashable, Sendable {
    let mean: Double
    let withinSigma: Double
    let overallSigma: Double
    let cp: Double?
    let cpk: Double?
    let pp: Double?
    let ppk: Double?
}

/// "At this rate the size reaches the upper limit in about N parts."
nonisolated struct DriftForecast: Hashable, Sendable {
    /// Change per part, in the feature's unit.
    let slopePerPart: Double
    let partsToLimit: Int
    let towardsUpper: Bool
}

nonisolated enum ProcessStatus: Hashable, Sendable {
    case noData
    case outOfTolerance
    case outOfControl(SPCRule)
    case drifting(DriftForecast)
    case inControl
}

nonisolated struct SPCAnalysis: Sendable {
    let spec: FeatureSpec
    let readings: [ReadingValue]
    let points: [SPCPoint]
    let limits: ControlLimits?
    let capability: Capability?
    let forecast: DriftForecast?
    /// Readings still waiting for their subgroup to fill up (X̄-R only).
    let pendingReadings: [Double]

    /// Limits from fewer samples than this are only a rough guide.
    static let recommendedSamples = 20

    var isUsingSubgroups: Bool { spec.subgroupSize > 1 }
    var hasProvisionalLimits: Bool { points.count < Self.recommendedSamples }
    var outOfToleranceCount: Int { readings.filter { !isInTolerance($0.value) }.count }
    var violationCount: Int { points.filter(\.isOutOfControl).count }

    func isInTolerance(_ value: Double) -> Bool {
        // Small allowance so a reading typed exactly on the limit counts as in.
        let epsilon = 1e-9
        return value >= spec.lsl - epsilon && value <= spec.usl + epsilon
    }

    var status: ProcessStatus {
        guard let latest = readings.last else { return .noData }
        if !isInTolerance(latest.value) { return .outOfTolerance }
        if let last = points.last, let rule = last.violations.min(by: { $0.rawValue < $1.rawValue }) {
            return .outOfControl(rule)
        }
        if let forecast { return .drifting(forecast) }
        return .inControl
    }

    // MARK: - Analysis

    init(spec: FeatureSpec, readings: [ReadingValue]) {
        self.spec = spec
        self.readings = readings

        let n = min(max(spec.subgroupSize, 1), SPCConstants.maxSubgroup)
        var points: [SPCPoint]
        var limits: ControlLimits?

        if n == 1 {
            points = Self.individualPoints(readings)
            limits = Self.individualLimits(points)
            pendingReadings = []
        } else {
            let complete = readings.count / n * n
            points = Self.subgroupPoints(Array(readings.prefix(complete)), size: n)
            limits = Self.subgroupLimits(points, size: n)
            pendingReadings = readings.dropFirst(complete).map(\.value)
        }

        if let limits {
            Self.applyRules(to: &points, limits: limits)
        }
        self.points = points
        self.limits = limits
        self.capability = Self.capability(readings.map(\.value), limits: limits, spec: spec)
        self.forecast = Self.forecast(points, spec: spec, subgroupSize: n)
    }

    private static func individualPoints(_ readings: [ReadingValue]) -> [SPCPoint] {
        readings.enumerated().map { index, reading in
            let range = index > 0 ? abs(reading.value - readings[index - 1].value) : nil
            return SPCPoint(id: index + 1, value: reading.value, range: range, date: reading.date, readings: [reading.value])
        }
    }

    private static func individualLimits(_ points: [SPCPoint]) -> ControlLimits? {
        guard points.count >= 2 else { return nil }
        let center = mean(points.map(\.value))
        let mrBar = mean(points.compactMap(\.range))
        let sigma = mrBar / SPCConstants.d2[2]
        return ControlLimits(
            center: center,
            ucl: center + 3 * sigma,
            lcl: center - 3 * sigma,
            rangeCenter: mrBar,
            rangeUCL: SPCConstants.d4[2] * mrBar,
            rangeLCL: 0,
            withinSigma: sigma
        )
    }

    private static func subgroupPoints(_ readings: [ReadingValue], size: Int) -> [SPCPoint] {
        stride(from: 0, to: readings.count, by: size).enumerated().map { index, start in
            let group = readings[start ..< start + size].map(\.value)
            return SPCPoint(
                id: index + 1,
                value: mean(group),
                range: (group.max() ?? 0) - (group.min() ?? 0),
                date: readings[start + size - 1].date,
                readings: group
            )
        }
    }

    private static func subgroupLimits(_ points: [SPCPoint], size: Int) -> ControlLimits? {
        guard !points.isEmpty else { return nil }
        let center = mean(points.map(\.value))
        let rBar = mean(points.compactMap(\.range))
        let a2 = SPCConstants.a2[size]
        return ControlLimits(
            center: center,
            ucl: center + a2 * rBar,
            lcl: center - a2 * rBar,
            rangeCenter: rBar,
            rangeUCL: SPCConstants.d4[size] * rBar,
            rangeLCL: SPCConstants.d3[size] * rBar,
            withinSigma: rBar / SPCConstants.d2[size]
        )
    }

    /// Marks each point with the rules it breaks. A point is flagged when it
    /// completes the pattern, so the alert appears on the part just measured.
    private static func applyRules(to points: inout [SPCPoint], limits: ControlLimits) {
        let zone = limits.zone
        guard zone > 0 else { return }
        let c = limits.center
        let values = points.map(\.value)

        /// +1 above centre, −1 below, 0 on it.
        func side(_ v: Double) -> Int { v > c ? 1 : (v < c ? -1 : 0) }

        for i in values.indices {
            let v = values[i]
            var broken = Set<SPCRule>()

            if v > limits.ucl || v < limits.lcl {
                broken.insert(.beyondLimits)
            }

            let s = side(v)
            if s != 0 {
                // 2 of the last 3 beyond 2σ on this point's side.
                if i >= 2, abs(v - c) > 2 * zone {
                    let window = values[(i - 2)...i]
                    if window.filter({ side($0) == s && abs($0 - c) > 2 * zone }).count >= 2 {
                        broken.insert(.twoOfThreeBeyond2Sigma)
                    }
                }
                // 4 of the last 5 beyond 1σ on this point's side.
                if i >= 4, abs(v - c) > zone {
                    let window = values[(i - 4)...i]
                    if window.filter({ side($0) == s && abs($0 - c) > zone }).count >= 4 {
                        broken.insert(.fourOfFiveBeyond1Sigma)
                    }
                }
                // 8 in a row on the same side.
                if i >= 7, values[(i - 7)...i].allSatisfy({ side($0) == s }) {
                    broken.insert(.eightOnOneSide)
                }
            }

            // 6 in a row steadily rising or falling (5 consecutive steps).
            if i >= 5 {
                let steps = (i - 4 ... i).map { values[$0] - values[$0 - 1] }
                if steps.allSatisfy({ $0 > 0 }) || steps.allSatisfy({ $0 < 0 }) {
                    broken.insert(.sixTrending)
                }
            }

            points[i].violations = broken
        }
    }

    private static func capability(_ values: [Double], limits: ControlLimits?, spec: FeatureSpec) -> Capability? {
        guard values.count >= 2, let limits else { return nil }
        let mu = mean(values)
        let overall = standardDeviation(values, mean: mu)
        let within = limits.withinSigma
        let width = spec.usl - spec.lsl

        func ratio(_ numerator: Double, _ sigma: Double) -> Double? {
            sigma > 0 ? numerator / sigma : nil
        }
        return Capability(
            mean: mu,
            withinSigma: within,
            overallSigma: overall,
            cp: ratio(width, 6 * within),
            cpk: ratio(min(spec.usl - mu, mu - spec.lsl), 3 * within),
            pp: ratio(width, 6 * overall),
            ppk: ratio(min(spec.usl - mu, mu - spec.lsl), 3 * overall)
        )
    }

    /// Fits a straight line through the last few samples. Only reports a forecast
    /// when the trend is clear (good fit) and the limit is reachable soon.
    private static func forecast(_ points: [SPCPoint], spec: FeatureSpec, subgroupSize: Int) -> DriftForecast? {
        let recent = points.suffix(10)
        guard recent.count >= 6 else { return nil }

        let xs = recent.map { Double($0.id) }
        let ys = recent.map(\.value)
        let mx = mean(xs), my = mean(ys)
        let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        let sxy = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let syy = ys.reduce(0) { $0 + ($1 - my) * ($1 - my) }
        guard sxx > 0, syy > 0 else { return nil }

        let slope = sxy / sxx
        let rSquared = (sxy * sxy) / (sxx * syy)
        guard rSquared >= 0.6, slope != 0 else { return nil }

        let fittedNow = my + slope * ((xs.last ?? mx) - mx)
        let limit = slope > 0 ? spec.usl : spec.lsl
        let samplesLeft = (limit - fittedNow) / slope
        guard samplesLeft > 0, samplesLeft <= 30 else { return nil }

        return DriftForecast(
            slopePerPart: slope / Double(subgroupSize),
            partsToLimit: max(1, Int((samplesLeft * Double(subgroupSize)).rounded(.down))),
            towardsUpper: slope > 0
        )
    }

    // MARK: - Helpers

    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    static func standardDeviation(_ values: [Double], mean mu: Double) -> Double {
        guard values.count > 1 else { return 0 }
        let sum = values.reduce(0) { $0 + ($1 - mu) * ($1 - mu) }
        return (sum / Double(values.count - 1)).squareRoot()
    }
}

/// Standard control chart constants, indexed by subgroup size (2…10).
nonisolated enum SPCConstants {
    static let maxSubgroup = 10
    static let d2: [Double] = [0, 0, 1.128, 1.693, 2.059, 2.326, 2.534, 2.704, 2.847, 2.970, 3.078]
    static let a2: [Double] = [0, 0, 1.880, 1.023, 0.729, 0.577, 0.483, 0.419, 0.373, 0.337, 0.308]
    static let d3: [Double] = [0, 0, 0, 0, 0, 0, 0, 0.076, 0.136, 0.184, 0.223]
    static let d4: [Double] = [0, 0, 3.267, 2.574, 2.282, 2.114, 2.004, 1.924, 1.864, 1.816, 1.777]
}

/// How good a capability index is, using the usual 1.33 / 1.0 thresholds.
nonisolated enum CapabilityGrade: Sendable {
    case capable, marginal, notCapable

    init(_ index: Double) {
        self = index >= 1.33 ? .capable : (index >= 1.0 ? .marginal : .notCapable)
    }
}
