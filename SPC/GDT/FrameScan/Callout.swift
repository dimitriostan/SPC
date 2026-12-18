//
//  Callout.swift
//  SPC
//
//  A complete GD&T callout as it appears on a drawing: an optional "4X" count and size
//  dimension above one or more stacked feature control frame segments. Stacked segments
//  are either one composite frame (one symbol cell spanning every row) or multiple
//  single-segment frames (a symbol in every row). Rules follow ASME Y14.5-2018.
//

import Foundation

/// The kind of geometry a datum feature is. It decides which degrees of freedom the datum can lock.
nonisolated enum DatumFeatureKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case plane, axis, width, point

    var id: String { rawValue }

    var name: String {
        switch self {
        case .plane: String(localized: "Flat face", comment: "Kind of datum feature")
        case .axis: String(localized: "Cylinder (axis)", comment: "Kind of datum feature")
        case .width: String(localized: "Slot / tab (centre plane)", comment: "Kind of datum feature")
        case .point: String(localized: "Sphere (point)", comment: "Kind of datum feature")
        }
    }

    /// Ⓜ / Ⓛ only mean something on a datum feature of size.
    var isFeatureOfSize: Bool { self != .plane }
}

/// One datum feature reference in a frame segment, e.g. "B Ⓜ" or the common datum "A-B".
nonisolated struct CalloutDatum: Hashable, Identifiable, Sendable {
    var id = UUID()
    var label: String
    var modifier: MaterialModifier = .rfs
    var translation = false
    var kind: DatumFeatureKind = .plane

    /// Common (multiple) datum established by two features at once, e.g. A-B.
    var isCommon: Bool { label.contains("-") }
}

/// One horizontal row of a feature control frame.
nonisolated struct CalloutSegment: Hashable, Identifiable, Sendable {
    var id = UUID()
    var characteristic: GDTCharacteristic
    var tolerance: Double
    var hasDiameter = false
    var isSpherical = false
    var material: MaterialModifier = .rfs
    var freeState = false
    var tangentPlane = false
    var statistical = false
    var dynamicProfile = false
    var projectedHeight: Double?
    var unequalValue: Double?
    var datums: [CalloutDatum] = []

    /// Bridge to the single-frame model so the existing plain-English and rule checks are reused.
    var asFrame: FeatureControlFrame {
        FeatureControlFrame(characteristic: characteristic, tolerance: tolerance, hasDiameter: hasDiameter || isSpherical,
                            material: material,
                            datums: datums.map { DatumReference(letter: $0.label, modifier: $0.modifier) })
    }

    var toleranceText: String {
        tolerance.formatted(.number.precision(.fractionLength(2 ... 4)))
    }

    var datumLabels: [String] { datums.map(\.label) }
}

/// What sits around the frame on the drawing.
nonisolated struct Callout: Hashable, Sendable {
    /// "4X" → 4. One when there's no count.
    var featureCount = 1
    /// The size dimension above the frame, e.g. "Ø6.2-6.4". Empty if none.
    var sizeText = ""
    /// Hole/slot (internal) or pin/boss (external). Drives MMC/LMC.
    var isInternal = true
    /// One symbol cell spanning all rows.
    var isComposite = false
    var segments: [CalloutSegment]
    /// Things the reader wasn't sure about, shown to the user to double check.
    var readingNotes: [String] = []

    var isStacked: Bool { segments.count > 1 }

    var featureSize: FeatureSizeLimits? { FeatureSizeLimits.parse(sizeText, isInternal: isInternal) }
}

// MARK: - Feature size

