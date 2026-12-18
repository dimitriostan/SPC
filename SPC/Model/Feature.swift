//
//  Feature.swift
//  SPC
//

import Foundation
import SwiftData

/// A dimension being monitored, e.g. "Bore Ø12 H7" on part 1234-A.
@Model
final class Feature {
    var name: String
    var partNumber: String
    var nominal: Double
    /// Signed offsets from nominal, e.g. +0.018 and 0.000 for an H7 bore.
    var upperTolerance: Double
    var lowerTolerance: Double
    var unitRaw: String
    /// Parts measured per sample: 1 = every part on its own, 2…10 = subgroups.
    var subgroupSize: Int
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Reading.feature)
    var readings: [Reading] = []

    init(
        name: String,
        partNumber: String = "",
        nominal: Double,
        upperTolerance: Double,
        lowerTolerance: Double,
        unit: LengthUnit = .millimetres,
        subgroupSize: Int = 1,
        createdAt: Date = .now
    ) {
        self.name = name
        self.partNumber = partNumber
        self.nominal = nominal
        self.upperTolerance = upperTolerance
        self.lowerTolerance = lowerTolerance
        self.unitRaw = unit.rawValue
        self.subgroupSize = subgroupSize
        self.createdAt = createdAt
    }

    var unit: LengthUnit {
        get { LengthUnit(rawValue: unitRaw) ?? .millimetres }
        set { unitRaw = newValue.rawValue }
    }

    var usl: Double { nominal + upperTolerance }
    var lsl: Double { nominal + lowerTolerance }

    var spec: FeatureSpec {
        FeatureSpec(nominal: nominal, lsl: lsl, usl: usl, subgroupSize: subgroupSize)
    }

    /// Readings oldest first, the order the chart needs.
    var orderedReadings: [Reading] {
        readings.sorted { $0.timestamp < $1.timestamp }
    }

    var analysis: SPCAnalysis {
        SPCAnalysis(spec: spec, readings: orderedReadings.map { ReadingValue(value: $0.value, date: $0.timestamp) })
    }

    /// "12.000 +0.018 / 0.000 mm"
    var toleranceText: String {
        "\(unit.format(nominal)) \(unit.format(upperTolerance, signed: true)) / \(unit.format(lowerTolerance, signed: true)) \(unit.symbol)"
    }
}

/// One measured value.
@Model
final class Reading {
    var value: Double
    var timestamp: Date
    var feature: Feature?

    init(value: Double, timestamp: Date = .now) {
        self.value = value
        self.timestamp = timestamp
    }
}

nonisolated enum LengthUnit: String, CaseIterable, Identifiable, Codable, Sendable {
    case millimetres = "mm"
    case inches = "in"

    var id: String { rawValue }
    var symbol: String { rawValue }
    var name: String { self == .millimetres ? String(localized: "Millimetres") : String(localized: "Inches") }
    /// Typical gauge resolution: 0.001 mm or 0.0001 in.
    var decimals: Int { self == .millimetres ? 3 : 4 }

    func format(_ value: Double, signed: Bool = false) -> String {
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(decimals))
            .sign(strategy: signed ? .always(includingZero: true) : .automatic)
        return value.formatted(style)
    }

    /// Accepts both "12.005" and "12,005", plus a leading "+".
    static func parse(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespaces)
            .replacing(",", with: ".")
            .replacing("+", with: "")
            .replacing("−", with: "-")
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }
}
