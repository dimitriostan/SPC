//
//  GDTData.swift
//  SPC
//
//  GD&T reference content written for the shop floor, following ASME Y14.5-2018.
//

import Foundation

nonisolated enum GDTCategory: String, CaseIterable, Identifiable, Sendable {
    case form = "Form"
    case profile = "Profile"
    case orientation = "Orientation"
    case location = "Location"
    case runout = "Runout"

    var id: String { rawValue }

    var summary: String {
        switch self {
        case .form: "Shape of a single feature on its own. Never uses datums."
        case .profile: "Controls a line or surface against its true profile. Datums optional."
        case .orientation: "Tilt of a feature relative to datums. Datums required."
        case .location: "Where a feature sits relative to datums."
        case .runout: "Wobble of a surface as the part spins on a datum axis."
        }
    }
}

/// Whether a characteristic uses datums.
nonisolated enum DatumUse: Sendable {
    case never, optional, required
}

nonisolated enum GDTCharacteristic: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case straightness, flatness, circularity, cylindricity
    case profileOfLine, profileOfSurface
    case angularity, perpendicularity, parallelism
    case position, concentricity, symmetry
    case circularRunout, totalRunout

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .straightness: "Straightness"
        case .flatness: "Flatness"
        case .circularity: "Circularity"
        case .cylindricity: "Cylindricity"
        case .profileOfLine: "Profile of a Line"
        case .profileOfSurface: "Profile of a Surface"
        case .angularity: "Angularity"
        case .perpendicularity: "Perpendicularity"
        case .parallelism: "Parallelism"
        case .position: "Position"
        case .concentricity: "Concentricity"
        case .symmetry: "Symmetry"
        case .circularRunout: "Circular Runout"
        case .totalRunout: "Total Runout"
        }
    }

    var category: GDTCategory {
        switch self {
        case .straightness, .flatness, .circularity, .cylindricity: .form
        case .profileOfLine, .profileOfSurface: .profile
        case .angularity, .perpendicularity, .parallelism: .orientation
        case .position, .concentricity, .symmetry: .location
        case .circularRunout, .totalRunout: .runout
        }
    }

    var datumUse: DatumUse {
        switch category {
        case .form: .never
        case .profile: .optional
        case .orientation, .runout: .required
        case .location: self == .position ? .optional : .required
        }
    }

    /// Ø allowed in the tolerance (cylindrical zone).
    var allowsDiameter: Bool {
        switch self {
        case .straightness, .angularity, .perpendicularity, .parallelism, .position, .concentricity: true
        default: false
        }
    }

    /// MMC / LMC allowed (only when applied to a feature of size).
    var allowsMaterialModifier: Bool {
        switch self {
        case .straightness, .flatness, .angularity, .perpendicularity, .parallelism, .position: true
        default: false
        }
    }

    /// Withdrawn from ASME Y14.5-2018.
    var isRemovedIn2018: Bool { self == .concentricity || self == .symmetry }

    var controls: String {
        switch self {
        case .straightness:
            "How straight a line on a surface is, or how straight the axis of a pin or hole is."
        case .flatness:
            "How flat a surface is. Every point must lie between two parallel planes."
        case .circularity:
            "How round each cross-section of a diameter is, checked slice by slice."
        case .cylindricity:
            "Roundness, straightness and taper of a whole cylinder at once."
        case .profileOfLine:
            "The shape of each 2D line element of a curved surface against its true profile."
        case .profileOfSurface:
            "A whole 3D surface against its true shape. Can also control size, location and orientation."
        case .angularity:
            "The tilt of a surface, centre plane or axis at a basic angle to a datum. Since Y14.5-2018 this includes an implied 0° or 90°."
        case .perpendicularity:
            "How square a surface or axis is to a datum (90°)."
        case .parallelism:
            "How parallel a surface or axis is to a datum (0°)."
        case .position:
            "Where a feature of size (hole, pin, slot, boss) is located relative to datums."
        case .concentricity:
            "That the median points of a feature are centred on a datum axis."
        case .symmetry:
            "That the median points of a feature are centred on a datum plane."
        case .circularRunout:
            "Wobble of each circular element as the part turns 360° on the datum axis."
        case .totalRunout:
            "Wobble of the whole surface as the part turns and the indicator travels along it."
        }
    }

    var zone: String {
        switch self {
        case .straightness:
            "Surface line: two parallel lines the tolerance apart. Axis: a cylinder of Ø tolerance."
        case .flatness:
            "Two parallel planes the tolerance apart. They float — not related to any datum."
        case .circularity:
            "Two concentric circles, radially the tolerance apart, at each cross-section."
        case .cylindricity:
            "Two coaxial cylinders, radially the tolerance apart."
        case .profileOfLine:
            "Two lines following the true profile, the tolerance apart (equal-bilateral unless noted), at each section."
        case .profileOfSurface:
            "Two surfaces offset from the true profile, the tolerance apart in total."
        case .angularity:
            "Two parallel planes at the basic angle to the datum, the tolerance apart. Ø: a tilted cylinder."
        case .perpendicularity:
            "Two parallel planes at 90° to the datum. With Ø: a cylinder at 90° to the datum."
        case .parallelism:
            "Two planes parallel to the datum, the tolerance apart. With Ø: a cylinder parallel to the datum."
        case .position:
            "A cylinder of Ø tolerance at the true (basic) position. Grows by the bonus at MMC."
        case .concentricity:
            "A cylinder of Ø tolerance about the datum axis containing all median points."
        case .symmetry:
            "Two planes centred on the datum plane containing all median points."
        case .circularRunout:
            "Full indicator movement (FIM) at each circular element must not exceed the tolerance."
        case .totalRunout:
            "Two coaxial cylinders about the datum axis containing the whole surface (FIM)."
        }
    }

    var inspection: String {
        switch self {
        case .straightness:
            "Indicator travelling along a line element on a surface plate, or a CMM scan. For an axis, a full-form ring gauge at virtual condition works at MMC."
        case .flatness:
            "Support the part on three jacks, level it, and sweep an indicator over the whole face — FIM is flatness. A surface plate alone measures parallelism, not flatness."
        case .circularity:
            "Roundness machine or CMM. A V-block can miss odd-lobed shapes (3, 5 lobes) from centreless grinding."
        case .cylindricity:
            "Roundness machine with vertical travel, or a dense CMM scan of the whole surface."
        case .profileOfLine:
            "CMM scan of sections, or an optical comparator overlay at each section."
        case .profileOfSurface:
            "CMM scan against the CAD model, or a checking fixture with indicators at points."
        case .angularity:
            "Sine bar or angle plate set at the basic angle, then sweep the surface with an indicator."
        case .perpendicularity:
            "Datum face on a surface plate against an angle plate or square; sweep the surface. For a hole, a pin and indicator or CMM."
        case .parallelism:
            "Datum face down on a surface plate; sweep the top surface with a height gauge indicator. FIM is the parallelism."
        case .position:
            "CMM measures the actual axis; position = 2 × √(Δx² + Δy²). At MMC a functional gauge with pins at virtual condition is fastest."
        case .concentricity:
            "Needs median points — CMM only, and it’s slow. Usually replaced by runout or position."
        case .symmetry:
            "Needs median points across the width — CMM only. Usually replaced by position or profile."
        case .circularRunout:
            "Spin the part on the datum (between centres or in V-blocks) with an indicator at one spot; repeat at several spots."
        case .totalRunout:
            "Spin on the datum while the indicator traverses the whole length; read FIM over everything."
        }
    }

    var shopTip: String {
        switch self {
        case .straightness:
            "Long thin shafts bow when turned without a tailstock. Straightness of the axis at MMC can let you trade size for bend."
        case .flatness:
            "Clamp distortion is the usual killer — release clamps and take a light spring pass before the finish cut."
        case .circularity:
            "Three-jaw chucks squeeze thin rings into a 3-lobe shape. Use soft jaws or a pie chuck."
        case .cylindricity:
            "Tool deflection gives taper; heat gives barrel shapes. Check both ends and the middle."
        case .profileOfLine:
            "Watch ball-nose cusp height and step-over — they show up directly as profile error."
        case .profileOfSurface:
            "Profile with no datums only controls shape. With datums it locks location too — read the frame."
        case .angularity:
            "Programmed in the part, it’s about the fixture and tram. Check head tram on 5-axis jobs."
        case .perpendicularity:
            "Spindle tram and vise jaw squareness show up here first. Indicate the fixed jaw."
        case .parallelism:
            "Chips under the part during flipping are the number one cause. Clean the vise and use parallels."
        case .position:
            "Holes at MMC (smallest) get the least position tolerance — drill to the bigger end of the size to gain bonus."
        case .concentricity:
            "If you see it on a drawing, ask whether runout was meant — it’s far easier to check."
        case .symmetry:
            "Keyways are the usual case. Position of the slot width is the modern callout."
        case .circularRunout:
            "Re-chucking between ops is the main cause. Finish datum and controlled diameter in one setup if you can."
        case .totalRunout:
            "Includes taper and straightness — a tailstock or steady rest helps on long parts."
        }
    }

    /// Example frame for the detail page.
    var exampleFrame: FeatureControlFrame {
        switch self {
        case .straightness: FeatureControlFrame(characteristic: self, tolerance: 0.02, hasDiameter: true, material: .mmc)
        case .flatness: FeatureControlFrame(characteristic: self, tolerance: 0.05)
        case .circularity: FeatureControlFrame(characteristic: self, tolerance: 0.01)
        case .cylindricity: FeatureControlFrame(characteristic: self, tolerance: 0.015)
        case .profileOfLine: FeatureControlFrame(characteristic: self, tolerance: 0.1, datums: [.init(letter: "A")])
        case .profileOfSurface: FeatureControlFrame(characteristic: self, tolerance: 0.2, datums: [.init(letter: "A"), .init(letter: "B"), .init(letter: "C")])
        case .angularity: FeatureControlFrame(characteristic: self, tolerance: 0.05, datums: [.init(letter: "A")])
        case .perpendicularity: FeatureControlFrame(characteristic: self, tolerance: 0.03, hasDiameter: true, material: .mmc, datums: [.init(letter: "A")])
        case .parallelism: FeatureControlFrame(characteristic: self, tolerance: 0.02, datums: [.init(letter: "A")])
        case .position: FeatureControlFrame(characteristic: self, tolerance: 0.1, hasDiameter: true, material: .mmc, datums: [.init(letter: "A"), .init(letter: "B"), .init(letter: "C")])
        case .concentricity: FeatureControlFrame(characteristic: self, tolerance: 0.02, hasDiameter: true, datums: [.init(letter: "A")])
        case .symmetry: FeatureControlFrame(characteristic: self, tolerance: 0.05, datums: [.init(letter: "A")])
        case .circularRunout: FeatureControlFrame(characteristic: self, tolerance: 0.02, datums: [.init(letter: "A")])
        case .totalRunout: FeatureControlFrame(characteristic: self, tolerance: 0.03, datums: [.init(letter: "A"), .init(letter: "B")])
        }
    }

    var previous: GDTCharacteristic? { GDTCharacteristic(rawValue: rawValue - 1) }
    var next: GDTCharacteristic? { GDTCharacteristic(rawValue: rawValue + 1) }
}