/// Limits of size parsed from the dimension above the frame.
nonisolated struct FeatureSizeLimits: Hashable, Sendable {
    let low: Double
    let high: Double
    let isInternal: Bool

    var mmc: Double { isInternal ? low : high }
    var lmc: Double { isInternal ? high : low }

    /// Accepts "6.2-6.4", "6.2–6.4", "6.3 ± 0.1", "6.3 +0.1 -0.05" and stacked limits "6.4 6.2".
    /// A leading count ("4X") and Ø/R prefixes are ignored.
    static func parse(_ raw: String, isInternal: Bool) -> FeatureSizeLimits? {
        var text = raw.replacing(",", with: ".")
        text = text.replacing(/\d+\s*[Xx×]\s/, with: " ")
        let numbers = text.matches(of: /\d*\.?\d+/).compactMap { Double($0.output) }
        guard !numbers.isEmpty else { return nil }

        if text.contains("±"), numbers.count >= 2 {
            return .init(low: numbers[0] - numbers[1], high: numbers[0] + numbers[1], isInternal: isInternal)
        }
        if text.contains("+"), numbers.count >= 3 {
            return .init(low: numbers[0] - numbers[2], high: numbers[0] + numbers[1], isInternal: isInternal)
        }
        if numbers.count >= 2 {
            let pair = numbers.prefix(2)
            guard let low = pair.min(), let high = pair.max(), high > low else { return nil }
            return .init(low: low, high: high, isInternal: isInternal)
        }
        return nil
    }
}

// MARK: - Explanation

/// What the small animation beside an explanation card shows.
nonisolated enum ExplanationVisual: Hashable, Sendable {
    case symbol(GDTCharacteristic)
    case zone(GDTCharacteristic, cylindrical: Bool)
    case datums(count: Int)
    case bonus(isInternal: Bool)
    case inspection(GDTCharacteristic)
    /// Every row of a stacked or composite frame drawn together, largest zone first.
    case stacked(layers: [StackLayer], featureCount: Int)

    /// Shown full width above the text rather than beside it.
    var isWide: Bool {
        if case .stacked = self { true } else { false }
    }
}

/// One row of a stacked frame, as the combined animation needs it.
nonisolated struct StackLayer: Hashable, Sendable {
    var characteristic: GDTCharacteristic
    var tolerance: Double
    var toleranceText: String
    var cylindrical: Bool
    /// Free to move inside the zone above it (it doesn't lock location to the datums).
    var floats: Bool
    /// Free to tilt as well (form controls have no orientation to a datum).
    var canTilt: Bool
}

nonisolated struct ExplanationSection: Identifiable, Sendable {
    var title: String
    var systemImage: String
    var lines: [String]
    var visual: ExplanationVisual? = nil
    var id: String { title }
}

extension Callout {
    /// Rule problems in reading order. Empty means the callout is legal per Y14.5-2018.
    var issues: [String] {
        var issues: [String] = []
        for (index, segment) in segments.enumerated() {
            var segmentIssues = segment.asFrame.problems
            for datum in segment.datums where datum.modifier != .rfs && !datum.kind.isFeatureOfSize {
                segmentIssues.append(String(localized: "Datum \(datum.label) is a flat face — \(datum.modifier.datumAbbreviation) only applies to a datum feature of size.",
                                            comment: "First variable: datum letter. Second: MMB or LMB"))
            }
            issues += segmentIssues.map { isStacked ? labelled(segmentName(index), $0) : $0 }
        }
        guard isStacked, let upper = segments.first else { return issues }

        if isComposite {
            let allowed: Set<GDTCharacteristic> = [.position, .profileOfSurface, .profileOfLine]
            if !allowed.contains(upper.characteristic) {
                issues.append(String(localized: "Composite frames are only defined for position and profile (Y14.5-2018 §10.5.1, §11.6)."))
            }
            for index in segments.indices.dropFirst() {
                let lower = segments[index], previous = segments[index - 1]
                if lower.tolerance >= previous.tolerance {
                    issues.append(labelled(segmentName(index), String(localized: "each lower segment needs a smaller tolerance than the one above.",
                                                                       comment: "Shown after a segment name and a colon, e.g. ‘Lower segment: …’")))
                }
                if !lower.datumLabels.isOrderedSubsequence(of: upper.datumLabels) {
                    issues.append(labelled(segmentName(index), String(localized: "lower-segment datums must repeat upper-segment datums in the same order of precedence.",
                                                                       comment: "Shown after a segment name and a colon, e.g. ‘Lower segment: …’")))
                }
            }
        } else {
            for i in segments.indices {
                for j in segments.indices where j > i {
                    let a = segments[i], b = segments[j]
                    if a.characteristic == b.characteristic, !a.datums.isEmpty, a.datumLabels == b.datumLabels {
                        issues.append(String(localized: "\(segmentName(i)) and \(segmentName(j)) reference exactly the same datums — the tighter one makes the other redundant (§10.5.2).",
                                             comment: "The variables are frame segment names, e.g. ‘Upper segment’ and ‘Lower segment’"))
                    }
                }
            }
            for index in segments.indices.dropFirst() where segments[index].tolerance >= segments[0].tolerance {
                issues.append(String(localized: "\(segmentName(index)) isn’t tighter than the segment above, so it doesn’t refine anything.",
                                     comment: "The variable is a frame segment name, e.g. ‘Lower segment’"))
            }
        }
        return issues
    }

