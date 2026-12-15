//
//  SymbolReader.swift
//  SPC
//
//  Finds the symbol compartment of each feature control frame row in a photo and identifies
//  the geometric characteristic symbol by shape matching — no machine learning, so it works on
//  every device and doesn't confuse thin line symbols like ⊥, ∥ and ∠.
//
//  1. Ink mask with an adaptive threshold (copes with uneven lighting).
//  2. For each OCR text row: find the row's top and bottom border lines, follow them left to the
//     frame's left edge, then find the vertical line that closes the symbol compartment.
//  3. Measure the compartment's height: if it spans several rows the frame is composite.
//  4. Crop the symbol, normalise it and compare it with the app's own symbol drawings using a
//     symmetric chamfer distance.
//

import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Results

/// A symbol compartment found in the photo.
nonisolated struct SymbolCell: Sendable {
    /// Crop of the compartment, for showing the user what was read.
    let crop: CGImage?
    let characteristic: GDTCharacteristic?
    /// 0…1, how clearly the best match beat the runner-up.
    let confidence: Double
    let runnerUp: GDTCharacteristic?
    /// Indices into the OCR rows that this compartment belongs to (several when composite).
    let rowIndices: [Int]
    /// The normalised symbol that was matched.
    var glyph: Glyph? = nil

    var isComposite: Bool { rowIndices.count > 1 }
}

nonisolated struct FrameAnalysis: Sendable {
    /// OCR row indices that are boxed frame rows, top to bottom.
    let frameRows: [Int]
    let cells: [SymbolCell]
    /// What the geometry step found or why it gave up, for diagnostics.
    var log: [String] = []

    var isComposite: Bool { cells.contains { $0.isComposite } }

    /// The compartment covering a frame row.
    func cell(forRow row: Int) -> SymbolCell? { cells.first { $0.rowIndices.contains(row) } }
}

// MARK: - Gray image & ink mask

nonisolated struct GrayImage: Sendable {
    let width: Int
    let height: Int
    var pixels: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 255, count: width * height)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: image.width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        pixels = buffer
    }
}

/// Dark-pixel mask, row-major, origin top-left.
nonisolated struct InkMask: Sendable {
    let width: Int
    let height: Int
    var bits: [Bool]

    init(width: Int, height: Int, bits: [Bool]) {
        self.width = width
        self.height = height
        self.bits = bits
    }

    /// Bradley adaptive threshold: a pixel is ink when it is clearly darker than its neighbourhood.
    init(_ gray: GrayImage, region: CGRect? = nil) {
        let full = CGRect(x: 0, y: 0, width: gray.width, height: gray.height)
        let r = (region ?? full).intersection(full).integral
        let x0 = Int(r.minX), y0 = Int(r.minY)
        width = max(1, Int(r.width))
        height = max(1, Int(r.height))

        // Integral image of the region.
        let w1 = width + 1
        var integral = [Int](repeating: 0, count: w1 * (height + 1))
        for y in 0 ..< height {
            var rowSum = 0
            let src = (y + y0) * gray.width + x0
            for x in 0 ..< width {
                rowSum += Int(gray.pixels[src + x])
                integral[(y + 1) * w1 + x + 1] = integral[y * w1 + x + 1] + rowSum
            }
        }
        let s = max(6, min(width, height) / 16)
        var bits = [Bool](repeating: false, count: width * height)
        for y in 0 ..< height {
            let ya = max(0, y - s), yb = min(height - 1, y + s)
            for x in 0 ..< width {
                let xa = max(0, x - s), xb = min(width - 1, x + s)
                let count = (xb - xa + 1) * (yb - ya + 1)
                let sum = integral[(yb + 1) * w1 + xb + 1] - integral[ya * w1 + xb + 1]
                        - integral[(yb + 1) * w1 + xa] + integral[ya * w1 + xa]
                let p = Int(gray.pixels[(y + y0) * gray.width + x + x0])
                // Dark relative to the neighbourhood and not just paper texture.
                bits[y * width + x] = p * count * 100 < sum * 80 && p < 200
            }
        }
        self.bits = bits
    }

    @inline(__always) func ink(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height && bits[y * width + x]
    }

    /// Fraction of x0…x1 that is ink on row y (OR over y-1…y+1, which tolerates slight tilt).
    func rowCoverage(_ y: Int, _ x0: Int, _ x1: Int) -> Double {
        guard x1 > x0 else { return 0 }
        var hits = 0
        for x in x0 ... x1 where ink(x, y) || ink(x, y - 1) || ink(x, y + 1) { hits += 1 }
        return Double(hits) / Double(x1 - x0 + 1)
    }

    /// Fraction of y0…y1 that is ink in column x (OR over x-1…x+1).
    func columnCoverage(_ x: Int, _ y0: Int, _ y1: Int) -> Double {
        guard y1 > y0 else { return 0 }
        var hits = 0
        for y in y0 ... y1 where ink(x, y) || ink(x - 1, y) || ink(x + 1, y) { hits += 1 }
        return Double(hits) / Double(y1 - y0 + 1)
    }
}