/// Material condition modifier on the tolerance or a datum.
nonisolated enum MaterialModifier: String, CaseIterable, Identifiable, Hashable, Sendable {
    case rfs = "RFS"
    case mmc = "M"
    case lmc = "L"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .rfs: "Regardless of Feature Size"
        case .mmc: "Maximum Material Condition"
        case .lmc: "Least Material Condition"
        }
    }

    var shortName: String {
        switch self {
        case .rfs: "None (RFS)"
        case .mmc: "Ⓜ MMC"
        case .lmc: "Ⓛ LMC"
        }
    }

    /// On a datum feature reference, Y14.5-2018 calls these boundaries: RMB, MMB, LMB.
    var datumShortName: String {
        switch self {
        case .rfs: "RMB"
        case .mmc: "Ⓜ MMB"
        case .lmc: "Ⓛ LMB"
        }
    }

    var datumAbbreviation: String {
        switch self {
        case .rfs: "RMB"
        case .mmc: "MMB"
        case .lmc: "LMB"
        }
    }
}

/// Other modifiers shown in the glossary.
nonisolated struct ModifierInfo: Identifiable, Sendable {
    let symbol: String
    let name: String
    let meaning: String
    var id: String { symbol }

    static let all: [ModifierInfo] = [
        ModifierInfo(symbol: "Ⓜ", name: "Maximum Material Condition", meaning: "Tolerance applies when the feature has the most material — smallest hole, biggest pin. As size departs from MMC, bonus tolerance is added."),
        ModifierInfo(symbol: "Ⓛ", name: "Least Material Condition", meaning: "Tolerance applies at least material — biggest hole, smallest pin. Used to protect minimum wall thickness."),
        ModifierInfo(symbol: "Ⓕ", name: "Free State", meaning: "Applies with the part unrestrained — for flexible parts like thin rings or rubber."),
        ModifierInfo(symbol: "Ⓟ", name: "Projected Tolerance Zone", meaning: "The zone extends above the part by the stated height — used for holes that receive studs or press-fit pins."),
        ModifierInfo(symbol: "Ⓣ", name: "Tangent Plane", meaning: "Only the plane touching the high points must be in the zone — for mating faces."),
        ModifierInfo(symbol: "Ⓤ", name: "Unequal Bilateral", meaning: "Profile zone is split unequally; the value after Ⓤ is the amount towards more material."),
        ModifierInfo(symbol: "Ø", name: "Diameter", meaning: "The tolerance zone is cylindrical, not two parallel planes."),
        ModifierInfo(symbol: "SØ", name: "Spherical Diameter", meaning: "The tolerance zone is a sphere — used for ball centres."),
        ModifierInfo(symbol: "CF", name: "Continuous Feature", meaning: "Interrupted features (e.g. a diameter split by a groove) are treated as one feature."),
        ModifierInfo(symbol: "ST", name: "Statistical Tolerance", meaning: "The tolerance is met statistically — links nicely to SPC and Cpk requirements."),
        ModifierInfo(symbol: "◯↔", name: "All Around", meaning: "Profile applies all around the outline shown in that view."),
        ModifierInfo(symbol: "◎↔", name: "All Over", meaning: "Profile applies all over the 3D surface of the part (added in Y14.5-2018)."),
        ModifierInfo(symbol: "A↔B", name: "Between", meaning: "The tolerance applies only to the extent between points A and B."),
        ModifierInfo(symbol: "A→B", name: "From–To", meaning: "Like Between, but shows the direction the tolerance applies, from A to B (added in Y14.5-2018)."),
        ModifierInfo(symbol: "Ⓘ", name: "Independency", meaning: "Rule #1 does not apply to that size — perfect form at MMC is not required. Form is uncontrolled unless a separate form tolerance is added."),
        ModifierInfo(symbol: "△", name: "Dynamic Profile", meaning: "A refining profile tolerance that controls form only, not size — the zone can grow or shrink with the feature (added in Y14.5-2018)."),
        ModifierInfo(symbol: "▷", name: "Datum Translation", meaning: "Placed after a datum in the frame: the datum simulator may move (translate) to fully engage the datum feature instead of being fixed at its basic location."),
        ModifierInfo(symbol: "Ⓜ Ⓛ on datums", name: "MMB / LMB", meaning: "After a datum letter, Ⓜ means maximum material boundary (MMB) and Ⓛ least material boundary (LMB). With no modifier, the datum applies RMB (regardless of material boundary)."),
        ModifierInfo(symbol: "▭", name: "Basic Dimension", meaning: "A boxed dimension is theoretically exact. Its tolerance comes from the feature control frame."),
    ]
}
