//
//  CalloutRecognizer.swift
//  SPC
//
//  Reads a feature control frame from a photo, entirely on device:
//  1. Vision OCR finds the text (tolerances, datum letters, counts) grouped into rows.
//  2. On iOS 27 devices with Apple Intelligence, the on-device Foundation Model looks at the image
//     (with the OCR text as a hint) and fills in a structured reading, including the GD&T symbols
//     that OCR can't read and whether the frame is composite.
//  3. Otherwise a text-only parser fills in what it can and asks the user to pick the symbols.
//

import CoreGraphics
import Foundation
import FoundationModels
import UIKit
import Vision

nonisolated enum RecognitionSource: Sendable {
    case onDeviceModel, shapeMatched, textOnly

    var label: String {
        switch self {
        case .onDeviceModel: String(localized: "Read on device with Apple Intelligence and symbol shape matching")
        case .shapeMatched: String(localized: "Read on device: text recognition and symbol shape matching")
        case .textOnly: String(localized: "Read text only — symbols need checking")
        }
    }

    var systemImage: String {
        switch self {
        case .onDeviceModel: "apple.intelligence"
        case .shapeMatched: "viewfinder"
        case .textOnly: "text.viewfinder"
        }
    }
}

/// One line of OCR text. `box` is normalised with the origin at the bottom-left (Vision coordinates).
nonisolated struct OCRLine: Sendable {
    var text: String
    var box: CGRect

    var midY: Double { box.midY }
    var minX: Double { box.minX }
}

/// OCR output on the (straightened) image it was read from.
nonisolated struct OCRResult: Sendable {
    let image: CGImage
    let rows: [[OCRLine]]
    /// Tilt that was corrected before the final read, in radians.
    var skewAngle: Double = 0

    var rowText: [String] { rows.map { $0.map(\.text).joined(separator: " ") } }

    /// Each row's text box in pixels, top-left origin, for the frame geometry.
    var rowBoxes: [FrameGeometry.RowBox] {
        rows.enumerated().map { index, lines in
            let box = lines.map(\.box).reduce(CGRect.null) { $0.union($1) }
            let w = CGFloat(image.width), h = CGFloat(image.height)
            return FrameGeometry.RowBox(index: index,
                                        rect: CGRect(x: box.minX * w, y: (1 - box.maxY) * h, width: box.width * w, height: box.height * h))
        }
    }
}

enum CalloutRecognizer {
    // MARK: Availability