// MARK: - Frame geometry

/// A symbol compartment in ink-mask pixels. `top`/`bottom` are the compartment; `rowTop`/`rowBottom` the text row's borders.
nonisolated struct FrameCompartment: Sendable {
    var x0: Int, x1: Int, top: Int, bottom: Int
    var rowTop: Int, rowBottom: Int
    var thickness: Int
}

enum FrameGeometry {
    /// A text row's box in pixels (top-left origin).
    struct RowBox: Sendable {
        let index: Int
        let rect: CGRect
    }

    typealias Compartment = FrameCompartment

    @concurrent
    nonisolated static func analyze(_ image: CGImage, rows: [RowBox], templates: [SymbolTemplate]) async -> FrameAnalysis {
        guard let gray = GrayImage(image), !rows.isEmpty else {
            return FrameAnalysis(frameRows: [], cells: [], log: ["No text rows or gray conversion failed"])
        }
        var log: [String] = []

        // Only threshold the area around the text, padded generously for the symbol cell.
        let union = rows.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        let pad = (rows.map(\.rect.height).max() ?? 20) * 6
        let region = union.insetBy(dx: -pad, dy: -pad)
            .intersection(CGRect(x: 0, y: 0, width: gray.width, height: gray.height)).integral
        let mask = InkMask(gray, region: region)
        let offset = CGPoint(x: region.minX, y: region.minY)
        let inkShare = Double(mask.bits.reduce(0) { $0 + ($1 ? 1 : 0) }) / Double(max(1, mask.bits.count))
        log.append("image \(image.width)x\(image.height) region \(region) ink \(String(format: "%.3f", inkShare))")

        var found: [(row: Int, cell: Compartment)] = []
        for row in rows {
            let local = row.rect.offsetBy(dx: -offset.x, dy: -offset.y)
            var note = ""
            if let cell = compartment(in: mask, text: local, note: &note) {
                found.append((row.index, cell))
                log.append("row \(row.index) \(row.rect.integral): cell x\(cell.x0)-\(cell.x1) y\(cell.top)-\(cell.bottom) row y\(cell.rowTop)-\(cell.rowBottom) t\(cell.thickness)")
            } else {
                log.append("row \(row.index) \(row.rect.integral): no cell — \(note)")
            }
        }
        guard !found.isEmpty else { return FrameAnalysis(frameRows: [], cells: [], log: log) }

        // Rows that sit inside another row's tall symbol compartment belong to a composite frame,
        // even if their own borders didn't close the compartment.
        var frameRows = Set(found.map(\.row))
        for row in rows where !frameRows.contains(row.index) {
            let midY = Int(row.rect.midY - offset.y)
            if found.contains(where: { midY > $0.cell.top && midY < $0.cell.bottom && $0.cell.bottom - $0.cell.top > Int(1.5 * Double($0.cell.rowBottom - $0.cell.rowTop)) }) {
                frameRows.insert(row.index)
            }
        }
        let orderedRows = rows.map(\.index).filter { frameRows.contains($0) }

        // Merge compartments that are the same box (composite rows find the same tall cell).
        var cells: [SymbolCell] = []
        var used = Set<Int>()
        for (row, cell) in found where !used.contains(row) {
            let members = orderedRows.filter { candidate in
                guard let box = rows.first(where: { $0.index == candidate }) else { return false }
                let midY = Int(box.rect.midY - offset.y)
                return midY > cell.top && midY < cell.bottom
            }
            used.formUnion(members)
            let glyph = SymbolClassifier.glyph(in: mask, cell: cell)
            let match = glyph.map { SymbolClassifier.classify($0, templates: templates) }
            if let match {
                let top = match.scores.prefix(4).map { "\($0.0.name) \(String(format: "%.2f", $0.1))" }.joined(separator: ", ")
                log.append("cell rows \(members) → \(top) (conf \(String(format: "%.2f", match.confidence)))")
            } else {
                log.append("cell rows \(members) → no glyph (empty after cleanup)")
            }
            let crop = image.cropping(to: CGRect(x: cell.x0 + Int(offset.x), y: cell.top + Int(offset.y),
                                                 width: cell.x1 - cell.x0, height: cell.bottom - cell.top))
            cells.append(SymbolCell(crop: crop, characteristic: match?.best, confidence: match?.confidence ?? 0,
                                    runnerUp: match?.runnerUp, rowIndices: members.isEmpty ? [row] : members, glyph: glyph))
        }
        return FrameAnalysis(frameRows: orderedRows, cells: cells, log: log)
    }

