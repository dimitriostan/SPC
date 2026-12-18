//
//  ExplanationAnimation.swift
//  SPC
//
//  Small looping animations shown beside each card of a frame explanation:
//  the symbol drawing in, the tolerance zone with the real feature inside it,
//  the part seating on its datums, bonus growing with size, and a dial indicator.
//

import SwiftUI

struct ExplanationAnimation: View {
    let visual: ExplanationVisual
    var size: CGFloat = 56

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if case .stacked(let layers, _) = visual {
                // Stacked frames: one wide scene with every zone, plus a key linking colours to rows.
                VStack(alignment: .leading, spacing: 8) {
                    canvas.frame(maxWidth: .infinity).frame(height: 120)
                    legend(layers)
                }
                .padding(10)
            } else {
                canvas.frame(width: size, height: size).padding(6)
            }
        }
        .background(Color.accentColor.opacity(0.08), in: .rect(cornerRadius: 14))
        .accessibilityHidden(true)
    }

    private var canvas: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            // With Reduce Motion a single, fully drawn frame is shown.
            let t = reduceMotion ? 3.0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, canvasSize in
                MiniDrawer(context: context, size: canvasSize, t: t).draw(visual)
            }
        }
    }

    /// One swatch per frame row: colour, symbol and tolerance, top row first.
    private func legend(_ layers: [StackLayer]) -> some View {
        // One line when it fits, otherwise one entry per line (long translations, 3–4 rows).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { legendItems(layers) }
            VStack(alignment: .leading, spacing: 6) { legendItems(layers) }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func legendItems(_ layers: [StackLayer]) -> some View {
            ForEach(Array(layers.enumerated()), id: \.offset) { index, layer in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(MiniDrawer.layerColor(index).opacity(0.35))
                        .strokeBorder(MiniDrawer.layerColor(index), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                        .frame(width: 18, height: 12)
                    GDTSymbolShape(characteristic: layer.characteristic)
                        .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 15)
                    Text(verbatim: (layer.cylindrical ? "Ø" : "") + layer.toleranceText)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
            }
            HStack(spacing: 5) {
                Capsule().fill(Color.accentColor).frame(width: 18, height: 3)
                Text("Actual feature", comment: "Legend entry in the combined zone animation for the real, measured feature")
                    .font(.caption)
            }
    }
}

/// Draws one frame of a mini animation. `t` is time in seconds.
private struct MiniDrawer {
    let context: GraphicsContext
    let size: CGSize
    let t: Double

    private var w: CGFloat { size.width }
    private var h: CGFloat { size.height }
    private var center: CGPoint { CGPoint(x: w / 2, y: h / 2) }

    private let zone = Color.green
    private let actual = Color.accentColor
    private let part = Color.gray.opacity(0.3)
    private let edge = Color.primary.opacity(0.6)

    func draw(_ visual: ExplanationVisual) {
        switch visual {
        case .symbol(let characteristic):
            symbol(characteristic)
        case .zone(let characteristic, let cylindrical):
            switch characteristic {
            case .circularRunout, .totalRunout: runout()
            case .circularity, .cylindricity: ringZone()
            case .position, .concentricity: cylinderZone()
            default: cylindrical ? cylinderZone() : bandZone()
            }
        case .datums(let count):
            datums(count)
        case .bonus(let isInternal):
            bonus(isInternal)
        case .inspection:
            inspection()
        case .stacked(let layers, let featureCount):
            if layers.first?.cylindrical == true {
                stackedCylinders(layers, featureCount: featureCount)
            } else {
                stackedBands(layers)
            }
        }
    }

    /// Colour of each frame row's zone, top row first.
    static func layerColor(_ index: Int) -> Color {
        [Color.green, .blue, .orange, .purple][index % 4]
    }

    // MARK: - Helpers

    /// 0…1 position within a repeating cycle of `period` seconds.
    private func phase(_ period: Double) -> Double {
        (t.truncatingRemainder(dividingBy: period) + period).truncatingRemainder(dividingBy: period) / period
    }

    private func ease(_ x: Double) -> CGFloat {
        let c = min(max(x, 0), 1)
        return CGFloat(c * c * (3 - 2 * c))
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        var p = Path(); p.move(to: a); p.addLine(to: b); return p
    }