    func segmentName(_ index: Int) -> String {
        guard isStacked else { return String(localized: "Frame") }
        if index == 0 { return String(localized: "Upper segment", comment: "Top row of a stacked feature control frame") }
        return segments.count == 2
            ? String(localized: "Lower segment", comment: "Bottom row of a two-row feature control frame")
            : String(localized: "Segment \(index + 1)", comment: "Numbered row of a stacked feature control frame")
    }

    /// "Lower segment: text", with the punctuation left to the translation.
    private func labelled(_ label: String, _ text: String) -> String {
        String(localized: "\(label): \(text)", comment: "A label followed by its text, e.g. ‘Lower segment: each lower segment needs…’")
    }

    /// The full explanation, deterministic and based on Y14.5-2018 — not generated text.
    var explanation: [ExplanationSection] {
        var sections: [ExplanationSection] = [summarySection]
        sections += segments.indices.map(segmentSection)
        if let datumSection { sections.append(datumSection) }
        if let sizeSection { sections.append(sizeSection) }
        sections.append(inspectionSection)
        return sections
    }

    private var summarySection: ExplanationSection {
        let title = String(localized: "Summary", comment: "Heading of the frame explanation")
        guard let upper = segments.first else {
            return ExplanationSection(title: title, systemImage: "text.magnifyingglass", lines: [String(localized: "No frame segments.")])
        }
        var lines: [String] = []
        let name = upper.characteristic.name.localizedLowercase
        let many = featureCount > 1
        let count = featureCount
        if !isStacked {
            lines.append(many
                         ? String(localized: "A single \(name) control on \(count) features (\(count)X).", comment: "First variable: lower-case GD&T characteristic name, e.g. ‘position’. Second and third: the number of features")
                         : String(localized: "A single \(name) control on the feature.", comment: "The variable is a lower-case GD&T characteristic name, e.g. ‘position’"))
        } else if isComposite {
            lines.append(many
                         ? String(localized: "A composite \(name) frame on \(count) features (\(count)X): one symbol shared by \(segments.count) rows.", comment: "First variable: lower-case GD&T characteristic name. Second and third: the number of features. Fourth: the number of rows")
                         : String(localized: "A composite \(name) frame on the feature: one symbol shared by \(segments.count) rows.", comment: "First variable: lower-case GD&T characteristic name. Second: the number of rows"))
            let severalLower = segments.count > 2
            if upper.characteristic == .position {
                lines.append(severalLower
                             ? String(localized: "The upper row locates the pattern to the datums. The lower rows hold the features tighter to each other.")
                             : String(localized: "The upper row locates the pattern to the datums. The lower row holds the features tighter to each other."))
            } else {
                lines.append(severalLower
                             ? String(localized: "The upper row locates the profile to the datums. The lower rows refine its shape, size and orientation.")
                             : String(localized: "The upper row locates the profile to the datums. The lower row refines its shape, size and orientation."))
            }
        } else {
            let names = segments.map { $0.characteristic.name.localizedLowercase }
            if Set(names).count == 1 {
                lines.append(many
                             ? String(localized: "\(segments.count) separate single-segment \(name) frames stacked on \(count) features (\(count)X). Each row is its own requirement and must be met on its own.", comment: "First variable: the number of frames. Second: lower-case GD&T characteristic name. Third and fourth: the number of features")
                             : String(localized: "\(segments.count) separate single-segment \(name) frames stacked on the feature. Each row is its own requirement and must be met on its own.", comment: "First variable: the number of frames. Second: lower-case GD&T characteristic name"))
            } else {
                let list = names.formatted(.list(type: .and))
                let stacked = many
                    ? String(localized: "Stacked frames on \(count) features (\(count)X): \(list).", comment: "First and second variables: the number of features. Third: a list of lower-case GD&T characteristic names")
                    : String(localized: "Stacked frames on the feature: \(list).", comment: "The variable is a list of lower-case GD&T characteristic names")
                let refine = segments.count > 2
                    ? String(localized: "The lower rows refine the one above.")
                    : String(localized: "The lower row refines the one above.")
                lines.append("\(stacked) \(refine)")
            }
        }
        lines.append(upper.characteristic.controls)
        if upper.characteristic.isRemovedIn2018 {
            lines.append(String(localized: "⚠︎ \(upper.characteristic.name) is no longer in Y14.5-2018 — the drawing is probably to an older standard.", comment: "The variable is a GD&T characteristic name, e.g. Concentricity"))
        }
        return ExplanationSection(title: title, systemImage: "text.magnifyingglass", lines: lines,
                                  visual: isStacked ? .stacked(layers: stackLayers, featureCount: featureCount) : .symbol(upper.characteristic))
    }

