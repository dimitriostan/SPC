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

    /// Display name. `rawValue` stays English because it is the stable identifier.
    var name: String {
        switch self {
        case .form: String(localized: "Form", comment: "GD&T tolerance category (straightness, flatness, circularity, cylindricity)")
        case .profile: String(localized: "Profile", comment: "GD&T tolerance category (profile of a line or surface)")
        case .orientation: String(localized: "Orientation", comment: "GD&T tolerance category (angularity, perpendicularity, parallelism)")
        case .location: String(localized: "Location", comment: "GD&T tolerance category (position, concentricity, symmetry)")
        case .runout: String(localized: "Runout", comment: "GD&T tolerance category (circular and total runout)")
        }
    }

    var summary: String {
        switch self {
        case .form: String(localized: "Shape of a single feature on its own. Never uses datums.")
        case .profile: String(localized: "Controls a line or surface against its true profile. Datums optional.")
        case .orientation: String(localized: "Tilt of a feature relative to datums. Datums required.")
        case .location: String(localized: "Where a feature sits relative to datums.")
        case .runout: String(localized: "Wobble of a surface as the part spins on a datum axis.")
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
        case .straightness: String(localized: "Straightness")
        case .flatness: String(localized: "Flatness")
        case .circularity: String(localized: "Circularity")
        case .cylindricity: String(localized: "Cylindricity")
        case .profileOfLine: String(localized: "Profile of a Line")
        case .profileOfSurface: String(localized: "Profile of a Surface")
        case .angularity: String(localized: "Angularity")
        case .perpendicularity: String(localized: "Perpendicularity")
        case .parallelism: String(localized: "Parallelism")
        case .position: String(localized: "Position")
        case .concentricity: String(localized: "Concentricity")
        case .symmetry: String(localized: "Symmetry")
        case .circularRunout: String(localized: "Circular Runout")
        case .totalRunout: String(localized: "Total Runout")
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
            String(localized: "How straight a line on a surface is, or how straight the axis of a pin or hole is.")
        case .flatness:
            String(localized: "How flat a surface is. Every point must lie between two parallel planes.")
        case .circularity:
            String(localized: "How round each cross-section of a diameter is, checked slice by slice.")
        case .cylindricity:
            String(localized: "Roundness, straightness and taper of a whole cylinder at once.")
        case .profileOfLine:
            String(localized: "The shape of each 2D line element of a curved surface against its true profile.")
        case .profileOfSurface:
            String(localized: "A whole 3D surface against its true shape. Can also control size, location and orientation.")
        case .angularity:
            String(localized: "The tilt of a surface, centre plane or axis at a basic angle to a datum. Since Y14.5-2018 this includes an implied 0° or 90°.")
        case .perpendicularity:
            String(localized: "How square a surface or axis is to a datum (90°).")
        case .parallelism:
            String(localized: "How parallel a surface or axis is to a datum (0°).")
        case .position:
            String(localized: "Where a feature of size (hole, pin, slot, boss) is located relative to datums.")
        case .concentricity:
            String(localized: "That the median points of a feature are centred on a datum axis.")
        case .symmetry:
            String(localized: "That the median points of a feature are centred on a datum plane.")
        case .circularRunout:
            String(localized: "Wobble of each circular element as the part turns 360° on the datum axis.")
        case .totalRunout:
            String(localized: "Wobble of the whole surface as the part turns and the indicator travels along it.")
        }
    }

    var zone: String {
        switch self {
        case .straightness:
            String(localized: "Surface line: two parallel lines the tolerance apart. Axis: a cylinder of Ø tolerance.")
        case .flatness:
            String(localized: "Two parallel planes the tolerance apart. They float — not related to any datum.")
        case .circularity:
            String(localized: "Two concentric circles, radially the tolerance apart, at each cross-section.")
        case .cylindricity:
            String(localized: "Two coaxial cylinders, radially the tolerance apart.")
        case .profileOfLine:
            String(localized: "Two lines following the true profile, the tolerance apart (equal-bilateral unless noted), at each section.")
        case .profileOfSurface:
            String(localized: "Two surfaces offset from the true profile, the tolerance apart in total.")
        case .angularity:
            String(localized: "Two parallel planes at the basic angle to the datum, the tolerance apart. Ø: a tilted cylinder.")
        case .perpendicularity:
            String(localized: "Two parallel planes at 90° to the datum. With Ø: a cylinder at 90° to the datum.")
        case .parallelism:
            String(localized: "Two planes parallel to the datum, the tolerance apart. With Ø: a cylinder parallel to the datum.")
        case .position:
            String(localized: "A cylinder of Ø tolerance at the true (basic) position. Grows by the bonus at MMC.")
        case .concentricity:
            String(localized: "A cylinder of Ø tolerance about the datum axis containing all median points.")
        case .symmetry:
            String(localized: "Two planes centred on the datum plane containing all median points.")
        case .circularRunout:
            String(localized: "Full indicator movement (FIM) at each circular element must not exceed the tolerance.")
        case .totalRunout:
            String(localized: "Two coaxial cylinders about the datum axis containing the whole surface (FIM).")
        }
    }

    var inspection: String {
        switch self {
        case .straightness:
            String(localized: "Indicator travelling along a line element on a surface plate, or a CMM scan. For an axis, a full-form ring gauge at virtual condition works at MMC.")
        case .flatness:
            String(localized: "Support the part on three jacks, level it, and sweep an indicator over the whole face — FIM is flatness. A surface plate alone measures parallelism, not flatness.")
        case .circularity:
            String(localized: "Roundness machine or CMM. A V-block can miss odd-lobed shapes (3, 5 lobes) from centreless grinding.")
        case .cylindricity:
            String(localized: "Roundness machine with vertical travel, or a dense CMM scan of the whole surface.")
        case .profileOfLine:
            String(localized: "CMM scan of sections, or an optical comparator overlay at each section.")
        case .profileOfSurface:
            String(localized: "CMM scan against the CAD model, or a checking fixture with indicators at points.")
        case .angularity:
            String(localized: "Sine bar or angle plate set at the basic angle, then sweep the surface with an indicator.")
        case .perpendicularity:
            String(localized: "Datum face on a surface plate against an angle plate or square; sweep the surface. For a hole, a pin and indicator or CMM.")
        case .parallelism:
            String(localized: "Datum face down on a surface plate; sweep the top surface with a height gauge indicator. FIM is the parallelism.")
        case .position:
            String(localized: "CMM measures the actual axis; position = 2 × √(Δx² + Δy²). At MMC a functional gauge with pins at virtual condition is fastest.")
        case .concentricity:
            String(localized: "Needs median points — CMM only, and it’s slow. Usually replaced by runout or position.")
        case .symmetry:
            String(localized: "Needs median points across the width — CMM only. Usually replaced by position or profile.")
        case .circularRunout:
            String(localized: "Spin the part on the datum (between centres or in V-blocks) with an indicator at one spot; repeat at several spots.")
        case .totalRunout:
            String(localized: "Spin on the datum while the indicator traverses the whole length; read FIM over everything.")
        }
    }

    var shopTip: String {
        switch self {
        case .straightness:
            String(localized: "Long thin shafts bow when turned without a tailstock. Straightness of the axis at MMC can let you trade size for bend.")
        case .flatness:
            String(localized: "Clamp distortion is the usual killer — release clamps and take a light spring pass before the finish cut.")
        case .circularity:
            String(localized: "Three-jaw chucks squeeze thin rings into a 3-lobe shape. Use soft jaws or a pie chuck.")
        case .cylindricity:
            String(localized: "Tool deflection gives taper; heat gives barrel shapes. Check both ends and the middle.")
        case .profileOfLine:
            String(localized: "Watch ball-nose cusp height and step-over — they show up directly as profile error.")
        case .profileOfSurface:
            String(localized: "Profile with no datums only controls shape. With datums it locks location too — read the frame.")
        case .angularity:
            String(localized: "Programmed in the part, it’s about the fixture and tram. Check head tram on 5-axis jobs.")
        case .perpendicularity:
            String(localized: "Spindle tram and vise jaw squareness show up here first. Indicate the fixed jaw.")
        case .parallelism:
            String(localized: "Chips under the part during flipping are the number one cause. Clean the vise and use parallels.")
        case .position:
            String(localized: "Holes at MMC (smallest) get the least position tolerance — drill to the bigger end of the size to gain bonus.")
        case .concentricity:
            String(localized: "If you see it on a drawing, ask whether runout was meant — it’s far easier to check.")
        case .symmetry:
            String(localized: "Keyways are the usual case. Position of the slot width is the modern callout.")
        case .circularRunout:
            String(localized: "Re-chucking between ops is the main cause. Finish datum and controlled diameter in one setup if you can.")
        case .totalRunout:
            String(localized: "Includes taper and straightness — a tailstock or steady rest helps on long parts.")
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
        case .rfs: String(localized: "Regardless of Feature Size")
        case .mmc: String(localized: "Maximum Material Condition")
        case .lmc: String(localized: "Least Material Condition")
        }
    }

    var shortName: String {
        switch self {
        case .rfs: String(localized: "None (RFS)")
        case .mmc: String(localized: "Ⓜ MMC")
        case .lmc: String(localized: "Ⓛ LMC")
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
        ModifierInfo(symbol: "Ⓜ", name: String(localized: "Maximum Material Condition"), meaning: String(localized: "Tolerance applies when the feature has the most material — smallest hole, biggest pin. As size departs from MMC, bonus tolerance is added.")),
        ModifierInfo(symbol: "Ⓛ", name: String(localized: "Least Material Condition"), meaning: String(localized: "Tolerance applies at least material — biggest hole, smallest pin. Used to protect minimum wall thickness.")),
        ModifierInfo(symbol: "Ⓕ", name: String(localized: "Free State"), meaning: String(localized: "Applies with the part unrestrained — for flexible parts like thin rings or rubber.")),
        ModifierInfo(symbol: "Ⓟ", name: String(localized: "Projected Tolerance Zone"), meaning: String(localized: "The zone extends above the part by the stated height — used for holes that receive studs or press-fit pins.")),
        ModifierInfo(symbol: "Ⓣ", name: String(localized: "Tangent Plane"), meaning: String(localized: "Only the plane touching the high points must be in the zone — for mating faces.")),
        ModifierInfo(symbol: "Ⓤ", name: String(localized: "Unequal Bilateral"), meaning: String(localized: "Profile zone is split unequally; the value after Ⓤ is the amount towards more material.")),
        ModifierInfo(symbol: "Ø", name: String(localized: "Diameter"), meaning: String(localized: "The tolerance zone is cylindrical, not two parallel planes.")),
        ModifierInfo(symbol: "SØ", name: String(localized: "Spherical Diameter"), meaning: String(localized: "The tolerance zone is a sphere — used for ball centres.")),
        ModifierInfo(symbol: "CF", name: String(localized: "Continuous Feature"), meaning: String(localized: "Interrupted features (e.g. a diameter split by a groove) are treated as one feature.")),
        ModifierInfo(symbol: "ST", name: String(localized: "Statistical Tolerance"), meaning: String(localized: "The tolerance is met statistically — links nicely to SPC and Cpk requirements.")),
        ModifierInfo(symbol: "◯↔", name: String(localized: "All Around"), meaning: String(localized: "Profile applies all around the outline shown in that view.")),
        ModifierInfo(symbol: "◎↔", name: String(localized: "All Over"), meaning: String(localized: "Profile applies all over the 3D surface of the part (added in Y14.5-2018).")),
        ModifierInfo(symbol: "A↔B", name: String(localized: "Between"), meaning: String(localized: "The tolerance applies only to the extent between points A and B.")),
        ModifierInfo(symbol: "A→B", name: String(localized: "From–To"), meaning: String(localized: "Like Between, but shows the direction the tolerance applies, from A to B (added in Y14.5-2018).")),
        ModifierInfo(symbol: "Ⓘ", name: String(localized: "Independency"), meaning: String(localized: "Rule #1 does not apply to that size — perfect form at MMC is not required. Form is uncontrolled unless a separate form tolerance is added.")),
        ModifierInfo(symbol: "△", name: String(localized: "Dynamic Profile"), meaning: String(localized: "A refining profile tolerance that controls form only, not size — the zone can grow or shrink with the feature (added in Y14.5-2018).")),
        ModifierInfo(symbol: "▷", name: String(localized: "Datum Translation"), meaning: String(localized: "Placed after a datum in the frame: the datum simulator may move (translate) to fully engage the datum feature instead of being fixed at its basic location.")),
        ModifierInfo(symbol: String(localized: "Ⓜ Ⓛ on datums"), name: String(localized: "MMB / LMB"), meaning: String(localized: "After a datum letter, Ⓜ means maximum material boundary (MMB) and Ⓛ least material boundary (LMB). With no modifier, the datum applies RMB (regardless of material boundary).")),
        ModifierInfo(symbol: "▭", name: String(localized: "Basic Dimension"), meaning: String(localized: "A boxed dimension is theoretically exact. Its tolerance comes from the feature control frame.")),
    ]
}