    /// Tilt of the frame in radians (positive = rising to the right), from the long frame lines.
    /// Tries small shears and keeps the one that makes the ink's row histogram sharpest.
    nonisolated static func skewAngle(_ image: CGImage, rows: [RowBox]) -> Double {
        guard let gray = GrayImage(image), !rows.isEmpty else { return 0 }
        let union = rows.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        let pad = (rows.map(\.rect.height).max() ?? 20) * 4
        let region = union.insetBy(dx: -pad, dy: -pad)
            .intersection(CGRect(x: 0, y: 0, width: gray.width, height: gray.height)).integral
        let mask = InkMask(gray, region: region)

        // Sample the ink so this stays fast on big photos.
        var points: [(Double, Double)] = []
        let stride = max(1, mask.width * mask.height / 250_000)
        var i = 0
        while i < mask.bits.count {
            if mask.bits[i] { points.append((Double(i % mask.width), Double(i / mask.width))) }
            i += stride
        }
        guard points.count > 50 else { return 0 }

        var best = (angle: 0.0, score: -1.0)
        for step in -30 ... 30 {
            let angle = Double(step) * 0.2 * .pi / 180
            let t = tan(angle)
            var bins = [Int](repeating: 0, count: mask.height + mask.width + 2)
            let shift = Double(mask.width)
            for (x, y) in points {
                // y is down: a line rising to the right has y falling as x grows.
                let index = Int(y + x * t + shift * abs(t) + 0.5)
                if index >= 0, index < bins.count { bins[index] += 1 }
            }
            let score = bins.reduce(0.0) { $0 + Double($1 * $1) }
            if score > best.score { best = (angle, score) }
        }
        return best.angle
    }