    /// The rows as layers for the combined animation. A lower row floats when it doesn't tie
    /// location to all of the upper row's datums (composite, a different control, or datums released).
    private var stackLayers: [StackLayer] {
        guard let upper = segments.first else { return [] }
        return segments.enumerated().map { index, segment in
            let floats = index > 0 && (isComposite
                                       || segment.characteristic != upper.characteristic
                                       || segment.datums.count < upper.datums.count)
            return StackLayer(characteristic: segment.characteristic, tolerance: segment.tolerance,
                              toleranceText: segment.toleranceText, cylindrical: segment.hasDiameter || segment.isSpherical,
                              floats: floats, canTilt: index > 0 && segment.characteristic.category == .form)
        }
    }

    private func segmentSection(_ index: Int) -> ExplanationSection {
        let segment = segments[index]
        var lines = [segment.asFrame.plainEnglish]
        lines += modifierLines(segment)

        if isStacked {
            let isUpper = index == 0
            if isComposite {
                lines.append(contentsOf: compositeRoleLines(segment, isUpper: isUpper))
            } else if isUpper {
                lines.append(String(localized: "Basic dimensions locate this zone to the datums: it is fixed in both translation and rotation."))
            } else {
                lines.append(contentsOf: refinementLines(segment, upper: segments[0]))
            }
        }
        let title = isStacked
            ? String(localized: "\(segmentName(index)) — \(segment.characteristic.name)", comment: "Card heading. First variable: frame segment name, e.g. ‘Upper segment’. Second: GD&T characteristic name")
            : segment.characteristic.name
        return ExplanationSection(title: title, systemImage: isStacked ? "\(min(index + 1, 50)).square" : "scope", lines: lines,
                                  visual: isStacked ? nil : .zone(segment.characteristic, cylindrical: segment.hasDiameter || segment.isSpherical))
    }

    private func compositeRoleLines(_ segment: CalloutSegment, isUpper: Bool) -> [String] {
        let isPosition = segment.characteristic == .position
        if isUpper {
            return [isPosition
                    ? String(localized: "Pattern-locating zone framework (PLTZF): the larger zones, locked to the datums in translation and rotation by the basic dimensions.")
                    : String(localized: "Profile-locating control: the larger zone, locked to the datums in translation and rotation.")]
        }
        var lines = [isPosition
                     ? String(localized: "Feature-relating zone framework (FRTZF): the smaller zones control spacing between the features. Basic dimensions to the datums do not apply to it.")
                     : String(localized: "Profile feature control: the smaller zone controls size, form and orientation of the profile but not its location.")]
        let paragraph = isPosition ? "§10.5.1(b)" : "§11.6.1"
        if segment.datums.isEmpty {
            lines.append(isPosition
                         ? String(localized: "No datums in this row, so the zone framework is free to translate and rotate — only the feature-to-feature relationship is controlled (\(paragraph)).", comment: "The variable is a paragraph number of the ASME standard")
                         : String(localized: "No datums in this row, so the zone is free to translate and rotate — only form and size are refined (\(paragraph)).", comment: "The variable is a paragraph number of the ASME standard"))
        } else {
            let list = segment.datumLabels.formatted(.list(type: .and))
            lines.append(segment.datums.count > 1
                         ? String(localized: "Datums \(list) here only constrain rotation (orientation), never translation (\(paragraph)).", comment: "First variable: a list of datum letters. Second: a paragraph number of the ASME standard")
                         : String(localized: "Datum \(list) here only constrains rotation (orientation), never translation (\(paragraph)).", comment: "First variable: a datum letter. Second: a paragraph number of the ASME standard"))
        }
        lines.append(isPosition
                     ? String(localized: "Every feature must sit inside both the upper and the lower zones at the same time.")
                     : String(localized: "The surface must lie inside both the upper and the lower zones at the same time."))
        return lines
    }

