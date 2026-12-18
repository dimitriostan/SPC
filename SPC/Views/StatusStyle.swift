//
//  StatusStyle.swift
//  SPC
//

import SwiftUI

extension ProcessStatus {
    var title: String {
        switch self {
        case .noData: String(localized: "No Readings Yet", comment: "Process status heading")
        case .outOfTolerance: String(localized: "Out of Tolerance", comment: "Process status heading")
        case .outOfControl: String(localized: "Out of Control", comment: "Process status heading")
        case .drifting: String(localized: "Drifting", comment: "Process status: the size is trending towards a limit")
        case .inControl: String(localized: "In Control", comment: "Process status heading")
        }
    }

    /// Fits in a small status pill.
    var shortTitle: String {
        switch self {
        case .noData: String(localized: "New", comment: "Short status for a feature with no readings, shown in a small pill")
        case .outOfTolerance: String(localized: "Out of Tol", comment: "Short form of ‘Out of tolerance’, shown in a small pill")
        case .outOfControl: String(localized: "Alert", comment: "Short status for an out-of-control process, shown in a small pill")
        case .drifting: String(localized: "Drifting", comment: "Process status: the size is trending towards a limit")
        case .inControl: String(localized: "In Control", comment: "Process status heading")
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
            String(localized: "Tap Measure to enter the first reading.")
        case .outOfTolerance:
            String(localized: "The last reading is outside the drawing tolerance. Quarantine the part and correct the process.")
        case .outOfControl(let rule):
            String(localized: "\(rule.title). \(rule.advice)", comment: "First variable: name of the broken control chart rule. Second: advice sentence")
        case .drifting(let forecast):
            driftMessage(forecast, rate: "\(unit.format(abs(forecast.slopePerPart))) \(unit.symbol)")
        case .inControl:
            String(localized: "The process is stable. Keep measuring at the usual frequency.")
        }
    }

    private func driftMessage(_ forecast: DriftForecast, rate: String) -> String {
        let parts = forecast.partsToLimit
        return forecast.towardsUpper
            ? String(localized: "Heading for the upper limit at \(rate) per part — about \(parts) parts left.",
                     comment: "First variable: size change per part, e.g. ‘0.002 mm’. Second: number of parts. Needs plural forms")
            : String(localized: "Heading for the lower limit at \(rate) per part — about \(parts) parts left.",
                     comment: "First variable: size change per part, e.g. ‘0.002 mm’. Second: number of parts. Needs plural forms")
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
    private let title: Text?
    private let systemImage: String?
    private let content: Content

    /// A card with a localized title (literals are extracted to the String Catalog).
    init(title: LocalizedStringResource? = nil, systemImage: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title.map { Text($0) }
        self.systemImage = systemImage
        self.content = content()
    }

    /// A card whose title is already localized text, e.g. built at runtime.
    init(verbatimTitle: String, systemImage: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = Text(verbatim: verbatimTitle)
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label { title } icon: { Image(systemName: systemImage ?? "circle") }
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
    let title: LocalizedStringResource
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