    /// Finds the symbol compartment to the left of a text row, or nil if the row isn't boxed.
    nonisolated private static func compartment(in mask: InkMask, text: CGRect, note: inout String) -> Compartment? {
        let h = max(4, Int(text.height))
        let cy = Int(text.midY)
        let tx0 = max(0, Int(text.minX)), tx1 = min(mask.width - 1, Int(text.maxX))
        guard tx1 - tx0 > 4 else { note = "text too narrow"; return nil }

        // Top and bottom borders: long horizontal lines above and below the text.
        func border(from y: Int, step: Int) -> Int? {
            var y = y
            for _ in 0 ..< 3 * h {
                y += step
                guard y > 0, y < mask.height - 1 else { return nil }
                if mask.rowCoverage(y, tx0, tx1) > 0.85 { return y }
            }
            return nil
        }
        guard let top = border(from: cy, step: -1), let bottom = border(from: cy, step: 1) else {
            // Report the best coverage seen so thresholds can be tuned.
            let best = (1 ... 3 * h).map { max(mask.rowCoverage(cy - $0, tx0, tx1), mask.rowCoverage(cy + $0, tx0, tx1)) }.max() ?? 0
            note = "no top/bottom border (best coverage \(String(format: "%.2f", best)))"
            return nil
        }
        let rowHeight = bottom - top
        guard rowHeight > h, rowHeight < 5 * h else { note = "row height \(rowHeight) vs text \(h)"; return nil }

        // Line thickness from the top border.
        var thickness = 1
        while thickness < h / 2, mask.rowCoverage(top - thickness, tx0, tx1) > 0.85 { thickness += 1 }

        // Follow a border left to where it ends: the frame's left edge.
        func leftEnd(alongY y: Int) -> Int {
            var x = tx0, gap = 0, lastInk = tx0
            while x > 0, gap <= 3 + thickness {
                x -= 1
                if mask.ink(x, y) || mask.ink(x, y - 1) || mask.ink(x, y + 1) || mask.ink(x, y - thickness) || mask.ink(x, y + thickness) {
                    lastInk = x
                    gap = 0
                } else {
                    gap += 1
                }
            }
            return lastInk
        }
        let x0 = min(leftEnd(alongY: top), leftEnd(alongY: bottom))

        // The vertical line closing the symbol compartment: the first full-height line right of the
        // left edge. Search up to the end of the text, because OCR often reads the symbol as a
        // character ("1" for ⊥, "L" for ∠) and starts the text box inside the symbol compartment.
        let y0 = top + thickness + 1, y1 = bottom - thickness - 1
        let searchEnd = tx1
        // A divider runs unbroken from the top border into the bottom border. Symbol strokes don't:
        // the stem of ⊥ stops at its base line, leaving a gap above the bottom border.
        func isDivider(_ x: Int) -> Bool {
            guard mask.columnCoverage(x, y0, y1) > 0.95 else { return false }
            var gap = 0
            for y in top ... bottom {
                if mask.ink(x, y) || mask.ink(x - 1, y) || mask.ink(x + 1, y) {
                    gap = 0
                } else {
                    gap += 1
                    if gap > max(2, thickness / 3) { return false }
                }
            }
            return true
        }
        var x = x0
        while x < searchEnd, mask.columnCoverage(x, y0, y1) > 0.95 { x += 1 }   // skip the left border itself
        var x1: Int?
        while x < searchEnd {
            if x - x0 > Int(0.6 * Double(rowHeight)), isDivider(x) {
                x1 = x
                break
            }
            x += 1
        }
        guard let x1, x1 - x0 < 3 * rowHeight else {
            let best = (x0 ..< max(x0 + 1, tx1)).map { mask.columnCoverage($0, y0, y1) }.max() ?? 0
            note = "no symbol divider (x0 \(x0), text \(tx0)-\(tx1), top \(top) bottom \(bottom), divider \(x1.map(String.init) ?? "none"), best column \(String(format: "%.2f", best)))"
            return nil
        }

        // Height of the compartment: composite frames have no divider inside the symbol cell.
        let cx0 = x0 + thickness + 1, cx1 = x1 - 1
        func compartmentEdge(step: Int) -> Int {
            var y = cy
            for _ in 0 ..< 6 * rowHeight {
                y += step
                guard y > 0, y < mask.height - 1 else { return y }
                if mask.rowCoverage(y, cx0, cx1) > 0.9 { return y }
            }
            return y
        }
        let cellTop = compartmentEdge(step: -1), cellBottom = compartmentEdge(step: 1)
        return Compartment(x0: x0, x1: x1, top: min(cellTop, top), bottom: max(cellBottom, bottom),
                           rowTop: top, rowBottom: bottom, thickness: thickness)
    }
}

// MARK: - Classification

