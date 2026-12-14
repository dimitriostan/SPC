//
//  SampleData.swift
//  SPC
//

import Foundation
import SwiftData

/// Realistic example features so the charts can be tried before real measuring.
enum SampleData {
    /// A bored hole wearing its tool, and a length checked 5 parts at a time.
    static func insert(into context: ModelContext) {
        var rng = SeededGenerator(seed: 42)
        let start = Date.now.addingTimeInterval(-8 * 3600)

        let bore = Feature(
            name: "Bore Ø12 H7",
            partNumber: "SAMPLE-100",
            nominal: 12.000,
            upperTolerance: 0.018,
            lowerTolerance: 0.000
        )
        context.insert(bore)
        for index in 0 ..< 30 {
            // Steady for 22 parts, then the boring bar starts to wear and the size grows.
            let wear = index >= 22 ? Double(index - 21) * 0.0011 : 0
            let value = 12.007 + wear + rng.normal(sigma: 0.0012)
            bore.readings.append(Reading(value: rounded(value, 3), timestamp: start.addingTimeInterval(Double(index) * 900)))
        }

        let length = Feature(
            name: "Overall Length 45",
            partNumber: "SAMPLE-200",
            nominal: 45.00,
            upperTolerance: 0.05,
            lowerTolerance: -0.05,
            subgroupSize: 5
        )
        context.insert(length)
        for index in 0 ..< 100 {
            let value = 45.004 + rng.normal(sigma: 0.009)
            length.readings.append(Reading(value: rounded(value, 3), timestamp: start.addingTimeInterval(Double(index) * 270)))
        }
    }

    private static func rounded(_ value: Double, _ places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (value * scale).rounded() / scale
    }
}

/// SplitMix64: repeatable random numbers, so the sample looks the same every time.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Normally distributed value (Box–Muller).
    mutating func normal(sigma: Double) -> Double {
        let u1 = Double.random(in: Double.ulpOfOne ..< 1, using: &self)
        let u2 = Double.random(in: 0 ..< 1, using: &self)
        return sigma * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
