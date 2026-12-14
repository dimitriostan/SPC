//
//  StatusStyle.swift
//  SPC
//

import SwiftUI

extension ProcessStatus {
    var title: String {
        switch self {
        case .noData: "No Readings Yet"
        case .outOfTolerance: "Out of Tolerance"
        case .outOfControl: "Out of Control"
        case .drifting: "Drifting"
        case .inControl: "In Control"
        }
    }

    var shortTitle: String {
        switch self {
        case .noData: "New"
        case .outOfTolerance: "Out of Tol"
        case .outOfControl: "Alert"
        case .drifting: "Drifting"
        case .inControl: "In Control"
        }
    }

    var systemImage: String {
        switch self {
        case .noData: "ruler"
        case .outOfTolerance: "xmark.octagon.fill"
        case .outOfControl: "exclamationmark.triangle.fill"
        case .drifting: "chart.line.uptrend.xyaxis"
        case .inControl: "checkmark.seal.fill"
        }
    }

    var color: Color {
        switch self {
        case .noData: .secondary
        case .outOfTolerance: .red
        case .outOfControl: .orange
        case .drifting: .yellow
        case .inControl: .green
        }
    }

    func message(unit: LengthUnit) -> String {
        switch self {
        case .noData:
            "Tap Measure to enter the first reading."
        case .outOfTolerance:
            "The last reading is outside the drawing tolerance. Quarantine the part and correct the process."
        case .outOfControl(let rule):
            "\(rule.title). \(rule.advice)"
        case .drifting(let forecast):
            "Heading for the \(forecast.towardsUpper ? "upper" : "lower") limit at "
                + "\(unit.format(abs(forecast.slopePerPart))) \(unit.symbol) per part — "
                + "about \(forecast.partsToLimit) part\(forecast.partsToLimit == 1 ? "" : "s") left."
        case .inControl:
            "The process is stable. Keep measuring at the usual frequency."
        }
    }
}

extension CapabilityGrade {
    var color: Color {
        switch self {
        case .capable: .green
        case .marginal: .orange
        case .notCapable: .red
        }
    }
}

/// Small coloured capsule, e.g. "In Control".
struct StatusPill: View {
    let status: ProcessStatus

    var body: some View {
        // HStack rather than Label: inside a List, Labels get a wide fixed icon column.
        HStack(spacing: 4) {
            Image(systemName: status.systemImage)
            Text(status.shortTitle)
        }
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(status.color.opacity(0.15), in: .capsule)
    }
}

/// Content card. Liquid Glass is kept for controls; content sits on a plain surface.
struct Card<Content: View>: View {
    var title: String?
    var systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label(title, systemImage: systemImage ?? "circle")
                    .labelStyle(.titleAndIcon)
                    .font(.headline)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 24))
    }
}

/// Label above a big number, used in stat rows.
struct StatTile: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension Optional where Wrapped == Double {
    /// "1.42" or "—".
    var indexText: String {
        map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—"
    }
}
