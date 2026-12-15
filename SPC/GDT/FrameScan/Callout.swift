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
        case .plane: "Flat face"
        case .axis: "Cylinder (axis)"
        case .width: "Slot / tab (centre plane)"
        case .point: "Sphere (point)"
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

nonisolated struct ExplanationSection: Identifiable, Sendable {
    var title: String
    var systemImage: String
    var lines: [String]
    var id: String { title }
}

extension Callout {
    /// Rule problems in reading order. Empty means the callout is legal per Y14.5-2018.
    var issues: [String] {
        var issues: [String] = []
        for (index, segment) in segments.enumerated() {
            let prefix = isStacked ? "\(segmentName(index)): " : ""
            issues += segment.asFrame.problems.map { prefix + $0 }
            for datum in segment.datums where datum.modifier != .rfs && !datum.kind.isFeatureOfSize {
                issues.append(prefix + "Datum \(datum.label) is a flat face — \(datum.modifier.datumAbbreviation) only applies to a datum feature of size.")
            }
        }
        guard isStacked, let upper = segments.first else { return issues }

        if isComposite {
            let allowed: Set<GDTCharacteristic> = [.position, .profileOfSurface, .profileOfLine]
            if !allowed.contains(upper.characteristic) {
                issues.append("Composite frames are only defined for position and profile (Y14.5-2018 §10.5.1, §11.6).")
            }
            for index in segments.indices.dropFirst() {
                let lower = segments[index], previous = segments[index - 1]
                if lower.tolerance >= previous.tolerance {
                    issues.append("\(segmentName(index)): each lower segment needs a smaller tolerance than the one above.")
                }
                if !lower.datumLabels.isOrderedSubsequence(of: upper.datumLabels) {
                    issues.append("\(segmentName(index)): lower-segment datums must repeat upper-segment datums in the same order of precedence.")
                }
            }
        } else {
            for i in segments.indices {
                for j in segments.indices where j > i {
                    let a = segments[i], b = segments[j]
                    if a.characteristic == b.characteristic, !a.datums.isEmpty, a.datumLabels == b.datumLabels {
                        issues.append("\(segmentName(i)) and \(segmentName(j)) reference exactly the same datums — the tighter one makes the other redundant (§10.5.2).")
                    }
                }
            }
            for index in segments.indices.dropFirst() where segments[index].tolerance >= segments[0].tolerance {
                issues.append("\(segmentName(index)) isn’t tighter than the segment above, so it doesn’t refine anything.")
            }
        }
        return issues
    }

