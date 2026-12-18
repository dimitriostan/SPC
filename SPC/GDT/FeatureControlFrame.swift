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
        if tolerance <= 0 { issues.append(String(localized: "The tolerance must be greater than zero.")) }
        if c.datumUse == .never, !datums.isEmpty {
            issues.append(String(localized: "\(c.name) is a form control — it can’t reference datums.", comment: "The variable is a GD&T characteristic name, e.g. Flatness"))
        }
        if c.datumUse == .required, datums.isEmpty {
            issues.append(String(localized: "\(c.name) needs at least one datum.", comment: "The variable is a GD&T characteristic name, e.g. Parallelism"))
        }
        if hasDiameter, !c.allowsDiameter {
            issues.append(String(localized: "\(c.name) can’t have a Ø zone.", comment: "The variable is a GD&T characteristic name, e.g. Flatness"))
        }
        if material != .rfs, !c.allowsMaterialModifier {
            issues.append(String(localized: "\(c.name) can’t use \(material == .mmc ? "MMC" : "LMC") — \(materialReason(c)).",
                                 comment: "First variable: GD&T characteristic name. Second: MMC or LMC. Third: the reason, in lower case, e.g. ‘runout is always RFS’"))
        }
        if c.category == .runout, datums.contains(where: { $0.modifier != .rfs }) {
            issues.append(String(localized: "Runout datums can only apply RMB — the part spins on the actual axis."))
        }
        if Set(datums.map(\.letter)).count != datums.count {
            issues.append(String(localized: "Each datum letter can only be used once."))
        }
        if c.isRemovedIn2018 {
            issues.append(String(localized: "\(c.name) was removed from ASME Y14.5-2018. Consider position, runout or profile.", comment: "The variable is a GD&T characteristic name, e.g. Concentricity"))
        }
        return issues
    }

    private func materialReason(_ c: GDTCharacteristic) -> String {
        switch c.category {
        case .runout: String(localized: "runout is always RFS", comment: "Reason inserted mid-sentence after ‘Circular Runout can’t use MMC — ’")
        case .profile: String(localized: "profile zones don’t grow with size", comment: "Reason inserted mid-sentence after ‘Profile of a Surface can’t use MMC — ’")
        default: String(localized: "it only applies to surfaces, not features of size", comment: "Reason inserted mid-sentence after ‘Circularity can’t use MMC — ’")
        }
    }

    /// The frame read out in plain language.
    var plainEnglish: String {
        let c = characteristic
        let tol = "\(hasDiameter ? "Ø" : "")\(toleranceText)"
        // Form sentences are complete. Every other category gives a clause that may be followed by its datums.
        let clause: String
        switch c {
        case .straightness:
            clause = hasDiameter
                ? String(localized: "The axis must lie inside a cylinder of \(tol).")
                : String(localized: "Each line element of the surface must lie between two parallel lines \(tol) apart.")
        case .flatness:
            clause = String(localized: "The whole surface must lie between two parallel planes \(tol) apart.")
        case .circularity:
            clause = String(localized: "Every cross-section must lie between two concentric circles \(tol) apart (radially).")
        case .cylindricity:
            clause = String(localized: "The whole surface must lie between two coaxial cylinders \(tol) apart (radially).")
        case .profileOfLine:
            clause = String(localized: "Every line element must lie within a \(tol) wide band around the true profile", comment: "Clause without a full stop; it may be followed by ‘relative to datums A, B and C’")
        case .profileOfSurface:
            clause = String(localized: "The surface must lie within a \(tol) wide band around its true profile", comment: "Clause without a full stop; it may be followed by ‘relative to datums A, B and C’")
        case .angularity:
            clause = hasDiameter
                ? String(localized: "The axis must lie in a \(tol) cylinder at the basic angle", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
                : String(localized: "The surface must lie between two planes \(tol) apart at the basic angle", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        case .perpendicularity:
            clause = hasDiameter
                ? String(localized: "The axis must lie in a \(tol) cylinder at 90°", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
                : String(localized: "The surface must lie between two planes \(tol) apart at 90°", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        case .parallelism:
            clause = hasDiameter
                ? String(localized: "The axis must lie in a \(tol) cylinder parallel", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
                : String(localized: "The surface must lie between two planes \(tol) apart, parallel", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        case .position:
            clause = hasDiameter
                ? String(localized: "The axis must lie in a \(tol) cylinder at its true position", comment: "Clause without a full stop; it may be followed by ‘relative to datums A, B and C’")
                : String(localized: "The centre plane must lie in a \(tol) wide zone at its true position", comment: "Clause without a full stop; it may be followed by ‘relative to datums A, B and C’")
        case .concentricity:
            clause = String(localized: "All median points must lie in a \(tol) cylinder about the datum axis", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        case .symmetry:
            clause = String(localized: "All median points must lie between two planes \(tol) apart, centred on the datum plane", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        case .circularRunout:
            clause = String(localized: "Spinning on the datum axis, each circular element may show at most \(toleranceText) total indicator movement", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        case .totalRunout:
            clause = String(localized: "Spinning on the datum axis, the whole surface may show at most \(toleranceText) total indicator movement", comment: "Clause without a full stop; it is followed by ‘relative to datum A’")
        }

        var text = clause
        if c.category != .form {
            let list = datums.map { datum in
                datum.modifier == .rfs
                    ? datum.letter
                    : String(localized: "\(datum.letter) at \(datum.modifier.datumAbbreviation)", comment: "A datum letter and its material boundary, e.g. ‘B at MMB’")
            }.formatted(.list(type: .and))
            switch datums.count {
            case 0: text = String(localized: "\(clause).", comment: "Closes a sentence. The variable is the sentence without its full stop")
            case 1: text = String(localized: "\(clause) relative to datum \(list).", comment: "First variable: a requirement clause. Second: one datum, e.g. ‘A’")
            default: text = String(localized: "\(clause) relative to datums \(list).", comment: "First variable: a requirement clause. Second: a list of datums, e.g. ‘A, B and C’")
            }
        }
        switch material {
        case .mmc: text += " " + String(localized: "The zone applies at MMC — as the feature departs from MMC, the difference is added as bonus tolerance.")
        case .lmc: text += " " + String(localized: "The zone applies at LMC — bonus grows as the feature moves towards MMC.")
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