    private func refinementLines(_ segment: CalloutSegment, upper: CalloutSegment) -> [String] {
        if segment.characteristic == upper.characteristic {
            var lines = [String(localized: "Separate requirement with its own tolerance zone framework. Its datums constrain both translation and rotation, using the basic dimensions.")]
            let dropped = upper.datumLabels.filter { !segment.datumLabels.contains($0) }
            if !dropped.isEmpty {
                let list = dropped.formatted(.list(type: .and))
                lines.append(dropped.count > 1
                             ? String(localized: "Datums \(list) are released, so this tighter zone can slide in those directions while staying inside the upper zone.", comment: "The variable is a list of datum letters")
                             : String(localized: "Datum \(list) is released, so this tighter zone can slide in that direction while staying inside the upper zone.", comment: "The variable is a datum letter"))
            }
            return lines
        }
        switch segment.characteristic.category {
        case .form:
            return [String(localized: "Refinement: form only. Must be tighter than the controls above, which already limit form to their own value.")]
        case .orientation:
            return [String(localized: "Refinement: orientation only, no location. It tightens the tilt allowed by the \(upper.characteristic.name.localizedLowercase) above.", comment: "The variable is a lower-case GD&T characteristic name, e.g. ‘position’")]
        case .runout:
            return [String(localized: "Refinement: circular elements must also meet this runout as the part spins on the datum axis.")]
        default:
            return [String(localized: "Additional requirement that must be met together with the segment above.")]
        }
    }

    private func modifierLines(_ segment: CalloutSegment) -> [String] {
        var lines: [String] = []
        if segment.isSpherical { lines.append(String(localized: "SØ: the zone is a sphere — used for the centre of a ball or spherical feature.")) }
        if let height = segment.projectedHeight {
            lines.append(String(localized: "Ⓟ \(height.formatted()): the zone is projected \(height.formatted()) above the surface, where the mating stud or pin sits.", comment: "Both variables are the projected height"))
        }
        if segment.freeState { lines.append(String(localized: "Ⓕ: check this with the part unrestrained (free state).")) }
        if segment.tangentPlane { lines.append(String(localized: "Ⓣ: only the plane touching the high points must be in the zone — form errors are ignored.")) }
        if segment.statistical { lines.append(String(localized: "ST: the tolerance is met statistically — the process must show the required capability (Cpk).")) }
        if let unequal = segment.unequalValue {
            lines.append(String(localized: "Ⓤ \(unequal.formatted()): the zone is unequally disposed — \(unequal.formatted()) is in the direction that adds material.", comment: "Both variables are the unequal-bilateral value"))
        }
        if segment.dynamicProfile { lines.append(String(localized: "△ dynamic profile: this row controls form only; the zone can grow or shrink with the feature’s size.")) }
        return lines
    }

    // MARK: Datums