    func segmentName(_ index: Int) -> String {
        guard isStacked else { return "Frame" }
        if index == 0 { return "Upper segment" }
        return segments.count == 2 ? "Lower segment" : "Segment \(index + 1)"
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

    private var featuresPhrase: String {
        featureCount > 1 ? "\(featureCount) features (\(featureCount)X)" : "the feature"
    }

    private var summarySection: ExplanationSection {
        guard let upper = segments.first else {
            return ExplanationSection(title: "Summary", systemImage: "text.magnifyingglass", lines: ["No frame segments."])
        }
        var lines: [String] = []
        let name = upper.characteristic.name.lowercased()
        if !isStacked {
            lines.append("A single \(name) control on \(featuresPhrase).")
        } else if isComposite {
            lines.append("A composite \(name) frame on \(featuresPhrase): one symbol shared by \(segments.count) rows.")
            lines.append(upper.characteristic == .position
                         ? "The upper row locates the pattern to the datums. The lower row\(segments.count > 2 ? "s" : "") hold\(segments.count > 2 ? "" : "s") the features tighter to each other."
                         : "The upper row locates the profile to the datums. The lower row\(segments.count > 2 ? "s" : "") refine\(segments.count > 2 ? "" : "s") its shape, size and orientation.")
        } else {
            let names = segments.map { $0.characteristic.name.lowercased() }
            if Set(names).count == 1 {
                lines.append("\(segments.count) separate single-segment \(name) frames stacked on \(featuresPhrase). Each row is its own requirement and must be met on its own.")
            } else {
                lines.append("Stacked frames on \(featuresPhrase): \(names.formatted(.list(type: .and))). The lower row\(segments.count > 2 ? "s" : "") refine\(segments.count > 2 ? "" : "s") the one above.")
            }
        }
        lines.append(upper.characteristic.controls)
        if upper.characteristic.isRemovedIn2018 {
            lines.append("⚠︎ \(upper.characteristic.name) is no longer in Y14.5-2018 — the drawing is probably to an older standard.")
        }
        return ExplanationSection(title: "Summary", systemImage: "text.magnifyingglass", lines: lines)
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
                lines.append("Basic dimensions locate this zone to the datums: it is fixed in both translation and rotation.")
            } else {
                lines.append(contentsOf: refinementLines(segment, upper: segments[0]))
            }
        }
        let title = isStacked ? "\(segmentName(index)) — \(segment.characteristic.name)" : segment.characteristic.name
        return ExplanationSection(title: title, systemImage: isStacked ? "\(min(index + 1, 50)).square" : "scope", lines: lines)
    }

    private func compositeRoleLines(_ segment: CalloutSegment, isUpper: Bool) -> [String] {
        let isPosition = segment.characteristic == .position
        if isUpper {
            return [isPosition
                    ? "Pattern-locating zone framework (PLTZF): the larger zones, locked to the datums in translation and rotation by the basic dimensions."
                    : "Profile-locating control: the larger zone, locked to the datums in translation and rotation."]
        }
        var lines = [isPosition
                     ? "Feature-relating zone framework (FRTZF): the smaller zones control spacing between the features. Basic dimensions to the datums do not apply to it."
                     : "Profile feature control: the smaller zone controls size, form and orientation of the profile but not its location."]
        let paragraph = isPosition ? "§10.5.1(b)" : "§11.6.1"
        if segment.datums.isEmpty {
            lines.append(isPosition
                         ? "No datums in this row, so the zone framework is free to translate and rotate — only the feature-to-feature relationship is controlled (\(paragraph))."
                         : "No datums in this row, so the zone is free to translate and rotate — only form and size are refined (\(paragraph)).")
        } else {
            let plural = segment.datums.count > 1
            lines.append("Datum\(plural ? "s" : "") \(segment.datumLabels.formatted(.list(type: .and))) here only constrain\(plural ? "" : "s") rotation (orientation), never translation (\(paragraph)).")
        }
        lines.append(isPosition
                     ? "Every feature must sit inside both the upper and the lower zones at the same time."
                     : "The surface must lie inside both the upper and the lower zones at the same time.")
        return lines
    }

    private func refinementLines(_ segment: CalloutSegment, upper: CalloutSegment) -> [String] {
        if segment.characteristic == upper.characteristic {
            var lines = ["Separate requirement with its own tolerance zone framework. Its datums constrain both translation and rotation, using the basic dimensions."]
            let dropped = upper.datumLabels.filter { !segment.datumLabels.contains($0) }
            if !dropped.isEmpty {
                lines.append("Datum\(dropped.count > 1 ? "s" : "") \(dropped.formatted(.list(type: .and))) \(dropped.count > 1 ? "are" : "is") released, so this tighter zone can slide in \(dropped.count > 1 ? "those directions" : "that direction") while staying inside the upper zone.")
            }
            return lines
        }
        switch segment.characteristic.category {
        case .form:
            return ["Refinement: form only. Must be tighter than the controls above, which already limit form to their own value."]
        case .orientation:
            return ["Refinement: orientation only, no location. It tightens the tilt allowed by the \(upper.characteristic.name.lowercased()) above."]
        case .runout:
            return ["Refinement: circular elements must also meet this runout as the part spins on the datum axis."]
        default:
            return ["Additional requirement that must be met together with the segment above."]
        }
    }

    private func modifierLines(_ segment: CalloutSegment) -> [String] {
        var lines: [String] = []
        if segment.isSpherical { lines.append("SØ: the zone is a sphere — used for the centre of a ball or spherical feature.") }
        if let height = segment.projectedHeight {
            lines.append("Ⓟ \(height.formatted()): the zone is projected \(height.formatted()) above the surface, where the mating stud or pin sits.")
        }
        if segment.freeState { lines.append("Ⓕ: check this with the part unrestrained (free state).") }
        if segment.tangentPlane { lines.append("Ⓣ: only the plane touching the high points must be in the zone — form errors are ignored.") }
        if segment.statistical { lines.append("ST: the tolerance is met statistically — the process must show the required capability (Cpk).") }
        if let unequal = segment.unequalValue {
            lines.append("Ⓤ \(unequal.formatted()): the zone is unequally disposed — \(unequal.formatted()) is in the direction that adds material.")
        }
        if segment.dynamicProfile { lines.append("△ dynamic profile: this row controls form only; the zone can grow or shrink with the feature’s size.") }
        return lines
    }

    // MARK: Datums

    /// Uses the segment with the most datums (normally the upper one) to build the datum reference frame.
    private var datumSection: ExplanationSection? {
        guard let frame = segments.max(by: { $0.datums.count < $1.datums.count }), !frame.datums.isEmpty else { return nil }
        var lines: [String] = []
        var remaining = DOF(translations: 3, rotations: 3)
        let precedence = ["Primary", "Secondary", "Tertiary"]

        for (index, datum) in frame.datums.enumerated() {
            let locked = DOF.locked(by: datum.kind, at: index, previous: Array(frame.datums.prefix(index).map(\.kind)), remaining: remaining)
            remaining = remaining - locked
            let role = index < precedence.count ? precedence[index] : "Datum \(index + 1)"
            var text = "\(role) datum \(datum.label) — \(datum.kind.name.lowercased())\(datum.isCommon ? ", common datum from two features at once" : ""). "
            text += contactPhrase(datum.kind, index: index)
            text += " Locks \(locked.description)."
            lines.append(text)
            lines.append("    " + boundaryPhrase(datum))
            if datum.translation {
                lines.append("    ▷ translation: the simulator isn’t fixed at its basic location; it may slide to fully engage \(datum.label).")
            }
        }

        if remaining.total == 0 {
            lines.append("All 6 degrees of freedom are locked — the part can’t move in the gauge.")
        } else {
            lines.append("Still free: \(remaining.description). That’s fine when the control doesn’t need them (for example, rotation about a hole pattern’s own axis).")
        }
        let categories = Set(segments.map(\.characteristic.category))
        if categories.contains(.orientation) {
            lines.append("Orientation tolerances only use the rotational part of the datum reference frame (§9.3).")
        }
        lines.append("Datum kinds are assumed — tap Edit to set flat face, cylinder, slot or sphere so the locked degrees of freedom are right.")
        return ExplanationSection(title: "Datum Reference Frame", systemImage: "cube.transparent", lines: lines)
    }

    private func contactPhrase(_ kind: DatumFeatureKind, index: Int) -> String {
        switch (kind, index) {
        case (.plane, 0): "The part is set down on it first (at least 3 high points)."
        case (.plane, 1): "Then pushed against it (at least 2 points)."
        case (.plane, _): "Then pushed against it last (at least 1 point)."
        case (.axis, _): "The gauge pin or ring closes onto the cylinder to find its axis."
        case (.width, _): "The gauge block centres in the slot/on the tab to find its centre plane."
        case (.point, _): "The gauge seats on the sphere to find its centre point."
        }
    }

    private func boundaryPhrase(_ datum: CalloutDatum) -> String {
        switch datum.modifier {
        case .rfs where datum.kind.isFeatureOfSize:
            "RMB: the simulator expands or contracts to fully contact the actual feature, so there’s no datum shift."
        case .rfs:
            "RMB: the part sits on the true plane through the high points."
        case .mmc:
            "MMB Ⓜ: the simulator is a fixed size at the maximum material boundary. As \(datum.label) departs from MMB the part can shift — datum shift. It moves the whole pattern; it isn’t bonus on each feature."
        case .lmc:
            "LMB Ⓛ: the simulator is fixed at the least material boundary — used to protect wall thickness."
        }
    }

    // MARK: Size

    private var sizeSection: ExplanationSection? {
        let modified = segments.filter { $0.material != .rfs }
        guard let size = featureSize else {
            guard !modified.isEmpty else { return nil }
            return ExplanationSection(title: "Bonus Tolerance", systemImage: "plus.forwardslash.minus",
                                      lines: ["This frame applies at \(modified[0].material == .mmc ? "MMC" : "LMC"). Enter the size limits (Edit) to see the bonus and virtual condition."])
        }
        let fmt: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(3))) }
        var lines = [
            "\(isInternal ? "Internal feature (hole/slot)" : "External feature (pin/boss)"): limits \(fmt(size.low)) – \(fmt(size.high)).",
            "MMC = \(fmt(size.mmc)), LMC = \(fmt(size.lmc)). Maximum bonus = \(fmt(abs(size.lmc - size.mmc))).",
        ]
        for (index, segment) in segments.enumerated() where segment.material != .rfs {
            let atMMC = segment.material == .mmc
            let vc = isInternal ? (atMMC ? size.mmc - segment.tolerance : size.lmc + segment.tolerance)
                                : (atMMC ? size.mmc + segment.tolerance : size.lmc - segment.tolerance)
            let maxTol = segment.tolerance + abs(size.lmc - size.mmc)
            let name = isStacked ? "\(segmentName(index)): " : ""
            lines.append("\(name)\(segment.toleranceText) at \(atMMC ? "MMC" : "LMC") grows to \(fmt(maxTol)) at \(atMMC ? "LMC" : "MMC"). Virtual condition = \(fmt(vc))\(atMMC ? " — the size of a fixed gauge \(isInternal ? "pin" : "ring")" : "").")
        }
        if modified.isEmpty {
            lines.append("No Ⓜ/Ⓛ in the frame, so the tolerance is RFS — no bonus.")
        }
        return ExplanationSection(title: "Size, Bonus & Virtual Condition", systemImage: "plus.forwardslash.minus", lines: lines)
    }

    // MARK: Inspection

    private var inspectionSection: ExplanationSection {
        guard let upper = segments.first else {
            return ExplanationSection(title: "How to Inspect", systemImage: "ruler", lines: [])
        }
        var lines: [String] = []
        if isStacked, isComposite, upper.characteristic == .position {
            lines.append("Check each row separately (§10.5.1). Upper: CMM aligned to the full datum reference frame, compare each axis to its basic location.")
            lines.append("Lower: best-fit the pattern to itself, allowing it to shift but only rotate as the repeated datums allow; compare to the smaller zone.")
            lines.append("With Ⓜ, two functional gauges work: one with pins at the upper virtual condition located to the datums, one at the lower virtual condition that only orients to the repeated datums.")
        } else if isStacked, isComposite {
            lines.append("Check each row separately (§11.6). Upper: scan against CAD in the full datum alignment. Lower: allow a best-fit shift, constrained only in rotation to the repeated datums.")
        } else if isStacked {
            lines.append("Each frame is a separate check with its own datum alignment, using the basic dimensions to the datums it references.")
            lines.append(upper.characteristic.inspection)
        } else {
            lines.append(upper.characteristic.inspection)
        }
        return ExplanationSection(title: "How to Inspect", systemImage: "ruler", lines: lines)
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
        if translations > 0 { parts.append("\(translations) translation\(translations == 1 ? "" : "s")") }
        if rotations > 0 { parts.append("\(rotations) rotation\(rotations == 1 ? "" : "s")") }
        return parts.isEmpty ? "nothing new" : parts.formatted(.list(type: .and))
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
        ("Composite position — 4 holes", Callout(
            featureCount: 4, sizeText: "Ø6.2-6.4", isInternal: true, isComposite: true,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.5, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .position, tolerance: 0.1, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B")]),
            ])),
        ("Two single-segment positions", Callout(
            featureCount: 4, sizeText: "Ø6.2-6.4", isInternal: true, isComposite: false,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.5, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .position, tolerance: 0.1, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B")]),
            ])),
        ("Position refined by perpendicularity", Callout(
            featureCount: 1, sizeText: "Ø10.0-10.1", isInternal: true, isComposite: false,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.2, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .perpendicularity, tolerance: 0.05, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A")]),
            ])),
        ("Composite profile", Callout(
            featureCount: 1, sizeText: "", isComposite: true,
            segments: [
                CalloutSegment(characteristic: .profileOfSurface, tolerance: 0.8,
                               datums: [.init(label: "A"), .init(label: "B"), .init(label: "C")]),
                CalloutSegment(characteristic: .profileOfSurface, tolerance: 0.2, datums: [.init(label: "A")]),
            ])),
        ("Position to a shaft at MMB", Callout(
            featureCount: 6, sizeText: "Ø4.0-4.2", isInternal: true, isComposite: false,
            segments: [
                CalloutSegment(characteristic: .position, tolerance: 0.25, hasDiameter: true, material: .mmc,
                               datums: [.init(label: "A"), .init(label: "B", modifier: .mmc, kind: .axis)]),
            ])),
    ]
}