/// A normalised symbol: an N×N binary image and its distance transform.
nonisolated struct SymbolTemplate: Sendable {
    let characteristic: GDTCharacteristic
    let glyph: Glyph
}

nonisolated struct Glyph: Sendable {
    static let size = 32
    static let orientationBins = 8
    let bits: [Bool]
    let distance: [Float]
    let inkCount: Int
    /// Share of edge strength in each stroke direction (0°…180°). Independent of stroke spacing and weight.
    let orientations: [Double]
    /// One-pixel centre lines and their distance transform. Strokes catch closely spaced lines (⫽);
    /// centre lines ignore line weight (a bold arrow head). Matching uses both.
    let skeleton: [Bool]
    let skeletonDistance: [Float]
    let skeletonCount: Int

    init?(bits: [Bool]) {
        let count = bits.reduce(0) { $0 + ($1 ? 1 : 0) }
        guard count >= 4 else { return nil }
        self.bits = bits
        inkCount = count
        orientations = Glyph.orientationHistogram(bits)
        distance = Glyph.distanceTransform(bits)
        let skeleton = Glyph.thin(bits)
        self.skeleton = skeleton
        skeletonDistance = Glyph.distanceTransform(skeleton)
        skeletonCount = max(1, skeleton.reduce(0) { $0 + ($1 ? 1 : 0) })
    }

    /// Two-pass 3-4 chamfer distance transform to the nearest ink, in grid cells.
    private static func distanceTransform(_ bits: [Bool]) -> [Float] {
        let n = size
        var d = bits.map { $0 ? Float(0) : Float(1e6) }
        for y in 0 ..< n {
            for x in 0 ..< n {
                var v = d[y * n + x]
                if x > 0 { v = min(v, d[y * n + x - 1] + 3) }
                if y > 0 { v = min(v, d[(y - 1) * n + x] + 3) }
                if x > 0, y > 0 { v = min(v, d[(y - 1) * n + x - 1] + 4) }
                if x < n - 1, y > 0 { v = min(v, d[(y - 1) * n + x + 1] + 4) }
                d[y * n + x] = v
            }
        }
        for y in stride(from: n - 1, through: 0, by: -1) {
            for x in stride(from: n - 1, through: 0, by: -1) {
                var v = d[y * n + x]
                if x < n - 1 { v = min(v, d[y * n + x + 1] + 3) }
                if y < n - 1 { v = min(v, d[(y + 1) * n + x] + 3) }
                if x < n - 1, y < n - 1 { v = min(v, d[(y + 1) * n + x + 1] + 4) }
                if x > 0, y < n - 1 { v = min(v, d[(y + 1) * n + x - 1] + 4) }
                d[y * n + x] = v
            }
        }
        return d.map { $0 / 3 }
    }

    /// Zhang–Suen thinning: peels strokes down to one-pixel centre lines, keeping their shape.
    private static func thin(_ input: [Bool]) -> [Bool] {
        let n = size
        var image = input
        func at(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < n && y < n && image[y * n + x] }
        var changed = true
        while changed {
            changed = false
            for pass in 0 ..< 2 {
                var remove: [Int] = []
                for y in 0 ..< n {
                    for x in 0 ..< n where image[y * n + x] {
                        // Neighbours P2…P9 clockwise from north.
                        let p = [at(x, y - 1), at(x + 1, y - 1), at(x + 1, y), at(x + 1, y + 1),
                                 at(x, y + 1), at(x - 1, y + 1), at(x - 1, y), at(x - 1, y - 1)]
                        let neighbours = p.reduce(0) { $0 + ($1 ? 1 : 0) }
                        guard neighbours >= 2, neighbours <= 6 else { continue }
                        var transitions = 0
                        for i in 0 ..< 8 where !p[i] && p[(i + 1) % 8] { transitions += 1 }
                        guard transitions == 1 else { continue }
                        let (p2, p4, p6, p8) = (p[0], p[2], p[4], p[6])
                        if pass == 0 {
                            guard !(p2 && p4 && p6), !(p4 && p6 && p8) else { continue }
                        } else {
                            guard !(p2 && p4 && p8), !(p2 && p6 && p8) else { continue }
                        }
                        remove.append(y * n + x)
                    }
                }
                for index in remove { image[index] = false }
                if !remove.isEmpty { changed = true }
            }
        }
        return image
    }

    /// Sobel gradients on the binary glyph, binned by direction (mod 180°) and weighted by strength.
    private static func orientationHistogram(_ bits: [Bool]) -> [Double] {
        let n = size
        func v(_ x: Int, _ y: Int) -> Double { x >= 0 && y >= 0 && x < n && y < n && bits[y * n + x] ? 1 : 0 }
        var histogram = [Double](repeating: 0, count: orientationBins)
        for y in 0 ..< n {
            for x in 0 ..< n {
                let gx = (v(x + 1, y - 1) + 2 * v(x + 1, y) + v(x + 1, y + 1)) - (v(x - 1, y - 1) + 2 * v(x - 1, y) + v(x - 1, y + 1))
                let gy = (v(x - 1, y + 1) + 2 * v(x, y + 1) + v(x + 1, y + 1)) - (v(x - 1, y - 1) + 2 * v(x, y - 1) + v(x + 1, y - 1))
                let magnitude = (gx * gx + gy * gy).squareRoot()
                guard magnitude > 0 else { continue }
                var angle = atan2(gy, gx)
                if angle < 0 { angle += .pi }
                // Soft-assign between the two nearest bins so small rotations don't jump bins.
                let position = angle / .pi * Double(orientationBins) - 0.5
                let lower = Int(position.rounded(.down))
                let fraction = position - Double(lower)
                histogram[(lower + orientationBins) % orientationBins] += magnitude * (1 - fraction)
                histogram[(lower + 1 + orientationBins) % orientationBins] += magnitude * fraction
            }
        }
        let total = histogram.reduce(0, +)
        return total > 0 ? histogram.map { $0 / total } : histogram
    }

    /// Normalises the ink inside `rect` of a mask: drops frame-line remnants and specks,
    /// fits the ink's bounding box into the N×N grid keeping its aspect ratio.
    init?(mask: InkMask, rect: (x0: Int, y0: Int, x1: Int, y1: Int)) {
        let w = rect.x1 - rect.x0, h = rect.y1 - rect.y0
        guard w > 4, h > 4 else { return nil }
        var local = [Bool](repeating: false, count: w * h)
        for y in 0 ..< h { for x in 0 ..< w { local[y * w + x] = mask.ink(rect.x0 + x, rect.y0 + y) } }

        // Connected components; drop those that hug the crop edge (frame lines) and tiny specks.
        var label = [Int](repeating: -1, count: w * h)
        var keep = [Bool](repeating: false, count: w * h)
        let minArea = max(3, w * h / 400)
        for start in 0 ..< w * h where local[start] && label[start] < 0 {
            var stack = [start], members: [Int] = []
            label[start] = start
            var minX = w, maxX = 0, minY = h, maxY = 0
            while let p = stack.popLast() {
                members.append(p)
                let px = p % w, py = p / w
                minX = min(minX, px); maxX = max(maxX, px); minY = min(minY, py); maxY = max(maxY, py)
                for (nx, ny) in [(px - 1, py), (px + 1, py), (px, py - 1), (px, py + 1)]
                where nx >= 0 && ny >= 0 && nx < w && ny < h && local[ny * w + nx] && label[ny * w + nx] < 0 {
                    label[ny * w + nx] = start
                    stack.append(ny * w + nx)
                }
            }
            // Frame-line remnants lie along the crop edge. A symbol may touch the edge and be wide
            // (a parallelogram filling its box), but most of its ink is inside.
            let touchesEdge = minX == 0 || minY == 0 || maxX == w - 1 || maxY == h - 1
            let strip = max(3, min(w, h) / 8)
            let inStrip = members.reduce(0) { count, p in
                let px = p % w, py = p / w
                return count + (px < strip || py < strip || px >= w - strip || py >= h - strip ? 1 : 0)
            }
            // A border remnant runs right across the crop, or lies wholly in the edge strip.
            let crossesWidth = minX == 0 && maxX == w - 1 && maxY - minY < h / 4
            let crossesHeight = minY == 0 && maxY == h - 1 && maxX - minX < w / 4
            let isEdgeLine = crossesWidth || crossesHeight || (touchesEdge && inStrip == members.count)
            if !isEdgeLine, members.count >= minArea {
                for m in members { keep[m] = true }
            }
        }
        self.init(fitting: keep, width: w, height: h)
    }

    /// Fits the ink bounding box of a binary image into the N×N grid.
    init?(fitting image: [Bool], width w: Int, height h: Int) {
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0 ..< h { for x in 0 ..< w where image[y * w + x] {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxY >= minY else { return nil }
        let n = Glyph.size, margin = 2
        let bw = Double(maxX - minX + 1), bh = Double(maxY - minY + 1)
        let scale = Double(n - 2 * margin) / max(bw, bh)
        let ox = (Double(n) - bw * scale) / 2, oy = (Double(n) - bh * scale) / 2
        var bits = [Bool](repeating: false, count: n * n)
        for cy in 0 ..< n {
            for cx in 0 ..< n {
                // Source block for this grid cell; any ink in it counts (keeps thin lines).
                let sx0 = (Double(cx) - ox) / scale + Double(minX), sx1 = (Double(cx + 1) - ox) / scale + Double(minX)
                let sy0 = (Double(cy) - oy) / scale + Double(minY), sy1 = (Double(cy + 1) - oy) / scale + Double(minY)
                let xa = max(minX, Int(sx0.rounded(.down))), xb = min(maxX, max(xa, Int(sx1.rounded(.up)) - 1))
                let ya = max(minY, Int(sy0.rounded(.down))), yb = min(maxY, max(ya, Int(sy1.rounded(.up)) - 1))
                guard sx1 > Double(minX), sy1 > Double(minY), sx0 <= Double(maxX) + 1, sy0 <= Double(maxY) + 1 else { continue }
                var hit = false
                var y = ya
                while !hit, y <= yb {
                    var x = xa
                    while !hit, x <= xb { hit = image[y * w + x]; x += 1 }
                    y += 1
                }
                bits[cy * n + cx] = hit
            }
        }
        self.init(bits: bits)
    }
}

enum SymbolClassifier {
    struct Match: Sendable {
        let best: GDTCharacteristic
        let runnerUp: GDTCharacteristic
        let confidence: Double
        let scores: [(GDTCharacteristic, Double)]
    }

    /// Extra drawing styles seen on real drawings: runout arrows with the full-size open "V" head
    /// that CAD fonts and Y14.5 figures use (the app's own symbol draws a smaller head).
    private static func variantPaths(side: CGFloat) -> [(GDTCharacteristic, CGPath)] {
        func arrow(_ path: CGMutablePath, from a: CGPoint, to b: CGPoint) {
            path.move(to: a); path.addLine(to: b)
            let angle = atan2(b.y - a.y, b.x - a.x), head = 0.34 * side
            for offset in [CGFloat.pi * 0.75, -CGFloat.pi * 0.75] {
                path.move(to: b)
                path.addLine(to: CGPoint(x: b.x + cos(angle + offset) * head, y: b.y + sin(angle + offset) * head))
            }
        }
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * side, y: y * side) }
        let circular = CGMutablePath()
        arrow(circular, from: p(0.12, 0.88), to: p(0.88, 0.12))
        let total = CGMutablePath()
        arrow(total, from: p(0.08, 0.88), to: p(0.5, 0.3))
        arrow(total, from: p(0.5, 0.88), to: p(0.92, 0.3))
        total.move(to: p(0.08, 0.88)); total.addLine(to: p(0.5, 0.88))
        // Parallelism with the two lines set close together, as many drawing fonts do.
        let parallel = CGMutablePath()
        parallel.move(to: p(0.30, 0.9)); parallel.addLine(to: p(0.56, 0.1))
        parallel.move(to: p(0.46, 0.9)); parallel.addLine(to: p(0.72, 0.1))
        return [(.circularRunout, circular), (.totalRunout, total), (.parallelism, parallel)]
    }

    /// Templates drawn from the app's own symbol paths, plus drawing-style variants.
    static let templates: [SymbolTemplate] = {
        let side = 128
        let own = GDTCharacteristic.allCases.map { characteristic in
            (characteristic, GDTSymbolShape(characteristic: characteristic)
                .path(in: CGRect(x: 0, y: 0, width: side, height: side)).cgPath)
        }
        return (own + variantPaths(side: CGFloat(side))).compactMap { characteristic, path in
            var buffer = [UInt8](repeating: 255, count: side * side)
            buffer.withUnsafeMutableBytes { raw in
                guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                              bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
                // Flip so path coordinates (y down) match the buffer rows.
                context.translateBy(x: 0, y: CGFloat(side))
                context.scaleBy(x: 1, y: -1)
                context.setStrokeColor(gray: 0, alpha: 1)
                context.setLineWidth(CGFloat(side) * 0.07)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.addPath(path)
                context.strokePath()
            }
            guard let glyph = Glyph(fitting: buffer.map { $0 < 128 }, width: side, height: side) else { return nil }
            return SymbolTemplate(characteristic: characteristic, glyph: glyph)
        }
    }()

    /// Glyph inside a found compartment, inset past its border lines.
    nonisolated static func glyph(in mask: InkMask, cell: FrameCompartment) -> Glyph? {
        // Sideways the symbol has room; vertically it can sit close to the borders (the ⊥ base line),
        // so only step past the border lines themselves.
        let dx = cell.thickness + 1 + (cell.x1 - cell.x0) / 20
        let dy = cell.thickness + 2
        return Glyph(mask: mask, rect: (cell.x0 + dx, cell.top + dy, cell.x1 - dx, cell.bottom - dy))
    }

    nonisolated static func classify(_ glyph: Glyph, templates: [SymbolTemplate]) -> Match {
        // Best score per characteristic (several templates can share one).
        var bestByCharacteristic: [GDTCharacteristic: Double] = [:]
        for template in templates {
            let score = distance(glyph, template.glyph)
            bestByCharacteristic[template.characteristic] = min(score, bestByCharacteristic[template.characteristic] ?? .infinity)
        }
        let scores = bestByCharacteristic.map { ($0.key, $0.value) }.sorted { $0.1 < $1.1 }
        let best = scores[0], second = scores[1]
        let confidence = second.1 > 0 ? min(1, max(0, (second.1 - best.1) / second.1)) : 0
        return Match(best: best.0, runnerUp: second.0, confidence: confidence, scores: scores)
    }

    /// How much the stroke-direction histogram counts against the shape distance.
    nonisolated static let orientationWeight = 6.0

    /// Shape distance (symmetric mean chamfer, in grid cells) plus stroke-direction difference.
    /// Chamfer catches layout (circle vs cross vs arrows); directions catch thin line symbols
    /// whose spacing varies between drawing fonts (⫽, ⊥, ∠).
    nonisolated static func distance(_ a: Glyph, _ b: Glyph) -> Double {
        var ab: Float = 0, ba: Float = 0, sab: Float = 0, sba: Float = 0
        for i in 0 ..< a.bits.count {
            if a.bits[i] { ab += b.distance[i] }
            if b.bits[i] { ba += a.distance[i] }
            if a.skeleton[i] { sab += b.skeletonDistance[i] }
            if b.skeleton[i] { sba += a.skeletonDistance[i] }
        }
        let strokes = Double(ab) / Double(a.inkCount) + Double(ba) / Double(b.inkCount)
        let centreLines = Double(sab) / Double(a.skeletonCount) + Double(sba) / Double(b.skeletonCount)
        let directions = zip(a.orientations, b.orientations).reduce(0) { $0 + abs($1.0 - $1.1) }
        return strokes + centreLines + orientationWeight * directions
    }
}