    /// True when the on-device model can look at images.
    static var canReadImages: Bool {
        if #available(iOS 27.0, *) {
            let model = SystemLanguageModel.default
            return model.isAvailable && model.capabilities.contains(.vision)
        }
        return false
    }

    // MARK: Image preparation

    /// Upright, at most 2048 px on the long side.
    static func prepare(_ image: UIImage) -> CGImage? {
        let maxSide: CGFloat = 2048
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.cgImage
    }

    // MARK: OCR

    /// Reads the text. If the photo is tilted, straightens it using the text baselines and reads again,
    /// so the frame's lines are horizontal for the geometry step.
    @concurrent
    static func readText(_ image: CGImage) async throws -> OCRResult {
        let first = OCRResult(image: image, rows: groupIntoRows(try await recognize(image)))
        // The frame's long lines give the tilt far more precisely than text boxes do.
        let angle = FrameGeometry.skewAngle(image, rows: first.rowBoxes)
        // Rising to the right means turn it clockwise, which is a negative angle in Core Graphics (y up).
        if abs(angle) > 0.003, let straight = rotate(image, by: -angle) {
            return OCRResult(image: straight, rows: groupIntoRows(try await recognize(straight)), skewAngle: angle)
        }
        return first
    }

    @concurrent
    private static func recognize(_ image: CGImage) async throws -> [OCRLine] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let observations = try await request.perform(on: image)
        return observations.compactMap { observation -> OCRLine? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return OCRLine(text: text, box: observation.boundingBox.cgRect)
        }
    }

    /// Rotates about the centre on a white background, keeping the size.
    nonisolated private static func rotate(_ image: CGImage, by radians: Double) -> CGImage? {
        let w = image.width, h = image.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        context.rotate(by: CGFloat(radians))
        context.translateBy(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }

    /// Clusters text by height so each frame row (and the size line above it) becomes one row, top first.
    nonisolated static func groupIntoRows(_ lines: [OCRLine]) -> [[OCRLine]] {
        let sorted = lines.sorted { $0.midY > $1.midY }
        var rows: [[OCRLine]] = []
        for line in sorted {
            if let last = rows.last?.last, abs(last.midY - line.midY) < 0.03 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.map { $0.sorted { $0.minX < $1.minX } }
    }

    nonisolated static func rowText(_ rows: [[OCRLine]]) -> [String] {
        rows.map { $0.map(\.text).joined(separator: " ") }
    }

    // MARK: On-device model

    @available(iOS 27.0, *)
    @concurrent
    static func interpret(_ image: CGImage, ocrRows: [String]) async throws -> Callout {
        let session = LanguageModelSession(instructions: Self.instructions)
        let hint = ocrRows.isEmpty
            ? "OCR found no text."
            : ocrRows.enumerated().map { "Line \($0.offset + 1): \($0.element)" }.joined(separator: "\n")
        let response = try await session.respond(generating: CalloutReading.self) {
            "Read the GD&T feature control frame in this photo of an engineering drawing."
            "Text found by OCR, top to bottom (numbers and letters are reliable; GD&T symbols are usually missing or misread):\n\(hint)"
            Attachment(image)
        }
        return response.content.callout
    }

    nonisolated static let instructions = """
        You read GD&T feature control frames (ASME Y14.5) from photos of engineering drawings and report exactly \
        what is printed. Never invent values. A frame is a row of boxed compartments: \
        [geometric symbol] [tolerance with modifiers] [datum A] [datum B] [datum C]. \
        Several rows may be stacked. If ONE tall symbol compartment spans all rows, it is composite (isComposite true). \
        If every row has its own symbol compartment, isComposite is false. \
        Symbols: straightness = one horizontal line; flatness = parallelogram; circularity = circle; \
        cylindricity = circle between two slanted parallel lines; profileOfLine = open arc; \
        profileOfSurface = arc closed by a straight base line (half circle); angularity = acute angle; \
        perpendicularity = upside-down T; parallelism = two slanted parallel lines; \
        position = circle with a cross through it; concentricity = two concentric circles; \
        symmetry = three horizontal lines, middle one longest; circularRunout = one slanted arrow; \
        totalRunout = two slanted arrows joined by a base line. \
        Modifiers in circles after the tolerance: M = MMC, L = LMC, F = free state, T = tangent plane, \
        P followed by a height = projected zone, U followed by a value = unequally disposed. \
        A triangle after the tolerance = dynamic profile. Ø before the tolerance = diameter zone, SØ = spherical. \
        After a datum letter a circled M or L is a material boundary; an open triangle pointing right is translation. \
        Datums joined by a dash (A-B) form one common datum compartment. \
        Above the frame there may be a count like 4X and a size dimension.
        """
}

// MARK: - Generable reading

@Generable
nonisolated enum SymbolReading: String, CaseIterable {
    case straightness, flatness, circularity, cylindricity, profileOfLine, profileOfSurface
    case angularity, perpendicularity, parallelism, position, concentricity, symmetry
    case circularRunout, totalRunout, unknown

    var characteristic: GDTCharacteristic? {
        switch self {
        case .straightness: .straightness
        case .flatness: .flatness
        case .circularity: .circularity
        case .cylindricity: .cylindricity
        case .profileOfLine: .profileOfLine
        case .profileOfSurface: .profileOfSurface
        case .angularity: .angularity
        case .perpendicularity: .perpendicularity
        case .parallelism: .parallelism
        case .position: .position
        case .concentricity: .concentricity
        case .symmetry: .symmetry
        case .circularRunout: .circularRunout
        case .totalRunout: .totalRunout
        case .unknown: nil
        }
    }
}

@Generable
nonisolated enum MaterialReading: String {
    case none, mmc, lmc

    var modifier: MaterialModifier {
        switch self {
        case .none: .rfs
        case .mmc: .mmc
        case .lmc: .lmc
        }
    }
}

@Generable
nonisolated struct DatumReading {
    @Guide(description: "Datum letter(s) exactly as printed, e.g. A, or A-B for a common datum")
    var letters: String
    @Guide(description: "Circled M or L after the datum letter, otherwise none")
    var material: MaterialReading
    @Guide(description: "True if an open right-pointing triangle (translation modifier) follows the letter")
    var translation: Bool
}

@Generable
nonisolated struct SegmentReading {
    @Guide(description: "The geometric characteristic symbol for this row. In a composite frame repeat the shared symbol.")
    var symbol: SymbolReading
    @Guide(description: "True if Ø precedes the tolerance")
    var diameter: Bool
    @Guide(description: "True if SØ precedes the tolerance")
    var spherical: Bool
    @Guide(description: "Tolerance value exactly as printed, digits only, e.g. 0.25")
    var tolerance: String
    @Guide(description: "Circled M or L directly after the tolerance, otherwise none")
    var material: MaterialReading
    var freeState: Bool
    var tangentPlane: Bool
    @Guide(description: "True if ST appears in the tolerance compartment")
    var statistical: Bool
    @Guide(description: "True if a small triangle follows the tolerance (dynamic profile)")
    var dynamicProfile: Bool
    @Guide(description: "Height after a circled P, digits only, empty if none")
    var projectedHeight: String
    @Guide(description: "Value after a circled U, digits only, empty if none")
    var unequalValue: String
    @Guide(description: "Datum compartments left to right; empty if the row has no datums", .maximumCount(3))
    var datums: [DatumReading]
}

@Generable
nonisolated struct CalloutReading {
    @Guide(description: "The number before X above the frame, e.g. 4 for 4X; 1 if there is none")
    var featureCount: Int
    @Guide(description: "The size dimension above the frame without the count, e.g. Ø6.2-6.4; empty if none")
    var sizeDimension: String
    @Guide(description: "True if one tall symbol compartment spans all rows")
    var isComposite: Bool
    @Guide(description: "Frame rows from top to bottom", .minimumCount(1), .maximumCount(4))
    var rows: [SegmentReading]

    var callout: Callout {
        var notes: [String] = []
        let segments = rows.enumerated().map { index, row -> CalloutSegment in
            if row.symbol.characteristic == nil {
                notes.append(CalloutRecognizer.unidentifiedSymbolNote(row: index + 1))
            }
            let tolerance = Double(row.tolerance.filter { "0123456789.".contains($0) }) ?? 0
            if tolerance == 0 { notes.append(String(localized: "Couldn’t read the tolerance in row \(index + 1).", comment: "The variable is a frame row number")) }
            return CalloutSegment(
                characteristic: row.symbol.characteristic ?? .position,
                tolerance: tolerance,
                hasDiameter: row.diameter && !row.spherical,
                isSpherical: row.spherical,
                material: row.material.modifier,
                freeState: row.freeState,
                tangentPlane: row.tangentPlane,
                statistical: row.statistical,
                dynamicProfile: row.dynamicProfile,
                projectedHeight: Double(row.projectedHeight),
                unequalValue: Double(row.unequalValue),
                datums: row.datums.map {
                    CalloutDatum(label: $0.letters.uppercased().trimmingCharacters(in: .whitespaces),
                                 modifier: $0.material.modifier, translation: $0.translation,
                                 kind: $0.material == .none ? .plane : .axis)
                }
            )
        }
        var callout = Callout(featureCount: max(1, featureCount), sizeText: sizeDimension,
                              isComposite: isComposite && segments.count > 1, segments: segments, readingNotes: notes)
        // Composite rows share one symbol.
        if callout.isComposite, let first = callout.segments.first?.characteristic {
            for index in callout.segments.indices { callout.segments[index].characteristic = first }
        }
        return callout
    }
}

// MARK: - Text-only fallback

extension CalloutRecognizer {
    /// Builds a best guess from OCR text alone. Symbols can't be read this way, so every row is
    /// flagged for the user to confirm.
    /// When `frame` found boxed rows, only those are frame rows and the text just above them is the
    /// count/size. Otherwise every row with a number is treated as a frame row.
    nonisolated static func parse(rows: [String], frame: FrameAnalysis? = nil) -> Callout? {
        var featureCount = 1
        var sizeText = ""
        var segments: [CalloutSegment] = []
        let frameRows = frame?.frameRows ?? []

        for (index, raw) in rows.enumerated() {
            let text = normalize(raw)
            let isFrameRow = frameRows.isEmpty || frameRows.contains(index)
            if let count = text.firstMatch(of: /(\d+)\s*[Xx×](?:\s|$)/), let value = Int(count.1), !frameRows.contains(index) {
                featureCount = value
                sizeText = String(text[count.range.upperBound...]).trimmingCharacters(in: .whitespaces)
                continue
            }
            if !isFrameRow {
                // Text right above the frame with a number in it is the size dimension.
                if let first = frameRows.first, index < first, text.contains(where: \.isNumber) { sizeText = text.trimmingCharacters(in: .whitespaces) }
                continue
            }
            guard let segment = segment(from: text) else { continue }
            segments.append(segment)
        }
        guard !segments.isEmpty else { return nil }

        var callout = Callout(featureCount: featureCount, sizeText: sizeText, segments: segments)
        if let frame, frame.frameRows.count == segments.count {
            apply(frame, to: &callout)
        } else {
            callout.readingNotes = [textOnlyNote(rowCount: segments.count)]
            if segments.count > 1 { callout.readingNotes.append(String(localized: "Check whether the frame is composite (one shared symbol) or separate frames.")) }
        }
        return callout
    }

    /// Note shown when a row's symbol couldn't be identified. Built in one place so `apply` can remove it again.
    nonisolated static func unidentifiedSymbolNote(row: Int) -> String {
        String(localized: "Couldn’t identify the symbol in row \(row) — set it in Edit.", comment: "The variable is a frame row number")
    }

    /// Note shown when only text could be read. Built in one place so `apply` can remove it again.
    nonisolated static func textOnlyNote(rowCount: Int) -> String {
        rowCount > 1
            ? String(localized: "Text only: the geometric symbols couldn’t be read — check each row in Edit.")
            : String(localized: "Text only: the geometric symbol couldn’t be read — check each row in Edit.")
    }

    /// Puts the shape-matched symbols and the composite layout onto a reading.
    /// Shape matching wins over the language model for symbols: it's built for exactly this.
    nonisolated static func apply(_ frame: FrameAnalysis, to callout: inout Callout) {
        guard !frame.cells.isEmpty, frame.frameRows.count == callout.segments.count else { return }
        callout.isComposite = frame.isComposite && callout.segments.count > 1
        // The symbol notes are superseded by shape matching. Compare whole notes, since they're localized.
        let superseded = Set(callout.segments.indices.map { unidentifiedSymbolNote(row: $0 + 1) }
                             + [textOnlyNote(rowCount: 1), textOnlyNote(rowCount: 2)])
        callout.readingNotes.removeAll { superseded.contains($0) }
        for (position, row) in frame.frameRows.enumerated() {
            guard let cell = frame.cell(forRow: row), let characteristic = cell.characteristic else {
                callout.readingNotes.append(String(localized: "Couldn’t find the symbol box in row \(position + 1) — set the symbol in Edit.", comment: "The variable is a frame row number"))
                continue
            }
            callout.segments[position].characteristic = characteristic
            if cell.confidence < 0.12, let runnerUp = cell.runnerUp {
                callout.readingNotes.append(String(localized: "Row \(position + 1) symbol looks like \(characteristic.name), but could be \(runnerUp.name) — check it.",
                                                   comment: "First variable: frame row number. Second and third: GD&T characteristic names"))
            }
        }
    }

    nonisolated private static func normalize(_ text: String) -> String {
        let replacements: [(String, String)] = [
            ("⌀", "Ø"), ("ø", "Ø"), ("Φ", "Ø"), ("φ", "Ø"), ("(M)", " Ⓜ "), ("(L)", " Ⓛ "),
            ("(F)", " Ⓕ "), ("(T)", " Ⓣ "), ("(P)", " Ⓟ "), ("(U)", " Ⓤ "), (",", "."), ("|", " "),
        ]
        var t = text
        for (from, to) in replacements {
            t = t.replacing(from, with: to)
        }
        // Numbers never start "0" + digit, so "06.2" is a misread "Ø6.2".
        t = t.replacing(/(^|[\s(])0(\d)/) { match in "\(match.1)Ø\(match.2)" }
        return t
    }

    nonisolated private static func segment(from text: String) -> CalloutSegment? {
        // Prefer a decimal: a misread symbol (⊥ → "1") must not become the tolerance.
        guard let match = text.firstMatch(of: /(SØ|Ø)?\s*(\d*\.\d+)/) ?? text.firstMatch(of: /(SØ|Ø)?\s*(\d+)/),
              let tolerance = Double(match.2) else { return nil }
        var segment = CalloutSegment(characteristic: .position, tolerance: tolerance)
        segment.isSpherical = match.1 == "SØ"
        segment.hasDiameter = match.1 == "Ø"

        let rest = String(text[match.range.upperBound...])
        var tokens = rest.split(whereSeparator: \.isWhitespace).map(String.init)
        // A bare M or L straight after the tolerance is the material modifier, not a datum.
        // OCR sometimes glues it to the first datum ("MA") or to the number ("0.2M").
        if let first = tokens.first {
            switch first {
            case "Ⓜ", "M": segment.material = .mmc; tokens.removeFirst()
            case "Ⓛ", "L": segment.material = .lmc; tokens.removeFirst()
            default:
                if first.wholeMatch(of: /[ML][A-K][A-Z]?/) != nil {
                    segment.material = first.hasPrefix("M") ? .mmc : .lmc
                    tokens[0] = String(first.dropFirst())
                }
            }
        }
        // Datum letters run together by OCR ("ABC") become separate datums.
        tokens = tokens.flatMap { token -> [String] in
            guard token != "ST", token.wholeMatch(of: /[A-Z]{2,3}/) != nil else { return [token] }
            return token.map { String($0) }
        }
        var datums: [CalloutDatum] = []
        for token in tokens {
            switch token {
            case "Ⓕ": segment.freeState = true
            case "Ⓣ": segment.tangentPlane = true
            case "ST": segment.statistical = true
            case "Ⓜ": if !datums.isEmpty { datums[datums.count - 1].modifier = .mmc; datums[datums.count - 1].kind = .axis }
            case "Ⓛ": if !datums.isEmpty { datums[datums.count - 1].modifier = .lmc; datums[datums.count - 1].kind = .axis }
            default:
                if token.wholeMatch(of: /[A-Z](-[A-Z])?/) != nil, datums.count < 3 {
                    datums.append(CalloutDatum(label: token))
                }
            }
        }
        segment.datums = datums
        return segment
    }
}
