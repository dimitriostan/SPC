//
//  FeatureControlFrame.swift
//  SPC
//

import SwiftUI

nonisolated struct DatumReference: Hashable, Identifiable, Sendable {
    var letter: String
    var modifier: MaterialModifier = .rfs
    var id: String { letter }
}

/// A feature control frame: |symbol| Ø tol Ⓜ | A | B | C |
nonisolated struct FeatureControlFrame: Hashable, Sendable {
    var characteristic: GDTCharacteristic
    var tolerance: Double
    var hasDiameter = false
    var material: MaterialModifier = .rfs
    var datums: [DatumReference] = []

    var toleranceText: String {
        tolerance.formatted(.number.precision(.fractionLength(2 ... 3)))
    }

    /// Rule problems, most important first. Empty means the frame is valid.
    var problems: [String] {
        var issues: [String] = []
        let c = characteristic
        if tolerance <= 0 { issues.append("The tolerance must be greater than zero.") }
        if c.datumUse == .never, !datums.isEmpty {
            issues.append("\(c.name) is a form control — it can’t reference datums.")
        }
        if c.datumUse == .required, datums.isEmpty {
            issues.append("\(c.name) needs at least one datum.")
        }
        if hasDiameter, !c.allowsDiameter {
            issues.append("\(c.name) can’t have a Ø zone.")
        }
        if material != .rfs, !c.allowsMaterialModifier {
            issues.append("\(c.name) can’t use \(material == .mmc ? "MMC" : "LMC") — \(materialReason(c)).")
        }
        if c.category == .runout, datums.contains(where: { $0.modifier != .rfs }) {
            issues.append("Runout datums can only apply RMB — the part spins on the actual axis.")
        }
        if Set(datums.map(\.letter)).count != datums.count {
            issues.append("Each datum letter can only be used once.")
        }
        if c.isRemovedIn2018 {
            issues.append("\(c.name) was removed from ASME Y14.5-2018. Consider position, runout or profile.")
        }
        return issues
    }

    private func materialReason(_ c: GDTCharacteristic) -> String {
        switch c.category {
        case .runout: "runout is always RFS"
        case .profile: "profile zones don’t grow with size"
        default: "it only applies to surfaces, not features of size"
        }
    }

    /// The frame read out in plain English.
    var plainEnglish: String {
        let c = characteristic
        let tol = "\(hasDiameter ? "Ø" : "")\(toleranceText)"
        var text: String
        switch c {
        case .straightness:
            text = hasDiameter
                ? "The axis must lie inside a cylinder of \(tol)."
                : "Each line element of the surface must lie between two parallel lines \(tol) apart."
        case .flatness:
            text = "The whole surface must lie between two parallel planes \(tol) apart."
        case .circularity:
            text = "Every cross-section must lie between two concentric circles \(tol) apart (radially)."
        case .cylindricity:
            text = "The whole surface must lie between two coaxial cylinders \(tol) apart (radially)."
        case .profileOfLine:
            text = "Every line element must lie within a \(tol) wide band around the true profile."
        case .profileOfSurface:
            text = "The surface must lie within a \(tol) wide band around its true profile."
        case .angularity:
            text = hasDiameter
                ? "The axis must lie in a \(tol) cylinder at the basic angle"
                : "The surface must lie between two planes \(tol) apart at the basic angle"
        case .perpendicularity:
            text = hasDiameter
                ? "The axis must lie in a \(tol) cylinder at 90°"
                : "The surface must lie between two planes \(tol) apart at 90°"
        case .parallelism:
            text = hasDiameter
                ? "The axis must lie in a \(tol) cylinder parallel"
                : "The surface must lie between two planes \(tol) apart, parallel"
        case .position:
            text = "The \(hasDiameter ? "axis" : "centre plane") must lie in a \(tol) \(hasDiameter ? "cylinder" : "wide zone") at its true position"
        case .concentricity:
            text = "All median points must lie in a \(tol) cylinder about the datum axis"
        case .symmetry:
            text = "All median points must lie between two planes \(tol) apart, centred on the datum plane"
        case .circularRunout:
            text = "Spinning on the datum axis, each circular element may show at most \(toleranceText) total indicator movement"
        case .totalRunout:
            text = "Spinning on the datum axis, the whole surface may show at most \(toleranceText) total indicator movement"
        }

        if c.category == .orientation || c.category == .location || c.category == .runout || (!datums.isEmpty && c.category == .profile) {
            if !datums.isEmpty {
                let list = datums.map { $0.letter + ($0.modifier == .rfs ? "" : " at \($0.modifier.datumAbbreviation)") }
                text += " relative to datum\(datums.count > 1 ? "s" : "") \(list.formatted(.list(type: .and)))"
            }
            text += "."
        }
        switch material {
        case .mmc: text += " The zone applies at MMC — as the feature departs from MMC, the difference is added as bonus tolerance."
        case .lmc: text += " The zone applies at LMC — bonus grows as the feature moves towards MMC."
        case .rfs: break
        }
        return text
    }
}

/// Draws a feature control frame like on a drawing.
struct FeatureControlFrameView: View {
    let frame: FeatureControlFrame
    var height: CGFloat = 40
    var animatesSymbol = false

    var body: some View {
        HStack(spacing: 0) {
            cell {
                if animatesSymbol {
                    AnimatedGDTSymbol(characteristic: frame.characteristic, lineWidth: height / 18)
                        .padding(height * 0.2)
                } else {
                    GDTSymbolShape(characteristic: frame.characteristic)
                        .stroke(style: StrokeStyle(lineWidth: height / 18, lineCap: .round, lineJoin: .round))
                        .padding(height * 0.2)
                }
            }
            .frame(width: height)

            cell {
                HStack(spacing: height * 0.08) {
                    if frame.hasDiameter { Text("Ø") }
                    Text(frame.toleranceText).monospacedDigit()
                    if frame.material != .rfs {
                        CircledLetter(letter: frame.material.rawValue, size: height * 0.52)
                    }
                }
                .padding(.horizontal, height * 0.25)
            }

            ForEach(frame.datums) { datum in
                cell {
                    HStack(spacing: height * 0.06) {
                        Text(datum.letter)
                        if datum.modifier != .rfs {
                            CircledLetter(letter: datum.modifier.rawValue, size: height * 0.52)
                        }
                    }
                    .padding(.horizontal, height * 0.25)
                }
            }
        }
        .font(.system(size: height * 0.5, weight: .medium, design: .rounded))
        .frame(height: height)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(frame.plainEnglish)
    }

    private func cell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(minWidth: height, maxHeight: .infinity)
            .overlay(Rectangle().stroke(lineWidth: max(1, height / 26)))
    }
}

#Preview {
    VStack(spacing: 20) {
        FeatureControlFrameView(frame: GDTCharacteristic.position.exampleFrame)
        FeatureControlFrameView(frame: GDTCharacteristic.totalRunout.exampleFrame, height: 30)
    }
}