    /// Uses the segment with the most datums (normally the upper one) to build the datum reference frame.
    private var datumSection: ExplanationSection? {
        guard let frame = segments.max(by: { $0.datums.count < $1.datums.count }), !frame.datums.isEmpty else { return nil }
        var lines: [String] = []
        var remaining = DOF(translations: 3, rotations: 3)

        for (index, datum) in frame.datums.enumerated() {
            let locked = DOF.locked(by: datum.kind, at: index, previous: Array(frame.datums.prefix(index).map(\.kind)), remaining: remaining)
            remaining = remaining - locked
            let role = switch index {
            case 0: String(localized: "Primary datum \(datum.label)", comment: "The variable is a datum letter")
            case 1: String(localized: "Secondary datum \(datum.label)", comment: "The variable is a datum letter")
            case 2: String(localized: "Tertiary datum \(datum.label)", comment: "The variable is a datum letter")
            default: String(localized: "Datum \(index + 1): \(datum.label)", comment: "First variable: precedence number. Second: datum letter")
            }
            let kindName = datum.kind.name.localizedLowercase
            let kind = datum.isCommon
                ? String(localized: "\(kindName), common datum from two features at once", comment: "The variable is a lower-case datum feature kind, e.g. ‘flat face’")
                : kindName
            lines.append(String(localized: "\(role) — \(kind). \(contactPhrase(datum.kind, index: index)) Locks \(locked.description).",
                                comment: "First variable: e.g. ‘Primary datum A’. Second: datum feature kind. Third: how the part contacts it (a full sentence). Fourth: e.g. ‘1 translation and 2 rotations’"))
            lines.append("    " + boundaryPhrase(datum))
            if datum.translation {
                lines.append("    " + String(localized: "▷ translation: the simulator isn’t fixed at its basic location; it may slide to fully engage \(datum.label).", comment: "The variable is a datum letter"))
            }
        }

        if remaining.total == 0 {
            lines.append(String(localized: "All 6 degrees of freedom are locked — the part can’t move in the gauge."))
        } else {
            lines.append(String(localized: "Still free: \(remaining.description). That’s fine when the control doesn’t need them (for example, rotation about a hole pattern’s own axis).",
                                comment: "The variable lists the free degrees of freedom, e.g. ‘1 translation and 1 rotation’"))
        }
        let categories = Set(segments.map(\.characteristic.category))
        if categories.contains(.orientation) {
            lines.append(String(localized: "Orientation tolerances only use the rotational part of the datum reference frame (§9.3)."))
        }
        lines.append(String(localized: "Datum kinds are assumed — tap Edit to set flat face, cylinder, slot or sphere so the locked degrees of freedom are right."))
        return ExplanationSection(title: String(localized: "Datum Reference Frame"), systemImage: "cube.transparent", lines: lines,
                                  visual: .datums(count: frame.datums.count))
    }

    private func contactPhrase(_ kind: DatumFeatureKind, index: Int) -> String {
        switch (kind, index) {
        case (.plane, 0): String(localized: "The part is set down on it first (at least 3 high points).")
        case (.plane, 1): String(localized: "Then pushed against it (at least 2 points).", comment: "The part is pushed against the secondary datum")
        case (.plane, _): String(localized: "Then pushed against it last (at least 1 point).", comment: "The part is pushed against the tertiary datum")
        case (.axis, _): String(localized: "The gauge pin or ring closes onto the cylinder to find its axis.")
        case (.width, _): String(localized: "The gauge block centres in the slot/on the tab to find its centre plane.")
        case (.point, _): String(localized: "The gauge seats on the sphere to find its centre point.")
        }
    }

    private func boundaryPhrase(_ datum: CalloutDatum) -> String {
        switch datum.modifier {
        case .rfs where datum.kind.isFeatureOfSize:
            String(localized: "RMB: the simulator expands or contracts to fully contact the actual feature, so there’s no datum shift.")
        case .rfs:
            String(localized: "RMB: the part sits on the true plane through the high points.")
        case .mmc:
            String(localized: "MMB Ⓜ: the simulator is a fixed size at the maximum material boundary. As \(datum.label) departs from MMB the part can shift — datum shift. It moves the whole pattern; it isn’t bonus on each feature.",
                   comment: "The variable is a datum letter")
        case .lmc:
            String(localized: "LMB Ⓛ: the simulator is fixed at the least material boundary — used to protect wall thickness.")
        }
    }

    // MARK: Size