    private func dashed(_ path: Path, _ color: Color) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
    }

    // MARK: - Summary

    /// The characteristic symbol drawing itself in every few seconds.
    private func symbol(_ characteristic: GDTCharacteristic) {
        let progress = ease(phase(4) / 0.35)
        let inset = w * 0.12
        let path = GDTSymbolShape(characteristic: characteristic)
            .path(in: CGRect(x: inset, y: inset, width: w - 2 * inset, height: h - 2 * inset))
            .trimmedPath(from: 0, to: progress)
        context.stroke(path, with: .color(actual), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    // MARK: - Tolerance zones

    /// Two parallel lines with the real, wavy surface moving between them.
    private func bandZone() {
        let top = h * 0.32, bottom = h * 0.68, left = w * 0.06, right = w * 0.94
        context.fill(Path(CGRect(x: left, y: top, width: right - left, height: bottom - top)), with: .color(zone.opacity(0.15)))
        dashed(line(CGPoint(x: left, y: top), CGPoint(x: right, y: top)), zone)
        dashed(line(CGPoint(x: left, y: bottom), CGPoint(x: right, y: bottom)), zone)

        var wave = Path()
        for i in 0 ... 40 {
            let u = CGFloat(i) / 40
            let x = left + (right - left) * u
            let y = h / 2 + (bottom - top) * 0.32 * sin(u * 11 + CGFloat(t) * 2.2) * sin(u * 3.3 + 0.6)
            i == 0 ? wave.move(to: CGPoint(x: x, y: y)) : wave.addLine(to: CGPoint(x: x, y: y))
        }
        context.stroke(wave, with: .color(actual), lineWidth: 2)
    }

    /// Top view of a cylindrical zone, with the actual axis wandering inside it.
    private func cylinderZone() {
        let r = w * 0.32
        context.stroke(line(CGPoint(x: center.x, y: h * 0.06), CGPoint(x: center.x, y: h * 0.94)), with: .color(edge.opacity(0.4)), lineWidth: 0.8)
        context.stroke(line(CGPoint(x: w * 0.06, y: center.y), CGPoint(x: w * 0.94, y: center.y)), with: .color(edge.opacity(0.4)), lineWidth: 0.8)
        context.fill(circle(center, r), with: .color(zone.opacity(0.15)))
        dashed(circle(center, r), zone)

        let axis = CGPoint(x: center.x + r * 0.6 * CGFloat(sin(t * 1.3)),
                           y: center.y + r * 0.5 * CGFloat(sin(t * 1.9 + 1)))
        context.fill(circle(axis, 3.5), with: .color(actual))
    }

    /// Two concentric circles with a lobed, slowly turning profile between them.
    private func ringZone() {
        let inner = w * 0.22, outer = w * 0.4
        var ring = circle(center, outer)
        ring.addPath(circle(center, inner))
        context.fill(ring, with: .color(zone.opacity(0.15)), style: FillStyle(eoFill: true))
        dashed(circle(center, outer), zone)
        dashed(circle(center, inner), zone)

        var profile = Path()
        for i in 0 ... 72 {
            let a = CGFloat(i) / 72 * 2 * .pi
            let r = (inner + outer) / 2 + (outer - inner) * 0.35 * sin(3 * a + CGFloat(t) * 1.5)
            let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            i == 0 ? profile.move(to: p) : profile.addLine(to: p)
        }
        profile.closeSubpath()
        context.stroke(profile, with: .color(actual), lineWidth: 2)
    }

    /// An eccentric part spinning under an indicator plunger that rides up and down.
    private func runout() {
        let r = w * 0.27, e = w * 0.05, angle = CGFloat(t) * 2
        let c = CGPoint(x: center.x + e * cos(angle), y: center.y + h * 0.1 + e * sin(angle))
        context.fill(circle(c, r), with: .color(part))
        context.stroke(circle(c, r), with: .color(edge), lineWidth: 1.5)
        context.stroke(line(c, CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))), with: .color(actual), lineWidth: 2)
        context.fill(circle(CGPoint(x: center.x, y: center.y + h * 0.1), 2), with: .color(edge))

        let contact = CGPoint(x: center.x, y: c.y - r)
        context.stroke(line(CGPoint(x: center.x, y: 0), contact), with: .color(.primary), lineWidth: 2)
        context.fill(circle(contact, 3), with: .color(.orange))
    }

    // MARK: - Datums

    /// A block set down on the primary datum, then pushed against the secondary.
    private func datums(_ count: Int) {
        let floor = h * 0.86, wall = w * 0.14, side = w * 0.38
        context.stroke(line(CGPoint(x: w * 0.04, y: floor), CGPoint(x: w * 0.96, y: floor)), with: .color(edge), lineWidth: 2)
        if count >= 2 {
            context.stroke(line(CGPoint(x: wall, y: h * 0.08), CGPoint(x: wall, y: floor)), with: .color(edge), lineWidth: 2)
        }

        let p = phase(4.5) * 4.5
        let drop = ease(p / 1.2)
        let slide = count >= 2 ? ease((p - 1.5) / 1.0) : 0
        let startX = w * 0.5, endX = wall
        let x = startX + (endX - startX) * slide
        let y = h * 0.04 + (floor - side - h * 0.04) * drop
        let block = Path(roundedRect: CGRect(x: x, y: y, width: side, height: side), cornerRadius: 3)
        context.fill(block, with: .color(actual.opacity(0.35)))
        context.stroke(block, with: .color(actual), lineWidth: 1.5)

        // Contact points light up once the block is seated: 3 on the primary, 2 on the secondary.
        if drop >= 1 {
            for i in 0 ..< 3 {
                let cx = x + side * (0.18 + 0.32 * CGFloat(i))
                context.fill(circle(CGPoint(x: cx, y: floor), 2.5), with: .color(zone))
            }
        }
        if count >= 2, slide >= 1 {
            for i in 0 ..< 2 {
                let cy = y + side * (0.3 + 0.4 * CGFloat(i))
                context.fill(circle(CGPoint(x: wall, y: cy), 2.5), with: .color(zone))
            }
        }
        if count >= 3, slide >= 1, p > 3 {
            // Tertiary: a stop appearing behind the block.
            context.fill(circle(CGPoint(x: x + side + 4, y: y + side / 2), 2.5), with: .color(zone))
        }
    }

    // MARK: - Bonus

    /// The feature's size moving from MMC to LMC while the position zone grows by the bonus.
    private func bonus(_ isInternal: Bool) {
        let s = ease((1 - cos(t * 1.6)) / 2)
        let small = w * 0.3, large = w * 0.42
        let featureR = isInternal ? small + (large - small) * s : large - (large - small) * s
        if isInternal {
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6), with: .color(part))
            // Cut the hole out of the plate so the card shows through.
            var cutter = context
            cutter.blendMode = .clear
            cutter.fill(circle(center, featureR), with: .color(.black))
            context.stroke(circle(center, featureR), with: .color(edge), lineWidth: 1.5)
        } else {
            context.fill(circle(center, featureR), with: .color(part))
            context.stroke(circle(center, featureR), with: .color(edge), lineWidth: 1.5)
        }
        let zoneR = w * 0.05 + w * 0.12 * s
        context.fill(circle(center, zoneR), with: .color(zone.opacity(0.3)))
        dashed(circle(center, zoneR), zone)
        context.fill(circle(center, 2), with: .color(actual))
    }

    // MARK: - Inspection

    /// A dial indicator whose needle swings as the part turns under it.
    private func inspection() {
        let dial = CGPoint(x: w * 0.64, y: h * 0.3), dialR = w * 0.24
        let partC = CGPoint(x: w * 0.36, y: h * 0.74), partR = w * 0.2
        let swing = CGFloat(sin(t * 2.4))

        // Part turning, with a mark showing the rotation.
        context.fill(circle(partC, partR), with: .color(part))
        context.stroke(circle(partC, partR), with: .color(edge), lineWidth: 1.5)
        let a = CGFloat(t) * 2
        context.stroke(line(partC, CGPoint(x: partC.x + partR * cos(a), y: partC.y + partR * sin(a))), with: .color(actual), lineWidth: 1.5)

        // Plunger from the dial down to the part.
        let tip = CGPoint(x: partC.x + partR * 0.5, y: partC.y - partR * 0.87 - swing * 1.5)
        context.stroke(line(CGPoint(x: dial.x - dialR * 0.5, y: dial.y + dialR * 0.85), tip), with: .color(.primary), lineWidth: 1.5)

        // Dial face and needle.
        context.fill(circle(dial, dialR), with: .color(Color(uiColor: .systemBackground)))
        context.stroke(circle(dial, dialR), with: .color(edge), lineWidth: 1.5)
        for k in 0 ..< 8 {
            let ta = CGFloat(k) / 8 * 2 * .pi
            context.stroke(line(CGPoint(x: dial.x + dialR * 0.75 * cos(ta), y: dial.y + dialR * 0.75 * sin(ta)),
                                CGPoint(x: dial.x + dialR * 0.92 * cos(ta), y: dial.y + dialR * 0.92 * sin(ta))),
                           with: .color(edge), lineWidth: 0.8)
        }
        let needle = -CGFloat.pi / 2 + swing * 0.9
        context.stroke(line(dial, CGPoint(x: dial.x + dialR * 0.8 * cos(needle), y: dial.y + dialR * 0.8 * sin(needle))),
                       with: .color(.red), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        context.fill(circle(dial, 2), with: .color(.primary))
    }

    // MARK: - Stacked frames

    /// Size of each row's zone: the top row fills the space, lower rows shrink with their
    /// tolerance but always stay visibly smaller than the zone they sit in.
    private func nestedSizes(_ layers: [StackLayer], first: CGFloat) -> [CGFloat] {
        guard let top = layers.first, top.tolerance > 0 else { return layers.indices.map { first * pow(0.6, CGFloat($0)) } }
        var sizes: [CGFloat] = []
        for layer in layers {
            let scaled = first * CGFloat(layer.tolerance / top.tolerance)
            let limit = sizes.last.map { $0 * 0.8 } ?? first
            sizes.append(max(first * 0.18, min(scaled, limit)))
        }
        return sizes
    }

    /// Side view: a wide band locked to the datum, narrower bands floating (and, for form, tilting)
    /// inside it, and the real surface that has to stay inside all of them at once.
    private func stackedBands(_ layers: [StackLayer]) {
        let left = w * 0.04, right = w * 0.96, datumY = h * 0.94, midY = h * 0.45
        let halves = nestedSizes(layers, first: h * 0.36)

        // Datum surface the top row is measured from.
        context.stroke(line(CGPoint(x: left, y: datumY), CGPoint(x: right, y: datumY)), with: .color(edge), lineWidth: 2)
        var hatch = Path()
        for x in stride(from: left, through: right, by: 8) {
            hatch.move(to: CGPoint(x: x, y: datumY)); hatch.addLine(to: CGPoint(x: x - 5, y: datumY + 5))
        }
        context.stroke(hatch, with: .color(edge.opacity(0.5)), lineWidth: 0.8)

        // Each band is described by the offset of its centre line at the left and right ends.
        var bands: [(leftOffset: CGFloat, rightOffset: CGFloat, half: CGFloat)] = []
        for (i, layer) in layers.enumerated() {
            guard let parent = bands.last else {
                bands.append((0, 0, halves[i])); continue
            }
            let room = parent.half - halves[i]
            var shift: CGFloat = 0, tilt: CGFloat = 0
            if layer.floats {
                shift = room * (layer.canTilt ? 0.5 : 0.8) * CGFloat(sin(t * 1.1 + Double(i) * 1.7))
            }
            if layer.canTilt {
                tilt = room * 0.35 * CGFloat(sin(t * 0.8 + Double(i)))
            }
            bands.append((parent.leftOffset + shift + tilt, parent.rightOffset + shift - tilt, halves[i]))
        }

        for (i, band) in bands.enumerated() {
            let color = Self.layerColor(i)
            let topLeft = CGPoint(x: left, y: midY + band.leftOffset - band.half)
            let topRight = CGPoint(x: right, y: midY + band.rightOffset - band.half)
            let bottomLeft = CGPoint(x: left, y: midY + band.leftOffset + band.half)
            let bottomRight = CGPoint(x: right, y: midY + band.rightOffset + band.half)
            var area = Path()
            area.addLines([topLeft, topRight, bottomRight, bottomLeft]); area.closeSubpath()
            context.fill(area, with: .color(color.opacity(0.13)))
            context.stroke(line(topLeft, topRight), with: .color(color), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            context.stroke(line(bottomLeft, bottomRight), with: .color(color), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        }

        // The actual surface follows the innermost band, so it satisfies every row.
        guard let inner = bands.last else { return }
        var wave = Path()
        for i in 0 ... 80 {
            let u = CGFloat(i) / 80
            let centre = midY + inner.leftOffset + (inner.rightOffset - inner.leftOffset) * u
            let y = centre + inner.half * 0.6 * sin(u * 13 + CGFloat(t) * 1.8) * sin(u * 3.1 + 0.5)
            let p = CGPoint(x: left + (right - left) * u, y: y)
            i == 0 ? wave.move(to: p) : wave.addLine(to: p)
        }
        context.stroke(wave, with: .color(actual), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }

    /// Top view of a pattern: big zones fixed at true position, smaller zones floating inside them
    /// (the whole pattern moving together), and each feature's axis inside both.
    private func stackedCylinders(_ layers: [StackLayer], featureCount: Int) {
        let count = min(max(featureCount, 1), 4)
        let pitch = w / CGFloat(count)
        let radii = nestedSizes(layers, first: min(h * 0.44, pitch * 0.42))

        // Offset of each row's zones from true position, shared by every feature in the pattern.
        var offsets: [CGPoint] = []
        for (i, layer) in layers.enumerated() {
            guard let parent = offsets.last else { offsets.append(.zero); continue }
            let room = (radii[i - 1] - radii[i]) * 0.65
            let move = layer.floats
                ? CGPoint(x: room * CGFloat(sin(t * 0.9 + Double(i))), y: room * CGFloat(cos(t * 1.3 + Double(i) * 2)))
                : .zero
            offsets.append(CGPoint(x: parent.x + move.x, y: parent.y + move.y))
        }

        for k in 0 ..< count {
            let truePosition = CGPoint(x: pitch * (CGFloat(k) + 0.5), y: h / 2)
            let cross = radii[0] * 1.2
            context.stroke(line(CGPoint(x: truePosition.x - cross, y: truePosition.y), CGPoint(x: truePosition.x + cross, y: truePosition.y)),
                           with: .color(edge.opacity(0.4)), lineWidth: 0.8)
            context.stroke(line(CGPoint(x: truePosition.x, y: truePosition.y - cross), CGPoint(x: truePosition.x, y: truePosition.y + cross)),
                           with: .color(edge.opacity(0.4)), lineWidth: 0.8)

            for (i, r) in radii.enumerated() {
                let c = CGPoint(x: truePosition.x + offsets[i].x, y: truePosition.y + offsets[i].y)
                let color = Self.layerColor(i)
                context.fill(circle(c, r), with: .color(color.opacity(0.13)))
                context.stroke(circle(c, r), with: .color(color), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }

            // Each feature's real axis wanders on its own, inside the innermost zone.
            if let inner = radii.last, let innerOffset = offsets.last {
                let wobble = inner * 0.55
                let axis = CGPoint(x: truePosition.x + innerOffset.x + wobble * CGFloat(sin(t * 1.7 + Double(k) * 2.1)),
                                   y: truePosition.y + innerOffset.y + wobble * CGFloat(sin(t * 2.3 + Double(k) * 1.3)))
                context.fill(circle(axis, 3.5), with: .color(actual))
            }
        }
    }
}

#Preview("Stacked") {
    VStack(spacing: 16) {
        ExplanationAnimation(visual: .stacked(layers: [
            StackLayer(characteristic: .profileOfSurface, tolerance: 0.4, toleranceText: "0.4", cylindrical: false, floats: false, canTilt: false),
            StackLayer(characteristic: .parallelism, tolerance: 0.1, toleranceText: "0.1", cylindrical: false, floats: true, canTilt: false),
        ], featureCount: 1))
        ExplanationAnimation(visual: .stacked(layers: [
            StackLayer(characteristic: .position, tolerance: 0.5, toleranceText: "0.5", cylindrical: true, floats: false, canTilt: false),
            StackLayer(characteristic: .position, tolerance: 0.15, toleranceText: "0.15", cylindrical: true, floats: true, canTilt: false),
        ], featureCount: 4))
    }
    .padding()
}

#Preview {
    HStack {
        ExplanationAnimation(visual: .symbol(.position))
        ExplanationAnimation(visual: .zone(.position, cylindrical: true))
        ExplanationAnimation(visual: .zone(.flatness, cylindrical: false))
        ExplanationAnimation(visual: .zone(.circularity, cylindrical: false))
    }
    HStack {
        ExplanationAnimation(visual: .zone(.circularRunout, cylindrical: false))
        ExplanationAnimation(visual: .datums(count: 3))
        ExplanationAnimation(visual: .bonus(isInternal: true))
        ExplanationAnimation(visual: .inspection(.position))
    }
}
