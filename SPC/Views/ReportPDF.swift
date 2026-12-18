//
//  ReportPDF.swift
//  SPC
//

import SwiftUI

/// One-page US Letter SPC report for a feature.
enum ReportPDF {
    static let pageSize = CGSize(width: 612, height: 792)

    /// Writes the PDF to a temporary file and returns its URL.
    @MainActor
    static func render(_ feature: Feature, date: Date = .now) -> URL? {
        let safeName = feature.name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
        let url = URL.temporaryDirectory.appending(path: String(localized: "\(safeName) SPC Report", comment: "Title of the exported PDF. The variable is the feature name") + ".pdf")

        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { return nil }

        let page = ReportPage(
            name: feature.name,
            partNumber: feature.partNumber,
            toleranceText: feature.toleranceText,
            unit: feature.unit,
            analysis: feature.analysis,
            date: date
        )
        .frame(width: pageSize.width, height: pageSize.height)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: page)
        renderer.proposedSize = ProposedViewSize(pageSize)

        context.beginPDFPage(nil)
        renderer.render { _, draw in draw(context) }
        context.endPDFPage()
        context.closePDF()
        return url
    }
}

private struct ReportPage: View {
    let name: String
    let partNumber: String
    let toleranceText: String
    let unit: LengthUnit
    let analysis: SPCAnalysis
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            summary

            Text(analysis.isUsingSubgroups ? "X̄ Chart (subgroups of \(analysis.spec.subgroupSize))" : "Individuals Chart")
                .font(.subheadline.bold())
            ControlChart(analysis: analysis, unit: unit, showsTolerance: true, isInteractive: false)
                .frame(height: 200)

            Text(analysis.isUsingSubgroups ? "Range Chart" : "Moving Range Chart")
                .font(.subheadline.bold())
            RangeChart(analysis: analysis, unit: unit, isInteractive: false)
                .frame(height: 80)

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Histogram").font(.subheadline.bold())
                    HistogramChart(analysis: analysis, unit: unit)
                        .frame(height: 140)
                }
                capabilityTable
                    .frame(width: 180)
            }

            alerts

            Spacer(minLength: 0)

            Text(verbatim: "\(limitsNote) \(String(localized: "Rules: Western Electric 1–4 plus 6-point trend."))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(36)
        .background(.white)
    }

    /// Where the control limits came from, e.g. "Limits from 25 samples."
    private var limitsNote: String {
        let count = analysis.points.count, minimum = SPCAnalysis.recommendedSamples
        return switch (analysis.isUsingSubgroups, analysis.hasProvisionalLimits) {
        case (true, false): String(localized: "Limits from \(count) samples.", comment: "Needs plural forms")
        case (false, false): String(localized: "Limits from \(count) readings.", comment: "Needs plural forms")
        case (true, true): String(localized: "Limits from \(count) samples (provisional, fewer than \(minimum)).", comment: "First variable: samples used. Second: recommended minimum")
        case (false, true): String(localized: "Limits from \(count) readings (provisional, fewer than \(minimum)).", comment: "First variable: readings used. Second: recommended minimum")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SPC Report").font(.title.bold())
                Text([name, partNumber].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.headline)
                Text(toleranceText)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(date, format: .dateTime.day().month().year().hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        let status = analysis.status
        return HStack(spacing: 12) {
            Label(status.title, systemImage: status.systemImage)
                .font(.headline)
                .foregroundStyle(status.color)
            Spacer()
            stat("Readings", "\(analysis.readings.count)")
            stat("Out of tol", "\(analysis.outOfToleranceCount)")
            stat("Alerts", "\(analysis.violationCount)")
            if let limits = analysis.limits {
                stat("LCL", unit.format(limits.lcl))
                stat("Centre", unit.format(limits.center))
                stat("UCL", unit.format(limits.ucl))
            }
        }
        .padding(10)
        .background(status.color.opacity(0.1), in: .rect(cornerRadius: 8))
    }

    private func stat(_ title: LocalizedStringResource, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.bold()).monospacedDigit()
        }
    }

    private var capabilityTable: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Capability").font(.subheadline.bold())
            if let capability = analysis.capability {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                    row("Cp", capability.cp.indexText, capability.cp)
                    row("Cpk", capability.cpk.indexText, capability.cpk)
                    row("Pp", capability.pp.indexText, capability.pp)
                    row("Ppk", capability.ppk.indexText, capability.ppk)
                    row("Mean", unit.format(capability.mean), nil)
                    row("σ within", unit.format(capability.withinSigma), nil)
                    row("σ overall", unit.format(capability.overallSigma), nil)
                }
                .font(.caption)
                .monospacedDigit()
            } else {
                Text("Not enough data").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ title: LocalizedStringResource, _ value: String, _ index: Double?) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value)
                .bold()
                .foregroundStyle(index.map { CapabilityGrade($0).color } ?? .primary)
                .gridColumnAlignment(.trailing)
        }
    }

    @ViewBuilder
    private var alerts: some View {
        let flagged = analysis.points.filter(\.isOutOfControl).suffix(6)
        if !flagged.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Recent Alerts").font(.subheadline.bold())
                ForEach(Array(flagged)) { point in
                    let label = analysis.isUsingSubgroups
                        ? String(localized: "Sample \(point.id)", comment: "Control chart point label. The variable is the sample number")
                        : String(localized: "Part \(point.id)", comment: "Control chart point label. The variable is the part number")
                    let rules = point.violations.sorted { $0.rawValue < $1.rawValue }.map(\.title).formatted(.list(type: .and))
                    Text(verbatim: "\(label) · \(unit.format(point.value)) · \(rules)")
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        }
    }
}