    private var sizeSection: ExplanationSection? {
        let modified = segments.filter { $0.material != .rfs }
        guard let size = featureSize else {
            guard !modified.isEmpty else { return nil }
            return ExplanationSection(title: String(localized: "Bonus Tolerance"), systemImage: "plus.forwardslash.minus",
                                      lines: [String(localized: "This frame applies at \(modified[0].material == .mmc ? "MMC" : "LMC"). Enter the size limits (Edit) to see the bonus and virtual condition.",
                                                     comment: "The variable is MMC or LMC")],
                                      visual: .bonus(isInternal: isInternal))
        }
        let fmt: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(3))) }
        let low = fmt(size.low), high = fmt(size.high)
        var lines = [
            isInternal
                ? String(localized: "Internal feature (hole/slot): limits \(low) – \(high).", comment: "The variables are the lower and upper size limits")
                : String(localized: "External feature (pin/boss): limits \(low) – \(high).", comment: "The variables are the lower and upper size limits"),
            String(localized: "MMC = \(fmt(size.mmc)), LMC = \(fmt(size.lmc)). Maximum bonus = \(fmt(abs(size.lmc - size.mmc))).", comment: "The variables are sizes"),
        ]
        for (index, segment) in segments.enumerated() where segment.material != .rfs {
            let atMMC = segment.material == .mmc
            let vc = isInternal ? (atMMC ? size.mmc - segment.tolerance : size.lmc + segment.tolerance)
                                : (atMMC ? size.mmc + segment.tolerance : size.lmc - segment.tolerance)
            let maxTol = fmt(segment.tolerance + abs(size.lmc - size.mmc))
            let tolerance = segment.toleranceText
            let growth = atMMC
                ? String(localized: "\(tolerance) at MMC grows to \(maxTol) at LMC.", comment: "The variables are tolerance values")
                : String(localized: "\(tolerance) at LMC grows to \(maxTol) at MMC.", comment: "The variables are tolerance values")
            let virtual = switch (atMMC, isInternal) {
            case (true, true): String(localized: "Virtual condition = \(fmt(vc)) — the size of a fixed gauge pin.", comment: "The variable is a size")
            case (true, false): String(localized: "Virtual condition = \(fmt(vc)) — the size of a fixed gauge ring.", comment: "The variable is a size")
            case (false, _): String(localized: "Virtual condition = \(fmt(vc)).", comment: "The variable is a size")
            }
            let line = "\(growth) \(virtual)"
            lines.append(isStacked ? labelled(segmentName(index), line) : line)
        }
        if modified.isEmpty {
            lines.append(String(localized: "No Ⓜ/Ⓛ in the frame, so the tolerance is RFS — no bonus."))
        }
        return ExplanationSection(title: String(localized: "Size, Bonus & Virtual Condition"), systemImage: "plus.forwardslash.minus", lines: lines,
                                  visual: .bonus(isInternal: isInternal))
    }

    // MARK: Inspection

    private var inspectionSection: ExplanationSection {
        let title = String(localized: "How to Inspect")
        guard let upper = segments.first else {
            return ExplanationSection(title: title, systemImage: "ruler", lines: [])
        }
        var lines: [String] = []
        if isStacked, isComposite, upper.characteristic == .position {
            lines.append(String(localized: "Check each row separately (§10.5.1). Upper: CMM aligned to the full datum reference frame, compare each axis to its basic location."))
            lines.append(String(localized: "Lower: best-fit the pattern to itself, allowing it to shift but only rotate as the repeated datums allow; compare to the smaller zone."))
            lines.append(String(localized: "With Ⓜ, two functional gauges work: one with pins at the upper virtual condition located to the datums, one at the lower virtual condition that only orients to the repeated datums."))
        } else if isStacked, isComposite {
            lines.append(String(localized: "Check each row separately (§11.6). Upper: scan against CAD in the full datum alignment. Lower: allow a best-fit shift, constrained only in rotation to the repeated datums."))
        } else if isStacked {
            lines.append(String(localized: "Each frame is a separate check with its own datum alignment, using the basic dimensions to the datums it references."))
            lines.append(upper.characteristic.inspection)
        } else {
            lines.append(upper.characteristic.inspection)
        }
        return ExplanationSection(title: title, systemImage: "ruler", lines: lines, visual: .inspection(upper.characteristic))
    }
}

// MARK: - Degrees of freedom

/// Degrees of freedom counted as translations and rotations, for a typical mutually perpendicular setup.
nonisolated struct DOF: Hashable, Sendable {
    var translations: Int
    var rotations: Int

    var total: Int { translations + rotations }

    var description: String {
        var parts: [String] = []
        if translations > 0 {
            parts.append(String(localized: "\(translations) translations", comment: "Count of translational degrees of freedom (linear movement, not language translation). Needs plural forms"))
        }
        if rotations > 0 {
            parts.append(String(localized: "\(rotations) rotations", comment: "Count of rotational degrees of freedom. Needs plural forms"))
        }
        return parts.isEmpty ? String(localized: "nothing new", comment: "No further degrees of freedom are locked") : parts.formatted(.list(type: .and))
    }

    static func - (lhs: DOF, rhs: DOF) -> DOF {
        DOF(translations: max(0, lhs.translations - rhs.translations), rotations: max(0, lhs.rotations - rhs.rotations))
    }

    /// What a datum locks given its precedence and the datums before it.
    static func locked(by kind: DatumFeatureKind, at index: Int, previous: [DatumFeatureKind], remaining: DOF) -> DOF {
        let wanted: DOF
        switch index {
        case 0:
            switch kind {
            case .plane, .width: wanted = DOF(translations: 1, rotations: 2)
            case .axis: wanted = DOF(translations: 2, rotations: 2)
            case .point: wanted = DOF(translations: 3, rotations: 0)
            }
        case 1:
            switch (previous.first ?? .plane, kind) {
            case (.plane, .plane), (.plane, .width), (.width, _): wanted = DOF(translations: 1, rotations: 1)
            case (.plane, .axis), (.plane, .point): wanted = DOF(translations: 2, rotations: 0)
            case (.axis, .plane), (.axis, .point): wanted = DOF(translations: 1, rotations: 0)
            case (.axis, .axis), (.axis, .width): wanted = DOF(translations: 0, rotations: 1)
            case (.point, _): wanted = DOF(translations: 0, rotations: 2)
            }
        default:
            // Tertiary: whatever is left that this kind of feature can stop.
            switch kind {
            case .point: wanted = DOF(translations: remaining.translations, rotations: 0)
            case .axis: wanted = DOF(translations: min(2, remaining.translations), rotations: remaining.translations == 0 ? min(1, remaining.rotations) : 0)
            case .plane, .width: wanted = DOF(translations: min(1, remaining.translations), rotations: remaining.translations == 0 ? min(1, remaining.rotations) : 0)
            }
        }
        return DOF(translations: min(wanted.translations, remaining.translations), rotations: min(wanted.rotations, remaining.rotations))
    }
}

extension Array where Element: Equatable {
    /// True when every element appears in `other` in the same relative order.
    nonisolated func isOrderedSubsequence(of other: [Element]) -> Bool {
        var iterator = other.makeIterator()
        return allSatisfy { element in
            while let next = iterator.next() { if next == element { return true } }
            return false
        }
    }
}

// MARK: - Examples

extension Callout {
    nonisolated static let examples: [(name: String, callout: Callout)] = [
        (String(localized: "Composite position — 4 holes", comment: "Name of an example feature control frame"), Callout(
            featureCount: 4, sizeText: "Ø6.2-6.4", isInternal: true, isComposite: true,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.5, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .position, tolerance: 0.1, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B")]),
            ])),
        (String(localized: "Two single-segment positions", comment: "Name of an example feature control frame"), Callout(
            featureCount: 4, sizeText: "Ø6.2-6.4", isInternal: true, isComposite: false,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.5, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .position, tolerance: 0.1, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B")]),
            ])),
        (String(localized: "Position refined by perpendicularity", comment: "Name of an example feature control frame"), Callout(
            featureCount: 1, sizeText: "Ø10.0-10.1", isInternal: true, isComposite: false,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.2, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .perpendicularity, tolerance: 0.05, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A")]),
            ])),
        (String(localized: "Composite profile", comment: "Name of an example feature control frame"), Callout(
            featureCount: 1, sizeText: "", isComposite: true,
            segments: [
                CalloutSegment(characteristic: .profileOfSurface, tolerance: 0.8,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .profileOfSurface, tolerance: 0.2, datums: [.init(label: "A")]),
            ])),
        (String(localized: "Position to a shaft at MMB", comment: "Name of an example feature control frame"), Callout(
            featureCount: 6, sizeText: "Ø4.0-4.2", isInternal: true, isComposite: false,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.25, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B", modifier: .mmc, kind: .axis)]),
            ])),
    ]
}
